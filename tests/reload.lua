-- SPDX-License-Identifier: GPL-3.0-or-later
-- Guns that are loaded by their parts. A part of tests/scene.lua: it has the character, the hands of the player and what the game does with
-- them. The guns here have the parts of the game's, with their names and places, and movements that say how each one is loaded.
return function(W)
local check, said, lines, new, M, everything, equipment, condition, hand, frame, frames, now, near, points = W.check, W.said, W.lines, W.new, W.M, W.everything, W.equipment, W.condition, W.hand, W.frame, W.frames, W.now, W.near, W.points
local PLAY, HANDS, HOLD, WALK, GUN, AIM, READY, SHUT, BUTTON, HOLSTER = 1, 2, 4, 8, 16, 32, 64, 128, 512, 1024
local GRIP, TRIGGER, CIRCLE, RIGHT_GRIP = 0x400, 0x200, 0x2000, 0x800
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
local function cm(x, y, z) return V3(x / 100, y / 100, z / 100) end

---------------------------------------------------------------- what the game has for them
local hashes, looks, most_looks = 0, 0, 0
local INFO, DATA, KEYS = "via.motion.MotionInfo", "via.motion.AnimationTransformData", "via.timeline.ClipKeyDataSet"
M["via.Joint"].get_LocalScale = function(o) return (o.size or V3(1, 1, 1)) * 1 end
M["via.Joint"].set_LocalScale = function(o, v) o.size = v * 1 end
M["via.Transform"].get_ParentJoint = function(o) return o.on and o.on.props.Name or "" end
M["via.Transform"].get_Parent = function(o) return o.on and o.on.go.transform.at end
M["via.motion.Motion"] = {
    getActiveMotionBankCount = function(o) return o.banks and #o.banks or 0 end, -- of the character too, see tests/quick.lua
    getActiveMotionBank = function(o, i) return o.banks[i + 1].at end,
    getMotionCount = function(o, id) for _, b in ipairs(o.banks) do if b.props.BankID == id then return #b.moves end end return 0 end,
    getMotionInfoByIndex = function(o, id, i, info)
        for _, b in ipairs(o.banks) do if b.props.BankID == id and b.moves[i + 1] then W.O[info:get_address()].move = b.moves[i + 1] return true end end
        return false
    end,
}
M[INFO] = {
    get_MotionName = function(o) return o.move.name end, get_MotionEndFrame = function(o) return o.move.last + 0.0 end, get_MotionType = function(o) return o.move.tree and 2 or 1 end,
    getAnimationTransform = function(o, hash, f, data)
        check(not o.move.tree, "a movement without joints is asked for them")
        looks = looks + 1
        if o.move.pose then return o.move.pose(o, hash, f, W.O[data:get_address()].props) end
        local j = o.move.of.by_hash[hash]
        local how = j and o.move.joints[j.props.Name]
        if not how then return false end
        local by, turn = how(math.max(0, math.min(o.move.last, f)))
        local d = W.O[data:get_address()].props
        d.ValidPosition, d.ValidRotation = by ~= nil, turn ~= nil
        local back = o.move.of.back
        d.Position, d.Rotation = j.props.BaseLocalPosition + back * (by or V3(0, 0, 0)), (back * (turn or Y(0)) * back:inverse() * j.props.BaseLocalRotation):normalized()
        return true
    end,
    getTracksCount = function(o, kind) return kind == 1 and o.move.sounds and 1 or 0 end,
    getSequencePropertyKeyTblByNo = function(o, kind, track, prop, set)
        check(kind == 1 and track == 0, "another track of sounds")
        local d = W.O[set:get_address()].props
        d.IsValid = prop < 2 -- the first one is something else
        d.KeyCount, d.PropertyType = prop == 1 and #o.move.sounds or 1, prop == 1 and 7 or 3
        W.O[set:get_address()].keys = prop == 1 and o.move.sounds or { { 0, 0 } }
        return prop < 2
    end,
}
M[KEYS] = { getFrame = function(o, k) return o.keys[k + 1][1] + 0.0 end, getUIntValue = function(o, k) return o.keys[k + 1][2] end }
M["app.ropeway.implement.Implement"].get_ContainerApp = function(o) return o.of.speaker and o.of.speaker.at end
M["via.wwise.WwiseContainer"] = { exists = function(o, id) return id < 0x9000 end }
M["app.ropeway.WwiseContainerApp"] = { trigger = function(o, id) o.heard[#o.heard + 1] = id end }
M["app.ropeway.survivor.Equipment"].requestPumpAction = function(o) everything[o.props.EquipWeapon].pump_asked = true end
M["app.ropeway.implement.Gun"].createCartridge = function(o) o.of.cartridges = (o.of.cartridges or 0) + 1 end
M["app.ropeway.implement.Gun"].executeReload = function(o, k) -- as the console: they are in some frames later
    local w = o.of
    w.puts[#w.puts + 1] = k
    w.coming, w.coming_n = k, 2
end

-- A gun of the game: its parts, in the axes of the gun. moves: how each part goes in each of its movements.
local function real(name, how)
    local w = W.gun(name, how.muzzle, 0, { front = how.front or 5, away = how.away })
    local go, by_hash = w.go, {}
    local function own(name, place, turn, up)
        hashes = hashes + 77
        local j = new("via.Joint", { go = go, up = up, pos = place, turn = turn or Y(0), props = { Name = name, BaseLocalPosition = place * 1, BaseLocalRotation = (turn or Y(0)) * 1, NameHash = hashes } })
        go.transform.named[name], go.transform.joints[#go.transform.joints + 1], by_hash[hashes] = j, j, j
        return j
    end
    go.transform.named, go.transform.joints = {}, {}
    local root = own("root", V3(0, 0, 0), Y(0))
    local all = own("_00", cm(0, 1, 0), how.turned, root)
    w.part = {}
    for k, at in pairs(how.parts) do w.part[k] = own(k, all.turn:inverse() * (at - all.pos), nil, all) end
    w.muzzle, w.magazine = own("vfx_muzzle1", all.turn:inverse() * (how.muzzle - all.pos), all.turn:inverse(), all), w.part._04
    w.speaker = new("app.ropeway.WwiseContainerApp", { heard = {} })
    w.motion.banks = { new("via.motion.MotionBank", { props = { BankID = 5 }, moves = how.moves or {} }), new("via.motion.MotionBank", { props = { BankID = 5 }, moves = how.moves or {} }) }
    for _, m in ipairs(how.moves or {}) do m.of = { by_hash = by_hash, back = all.turn:inverse() } end
    -- In the hand: a child of a joint of it. Put away: it copies the place of another one.
    go.transform.on, w.on, w.hangs.fields.Joint = W.R_.weapon, W.R_.weapon, nil
    w.o.props.BulletNumber, w.room, w.puts, w.first = how.has or 12, how.room or 0, {}, {}
    for k, at in pairs(how.parts) do w.first[k] = at end
    return w
end
local function slides(by, a, b, c, d) -- back from a to b, and in its place from c to d
    return function(f) return V3(0, 0, -by) * (f < a and 0 or f < b and (f - a) / (b - a) or f < c and 1 or f < d and (d - f) / (d - c) or 0) end
end
local function goes(out, a, b, c, d) -- out of the gun from a to b, somewhere else with the hand, and in from c to d
    return function(f) return f < a and V3(0, 0, 0) or f < b and out * ((f - a) / (b - a)) or f < c and out * 1 + V3(0.2, -0.3, 0.1) * math.min(1, (f - b) / 5) * math.min(1, (c - f) / 5) or f < d and out * ((d - f) / (d - c)) or V3(0, 0, 0) end
end

---------------------------------------------------------------- the hands
local eyes = W.eyes
local function place(w) return now().guns[w][1], now().guns[w][2] end
local function at_gun(w, v) local p, q = place(w) return p + q * v end
local function put_left(at, turn) hand.l = at - eyes() if turn then hand.lq = turn end W.reach() end
local BELT = V3(-0.12, -0.62, -0.05)
local function to_belt() sim.pad(0) hand.l, hand.lq = BELT * 1, Y(0) W.reach() frames(4) end
local function away() sim.pad(0) hand.l, hand.lq = V3(-0.35, -0.3, -0.3), Y(0) W.reach() frames(10) end
local function grab() sim.pad(GRIP) frames(2) end
local function shut() return sim.doing() & SHUT ~= 0 end
local function part_at(w, name) return (W.world(w.part[name])) end
local seen_at, lines_of = {}, #lines -- where each part is drawn: after the scripts, before the frame ends
W.watch(function()
    for w in pairs(seen_at) do
        for k, j in pairs(w.part) do local p, q = W.world(j) seen_at[w][k] = { p, q, (j.size or V3(1, 1, 1)).x } end
    end
    if W.seen then W.seen() end
end)
local function drawn(w, name) -- in the axes of the gun, and how big
    local d, p, q = seen_at[w][name], place(w)
    return q:inverse() * (d[1] - p), (q:inverse() * d[2]):normalized(), d[3], d[1]
end
-- Where something is in a hand, or which way it goes there: along the fingers, to the thumb, and out of the palm.
local function in_hand(side, p, way)
    local w = side == "L" and now().wrist or now().right
    local f, u = w[2] * W.FINGERS[side], w[2] * W.THUMB[side]
    local d = way or p - w[1]
    return V3(d:dot(f), d:dot(u), d:dot(side == "L" and f:cross(u) or u:cross(f)))
end
local function fist(what) -- the left hand is closed as the right one is around the gun
    local most = 0
    for i in ipairs(W.R_.fingers) do local q = now().fingers[i]:inverse() * W.as_other(i) most = math.max(most, math.deg(2 * math.acos(math.min(1, math.abs(q.w))))) end
    check(most < 1, "%s: a finger is %.0f degrees from how those of the other hand are", what, most)
end
local function as_the_character(what) -- as the character has them to hold the gun
    for i, j in ipairs(W.L.fingers) do local q = now().fingers[i]:inverse() * (j.props.BaseLocalRotation * X(60)) check(math.deg(2 * math.acos(math.min(1, math.abs(q.w)))) < 1, "%s: finger %d is not as the character has it", what, i) end
end
local function as_the_other(w, name, middle, what, up) -- what the left hand has is in it as the gun in the right one, but in a mirror. middle: from there to what goes in the middle of the hand. up: its front goes to the thumb
    local d, at, q = seen_at[w][name], place(w)
    local axes = d[2] * W.back(w, name)
    local m, front, top = in_hand("L", d[1] + axes * middle), in_hand("L", nil, axes * V3(0, 0, 1)), in_hand("L", nil, axes * V3(0, 1, 0))
    near(m, in_hand("R", at), what .. ", what is in the middle of the hand", 2e-3) check(m.z > 0.01 and m.x > 0.05 and m.x < 0.11, "%s: it is not between the palm and the fingers: %s", what, tostring(m))
    if up then points(front, in_hand("R", nil, q * V3(0, 1, 0)), what .. ", its front") else points(front, in_hand("R", nil, q * V3(0, 0, 1)), what .. ", its front") points(top, in_hand("R", nil, q * V3(0, 1, 0)), what .. ", its top") end
end
local function in_the_fist(w, name, what) -- a shell: in the middle of it, with its front out of the side of the thumb
    local d, at, q = seen_at[w][name], place(w)
    near(in_hand("L", d[1]), V3(0.09, 0, 0.028), what .. ", where it is in the hand", 2e-3) points(in_hand("L", nil, d[2] * W.back(w, name) * V3(0, 0, 1)), in_hand("R", nil, q * V3(0, 1, 0)), what .. ", its front")
end
local function home(w, name, what) -- where the gun has it
    local at, _, size = drawn(w, name)
    near(at, w.first[name], what, 1e-4) check(size == 1, "%s: it is not seen", what)
end
local function ways(s) local k = 0 for i = lines_of, #lines do if lines[i]:find(s, 1, true) then k = k + 1 end end return k end
local function since(s) return said(s, lines_of) end
local function mark() lines_of = #lines + 1 end
local function pull() sim.pad(TRIGGER) frames(2) sim.pad(0) frames(2) end -- the right one
local function shoot(w) -- the game does, and the scripts hear of it
    W.work(function() W.work(nil) W.call_hooked("app.ropeway.implement.Gun", "executeFire", w.o, function() w.o.props.BulletNumber, w.room = w.o.props.BulletNumber - 1, w.room + 1 end) end)
    frames(2)
end
local function equip(w) equipment.props.EquipWeapon = w.o.at seen_at[w] = seen_at[w] or {} frames(40) end
local function hold_with_both(w, at) -- the character aims with it, so the scripts know where the left hand goes; and then it stops -> where, in the axes of the gun
    away() W.both(at) condition.props.IsHold, condition.props.EnableAttack = true, true frames(150)
    local support
    W.work(function() local p, q = W.world(W.L.wrist) support = w.go.transform.turn:inverse() * (p + q * W.FINGERS.L * 0.09 - w.go.transform.pos) end) frame() W.work(nil) W.both(nil) condition.props.IsHold, condition.props.EnableAttack = false, false frames(10)
    return support
end
local function move_left(w, a, b, k) for i = 0, k do put_left(at_gun(w, a:lerp(b, i / k))) frame() end frames(2) end -- little by little
local function heard(w, k) local l = w.speaker.heard return l[#l - (k or 0)] end
W.each(function() -- in each frame of the game
    looks, most_looks = 0, math.max(looks, most_looks)
    if W.goes_on then W.goes_on(most_looks) end
    for _, w in pairs(everything) do
        if w.own_pump then w.part._01.pos = w.part._01.props.BaseLocalPosition + V3(0, 0, w.pumping and w.pumping < 38 and -0.06 or 0) end -- its own movement
        if w.coming then
            w.coming_n = w.coming_n - 1
            if w.coming_n <= 0 then
                local k = w.coming < 0 and w.room or math.min(w.coming, w.room)
                w.room, w.o.props.BulletNumber, w.coming = w.room - k, w.o.props.BulletNumber + k, nil
            end
        end
    end
end)
local OUT = V3(0, -0.94, -0.34)         -- a bit to another side than what the table says
local AT_SIDE = V3(-0.04, -0.02, -0.02) -- where the left hand goes when the game holds a pistol with both

if W.part ~= "reload" then -- what they do around them; and what comes from the belt
    return part_of(W.part == "holsters" and "tests/holsters.lua" or "tests/quick.lua")(W, { real = real, slides = slides, goes = goes, in_hand = in_hand, fist = fist, as_the_other = as_the_other, as_the_character = as_the_character, in_the_fist = in_the_fist, seen_at = seen_at, home = home, drawn = drawn, since = since, mark = mark, ways = ways, shut = shut, pull = pull, shoot = shoot, equip = equip, hold_with_both = hold_with_both,
        put_left = put_left, at_gun = at_gun, to_belt = to_belt, away = away, grab = grab, place = place, from = function() return lines_of end })
end

---------------------------------------------------------------- a pistol
local pistol = real("wp0100", { muzzle = cm(0, 8, 16), turned = X(90), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _02 = cm(0, 5, -1), _03 = cm(0, 5, 9), _04 = cm(0, 1, 0), vfx_muzzle2 = cm(-1, 8, 4) }, moves = {
    { name = "wp0100_IDLE", last = 10, joints = {} }, { name = "wp0100_AIM", tree = true, last = 20 }, { name = "wp0100_FIRE", last = 12, joints = { _01 = slides(0.04, 0, 2, 4, 8), _02 = function(f) return nil, X(f < 6 and 40 or 0) end } },
    { name = "wp0100_RELOAD", last = 90, joints = { _04 = goes(OUT * 0.12, 10, 20, 50, 58), _01 = slides(0.038, 0, 1, 70, 74) }, sounds = { { 12, 0x8001 }, { 30, 0x9999 }, { 56, 0x8002 }, { 72, 0x8003 } } } } })
equip(pistol) local support = hold_with_both(pistol, AT_SIDE) frames(300)
check(since("the wp0100 hangs from r_weapon: in the hand"), "it does not know that the gun is in the hand")
check(since("the wp0100 moves in 3 ways: wp0100_IDLE 10, wp0100_FIRE 12, wp0100_RELOAD 90"), "it does not say how the gun moves")
check(since("loading, as wp0100_RELOAD does: _04 leaves from 11 to 17 to 0.00 -0.94 -0.34, and is back at 57; the slide at 58 and 72") and since("so it is loaded as what has a magazine: its way out 0.00 -0.94 -0.34, its slide 3.8 cm"), "it does not read how the gun is loaded")
check(since("the sounds of wp0100_RELOAD: 8001 at 12, 8002 at 56, 8003 at 72"), "nor its sounds")
home(pistol, "_04", "the magazine, at first") home(pistol, "_01", "the slide, at first") check(not shut(), "a loaded gun does not shoot")
check(most_looks > 0 and most_looks < 200, "its movements are looked at in too few frames: %d in one", most_looks)
-- The magazine comes out with the left hand at the butt, and falls. There is one more to shoot.
local BUTT = cm(0, 1, 0) + OUT * (0.085 + 0.03)
mark() put_left(at_gun(pistol, BUTT + cm(10, -15, 0))) frames(6) grab() check(not since("comes out"), "it comes out from afar") away()
do -- nor with the hand that holds it: there the grip only closes that hand
    local at = support + (BUTT - support) * 0.4
    put_left(at_gun(pistol, support)) frames(12) grab() check(not since("comes out"), "the hand that holds it takes its magazine out") sim.pad(0) frames(2)
    put_left(at_gun(pistol, at)) frames(3) grab() check(not since("comes out"), "nearer to where it holds it, that hand takes the magazine out") away()
end
mark() put_left(at_gun(pistol, BUTT + cm(2, -1, 1))) frames(6) check(sim.doing() & HOLD == HOLD and not since("comes out"), "at the butt, the grip is not for it: %d", sim.doing())
grab() check(since("the magazine comes out, with 5 in it and room for 7") and heard(pistol) == 0x8001 and #pistol.puts == 0, "the magazine does not come out") check(not since("the left hand takes the wp0100"), "the hand that takes the magazine out holds the gun too") frames(2)
do
    local at = drawn(pistol, "_04") local by = at - cm(0, 1, 0) near(by:normalized(), OUT:normalized(), "to where the magazine comes out", 5e-3) check(by:length() > 0.01 and by:length() < 0.08, "it comes out at once: %.3f", by:length())
    near(pistol.part._04.pos, pistol.part._04.props.BaseLocalPosition, "after the frame, the magazine", 1e-5)
    frames(20) local _, _, _, a = drawn(pistol, "_04") frames(3) local _, _, _, b = drawn(pistol, "_04") check(b.y < a.y - 0.02, "it does not fall: from %.3f to %.3f", a.y, b.y)
    frames(100) local _, turn, size, c = drawn(pistol, "_04") same = math.abs(c.y - (W.T.pos.y + 0.012)) check(same < 1e-3 and size == 1, "it does not get to the floor: %.3f", c.y - W.T.pos.y)
    local q = select(2, place(pistol)) * turn * V3(0, 1, 0) check(math.abs(q.y) < 0.05, "it does not lie on its side: %.2f", q.y)
    W.same_turn(pistol.part._04.turn, pistol.part._04.props.BaseLocalRotation, "after the frame, how the magazine is turned")
end
away() check(not shut(), "the one in the chamber does not shoot") shoot(pistol) check(pistol.o.props.BulletNumber == 4 and shut(), "it shoots without a magazine")
mark() local clicks = W.clicks() pull() check(since("@magazine") and W.clicks() == clicks + 1, "the trigger says nothing") pull() check(ways("@magazine") == 1, "it says it each time")
-- Another one from the belt. In the hand, and let go of; then all the way.
mark() to_belt() check(sim.doing() & HOLD == HOLD, "at the belt, the grip is not for a magazine") grab() check(since("takes ammunition: there is room for 8"), "there is no magazine at the belt")
hand.l, hand.lq = V3(-0.3, -0.35, -0.35), Y(20) W.reach() frames(5)
do
    local _, _, size, at = drawn(pistol, "_04") as_the_other(pistol, "_04", V3(0, -0.04, -0.012), "the magazine in the hand") check(size == 1, "nobody sees it") frames(30) as_the_character("the magazine in the hand") _, _, _, at = drawn(pistol, "_04")
    sim.pad(0) frames(2) local _, _, _, a = drawn(pistol, "_04") frames(10) local _, _, _, b = drawn(pistol, "_04") check((a - at):length() < 0.05 and b.y < a.y - 0.03, "out of the hand, it does not fall") frames(100) check(pistol.room == 8 and #pistol.puts == 0, "it goes in from the floor")
end
to_belt() grab() mark() put_left(at_gun(pistol, BUTT + cm(6, -14, 4))) frames(5) check(#pistol.puts == 0, "it goes in from too far") put_left(at_gun(pistol, BUTT)) frames(2)
check(since("a magazine goes in") and heard(pistol) == 0x8002 and #pistol.puts == 1 and pistol.puts[1] == -1, "it does not go in")
do
    local by = drawn(pistol, "_04") - cm(0, 1, 0) check(by:length() > 0.02, "it is in at once: %.3f", by:length())
    frames(5) by = drawn(pistol, "_04") - cm(0, 1, 0) near(by:normalized(), OUT:normalized(), "along where it goes in", 5e-3) check(by:length() > 0.005 and by:length() < 0.085, "it goes in too soon: %.3f", by:length())
end
frames(30) home(pistol, "_04", "the magazine, in the gun again")
check(pistol.o.props.BulletNumber == 12 and shut(), "it shoots before the slide is pulled: %d", pistol.o.props.BulletNumber) check(sim.doing() & HOLD == HOLD, "the hand that has brought it has its grip for the knife") away()
-- And the slide.
mark() pull() check(since("@slide"), "it does not say that the slide is missing") local OVER = cm(0, 7, 6) + V3(0, 0.02, -0.05)
put_left(at_gun(pistol, OVER + cm(3, 3, 0))) frames(12) check(sim.doing() & HOLD == HOLD and W.sim_doing() & HOLD == HOLD, "at the slide, the grip is not for it") grab() put_left(at_gun(pistol, OVER + cm(3, 3, -2))) frames(12) sim.pad(0) frames(3) check(shut() and not since("is let go"), "half of the way is enough for the slide") frames(8)
put_left(at_gun(pistol, OVER + cm(3, 3, 0))) frames(3) grab() put_left(at_gun(pistol, OVER + cm(3, 3, -2))) frames(12)
do
    local at = drawn(pistol, "_01") near(at, cm(0, 7, 4), "the slide goes with the hand", 2e-3) check(shut(), "it is ready too soon")
    local w, q = now().wrist, select(2, place(pistol)) local out = (w[2] * W.FINGERS.L):cross(w[2] * W.THUMB.L) near(w[1] + w[2] * W.FINGERS.L * 0.09 + out * 0.028, at_gun(pistol, cm(0, 8, -1)), "the hand is not on the slide", 3e-3)
    local down = W.angle(out, q * V3(0, -1, 0)) check(down < 50, "the palm is not over the slide: %.0f degrees", down) frames(30) as_the_character("on the slide")
    put_left(at_gun(pistol, OVER + cm(3, 3, -9))) frames(12) near(drawn(pistol, "_01"), cm(0, 7, 2.2), "the slide goes further than it can", 2e-3) check(shut(), "it is ready before it goes back")
    put_left(at_gun(pistol, OVER + cm(3, 3, -3.4))) frames(3) near(drawn(pistol, "_01"), cm(0, 7, 2.6), "the slide, almost all back", 2e-3) check(shut(), "it is ready with the slide still back")
    sim.pad(0) frames(2) check(since("its slide is let go, with 12 in it") and heard(pistol) == 0x8003 and not shut(), "it is not loaded") frames(12) home(pistol, "_01", "the slide, in its place")
end
away()
-- Down to nothing: the slide stays back, and the trigger says what to do.
for _ = 1, 12 do shoot(pistol) end check(pistol.o.props.BulletNumber == 0 and shut(), "with nothing in it, it shoots") frames(3) near(drawn(pistol, "_01"), cm(0, 7, 2.2), "with nothing left, the slide", 2e-3) mark() pull() check(since("@eject"), "with nothing in it, the trigger says nothing")
mark() to_belt() grab() check(since("takes ammunition: there is room for 12"), "it does not take one with the one before in the gun") away() check(#pistol.puts == 1 and not since("goes in"), "it goes in, with the one before in it")
put_left(at_gun(pistol, BUTT)) frames(2) grab() away() to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(5) away() check(pistol.o.props.BulletNumber == 12 and shut() and #pistol.puts == 2, "all of it, from nothing: %d", pistol.o.props.BulletNumber)
put_left(at_gun(pistol, OVER)) frames(2) mark() grab() check(shut(), "it is ready with the slide back") put_left(at_gun(pistol, OVER + cm(0, 0, 5))) frames(4) check(since("its slide is back in its place, with 12 in it") and not shut(), "the hand does not take the slide forwards") away() home(pistol, "_01", "the slide, once more")
-- A full one can come out too, and nothing is lost.
mark() put_left(at_gun(pistol, BUTT)) frames(2) grab() check(since("the magazine comes out, with 12 in it and room for 0"), "a full one does not come out") away() to_belt() grab() check(since("takes ammunition"), "there is none for it at the belt") put_left(at_gun(pistol, BUTT)) frames(5) away()
check(#pistol.puts == 2 and pistol.o.props.BulletNumber == 12 and not shut(), "a full one in the place of a full one") home(pistol, "_04", "a full one")
-- The slide, for nothing: it moves, and that is all.
mark() put_left(at_gun(pistol, OVER)) frames(2) grab() put_left(at_gun(pistol, OVER + cm(0, 0, -5))) frames(3) near(drawn(pistol, "_01"), cm(0, 7, 2.2), "the slide, for nothing", 3e-3) check(not shut(), "with one in the chamber, the slide takes it away") sim.pad(0) frames(8) check(not since("is let go") and not shut(), "the slide, for nothing, does something") home(pistol, "_01", "the slide, for nothing, in its place") away()
put_left(at_gun(pistol, OVER)) frames(2) grab() put_left(at_gun(pistol, OVER + cm(0, 0, -5))) frames(3) put_left(at_gun(pistol, OVER + cm(45, 0, -5))) frames(14) home(pistol, "_01", "the slide, with that hand far away") away()
-- The game loads it in the middle: all is as it does it.
put_left(at_gun(pistol, BUTT)) frames(2) grab() away() shoot(pistol) check(shut(), "without a magazine, it shoots") condition.props.IsReload = true frames(20) pistol.o.props.BulletNumber, pistol.room = 12, 0 frames(20) condition.props.IsReload = false frames(5) check(not shut(), "loaded by the game, it does not shoot") home(pistol, "_04", "the magazine that the game puts in")
put_left(at_gun(pistol, BUTT)) frames(2) grab() away() condition.props.IsReload = true frames(20) condition.props.IsReload = false frames(5) home(pistol, "_04", "a reload of the game that did not end") check(not shut(), "after it, it does not shoot")
-- Put away without its magazine, it comes back without it. In the meantime, another one.
local second = real("wp0400", { muzzle = cm(0, 8, 16), has = 3, room = 9, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) } })
put_left(at_gun(pistol, BUTT)) frames(2) grab() away() shoot(pistol) equip(second) check(not shut() and since("the wp0400 hangs from"), "the other gun does not shoot") frames(60) equip(pistol) check(shut(), "it comes back with a magazine") to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(5) away() put_left(at_gun(pistol, OVER)) frames(2) grab() sim.pad(0) frames(3) check(shut(), "without pulling it, the slide does something")
grab() put_left(at_gun(pistol, OVER + cm(0, 0, -5))) frames(3) away() check(not shut(), "it is not loaded again") check(#pistol.puts == 3, "how many times it is loaded: %d", #pistol.puts)
-- Loaded in a menu, with a magazine in the hand: that one does not go in too.
for _ = 1, 3 do shoot(pistol) end put_left(at_gun(pistol, BUTT)) frames(2) grab() away() to_belt() mark() grab() check(since("takes ammunition"), "there is none at the belt, once more") pistol.o.props.BulletNumber, pistol.room = 12, 0 frames(60)
put_left(at_gun(pistol, BUTT)) frames(5) check(not since("a magazine goes in") and #pistol.puts == 3, "a second magazine goes in") away() home(pistol, "_04", "loaded in a menu, its magazine") check(not shut(), "loaded in a menu, it does not shoot")

-- While the game loads it there is nothing at the belt. And what was taken for one gun is not for another.
for _ = 1, 3 do shoot(pistol) end put_left(at_gun(pistol, BUTT)) frames(2) grab() away() mark() condition.props.IsReload = true to_belt() grab() check(not since("takes ammunition"), "while the game loads it, there is a magazine at the belt") away() condition.props.IsReload = false frames(5)
put_left(at_gun(pistol, BUTT)) frames(2) grab() away() to_belt() mark() grab() check(since("takes ammunition"), "there is none at the belt, before another gun") equipment.props.EquipWeapon = second.o.at second.o.props.BulletNumber, second.room = 3, 9 frames(20) equipment.props.EquipWeapon = pistol.o.at frames(20) put_left(at_gun(pistol, BUTT)) frames(5)
check(not since("a magazine goes in"), "it is still in the hand after another gun") away() pistol.o.props.BulletNumber, pistol.room = 12, 0 frames(60)
-- What to do is said twice in all, and a magazine lies on the floor for some seconds.
shoot(pistol) put_left(at_gun(pistol, BUTT)) frames(2) grab() away() shoot(pistol) frames(900) mark() pull() check(ways("@magazine") == 1, "it does not say it a second time") frames(700)
do local _, _, size = drawn(pistol, "_04") check(size == 1, "the magazine is not there after a while") frames(210) _, _, size = drawn(pistol, "_04") check(size == 0, "it lies there for ever") end
pull() check(ways("@magazine") == 1, "it says it for ever") pistol.o.props.BulletNumber, pistol.room = 12, 0 frames(60)

---------------------------------------------------------------- one with a handle for its bolt, held with both hands
local AHEAD = V3(-0.32, -0.02, 0.02)    -- where the left hand goes when the game holds a long gun
local smg = real("wp2200", { muzzle = cm(0, 10, 39), front = 5, has = 0, room = 30, parts = { _01 = cm(-1, 12, 12), _02 = cm(0, 13, 27), _03 = cm(0, 5, 6), _04 = cm(0, 2, 15), vfx_muzzle2 = cm(-1, 12, 13) }, moves = {
    { name = "wp2200_RELOAD", last = 100, joints = { _04 = goes(V3(0, -0.97, 0.24) * 0.12, 10, 20, 50, 58), _02 = slides(0.08, 70, 76, 80, 84), _01 = slides(0.08, 70, 76, 80, 84) }, sounds = { { 12, 0x8011 }, { 56, 0x8012 }, { 73, 0x8013 }, { 82, 0x8014 } } } } })
mark() equip(smg) local support = hold_with_both(smg, AHEAD) frames(120) check(since("the wp2200 with both hands") and since("the slide at 74 and 82"), "how the submachine gun is loaded") check(shut(), "an empty one shoots")
local MAG = cm(0, 2, 15) + V3(0, -0.97, 0.24) * 0.13
put_left(at_gun(smg, MAG)) frames(2) grab() check(since("the wp2200: the magazine comes out, with 0 in it") and heard(smg) == 0x8011, "the magazine of the submachine gun does not come out") away() to_belt() grab() put_left(at_gun(smg, MAG)) frames(6) check(heard(smg) == 0x8012 and smg.o.props.BulletNumber == 30 and shut(), "nor goes in: %d", smg.o.props.BulletNumber) away()
local BOLT = cm(0, 13, 27) + V3(0.02, 0, 0) put_left(at_gun(smg, BOLT)) frames(15) put_left(at_gun(smg, BOLT)) frames(3) grab() put_left(at_gun(smg, BOLT + cm(0, 0, -9))) frames(3)
check(sim.doing() & HOLD == HOLD and not since("the left hand takes the wp2200"), "the hand at the bolt holds the gun too") near(drawn(smg, "_02"), cm(0, 13, 19), "the handle of the bolt", 3e-3) near(drawn(smg, "_01"), cm(-1, 12, 4), "the bolt goes with its handle", 3e-3) check(heard(smg) == 0x8013, "it is not heard, back") sim.pad(0) frames(3) check(heard(smg) == 0x8014 and not shut(), "the submachine gun is not loaded") frames(8) home(smg, "_01", "the bolt") away()
for _ = 1, 30 do shoot(smg) end frames(3) check(shut(), "with nothing in it") home(smg, "_01", "the bolt does not stay back in this one") smg.room = 0 frames(12) check(not shut(), "with nothing to put in it, the game is not asked to say so") smg.o.props.BulletNumber, smg.room = 5, 25 frames(60)

---------------------------------------------------------------- a shotgun
local PUMP = 0x8022
local shotgun = real("wp1000", { muzzle = cm(0, 3, 57), front = 5, has = 2, room = 4, parts = { _01 = cm(0, 0, 42), _03 = cm(0, -1, 6), _04 = cm(0, 0, 25), vfx_muzzle2 = cm(-2, 4, 19) }, moves = {
    { name = "wp1000_PUMP", last = 30, joints = { _01 = slides(0.09, 4, 12, 16, 26), _04 = function() return V3(0, 0, 0) end } },
    { name = "wp1000_RELOAD_LOOP", last = 40, joints = { _04 = function(f) return V3(0.02, -0.1, -0.05) * math.max(0, 1 - f / 25) end }, sounds = { { 22, 0x8021 } } } } })
mark() equip(shotgun) support = hold_with_both(shotgun, AHEAD) frames(200) check(since("the wp1000 with both hands") and since("so it is loaded as what has shells: its way out ?, its slide 9.0 cm"), "how the shotgun is loaded") check(not shut(), "a loaded shotgun does not shoot")
local function pumps(by) -- back and forwards, as the hand that holds it -> how much the gun turns
    local back, most, straight = support - V3(0, 0, by), 0, now().guns[shotgun][3][2] * V3(0, 0, 1)
    local p, q = place(shotgun)
    for k = 1, 10 do put_left(p + q * support:lerp(back, k / 10)) frame() most = math.max(most, W.angle(straight, now().guns[shotgun][3][2] * V3(0, 0, 1))) end frames(2)
    local at, palm = drawn(shotgun, "_01"), now().wrist[1] + now().wrist[2] * W.FINGERS.L * 0.09
    p, q = place(shotgun) palm = q:inverse() * (palm - p)
    for k = 9, 0, -1 do put_left(p + q * support:lerp(back, k / 10)) frame() most = math.max(most, W.angle(straight, now().guns[shotgun][3][2] * V3(0, 0, 1))) end frames(2)
    return most, at, palm
end
local function hold() hand.r, hand.rq = V3(-0.02, -0.3, -0.1), Y(0) W.reach() frames(20) put_left(at_gun(shotgun, support)) frames(30) put_left(at_gun(shotgun, support)) frames(10) end
mark() hold() check(sim.doing() & HOLD == HOLD and since("the left hand takes the wp1000"), "the left hand does not take the shotgun")
local function barrel() return now().guns[shotgun][3][2] * V3(0, 0, 1) end
shotgun.own_pump = true shoot(shotgun) check(shotgun.o.props.BulletNumber == 1 and shut(), "it shoots again without the pump") mark() pull() check(since("@pump"), "it does not say that it has to be pumped")
check(W.skips("app.ropeway.survivor.fsmv2.action.SurvivorPumpAction", "onUpdate"), "the character pumps in the place of the player")
do
    local most, at, palm = pumps(0.1) home(shotgun, "_01", "its own movement of the pump is not seen") near(at, cm(0, 0, 33), "the pump goes with the hand", 3e-3) near(palm, support - V3(0, 0, 0.09), "the hand goes with the pump", 0.015) check(shotgun.pumps == 1, "the gun does not throw the shell, or it does more than once: %s", tostring(shotgun.pumps))
    check(since("the wp1000: pumped, with 1 in it") and not shut() and most < 4 and not since("lets go of the wp1000"), "it is not pumped, or the gun turns: %.1f degrees", most) frames(60) home(shotgun, "_01", "the pump") check(shotgun.pumps == 1, "it is pumped %d times", shotgun.pumps)
end
-- The shot, while the character aims with it: with both hands on it, the gun goes on pointing where they do, and the left hand stays on it,
-- whatever the arms of the character are at. What they do then is not where the left hand goes.
do
    local straight, off = barrel(), { turn = 0, hand = 0 }
    local function goes(k, hand_too, f) -- so many frames
        for i = 1, k do
            if f then W.both(f(i)) end frame()
            off.turn = math.max(off.turn, W.angle(straight, barrel()))
            if hand_too then off.hand = math.max(off.hand, (now().wrist[1] + now().wrist[2] * W.FINGERS.L * 0.09 - at_gun(shotgun, support)):length()) end
        end
    end
    local function shot() W.work(function() W.work(nil) W.call_hooked("app.ropeway.implement.Gun", "executeFire", shotgun.o, function() shotgun.o.props.BulletNumber, shotgun.room = shotgun.o.props.BulletNumber - 1, shotgun.room + 1 end) end) end
    local BENT = AHEAD + V3(0.1, 0.2, 0.05) -- where the arms of the character are after it, for a while
    mark() condition.props.IsHold, condition.props.EnableAttack = true, true goes(60, true, function() return AHEAD end)
    shot() condition.props.IsAttack = true goes(8, true, function(i) return AHEAD + V3(0, 0.006 * i, 0) end) condition.props.IsAttack = false
    goes(65, true, function() return BENT end) goes(30, true, function(i) return BENT:lerp(AHEAD, i / 30) end) goes(100, true)
    check(off.turn < 1 and off.hand < 0.02 and not since("lets go of the wp1000"), "after a shot, the gun turns %.1f degrees and the left hand goes away %.2f m", off.turn, off.hand)
    -- The same with the pump of the character. And at last its arms wander, without a shot.
    off.turn, off.hand, condition.props.IsPumpAction = 0, 0, true goes(40, false, function(i) return AHEAD + V3(0.003, 0.006, 0) * i end) condition.props.IsPumpAction = false goes(12, false) off.hand = 0
    goes(53, true, function() return BENT end) goes(30, true, function(i) return BENT:lerp(AHEAD, i / 30) end) goes(100, true)
    check(off.turn < 1 and off.hand < 0.02 and not since("lets go of the wp1000"), "after the pump of the character, the gun turns %.1f degrees and the left hand goes away %.2f m", off.turn, off.hand)
    off.turn, off.hand = 0, 0 for way = 1, -1, -2 do goes(60, true, function(i) return AHEAD + V3(0, 0.0022 * (way == 1 and i or 60 - i), 0) end) end
    check(off.turn < 1 and off.hand < 0.02, "the arms of the character move, and the gun turns %.1f degrees and the left hand goes away %.2f m", off.turn, off.hand)
    -- While it is pumped that hand is not let go, as far as it can get; and one that comes then does not take it.
    local p, q = place(shotgun) condition.props.IsPumpAction = true for k = 1, 30 do put_left(p + q * (support + V3(0.42, 0, 0) * math.min(1, k / 10))) frame() end check(not since("lets go of the wp1000"), "in a pump, it lets go") condition.props.IsPumpAction = false frames(10)
    check(since("lets go of the wp1000"), "it does not let go of it, that far away") condition.props.IsHold, condition.props.EnableAttack, condition.props.IsPumpAction = false, false, true W.both(nil) away() mark() put_left(at_gun(shotgun, support)) frames(15) check(not since("takes the wp1000") and sim.doing() & HOLD == 0, "it takes it in the middle of a pump")
    condition.props.IsPumpAction = false frames(60) check(not since("takes the wp1000"), "with nothing in it, the hand that comes takes it") shotgun.o.props.BulletNumber, shotgun.room = 1, 5 frames(60) check(since("takes the wp1000"), "it does not take it after that") hold() shotgun.o.props.BulletNumber, shotgun.room = 0, 6 frames(3)
end
-- Shells, one by one: the hand has one, and goes back to the belt for each one. Then it is pumped.
check(shotgun.o.props.BulletNumber == 0 and shut(), "empty, it shoots") mark() pull() check(since("@shells"), "it does not say that there are none") local PORT = cm(0, -2, 17) + cm(2, -3, 0)
for k = 1, 4 do
    to_belt() mark() grab() check(since(string.format("takes ammunition: there is room for %d", 7 - k)), "there are no shells at the belt") check(sim.doing() & BUTTON == 0, "with a shell in the hand, the button is not the game's") put_left(at_gun(shotgun, PORT)) frames(6) check(shotgun.o.props.BulletNumber == k and ways("a shell goes in") == 1, "the shell %d: there are %d", k, shotgun.o.props.BulletNumber)
    frames(20) home(shotgun, "_04", "the shell that went in") for _ = 1, 2 do put_left(at_gun(shotgun, PORT + cm(12, -22, 0))) frames(6) home(shotgun, "_04", "the hand that had it") put_left(at_gun(shotgun, PORT)) frames(6) end check(shotgun.o.props.BulletNumber == k and #shotgun.puts == k, "the hand has more than one: %d", shotgun.o.props.BulletNumber)
end
check(shotgun.puts[1] == 1 and heard(shotgun) == 0x8021, "what goes in: %s", tostring(shotgun.puts[1])) away() check(shut(), "it is not pumped, and it shoots")
hold() pumps(0.1) check(not shut(), "it is not pumped after it is loaded") frames(60)
-- The last one that there is room for: it does not have to be pumped, and there are no more.
shotgun.room = 1 to_belt() mark() grab() check(since("takes ammunition: there is room for 1"), "for the last one, there are none") put_left(at_gun(shotgun, PORT)) frames(6) put_left(at_gun(shotgun, PORT + cm(12, -22, 0))) frames(4) put_left(at_gun(shotgun, PORT)) frames(6)
check(shotgun.o.props.BulletNumber == 5 and ways("a shell goes in") == 1, "with room for one: %d in it, %d times", shotgun.o.props.BulletNumber, ways("a shell goes in")) to_belt() mark() grab() check(since("finds no ammunition for this gun, or no room"), "it is full, and there is one more") away() check(not shut(), "a shell more, and it has to be pumped") shotgun.room = 2 frames(20)
-- The hand has to be on it.
shoot(shotgun) mark() for _, by in ipairs({ 0, -0.03, -0.06, -0.1, -0.06, 0 }) do put_left(at_gun(shotgun, support + V3(0.4, -0.25, by))) frames(3) end check(shut() and not since("pumped"), "it is pumped from afar")
hold() check(sim.doing() & HOLD ~= 0, "the hand is not on it") for k = -7, 7 do put_left(at_gun(shotgun, support + V3(-0.012, -0.01, -0.01) * (7 - math.abs(k)))) frame() end check(shut() and not since("pumped") and not shotgun.pumping, "a hand that goes to a side and comes back pumps it") away() hold() pumps(0.1) check(not shut(), "it is not pumped, once more") frames(60)
-- A gun that does not listen: it throws its shell anyway.
shotgun.no_pump = true shoot(shotgun) mark() pumps(0.1) frames(60) check(since("it does not pump by itself") and shotgun.cartridges == 1 and not shut(), "without its own pump: %s", tostring(shotgun.cartridges)) shotgun.no_pump = nil
-- With one hand: when the other one is not seen, it is pumped by itself. When it is, but somewhere else, it waits.
away() shoot(shotgun) frames(150) check(shut(), "with the other hand somewhere else, it does not wait") hand.left = false W.reach() frames(200) check(not shut() and since("pumped by itself"), "with one hand, it never shoots") hand.left = true W.reach() frames(30)
-- It has shot after a pump of the hand: if it does not some other times, that is not why.
local function misses() mark() for _ = 1, 3 do sim.pad(TRIGGER) frames(2) sim.pad(0) frames(125) end return since("nothing came out, 3 times so far") end
hold() shoot(shotgun) pumps(0.1) frames(50) check(misses() and not since("is not enough") and W.skips("app.ropeway.survivor.fsmv2.action.SurvivorPumpAction", "onUpdate"), "the hand has pumped it before, and now it is not enough")

---------------------------------------------------------------- a revolver
local CYLINDER = cm(0, 6, 4)
local revolver = real("wp0300", { muzzle = cm(0, 8, 16), has = 6, room = 0, parts = { _01 = CYLINDER, _02 = cm(0, 8, -2), _03 = cm(0, 4, 5), _04 = CYLINDER }, moves = {
    { name = "wp0300_RELOAD", last = 100, joints = { _01 = function(f) return nil, Z(-85 * math.max(0, math.min(1, f / 10, (90 - f) / 10))) end, _04 = goes(V3(0, 0, -0.1), 20, 26, 60, 66) }, sounds = { { 4, 0x8031 }, { 64, 0x8032 }, { 88, 0x8033 } } } } })
mark() equip(revolver) hold_with_both(revolver, AT_SIDE) frames(150) check(since("so it is loaded as what has something to open"), "how the revolver is loaded")
for _ = 1, 4 do shoot(revolver) end check(not shut() and revolver.o.props.BulletNumber == 2, "it does not shoot with some in it") to_belt() grab() check(since("takes ammunition: there is room for 4"), "it does not take rounds with the gun closed") put_left(at_gun(revolver, CYLINDER)) frames(6) check(since("@unlock") and not since("goes in") and #revolver.puts == 0, "closed, they go in, or it does not say how to open it") away()
mark() put_left(at_gun(revolver, CYLINDER + cm(12, 10, 28))) frames(2) grab() check(not shut() and not since("comes out"), "it opens from afar") away()
put_left(at_gun(revolver, CYLINDER)) frames(2) check(sim.doing() & HOLD == HOLD, "in the middle of the revolver, the grip is not for it") grab() check(shut() and heard(revolver) == 0x8031, "it does not open")
do local _, turn = drawn(revolver, "_01") local by = W.angle(turn * V3(1, 0, 0), V3(1, 0, 0)) check(by > 5 and by < 75, "it is open at once: %.0f degrees", by) end away() frames(20)
check((revolver.part._04.size or V3(1, 1, 1)).x == 1, "after the frame, what was in it is not seen") for k = 1, 12 do hand.rq = Y(k) W.reach() frame() end check(shut(), "it closes when the hand turns a bit") for k = 11, 0, -1 do hand.rq = Y(k) W.reach() frame() end
do local _, turn = drawn(revolver, "_01") W.same_turn(turn, Z(-85), "open, its cylinder") local _, _, size = drawn(revolver, "_04") check(size == 0, "the ones before are seen in it") end mark() pull() check(since("@close"), "it does not say that it is open")
to_belt() grab() check(since("takes ammunition: there is room for 4"), "there are no rounds at the belt") put_left(at_gun(revolver, CYLINDER)) frames(6) check(revolver.o.props.BulletNumber == 6 and heard(revolver) == 0x8032 and shut(), "they do not go in: %d", revolver.o.props.BulletNumber) away()
put_left(at_gun(revolver, CYLINDER)) frames(2) grab() check(not shut() and heard(revolver) == 0x8033 and since("closed, with 6 in it"), "it does not close") away() frames(20) home(revolver, "_01", "closed, its cylinder")
shoot(revolver) put_left(at_gun(revolver, CYLINDER)) frames(2) grab() away() check(shut(), "it does not open again") mark() for k = 1, 6 do hand.rq = Y(0) * Z(6 * k) W.reach() frame() end check(since("closed with a flick, with 5 in it") and not shut(), "a flick does not close it") hand.rq = Y(0) W.reach() frames(30)
-- Loaded in a menu, with rounds in the other hand: they do not go into what is closed.
shoot(revolver) put_left(at_gun(revolver, CYLINDER)) frames(2) grab() away() to_belt() mark() grab() check(since("takes ammunition: there is room for 2"), "there are none for two") for k = 1, 6 do hand.rq = Y(0) * Z(6 * k) W.reach() frame() end hand.rq = Y(0) W.reach() frames(3) check(not since("closed with a flick"), "it closes with the rounds in the other hand")
revolver.o.props.BulletNumber, revolver.room = 6, 0 frames(60) put_left(at_gun(revolver, CYLINDER)) frames(6) check(not since("goes in") and not shut() and #revolver.puts == 1, "closed, they go in") away() home(revolver, "_01", "loaded in a menu, its cylinder")

---------------------------------------------------------------- a tank: nothing to pull, and only its movements say what comes out
local burner = real("wp4200", { muzzle = cm(0, 5, 45), front = 5, has = 1, room = 99, parts = { _03 = cm(0, 0, 5), _06 = cm(0, -4, 12) }, moves = {
    { name = "wp4200_RELOAD", last = 80, joints = { _06 = goes(V3(0, -0.19, -0.02), 10, 20, 50, 58) }, sounds = { { 12, 0x8041 }, { 56, 0x8042 } } } } })
mark() equip(burner) hold_with_both(burner, AHEAD) frames(150) check(since("so it is loaded as what has a magazine: its way out 0.00 -0.99 -0.10"), "how the flamethrower is loaded") shoot(burner) check(shut(), "an empty flamethrower")
local TANK = cm(0, -4, 12) + V3(0, -0.99, -0.1) * 0.13 put_left(at_gun(burner, TANK)) frames(2) grab() check(heard(burner) == 0x8041, "its tank does not come out") away() to_belt() grab() frames(30) as_the_other(burner, "_06", V3(0.02, 0, 0), "a tank in the hand") as_the_character("around a tank") put_left(at_gun(burner, TANK)) frames(6)
check(burner.o.props.BulletNumber == 100 and heard(burner) == 0x8042 and not shut(), "with a tank in it, it does not work: %d", burner.o.props.BulletNumber) frames(30) home(burner, "_06", "the tank") away()

---------------------------------------------------------------- what the movements say, when it cannot be
-- The hand of the character takes the magazine to a side at once: the way out is the one of the table.
local aside = real("wp0600", { muzzle = cm(0, 8, 16), has = 3, room = 9, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) }, moves = { { name = "wp0600_RELOAD", last = 60, joints = { _04 = goes(V3(0.15, 0, 0), 10, 20, 40, 48) } } } })
mark() equip(aside) frames(40) check(since("to 1.00 0.00 0.00") and since("so it is loaded as what has a magazine: its way out 0.00 -0.96 -0.28"), "a magazine that goes to a side")
-- A gun that goes away while its movements are read.
local many = {} for k = 1, 40 do many[k] = { name = "wp0700_" .. k, last = 10, joints = {} } end
local gone = real("wp0700", { muzzle = cm(0, 8, 16), has = 3, room = 9, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) }, moves = many })
mark() equip(gone) check(since("the wp0700 hangs from") and not since("the wp0700 moves"), "it is read too soon") seen_at[gone], equipment.props.EquipWeapon, gone.go.valid = nil, pistol.o.at, false frames(80) check(not since("ERROR") and not since("the wp0700 moves"), "a gun that is gone")

---------------------------------------------------------------- what has no parts, and what is not in the hand
-- The rocket launcher of the game: its muzzle is ahead, but where it says that its shots come out is beside the hand, and it does not go
-- where the fingers do. It is a child of the hand, so it is in it.
local launcher = real("wp8400", { muzzle = cm(0, 1, 58), front = 75, away = V3(-0.02, 0.05, 0.1), has = 1, room = 0, parts = {} })
launcher.param.stubborn, launcher.param.name = true, "_00"
mark() equip(launcher) frames(20) check(since("the wp8400 hangs from r_weapon: in the hand") and not since("is not held by the hand") and sim.doing() & GUN == GUN and not shut(), "the launcher is not in the hand")
local p, q = now().guns[launcher][3][1], now().guns[launcher][3][2] points(q * V3(0, 0, 1), W.face() * hand.rq * V3(0, 0, -1), "the launcher goes where the hand points")
hand.rq = Y(-25) * X(12) W.reach() frames(10) p, q = now().guns[launcher][3][1], now().guns[launcher][3][2] points(q * V3(0, 0, 1), W.face() * hand.rq * V3(0, 0, -1), "the launcher, to a side")
M["app.ropeway.ExtraJoint"].get_Position = function(o) local p, q = W.world(o.joint()) return p + q * (o.off or V3(0, 0, 0)) end
do local at, x, y, z = sim.aim(launcher.o.at, V3(19, 1.9, 30), Y(130), "shot") near(at, p, "where its rocket is from", 1e-4) points(z, q * V3(0, 0, 1), "where its rocket goes", 0.05) end hand.rq = Y(0) W.reach() frames(5)
do -- The game can measure it from the joint of the flash and further back: it is where the joint is. A bit of that is as the game says.
    local spot = W.O[launcher.o.props.MuzzleJoint] launcher.param.stubborn, launcher.param.name, spot.off = false, "vfx_muzzle1", V3(0, 0, -0.4) frames(5)
    local function from() return now().guns[launcher][3][1], now().guns[launcher][3][2], (sim.aim(launcher.o.at, V3(19, 1.9, 30), Y(0), "shot")) end
    local p, _, at = from() near(at, p, "where its rocket is from, with its joint", 1e-4) spot.off = V3(0, 0, 0.01) frames(5) local p, q, at = from() near(at, p + q * V3(0, 0, 0.01), "a bit further", 1e-4)
    spot.off, launcher.param.stubborn, launcher.param.name = nil, true, "_00" frames(5)
end
-- Slung on the back: the same gun copies the place of another joint, and nobody aims with it.
launcher.hangs.fields.Joint, launcher.go.transform.on = W.T.named.spine_2, nil mark() frames(20) check(since("the wp8400 hangs from spine_2: put away"), "it does not see that it is put away") launcher.hangs.fields.Joint, launcher.go.transform.on = nil, W.R_.weapon mark() frames(20) check(since("the wp8400 hangs from r_weapon: in the hand"), "nor that it is back")
-- Or it is a child of another joint; or of one that nobody knows, and then it is in the hand if it is near it.
launcher.go.transform.on = W.T.named.spine_2 mark() frames(20) check(since("the wp8400 hangs from spine_2: put away"), "a child of the back is in the hand")
do local h = launcher.hangs.fields local was = h.OfsetPosition h.OfsetPosition, launcher.go.transform.on = was + V3(0.5, 0, 0), { props = { Name = "nobody" }, go = W.T.go } mark() frames(20) check(since("the wp8400 is not held by the hand"), "far from the hand, it is in it") h.OfsetPosition = was end
launcher.go.transform.on = W.R_.weapon frames(20)

---------------------------------------------------------------- the other ways of loading
equip(second) second.o.props.BulletNumber, second.room = 1, 11 frames(60) check(since("the wp0400 moves in 0 ways") or said("the wp0400 moves in 0 ways"), "a gun without movements") shoot(second) frames(3) near(drawn(second, "_01"), cm(0, 7, 2), "without movements, the slide goes back", 2e-3)
second.part._01.pos = second.part._01.pos + cm(0, 0, -3.1) mark() frames(30) check(since("with nothing left its slide stays 3.1 cm back"), "it does not see how far back the game has it") near(drawn(second, "_01"), cm(0, 7, 2.9), "with nothing left, the slide as the game has it", 2e-3) second.part._01.pos = second.part._01.props.BaseLocalPosition * 1
away() second.o.props.BulletNumber, second.room = 3, 9
W.in_scene.GUI_RemainingBullet = W.bullets.go frames(60)
local function press(b) sim.pad(b) frames(2) sim.pad(0) frames(1) end
local function choose(name, way, k) sim.pad(6) frames(3) sim.pad(0, 0, 0, true) frames(3) W.to_option(press, "Hands and guns", name) for _ = 1, k or 1 do press(way) end press(0x2000) press(0x2000) frames(12) end
-- From the belt: it goes in, with the one before in the gun, as in version 11; and nothing has to be pulled.
local function kept_load() local v for i = lines_of, #lines do v = tonumber(lines[i]:match("@keep (%d+)")) or v end return v and v >> 26 & 3 end
mark() choose("Reload", 0x20, 2) check(since("the player chooses: load belt") and kept_load() == 2, "from the belt is not chosen, or kept") to_belt() grab() check(since("takes ammunition: there is room for 9"), "from the belt, there is none") put_left(at_gun(second, cm(3, 3, 2))) frames(8) sim.pad(0) frames(120) check(second.loads == 1 and second.o.props.BulletNumber == 12 and not shut() and not since("comes out"), "from the belt: %d", second.o.props.BulletNumber) away()
put_left(at_gun(second, BUTT)) frames(2) grab() check(not since("comes out"), "from the belt, the magazine comes out") away() for _ = 1, 12 do shoot(second) end check(not shut(), "from the belt, the trigger does nothing with an empty gun")
-- With Circle only.
mark() choose("Reload", 0x20) check(since("the player chooses: load button") and kept_load() == 1, "with Circle only is not chosen, or kept") to_belt() grab() check(not since("takes ammunition") and sim.doing() & HOLD == 0, "with Circle only, there is ammunition at the belt") away() choose("Reload", 0x20) check(since("the player chooses: load parts") and kept_load() == 0 and shut(), "part by part again")
do local clicks = W.clicks() put_left(at_gun(second, BUTT)) frames(2) grab() check(W.clicks() == clicks + 1, "without sounds of its own, nothing is heard") away() end
-- What the hands feel: all of it, half, nothing.
do
    local function felt() local was = select(4, sim.doing()) put_left(at_gun(second, BUTT)) frames(1) local first = select(4, sim.doing()) frames(8) check(select(4, sim.doing()) == first and (first == was or first & 0xff <= 60), "near a part of the gun, the hand is told more than once") grab() local v = select(4, sim.doing()) check(first ~= was or v == was, "the hand is not told that it is near a part of the gun") away() to_belt() grab() put_left(at_gun(second, BUTT)) frames(4) away() return v ~= was and v & 0xff or 0 end
    second.o.props.BulletNumber, second.room = 3, 9 frames(60) local all = felt() choose("Vibration", 0x20) local half = felt() choose("Vibration", 0x20) local none = felt() check(all == 120 and half == 60 and none == 0, "what the hands feel: %d, %d, %d", all, half, none) choose("Vibration", 0x20)
end

---------------------------------------------------------------- what can go wrong
-- The movements of a gun are read once the loader has it written down that they are going to be. If the game closes in the middle twice, never again.
do -- the first time of all, when all of this began
    local how = "" for _, l in ipairs(lines) do local v = tonumber(l:match("@keep (%d+)")) v = v and tostring(v >> 28 & 3) if v and v ~= how:sub(-1) then how = how .. v end end
    check(how:match("^0?12$"), "what is written down the first time: %s", how)
end
local function again(reads, language) -- -> what is written down last, when it is read, what is written down first, and frames from that to when it is read
    sim.fire("reset") mark() W.start(1 | 1 << 2 | 64 << 4 | 64 << 11 | reads << 28 | (language or 1) << 36 | 2 << 40 | 2 << 42) equipment.props.EquipWeapon = pistol.o.at
    local first, last, wrote, read local from = lines_of
    for k = 1, 400 do
        frame() if k == 60 then W.reach() end
        for i = from, #lines do
            local v = tonumber(lines[i]:match("@keep (%d+)"))
            check(not v or v >> 36 & 15 == 1, "what is written down does not say the language: %s", tostring(v))
            if v then first, last, wrote = first or v >> 28 & 3, v >> 28 & 3, wrote or k end
            if lines[i]:find("the wp0100 moves in 3 ways", 1, true) then read = k end
        end
        from = #lines + 1
    end
    return last, read, first, read and wrote and read - wrote
end
local function fired(w) w.o.props.BulletNumber, w.room = w.o.props.BulletNumber - 1, w.room + 1 frames(2) end -- without the ones that listen: there are several by now
do
    local kept, read, first, waits = again(2) check(kept == nil and read, "it writes it down again, or it does not read them: %s", tostring(kept))
    kept, read, first, waits = again(1, 0) check(kept == 2 and read and first == 3, "after one that did not end: %s, %s", tostring(first), tostring(kept)) check(waits and waits >= 180, "it is not written down before it is done: %s", tostring(waits))
    kept, read = again(3) check(kept == nil and not read and since("the movements of the guns are not read"), "after two: %s", tostring(kept)) check(not shut(), "without its movements, the gun does not shoot") hold_with_both(pistol, AT_SIDE) away()
    put_left(at_gun(pistol, BUTT)) frames(2) grab() check(since("the magazine comes out") and W.clicks() > 0, "without its movements, its magazine does not come out") away() to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(5) away() check(not shut(), "nor goes in")
end
-- A shotgun that does not shoot with the pump of the hand alone, and never has: the character pumps it, as always.
equip(shotgun) shotgun.o.props.BulletNumber, shotgun.room = 4, 2 support = hold_with_both(shotgun, AHEAD) frames(60) hold() fired(shotgun) check(shut(), "it shoots again without the pump, after all") pumps(0.1) frames(50)
check(not shut() and misses() and since("the pump of the hand is not enough for it"), "it never shoots, and it goes on") fired(shotgun) check(not shut(), "the character does not pump it") away() equip(pistol)
-- Something of it fails: the guns are the character's again, and the rest goes on.
mark() W.fail("getReloadableBulletNumber") for _ = 1, 6 do put_left(at_gun(pistol, BUTT)) frames(2) grab() away() end W.fail(nil) check(since("ERROR reload") and not shut() and W.shown() == vr.INSIDE, "it cannot fail") frames(60) check(sim.doing() & (HANDS | GUN) == HANDS | GUN, "after a failure, what it is doing: %d", sim.doing())
mark() put_left(at_gun(pistol, BUTT)) frames(2) grab() check(not since("comes out"), "it goes on after it has failed so many times") away() pistol.o.props.BulletNumber, pistol.room = 5, 7 frames(60)
to_belt() grab() check(since("takes ammunition: there is room for 7"), "after a failure, there is none at the belt") put_left(at_gun(pistol, cm(3, 3, 2))) frames(8) away() frames(120) check(pistol.loads == 1 and pistol.o.props.BulletNumber == 12, "after a failure, it is not loaded from the belt: %d", pistol.o.props.BulletNumber)
end