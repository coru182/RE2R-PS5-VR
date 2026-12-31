-- SPDX-License-Identifier: GPL-3.0-or-later
-- The player's hands. With the Sense controllers, and seen with its eyes, the arms of the character go where the player's are: the
-- right one takes the gun, whose shots leave from it and go where it points, and the left one the flashlight, or the front of a long gun. The
-- body stands under the player's head. All of it is between what the game says of its character and the drawing: once the frame is
-- drawn, the game finds the character as it left it. The gun and the flashlight are not of the body, so they stay in the hands.
-- The left hand can take ammunition from the belt to the gun, and the knife cuts when it moves fast.
--   local h = new_hands()
--   h.reach(view)      before the game puts things in the hands: where the player is, from scene.lua. h.used: whether there is some hand
--   h.again(view)      after that, as the game moves arms too
--   h.settle(view)     once everything is in its place: how it is held, where the next shot goes, and the light
--   h.aim()            where the gun points, nil if it does not go by the hand
--   h.through(spot, eyes)   whether one of those eyes sees that place through the sight of the gun
--   h.back()           the body as the game had it
--   h.doing()          what the hands are at, for the part that reads the controllers: vr.DO_*
--   h.lamp(asked)      in every frame, with the game in a menu too: the flashlight, and whether the player has just asked for it
--   h.follow(x, y)     between two frames: the character walks after the player. The stick
--   h.leave()          everything as the game had it
--   h.close()          and its guns, as the mod goes away
-- It goes after core/scene.lua, in the same file, and uses what is in there.
;(function() -- with room for its own names
local V3 = Vector3f.new
local LEFT, RIGHT = 1, 2
local TOP, OUT = V3(0, 1, 0), V3(0, 0, 1)
local PALM = 0.09                       -- metres, from the wrist to the middle of what the hand holds
local GRASP = 0.028                     -- and from the bones of the palm to the middle of what it closes around
local RIDE, AS_IT_IS = 0.035, Quaternion.new(1, 0, 0, 0) -- metres over that, towards the thumb: a flashlight that lies on the fist
local UNDER = V3(0, -0.02, 0.04)        -- and from where the shots of a gun come out to its light, when the gun has it
local DARK, BRIGHT = 30, 90             -- frames that a place has to be dark for the flashlight to go on by itself, and not dark for it to go off
local TAKEN, FREE = 2, 25               -- and that the left hand has to be busy for the flashlight to leave it, and free for it to be back
local TIP = 15                          -- degrees: the front of the controllers is that much above where the hand points
local GONE = 45                         -- frames that a hand can be out of sight before the game moves that arm again
local SWAP = 8                          -- frames from one way of moving an arm to another
local TURN, SETTLE, TWIST = 40, 1.5, 0.3 -- degrees that the head turns before the chest does; seconds: the chest goes after it, and how fast what the game does with it counts
local AWAY, LOW, HIGH = 0.8, -0.4, 0.2  -- metres that the body goes to the sides, down and up
-- The left hand on the gun, in metres: it takes it, and lets go of it. Two of these controllers do not get closer than some 12 cm.
local NEAR, LOOSE, LONG = 0.18, 0.27, 0.2 -- a gun this long goes with both
local REACH, PULL = 0.24, 0.6           -- this near, the left grip is for the gun; with it pressed, the hand does not let go up to there
-- By itself it takes the gun only when it comes to rest there: a hand that goes to load it passes by. metres per second: this slow; seconds:
-- for this long, and so much more once it has had a part of the gun, or ammunition.
local SLOW, RESTS, BUSY = 0.3, 0.2, 0.6
local LEAN = 35                         -- degrees: a hand on the slide goes over it, and leans up to that to how the player has theirs
local GRIP, TRIGGER, LOADS_IT = 0x400, 0x200, 0x2000 -- that grip, as the system gives it, the trigger of the right hand once it is pulled, and Circle
local TAKES_OUT = 0x800                 -- the grip of the right hand
local HOLDING = 36                      -- frames that the character needs to have the gun up
local STILL, STILLS, CALMED, ENOUGH = 0.001, 20, 90, 60 -- its left hand is learnt only at rest: metres that it moves in a frame, for how many frames, how long after the last shot, and once how often it is known
local HIGH_GUN = { { 0.28, 25 }, { 0.38, 40 } } -- metres under the eyes and degrees from where they look: the player aims with it, and does not any more
local KNUCKLE = 0.055                   -- metres from the wrist: the joints of the fingers that are closer are inside of the palm
local WALK, STAY, STEP = 0.15, 0.05, 0.02 -- metres: how far the head goes before the character walks after it, up to where, and how much in each frame
local ALONG, MUZZLE, OFF_TIP = 3, "vfx_muzzle1", 0.02 -- the kind of shot that leaves the gun where it points, the joint where the flash comes out, and how far from it, in metres, the game can measure it
local AHEAD, UPWARDS, SURE = 5, 3, 45   -- of AXES: in those of that joint, the front and the top of every gun that has been seen; and the frames that it takes to believe that one is not like that
-- Ammunition by hand. metres: from where to where under the eyes the belt is, and how near the body; what the hand moves away from it
-- before it can go into the gun, and how near it goes in. The gun does the rest by itself, so many times faster: until it is in, and from then on.
local BELT, OFF_BELT, INTO, QUICK, THEN = { 0.46, 0.85, 0.35 }, 0.12, 0.2, 3, 1.5
-- How a gun goes in the hand. frames: that it has to be still in that of the character when they aim, that it has to be if they do not, or
-- else it is on its way to somewhere, and how long after the last shot; and
-- metres from the wrist, at least and at most, and degrees of its front from the fingers and of its top from the thumb, at most: when they have
-- it as if they aimed, and when it can go as another one does.
local SAME, PASSES, CALM, LIKE, FITS = 10, 3, 20, { 0.04, 0.13, 25, 20 }, { 0.04, 0.2, 40, 60 }
local OWN_GRIP = { wp8400 = true }      -- the rocket launcher: no other gun goes in the hand like that one
local AT_REST = 45                      -- frames that the character needs to have something in the hand as they do when they are at rest
local LETS_SEE = 150                    -- and those that a long gun is not aimed with, at most, for the character to show how they have the flashlight
local TORCH, SOURCE = 8, 16             -- what the movements of the character say can be seen: the flashlight, and its light
local ASKS, STARTS, BRINGS = 45, 60, 150 -- frames without anything new in the gun: how long it is asked to load, how long it has to begin, and to have something in it once it does
-- The knife. metres per second: what moves faster cuts. seconds: for how long, once it does not. metres: from the hand to what is looked at.
local CUTS, GOES_ON, BLADE = 2.0, 0.06, 0.2
local AXES = { V3(1, 0, 0), V3(-1, 0, 0), V3(0, 1, 0), V3(0, -1, 0), V3(0, 0, 1), V3(0, 0, -1) }
local AXIS = { "+x", "-x", "+y", "-y", "+z", "-z" }

local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end
local function level(v) return V3(v.x, 0, v.z) end
local function around(axis, a) local k = sin(a / 2) return Quaternion.new(cos(a / 2), axis.x * k, axis.y * k, axis.z * k) end
local function angle(a, b) return deg(math.acos(max(-1, min(1, a:dot(b) / max(1e-9, a:length() * b:length()))))) end
local function beside(v, axis) return v - axis * v:dot(axis) end -- what of it is at a right angle to the axis
local function closest(turn, to, but) -- which of the own axes of something goes to where. but: one that does not count, and its opposite does not either
    local best, k = -1, 1
    for i, axis in ipairs(AXES) do
        local d = (turn * axis):dot(to)
        if d > best and not (but and (i + 1) // 2 == (but + 1) // 2) then best, k = d, i end
    end
    return k, best
end
local function mix(a, b, k) return a and (a + (b - a) * k):normalized() or b end
local function apart(a, b) return deg(2 * math.acos(min(1, abs((a:inverse() * b).w)))) end -- degrees from one turn to another
local function aside(p, from, to) -- how far a place is from the line between two others
    local line = to - from
    return (p - from - line * max(0, min(1, (p - from):dot(line) / max(1e-9, line:dot(line))))):length()
end

---------------------------------------------------------------- the character's bones
local function base_in(j, top) -- where a joint is in the axes of one that is above it, as the character was made, and how it is turned there
    local p, turn = V3(0, 0, 0), AS_IT_IS
    for _ = 1, 8 do
        local q = j:call("get_BaseLocalRotation")
        p, turn = j:call("get_BaseLocalPosition") + q * p, (q * turn):normalized()
        j = j:call("get_Parent")
        if not j then return nil end
        if j == top then return p, turn end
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
local DIGITS = { "thumb", "index", "middle", "ring", "little" }
local function hand(a, side, joints) -- in the axes of the wrist: where the fingers go, to which side the thumb is, and to where the palm looks
    local at, model, said = {}, base_turn(a.wrist), {}
    a.digits, a.called = {}, {}
    for _, j in ipairs(joints) do
        local name = name_of(j):lower()
        for _, k in ipairs(name:sub(1, 2) == side and DIGITS or {}) do
            local p = name:find("_" .. k, 1, true) and base_in(j, a.wrist)
            if p then -- its knuckle: the first one out of the palm. The rest of the finger is made bent, so it says nothing of the hand
                local d, b = p:length(), at[k] and at[k]:length() or 0
                if b < KNUCKLE and d > b or d >= KNUCKLE and d < b then at[k] = p end
                a.digits[#a.digits + 1], a.called[#a.called + 1] = j:add_ref(), name:sub(3)
            end
        end
    end
    for _, k in ipairs(DIGITS) do if at[k] then said[#said + 1] = string.format("%s %.3f %.3f %.3f", k, at[k].x, at[k].y, at[k].z) end end
    a.knuckles = table.concat(said, ", ")
    -- The thumb is on the side of the index finger, seen from the one that is the farthest from it.
    local f, last = at.middle or at.index, at.little or at.ring or at.middle
    local u = at.index and last and at.index - last
    if not f or f:length() < 0.03 then f = model:inverse() * (base_turn(a.elbow) * a.wrist:call("get_BaseLocalPosition")) end
    f = f:normalized()
    u = u and beside(u, f)
    a.sided = u ~= nil and u:length() >= 0.01
    if not a.sided then u = beside(model:inverse() * OUT, f) end -- with the arms open, the thumbs go more or less to the front
    a.f, a.u, a.fingers = f, u:normalized(), at.middle ~= nil
    a.n = side == "l_" and a.f:cross(a.u) or a.u:cross(a.f)
    a.rest = vr.facing(a.f, a.u):inverse()
end
-- One hand is the other one in a mirror: how the fingers of one are says how those of the other have to be to do the same. What is to the front of
-- one, to its thumb and to its palm is so in the other. The axes of the joints are not always drawn as in a mirror: how much each one of the
-- left hand is turned from there is the same in any posture, and it is seen in the one that the character was made with.
local function mirrored(l, r, v) return l.f * v:dot(r.f) + l.u * v:dot(r.u) + l.n * v:dot(r.n) end
local function mirrored_turn(l, r, q) -- in a mirror all turns go the other way
    local a = mirrored(l, r, V3(q.x, q.y, q.z))
    return Quaternion.new(q.w, -a.x, -a.y, -a.z)
end
local function mirror(l, r) -- nil if they are not like that
    local m = { with = {}, before = {}, after = {}, far = 0, turn = 0, many = 0 }
    local function own(mine, other) -- how much a joint is turned from how the other one is seen in the mirror
        if mine == l.wrist and other == r.wrist then return AS_IT_IS, 0 end
        local p, q = base_in(mine, l.wrist)
        local at, turn = base_in(other, r.wrist)
        if not p or not at then return nil end
        return (mirrored_turn(l, r, turn):inverse() * q):normalized(), (mirrored(l, r, at) - p):length()
    end
    for i, name in ipairs(l.called) do
        for k, other in ipairs(r.called) do
            if name == other then
                local mine, its = l.digits[i], r.digits[k]
                local after, far = own(mine, its)
                local before = own(mine:call("get_Parent"), its:call("get_Parent"))
                if after and before then
                    m.with[i], m.before[i], m.after[i] = its, before:inverse(), after
                    m.far, m.turn, m.many = max(m.far, far), max(m.turn, apart(after, AS_IT_IS)), m.many + 1
                end
            end
        end
    end
    m.fits = m.many >= 8 and m.far < 0.03
    return m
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
        said[i] = string.format("%s %s %s, fingers %.2f %.2f %.2f%s, thumb %.2f %.2f %.2f%s, elbow %.2f %.2f %.2f, knuckles %s", name_of(s), name_of(e), name_of(w), a.f.x, a.f.y, a.f.z, a.fingers and "" or " (a guess)", a.u.x, a.u.y, a.u.z,
            a.sided and "" or " (a guess)", a.hinge.x, a.hinge.y, a.hinge.z, a.knuckles)
    end
    local pair = mirror(p.arms[LEFT], p.arms[RIGHT])
    p.mirror = pair.fits and pair or nil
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
    p.go = b.go
    local fit = comp(b.go, APP .. "IkArmFit")
    note("arms: %s; %s; all of it hangs from %s; the game's own hand on the gun: %s", said[1], said[2], p.base and name_of(base) or "nothing", fit and tostring(fit:get_field("UpdateTiming")) or "none")
    note("fingers: %d and %d joints; %s", #p.arms[LEFT].digits, #p.arms[RIGHT].digits, string.format("%s; %d are in both, at %.1f mm from there at most, and their axes at %.0f degrees", pair.fits and "one hand is the other in a mirror" or "one hand is not the other in a mirror", pair.many, 1000 * pair.far, pair.turn))
    return p
end

function new_hands()
    local IS = {}
    for _, k in ipairs({ "IsHold", "IsReload", "IsAttack", "IsChangeWeapon", "IsChangeBullet", "IsKnifeAction", "IsSupportHold", "IsPumpAction", "IsJack", "IsEvent", "IsSwitchLight", "TakeFlashLight", "OnFlashLight", "IsLight", "EnableAttack", "CharacterControllerEnabled" }) do
        IS[k] = fn(APP .. "survivor.SurvivorCondition", "get_" .. k)
    end
    local RELIGHT, CLICK = fn(APP .. "survivor.SurvivorCondition", "resetLightParam"), APP .. "fsmv2.player.SwitchLight" -- the flashlight in the hand and on, or not, as it says that it is dark; and what presses its button
    local LIT = { on = fn(APP .. "survivor.SurvivorCondition", "set_OnFlashLight"), taken = fn(APP .. "survivor.SurvivorCondition", "set_TakeFlashLight") } -- only its light, and that it is in the hand
    local CHANGE = { waits = "get_WaitChangeWeapon", asks = "get_ActivateType", main = "get_MainType", gun = "get_MainWeapon", now = "updateEquip" } -- from one gun to another
    for k, name in pairs(CHANGE) do CHANGE[k] = fn(APP .. "survivor.Equipment", name) end
    local NOTHING = def(APP .. "EquipmentDefine.WeaponType"):get_field("BareHand"):get_data(nil) -- the type of an empty hand
    local ITEM, GUN, KNIFE, THROWN = APP .. "implement.Implement", APP .. "implement.Gun", APP .. "implement.Melee", APP .. "weapon.generator.ThrowGrenadeGenerator"
    local HANGS = { by = fn(ITEM, "get_AttachJoint") } -- where the game puts what is in the hand: from which joint, and how far and how turned from it
    for k, f in pairs({ joint = "Joint", at = "OfsetPosition", turn = "OfsetRotation" }) do HANGS[k] = def(ITEM .. ".JointConstraintInfo"):get_field(f) end
    local LOADS = { room = fn(GUN, "getReloadableBulletNumber"), ask = fn(APP .. "survivor.Equipment", "requestReload"), put = fn(GUN, "executeReload"), enough = fn(GUN, "executeEndReload"), tree = fn(ITEM, "get_MotionFsm"), at = fn("via.behaviortree.BehaviorTree", "getCurrentNodeName"),
        moves = fn(ITEM, "get_Motion"), speed = fn("via.motion.Animation", "get_PlaySpeed"), faster = fn("via.motion.Animation", "set_PlaySpeed") }
    local G = { param = fn(GUN, "get_FireBulletParam"), muzzle = fn(GUN, "get_MuzzleJoint"), shells = fn(GUN, "get_ShellGenerator"), tip = fn(GUN, "get_LaserSightTipPosition"), left = fn(GUN, "getBulletNumber"), out = fn(APP .. "implement.Arm", "get_IsEquiped") }
    local KIND = { fn(APP .. "FireBulletParam", "get_FireBulletType"), fn(APP .. "FireBulletParam", "set_FireBulletType") }
    local EX = { pos = fn(APP .. "ExtraJoint", "get_Position"), turn = fn(APP .. "ExtraJoint", "get_Rotation"), on = fn(APP .. "ExtraJoint", "get_Parent") }
    local EQUIPPED, SECOND, T = fn(APP .. "survivor.Equipment", "get_EquipWeapon"), fn(APP .. "survivor.Equipment", "get_SubWeapon"), {}
    for _, k in ipairs({ "get_Rotation", "set_Position", "set_Rotation", "get_LocalPosition", "get_LocalRotation", "set_LocalPosition", "set_LocalRotation", "get_Parent", "get_ParentJoint" }) do T[k] = fn("via.Transform", k) end
    local LAMP = { on = fn(APP .. "survivor.SurvivorCondition", "get_FlashLight"), go = fn(APP .. "FlashLight", "get_IESLightGameObject"), joint = fn(APP .. "FlashLight", "get_LightJoint") }

    local H = { used = false, hold = false, near = false, throws = false, aims = false, loads = false }
    local P                              -- the bones of whom the player plays
    local room = { {}, {} }              -- each hand: pos, turn, and for how many frames it has not been seen
    local guns, gun = {}, nil            -- the ones that go by the hand, with what the game had in them, and the one in the hand
    local knife, loading                 -- the one in the hand; and what is known of a gun while it goes in what the other hand has taken to it
    local held_as = {}                   -- how each character holds each gun, by their names: its front, its top, and where the left hand goes
    local usual, torches = {}, {}        -- and by the name of the character, the last long gun and the last short one whose place in the hand is known, and the one of the flashlight
    local torch, lit                     -- the flashlight, and whether there is light: nil if the arms are the game's
    local worst = { 0, 0, 0 }            -- how far each wrist and the gun ended from where they had to, since it was last told
    local is = {}                        -- what the game says that the character is doing
    local shots                          -- how many there have been

    ---------------------------------------------------------------- what is in the hands
    local HOLD = { "f", "u", "rest", "line", "front", "top", "fix", "steady", "its_at", "its_turn", "set_on", "set_at", "set_turn", "set_sure", "digits" } -- of how it is held, what is kept for another time
    local function parts_of_gun(tell) -- by their names, and how many centimetres each one is from where the gun is: the one that the hand can take to it is its magazine
        local all, said, q, at = gun.place:call("get_Joints"), {}, T.get_Rotation:call(gun.place):inverse(), PLACE:call(gun.place)
        for _, j in ipairs(all and all:get_elements() or {}) do
            local name, p = name_of(j), q * (J.get_Position:call(j) - at) * 100
            said[#said + 1] = string.format("%s %.0f %.0f %.0f", name, p.x, p.y, p.z)
            name = name:lower()
            if not gun.magazine and name:find("mag", 1, true) and not name:find("magnum", 1, true) and p:length() > 1 then gun.magazine = j:add_ref() end
        end
        if tell then note("the %s is made of: %s%s", gun.called, table.concat(said, ", "):sub(1, 760), gun.magazine and "; its magazine: " .. name_of(gun.magazine) or "") end
    end
    local function give_back(g) -- it shoots as the game wants again
        try("gun", function()
            if g.kind and KIND[1]:call(g.param) == ALONG then KIND[2]:call(g.param, g.kind) end
            local spot = g.name and g.param:call("get_MuzzleJointParameter")
            if spot then spot:call("set_ParentJointNameForm", g.name) end
        end)
        g.kind, g.name, g.tries, g.again = nil, nil, 0, 0
    end
    local function shake(i, strength, ms) if CHOICE.buzz > 0 then vr.shake(i, strength * CHOICE.buzz // 2, ms) end end
    local function holder(g) -- of the movements with which the character loads a gun: who, and how it hangs from them. nil: it is not in their hand
        if not (P and P.cond and gun == g and g.mine and g.held ~= false) then return nil end
        local by = HANGS.by:call(g.o)
        local j, at, turn = by and HANGS.joint:get_data(by), nil, nil
        if j then at, turn = HANGS.at:get_data(by), HANGS.turn:get_data(by)
        else
            local name, whose = tostring(T.get_ParentJoint:call(g.place) or ""), T.get_Parent:call(g.place)
            j = name ~= "" and whose and whose:call("getJointByName(System.String)", name)
            if j then
                local back = J.get_Rotation:call(j):inverse()
                at, turn = back * (PLACE:call(g.place) - J.get_Position:call(j)), (back * T.get_Rotation:call(g.place)):normalized()
            end
        end
        local motion, l = P.cond:call("get_Motion"), P.arms[LEFT]
        if not (motion and j) then return nil end
        return { motion = motion:add_ref(), called = tostring(P.go:call("get_Name")), wrist = l.wrist, joint = j:add_ref(), at = at, turn = turn, digits = l.digits, palm = l.f * PALM + l.n * GRASP }
    end
    local sights = new_sights() -- core/sight.lua
    local R = new_reload({ click = function() H.click() end, shake = shake, body = holder, sights = sights }) -- core/reload.lua
    local holsters = new_holsters({ shake = shake }) -- core/holster.lua
    local function bag() -- what the character carries. The game can give it to them after everything else
        if not P.bag and (P.asked or -60) + 60 <= n then
            P.asked = n
            local b = P.cond:call("get_Inventory") or comp(P.go, APP .. "survivor.Inventory")
            P.bag = b and b:add_ref()
            if not b and not P.told then P.told = true note("the character has no inventory yet") end
        end
        return P.bag
    end
    local function spare() -- how many bullets for the gun in the hand the character carries, without those in it. nil: the game does not say
        local slot, fit = bag() and P.bag:call("get_MainSlot"), LOADS.room:call(gun.o) or 0 -- fit: the smallest of what fits in the gun and what there is
        if slot and (slot:call("get_AlwaysReloadable") == true or slot:call("get_Infinity") == true) then return math.huge end
        local id = slot and slot:call("get_BulletID")
        local k = id and id ~= 0 and P.bag:call("getNumber(app.ropeway.gamemastering.Item.ID)", id) or nil
        if fit > 0 then return max(k or 0, fit) end
        if (G.left:call(gun.o) or 0) == 0 then return 0 end -- nothing fits in an empty gun: there is nothing, whatever the bag says
        return k
    end
    local function thing(o) -- what is known of something that a hand has
        local go = o:call("get_GameObject")
        return { o = o:add_ref(), go = go:add_ref(), place = go:call("get_Transform"):add_ref(), called = tostring(go:call("get_Name")) }
    end
    local function take_gun(by_hand) -- whatever it shoots leaves from it, and goes where it points
        local o = P.equip and EQUIPPED:call(P.equip)
        local what = o and o:get_type_definition()
        if not (what and what:is_a(KNIFE)) then knife = nil elseif not (knife and knife.o == o) then knife = thing(o) end
        if not (what and what:is_a(GUN)) then gun = nil return end
        if not (gun and gun.o == o) then
            gun = guns[o:get_address()]
            if not gun then
                local shells = G.shells:call(o)
                gun = thing(o)
                local name = tostring(body.go:call("get_Name")) .. " " .. gun.called
                local first = not held_as[name]
                held_as[name] = held_as[name] or { tops = {}, fronts = {}, two = {} }
                gun.as, gun.tries, gun.again, gun.seen, gun.same, gun.tried, gun.size = held_as[name], 0, 0, 0, 0, {}, holsters.size(gun.called)
                gun.thrown = shells ~= nil and shells:get_type_definition():is_a(THROWN)
                gun.tops, gun.fronts, gun.two = gun.as.tops, gun.as.fronts, gun.as.two
                for _, k in ipairs(HOLD) do gun[k] = gun.as[k] end
                local flash = gun.place:call("getJointByName(System.String)", MUZZLE)
                gun.flash = flash and flash:add_ref()
                guns[o:get_address()] = gun
                try("how it loads", R.meet, gun)
                gun.magazine = gun.part and gun.part.j
                try("its parts", parts_of_gun, first)
            end
            gun.loaded, gun.out_for = nil, 0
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
    local function ease(a) if a.shown then a.swap, a.game, a.old, a.old_turn = 1, false, a.shown, a.shown_turn end end -- to somewhere else, from where it is
    local function goes_with_hand(j)
        for _ = 1, 8 do
            if not j then return false end
            if j == P.arms[RIGHT].wrist then return true end
            j = j:call("get_Parent")
        end
        return false
    end
    -- What is in the hand is a child of a joint of it, and goes where it goes. What is put away copies in each frame the place of a joint
    -- that is not in the skeleton of the game's object: at the back, at the belt. x.held: in the hand or not, nil if the game does not say.
    -- x.on: the joint of the hand that it hangs from; x.lies and x.lies_turn: where it is then, in the axes of the wrist. If it is not a child
    -- of that one and copies its place, x.at and x.turn are the same: it has to be taken there.
    local function hung(x) -- how far it is from that joint, and how it is turned there
        if x.joint then local by = HANGS.by:call(x.o) return HANGS.at:get_data(by), HANGS.turn:get_data(by) end
        return T.get_LocalPosition:call(x.place), T.get_LocalRotation:call(x.place)
    end
    local function hang(x)
        local r, by = P.arms[RIGHT], HANGS.by:call(x.o)
        local j = by and HANGS.joint:get_data(by)
        local function told(what) x.hangs = (x.hangs or 0) + 1 if x.hangs <= 4 then note("the %s hangs from %s: %s", x.called, what, x.held and "in the hand" or x.held == false and "put away" or "nobody knows where") end end
        x.at = nil
        if not j or J.get_Valid:call(j) ~= true then
            if x.joint or not x.from or n % 15 == 0 then
                x.joint = nil
                local name = tostring(T.get_ParentJoint:call(x.place) or "")
                if name ~= x.from then
                    local whose = name ~= "" and T.get_Parent:call(x.place)
                    local of = whose and whose:call("getJointByName(System.String)", name)
                    x.from, x.held, x.child = name, nil, of and of:add_ref() or nil
                    if of then x.held = goes_with_hand(of) end
                    told(name == "" and "nothing" or name)
                end
            end
        elseif x.joint ~= j then
            x.joint, x.from, x.held, x.child = j:add_ref(), nil, goes_with_hand(j), nil
            told(name_of(j))
        end
        x.on = x.held and (x.joint or x.child) or nil
        if x.on and J.get_Valid:call(x.on) ~= true then x.on = nil end
        if not x.on then x.lies, x.lies_turn = nil, nil return end
        local back, q, at, turn = r.wq:inverse(), J.get_Rotation:call(x.on), hung(x)
        x.lies = back * (J.get_Position:call(x.on) + q * at - r.w)
        x.lies_turn = (back * (q * turn)):normalized()
        if x.joint then x.at, x.turn = x.lies, x.lies_turn end
    end
    local function front_of_gun(axes, v) -- which of the axes of its muzzle: the third one, unless the game aims with another one
        if P.holds > HOLDING and not is.IsAttack then
            local k, how = closest(P.arms[RIGHT].wq * axes, v.face * FRONT)
            if how > 0.9 then gun.fronts[k] = (gun.fronts[k] or 0) + 1 end
        end
        for k, times in pairs(gun.fronts) do if times > SURE and times > 3 * (gun.fronts[AHEAD] or 0) then return k end end
        return AHEAD
    end
    local function top_of_gun(axes, own, front) -- the one that is up when the game aims with it. Until that is seen, the one that has always been, or the one of the thumb. own: as it goes in the hand
        local r = P.arms[RIGHT]
        local up = r.wq:inverse() * TOP
        if P.holds > HOLDING and not is.IsAttack and abs((axes * AXES[front]):dot(up)) < 0.6 then
            local k = closest(axes, up, front)
            gun.tops[k] = (gun.tops[k] or 0) + 1
        end
        local usual = gun.flash and front == AHEAD and UPWARDS or nil
        local best, most = nil, usual and max(SURE, 3 * (gun.tops[usual] or 0)) or 9 -- what is so in all of them is not in doubt because of a moment
        for k, times in pairs(gun.tops) do if times > most and (k + 1) // 2 ~= (front + 1) // 2 then best, most = k, times end end
        if best then return best, true end
        return usual or closest(own, r.u, front), usual ~= nil and (gun.tops[usual] or 0) > 9
    end
    -- Where its shots come out, and how that is turned: the joint of the flash. The game measures it from there too, but in some guns from
    -- further back: in the rocket launcher, from beside the hand.
    local function tip_of(g)
        local muzzle = G.muzzle:call(g.o)
        if not muzzle then return nil end
        local joint, pos = EX.on:call(muzzle), EX.pos:call(muzzle)
        if g.flash and (joint == g.flash or g.tries < 3) then -- if not, it is about to go there
            local at = J.get_Position:call(g.flash)
            if joint ~= g.flash or (at - pos):length() > OFF_TIP then return at, J.get_Rotation:call(g.flash), g.flash end
        end
        return pos, EX.turn:call(muzzle), joint
    end
    -- A gun goes in the hand in one way: as the character has it when they aim. From the first moment, and whatever their arms do: they
    -- would bring it from where it was put away, and with the flashlight on they carry a long one at their side. Only while they load it or
    -- pump it, or are at something else, it goes as they move it. How it goes is seen when they aim with it, or have it as if they did.
    -- Until then it does as the last one of its size, or as the hand was made.
    local function unpin(p, was) -- what it hangs from and the fingers, as the character has them
        if J.get_Valid:call(was.j) ~= true then return end
        if was.carried and valid(was.of) then T.set_LocalPosition:call(was.carried[1], was.carried[2]) T.set_LocalRotation:call(was.carried[1], was.carried[3]) end
        J.set_LocalPosition:call(was.j, was.at)
        J.set_LocalRotation:call(was.j, was.turn)
        for i, q in pairs(was.digits) do J.set_LocalRotation:call(p.arms[RIGHT].digits[i], q) end
    end
    local function set_in_hand() -- as much as gun.kept says, and the fingers as much as gun.closed
        local j, pin, digits, was = gun.on, gun.pin, P.arms[RIGHT].digits, P.was.weapon
        if was and (was.j ~= j or not pin) then
            unpin(P, was)
            P.was.weapon, was = nil, nil
        end
        if not (j and pin) then return false end
        if not was then
            was = { j = j, of = gun.go, at = J.get_LocalPosition:call(j), turn = J.get_LocalRotation:call(j), digits = {} }
            P.was.weapon = was
        end
        J.set_LocalPosition:call(j, was.at:lerp(pin.at, gun.kept))
        J.set_LocalRotation:call(j, was.turn:slerp(pin.turn, gun.kept):normalized())
        local k = gun.kept * gun.closed
        if k > 0 or next(was.digits) then
            for i, q in pairs(pin.digits or {}) do
                if not was.digits[i] then was.digits[i] = J.get_LocalRotation:call(digits[i]) end
                J.set_LocalRotation:call(digits[i], was.digits[i]:slerp(q, k):normalized())
            end
        end
        return true
    end
    local function within(limits, at, m) -- how far it is from the wrist, and its front from the fingers and its top from the thumb. m: its muzzle, in the axes of the wrist
        local r = P.arms[RIGHT]
        local far, front, top = at:length(), angle(m * AXES[AHEAD], r.f), angle(m * AXES[UPWARDS], r.u)
        return far >= limits[1] and far <= limits[2] and front <= limits[3] and top <= limits[4], far, front, top
    end
    local function see_way(theirs, rests) -- before that, how the character has it. theirs: its muzzle, in the axes of their wrist; rests: they only have it in the hand
        local j = gun.on
        if not (j and theirs) then return end
        local at, turn = J.get_LocalPosition:call(j), J.get_LocalRotation:call(j)
        local quiet = not is.IsAttack and n - (P.shaken or -CALM) > CALM
        gun.same = quiet and gun.was_so and (at - gun.was_so):length() < STILL and apart(turn, gun.was_turned) < 0.5 and gun.same + 1 or 0
        gun.was_so, gun.was_turned = at, turn
        local sure, was = gun.same >= SAME and P.holds > HOLDING, gun.set_sure
        if sure or not gun.set_turn and gun.same >= PASSES and within(LIKE, gun.lies, theirs) then
            local more = sure and was -- a bit more of the same
            gun.set_on, gun.set_at, gun.set_turn, gun.set_sure = name_of(j), more and gun.set_at:lerp(at, 0.05) or at, more and gun.set_turn:slerp(turn, 0.05):normalized() or turn, sure
            if gun.size and not OWN_GRIP[gun.called] then P.usual[gun.size] = gun end
            if not more then
                local p, q, _, far, front, top = j:call("get_BaseLocalPosition"), j:call("get_BaseLocalRotation"), within(LIKE, gun.lies, theirs)
                note("the %s lies in the hand as the character has it %s: from %s, %.4f %.4f %.4f m, turned %.4f %.4f %.4f %.4f; %.2f m from the wrist, %.0f degrees from the fingers, %.0f from the thumb. The hand was made with %.4f %.4f %.4f m, %.4f %.4f %.4f %.4f there: %.0f degrees away", gun.called,
                    sure and "when they aim" or "now", gun.set_on, at.x, at.y, at.z, turn.w, turn.x, turn.y, turn.z, far, front, top, p.x, p.y, p.z, q.w, q.x, q.y, q.z, apart(q, turn))
            end
        end
        if sure and (not was or gun.same % 64 == 0) or not gun.digits and rests then
            gun.digits = {}
            for i, d in ipairs(P.arms[RIGHT].digits) do gun.digits[i] = J.get_LocalRotation:call(d) end
        end
    end
    local function fits(way, barrel) -- whether it can go so. barrel: how its muzzle is turned in it
        if not way or way.set_on ~= name_of(gun.on) then return false end
        if gun.tried[way] == nil then
            local r, up, its_at, its_turn = P.arms[RIGHT], gun.on:call("get_Parent"), hung(gun)
            local back, q = r.wq:inverse(), J.get_Rotation:call(up)
            local turn = q * way.set_turn
            local ok, far, front, top = within(FITS, back * (J.get_Position:call(up) + q * way.set_at + turn * its_at - r.w), back * (turn * (its_turn * barrel)))
            gun.tried[way] = ok
            note("the %s %s go in the hand as %s until the character aims with it: %.2f m from the wrist, %.0f degrees from the fingers, %.0f from the thumb", gun.called, ok and "can" or "cannot", way.called and "the " .. way.called or "the hand was made", far, front, top)
        end
        return gun.tried[way]
    end
    local function way_of(barrel) -- the best one that is known, nil if none is
        local j = gun.on
        if not j then return nil end
        if gun.set_turn then return gun.set_on == name_of(j) and gun or nil end
        if not gun.size or OWN_GRIP[gun.called] then return nil end
        if fits(P.usual[gun.size], barrel) then return P.usual[gun.size] end
        local other = P.usual[gun.size == "long" and "short" or "long"]
        if fits(other, barrel) then return other end
        if not P.made or P.made.set_on ~= name_of(j) then P.made = { set_on = name_of(j), set_at = j:call("get_BaseLocalPosition"), set_turn = j:call("get_BaseLocalRotation") } end
        return fits(P.made, barrel) and P.made or nil
    end
    local function pinned(barrel) -- whether it goes so in this frame
        local way, pin = way_of(barrel), gun.pin
        if not way then gun.pin = nil
        elseif not pin then gun.pin = { at = way.set_at, turn = way.set_turn }
        else pin.at, pin.turn = pin.at:lerp(way.set_at, 0.2), pin.turn:slerp(way.set_turn, 0.2):normalized() end -- from one to another, little by little
        if way then gun.pin.digits = gun.digits or way.size == gun.size and way.digits or P.usual[gun.size] and P.usual[gun.size].digits end
        return set_in_hand()
    end
    local function hold_gun(v, its) -- how the hand holds it: its front, its top and where its shots come out, in the axes of the wrist. The game says it as soon as the gun is in the hand, before anything has moved
        if not (gun and gun.mine and G.out:call(gun.o) == true) then return end
        local pos, q, joint = tip_of(gun)
        if not pos then return end
        hang(gun)
        if gun.held == false then gun.out_for = 0 return end
        gun.out_for = gun.out_for + 1
        if gun.out_for == 1 then gun.kept, gun.closed, gun.pin = 1, 1, nil end
        local r, place, own = P.arms[RIGHT], PLACE:call(gun.place), T.get_Rotation:call(gun.place):inverse()
        local barrel = (own * q):normalized()
        local theirs = gun.on and (gun.lies_turn * barrel):normalized() -- the muzzle, in the axes of the wrist, as the character has it
        local loose = its or is.IsReload or is.IsPumpAction or is.IsChangeBullet
        gun.kept = max(0, min(1, gun.kept + (loose and -1 or 1) / SWAP))
        gun.closed = max(0, min(1, gun.closed + (P.holds > HOLDING and -1 or 1) / SWAP)) -- while they aim, the fingers are theirs: one of them is on the trigger
        see_way(theirs, gun.out_for > AT_REST and P.holds == 0 and not (loose or loading or is.IsLight or is.IsChangeWeapon or is.IsAttack))
        local set = pinned(barrel)
        if set then hang(gun) end
        local busy = loose or loading ~= nil or set and gun.kept < 1 or not set and (is.IsChangeWeapon or is.IsSwitchLight)
        if gun.steady and busy then return end
        local at, turn = gun.lies, gun.lies_turn
        if not at then at, turn = r.wq:inverse() * (place - r.w), r.wq:inverse() * own:inverse() end -- as it is now
        local m = (turn * barrel):normalized() -- and as it goes in the hand
        local k = front_of_gun(theirs or m, v)
        local f = m * AXES[k]
        if gun.held == nil and (at:length() > 0.35 or angle(f, r.f) > 75) then
            if not gun.odd then gun.odd = true note("the %s is not held by the hand: %.2f m from the wrist, %.0f degrees from the fingers", gun.called, at:length(), angle(f, r.f)) end
            return
        end
        local top, sure = top_of_gun(theirs or m, m, k)
        if gun.f and (gun.front ~= k or gun.top ~= top) then -- it was held on its side
            gun.f, gun.u = nil, nil
            ease(r)
        end
        local by = gun.steady and 0.2 or 1 -- while the character takes it out, it follows what the game does
        gun.f, gun.u = mix(gun.f, f, by), mix(gun.u, m * AXES[top], by)
        gun.rest = vr.facing(gun.f, gun.u):inverse()
        gun.line, gun.ends = at + turn * (own * (pos - place)), m -- where its muzzle is, and how it is turned
        gun.its_at, gun.its_turn = at, turn
        gun.front, gun.top, gun.fix = k, top, k ~= AHEAD and vr.facing(AXES[k], AXES[top]) or nil
        gun.steady = gun.steady or not busy
        if gun.steady then for _, name in ipairs(HOLD) do gun.as[name] = gun[name] end end
        gun.seen = gun.seen + 1
        local now = k * 100 + top * 10 + (sure and 1 or 0)
        if gun.seen == 1 or gun.seen >= 30 and gun.said ~= now then
            gun.said = gun.seen >= 30 and now or nil
            note("the %s%s: %.2f m from the wrist, its muzzle on %s at %.2f m, %.0f degrees from the fingers, its front is %s, its top is %s %s, %.0f degrees from the thumb, shots of kind %s", gun.called, gun.seen == 1 and ", as it comes out" or "", at:length(), name_of(joint),
                gun.line:length(), angle(f, r.f), AXIS[k], AXIS[top], sure and "as the game aims" or "as in the others", angle(gun.u, r.u), tostring(gun.kind))
        end
    end
    local function carry(x, wrist, q) -- to the hand of this frame: its shells, its laser and what a blade touches come before the game takes it there
        if not (x and (x.at or x.child and x.strays) and G.out:call(x.o) == true) then return end
        if x.child then -- it goes back after the frame
            if not P.was.weapon then return end
            P.was.weapon.carried = P.was.weapon.carried or { x.place, T.get_LocalPosition:call(x.place), T.get_LocalRotation:call(x.place) }
        end
        T.set_Position:call(x.place, wrist + q * x.lies)
        T.set_Rotation:call(x.place, (q * x.lies_turn):normalized())
    end
    local function strays() -- a child of the hand should go where its joint is put. If it does not, it is taken there
        local r = P.arms[RIGHT]
        if not (gun and gun.child and gun.on and gun.ends and P.was.weapon) or gun.strays or gun.kept < 1 or r.free then return end
        local pos, q = tip_of(gun)
        if not pos then return end
        local back = J.get_Rotation:call(r.wrist):inverse()
        local off, turned = (back * (pos - J.get_Position:call(r.wrist)) - gun.line):length(), apart((back * q):normalized(), gun.ends)
        gun.away_for = (off > 0.02 or turned > 4) and (gun.away_for or 0) + 1 or 0
        if gun.away_for < 5 then return end
        gun.strays = true
        note("the %s does not go where the hand has it, but %.1f cm and %.0f degrees away: from now on it is taken there", gun.called, 100 * off, turned)
    end
    -- Where the left hand goes on this gun: as the game has it when it aims. It is kept, with its fingers, for when it does not. Not
    -- while the character takes a shot, pumps or comes back from that: then its hands are somewhere else, and the gun would turn with them.
    -- And not while they stand as with the flashlight in that hand: then it only goes under the other one.
    local function learn(at, turn)
        local l, r = P.arms[LEFT], P.arms[RIGHT]
        if is.IsLight then P.still = 0 return end
        local palm = at + turn * l.f * PALM
        P.still = P.palm_was and (palm - P.palm_was):length() < STILL and (P.still or 0) + 1 or 0
        P.palm_was = palm
        if P.holds <= HOLDING or P.still < STILLS or n - (P.shaken or -CALMED) < CALMED then return end
        local two = gun.two[1] or { n = 0 }
        local by = two.n < ENOUGH and 0.2 or 0.02
        gun.two[1] = two
        two.at, two.turn = two.at and two.at + (at - two.at) * by or at, mix(two.turn, turn, by)
        two.n = two.n + 1
        if two.n % 32 == 1 then
            two.digits = {}
            for i, j in ipairs(l.digits) do two.digits[i] = J.get_LocalRotation:call(j) end
        end
        two.palm = two.at + two.turn * l.f * PALM
        two.off = aside(two.palm, r.f * PALM, gun.line or r.f * PALM)
        two.on = two.off < 0.22 -- if not, it is for one hand
        if two.n == 1 then
            note("the %s with both hands: the left palm at %.2f %.2f %.2f from the right wrist, %.2f m from the gun%s", gun.called, two.palm.x, two.palm.y, two.palm.z, two.off,
                two.on and "" or ": it is for one hand")
        end
    end
    local function kick()
        shake(RIGHT, 255, 70)
        if H.hold then shake(LEFT, 140, 50) end
    end
    local function shot() -- it has fewer bullets than before
        if not gun then return end
        local loaded = G.left:call(gun.o)
        if loaded and gun.loaded and loaded < gun.loaded and gun.loaded - loaded <= 3 and not (is.IsReload or is.IsChangeBullet) then kick() end
        gun.loaded = loaded
    end
    local function aimed() -- where its shots come out, and how that is turned, if the gun goes by the hand
        if not (H.used and H.points and gun and gun.f and not gun.thrown) then return nil end
        local pos, turn = tip_of(gun)
        if not pos then return nil end
        return pos, gun.fix and (turn * gun.fix):normalized() or turn
    end
    -- The game takes a shot before it puts the gun in the hand of that frame, and by then the gun can be where the character has it: the
    -- next one leaves from where the gun is seen now, and goes where it points.
    local function next_shot()
        local pos, turn = aimed()
        if pos then
            vr.muzzle(gun.o:get_address(), pos, turn)
            gun.was_at, gun.was_turn, gun.was_n = PLACE:call(gun.place), T.get_Rotation:call(gun.place), n
        else vr.muzzle() end
        local times, kind, ours, _, _, at, to = vr.shots()
        if times == shots then return end
        local first = shots == nil
        shots = times
        if first then return end
        if ours then kick() end -- the ones that do not run out too
        H.told = (H.told or 0) + 1
        if H.told <= 40 then
            note("shot %d, of kind %d: %s%s", times, kind, ours and "by the hand" or "as the game says", ours and pos and string.format(", %.2f m from where the gun ends and %.1f degrees from where it points; the flash, %s", (at - pos):length(), angle(to, turn * OUT), H.flashed == n and "from the gun" or "as the game has it") or "")
        end
    end
    -- And so does the flash, with its smoke: they are made there and then, where the gun is. While the game shoots, that is where it was seen.
    local shooting
    try("the flash", function()
        sdk.hook(fn(GUN, "executeFire"), function(args)
            local g = gun
            shooting = nil
            if g and sdk.to_int64(args[2]) == g.o:get_address() then R.fired(g) end
            if not (g and g.was_n and n - g.was_n <= 3 and H.used and H.points) or sdk.to_int64(args[2]) ~= g.o:get_address() then return end
            shooting, H.flashed = { g.place, T.get_LocalPosition:call(g.place), T.get_LocalRotation:call(g.place) }, n
            T.set_Position:call(g.place, g.was_at)
            T.set_Rotation:call(g.place, g.was_turn)
        end, function(ret)
            local s = shooting
            shooting = nil
            if s then
                T.set_LocalPosition:call(s[1], s[2])
                T.set_LocalRotation:call(s[1], s[3])
            end
            return ret
        end)
    end)
    local function take_torch()
        local go = LAMP.on:call(P.cond)
        if not valid(go) then torch = nil return end
        if torch and torch.go == go then return end
        local o = comp(go, APP .. "FlashLight")
        torch = o and { go = go:add_ref(), o = o:add_ref(), place = go:call("get_Transform"):add_ref(), laid = 0, same = 0, at_it = 0 }
    end
    -- The flashlight goes in the left hand in one way too: as the character has it when they are at rest with it. When they aim with a long
    -- gun their hand opens for it, and the game hides the flashlight.
    local function torch_in_hand(wrist, q)
        local place, back, way = torch.place, q:inverse(), P.torch
        if (P.rests or 0) > AT_REST then
            local at, turn = back * (PLACE:call(place) - wrist), (back * T.get_Rotation:call(place)):normalized()
            torch.same = torch.was_so and (at - torch.was_so):length() < STILL and apart(turn, torch.was_turned) < 0.5 and torch.same + 1 or 0
            torch.was_so, torch.was_turned = at, turn
            if torch.same >= SAME and not way.at then
                way.at, way.turn, way.digits = at, turn, {}
                for i, j in ipairs(P.arms[LEFT].digits) do way.digits[i] = P.was.digits[i] or J.get_LocalRotation:call(j) end
                note("the flashlight lies in the left hand as the character has it now: %.4f %.4f %.4f m from the wrist, turned %.4f %.4f %.4f %.4f", at.x, at.y, at.z, turn.w, turn.x, turn.y, turn.z)
            end
        else torch.same, torch.was_so = 0, nil end
        if not way.at then return end
        P.was.torch = { torch.go, place, T.get_LocalPosition:call(place), T.get_LocalRotation:call(place) }
        T.set_Position:call(place, wrist + q * way.at)
        T.set_Rotation:call(place, (q * way.turn):normalized())
    end
    local function lay(a, wrist, q, front) -- the flashlight on the fist, with its light to where the hand points. front: to where it goes now
        local place, palm = torch.place, wrist + q * a.f * PALM
        P.was.torch = P.was.torch or { torch.go, place, T.get_LocalPosition:call(place), T.get_LocalRotation:call(place) }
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
        local wrist, q = J.get_Position:call(a.wrist), J.get_Rotation:call(a.wrist)
        local held = is.TakeFlashLight and not P.away -- for the game it is in that hand with the gun in both too, but there nobody sees it
        if held and not is.IsSwitchLight then torch_in_hand(wrist, q) end
        local lens, turn = EX.pos:call(joint), EX.turn:call(joint)
        held = held and (lens - wrist):length() < 0.3
        if held and not is.IsSwitchLight then
            if not torch.axis then -- the light comes out of the end that is out of the hand
                local out = lens - (wrist + q * a.f * PALM)
                local k, how = closest(turn, out:normalized())
                local sure = how > 0.75 and out:length() > 0.025
                torch.tries = (torch.tries or 0) + 1
                if sure or torch.tries > 30 then
                    if not sure then k, how = closest(turn, T.get_Rotation:call(body.place) * OUT) end -- or that goes to the front
                    torch.axis = k
                    note("the flashlight: the light comes out of its %s (%.2f), %.1f cm from the hand, %.0f degrees from the fingers", AXIS[k], how, 100 * out:length(), angle(q:inverse() * (turn * AXES[k]), a.f))
                end
            end
        end
        local points = CHOICE.torch and held and torch.axis and a.mode == "hand" and P.left_to
        torch.laid = held and max(0, min(1, torch.laid + (points and 1 or -1) / SWAP)) or 0
        if torch.laid > 0 then
            lay(a, wrist, q, turn * AXES[torch.axis])
            lens, turn = EX.pos:call(joint), EX.turn:call(joint)
        end
        local from, to = held and lens or nil, nil
        if held then to = a.mode ~= "game" and torch.axis and turn * AXES[torch.axis] or nil
        elseif P.away then -- the hand that had it is at the gun: the light goes with that one
            local tip, ahead = aimed()
            if tip then from, to = tip + ahead * UNDER, ahead * OUT end
        end
        if not held and not to then to = v.gaze * FRONT end
        if not to then return end
        if from then T.set_Position:call(place, from) end
        T.set_Rotation:call(place, vr.facing(to * -1, TOP)) -- as the game does it with where it has to go, the light comes out of the back of the lamp, of its -z
        local whose = lit and (held and "the hand" or P.away and gun and "the " .. gun.called) or nil -- for the report: whether there is light, wherever it goes
        torch.at_it = whose and torch.goes == whose and torch.at_it + 1 or 0
        torch.goes = whose
        if torch.at_it ~= 20 then return end
        H.lights = (H.lights or 0) + 1
        if H.lights <= 40 then note("the light goes with %s: %s. Of what can be seen, the game says %x and gets %x", whose, lamp:call("get_Draw") == true and "it is drawn" or "IT IS NOT DRAWN", torch.said or 0, torch.shows or 0) end
    end

    ---------------------------------------------------------------- ammunition by hand
    -- The game asks a gun to load in the same way when the character does it, and the gun does its part by itself: it moves, it sounds and,
    -- in the middle of that, what there was room for goes in. The arms of the character have nothing to do with it.
    local function at_what(l) return l.tree and tostring(LOADS.at:call(l.tree, 0)) or "" end -- what the gun is at
    local function hurry(l, times) if l.moves then LOADS.faster:call(l.moves, l.speed * times) end end
    local function loaded(how) -- it is over
        local l = loading
        loading = nil
        if not l then return end
        try("pace of the gun", function()
            if not valid(l.gun.go) then return end
            hurry(l, 1)
            H.loadings = (H.loadings or 0) + 1
            if H.loadings <= 40 then note("the %s %s: %d more in it, in %d frames. What it was at: %s", l.gun.called, how, (G.left:call(l.gun.o) or 0) - l.had, n - l.n, l.went) end
        end)
    end
    local function load_gun()
        local tree, moves = LOADS.tree:call(gun.o), LOADS.moves:call(gun.o)
        local l = { gun = gun, n = n, changed = n, had = G.left:call(gun.o) or 0, tree = tree and tree:add_ref(), moves = moves and moves:add_ref(), speed = moves and LOADS.speed:call(moves) or 1, asks = true, steps = 0 }
        l.at, l.has, l.round = at_what(l), l.had, l.had
        l.from, l.went = l.at, l.at
        hurry(l, QUICK)
        loading = l
        shake(LEFT, 200, 60)
        shake(RIGHT, 140, 60)
    end
    function H.ask() -- more than once in a frame: the gun forgets it unless it is right before it looks
        local l = loading
        if not (P and P.equip) then return end
        if l and l.asks and n - l.changed <= ASKS then LOADS.ask:call(P.equip) end
        R.ask(P.equip)
    end
    local function keep_loading()
        local l = loading
        if not l then return end
        if l.gun ~= gun or is.IsReload or is.IsEvent or is.IsJack then return loaded("stops") end
        local at, has = at_what(l), G.left:call(gun.o) or 0
        if at ~= l.at then -- it can be at something else before: a shot
            l.steps = l.steps + 1
            if l.steps <= 12 then l.went = string.format("%s, %s after %d", l.went, at, n - l.n) end
            if l.asks then l.from = l.at end
            l.at, l.changed, l.asks = at, n, l.asks and not at:lower():find("reload")
        end
        if has > l.has then
            if l.has == l.had then hurry(l, THEN) end
            shake(RIGHT, 140, 35)
            l.has, l.changed, l.asks = has, n, false
        end
        local rests = l.steps > 0 and not l.asks and at == l.from -- as before it began
        if has <= l.had then
            if not rests and n - l.changed <= (l.steps > 0 and BRINGS or STARTS) then return end
            LOADS.put:call(gun.o, -1)
            return loaded("does not do it by itself")
        end
        if is.IsAttack and not l.enough then -- one by one: the player does not wait for all of them
            l.enough = true
            LOADS.enough:call(gun.o)
        end
        if rests and not l.enough and has > l.round and (LOADS.room:call(gun.o) or 0) > 0 then l.asks, l.changed, l.round = true, n, has -- one each time that it is asked: another one
        elseif rests or n - l.changed > STARTS or n - l.n > 1800 then loaded("loads") end
    end
    local function belt(v, palm, gap, free, grip, pressed, armed) -- palm: the left one. gap: from there to the gun. free: that gun can be loaded now. armed: there is a gun that is loaded from there
        local down, off, at = v.at.y - palm.y, level(palm - v.at):length(), v.face:inverse() * (palm - v.from)
        local there = down > BELT[1] and down < BELT[2] and off < BELT[3] and gap > INTO + 0.05 -- if not, the grip is for the gun
        if free and there and (not P.there or pressed or n % 15 == 0) then P.room = LOADS.room:call(gun.o) or 0 end
        local some, parts = free and there and P.room > 0, R.by_parts(gun)
        local ready, waits = false, false
        if free and there then ready, waits = R.takes(gun, some, P.spare) end
        if waits and not P.ready and not P.clip then shake(LEFT, 70, 20) end
        P.there, P.ready = free and there, waits
        if P.clip and not (free and grip and P.clip.gun == gun) then
            if P.clip.gun == gun then try("it falls", R.drop, gun) end
            P.clip = nil
        end
        if P.clip then
            P.clip.off = P.clip.off or (at - P.clip.at):length() > OFF_BELT
            if P.clip.off and gap < INTO and not parts then
                P.clip = nil
                load_gun()
            end
        elseif pressed and down > BELT[1] - 0.12 then
            if ready then
                P.clip = { at = at, gun = gun, n = n }
                shake(LEFT, 130, 40)
            elseif free and there then
                shake(LEFT, 60, 15)
                R.none(gun)
            end
            H.belts = (H.belts or 0) + 1
            if H.belts <= 40 then note("the left hand %s, %.2f m under the eyes and %.2f m from them, %.2f m from the gun%s", ready and string.format("takes ammunition: there is room for %d", P.room) or free and there and "finds no ammunition for this gun, or no room" or "closes near the belt", down, off, gap, P.spare and string.format("; %.0f more in the bag", P.spare) or "") end
        end
        H.loads = P.clip ~= nil or armed and there -- with nothing to take too: the grip does not take the knife out there
    end

    -- What the left hand takes is in it as the character has it there when they load the gun, if that is known. If not, a magazine as the butt of
    -- the gun is in the right one, seen in a mirror: against the palm; and a shell inside of the fist.
    local function in_left(v) return mirrored(P.arms[LEFT], P.arms[RIGHT], v) end
    local function bring(own, mid, up, grip) -- where a part of the gun goes, and how it is turned. own: how it is in the gun; mid: from there to what is in the middle of the hand, in the axes of the gun; up: how it is turned in the fist; grip: see core/reload.lua
        local l = P.arms[LEFT]
        local w, q = l.free and l.w or l.got, l.free and l.wq or l.turn
        if grip then return w + q * grip.at, (q * grip.turn):normalized() end
        local turn = vr.facing(in_left(gun.its_turn * OUT), in_left(gun.its_turn * TOP)) -- of a gun in that hand
        if up then turn = turn * up end
        return w + q * ((up and l.f * PALM + l.n * GRASP or in_left(gun.its_at)) - (mid and turn * mid or V3(0, 0, 0))), (q * turn * own):normalized()
    end
    local function take_magazine() -- while it takes ammunition
        local j = gun.magazine
        if not j or J.get_Valid:call(j) ~= true then return end
        P.was.magazine = P.was.magazine or { j, J.get_LocalPosition:call(j), J.get_LocalRotation:call(j) }
        J.set_LocalPosition:call(j, P.was.magazine[2])
        J.set_LocalRotation:call(j, P.was.magazine[3])
        local own, k = T.get_Rotation:call(gun.place):inverse() * J.get_Rotation:call(j), gun.k or {}
        local at, turn = bring(own, k.mid, k.up, gun.grip)
        J.set_Position:call(j, at)
        J.set_Rotation:call(j, turn)
    end
    local function fist() -- the fingers of the left hand, closed as those of the right one are around the butt
        local m = P.mirror
        if not (m and gun and gun.mine) then return nil end
        local out = {}
        for i, j in pairs(m.with) do out[i] = (m.before[i] * mirrored_turn(P.arms[LEFT], P.arms[RIGHT], J.get_LocalRotation:call(j)) * m.after[i]):normalized() end
        return out
    end

    ---------------------------------------------------------------- the knife
    local function swing(v, tip, dt) -- tip: a place of it. What goes fast cuts, and each time that it turns back it is another cut
        local at, s = v.face:inverse() * (tip - v.from), P.swing
        if not s then P.swing = { at = at, fast = 0, slow = 0, wait = 0 } return end
        local by = at - s.at
        local speed = by:length() / max(0.004, dt)
        s.at = at
        if speed > CUTS then s.fast, s.slow = s.fast + 1, 0 else s.fast, s.slow = 0, s.slow + dt end
        if s.way then
            if s.fast > 0 and by:dot(s.way) < 0 then s.way, s.wait = nil, 2
            elseif s.slow > GOES_ON then s.way = nil
            elseif s.fast > 0 then s.way = mix(s.way, by:normalized(), 0.3) end
        elseif s.wait > 0 then s.wait = s.wait - 1
        elseif s.fast >= 2 then
            s.way = by:normalized()
            shake(RIGHT, 70, 25)
            H.swings = (H.swings or 0) + 1
            if H.swings <= 20 then note("the %s cuts, at %.1f m/s", knife.called, speed) end
        end
        H.cuts = s.way ~= nil
    end
    try("the knife", function() -- in each frame the game looks whether the character is in the middle of a blow, and of which one
        sdk.hook(fn(APP .. "survivor.Equipment", "checkActiveMeleeAttack"), function(args)
            thread.get_hook_storage().ours = H.cuts and knife ~= nil and P ~= nil and P.equip ~= nil and sdk.to_int64(args[2]) == P.equip:get_address()
        end, function(ret)
            if thread.get_hook_storage().ours and sdk.to_int64(ret) & 0xffffffff == 0xffffffff then return sdk.to_ptr(0) end
            return ret
        end)
        sdk.hook(fn(KNIFE, "onHitAttack"), function(args)
            if not (H.cuts and knife) or sdk.to_int64(args[2]) ~= knife.o:get_address() then return end
            shake(RIGHT, 255, 60)
            H.hits = (H.hits or 0) + 1
            if H.hits <= 20 then note("the %s hits something", knife.called) end
        end, function(ret) return ret end)
    end)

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

    ---------------------------------------------------------------- from one gun to another
    -- The player asks for another gun, and the character would put this one away and take that one out, with arms that are not where theirs are
    -- here. The game can do without that: it changes them there and then, as when the inventory is closed. The knife and what is thrown are left to it.
    local function change()
        local e = P.equip
        if not e or CHANGE.waits:call(e) ~= true then P.waits = nil return end
        P.waits = (P.waits or 0) + 1
        if loading or is.IsJack or is.IsEvent or is.IsAttack or is.IsReload or is.IsPumpAction or is.IsChangeBullet or is.IsKnifeAction or is.IsSupportHold then return end
        local to, has, second = CHANGE.main:call(e), EQUIPPED:call(e), SECOND:call(e)
        if CHANGE.asks:call(e) ~= to or has and has == second then return end
        if to ~= NOTHING and not CHANGE.gun:call(e) then return end -- the game still has to make it. If it takes long, it is the character who gets it
        CHANGE.now:call(e)
        H.changes = (H.changes or 0) + 1
        if H.changes <= 40 then
            has = EQUIPPED:call(e)
            note("another gun at once, %d frames after it was asked for: %s", P.waits - 1, has and tostring(has:call("get_GameObject"):call("get_Name")) or "nothing")
        end
        P.waits = nil
    end
    try("the four directions", function() -- once they are read, and before the character gets the order to change it
        sdk.hook(fn(APP .. "survivor.player.PlayerActionOrderer", "updateShortcut"), function() end, function()
            if H.used and P and P.equip and room[RIGHT].gone and room[RIGHT].gone <= GONE then try("another gun", change) end
        end)
    end)

    ---------------------------------------------------------------- every frame
    local function character()
        if not body then P = nil return nil end
        if not (P and P.of == body) then
            loaded("is not theirs any more")
            give_back_guns()
            guns, torch = {}, nil
            P = bones(body) or { of = body, none = true, arms = {} }
            local who = tostring(body.go:call("get_Name"))
            usual[who], torches[who] = usual[who] or {}, torches[who] or {}
            P.usual, P.torch = usual[who], torches[who]
            if P.none then note("this character does not have the arms that it takes") end
        end
        return not P.none and J.get_Valid:call(P.arms[RIGHT].wrist) == true and P or nil
    end
    function H.back()
        local p = P
        if not (p and p.was) then return end
        local was = p.was
        p.was = nil
        try("parts back", R.back)
        try("body back", function()
            if J.get_Valid:call(p.arms[RIGHT].wrist) ~= true then return end
            for i, a in ipairs(p.arms) do for k, j in ipairs(a.joints) do J.set_LocalRotation:call(j, was[i][k]) end end
            for i, q in ipairs(was.digits) do J.set_LocalRotation:call(p.arms[LEFT].digits[i], q) end
            if p.base then
                J.set_LocalPosition:call(p.base, was.pos)
                J.set_LocalRotation:call(p.base, was.turn)
            end
        end)
        if was.weapon then try("gun back", unpin, p, was.weapon) end
        if was.magazine then try("magazine back", function()
            local j, pos, turn = table.unpack(was.magazine)
            if J.get_Valid:call(j) == true then J.set_LocalPosition:call(j, pos) J.set_LocalRotation:call(j, turn) end
        end) end
        if was.torch then try("flashlight back", function()
            local go, place, pos, turn = table.unpack(was.torch)
            if valid(go) then T.set_LocalPosition:call(place, pos) T.set_LocalRotation:call(place, turn) end
        end) end
    end
    local lamp_back                      -- the flashlight as the game has it, if it is not in the hand because of the gun
    function H.leave()
        H.back()
        if H.used then log.info("the arms are the game's") end
        if P and P.away then try("the flashlight", lamp_back) end
        H.used, H.hold, H.near, H.throws, H.aims, H.loads, H.cuts, H.points = false, false, false, false, false, false, false, nil
        vr.muzzle()
        loaded("stops")
        give_back_guns()
        knife, R.gun = nil, nil
        try("only the gun", R.leave)
        holsters.leave()
        if P then
            for _, k in ipairs({ "turn", "twist", "walks", "holds", "raised", "grips", "clip", "swing", "there", "ready", "mine", "palm_was", "rest", "at_gun", "pace", "seeks", "away", "apart", "waits", "rests" }) do P[k] = nil end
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
        if seen(RIGHT) then try("another gun", change) end
        take_gun(seen(RIGHT))
        local second = P.equip and SECOND:call(P.equip)
        local blade = knife ~= nil or second ~= nil and second:get_type_definition():is_a(KNIFE)
        H.throws = is.IsSupportHold and not blade
        -- The game's arms: a film, a throw, a blow. But not to have a knife out, which is what the player does with theirs.
        local its = H.throws or is.IsKnifeAction and not blade or is.IsJack or is.IsEvent or is.IsAttack and not gun
        local on_gun = is.IsReload or is.IsPumpAction or is.IsChangeBullet
        P.holds = is.IsHold and gun and not (on_gun or is.IsChangeWeapon or its) and (P.holds or 0) + 1 or 0
        local opens = is.IsHold and not (gun and gun.size == "short" and torch and (torch.said or 0) & TORCH ~= 0) -- that hand is for the gun too, and has not the flashlight as at rest
        P.rests = is.IsLight and is.TakeFlashLight and not (P.away or is.IsSwitchLight or opens or is.IsAttack or on_gun or is.IsChangeWeapon or its) and (P.rests or 0) + 1 or 0 -- with the flashlight in the hand
        hold_gun(v, its)
        if knife then hang(knife) end
        if is.IsAttack or on_gun then P.shaken = n end
        if P.holds > 0 then learn(gun_to_left, gun_to_left_turn) end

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
        -- Where the right one puts the guns away: its grip is for that there.
        local spot, gone = room[RIGHT].pos, room[RIGHT].gone
        if not (CHOICE.holster and spot and try("holsters", function()
            local done = holsters.frame({ v = v, trunk = trunk, palm = v.from + v.face * (v.back * (spot - here.pos)), seen = gone == 0, grip = (S.buttons or 0) & TAKES_OUT ~= 0 and not S.quiet, gun = gun and gun.called, both = H.hold, bag = bag(), cond = P.cond, dt = dt,
                free = not (its or on_gun or is.IsChangeWeapon or loading or P.clip) })
            if done then -- it is in the hand from this frame on
                change()
                take_gun(seen(RIGHT))
                hold_gun(v, its)
                if right then rq = vr.facing(ra, ru) * (gun and gun.rest or r.rest) end
            end
            return true
        end)) then holsters.leave() end
        -- The left hand takes the gun when it is near where the game has it to aim, and with its grip pressed it stays. A long gun goes
        -- from one hand to the other. If it has not been seen yet where that hand goes, the character aims: then it is.
        local grip = (S.buttons or 0) & GRIP ~= 0
        local pressed = grip and not P.grip
        local two, held, near, seek = gun and gun.two[1], false, false, false
        local want = right and left and lp - (rp - rq * r.f * PALM)
        local gap = want and gun and aside(rq:inverse() * want, r.f * PALM, gun.line or r.f * PALM) or 9 -- from the left palm to the gun
        if not try("ammunition", function()
            keep_loading()
            H.loads = false
            local armed = CHOICE.load ~= "button" and right and gun ~= nil and gun.mine and gun.f ~= nil
            if armed and (pressed or P.spare_of ~= gun or n % 15 == 0) then P.spare, P.spare_of = try("spare", spare), gun end
            if left then belt(v, lp, gap, armed and not (on_gun or is.IsChangeWeapon or loading or H.hold), grip, pressed, armed) else P.clip = nil end
            return true
        end) then loading, P.clip, H.loads = nil, nil, false end
        if not (knife and right and try("knife", function() swing(v, rp + ra * BLADE, dt) return true end)) then P.swing, H.cuts = nil, false end
        -- The gun by its parts: the left hand can be at one of them, and then it does not hold the gun.
        local pull, at_it = (S.buttons or 0) & TRIGGER ~= 0, false
        local shoots = pull and not P.pull
        P.pull = pull
        R.gun = right and gun and gun.mine and gun.f and R.by_parts(gun) and gun or nil
        if R.gun then
            local turn = room[RIGHT].turn
            local turns = P.turn_was and 2 * math.acos(min(1, abs((P.turn_was:inverse() * turn).w))) / max(0.004, dt) or 0
            P.turn_was = turn
            local ok, is_at_it = pcall(R.frame, gun, { palm = left and lp or nil, seen = seen(LEFT), grip = grip, pressed = pressed, other = two and two.on and rp + rq * (two.palm - r.f * PALM) or nil, held = H.hold, clip = P.clip, left = G.left:call(gun.o) or 0,
                loads = is.IsReload, turns = turns, shoots = shoots, spare = P.spare, dt = dt })
            if not ok then
                failed("reload", is_at_it)
                R.fails = (R.fails or 0) + 1
                R.off = R.fails >= 5
            end
            at_it = ok and is_at_it
            if R.used(gun) then P.clip = nil end
            local button, ready = (S.buttons or 0) & LOADS_IT ~= 0 and not S.quiet, P.clip ~= nil and gun.k.kind ~= "shells" -- the new one is in the hand: that button makes room for it
            P.mine = ready or P.mine and button -- until it is let go of
            if button and not P.button and (CHOICE.load == "manual" or ready) and not on_gun then R.button(gun, P.clip ~= nil) end
            P.button = button
            if shoots and R.shut(gun) then
                H.click()
                shake(RIGHT, 70, 20)
                R.stuck(gun)
            end
        end
        if at_it and not P.at_it and not grip then shake(LEFT, 60, 15) end -- there is something to take
        P.at_it = at_it
        local asks = R.gun ~= nil and R.asks(gun) -- the gun waits for something else of that hand
        local at_gun = want and rq:inverse() * want or nil
        local speed = at_gun and P.at_gun and (at_gun - P.at_gun):length() / max(0.004, dt) or 9
        P.at_gun, P.pace = at_gun, (P.pace or 1) + (min(1, speed) - (P.pace or 1)) * 0.35
        local function rests(there) -- whether the left hand has been still long enough where it holds the gun
            P.rest = there and (P.pace < SLOW and (P.rest or 0) + dt or min(P.rest or 0, 0)) or 0
            return P.rest >= RESTS and not asks
        end
        if at_it or P.clip then P.rest = -BUSY end
        if at_it then near, P.grips = true, nil
        elseif want and gun and not P.clip then
            if not two then
                near = gap < NEAR and not on_gun
                if pressed then P.grips = near end
                P.seeks = near and not asks and (P.seeks or P.grips or rests(near)) or nil -- until the character has shown it
                seek = P.seeks ~= nil
            elseif two.on then
                local is_at, long = rq * two.palm, two.palm:length() > LONG
                local size = is_at:length()
                local off, along = (is_at - want):length(), want:dot(is_at) / size
                near = off < REACH and not on_gun
                if pressed then P.grips = near or H.hold end
                local firm = P.grips or on_gun and H.hold -- while the character pumps it or loads it, both hands stay where they are
                if long and H.hold then held = angle(is_at, want) < (firm and 75 or 40) and abs(size - want:length()) < (firm and 0.5 or 0.25)
                else
                    if long and along > 0.6 * size and along < 1.35 * size then off = beside(want, is_at * (1 / size)):length() end -- anywhere on its front
                    held = off < (firm and (H.hold and PULL or REACH) or H.hold and not asks and LOOSE or NEAR) and (H.hold or not on_gun)
                end
                if not H.hold and not firm then held = rests(held) end
                if held and long then rq = vr.between(is_at, want) * rq end
            end
        elseif right and gun and H.hold then held = two ~= nil and two.on end -- it reloads, or the left hand is out of sight: it stays
        if not grip then P.grips = nil end
        P.grip = grip
        if held ~= H.hold then
            if two and two.on and two.palm:length() > LONG then ease(r) end
            if held then shake(LEFT, 90, 25) end
            H.takes = (H.takes or 0) + 1
            if H.takes <= 40 then note("the left hand %s the %s", held and "takes" or "lets go of", gun and gun.called or "gun") end
        end
        H.hold, H.near = held, near
        to_mode(r, right and "hand" or "game")
        local part, part_at, part_f, part_u = R.hand(R.gun)
        to_mode(l, part == "slide" and "slide" or right and (on_gun or held or not left and is.IsHold and gun) and "gun" or left and "hand" or "game")
        local wrist, wrist_turn
        if right then
            wrist, wrist_turn = go(r, v, rp - rq * r.f * PALM, rq, pole(RIGHT, ru)), r.turn
            H.points = rq * (gun and gun.f or r.f)
        else
            wrist, wrist_turn = go(r, v, r.w, r.wq, pole(RIGHT, TOP)), r.free and r.wq or r.turn
            H.points = nil
        end
        carry(gun or knife, wrist, wrist_turn)
        -- The player looks along the gun: the character aims too.
        local limit = HIGH_GUN[P.raised and 2 or 1]
        local high = CHOICE.raise and right and gun ~= nil and v.at.y - rp.y < limit[1] and angle(H.points, v.gaze * FRONT) < limit[2]
        P.change = high ~= (P.raised == true) and (P.change or 0) + 1 or 0
        if P.change > (high and 6 or 30) or not (right and gun) then P.raised, P.change = high, 0 end
        -- With a long gun, the first time that the flashlight is on: until it is known how it goes in the hand, they do not aim.
        local shows = P.raised and lit and not (P.away or P.torch.at or pull) and gun ~= nil and gun.size == "long" and (P.torch.waits or 0) < LETS_SEE
        if shows then P.torch.waits = (P.torch.waits or 0) + 1 end
        H.aims = P.raised == true and not shows or seek
        -- The left hand.
        if l.mode == "slide" then -- over it, and turned as much as it can to how the player has theirs
            local its = (wrist_turn * gun.its_turn):normalized()
            local q = vr.facing(its * part_f, its * part_u) * l.rest
            if lq then q = q:slerp(lq, LEAN / max(LEAN, apart(q, lq))):normalized() end
            go(l, v, wrist + wrist_turn * gun.its_at + its * part_at - q * (l.f * PALM + l.n * GRASP), q, pole(LEFT, TOP))
        elseif l.mode == "gun" then
            local at, turn = gun_to_left, gun_to_left_turn
            if two and not on_gun then at, turn = two.at, two.turn end
            if part == "pump" then at = at + gun.its_turn * part_at end
            if l.works ~= on_gun and l.swap == 0 then ease(l) end -- a reload starts, or is over
            go(l, v, wrist + wrist_turn * at, wrist_turn * turn, pole(LEFT, TOP))
        elseif l.mode == "hand" then go(l, v, lp - lq * l.f * PALM, lq, pole(LEFT, lu))
        else go(l, v, l.w, l.wq, pole(LEFT, TOP)) end
        l.works = on_gun
        if P.clip and not R.gun then try("magazine", take_magazine) end
        -- A hand that is at the gun, or takes something to it, has no room for the flashlight: nobody sees it, and the gun has its light until then.
        local taken = H.hold or P.clip ~= nil or l.mode == "slide" or seek
        P.apart = taken ~= (P.away == true) and (P.apart or 0) + 1 or 0
        if P.apart > (taken and TAKEN or FREE) and not (its or on_gun or is.IsChangeWeapon) then P.away, P.apart = taken, 0 end
        -- Its fingers: around the gun, if the game does not have them there; in a fist, with what it has taken or if the player closes it.
        local open, to = two and two.digits, nil
        if P.clip then to = gun.grip and gun.grip.digits or gun.k and gun.k.up and fist() or open or fist()
        elseif l.mode == "slide" then to = open or fist()
        elseif l.mode == "gun" then to = not on_gun and P.holds <= HOLDING and open or nil
        elseif l.mode == "hand" and is.TakeFlashLight and not P.away then to = P.torch.digits
        elseif l.mode == "hand" and grip then to = fist() end
        l.curl = max(0, min(1, (l.curl or 0) + (to and 1 or -1) / SWAP))
        if l.curl > 0 then
            if l.curl * SWAP < 1.5 and to then l.grasp = {} end
            for i, j in ipairs(l.digits) do
                local q, was = J.get_LocalRotation:call(j), l.grasp[i]
                if to and to[i] then was = was and was:slerp(to[i], 0.25):normalized() or to[i] l.grasp[i] = was end -- from one way of closing to another, little by little
                P.was.digits[i] = q
                J.set_LocalRotation:call(j, q:slerp(was or q, l.curl))
            end
        end
        shot()
    end
    function H.doing() -- for the part that reads the controllers
        if not H.used or H.throws then return 0 end
        return vr.DO_HANDS | ((H.hold or H.near or H.loads) and vr.DO_HOLD or 0) | (H.points and gun and vr.DO_GUN or 0) | (H.aims and vr.DO_AIM or 0) | (is.IsHold and is.EnableAttack and vr.DO_READY or 0) | (R.gun and R.shut(R.gun) and vr.DO_SHUT or 0)
            | (R.gun and (CHOICE.load == "manual" or P.mine) and vr.DO_LOAD or 0) | (holsters.at and vr.DO_HOLSTER or 0)
    end
    -- The flashlight: the game takes it out where it is dark, and puts it away where it is not. What the player asks for goes before that:
    -- on, it stays, and off too, until it gets dark another time. It does not go away and come back by the arms of the character: while
    -- they aim they never get to it. This is asked in a menu as well, or else the game would put it away there. For the game there are three
    -- things: that it is asked for, which is how the character stands and holds the gun, that it is in the hand, and that there is light.
    -- With the left hand at the gun, the first one is not so. The other two are, always together: a flashlight that is put away is not
    -- drawn, and its light, which hangs from it, is not either.
    local want, whose, light_seen, dark_for, button = nil, nil, false, 0, nil
    local own, other_for, said = nil, 0, nil -- what the game would do, and for how many frames that has been something else; and whether the character was told to stand as with it
    local function has_lamp() return valid(LAMP.on:call(P.cond)) end
    function lamp_back()
        if not (lit and valid(P.go) and has_lamp()) or IS.IsLight:call(P.cond) == true or IS.OnFlashLight:call(P.cond) ~= true then return end
        vr.lamp(P.cond:get_address(), true)
        RELIGHT:call(P.cond)
    end
    local function click()
        button = button or sdk.create_instance(CLICK):add_ref()
        button:set_field("<Condition>k__BackingField", P.cond)
        button:call("set_IsCallSound", false)
        button:call("callSwitchLightSound")
    end
    function H.click() if P and P.cond then click() end end
    function H.report() -- how everything is, for the report
        if not P then return "nobody" end
        local does = {}
        for k, yes in pairs(is) do if yes then does[#does + 1] = k:gsub("^Is", "") end end
        table.sort(does)
        local where = {}
        for i, r in ipairs(room) do where[i] = not r.gone and "never seen" or string.format("%.2f %.2f %.2f%s", r.pos.x, r.pos.y, r.pos.z, r.gone == 0 and "" or ", not seen for " .. r.gone .. " frames") end
        local at, turn = aimed()
        local front = turn and turn * OUT
        local own = body and PLACE:call(body.place)
        return string.format("hands: %s; the left one %s, at %s; the right one %s, at %s; %s%s%s%s; the character, at %s: %s", H.used and "of the player" or "of the game", P.arms[LEFT].mode, where[LEFT], P.arms[RIGHT].mode, where[RIGHT],
            gun and gun.called or "no gun", at and string.format(", its end at %.2f %.2f %.2f, to %.2f %.2f %.2f", at.x, at.y, at.z, front.x, front.y, front.z) or "", gun and ", loaded " .. R.report(gun) or "", H.hold and ", with both hands" or "", own and string.format("%.2f %.2f %.2f", own.x, own.y, own.z) or "nowhere", table.concat(does, " "))
    end
    function H.lamp(asked)
        if not (P and P.cond) then return end
        if whose ~= P then whose, want, lit, own, said = P, nil, nil, nil, nil end
        if not H.used or not has_lamp() then lit, said = nil, nil elseif lit == nil then lit, other_for = is.OnFlashLight, 0 end
        local was = lit
        if asked and lit ~= nil and not P.clip then -- with ammunition in that hand, the finger only closes
            lit = not lit
            want, light_seen, dark_for = lit, false, 0
            shake(LEFT, 90, 25)
            H.lamps = (H.lamps or 0) + 1
            if H.lamps <= 40 then note("the player wants the flashlight %s; it was %s and %s", want and "on" or "off", is.TakeFlashLight and "in the hand" or "put away", is.OnFlashLight and "on" or "off") end
        end
        if want == false and own ~= nil then
            light_seen = light_seen or not own
            dark_for = own and light_seen and dark_for + 1 or 0
            if dark_for > 60 then want = nil end
        end
        if lit ~= nil and own ~= nil then -- as the game would do it by itself. The edge of a dark place is not a reason to go on and off
            other_for = own ~= lit and other_for + 1 or 0
            if want == nil and other_for > (own and DARK or BRIGHT) then
                lit, other_for = own, 0
                H.by_itself = (H.by_itself or 0) + 1
                if H.by_itself <= 40 then note("the flashlight goes %s by itself", lit and "on" or "off") end
            end
        end
        local busy = is.IsSwitchLight or is.IsEvent or is.IsJack -- the character is at something: as they have it
        local out = lit and not P.away
        if lit == nil then own = vr.lamp(P.cond:get_address(), want) return end
        if busy then own = vr.lamp(P.cond:get_address(), is.IsLight) return end
        own = vr.lamp(P.cond:get_address(), out)
        local as_it_was = said == out and was == lit
        said = out
        if is.IsLight == out and is.TakeFlashLight == lit and is.OnFlashLight == lit then return end
        if is.IsLight ~= out then RELIGHT:call(P.cond) end -- the three as it is told
        LIT.taken:call(P.cond, lit)
        LIT.on:call(P.cond, lit)
        is.IsLight, is.OnFlashLight, is.TakeFlashLight = out, lit, lit
        if was ~= lit then return try("the click", click) end
        if not as_it_was then return end
        H.relit = (H.relit or 0) + 1
        if H.relit <= 20 or H.relit % 500 == 0 then note("the game had the flashlight in another way: it is %s again, %d times so far", lit and "on" or "off", H.relit) end
    end
    -- In each frame the movement of the character says what can be seen of what they carry. When they aim with a long gun, the flashlight
    -- cannot, and there are movements that put out its light. Here it is seen while it is in the hand of the player, and its light always.
    local SHOWN, NOW = "<DisplayControlTarget>k__BackingField", "<Current>k__BackingField"
    try("what is seen of the flashlight", function()
        sdk.hook(fn(APP .. "FlashLight", "updateDrawLight"), function(args)
            local mine = thread.get_hook_storage()
            mine.shown = nil
            if not (lit and H.used and torch and P and P.equip) or is.IsEvent or is.IsJack or sdk.to_int64(args[2]) ~= torch.o:get_address() then return end
            local shown = P.equip:get_field(SHOWN)
            local what = shown and shown:get_field(NOW)
            if not what then return end
            mine.shown, mine.what = shown, what
            torch.said, torch.shows = what, P.away and what & ~TORCH | SOURCE or what | TORCH | SOURCE
            shown:set_field(NOW, torch.shows)
        end, function(ret)
            local mine = thread.get_hook_storage()
            if mine.shown then
                mine.shown:set_field(NOW, mine.what)
                mine.shown = nil
            end
            return ret
        end)
    end)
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
        if P.was.weapon and gun then
            set_in_hand()
            if gun.child then carry(gun, J.get_Position:call(P.arms[RIGHT].wrist), J.get_Rotation:call(P.arms[RIGHT].wrist)) end
        end
    end
    local function ended() -- where the arms are, after everything that the game does with them
        for i, a in ipairs(P.arms) do
            if not a.free and a.got then
                local off = (J.get_Position:call(a.wrist) - a.got):length()
                worst[i] = max(worst[i], off)
                if off > 0.02 then put(a) H.fought = (H.fought or 0) + 1 end -- something of the game was after it
            end
        end
        try("the gun in the hand", strays)
        local _, turn = aimed()
        if turn and P.arms[RIGHT].swap == 0 and gun.seen > 30 and not (is.IsReload or is.IsChangeWeapon or is.IsChangeBullet or is.IsPumpAction or loading) then worst[3] = max(worst[3], angle(turn * OUT, H.points)) end
    end
    function H.settle(v)
        if not (H.used and P and P.was) then return end
        ended()
        if P.clip and P.was.magazine then try("magazine", take_magazine) end
        if gun and R.gun == gun then try("its parts", R.pose, gun, P.clip, bring) end
        try("its movements", R.study)
        next_shot()
        light(v)
        if n % 900 == 0 then
            note("hands: left %s, right %s; the wrists end %.1f and %.1f cm from their place at most, the gun %.1f degrees from where the hand points; moved again %d times", P.arms[LEFT].mode, P.arms[RIGHT].mode, 100 * worst[1], 100 * worst[2], worst[3], H.fought or 0)
            worst[1], worst[2], worst[3] = 0, 0, 0
        end
    end
    function H.aim()
        local at, turn = aimed()
        if not at then return nil end
        local front = turn * OUT
        local to = G.tip:call(gun.o) - at -- where what it points at is: of the frame before
        local far = to:length()
        if far < 0.1 or to:dot(front) < 0.9 * far then far = gun.far or 10 end
        far = max(0.7, min(30, far))
        gun.far = gun.far and gun.far + (far - gun.far) * 0.4 or far
        return at + front * gun.far
    end

    function H.through(spot, eyes) return sights.through(gun, spot, eyes) end
    function H.close() sights.back() end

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
