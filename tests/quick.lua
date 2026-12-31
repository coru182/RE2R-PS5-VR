-- SPDX-License-Identifier: GPL-3.0-or-later
-- What comes from the belt: only if the character has it; before the one in the gun is out, and then the two are seen; and in the hand as the
-- character has it when they load that gun, which is in tests/grasp.lua. Two parts of tests/scene.lua, with the guns and the tools of tests/reload.lua.
return function(W, H)
local check, new, M, O, equipment, condition, hand, frame, frames, now, near, points = W.check, W.new, W.M, W.O, W.equipment, W.condition, W.hand, W.frame, W.frames, W.now, W.near, W.points
local real, slides, goes, in_hand, as_the_other, home, drawn, since, mark, ways, shut, pull, shoot, equip, hold_with_both, put_left, at_gun, to_belt, away, grab, place, fist, as_the_character, in_the_fist = H.real, H.slides, H.goes, H.in_hand, H.as_the_other, H.home, H.drawn, H.since, H.mark, H.ways,
    H.shut, H.pull, H.shoot, H.equip, H.hold_with_both, H.put_left, H.at_gun, H.to_belt, H.away, H.grab, H.place, H.fist, H.as_the_character, H.in_the_fist
local HOLD, BUTTON, GRIP, CIRCLE = 4, 512, 0x400, 0x2000
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
local function cm(x, y, z) return V3(x / 100, y / 100, z / 100) end
local function doing(what) return sim.doing() & what ~= 0 end
local function felt() return select(4, sim.doing()) end -- by the left hand
local AT_SIDE, AHEAD = V3(-0.02, -0.07, -0.02), V3(-0.34, 0.14, 0.02)
local function kept(from) local all = {} for i = from or 1, #W.lines do local v = tonumber(W.lines[i]:match("@keep (%d+)")) if v then all[#all + 1] = v end end return all end
local function states(shift, from) local s = "" for _, v in ipairs(kept(from)) do local k = tostring(v >> shift & 3) if k ~= s:sub(-1) then s = s .. k end end return s end -- what is written down of one thing, each time that it changes

---------------------------------------------------------------- what the character carries
local SLOT, BAG = "app.ropeway.inventory.Slot", "app.ropeway.survivor.Inventory"
local main = new(SLOT, { props = { BulletID = 7, AlwaysReloadable = false, Infinity = false } })
local bag = { [7] = 100 }
M[BAG] = { get_MainSlot = function() return main.at end, getNumber = function(_, id) return bag[id] or 0 end }

---------------------------------------------------------------- the models of the guns
-- What the scripts make has the parts of its model some frames after they give it one.
local MESH = "via.render.Mesh"
local waits, broken = 3, nil            -- frames; what is wrong with the next ones
local others, known = {}, 0             -- the ones that the scripts make
M[MESH] = {
    getMesh = function(o) return o.model and o.model.at end, setMesh = function(o, r) o.model, o.wait = O[r:get_address()], waits end, get_Material = function(o) return o.paint and o.paint.at end, set_Material = function(o, r) o.paint = O[r:get_address()] end,
    get_MeshReady = function(o) return o.wait == 0 end, get_MaterialReady = function(o) return o.wait == 0 and o.paint ~= nil end,
    getPartsEnableCount = function(o) return #o.model.of.shows end, getPartsEnable = function(o, i) return o.shows[i + 1] end, setPartsEnable = function(o, i, v) o.shows[i + 1] = v end,
    get_MaterialNum = function(o) return #o.model.of.colors end, getMaterialsEnable = function(o, i) return o.colors[i + 1] end, setMaterialsEnable = function(o, i, v) o.colors[i + 1] = v end,
    getMaterialName = function(o, i) return (o.names or { "wp_body_mat", "wp_other_mat" })[i + 1] end,
}
do -- one that does not go where it is told
    local goes_to = M["via.Joint"].set_Position
    M["via.Joint"].set_Position = function(o, v) if not o.stuck then goes_to(o, v) end end
end
local function with_model(w)
    local x = new(MESH, { go = w.go, wait = 0, shows = { true, false, true, true }, colors = { true, false } })
    x.model, x.paint = new("via.render.MeshResourceHolder", { of = { gun = w, shows = x.shows, colors = x.colors } }), new("via.render.MeshMaterialResourceHolder")
    w.mesh, w.go.parts[#w.go.parts + 1] = x, x
    return w
end
local t, wrote, made_at = 0, nil, nil   -- frames; when it was written down that one was going to be made, and when it was
W.goes_on = function()
    t = t + 1
    if not wrote and states(42):find("1") then wrote = t end
    if not made_at and #others > 0 then made_at = t end
    while known < #W.created do
        known = known + 1
        local go = W.created[known]
        if go.name == "re2vr_magazine" then others[#others + 1], go.transform.pos, go.transform.turn = go, V3(0, 0, 0), Y(0) end
    end
    for _, go in ipairs(others) do
        for _, x in ipairs(go.valid and go.parts or {}) do
            x.shows, x.colors = x.shows or {}, x.colors or {}
            if x.model and x.wait > 0 and broken ~= "late" then
                x.wait = x.wait - 1
                if x.wait == 0 and broken ~= "empty" then
                    local own = {}
                    go.transform.named = {}
                    for i, j in ipairs(x.model.of.gun.go.transform.joints) do
                        local c = new("via.Joint", { go = go, up = j.up and own[j.up], pos = j.props.BaseLocalPosition * 1, turn = j.props.BaseLocalRotation * 1, props = j.props })
                        c.stuck = broken == "stuck"
                        own[j], go.transform.joints[i], go.transform.named[j.props.Name] = c, c, c
                    end
                end
            end
        end
    end
end
-- The other magazine, as it is drawn: where, nil if it is not. In its place the rest of that gun is far below.
local other_at, drawn_in, wrong_ones = nil, 0, 0
W.seen = function()
    other_at = nil
    for _, go in ipairs(others) do
        if go.valid and go.draw then
            check(other_at == nil, "there are three magazines")
            local j = go.transform.named and go.transform.named._04
            if not j then wrong_ones = wrong_ones + 1 return end
            local p, q = W.world(j)
            local root = W.world(go.transform.joints[1])
            if p.y - root.y < 45 or (go.transform.pos - p):length() > 0.01 then wrong_ones = wrong_ones + 1 end
            other_at, drawn_in = { p, q }, drawn_in + 1
        end
    end
end
local function other(w, name, what, middle) -- the one in the left hand is the other one
    check(other_at ~= nil, "%s: nobody sees the other one", what)
    if not other_at then return end
    local own = H.seen_at[w][name]
    H.seen_at[w][name] = { other_at[1], other_at[2], 1 }
    as_the_other(w, name, middle, what)
    H.seen_at[w][name] = own
end

---------------------------------------------------------------- a pistol
local WAY = V3(0, -0.96, -0.28)
local BUTT, MIDDLE = cm(0, 1, 0) + WAY * 0.115, V3(0, -0.04, -0.012)
local pistol = with_model(real("wp0000", { muzzle = cm(0, 8, 16), turned = X(90), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _03 = cm(0, 5, 9), _04 = cm(0, 1, 0) }, moves = { { name = "wp0000_RELOAD", last = 60, joints = { _04 = goes(WAY * 0.12, 10, 20, 40, 48) } } } }))
local function full(w, has, room) w.o.props.BulletNumber, w.room = has, room frames(60) end
local function choose(name, way, k) sim.pad(6) frames(3) sim.pad(0, 0, 0, true) frames(3) W.to_option(W.press, "Hands and guns", name) for _ = 1, k or 1 do W.press(way) end W.press(CIRCLE) W.press(CIRCLE) frames(12) end
if W.part == "sight" then return part_of("tests/sight.lua")(W, H, { states = states, with_model = with_model }) end
if W.part == "grasp" then return part_of("tests/grasp.lua")(W, H, { AHEAD = AHEAD, states = states, others = others, pistol = pistol, broken = function(v) broken = v end }) end
mark() equip(pistol) local support = hold_with_both(pistol, AT_SIDE)
-- Before it is needed, the other one is made: on top of the one of the gun, so that nobody sees it.
check(#others == 0, "it is made at once") local least, together = 9, 0
for k = 1, 500 do frame() if other_at then together = together + 1 least = math.min(least, 1 - math.min(1, (other_at[1] - H.seen_at[pistol]._04[1]):length() * 100)) end end
check(since("the wp0000 has another magazine to be seen") and together >= 50 and together < 120 and least > 0.99 and other_at == nil, "how the other one is made: %d frames, %.2f, %s", together, least, tostring(other_at)) check(states(42) == "012" and states(40) == "0", "what is written down of it: %s %s", states(42), states(40)) check(wrote and made_at and made_at - wrote >= 180, "it is made before it is written down: %s %s", tostring(wrote), tostring(made_at))
do local x = others[#others].parts[1] check(table.concat({ tostring(x.shows[1]), tostring(x.shows[2]), tostring(x.shows[4]), tostring(x.colors[1]), tostring(x.colors[2]) }, " ") == "true false true true false", "it does not have the same parts") check(x.paint == pistol.mesh.paint, "nor the same material") end
check(pistol.o.props.BulletNumber == 5 and not shut(), "with that, the gun does not shoot") home(pistol, "_04", "the magazine, at first") away()

---------------------------------------------------------------- the new one first, and the button
check(not doing(BUTTON), "with nothing in the hand, the button is not the game's") mark() local was = felt() to_belt() frames(20) check(felt() == was, "a hand that hangs at the belt is told that there is a magazine, with one in the gun") grab() check(since("takes ammunition: there is room for 7") and since("100 more in the bag"), "it does not take one with the one before in the gun") frames(12)
other(pistol, "_04", "the new one, at the belt", MIDDLE) home(pistol, "_04", "the one before, in the gun") check(doing(BUTTON) and not shut(), "with the new one in the hand, the button is the game's, or the gun does not shoot") as_the_character("with the new one")
shoot(pistol) check(pistol.o.props.BulletNumber == 4, "it does not shoot meanwhile")
-- At the gun, with the one before in it: it says so once, and nothing goes in.
mark() was = felt() put_left(at_gun(pistol, BUTT)) frames(30) check(not since("goes in") and since("@full") and felt() ~= was, "it does not say that there is one in it") was = felt() put_left(at_gun(pistol, BUTT + cm(30, -20, 0))) frames(3) put_left(at_gun(pistol, BUTT)) frames(10) check(felt() == was and ways("@full") == 1, "it says it again and again")
-- The button: the one before falls, and once it is out of the way, the new one goes in.
local puts = #pistol.puts sim.pad(GRIP | CIRCLE) frames(2) check(since("the magazine comes out, with 4 in it and room for 8") and doing(BUTTON), "the button does not take it out") for k = 1, 8 do frame() check(not since("a magazine goes in"), "it goes in before the other one is out, after %d frames", k) end
frames(8) check(since("a magazine goes in") and #pistol.puts == puts + 1 and pistol.puts[#pistol.puts] == -1, "it does not go in after that") check(doing(BUTTON), "the button that is still pressed is for the game now") local high = other_at and other_at[1].y check(high ~= nil, "the one before is not seen as it falls")
sim.pad(GRIP) frames(3) check(not doing(BUTTON), "let go of, the button is not for the game") frames(20) home(pistol, "_04", "the new one, in the gun") check(other_at and other_at[1].y < high - 0.05, "the one before does not fall") check(pistol.o.props.BulletNumber == 12 and not shut(), "after that: %d", pistol.o.props.BulletNumber)
frames(120) check(other_at and math.abs(other_at[1].y - W.T.pos.y - 0.012) < 2e-3, "it is not on the floor") away()
-- And another one: that one is not seen any more, as there are only two.
mark() for _ = 1, 3 do shoot(pistol) end to_belt() grab() frames(10) other(pistol, "_04", "the next one", MIDDLE) home(pistol, "_04", "the one in the gun, the second time")
-- The button on the way to the gun: it goes in as soon as it gets there.
sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) check(since("the magazine comes out, with 9 in it") and shut() == false, "on the way, the button does not take it out, or the one in the chamber does not shoot") frames(12) other(pistol, "_04", "the new one, with the one before in the air", MIDDLE)
do local _, _, size, a = drawn(pistol, "_04") frames(3) local _, _, _, b = drawn(pistol, "_04") check(size == 1 and b.y < a.y - 0.02, "the one before does not fall: %.3f %.3f", a.y, b.y) end
put_left(at_gun(pistol, BUTT)) frame() check(since("a magazine goes in"), "it does not go in at once") frames(30) home(pistol, "_04", "the new one, the second time") check(other_at ~= nil and not shut() and pistol.o.props.BulletNumber == 12, "after the second time: %d", pistol.o.props.BulletNumber) sim.pad(0) away()
-- With the flashlight on, the hand that takes a magazine or the slide has no room for it: it goes away, the light stays, and then it is back.
do
    local function torch(what, out) for k, yes in pairs({ IsLight = out, OnFlashLight = true, TakeFlashLight = true }) do check((condition.props[k] or false) == yes, "%s: %s is %s", what, k, tostring(condition.props[k])) end end
    local function button() sim.pad(0, 0, 0, false, true) frames(3) sim.pad(0) frames(3) end
    away() frames(60) button() torch("asked for", true) to_belt() grab() frames(8) torch("with a magazine in that hand", false) away() frames(40) torch("without it", true)
    put_left(at_gun(pistol, cm(0, 11, 1))) frames(1) sim.pad(GRIP) frames(12) check(since("takes its slide"), "the hand does not take the slide") torch("with that hand on the slide", false) sim.pad(0) away() frames(40) torch("without the slide", true)
    button() frames(60) check(not condition.props.OnFlashLight, "it is not off")
end
-- With nothing left, the slide is still to be pulled.
for _ = 1, 12 do shoot(pistol) end check(shut(), "it shoots with nothing in it") mark() to_belt() grab() sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) put_left(at_gun(pistol, BUTT)) frames(14) check(since("a magazine goes in") and since("there was nothing left") and shut(), "from nothing, it is ready without the slide") sim.pad(0) away()
put_left(at_gun(pistol, cm(0, 11, 1))) frames(4) grab() put_left(at_gun(pistol, cm(0, 11, -6))) frames(6) sim.pad(0) frames(3) check(not shut(), "it is not ready after the slide") away()
-- Let go of with the one before in the gun: it falls, and the gun has its own.
mark() to_belt() grab() put_left(V3(0, 0, 0) + at_gun(pistol, cm(25, -10, 0))) frames(10) sim.pad(0) frames(2) high = other_at and other_at[1].y frames(12) check(high and other_at and other_at[1].y < high - 0.03, "the new one does not fall out of the hand") home(pistol, "_04", "with the new one on the floor, the one in the gun") check(not since("goes in") and not shut(), "it goes in from the floor")
frames(1950) check(other_at == nil, "it lies there for ever") away()
-- Out with the hand, and on the floor; and then the new one: the two are seen.
mark() put_left(at_gun(pistol, BUTT)) frames(4) grab() check(since("comes out") and other_at == nil, "with one, there are two") away() frames(60) to_belt() grab() frames(12) other(pistol, "_04", "the new one, with the one before on the floor", MIDDLE) do local _, _, size, at = drawn(pistol, "_04") check(size == 1 and at.y < W.T.pos.y + 1, "the one on the floor is not seen: %.2f, %.0f", at.y - W.T.pos.y, size) end
put_left(at_gun(pistol, BUTT)) frames(30) check(since("a magazine goes in") and other_at and other_at[1].y < W.T.pos.y + 0.1, "the one on the floor is not there any more") home(pistol, "_04", "in the gun, with the other one on the floor") away()

---------------------------------------------------------------- without bullets
local function give(k, w) bag[7] = k if k == 0 then (w or pistol).room = 0 end frames(20) end
-- With some in the gun and none in the bag, there is nothing at the belt.
full(pistol, 5, 7) give(0) mark() was = felt() to_belt() frames(20) check(felt() == was, "the hand is told that there is something") check(doing(HOLD), "there, its grip is for the knife") grab() check(not since("takes ammunition") and since("finds no ammunition") and since("@empty") and not doing(BUTTON), "there is a magazine for ever") away()
-- That one can come out, and it is the one that goes back: it is not on the floor any more.
mark() put_left(at_gun(pistol, BUTT)) frames(4) grab() check(since("the magazine comes out, with 5 in it"), "it does not come out") away() frames(60) puts = #pistol.puts to_belt() grab() check(since("takes ammunition"), "the one that was in it cannot go back") frames(12) as_the_other(pistol, "_04", MIDDLE, "the same one, in the hand") check(other_at == nil, "the same one is on the floor too")
put_left(at_gun(pistol, BUTT)) frames(30) check(since("a magazine goes in") and #pistol.puts == puts and pistol.o.props.BulletNumber == 5 and not shut(), "there are more bullets than there were: %d", pistol.o.props.BulletNumber) home(pistol, "_04", "the same one") check(other_at == nil, "there are two of it") away()
-- With nothing at all: the game says so. Without the magazine, that hand can hold the gun, as there is nothing else to do.
for _ = 1, 5 do shoot(pistol) end pistol.room = 0 frames(20) check(not shut(), "with nothing to put in it, the game is not asked to say so") mark() put_left(at_gun(pistol, BUTT)) frames(4) grab() check(since("the magazine comes out, with 0 in it"), "an empty one does not come out") away() to_belt() grab() check(not since("takes ammunition"), "there is one with nothing in it") away()
check(shut(), "without its magazine, it shoots") put_left(at_gun(pistol, support)) frames(80) check(since("the left hand takes the wp0000"), "with nothing to put in it, that hand does not hold it") away() frames(900) mark() pull() check(since("@empty") and not since("@magazine"), "the trigger asks for what there is not")
-- Some more, and it is as always.
give(3) pistol.room = 3 to_belt() mark() grab() check(since("takes ammunition: there is room for 3") and since("3 more in the bag"), "with three, there is none") put_left(at_gun(pistol, BUTT)) frames(10) check(pistol.o.props.BulletNumber == 3, "with three: %d", pistol.o.props.BulletNumber) away() put_left(at_gun(pistol, cm(0, 11, 1))) frames(4) grab() put_left(at_gun(pistol, cm(0, 11, -6))) frames(6) away() check(not shut(), "it is not ready, with three")
-- The ones that never end, and when the game does not say, there is always one.
for _, t in ipairs({ { "AlwaysReloadable", true, 0 }, { "Infinity", true, 0 }, { "BulletID", 0, 0 } }) do
    local before = main.props[t[1]] main.props[t[1]] = t[2] give(t[3]) mark() to_belt() grab() check(since("takes ammunition"), "%s: there is none", t[1]) away() main.props[t[1]] = before
end
-- The gun knows more than the bag: what fits in it is there, and if nothing fits in an empty one, there is nothing.
give(0) pistol.room = 4 frames(20) mark() to_belt() grab() check(since("takes ammunition: there is room for 4") and since("; 4 more in the bag"), "what fits in the gun is not there") away() full(pistol, 0, 0) bag[7] = 100 frames(20) mark() to_belt() grab() check(not since("takes ammunition") and since("finds no ammunition"), "an empty gun takes nothing, and there is a magazine for ever") away() full(pistol, 5, 7) give(0)
mark() W.fail("getNumber") frames(20) to_belt() grab() check(since("takes ammunition") and since("ERROR spare"), "when it cannot be counted, there is none") W.fail(nil) away() give(100) full(pistol, 5, 7)

---------------------------------------------------------------- only by hand
W.in_scene.GUI_RemainingBullet = W.bullets.go frames(60) mark() choose("Reload", 0x20) check(since("the player chooses: load manual") and doing(BUTTON), "only by hand is not chosen: %d", sim.doing())
to_belt() grab() frames(10) other(pistol, "_04", "only by hand, the new one", MIDDLE) mark() sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) put_left(at_gun(pistol, BUTT)) frames(14) check(since("comes out") and since("a magazine goes in") and pistol.o.props.BulletNumber == 12, "only by hand, the button does not make room") sim.pad(0) away()
-- With a gun without a magazine and the new one in the hand, there is no more to say.
frames(900) sim.pad(CIRCLE) frames(3) sim.pad(0) to_belt() grab() mark() sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) frames(3) check(not since("comes out") and not since("@"), "with nothing in the gun, the button says something") put_left(at_gun(pistol, BUTT)) frames(6) sim.pad(0) away() check(since("a magazine goes in"), "it does not go in")
choose("Reload", 0x80) check(not doing(BUTTON), "it is not as it was")

---------------------------------------------------------------- what is not in the hand is not seen
local second = with_model(real("wp3000", { muzzle = cm(0, 7, 15), has = 5, room = 2, parts = { _01 = cm(0, 5, 7), _04 = cm(0, 0, 0) }, moves = { { name = "wp3000_RELOAD", last = 90, joints = { _04 = goes(V3(0, -0.12, -0.03), 10, 20, 50, 58) } } } }))
full(pistol, 5, 7) to_belt() grab() check(other_at == nil or true) frames(5) check(other_at ~= nil, "it is not there to begin with") local before = #others equip(second) check(other_at == nil or other_at[1].y > W.T.pos.y + 1, "the magazine of the other gun is still seen") away() frames(400) check(#others == before + 1 and since("the wp3000 has another magazine to be seen"), "the other gun has none")
-- The hands go out of sight, and the character is the game's.
equip(pistol) frames(30) to_belt() grab() frames(5) check(other_at ~= nil, "it is not there, before the hands go") mark() hand.left, hand.right = false, false W.reach() frames(60) check(since("the arms are the game's") and other_at == nil, "without hands, the magazine is still in the air") hand.left, hand.right = true, true W.reach() sim.pad(0) frames(60) equip(second) frames(60)
-- The gun goes away, and what was made for it too.
local gone = #W.destroyed second.go.valid, equipment.props.EquipWeapon, H.seen_at[second] = false, pistol.o.at, nil frames(30) check(#W.destroyed == gone + 1 and W.destroyed[#W.destroyed] == others[#others], "what was made for a gun that is gone stays: %d", #W.destroyed - gone)
-- In the middle of being made, the gun is put away: it is made again when it is back.
local function another(name) return with_model(real(name, { muzzle = cm(0, 8, 16), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) } })) end
local third = another("wp0200") mark() before = #others equip(third) for _ = 1, 200 do frame() if other_at then break end end check(other_at ~= nil and #others == before + 1, "it is not made for the third") equip(pistol) check(other_at == nil and not others[#others].valid, "half made, it is seen, or it stays") equip(third) frames(120) check(since("the wp0200 has another magazine to be seen") and #others == before + 2, "it is not made again")
-- What can go wrong with it: then there is one, and it is where it matters.
for _, t in ipairs({ { "late", "the other one does not come" }, { "empty", "the other one has no parts" }, { "stuck", "the other one ends at " } }) do
    local w = another("wp0600") broken = t[1] mark() equip(w) frames(420) check(since("the wp0600 has only one magazine to be seen: " .. t[2]) and not since("ERROR") and not others[#others].valid, "%s: it does not say so, or it stays", t[1]) broken = nil
    to_belt() grab() frames(12) as_the_other(w, "_04", MIDDLE, t[1] .. ": the one that there is") check(other_at == nil and wrong_ones <= 1, "%s: the other one is seen", t[1]) wrong_ones = 0 mark() sim.pad(GRIP | CIRCLE) frames(3) sim.pad(GRIP) put_left(at_gun(w, BUTT)) frames(30) check(since("comes out") and since("a magazine goes in"), "%s: it does not go in", t[1]) home(w, "_04", t[1] .. ": in the gun") sim.pad(0) away()
    -- Let go of with the one before in the gun: there is nothing to see it with.
    to_belt() grab() frames(5) sim.pad(0) frames(5) home(w, "_04", t[1] .. ": let go of, the one in the gun") away()
end
do -- a gun without a model that can be read
    local w = real("wp0600", { muzzle = cm(0, 8, 16), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) } }) before = #others mark() equip(w) frames(200) check(#others == before and not since("ERROR"), "something is made without a model") to_belt() grab() frames(12) as_the_other(w, "_04", MIDDLE, "without a model") away()
    -- Its slide, before the character has held it with both hands: nobody knows how it closes there.
    mark() put_left(at_gun(w, cm(0, 10, 1))) frames(5) grab() frames(30) check(since("takes its slide"), "the hand is not on its slide") H.fist("on the slide of a gun that was never held with both") away()
end
check(wrong_ones == 0, "the rest of the other gun is not under the ground, or it is not where it is seen: %d", wrong_ones)
end
