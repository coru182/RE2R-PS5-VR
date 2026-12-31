-- SPDX-License-Identifier: GPL-3.0-or-later
-- The player's hands. With the Sense controllers, and seen with its eyes, the arms of the character go where the player's are: the
-- right one takes the gun, whose shots leave from it and go where it points, and the left one the flashlight, or the front of a long gun. The
-- body stands under the player's head. All of it is between what the game says of its character and the drawing: once the frame is
-- drawn, the game finds the character as it left it. The gun and the flashlight are not of the body, so they stay in the hands.
--   local h = new_hands()
--   h.reach(view)      before the game puts things in the hands: where the player is, from scene.lua. h.used: whether there is some hand
--   h.again(view)      after that, as the game moves arms too
--   h.settle(view)     once everything is in its place: how it is held, where the next shot goes, and the light
--   h.aim()            where the gun points, nil if it does not go by the hand
--   h.back()           the body as the game had it
--   h.doing()          what the hands are at, for the part that reads the controllers: vr.DO_*
--   h.lamp(asked)      in every frame that the player plays: the flashlight, and whether they have just asked for it
--   h.follow(x, y)     between two frames: the character walks after the player. The stick
--   h.leave()          everything as the game had it
-- It goes after core/scene.lua, in the same file, and uses what is in there.
;(function() -- with room for its own names
local V3 = Vector3f.new
local LEFT, RIGHT = 1, 2
local TOP, OUT = V3(0, 1, 0), V3(0, 0, 1)
local PALM = 0.09                       -- metres, from the wrist to the middle of what the hand holds
local RIDE, AS_IT_IS = 0.035, Quaternion.new(1, 0, 0, 0) -- metres over that, towards the thumb: a flashlight that lies on the fist
local TIP = 15                          -- degrees: the front of the controllers is that much above where the hand points
local GONE = 45                         -- frames that a hand can be out of sight before the game moves that arm again
local SWAP = 8                          -- frames from one way of moving an arm to another
local TURN, SETTLE, TWIST = 40, 1.5, 0.3 -- degrees that the head turns before the chest does; seconds: the chest goes after it, and how fast what the game does with it counts
local AWAY, LOW, HIGH = 0.8, -0.4, 0.2  -- metres that the body goes to the sides, down and up
-- The left hand on the gun, in metres: it takes it, and lets go of it. Two of these controllers do not get closer than some 12 cm.
local NEAR, LOOSE, LONG = 0.18, 0.27, 0.2 -- a gun this long goes with both
local REACH, PULL = 0.24, 0.6           -- this near, the left grip is for the gun; with it pressed, the hand does not let go up to there
local GRIP = 0x400                      -- that grip, as the system gives it
local HOLDING = 36                      -- frames that the character needs to have the gun up
local HIGH_GUN = { { 0.28, 25 }, { 0.38, 40 } } -- metres under the eyes and degrees from where they look: the player aims with it, and does not any more
local KNUCKLE = 0.055                   -- metres from the wrist: the joints of the fingers that are closer are inside of the palm
local WALK, STAY, STEP = 0.15, 0.05, 0.02 -- metres: how far the head goes before the character walks after it, up to where, and how much in each frame
local ALONG, MUZZLE = 3, "vfx_muzzle1"  -- the kind of shot that leaves the gun where it points, and the joint where the flash comes out
local AXES = { V3(1, 0, 0), V3(-1, 0, 0), V3(0, 1, 0), V3(0, -1, 0), V3(0, 0, 1), V3(0, 0, -1) }
local AXIS = { "+x", "-x", "+y", "-y", "+z", "-z" }

local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end
local function level(v) return V3(v.x, 0, v.z) end
local function around(axis, a) local k = sin(a / 2) return Quaternion.new(cos(a / 2), axis.x * k, axis.y * k, axis.z * k) end
local function angle(a, b) return deg(math.acos(max(-1, min(1, a:dot(b) / max(1e-9, a:length() * b:length()))))) end
local function beside(v, axis) return v - axis * v:dot(axis) end -- what of it is at a right angle to the axis
local function closest(turn, to, from) -- which of the own axes of something goes to where
    local best, k = -1, 1
    for i = 1, from or 6 do
        local d = (turn * AXES[i]):dot(to)
        if d > best then best, k = d, i end
    end
    return k, best
end
local function mix(a, b, k) return a and (a + (b - a) * k):normalized() or b end
local function aside(p, from, to) -- how far a place is from the line between two others
    local line = to - from
    return (p - from - line * max(0, min(1, (p - from):dot(line) / max(1e-9, line:dot(line))))):length()
end

---------------------------------------------------------------- the character's bones
local function base_in(j, top) -- where a joint is in the axes of one that is above it, as the character was made
    local p = V3(0, 0, 0)
    for _ = 1, 8 do
        p = j:call("get_BaseLocalPosition") + j:call("get_BaseLocalRotation") * p
        j = j:call("get_Parent")
        if not j then return nil end
        if j == top then return p end
    end
end
local function base_turn(j)
    local q = Quaternion.new(1, 0, 0, 0)
    while j do
        q = j:call("get_BaseLocalRotation") * q
        j = j:call("get_Parent")
    end
    return q
end
local function name_of(j) return tostring(j and j:call("get_Name")) end
local function hand(a, side, joints) -- in the axes of the wrist: where the fingers go, and to which side the thumb is
    local at, model, said = {}, base_turn(a.wrist), {}
    a.digits = {}
    for _, j in ipairs(joints) do
        local name = name_of(j):lower()
        for _, k in ipairs(name:sub(1, 2) == side and { "thumb", "index", "middle", "ring", "pinky" } or {}) do
            local p = name:find(k, 1, true) and base_in(j, a.wrist)
            if p then -- its knuckle: the first one out of the palm. The rest of the finger is made bent, so it says nothing of the hand
                local d, b = p:length(), at[k] and at[k]:length() or 0
                if b < KNUCKLE and d > b or d >= KNUCKLE and d < b then at[k] = p end
                a.digits[#a.digits + 1] = j:add_ref()
            end
        end
    end
    for _, k in ipairs({ "index", "middle", "pinky" }) do said[#said + 1] = at[k] and string.format("%s %.3f %.3f %.3f", k, at[k].x, at[k].y, at[k].z) end
    a.knuckles = table.concat(said, ", ")
    local f, u = at.middle or at.index, at.index and at.pinky and at.index - at.pinky
    if not f or f:length() < 0.03 then f = model:inverse() * (base_turn(a.elbow) * a.wrist:call("get_BaseLocalPosition")) end
    f = f:normalized()
    u = u and beside(u, f)
    if not u or u:length() < 0.01 then u = beside(model:inverse() * OUT, f) end -- with the arms open, the thumbs go to the front
    a.f, a.u, a.fingers = f, u:normalized(), at.middle ~= nil
    a.rest = vr.facing(a.f, a.u):inverse()
end
local function elbow(a, i) -- around what it bends, in the axes of the shoulder. sure: how much it was bent when that was seen
    local up = base_in(a.elbow, a.shoulder)
    local c = up:cross(base_in(a.wrist, a.shoulder) - up)
    if c:length() > 0.05 * up:length() * a.wrist:call("get_BaseLocalPosition"):length() then a.hinge = c:normalized() -- it is never quite straight
    else a.hinge = base_turn(a.shoulder):inverse() * V3(0, i == LEFT and -1 or 1, 0) end
    a.sure = 0.2
end
local function bones(b)
    local p, find, said = { of = b, arms = {}, turn = nil }, "getJointByName(System.String)", {}
    local all = b.place:call("get_Joints")
    all = all and all:get_elements() or {}
    for i, side in ipairs({ "l_", "r_" }) do
        local w = b.place:call(find, side .. "arm_wrist")
        local e = w and w:call("get_Parent")
        local s = e and e:call("get_Parent")
        if not (s and s:call("get_Parent")) then return nil end
        local a = { wrist = w:add_ref(), elbow = e:add_ref(), shoulder = s:add_ref(), mode = "game", swap = 0 }
        a.joints = { a.shoulder, a.elbow, a.wrist }
        hand(a, side, all)
        elbow(a, i)
        p.arms[i] = a
        said[i] = string.format("%s %s %s, fingers %.2f %.2f %.2f%s, thumb %.2f %.2f %.2f, elbow %.2f %.2f %.2f, knuckles %s", name_of(s), name_of(e), name_of(w), a.f.x, a.f.y, a.f.z, a.fingers and "" or " (a guess)", a.u.x, a.u.y, a.u.z,
            a.hinge.x, a.hinge.y, a.hinge.z, a.knuckles)
    end
    -- What turns and moves all of it: the last one before the first of all, or the one that has that name.
    local above, j = {}, p.arms[RIGHT].shoulder:call("get_Parent")
    while j do above[#above + 1] = j j = j:call("get_Parent") end
    local base = above[#above - 1] or above[#above]
    for _, k in ipairs(above) do if name_of(k) == "COG" then base = k end end
    j = b.head
    while j and j ~= base do j = j:call("get_Parent") end
    p.base = j and base:add_ref()
    p.cond, p.equip = comp(b.go, APP .. "survivor.SurvivorCondition"), comp(b.go, APP .. "survivor.Equipment")
    if not p.cond then return nil end
    p.cond, p.equip = p.cond:add_ref(), p.equip and p.equip:add_ref()
    local fit = comp(b.go, APP .. "IkArmFit")
    note("arms: %s; %s; all of it hangs from %s; the game's own hand on the gun: %s", said[1], said[2], p.base and name_of(base) or "nothing", fit and tostring(fit:get_field("UpdateTiming")) or "none")
    return p
end

function new_hands()
    local IS = {}
    for _, k in ipairs({ "IsHold", "IsReload", "IsAttack", "IsChangeWeapon", "IsChangeBullet", "IsKnifeAction", "IsSupportHold", "IsPumpAction", "IsJack", "IsEvent", "IsSwitchLight", "TakeFlashLight", "IsLight", "EnableAttack", "CharacterControllerEnabled" }) do
        IS[k] = fn(APP .. "survivor.SurvivorCondition", "get_" .. k)
    end
    local GUN, THROWN = APP .. "implement.Gun", APP .. "weapon.generator.ThrowGrenadeGenerator"
    local G = { param = fn(GUN, "get_FireBulletParam"), muzzle = fn(GUN, "get_MuzzleJoint"), shells = fn(GUN, "get_ShellGenerator"), tip = fn(GUN, "get_LaserSightTipPosition"), left = fn(GUN, "getBulletNumber"), out = fn(APP .. "implement.Arm", "get_IsEquiped") }
    local KIND = { fn(APP .. "FireBulletParam", "get_FireBulletType"), fn(APP .. "FireBulletParam", "set_FireBulletType") }
    local EX = { pos = fn(APP .. "ExtraJoint", "get_Position"), turn = fn(APP .. "ExtraJoint", "get_Rotation"), on = fn(APP .. "ExtraJoint", "get_Parent") }
    local EQUIPPED, T = fn(APP .. "survivor.Equipment", "get_EquipWeapon"), {}
    for _, k in ipairs({ "get_Rotation", "set_Position", "set_Rotation", "get_LocalPosition", "get_LocalRotation", "set_LocalPosition", "set_LocalRotation" }) do T[k] = fn("via.Transform", k) end
    local LAMP = { on = fn(APP .. "survivor.SurvivorCondition", "get_FlashLight"), go = fn(APP .. "FlashLight", "get_IESLightGameObject"), joint = fn(APP .. "FlashLight", "get_LightJoint"), to = fn(APP .. "FlashLight", "get_TargetPosition") }

    local H = { used = false, hold = false, near = false, throws = false, aims = false }
    local P                              -- the bones of whom the player plays
    local room = { {}, {} }              -- each hand: pos, turn, and for how many frames it has not been seen
    local guns, gun = {}, nil            -- the ones that go by the hand, with what the game had in them, and the one in the hand
    local held_as = {}                   -- how each character holds each gun, by their names: which side is its top, and where the left hand goes
    local torch                          -- the flashlight
    local worst = { 0, 0, 0 }            -- how far each wrist and the gun ended from where they had to, since it was last told
    local is = {}                        -- what the game says that the character is doing
    local shots                          -- how many there have been

    ---------------------------------------------------------------- what is in the hands
    local function give_back(g) -- it shoots as the game wants again
        try("gun", function()
            if g.kind and KIND[1]:call(g.param) == ALONG then KIND[2]:call(g.param, g.kind) end
            local spot = g.name and g.param:call("get_MuzzleJointParameter")
            if spot then spot:call("set_ParentJointNameForm", g.name) end
        end)
        g.kind, g.name, g.tries, g.again = nil, nil, 0, 0
    end
    local function take_gun(by_hand) -- whatever it shoots leaves from it, and goes where it points
        local o = P.equip and EQUIPPED:call(P.equip)
        if not o or not o:get_type_definition():is_a(GUN) then gun = nil return end
        if not (gun and gun.o == o) then
            gun = guns[o:get_address()]
            if not gun then
                local go, shells = o:call("get_GameObject"), G.shells:call(o)
                local name = tostring(body.go:call("get_Name")) .. " " .. tostring(go:call("get_Name"))
                held_as[name] = held_as[name] or { tops = {}, two = {} }
                gun = { o = o:add_ref(), go = go:add_ref(), place = go:call("get_Transform"):add_ref(), thrown = shells ~= nil and shells:get_type_definition():is_a(THROWN), tries = 0, again = 0, seen = 0, tops = held_as[name].tops, two = held_as[name].two }
                local flash = gun.place:call("getJointByName(System.String)", MUZZLE)
                gun.flash = flash and flash:add_ref()
                guns[o:get_address()] = gun
            end
            gun.loaded = nil
        end
        local param = G.param:call(o)
        if param and gun.param ~= param then -- the game takes another one, with the parts of the gun or its bullets
            if gun.param then give_back(gun) end
            gun.param, gun.tries, gun.again = param:add_ref(), 0, 0
        end
        gun.mine = by_hand and not gun.thrown and gun.param ~= nil
        if gun.thrown or not gun.param then return end
        if not by_hand then
            if gun.kind or gun.name then give_back(gun) end
            return
        end
        local kind = KIND[1]:call(gun.param)
        if kind ~= ALONG then
            gun.kind = gun.kind or kind
            KIND[2]:call(gun.param, ALONG)
        end
        local muzzle = G.muzzle:call(o)
        if muzzle and gun.flash and gun.tries < 3 and n >= gun.again and EX.on:call(muzzle) ~= gun.flash then
            local spot = gun.param:call("get_MuzzleJointParameter")
            if spot then
                gun.name = gun.name or spot:call("get_ParentJointNameForm")
                spot:call("set_ParentJointNameForm", MUZZLE)
            end
            gun.tries, gun.again = gun.tries + 1, n + 60
        end
    end
    local function give_back_guns() -- how each one is held is kept, for the next time
        for a, g in pairs(guns) do if not valid(g.go) then guns[a] = nil elseif g.param then give_back(g) end end
        gun = nil
    end
    local function ease(a) a.swap, a.game, a.old, a.old_turn = 1, false, a.shown, a.shown_turn end -- to somewhere else, from where it is
    local function top_of_gun(axes, front) -- which of its sides: the one that is up when the game aims with it. Until that is seen, the one of the thumb
        local r = P.arms[RIGHT]
        local up = r.wq:inverse() * TOP
        if P.holds > HOLDING and not is.IsAttack and abs(front:dot(up)) < 0.6 then
            local k = closest(axes, up, 4)
            gun.tops[k] = (gun.tops[k] or 0) + 1
        end
        local best, most = nil, 9
        for k, times in pairs(gun.tops) do if times > most then best, most = k, times end end
        if best then return best, true end
        return (closest(axes, r.u, 4)), false
    end
    local function look_at_gun() -- how the hand holds it: its front and its top in the axes of the wrist
        local muzzle = gun and G.muzzle:call(gun.o)
        if not muzzle or not gun.mine or P.its or G.out:call(gun.o) ~= true or gun.f and (is.IsReload or is.IsChangeWeapon or is.IsChangeBullet or is.IsPumpAction) then return end
        local a = P.arms[RIGHT]
        local wrist, q, m = J.get_Position:call(a.wrist), J.get_Rotation:call(a.wrist), EX.turn:call(muzzle)
        local back = q:inverse()
        local f, far = back * (m * OUT), (PLACE:call(gun.place) - wrist):length()
        if far > 0.35 or angle(f, a.f) > 75 then
            if not gun.odd then gun.odd = true note("the %s is not held by the hand: %.2f m from the wrist, %.0f degrees from the fingers", tostring(gun.go:call("get_Name")), far, angle(f, a.f)) end
            return
        end
        local k, sure = top_of_gun(back * m, f)
        if gun.top and gun.top ~= k then -- it was held on its side
            gun.u = nil
            ease(a)
        end
        gun.f, gun.u = mix(gun.f, f, 0.2), mix(gun.u, (back * m) * AXES[k], 0.2)
        gun.rest = vr.facing(gun.f, gun.u):inverse()
        gun.seen = gun.seen + 1
        if gun.seen == 30 or gun.seen > 30 and (gun.top ~= k or sure and not gun.sure) then
            note("the %s: %.2f m from the wrist, its muzzle on %s at %.2f m, %.0f degrees from the fingers, its top is %s %s, %.0f degrees from the thumb, shots of kind %s", tostring(gun.go:call("get_Name")), far, name_of(EX.on:call(muzzle)),
                (EX.pos:call(muzzle) - wrist):length(), angle(f, a.f), AXIS[k], sure and "as the game aims" or "by the hand", angle(gun.u, a.u), tostring(gun.kind))
            gun.sure = sure
        end
        gun.top, gun.line = k, back * (EX.pos:call(muzzle) - wrist)
    end
    -- Where the left hand goes on this gun: as the game has it when it aims. It is kept, with its fingers, for when it does not.
    local function learn(at, turn)
        local l, r, k = P.arms[LEFT], P.arms[RIGHT], is.TakeFlashLight and 2 or 1
        local two = gun.two[k] or { n = 0 }
        gun.two[k] = two
        two.at, two.turn = two.at and two.at + (at - two.at) * 0.2 or at, mix(two.turn, turn, 0.2)
        two.n = two.n + 1
        if two.n % 32 == 1 then
            two.digits = {}
            for i, j in ipairs(l.digits) do two.digits[i] = J.get_LocalRotation:call(j) end
        end
        two.palm = two.at + two.turn * l.f * PALM
        two.off = aside(two.palm, r.f * PALM, gun.line or r.f * PALM)
        two.on = two.off < 0.22 -- if not, it is for one hand
        if two.n == 1 then
            note("the %s%s with both hands: the left palm at %.2f %.2f %.2f from the right wrist, %.2f m from the gun%s", tostring(gun.go:call("get_Name")), is.TakeFlashLight and ", with the flashlight," or "", two.palm.x, two.palm.y, two.palm.z, two.off,
                two.on and "" or ": it is for one hand")
        end
    end
    local function kick()
        vr.shake(RIGHT, 255, 70)
        if H.hold then vr.shake(LEFT, 140, 50) end
    end
    local function shot() -- it has fewer bullets than before
        if not gun then return end
        local loaded = G.left:call(gun.o)
        if loaded and gun.loaded and loaded < gun.loaded and gun.loaded - loaded <= 3 and not (is.IsReload or is.IsChangeBullet) then kick() end
        gun.loaded = loaded
    end
    local function aimed() -- its muzzle, if the gun goes by the hand
        return H.used and H.points and gun and gun.f and not gun.thrown and G.muzzle:call(gun.o) or nil
    end
    -- The game takes a shot before it puts the gun in the hand of that frame, and by then the gun can be where the character has it: the
    -- next one leaves from where the gun is seen now, and goes where it points.
    local function next_shot()
        local muzzle = aimed()
        if muzzle then vr.muzzle(gun.o:get_address(), EX.pos:call(muzzle), EX.turn:call(muzzle)) else vr.muzzle() end
        local times, kind, ours, was, was_to, at, to = vr.shots()
        if times == shots then return end
        local first = shots == nil
        shots = times
        if first then return end
        if ours then kick() end -- the ones that do not run out too
        H.told = (H.told or 0) + 1
        if H.told <= 40 then
            note("shot %d, of kind %d: %s, %.2f m from where the game had it and %.0f degrees from where it went", times, kind, ours and "by the hand" or "as the game says", (at - was):length(), angle(to, was_to))
        end
    end
    local function take_torch()
        local go = LAMP.on:call(P.cond)
        if not valid(go) then torch = nil return end
        if torch and torch.go == go then return end
        local o = comp(go, APP .. "FlashLight")
        torch = o and { go = go:add_ref(), o = o:add_ref(), place = go:call("get_Transform"):add_ref(), laid = 0 }
    end
    local function lay(a, wrist, q, front) -- the flashlight on the fist, with its light to where the hand points. front: to where it goes now
        local place, palm = torch.place, wrist + q * a.f * PALM
        P.was.torch = { torch.go, place, T.get_LocalPosition:call(place), T.get_LocalRotation:call(place) }
        local by = AS_IT_IS:slerp(vr.between(front, P.left_to), torch.laid)
        T.set_Position:call(place, palm + q * a.u * (RIDE * torch.laid) + by * (PLACE:call(place) - palm))
        T.set_Rotation:call(place, (by * T.get_Rotation:call(place)):normalized())
    end
    local function light(v) -- after the game has put it where its own camera looks
        take_torch()
        local joint = torch and LAMP.joint:call(torch.o)
        local lamp = torch and LAMP.go:call(torch.o)
        if not joint or not valid(lamp) then return end
        local place, a = lamp:call("get_Transform"), P.arms[LEFT]
        local wrist, q, lens, turn = J.get_Position:call(a.wrist), J.get_Rotation:call(a.wrist), EX.pos:call(joint), EX.turn:call(joint)
        if not torch.sign then -- out of which side of the lamp the light comes: the game has just pointed it
            local d = LAMP.to:call(torch.o) - PLACE:call(place)
            local c = d:length() > 0.1 and (T.get_Rotation:call(place) * OUT):dot(d:normalized()) or 0
            torch.sure = abs(c) > 0.95 and (torch.sure or 0) + (c > 0 and 1 or -1) or 0
            if abs(torch.sure) >= 5 then torch.sign = torch.sure > 0 and 1 or -1 end
        end
        local held = is.TakeFlashLight and (lens - wrist):length() < 0.3
        if held and not is.IsSwitchLight then
            if not torch.axis then -- the light comes out of the end that is out of the hand
                local out = lens - (wrist + q * a.f * PALM)
                local k, how = closest(turn, out:normalized())
                local sure = how > 0.75 and out:length() > 0.025
                torch.tries = (torch.tries or 0) + 1
                if sure or torch.tries > 30 then
                    if not sure then k, how = closest(turn, T.get_Rotation:call(body.place) * OUT) end -- or that goes to the front
                    torch.axis = k
                    note("the flashlight: the light comes out of its %s (%.2f), %.1f cm from the hand, %.0f degrees from the fingers; the lamp goes by its %sz", AXIS[k], how, 100 * out:length(), angle(q:inverse() * (turn * AXES[k]), a.f),
                        torch.sign == 1 and "+" or torch.sign and "-" or "?")
                end
            end
        end
        local points = CHOICE.torch and held and torch.axis and a.mode == "hand" and P.left_to
        torch.laid = held and max(0, min(1, torch.laid + (points and 1 or -1) / SWAP)) or 0
        if torch.laid > 0 then
            lay(a, wrist, q, turn * AXES[torch.axis])
            lens, turn = EX.pos:call(joint), EX.turn:call(joint)
        end
        if not torch.sign then return end
        local to
        if not held then to = v.gaze * FRONT elseif a.mode ~= "game" and torch.axis then to = turn * AXES[torch.axis] end
        if not to then return end
        if held then T.set_Position:call(place, lens) end
        T.set_Rotation:call(place, vr.facing(to * torch.sign, TOP))
    end

    ---------------------------------------------------------------- the arms
    local function read(a) -- how the game has it: all that comes after goes by that
        a.s, a.sq = J.get_Position:call(a.shoulder), J.get_Rotation:call(a.shoulder)
        a.e, a.eq = J.get_Position:call(a.elbow), J.get_Rotation:call(a.elbow)
        a.w, a.wq = J.get_Position:call(a.wrist), J.get_Rotation:call(a.wrist)
    end
    local function put(a) -- the wrist where a.pos and a.turn say. Returns where it gets to
        local by = J.get_Position:call(a.shoulder) - a.s -- what it has moved since it was read
        local sq, eq, w = vr.bend(a.s, a.sq, a.e, a.eq, a.w, a.pos - by, a.pole, a.hinge)
        local axis = (w - (a.s + sq * (a.sq:inverse() * (a.e - a.s)))):normalized()
        local roll = vr.roll(eq * (a.eq:inverse() * a.wq), a.turn, axis)
        eq = around(axis, max(-1.6, min(1.6, roll)) * 0.5) * eq -- half of the turn of the hand is of the forearm
        J.set_Rotation:call(a.shoulder, sq)
        J.set_Rotation:call(a.elbow, eq)
        J.set_Rotation:call(a.wrist, a.turn)
        return w + by
    end
    local function to_mode(a, mode)
        if a.mode == mode then return end
        a.game = a.mode == "game" or mode == "game"
        a.mode, a.swap, a.old, a.old_turn = mode, 1, a.shown, a.shown_turn
    end
    local function go(a, v, pos, turn, pole) -- where the hand has to be, from wherever it was
        local face = v.face:inverse()
        if a.swap > 0 then
            a.swap = max(0, a.swap - 1 / SWAP)
            pos, turn = pos:lerp(v.from + v.face * a.old, a.swap), turn:slerp((v.face * a.old_turn):normalized(), a.swap)
        end
        a.shown, a.shown_turn = face * (pos - v.from), face * turn
        a.free = a.mode == "game" and a.swap == 0 -- nothing to do
        if a.free then return a.w end
        local mine = a.mode == "game" and a.swap or a.game and 1 - a.swap or 1
        local its = a.e - (a.s + a.w) * 0.5 -- to where the game has the elbow
        a.pos, a.turn, a.pole = pos, turn:normalized(), mine < 1 and pole * mine + its * ((1 - mine) / max(0.02, its:length())) or pole
        a.got = put(a)
        return a.got
    end

    ---------------------------------------------------------------- every frame
    local function character()
        if not body then P = nil return nil end
        if not (P and P.of == body) then
            give_back_guns()
            guns, torch = {}, nil
            P = bones(body) or { of = body, none = true, arms = {} }
            if P.none then note("this character does not have the arms that it takes") end
        end
        return not P.none and J.get_Valid:call(P.arms[RIGHT].wrist) == true and P or nil
    end
    function H.back()
        local p = P
        if not (p and p.was) then return end
        local was = p.was
        p.was = nil
        try("body back", function()
            if J.get_Valid:call(p.arms[RIGHT].wrist) ~= true then return end
            for i, a in ipairs(p.arms) do for k, j in ipairs(a.joints) do J.set_LocalRotation:call(j, was[i][k]) end end
            for i, q in ipairs(was.digits) do J.set_LocalRotation:call(p.arms[LEFT].digits[i], q) end
            if p.base then
                J.set_LocalPosition:call(p.base, was.pos)
                J.set_LocalRotation:call(p.base, was.turn)
            end
        end)
        if was.torch then try("flashlight back", function()
            local go, place, pos, turn = table.unpack(was.torch)
            if valid(go) then T.set_LocalPosition:call(place, pos) T.set_LocalRotation:call(place, turn) end
        end) end
    end
    function H.leave()
        H.back()
        if H.used then log.info("the arms are the game's") end
        H.used, H.hold, H.near, H.throws, H.aims, H.points = false, false, false, false, false, nil
        vr.muzzle()
        give_back_guns()
        if P then
            P.turn, P.twist, P.walks, P.holds, P.raised, P.grips = nil, nil, nil, nil, nil, nil
            for _, a in ipairs(P.arms) do a.mode, a.swap, a.shown, a.free = "game", 0, nil, true end
        end
        room[LEFT].gone, room[RIGHT].gone = nil, nil
    end
    local function sight(i, is_seen) -- of a hand
        H.sights = (H.sights or 0) + 1
        if H.sights <= 60 then note("the %s hand is %s", i == LEFT and "left" or "right", is_seen and "seen" or "not seen any more") end
    end
    function H.reach(v)
        for i, h in ipairs({ { v.left, v.left_turn }, { v.right, v.right_turn } }) do
            local r = room[i]
            if h[1] then
                if not r.gone or r.gone > GONE then sight(i, true) end
                r.pos, r.turn, r.gone = h[1], h[2], 0
            elseif r.gone then
                r.gone = r.gone + 1
                if r.gone == GONE + 1 then sight(i, false) end
            end
        end
        local function seen(i) return room[i].gone ~= nil and room[i].gone <= GONE end
        if not (seen(LEFT) or seen(RIGHT)) or not character() then
            if H.used then H.leave() end
            return
        end
        H.used = true
        local dt, l, r = S.every / 1e6, P.arms[LEFT], P.arms[RIGHT]
        for k, m in pairs(IS) do is[k] = m:call(P.cond) == true end
        -- As the game has it.
        P.was = { pos = P.base and J.get_LocalPosition:call(P.base), turn = P.base and J.get_LocalRotation:call(P.base), digits = {} }
        for i, a in ipairs(P.arms) do
            P.was[i] = {}
            for k, j in ipairs(a.joints) do P.was[i][k] = J.get_LocalRotation:call(j) end
            read(a)
            local up, fore = a.e - a.s, a.w - a.e
            local c = up:cross(fore)
            local bent = c:length() / max(1e-6, up:length() * fore:length())
            if bent > a.sure + 0.05 then a.sure, a.hinge = bent, a.sq:inverse() * c:normalized() end
        end
        local gun_to_left, gun_to_left_turn = r.wq:inverse() * (l.w - r.w), r.wq:inverse() * l.wq

        -- The body, under the head: its chest goes to where the player looks, with some room for the head to turn.
        local turn, across = T.get_Rotation:call(body.place), r.s - l.s
        local out = turn * OUT
        local yaw = atan(-out.x, -out.z) -- to where it faces, as a camera would say it
        local chest = wrap(atan(-across.z, across.x) - yaw)
        P.twist = P.twist and P.twist + wrap(chest - P.twist) * min(1, dt / TWIST) or chest
        local looks = yaw_of(v.faced, P.turn or 0)
        if not P.turn then P.turn = looks end
        local d = wrap(looks - P.turn)
        P.turn = P.turn + (abs(d) > rad(TURN) and d - (d > 0 and 1 or -1) * rad(TURN) or d * min(1, dt / SETTLE))
        local trunk = around_y(v.yaw + P.turn)
        if P.base then
            local D, head = around_y(wrap(v.yaw + P.turn - yaw - P.twist)), J.get_Position:call(body.head)
            local by = v.at - v.gaze * V3(0, EYES_UP, -EYES_FRONT) - V3(0, CHOICE.up / 100, 0) - v.face * V3(0, 0, -CHOICE.front / 100) - head
            local flat = level(by):length()
            local k = flat > AWAY and AWAY / flat or 1
            local to = head + V3(by.x * k, max(LOW, min(HIGH, by.y)), by.z * k)
            P.at, P.set = to + D * (J.get_Position:call(P.base) - head), (D * J.get_Rotation:call(P.base)):normalized()
            for _, a in ipairs(P.arms) do
                a.s, a.e, a.w = to + D * (a.s - head), to + D * (a.e - head), to + D * (a.w - head)
                a.sq, a.eq, a.wq = (D * a.sq):normalized(), (D * a.eq):normalized(), (D * a.wq):normalized()
            end
            J.set_Position:call(P.base, P.at)
            J.set_Rotation:call(P.base, P.set)
        end

        local level_now = v.face:inverse()
        for _, a in ipairs(P.arms) do if not a.shown then a.shown, a.shown_turn = level_now * (a.w - v.from), level_now * a.wq end end

        -- What each arm does.
        take_gun(seen(RIGHT))
        H.throws = is.IsSupportHold
        local its = is.IsKnifeAction or is.IsSupportHold or is.IsJack or is.IsEvent or is.IsAttack and not gun -- the game's arms: a blow, a throw, a film
        P.its = its
        local on_gun = is.IsReload or is.IsPumpAction or is.IsChangeBullet
        P.holds = is.IsHold and gun and not (on_gun or is.IsChangeWeapon or its) and (P.holds or 0) + 1 or 0
        if P.holds > HOLDING then learn(gun_to_left, gun_to_left_turn) end
        local function points(i) -- to where the hand points, its top, and what it holds
            local q = (v.face * v.back * room[i].turn):normalized() * around(AXES[1], rad(CHOICE.tilt - TIP))
            return q * FRONT, q * TOP, v.from + v.face * (v.back * (room[i].pos - here.pos))
        end
        local function pole(i, top) return V3(0, -1, 0) + trunk * V3(i == LEFT and -0.35 or 0.35, 0, 0.25) - top * 0.6 end
        local right, left = not its and seen(RIGHT), not its and seen(LEFT)
        local ra, ru, rp, rq, la, lu, lp, lq
        if right then
            ra, ru, rp = points(RIGHT)
            rq = vr.facing(ra, ru) * (gun and gun.rest or r.rest)
        end
        if left then
            la, lu, lp = points(LEFT)
            lq = vr.facing(la, lu) * l.rest
            P.left_to = la
        end
        -- The left hand takes the gun when it is near where the game has it to aim, and with its grip pressed it stays. A long gun goes
        -- from one hand to the other. If it has not been seen yet where that hand goes, the character aims: then it is.
        local grip = (S.buttons or 0) & GRIP ~= 0
        local pressed = grip and not P.grip
        local two, held, near, seek = gun and gun.two[is.TakeFlashLight and 2 or 1], false, false, false
        if right and left and gun and not on_gun then
            local want = lp - (rp - rq * r.f * PALM)
            if not two then
                seek = aside(rq:inverse() * want, r.f * PALM, gun.line or r.f * PALM) < NEAR
                near = seek
                if pressed then P.grips = near end
            elseif two.on then
                local is_at, long = rq * two.palm, two.palm:length() > LONG
                local size = is_at:length()
                local off, along = (is_at - want):length(), want:dot(is_at) / size
                near = off < REACH
                if pressed then P.grips = near or H.hold end
                if long and H.hold then held = angle(is_at, want) < (P.grips and 75 or 40) and abs(size - want:length()) < (P.grips and 0.5 or 0.25)
                else
                    if long and along > 0.6 * size and along < 1.35 * size then off = beside(want, is_at * (1 / size)):length() end -- anywhere on its front
                    held = off < (P.grips and (H.hold and PULL or REACH) or H.hold and LOOSE or NEAR)
                end
                if long and held ~= H.hold then ease(r) end
                if held and long then rq = vr.between(is_at, want) * rq end
            end
        elseif right and gun and H.hold then held = two ~= nil and two.on end -- it reloads, or the left hand is out of sight: it stays
        if not grip then P.grips = nil end
        P.grip = grip
        if held ~= H.hold then
            if held then vr.shake(LEFT, 90, 25) end
            H.takes = (H.takes or 0) + 1
            if H.takes <= 40 then note("the left hand %s the %s", held and "takes" or "lets go of", gun and tostring(gun.go:call("get_Name")) or "gun") end
        end
        H.hold, H.near = held, near
        to_mode(r, right and "hand" or "game")
        to_mode(l, right and (on_gun or held or not left and is.IsHold and gun) and "gun" or left and "hand" or "game")
        local wrist, wrist_turn
        if right then
            wrist, wrist_turn = go(r, v, rp - rq * r.f * PALM, rq, pole(RIGHT, ru)), r.turn
            H.points = rq * (gun and gun.f or r.f)
        else
            wrist, wrist_turn = go(r, v, r.w, r.wq, pole(RIGHT, TOP)), r.free and r.wq or r.turn
            H.points = nil
        end
        -- The player looks along the gun: the character aims too.
        local limit = HIGH_GUN[P.raised and 2 or 1]
        local high = CHOICE.raise and right and gun ~= nil and v.at.y - rp.y < limit[1] and angle(H.points, v.gaze * FRONT) < limit[2]
        P.change = high ~= (P.raised == true) and (P.change or 0) + 1 or 0
        if P.change > (high and 6 or 30) or not (right and gun) then P.raised, P.change = high, 0 end
        H.aims = P.raised == true or seek
        -- The left hand.
        if l.mode == "gun" then
            local at, turn = gun_to_left, gun_to_left_turn
            if two and not on_gun then at, turn = two.at, two.turn end
            if l.works ~= on_gun and l.swap == 0 then ease(l) end -- a reload starts, or is over
            go(l, v, wrist + wrist_turn * at, wrist_turn * turn, pole(LEFT, TOP))
        elseif l.mode == "hand" then go(l, v, lp - lq * l.f * PALM, lq, pole(LEFT, lu))
        else go(l, v, l.w, l.wq, pole(LEFT, TOP)) end
        l.works = on_gun
        -- Its fingers around the gun, if the game does not have them there.
        local around_it = l.mode == "gun" and not on_gun and two and two.digits and P.holds <= HOLDING
        if around_it then l.grasp = two.digits end
        l.curl = max(0, min(1, (l.curl or 0) + (around_it and 1 or -1) / SWAP))
        if l.curl > 0 then
            for i, j in ipairs(l.digits) do
                local q = J.get_LocalRotation:call(j)
                P.was.digits[i] = q
                J.set_LocalRotation:call(j, q:slerp(l.grasp[i] or q, l.curl))
            end
        end
        shot()
    end
    function H.doing() -- for the part that reads the controllers
        if not H.used or H.throws then return 0 end
        return vr.DO_HANDS | ((H.hold or H.near) and vr.DO_HOLD or 0) | (H.points and gun and vr.DO_GUN or 0) | (H.aims and vr.DO_AIM or 0) | (is.IsHold and is.EnableAttack and vr.DO_READY or 0)
    end
    -- The flashlight: the game has it on where it is dark. If the player asks for something else, that is until the game changes its mind.
    local want, says, whose, other = nil, nil, nil, 0
    function H.lamp(asked)
        if not (H.used and P and P.cond) then return end
        if whose ~= P then whose, want, says = P, nil, nil end
        if asked then
            if want == nil then want = not is.IsLight else want = not want end
            vr.shake(LEFT, 90, 25)
            H.lamps = (H.lamps or 0) + 1
            if H.lamps <= 40 then note("the player wants the flashlight %s; the game: %s", want and "on" or "off", tostring(says)) end
            says = nil -- whatever it says now is what they do not want
        end
        local own = vr.lamp(P.cond:get_address(), want)
        if own == nil or own == says then other = 0 return end
        other = other + 1
        if says == nil or other > 60 then
            if says ~= nil then want = nil end
            says, other = own, 0
        end
    end
    function H.again(v)
        if not (H.used and P and P.was) then return end
        local by = catch_up(v) -- what the character has moved since then goes for all of it
        for _, a in ipairs(P.arms) do if by and not a.free then a.pos = a.pos + by end end
        if P.base then
            if by then P.at = P.at + by end
            J.set_Position:call(P.base, P.at)
            J.set_Rotation:call(P.base, P.set)
        end
        for _, a in ipairs(P.arms) do if not a.free then a.got = put(a) end end
    end
    local function ended() -- where the arms are, after everything that the game does with them
        for i, a in ipairs(P.arms) do
            if not a.free and a.got then
                local off = (J.get_Position:call(a.wrist) - a.got):length()
                worst[i] = max(worst[i], off)
                if off > 0.02 then put(a) H.fought = (H.fought or 0) + 1 end -- something of the game was after it
            end
        end
        local r, muzzle = P.arms[RIGHT], gun and H.points and G.muzzle:call(gun.o)
        if muzzle and r.swap == 0 and gun.seen > 30 and not (is.IsReload or is.IsChangeWeapon or is.IsChangeBullet or is.IsPumpAction) then worst[3] = max(worst[3], angle(EX.turn:call(muzzle) * OUT, H.points)) end
    end
    function H.settle(v)
        if not (H.used and P and P.was) then return end
        ended()
        look_at_gun()
        next_shot()
        light(v)
        if n % 900 == 0 then
            note("hands: left %s, right %s; the wrists end %.1f and %.1f cm from their place at most, the gun %.1f degrees from where the hand points; moved again %d times", P.arms[LEFT].mode, P.arms[RIGHT].mode, 100 * worst[1], 100 * worst[2], worst[3], H.fought or 0)
            worst[1], worst[2], worst[3] = 0, 0, 0
        end
    end
    function H.aim()
        local muzzle = aimed()
        if not muzzle then return nil end
        local at, front = EX.pos:call(muzzle), EX.turn:call(muzzle) * OUT
        local to = G.tip:call(gun.o) - at -- where what it points at is: of the frame before
        local far = to:length()
        if far < 0.1 or to:dot(front) < 0.9 * far then far = gun.far or 10 end
        far = max(0.7, min(30, far))
        gun.far = gun.far and gun.far + (far - gun.far) * 0.4 or far
        return at + front * gun.far
    end

    ---------------------------------------------------------------- around the room
    local step, wait = nil, 0            -- the last one: from where, to where and how much; and when to try again, if there was a wall
    function H.stepped() -- the walls stop it: what the character did of that step is what the player is not away from it any more
        local s = step
        step = nil
        if not s or s.n ~= n or not body then return end
        local did = max(0, min(s.by, level(PLACE:call(body.place) - s.from):dot(s.to)))
        if did < 0.2 * s.by then wait = n + 15 end
        here.pos = here.pos + around_y(here.yaw) * (around_y(-s.yaw) * (s.to * did))
    end
    function H.follow(x, y)
        local v = S.view
        if not (H.used and v and P and P.base) or n < wait or abs(x) > 0.25 or abs(y) > 0.25 or is.IsEvent or is.IsJack or is.IsAttack or not is.CharacterControllerEnabled then return end
        local away = level(v.face * v.moved)
        local far = away:length()
        P.walks = far > (P.walks and STAY or WALK)
        if not P.walks or far > 3 then return end
        local from = PLACE:call(body.place)
        step = { n = n, from = from, to = away * (1 / far), by = min(STEP, far * 0.1), yaw = v.yaw }
        T.set_Position:call(body.place, from + step.to * step.by)
    end
    return H
end
end)()
