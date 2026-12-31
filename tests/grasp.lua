-- SPDX-License-Identifier: GPL-3.0-or-later
-- How the character holds a shell when they load a gun, and that the player has it like that in the left hand. A part of tests/scene.lua, with what
-- tests/quick.lua has.
return function(W, H, Q)
local check, new, M, O, equipment, hand, frame, frames, now, near, T = W.check, W.new, W.M, W.O, W.equipment, W.hand, W.frame, W.frames, W.now, W.near, W.T
local real, in_hand, drawn, since, mark, equip, put_left, at_gun, to_belt, away, grab, fist, in_the_fist, home = H.real, H.in_hand, H.drawn, H.since, H.mark, H.equip, H.put_left, H.at_gun, H.to_belt, H.away, H.grab, H.fist, H.in_the_fist, H.home
local GRIP, CIRCLE = 0x400, 0x2000
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
local function cm(x, y, z) return V3(x / 100, y / 100, z / 100) end
local function off(a, b) return math.deg(2 * math.acos(math.min(1, math.abs((a:inverse() * b).w)))) end

---------------------------------------------------------------- the movements of the character
local L, R_ = W.L, W.R_
local by_hash, hash = {}, 5000
for _, j in ipairs(T.joints) do hash = hash + 3 j.props.NameHash = hash by_hash[hash] = j end
-- One of them: moves, where each joint goes in it, from how it was made: what it moves and how it turns, in the axes of what it hangs from.
local function movement(name, last, moves, kind)
    return { name = name, last = last, tree = kind == "tree", pose = function(o, h, f, d)
        local j = by_hash[h]
        local how = j and moves[j.props.Name]
        if not how then return false end
        local at, turn = how(f)
        d.ValidPosition, d.ValidRotation, d.Position, d.Rotation = at ~= nil, turn ~= nil, at or V3(9, 9, 9), turn or X(77)
        return true
    end }
end
local function base(j) return j.props.BaseLocalPosition, j.props.BaseLocalRotation end
local function where(move, j, f) -- a joint in one of them
    if not j then return V3(0, 0, 0), Y(0) end
    local p, q = base(j)
    local how = move[j.props.Name]
    if how then local at, turn = how(f) p, q = at or p, turn or q end
    local up, uq = where(move, j.up, f)
    return up + uq * p, (uq * q):normalized()
end
-- A shell in the left hand: where, in the axes of the wrist, and how it is turned there.
local AT, HOW = V3(0.115, -0.035, 0.03), (Y(-70) * X(25)):normalized()
local BENT = 33                         -- degrees that the fingers are bent while they have it
local out = { from = 42, to = 58, back = 64 } -- it is in the hand, it goes in, it is in
local function shell(f) -- in the axes of the gun, from where it is in it
    if f < out.from or f >= out.back then return V3(0, 0, 0) end
    local k = math.min(1, (f - out.from) / (out.to - out.from))
    return V3(-0.01, -0.07, -0.08) * (f < out.to and 1 - 0.5 * k or 0.5 * (out.back - f) / (out.back - out.to))
end
local function loading(w, how) -- of the character, for that gun: the left wrist is where it has the shell, or not
    local move = {}
    move.spine_2 = function(f) local p, q = base(T.named.spine_2) return nil, (q * X(8 * math.sin(f / 20))):normalized() end
    move.r_arm_humerus = function(f) local _, q = base(R_.shoulder) return nil, (q * Z(20 + 5 * math.sin(f / 15))):normalized() end
    move.r_weapon = function(f) local p, q = base(R_.weapon) return p + cm(1, 0, 0.5), (q * Y(6)):normalized() end
    move.l_arm_radius = function(f) local _, q = base(L.elbow) return nil, (q * X(-40)):normalized() end
    move.l_arm_wrist = function(f)
        local h = w.hangs.fields
        local jp, jq = where(move, R_.weapon, f)
        local gp, gq = jp + jq * h.OfsetPosition, jq * h.OfsetRotation
        local root, all = w.go.transform.joints[1], w.go.transform.joints[2]
        local _, aq = base(all)
        local p = all.props.BaseLocalPosition + aq * w.part._04.props.BaseLocalPosition + shell(f) -- as the gun has it then
        local sp, sq = gp + gq * p, gq
        local slip = how.slips and how.slips(f) or V3(0, 0, 0)
        local wq = (sq * (how.turns and how.turns(f) or Y(0)) * HOW:inverse()):normalized()
        local wp = sp - wq * (AT + slip)
        local up, uq = where(move, L.wrist.up, f)
        return uq:inverse() * (wp - up), (uq:inverse() * wq):normalized()
    end
    for i, j in ipairs(L.fingers) do move[j.props.Name] = function(f) return nil, (j.props.BaseLocalRotation * X(f >= out.from and f < out.back and BENT + i / 10 or 5)):normalized() end end
    return move
end
local BANK = "via.motion.MotionBank"
local motion = new("via.motion.Motion", { banks = {} })
W.condition.props.Motion = motion.at
local many, asked, most, looks = 0, 0, 0, 0
do -- how many of them are looked at in a frame
    local one = M["via.motion.Motion"].getMotionInfoByIndex
    M["via.motion.Motion"].getMotionInfoByIndex = function(o, ...) if o == motion then asked, many = asked + 1, many + 1 end return one(o, ...) end
    local goes_on = W.goes_on
    W.goes_on = function(k) goes_on() most, many, looks = math.max(most, many), 0, k end
end
local function banks(...) motion.banks = {} for i, moves in ipairs({ ... }) do motion.banks[i] = new(BANK, { props = { BankID = 40 + i }, moves = moves }) end end

local function shotgun(name, last)
    return real(name or "wp1000", { muzzle = cm(0, 3, 57), front = 21, has = 2, room = 4, parts = { _01 = cm(0, 0, 42), _04 = cm(0, 0, 25) }, moves = {
        { name = "wp1000_0001_SG01_BlowBack", last = 87, joints = { _01 = H.slides(0.048, 20, 30, 40, 50) } }, { name = "wp1000_0006_SG01_Reload", last = last or 190, joints = { _04 = shell } } } })
end
local function in_left_hand(w, what) -- as the character has it
    local d, wrist = H.seen_at[w]._04, now().wrist
    local back = wrist[2]:inverse()
    near(back * (d[1] - wrist[1]), AT, what .. ": where it is in the hand", 2e-3) check(off(back * d[2], HOW * w.part._04.props.BaseLocalRotation) < 1, "%s: how it is turned there, %.0f degrees", what, off(back * d[2], HOW * w.part._04.props.BaseLocalRotation)) check(d[3] == 1, "%s: nobody sees it", what)
    for i, j in ipairs(L.fingers) do local by = off(now().fingers[i], j.props.BaseLocalRotation * X(BENT + i / 10)) check(by < 1, "%s: a finger is %.0f degrees from there", what, by) end
end
local function take(k) away() to_belt() grab() frames(k or 40) end
local function idle(name, last) return movement(name, last, {}) end

---------------------------------------------------------------- it is found
local gun = shotgun()
local lots = {} for k = 1, 60 do lots[k] = idle("pl0000_WALK_" .. k, 20 + k) end
banks(lots, { idle("pl0000_SG01_Aim", 190), movement("pl0000_tree", 190, {}, "tree"), movement("pl0000_1000_0006_SG01_Reload", 190.4, loading(gun, {})), idle("pl0000_SG01_Reload_Short", 72) }, { idle("pl0000_other", 191) })
mark() equip(gun) H.hold_with_both(gun, Q.AHEAD) frames(500)
check(since("of the 65 movements of pl0000, those that take as long as wp1000_0006_SG01_Reload: pl0000_1000_0006_SG01_Reload, pl0000_SG01_Aim, pl0000_other"), "it does not say which ones it looks at") check(most > 0 and most <= 12, "too many of them in one frame: %d", most)
check(since("so what goes into the wp1000 is held as pl0000_1000_0006_SG01_Reload does from 42 to 61: at 2.4 -1.2 2.1 cm from the middle of the left hand"), "it does not say how it is held") check(since("ERROR") == nil, "it fails") check(Q.states(40):sub(-3) == "012", "what is written down of it: %s", Q.states(40))
take() in_left_hand(gun, "a shell in the hand") mark() put_left(at_gun(gun, cm(2, -5, 17)))
do -- and without it the fingers close in another way, little by little
    local first, was, most, whole = {}, {}, 0, 0
    for i in ipairs(L.fingers) do first[i], was[i] = now().fingers[i], now().fingers[i] end
    for _ = 1, 30 do frame() for i in ipairs(L.fingers) do local q = now().fingers[i] most, was[i] = math.max(most, off(was[i], q)), q end end
    for i in ipairs(L.fingers) do whole = math.max(whole, off(first[i], was[i])) end
    check(whole > 10 and most < 0.35 * whole, "the fingers jump: %.1f degrees of %.1f", most, whole)
end
check(since("a shell goes in"), "it does not go in") home(gun, "_04", "the shell, in the gun") away() check(off(now().fingers[1], L.fingers[1].props.BaseLocalRotation * X(10)) < 1, "after it, the fingers are not the game's")
-- The gun is made again: it is known already.
local again, before = shotgun(), asked mark() equip(again) frames(400) check(asked == before and not since("of the 65 movements"), "it is looked for again") take() in_left_hand(again, "a shell of the same gun, made again") away()

---------------------------------------------------------------- it is not
-- Where it goes in the hand of the character it is not still, it is too far from it, or it is a moment: in the fist.
local k = 0
for _, t in ipairs({
    { "that slips", { slips = function(f) return V3(0.004, 0, 0) * (f - 42) end } }, { "that turns in it", { turns = function(f) return X(4 * (f - 42)) end } }, { "far from the hand", { slips = function() return V3(0.2, 0, 0) end } }, { "for a moment", { slips = function(f) return V3(0, 0, f % 6 < 3 and 0 or 0.05) end } },
}) do
    k = k + 1
    local w = shotgun("wp1" .. k .. "00") -- of another name: of none of them is anything known
    w.go.name = "wp1100_" .. k
    banks({ movement("pl0000_1000_0006_SG01_Reload", 190, loading(w, t[2])) }) mark() equip(w) H.hold_with_both(w, Q.AHEAD) frames(400)
    check(since("is not in the left hand in any of them") and not since("is held as"), "%s: it is taken for how it is held", t[1]) take() in_the_fist(w, "_04", t[1]) fist(t[1]) away()
end
-- None that takes as long, no movements, or none of the character at all.
for i, t in ipairs({ { "none as long", { { idle("pl0000_SG01_Reload", 150) } } }, { "none", {} }, { "no character", nil } }) do
    local w = shotgun("wp1100") w.go.name = "wp1100_none" .. i if t[2] then banks(table.unpack(t[2])) else W.condition.props.Motion = nil end
    mark() equip(w) H.hold_with_both(w, Q.AHEAD) frames(500) check(not since("is held as") and not since("ERROR"), "%s: it is found, or it fails", t[1]) take() in_the_fist(w, "_04", t[1]) away()
end
W.condition.props.Motion = motion.at
check(looks > 20 and looks < 200, "its movements are looked at in too few frames: %d in one", looks)

---------------------------------------------------------------- in the middle of it
-- The gun is put away: it goes on when it is back.
local w = shotgun("wp1100") w.go.name = "wp1100_later" local more = {} for i = 1, 400 do more[i] = idle("pl0000_WALK_" .. i, 20 + i % 90) end
banks(more, { movement("pl0000_SG01_Reload", 190, loading(w, {})) }) before = asked mark() equip(w) for _ = 1, 600 do frame() if asked > before + 60 or since("is held as") then break end end check(asked > before and not since("is held as"), "it is not in the middle of it: %d", asked - before)
equip(Q.pistol) frames(100) check(not since("is held as"), "it is found without the gun") equip(w) frames(400) check(since("is held as pl0000_SG01_Reload"), "it does not go on") take() in_left_hand(w, "after it is back") away()

---------------------------------------------------------------- what is written down
-- The game closes in the middle of one of these twice: they are not done again, and the rest goes on.
local function start(holds, twins) -- everything from nothing, with that written down
    sim.fire("reset") mark() W.start(1 | 1 << 2 | 64 << 4 | 64 << 11 | 2 << 28 | 1 << 36 | holds << 40 | twins << 42) equipment.props.EquipWeapon = gun.o.at frames(60) W.reach()
end
banks({ movement("pl0000_1000_0006_SG01_Reload", 190, loading(gun, {})) })
start(1, 2) H.hold_with_both(gun, Q.AHEAD) frames(600) check(Q.states(40, H.from()) == "32" and since("is held as"), "after one time that did not end: %s", Q.states(40, H.from()))
start(3, 2) H.hold_with_both(gun, Q.AHEAD) frames(600) check(Q.states(40, H.from()) == "" and not since("is held as") and since("how the character holds what goes into a gun is not looked at"), "after two: %s", Q.states(40, H.from())) take() in_the_fist(gun, "_04", "after two") away()
before = #Q.others equipment.props.EquipWeapon = Q.pistol.o.at frames(400) check(#Q.others == before + 1, "after those of the shells, there is one magazine")
start(2, 1) equipment.props.EquipWeapon = Q.pistol.o.at frames(600) check(Q.states(42, H.from()) == "32" and since("has another magazine to be seen"), "after one time that the magazine did not come: %s", Q.states(42, H.from()))
start(2, 3) before = #Q.others equipment.props.EquipWeapon = Q.pistol.o.at frames(600) check(Q.states(42, H.from()) == "" and #Q.others == before and since("only one magazine is seen at once"), "after two that it did not: %s", Q.states(42, H.from()))
-- A character whose hands are not one the other in a mirror: the fingers are as they have them to hold the gun.
do
    local j = T.named.l_hand_ring_1 local p = j.props.BaseLocalPosition j.props.BaseLocalPosition = p + V3(0, 0, 0.04) banks({})
    gun.go.name = "wp1100_unlike" start(3, 2) check(since("one hand is not the other in a mirror"), "it does not see that they are not alike") H.hold_with_both(gun, Q.AHEAD) take() in_the_fist(gun, "_04", "with other hands") H.as_the_character("with other hands") away() j.props.BaseLocalPosition = p
end
-- It does not get to it, as there is no gun: that says nothing of whether it can be done.
start(2, 0) equipment.props.EquipWeapon = Q.pistol.o.at Q.broken("late") frames(700) check(Q.states(42, H.from()) == "10", "when it does not come: %s", Q.states(42, H.from())) Q.broken(nil)
end
