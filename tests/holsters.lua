-- SPDX-License-Identifier: GPL-3.0-or-later
-- What the hands do around the guns that are loaded by their parts: where they are put away, what the button of loading does for who loads only
-- by hand, and a left hand that goes by without taking the gun. A part of tests/scene.lua, with the guns and the tools of tests/reload.lua.
return function(W, H)
local check, new, M, equipment, condition, hand, frame, frames, now, near, points = W.check, W.new, W.M, W.equipment, W.condition, W.hand, W.frame, W.frames, W.now, W.near, W.points
local real, slides, goes, in_hand, fist, as_the_other, home, drawn, since, mark, ways, shut, pull, shoot, equip, hold_with_both, put_left, at_gun, to_belt, away, grab, place, as_the_character, in_the_fist = H.real, H.slides, H.goes, H.in_hand, H.fist, H.as_the_other, H.home, H.drawn, H.since, H.mark, H.ways, H.shut,
    H.pull, H.shoot, H.equip, H.hold_with_both, H.put_left, H.at_gun, H.to_belt, H.away, H.grab, H.place, H.as_the_character, H.in_the_fist
local HOLD, GUN, AIM, BUTTON, HOLSTER, GRIP, RIGHT_GRIP, CIRCLE = 4, 16, 32, 512, 1024, 0x400, 0x800, 0x2000
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
local function cm(x, y, z) return V3(x / 100, y / 100, z / 100) end
local function doing(what) return sim.doing() & what ~= 0 end
local function felt() return select(5, sim.doing()) end -- by the right hand

---------------------------------------------------------------- the guns, as those of the console, and where the character has them
local AT_SIDE, AHEAD = V3(-0.02, -0.07, -0.02), V3(-0.34, 0.14, 0.02) -- where the wrist of the left hand goes with both on a pistol, and on a long gun
local pistol = real("wp0000", { muzzle = cm(0, 8, 16), turned = X(90), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _03 = cm(0, 5, 9), _04 = cm(0, 1, 0) } })
local magnum = real("wp3000", { muzzle = cm(0, 7, 15), has = 5, room = 2, parts = { _01 = cm(0, 5, 7), _02 = cm(0, 4, -3), _04 = cm(0, 0, 0) }, moves = { { name = "wp3000_RELOAD", last = 90, joints = { _04 = goes(V3(0, -0.12, -0.03), 10, 20, 50, 58), _01 = slides(0.08, 0, 1, 70, 74) } } } })
local shotgun = real("wp1000", { muzzle = cm(0, 3, 57), front = 21, has = 2, room = 4, parts = { _01 = cm(0, 0, 42), _04 = cm(0, 0, 25) } })
local smg = real("wp2200", { muzzle = cm(0, 10, 39), front = 21, has = 9, room = 21, parts = { _01 = cm(-1, 12, 12), _02 = cm(0, 13, 27), _04 = cm(0, 2, 15) }, moves = { { name = "wp2200_RELOAD", last = 60, joints = { _04 = goes(V3(0.62, -0.57, 0.54) * 0.12, 10, 20, 40, 48) } } } })
local revolver = real("wp0300", { muzzle = cm(0, 8, 16), has = 2, room = 4, parts = { _01 = cm(0, 6, 4), _02 = cm(0, 8, -2), _04 = cm(0, 6, 4) }, moves = {
    { name = "wp0300_RELOAD", last = 100, joints = { _01 = function(f) return nil, Z(-85 * math.max(0, math.min(1, f / 10, (90 - f) / 10))) end, _04 = goes(V3(0, 0, -0.1), 20, 26, 60, 66) } } } })
local SLOT, BAG, LIST = "app.ropeway.inventory.Slot", "app.ropeway.survivor.Inventory", "System.Collections.Generic.List`1<app.ropeway.inventory.Slot>"
local TYPES = sdk.find_type_definition("app.ropeway.EquipmentDefine.WeaponType")
local function slot(index, w) return new(SLOT, { props = { Index = index, WeaponType = w and TYPES:get_field(w.go.name:upper()):get_data(nil) or -1, IsMainWeapon = w ~= nil, BulletID = w and 7 or 0 }, w = w }) end
local nothing, herb = slot(-1), slot(0)
local bag = { all = { herb, slot(3, pistol), slot(4, revolver), slot(6, smg), slot(5, shotgun) }, main = nothing, asked = {}, bullets = 100 }
bag.near = { bag.all[2], herb, bag.all[5] } -- of the four directions
M[LIST] = { get_Count = function(o) return #o.list end, get_Item = function(o, i) return o.list[i + 1].at end }
local function of(index) for _, s in ipairs(bag.all) do if s.props.Index == index then return s end end end
local function changes(to, index) -- the game waits for another gun
    bag.asked[#bag.asked + 1] = index
    if bag.refuses then return false end
    bag.main = to
    W.wants(to.w and to.w.o.at and to.w)
    return true
end
M[BAG] = { get_MainSlot = function() return bag.main.at end, getNumber = function(_, id) check(id == 7, "it counts something else: %s", tostring(id)) return bag.bullets end, get_Slots = function() return new(LIST, { list = bag.all }).at end, get_ShortcutSlots = function() return new(LIST, { list = bag.near }).at end, getSlot = function(_, i) local s = of(i) return s and s.at end,
    unequipSlot = function(_, i) check(bag.main.props.Index == i, "another gun is put away: %d", i) return changes(nothing, -i) end, equipSlot = function(_, i) return changes(of(i), i) end }
local function has(w) for _, s in ipairs(bag.all) do if s.w == w then bag.main = s end end equip(w) end
local function settle() frames(20) condition.props.IsChangeWeapon = false frames(25) end
local function last() return bag.asked[#bag.asked] end
local HIP, SHOULDER, FRONT = V3(0.22, -0.65, 0.05), V3(0.2, 0, 0.2), V3(0.15, -0.25, -0.4)
local function put_right(at, turn, k) hand.r, hand.rq = at * 1, turn or Y(0) W.reach() frames(k or 6) end
local function squeeze(k) sim.pad(RIGHT_GRIP) frames(k or 3) sim.pad(0) frames(2) end

---------------------------------------------------------------- the holsters
-- The character can be there before what they carry.
away() has(pistol) put_right(HIP) squeeze() check(#bag.asked == 0 and not doing(HOLSTER) and W.said("the character has no inventory yet") and not W.said("ERROR"), "without an inventory, it does something") condition.props.Inventory = new(BAG, {}).at frames(70) check(doing(HOLSTER), "it does not find the inventory") put_right(FRONT) frames(60)
-- A short gun at the hip of the right hand, and out of there again.
away() has(pistol) put_right(FRONT) mark() squeeze() check(#bag.asked == 0 and not doing(HOLSTER), "a gun is put away in the air") local was = felt() put_right(HIP, X(-60)) check(doing(HOLSTER) and felt() ~= was, "at the hip, the hand is not told, or its grip is to aim: %d", sim.doing())
was = felt() frames(100) check(felt() == was, "it is told again and again") squeeze() check(last() == -3 and equipment.props.EquipWeapon == nil and felt() ~= was and since("the right hand puts the wp0000 away at the hip, 0.22 -0.65 -0.05 from the eyes: done"), "the pistol is not put away: %s", tostring(last()))
condition.props.IsChangeWeapon = true squeeze() check(#bag.asked == 1 and since("but the character is busy"), "in the middle of a change, it is changed again") settle() squeeze() check(last() == 3 and equipment.props.EquipWeapon == pistol.o.at and since("the right hand takes the wp0000 out at the hip"), "it is not taken out: %s", tostring(last())) settle()
-- Where that is: at a side of the body, from the waist down. Once in, a bit further.
for _, t in ipairs({ { V3(0.22, -0.42, 0.05), "over the waist" }, { V3(-0.1, -0.65, 0.05), "on the other side, where the ammunition is" }, { V3(0.22, -0.65, -0.25), "ahead" }, { V3(0.55, -0.65, 0), "too far to the side" }, { V3(0.22, -1.1, 0), "at the knees" }, { V3(0.2, -0.3, 0.2), "at the elbow" }, { V3(-0.15, 0, 0.2), "over the other shoulder" },
    { V3(0.2, 0, -0.1), "in front of the face" }, { V3(0.2, 0.35, 0.2), "over the head" } }) do put_right(FRONT) put_right(t[1]) check(not doing(HOLSTER), "%s: it is where a gun is put away", t[2]) end
put_right(FRONT) mark() squeeze() check(not since("where nothing is put away"), "aiming, it says where that is") put_right(V3(0.3, -0.6, -0.25)) squeeze() check(since("the right hand closes where nothing is put away, 0.30 -0.60 0.25 from the eyes"), "close to the hip, it does not say where")
put_right(HIP) put_right(V3(0.22, -0.44, 0.05)) check(doing(HOLSTER), "it is out of there with nothing") put_right(V3(0.22, -0.38, 0.05)) check(not doing(HOLSTER), "it does not get out of there")
-- A grip from before does not count, nor one that goes on.
put_right(FRONT) sim.pad(RIGHT_GRIP) frames(3) put_right(HIP) local many = #bag.asked frames(20) check(#bag.asked == many, "a closed hand puts it away") sim.pad(0) frames(2) sim.pad(RIGHT_GRIP) frames(3) check(#bag.asked == many + 1, "it does not, after that") condition.props.IsChangeWeapon = false frames(90) check(#bag.asked == many + 1, "it goes on while the grip is pressed") sim.pad(0) settle()
-- A long one over the shoulder: with the pistol in the hand, it changes to the long one of the four directions; and at the hip, back.
squeeze() settle() put_right(SHOULDER, X(60)) check(doing(HOLSTER), "over the shoulder, its grip is to aim") squeeze() check(last() == 5 and since("the right hand takes the wp1000 out at the shoulder"), "over the shoulder, the shotgun: %s", tostring(last())) settle()
squeeze() check(last() == -5 and since("the right hand puts the wp1000 away at the shoulder"), "the shotgun is not put away: %s", tostring(last())) settle() squeeze() settle() check(last() == 5, "nor taken out again") put_right(HIP) squeeze() check(last() == 3, "at the hip, with a long gun: %s", tostring(last())) settle()
-- The last one that the hand had, wherever it is in the inventory now; and if it is not in it, another one of that kind.
has(revolver) put_right(FRONT) has(shotgun) put_right(HIP) squeeze() check(last() == 4, "not the last one: %s", tostring(last())) settle() squeeze() settle() bag.all[3].props.Index, bag.all[1].props.Index = 0, 4 squeeze() check(last() == 0, "it is somewhere else in the inventory: %s", tostring(last())) settle() squeeze() settle()
table.remove(bag.all, 3) squeeze() check(last() == 3, "it is not there any more: %s", tostring(last())) settle() squeeze() settle() local kept = table.remove(bag.all, 2) table.remove(bag.near, 1) many, was = #bag.asked, felt() mark() squeeze() check(#bag.asked == many and felt() == was and since("there is no gun for that place"), "without any, it takes something")
put_right(FRONT) frames(80) was = felt() put_right(HIP) check(felt() == was, "with nothing to do there, the hand is told") table.insert(bag.all, 2, kept) table.insert(bag.near, 1, kept) bag.all[1].props.Index = 1
-- When it cannot be: the character is at something, the game does not want, or the player does not.
condition.props.EnabledUpdateShortcut, many = false, #bag.asked mark() squeeze() check(#bag.asked == many and since("but the character is busy"), "it changes when the game does not let the player change") condition.props.EnabledUpdateShortcut = true
bag.refuses, was = true, felt() squeeze() check(#bag.asked == many + 1 and since("the game does not") and felt() == was and equipment.props.EquipWeapon == nil, "the game does not want") bag.refuses = nil squeeze() settle() check(equipment.props.EquipWeapon == pistol.o.at, "and then it does not either")
bag.refuses, was = true, felt() mark() squeeze() check(last() == -3 and since("puts the wp0000 away at the hip") and since("the game does not") and felt() == was and equipment.props.EquipWeapon == pistol.o.at, "it says that it is put away, and it is not") bag.refuses = nil
many = #bag.asked condition.props.IsReload = true squeeze() check(#bag.asked == many, "in a reload, it is put away") condition.props.IsReload = false frames(20)
has(shotgun) put_right(SHOULDER) mark() to_belt() grab() check(since("takes ammunition"), "there are no shells at the belt") many = #bag.asked sim.pad(GRIP | RIGHT_GRIP) frames(3) sim.pad(GRIP) frames(2) check(#bag.asked == many and since("but the character is busy"), "with shells in the other hand, it is put away") away() frames(30)
-- The hip is a side of the body, wherever the body looks.
W.look(Y(-90)) frames(300) put_right(HIP) check(not doing(HOLSTER), "the body has turned, and the hip has not") put_right(Y(-90) * HIP) check(doing(HOLSTER), "the hip is not where the body has it") put_right(Y(-90) * SHOULDER) check(doing(HOLSTER), "nor the shoulder") W.look(Y(0)) frames(300) put_right(FRONT)
-- With both hands on it, up to the shoulder, a long gun is not put away. Behind the head nobody sees the hand: it is where it was seen last, for a moment.
has(shotgun) put_right(V3(0.05, -0.3, -0.12)) local support = hold_with_both(shotgun, AHEAD) put_left(at_gun(shotgun, support)) frames(60) check(doing(HOLD), "the left hand is not on the shotgun") for k = 1, 10 do put_right(V3(0.05, -0.3, -0.12):lerp(V3(0.12, -0.1, 0.08), k / 10), nil, 1) put_left(at_gun(shotgun, support)) frame() end frames(5)
many = #bag.asked check(doing(HOLD) and not doing(HOLSTER), "with both hands, over the shoulder: %d", sim.doing()) squeeze() check(#bag.asked == many, "with both hands on it, it is put away") away() put_right(V3(0.12, -0.1, 0.09)) check(doing(HOLSTER), "with one hand, it is not where it is put away: %d", sim.doing())
hand.right = false W.reach() frames(60) mark() squeeze() check(last() == -5 and since("at the shoulder, 0.12 -0.10 -0.09 from the eyes, where it was seen last: done"), "behind the head, it is not put away: %s", tostring(last())) settle() frames(120) many = #bag.asked squeeze() check(#bag.asked == many, "a hand that nobody has seen for long takes it out")
hand.right = true put_right(SHOULDER) squeeze() settle() put_right(FRONT) check(last() == 5, "seen again, it does not take it out")
put_right(V3(0.3, 0.05, -0.05)) check(not doing(HOLSTER), "it is there before it is") hand.right = false W.reach() frames(3) check(doing(HOLSTER), "on the way over the shoulder nobody sees it any more, and it is not there") hand.right = true put_right(FRONT)
-- Which are short, and which are long.
local before = bag.all bag.near, bag.main, equipment.props.EquipWeapon = {}, nothing, nil frames(30)
for _, t in ipairs({ { "wp0000", HIP }, { "wp0800", HIP }, { "wp2000", HIP }, { "wp3000", HIP }, { "wp7000", HIP }, { "wp1000", SHOULDER }, { "wp2200", SHOULDER }, { "wp4100", SHOULDER }, { "wp4200", SHOULDER }, { "wp4300", SHOULDER }, { "wp8400", SHOULDER } }) do
    bag.all, bag.asked = { herb, slot(7, { go = { name = t[1] }, o = {} }) }, {} put_right(t[2] == HIP and SHOULDER or HIP) squeeze() check(#bag.asked == 0, "the %s, in the other place", t[1]) put_right(t[2]) squeeze() check(last() == 7, "the %s is not in its place", t[1]) condition.props.IsChangeWeapon, bag.main = false, nothing frames(5) put_right(FRONT)
end
bag.all, bag.near = before, { before[2], herb, before[5] }
-- It is there at once, as it is always held: the character does not get the order to change it. And it is not in the hand any more as soon as it is left there.
do
    local function as_held(w) local m = now() return { m.right[2]:inverse() * (m.guns[w][1] - m.right[1]), (m.right[2]:inverse() * m.guns[w][2]):normalized(), m.grip } end
    local function drawn_at_once(what, w, place, turn)
        put_right(FRONT) has(w) frames(60) local held = as_held(w) put_right(place, turn) sim.pad(RIGHT_GRIP) frames(2) check(equipment.props.EquipWeapon == nil and not equipment.waits, "%s: it is still in the hand", what) frames(2) sim.pad(0) frames(20)
        sim.pad(RIGHT_GRIP) frames(2) check(equipment.props.EquipWeapon == w.o.at and not equipment.waits, "%s: it is not in the hand at once", what)
        for k = 1, 60 do
            local its = as_held(w) near(its[1], held[1], what .. ", frame " .. k .. ": where it is in the hand") W.same_turn(its[2], held[2], what .. ", frame " .. k .. ": how it is turned there") for i, q in ipairs(held[3]) do W.same_turn(its[3][i], q, what .. ", frame " .. k .. ": a finger") end
            points(now().guns[w][3][2] * V3(0, 0, 1), W.face() * hand.rq * V3(0, 0, -1), what .. ", frame " .. k .. ": to where it goes") if k == 3 then sim.pad(0) put_right(FRONT, nil, 1) else frame() end
        end
    end
    local orders = W.orders() drawn_at_once("the pistol", pistol, HIP, X(-60)) drawn_at_once("the shotgun", shotgun, SHOULDER, X(60)) drawn_at_once("the shotgun, turned", shotgun, SHOULDER, X(40) * Y(20)) check(W.orders() == orders, "the character is told to change it: %d times", W.orders() - orders)
end
-- Something of it fails: the hands go on, and it is as without it.
W.fail("get_ShortcutSlots") bag.main = nothing equipment.props.EquipWeapon = nil frames(5) mark() for i = 2, #bag.all do bag.all[i].props.IsMainWeapon = false end put_right(HIP) squeeze() check(since("ERROR holsters") and not doing(HOLSTER) and W.shown() == vr.INSIDE, "it cannot fail") W.fail(nil) for i = 2, #bag.all do bag.all[i].props.IsMainWeapon = true end put_right(FRONT)
-- The player does not want them.
W.in_scene.GUI_RemainingBullet = W.bullets.go frames(60) has(pistol)
local function press(b) sim.pad(b) frames(2) sim.pad(0) frames(1) end
local function choose(name, way, k) sim.pad(6) frames(3) sim.pad(0, 0, 0, true) frames(3) W.to_option(press, "Hands and guns", name) for _ = 1, k or 1 do press(way) end press(CIRCLE) press(CIRCLE) frames(12) end
local function written() local v for i = H.from(), #W.lines do v = tonumber(W.lines[i]:match("@keep (%d+)")) or v end return v end
mark() choose("Put the gun away", 0x20) check(since("the player chooses: holster false") and written() >> 38 & 1 == 1, "it is not chosen, or not written down") many = #bag.asked put_right(HIP) squeeze() check(#bag.asked == many and not doing(HOLSTER), "it is put away, and the player does not want that") mark() choose("Put the gun away", 0x20) check(written() >> 38 & 1 == 0, "nor back")
squeeze() check(#bag.asked == many + 1, "it does not put it away again") settle() squeeze() settle() put_right(FRONT)

---------------------------------------------------------------- a left hand that goes by does not take the gun
local BUTT = cm(0, 1, 0) + V3(0, -0.96, -0.28) * 0.115
local function takes() return since("the left hand takes the wp0000") end
support = hold_with_both(pistol, AT_SIDE) away() mark() put_left(at_gun(pistol, support)) frames(10) away() check(not takes(), "a hand that goes by takes it") for k = 0, 40 do put_left(at_gun(pistol, support + V3(0, 0.1 - 0.005 * k, 0))) frame() end check(not takes(), "a hand that moves takes it")
away() mark() put_left(at_gun(pistol, support)) frames(45) check(takes() and doing(HOLD), "a hand that rests there does not take it") away() check(since("lets go of the wp0000"), "it does not let go of it")
-- At the belt its grip is for the ammunition, also when there is none to take: it does not take the knife out.
pistol.room, bag.bullets = 0, 0 to_belt() check(doing(HOLD), "with nothing to take there, its grip is for the knife") grab() frames(25) fist("closed, with nothing in it") pistol.room, bag.bullets = 7, 100 away()
-- Without its magazine, or with nothing to shoot, it goes there to load it: it does not take it, but with its grip it does.
mark() put_left(at_gun(pistol, BUTT)) frames(4) grab() sim.pad(0) check(since("the magazine comes out, with 5 in it"), "the magazine does not come out") put_left(at_gun(pistol, support)) frames(80) check(not takes(), "without its magazine, and one in the chamber, it takes it by itself") to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(6) away() check(since("a magazine goes in"), "it does not go in") pistol.o.props.BulletNumber, pistol.room = 5, 7
for _ = 1, 5 do shoot(pistol) end mark() put_left(at_gun(pistol, support)) frames(80) check(not takes(), "it takes an empty gun by itself") grab() frames(10) check(takes(), "its grip does not take an empty gun") away() mark() put_left(at_gun(pistol, BUTT)) frames(4) grab() check(since("the magazine comes out"), "the magazine does not come out") sim.pad(0) frames(2)
put_left(at_gun(pistol, support)) frames(80) check(not takes(), "without its magazine, it takes it by itself") to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(6) check(since("a magazine goes in"), "it does not go in") sim.pad(0) put_left(at_gun(pistol, support)) frames(80) check(not takes() and shut(), "with the slide still to pull, it takes it by itself")
put_left(at_gun(pistol, cm(0, 11, 1))) frames(4) grab() put_left(at_gun(pistol, cm(0, 11, -6))) frames(6) sim.pad(0) frames(3) check(not shut(), "it is not ready") mark() put_left(at_gun(pistol, support)) frames(45) check(not takes(), "it takes it right after the slide") frames(50) check(takes(), "it never takes it after that") away()
-- Holding it close to the magazine, its grip is to hold it, unless it is clearly for that one.
local far = (support - BUTT):length() local between = BUTT:lerp(support, (1 - 0.015 / far) / 2) put_left(at_gun(pistol, support)) frames(45) mark() for k = 1, 10 do put_left(at_gun(pistol, support:lerp(between, k / 10))) frame() end grab() check(doing(HOLD) and not since("the magazine comes out"), "a hand that holds it takes the magazine out") sim.pad(0) away() put_left(at_gun(pistol, between)) frames(3) grab() check(since("the magazine comes out"), "nor one that comes for it") sim.pad(0) away() pistol.o.props.IsReload = false
to_belt() grab() put_left(at_gun(pistol, BUTT)) frames(6) away() pistol.o.props.BulletNumber, pistol.room = 5, 7 frames(60)
-- And holding it, when nothing is left it lets go of it sooner.
put_left(at_gun(pistol, support)) frames(45) mark() put_left(at_gun(pistol, support + V3(0.22, 0, 0))) frames(15) check(doing(HOLD) and not since("lets go of the wp0000"), "a bit away from it, it lets go of it") for _ = 1, 12 do shoot(pistol) end frames(10) check(since("lets go of the wp0000"), "empty, the hand that goes to load it goes on holding it") away() pistol.o.props.BulletNumber, pistol.room = 5, 7 frames(60)

---------------------------------------------------------------- only by hand: the button takes the magazine out
local function circle(k) sim.pad(CIRCLE) frames(k or 3) sim.pad(0) frames(3) end
mark() circle() check(not since("comes out") and not doing(BUTTON), "with the game to load it too, the button takes the magazine out") choose("Reload", 0x20) check(since("the player chooses: load manual") and written() >> 26 & 3 == 3 and doing(BUTTON), "only by hand is not chosen, or not written down: %d", sim.doing())
mark() to_belt() grab() check(since("takes ammunition"), "there is none with the one before in the gun") put_left(at_gun(pistol, BUTT)) frames(4) check(since("@full") and not since("goes in"), "it does not say that the button takes it out") away() mark() local puts = #pistol.puts circle(20) check(ways("the wp0000: the magazine comes out, with 5 in it and room for 7") == 1 and #pistol.puts == puts, "the button does not take it out, or it does it many times: %d", ways("comes out"))
frames(30) local a = select(4, drawn(pistol, "_04")) frames(120) local b = select(4, drawn(pistol, "_04")) check(a.y - W.T.pos.y < 1.3 and math.abs(b.y - W.T.pos.y - 0.012) < 2e-3, "it does not fall") circle() check(since("@magazine") and ways("comes out") == 1, "without a magazine, the button says nothing")
to_belt() grab() frames(30) as_the_other(pistol, "_04", V3(0, -0.04, -0.012), "the magazine, in a hand at the belt") as_the_character("at the belt") mark() sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) frames(3) check(not since("comes out") and not since("@"), "with one in the other hand, the button does something") put_left(at_gun(pistol, BUTT)) frames(6) check(since("a magazine goes in"), "it does not go in, by hand only") away()
for _ = 1, 12 do shoot(pistol) end frames(900) mark() pull() check(shut() and since("@release"), "with nothing in it, the trigger does not say that the button takes the magazine out") pistol.o.props.BulletNumber, pistol.room = 5, 7 frames(60)
condition.props.IsReload, many = true, ways("comes out") circle() condition.props.IsReload = false frames(10) check(ways("comes out") == many, "while the game loads it, the button takes it out")
-- What opens is opened and closed with it; with shells it says what is missing.
has(revolver) frames(120) support = hold_with_both(revolver, AT_SIDE) away() was = select(4, sim.doing()) to_belt() frames(20) check(select(4, sim.doing()) == was, "closed, the hand is told that there are rounds at the belt") away() mark() check(doing(BUTTON), "with the revolver, the button is the game's") circle(20) check(since("the wp0300: the magazine comes out, with 2 in it") and shut(), "the button does not open the revolver") put_left(at_gun(revolver, support + V3(-0.1, -0.1, -0.05))) frames(80) check(not since("the left hand takes the wp0300"), "open, it takes it by itself") away() was = select(4, sim.doing()) to_belt() frames(4) check(select(4, sim.doing()) ~= was, "open, the hand is not told that there are rounds at the belt") grab() check(since("takes ammunition"), "there are no rounds") sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) frames(3) check(shut() and not since("closed with the button"), "with rounds in the other hand, the button closes it") away() circle(20) check(since("the wp0300: closed with the button, with 2 in it") and not shut() and ways("the wp0300: the magazine comes out") == 1, "nor closes it") put_left(at_gun(revolver, support + V3(-0.1, -0.1, -0.05))) frames(80) check(since("the left hand takes the wp0300"), "closed, it does not take it") away()
has(shotgun) frames(30) mark() circle() check(since("@shells") and not since("comes out"), "with the shotgun, the button says nothing") shoot(shotgun) check(shut(), "it does not have to be pumped") mark() circle() check(since("@pump"), "it does not say that it has to be pumped") frames(130)

---------------------------------------------------------------- how the left hand has a shell, and where it takes the slide
to_belt() grab() check(since("takes ammunition"), "there are no shells") frames(30) in_the_fist(shotgun, "_04", "the shell in the hand") fist("with a shell") away() frames(20)
has(magnum) support = hold_with_both(magnum, AT_SIDE) frames(200) check(since("so it is loaded as what has a magazine: its way out 0.00 -0.97 -0.24, its slide 8.0 cm"), "how the magnum is loaded")
for _ = 1, 5 do shoot(magnum) end put_left(at_gun(magnum, cm(0, 0, 0) + V3(0, -0.97, -0.24) * 0.115)) frames(4) grab() sim.pad(0) to_belt() grab() put_left(at_gun(magnum, V3(0, -0.97, -0.24) * 0.115)) frames(6) away() check(shut() and magnum.o.props.BulletNumber == 7, "the magnum is ready, or it is not loaded")
local function middle() -- of the closed left hand, in the axes of the gun, and how far its palm is from looking down at it
    local w, p, q = now().wrist, place(magnum) local out = (w[2] * W.FINGERS.L):cross(w[2] * W.THUMB.L)
    return q:inverse() * (w[1] + w[2] * W.FINGERS.L * 0.09 + out * 0.028 - p), W.angle(out, q * V3(0, -1, 0))
end
mark() for _, t in ipairs({ { 12, 4 }, { 2, 2 }, { -9, -2 } }) do -- the hand is there, and takes it here: with nothing left it is 8 cm back
    put_left(at_gun(magnum, cm(1, 10, t[1] - 8))) frames(15) check(doing(HOLD), "over the slide, the grip is not for it") grab() frames(12) local at, down = middle() near(at, cm(0, 7, t[2] - 8), "where the hand takes the slide", 3e-3) check(down < 40 and down > 15, "the palm does not look down at it, or it does not lean to the hand of the player: %.0f degrees", down)
    put_left(at_gun(magnum, cm(1, 10, t[1] - 5))) frames(3) near(middle(), cm(0, 7, t[2] - 5), "it goes with the slide", 3e-3) near(drawn(magnum, "_01"), cm(0, 5, 2), "the slide goes with it", 3e-3) put_left(at_gun(magnum, cm(1, 10, t[1] - 8))) frames(3) sim.pad(0) frames(2)
    if not shut() then
        put_left(at_gun(magnum, cm(0, 19, 2))) frames(4) grab() put_left(at_gun(magnum, cm(0, 19, -2))) frames(4) near(drawn(magnum, "_01"), cm(0, 5, 3), "from above, the slide", 3e-3) sim.pad(0) put_left(at_gun(magnum, cm(0, 21, 2))) frames(6) grab() put_left(at_gun(magnum, cm(0, 21, -2))) frames(4) near(drawn(magnum, "_01"), cm(0, 5, 7), "from too far, the slide", 3e-3) sim.pad(0) frames(2)
        for _ = 1, 7 do shoot(magnum) end magnum.o.props.BulletNumber, magnum.room = 0, 7 frames(3) end away()
end
check(since("the wp3000: the left hand takes its slide -5.0 cm ahead of its middle, from 1.0 cm to a side and 3.0 over it"), "it does not say from where the hand takes the slide")

---------------------------------------------------------------- what is not as it was read
-- The game makes the gun again, with other joints: the parts go on. Without one of them, nothing is moved, and nothing fails.
local function made_again(w, but)
    for i, j in ipairs(w.go.transform.joints) do
        local name = j.props.Name
        if w.part[name] == j then
            local other = new("via.Joint", { go = j.go, up = j.up, pos = j.props.BaseLocalPosition * 1, turn = j.props.BaseLocalRotation * 1, props = j.props })
            j.dead, w.part[name], w.go.transform.joints[i], w.go.transform.named[name] = true, other, other, name ~= but and other or nil
        end
    end
end
has(pistol) frames(60) mark() circle() check(since("comes out"), "it does not come out, before it is made again") to_belt() grab() frames(30) made_again(pistol) frames(10) check(not since("ERROR"), "made again, it fails") as_the_other(pistol, "_04", V3(0, -0.04, -0.012), "made again, the magazine in the hand") made_again(pistol, "_04") frames(10) check(not since("ERROR"), "without a part, it fails")
home(pistol, "_04", "without knowing where it is, the magazine") pistol.go.transform.named._04 = pistol.part._04 frames(3) as_the_other(pistol, "_04", V3(0, -0.04, -0.012), "there again, the magazine in the hand") put_left(at_gun(pistol, BUTT)) frames(6) check(since("a magazine goes in"), "made again, it does not go in") away()
-- A magazine that goes to a side as soon as it is out: the way out is the one of the table. And what turns when a rocket launcher is loaded does not make of it something that is opened.
has(smg) frames(120) check(since("to 0.62 -0.57 0.54") and since("its way out 0.00 -0.97 0.24"), "the way out of the magazine of the submachine gun")
local launcher = real("wp8400", { muzzle = cm(0, 1, 58), front = 75, away = V3(-0.02, 0.05, 0.1), has = 1, room = 0, parts = { _05 = cm(0, 0, 30), _06 = cm(0, 3, 10) }, moves = { { name = "wp8400_RELOAD", last = 60, joints = { _05 = goes(V3(0, 0, 0.2), 10, 20, 40, 48), _06 = function(f) return nil, X(f > 5 and f < 55 and 70 or 0) end } } } })
mark() equip(launcher) frames(120) check(since("it opens 70 degrees") and not since("so it is loaded as") and not shut(), "the rocket launcher is loaded as something else") check(not doing(BUTTON), "with a gun that has nothing to take out, the button is not the game's")
end
