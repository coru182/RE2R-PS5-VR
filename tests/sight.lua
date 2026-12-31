-- SPDX-License-Identifier: GPL-3.0-or-later
-- The sight of a gun: its glass goes out of the model, and who looks through it with one eye sees a small red mark where the gun points. A part
-- of tests/scene.lua, with what tests/quick.lua has and the models of tests/model.h.
return function(W, H, Q)
local check, new, M, equipment, hand, frame, frames, now, near = W.check, W.new, W.M, W.equipment, W.hand, W.frame, W.frames, W.now, W.near
local real, slides, goes, since, mark, equip, away, place, ways = H.real, H.slides, H.goes, H.since, H.mark, H.equip, H.away, H.place, H.ways
local states, with_model = Q.states, Q.with_model
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function cm(x, y, z) return V3(x / 100, y / 100, z / 100) end
local BARREL, SIGHT, BACK, FRONT, WIDE = 0.12, 0.19, 0.02, 0.11, 0.016 -- of those models: how high, from where to where, and half of what is seen through it

---------------------------------------------------------------- the crosshair of the game
local FLOAT4 = sdk.find_type_definition("via.Float4")
local function float4(a, b, c, d) local v = ValueType.new(FLOAT4) for i, x in ipairs({ a, b, c, d }) do v:write_float(4 * i - 4, x) end return v end
local panel, told = new("via.gui.Panel", { colour = float4(0.5, 0.75, 1, 0.25) }), 0
M["via.gui.Control"] = M["via.gui.Control"] or {}
M["via.gui.Control"].get_ColorScale = function(o) return o.colour end
M["via.gui.Control"].set_ColorScale = function(o, v) told = told + 1 o.colour = float4(v:read_float(0), v:read_float(4), v:read_float(8), v:read_float(12)) end
for _, x in ipairs(W.reticle.go.parts) do if x.type == "app.ropeway.gui.ReticleBehavior" then x.fields = { ["<PanelMain>k__BackingField"] = panel } end end
local function colour() local c = panel.colour return string.format("%.2f %.2f %.2f %.2f", c:read_float(0), c:read_float(4), c:read_float(8), c:read_float(12)) end
local PLAIN, RED = colour(), "1.00 0.08 0.05 1.00"
local function pixel(x, y) local m = W.guis().Gui_Reticle[7] return V3(m[1] * x + m[5] * y + m[13], m[2] * x + m[6] * y + m[14], m[3] * x + m[7] * y + m[15]) end
local function crosshair() -- how big it is, for what the game wants; nil if it is not there
    if W.guis().Gui_Reticle[1] == 0 then return nil end
    return (pixel(1010, 540) - pixel(910, 540)):length() / (pixel(960, 540) - W.eyes()):length() / (100 / 960 * math.tan(math.rad(25)) * 1.7777778)
end

---------------------------------------------------------------- the guns
local function smg(model, name, paints) -- the submachine gun of the game, with one of those models. model: what it is given to be drawn with; paints: with what it is painted, all of it to be seen
    local w = with_model(real(name or "wp2200", { muzzle = cm(0, 100 * BARREL, 44), front = 5, has = 20, room = 10, parts = { _01 = cm(-1, 12, 12), _02 = cm(0, 13, 27), _04 = cm(0, 2, 15) }, moves = {
        { name = (name or "wp2200") .. "_RELOAD", last = 100, joints = { _04 = goes(V3(0, -0.97, 0.24) * 0.12, 10, 20, 50, 58), _02 = slides(0.08, 70, 76, 80, 84) } } } }))
    w.model = model
    if paints then w.mesh.names, w.mesh.colors = paints, {} for i = 1, #paints do w.mesh.colors[i] = true end w.mesh.model.of.colors = w.mesh.colors end
    sim.poke(w.mesh.at, 0x290, model)
    return w
end
local far = 6
local function hits(w) local m = now().guns[w][3] return m[1] + m[2] * V3(0, 0, far) end
local function points_at(w) -- what the game says that it hits, that far
    w.o.props.LaserSightTipPosition = hits(w)
end
local function steady(w, k) for _ = 1, k do points_at(w) frame() end points_at(w) end
local function put(w, eye, x, y, behind) -- that eye, this far from the middle of the tube, and behind it. 1: the left one, 2: the right one
    sim.pad(0)
    for _ = 1, 5 do
        local p, q = place(w)
        hand.r = hand.r + select(eye, W.cameras()) - (p + q * V3(x or 0, (SIGHT + (y or 0)), BACK - (behind or 0.25)))
        W.reach() steady(w, 3)
    end
    steady(w, 40)
end
local function aims(w, on, what)
    local size = crosshair()
    check(size and math.abs(size - (on and 0.35 or 1)) < 0.03 and colour() == (on and RED or PLAIN), "%s: the crosshair is %s of its size, and %s", what, tostring(size), colour())
    if size then near(pixel(960, 540), hits(w), what .. ": where it is", 0.05) end
end
local function gone(w) local glass, out, others = sim.model_state(w.model) return glass > 0 and out == glass and others == 0, out + others, glass end

---------------------------------------------------------------- its glass
local gun = smg((sim.model({ glass = "sunk", sides = 16, levels = 3 }))) local first, twin, late = gun, nil, nil
hand.r, hand.rq = V3(0.15, -0.25, -0.4), Y(0) W.reach() mark()
check(states(44) == "0" and select(2, gone(gun)) == 0, "it is done before there is a gun") equip(gun) frames(500)
check(gone(gun), "the glass is still there: %d of %d", select(2, gone(gun)), select(3, gone(gun)))
check(since("the sight of the wp2200: ") and since("the tube of its sight is at") and not since("ERROR"), "it does not say so") check(states(44) == "012", "what is written down of it: %s", states(44))
check(since("the sight of the wp2200: the model is painted with 0 wp_body_mat; 1 wp_other_mat, which was not drawn") and gun.mesh.colors[1] and not gun.mesh.colors[2], "what it is painted with changes")
steady(gun, 40) aims(gun, false, "from the hip")

---------------------------------------------------------------- the mark
mark() put(gun, 2) aims(gun, true, "with the right eye") check(since("the player looks through the sight of the gun, at something that is "), "it does not say that they look through it")
put(gun, 1) aims(gun, true, "with the left eye") put(gun, 2, 0, 0, 0.5) aims(gun, true, "with the arm ahead") put(gun, 2, 0, 0, 0.05) aims(gun, true, "with the eye at the glass")
put(gun, 2, 0.05) aims(gun, false, "to a side of it") put(gun, 2, 0, 0.035) aims(gun, false, "over it") put(gun, 2, 0, -0.035) aims(gun, false, "under it")
put(gun, 2, 0, 0, -0.03) aims(gun, false, "with the eye inside of it")
-- At its rim: it does not come and go.
put(gun, 2, WIDE * 1.03) aims(gun, false, "at the rim, from outside") put(gun, 2) hand.r = hand.r - V3(WIDE * 1.03, 0, 0) W.reach() steady(gun, 20) aims(gun, true, "at the rim, from inside") hand.r = hand.r - V3(WIDE * 0.15, 0, 0) W.reach() steady(gun, 20) aims(gun, false, "past the rim")
-- What is very near is under the line of the sight, as with a real one.
put(gun, 2, 0, 0, 0.4) aims(gun, true, "from a bit further") far = 0.75 steady(gun, 60) aims(gun, false, "at something near") far = 6 steady(gun, 60) aims(gun, true, "and far again")
put(gun, 2, 0.05) far = 0.7 steady(gun, 60) put(gun, 2) aims(gun, false, "at something near, under its front") put(gun, 2, 0, 0.036) aims(gun, false, "at something near, over its back") far = 6 steady(gun, 60)
-- The gun turned, and to somewhere else.
hand.rq = Y(-25) * Quaternion.new(math.cos(0.3), 0, 0, math.sin(0.3)) W.reach() frames(5) put(gun, 2) aims(gun, true, "turned") hand.rq = Y(0) put(gun, 2) aims(gun, true, "and straight")
check(ways("the player looks through the sight") <= 5, "it says it for ever: %d", ways("the player looks through the sight"))

---------------------------------------------------------------- without the crosshair of the game
W.in_scene.GUI_RemainingBullet = W.bullets.go frames(60) -- the menu is made as that one is
local function crosshair_option(way) sim.pad(6) frames(3) sim.pad(0, 0, 0, true) frames(3) W.to_option(W.press, "View", "Crosshair") W.press(way) W.press(0x2000) W.press(0x2000) steady(gun, 12) end
mark() crosshair_option(0x20) check(since("the player chooses: cross false"), "it is not chosen") put(gun, 2) aims(gun, true, "without the crosshair, through the sight") put(gun, 2, 0.05) check(crosshair() == nil and colour() == PLAIN, "without the crosshair, it is there: %s", tostring(crosshair()))
crosshair_option(0x80) put(gun, 2, 0.05) aims(gun, false, "with it again")

---------------------------------------------------------------- other guns
local plain = with_model(real("wp0000", { muzzle = cm(0, 8, 16), has = 5, room = 7, parts = { _01 = cm(0, 7, 6), _04 = cm(0, 1, 0) } }))
mark() put(gun, 2) equip(plain) steady(plain, 60) local before = told frames(20) check(colour() == PLAIN and told == before and not since("ERROR"), "with another gun, it is red") check(gone(gun), "with another gun, the glass is back") check(not since("the sight of the wp0000"), "every gun has a sight")
equip(gun) put(gun, 2) aims(gun, true, "with it in the hand again")
do -- another one with the same model, and one with a model of its own
    twin = smg(gun.model) mark() gun.go.valid = false equip(twin) frames(300) check(gone(twin) and not since("the tube of its sight"), "with the same model, it is looked at again") put(twin, 1) aims(twin, true, "another one with the same model")
    local other = smg((sim.model({ glass = "one", sides = 24, levels = 2, wide = true }))) mark() twin.go.valid = false equip(other) frames(300) check(gone(other) and since("the tube of its sight"), "with a model of its own, the glass is there") put(other, 1) aims(other, true, "one with a model of its own")
    gun = other
end
local apart, named                       -- the glass is painted with something of its own: that is not drawn either. And the one that has a name that says it
do
    local function drawn(w) local t = {} for i, yes in ipairs(w.mesh.colors) do t[i] = yes and "1" or "0" end return table.concat(t) end
    local BOTH = { "wp_body_mat", "wp_pane_mat" }
    apart = smg((sim.model({ glass = "sunk", sides = 16, levels = 3, apart = true })), nil, BOTH) mark() equip(apart) frames(300)
    check(gone(apart) and drawn(apart) == "10" and since("0 wp_body_mat; 1 wp_pane_mat, which is not drawn any more"), "painted with something of its own: %s", drawn(apart)) put(apart, 2) aims(apart, true, "painted with something of its own")
    local other = smg(apart.model, nil, BOTH) mark() equip(other) frames(300) check(gone(other) and drawn(other) == "10" and not since("is painted with"), "another one with the same model: %s", drawn(other)) equip(apart) frames(60) check(drawn(apart) == "10", "and the first one again: %s", drawn(apart))
    local names = smg((sim.model({ glass = "sunk", sides = 16, levels = 3, apart = true })), nil, { "wp_body_mat", "wp_else_mat" }) mark() equip(names) frames(300) check(gone(names) and drawn(names) == "11", "the file calls it something else: %s", drawn(names)) names.go.valid = false
    -- Without a round glass that can be found: it goes by its name, and there is no mark, as nobody knows where the tube is.
    named = smg((sim.model({ glass = "none", sides = 16, levels = 3 })), nil, { "wp_body_mat", "wp_Lens_mat", "wp_glass", "wp_DotReticle" }) mark() equip(named) frames(300)
    check(drawn(named) == "1000" and since("1 wp_Lens_mat, which is not drawn any more; 2 wp_glass, which is not drawn any more; 3 wp_DotReticle, which is not") and since("nothing there is a round glass"), "by its name: %s", drawn(named)) put(named, 2) aims(named, false, "by its name")
    local looked = smg((sim.model({ glass = "sunk", sides = 16, levels = 3, apart = true })), "wp3000", BOTH) mark() equip(looked) frames(300) check(select(2, gone(looked)) == 0 and drawn(looked) == "11" and since("1 wp_pane_mat, which is glass"), "one that is only looked at: %s", drawn(looked)) looked.go.valid = false
    W.after = function() check(drawn(apart) == "11" and drawn(named) == "1111" and select(2, gone(apart)) == 0 and drawn(gun) == "10", "the scripts go, and what is painted with glass is not drawn: %s %s %s", drawn(apart), drawn(named), drawn(gun)) end
    equip(gun)
end
do -- the model comes some time after the gun; and it does not
    late = smg((sim.model({ glass = "sunk", sides = 12, levels = 3 }))) mark() late.mesh.wait = 9 equip(late) frames(280) check(select(2, gone(late)) == 0 and not since("the sight of the"), "it is looked at before it is there") late.mesh.wait = 0 frames(40) check(gone(late), "it comes late, and the glass is there")
    put(late, 2) aims(late, true, "one that comes late") local never = smg((sim.model({ glass = "sunk", levels = 3 }))) never.mesh.wait = 9 mark() equip(never) frames(400) never.mesh.wait = 0 frames(100) check(select(2, gone(never)) == 0 and not since("ERROR"), "it is waited for all the time") equip(gun)
end
do -- one that is only looked at, for the report
    local magnum = smg((sim.model({ glass = "sunk", levels = 3 })), "wp3000") mark() equip(magnum) frames(400) check(select(2, gone(magnum)) == 0 and since("the sight of the wp3000: ") and not since("ERROR"), "the sight of the other one: %d", select(2, gone(magnum))) put(magnum, 2) aims(magnum, false, "with a gun that is only looked at")
end
do -- without a glass, and with something that is not a model
    local w = smg((sim.model({ glass = "none", levels = 3 }))) mark() equip(w) frames(400) check(select(2, gone(w)) == 0 and since("the sight of the wp2200: ") and not since("ERROR"), "without a glass: %d", select(2, gone(w))) put(w, 2) aims(w, false, "without a glass")
    local bad, file = sim.model({ glass = "sunk", levels = 3 }) sim.poke4(file, 0, 0x12345678) w = smg(bad) mark() equip(w) frames(400) check(select(2, gone(w)) == 0 and since("the sight of the wp2200: ") and not since("ERROR"), "something that is not a model: %d", select(2, gone(w))) put(w, 2) aims(w, false, "something that is not a model")
end

---------------------------------------------------------------- the view ends, and the scripts
-- In a menu of the game, seen from outside, and with so many interfaces that all of them are looked at again.
equip(gun) put(gun, 2) aims(gun, true, "before a menu") W.gui.props.IsGuiOpen = true frames(3) check(colour() == PLAIN, "in a menu, the crosshair is red") W.gui.props.IsGuiOpen = false frames(90) put(gun, 2) aims(gun, true, "after a menu")
W.cam_system.props.BusyCameraType = W.KIND.ACTION frames(5) check(colour() == PLAIN, "from outside, the crosshair is red") W.cam_system.props.BusyCameraType = W.KIND.PLAYER frames(90) put(gun, 2) aims(gun, true, "seen with the eyes again")
local others = {} for k = 1, 300 do others[k] = W.interface("Gui_" .. k) end steady(gun, 60) for k = 300, 1, -1 do others[k]() end put(gun, 2) aims(gun, true, "with other interfaces") put(gun, 2, 0.05) aims(gun, false, "with other interfaces, to a side")
mark() equip(gun) put(gun, 2) aims(gun, true, "before the view ends") check(gone(gun), "the glass is back too soon") twin.go.valid = true
sim.fire("reset") check(colour() == PLAIN, "the scripts go, and the crosshair is red: %s", colour()) check(select(2, gone(gun)) == 0 and since("triangles are back"), "the scripts go, and there is no glass: %d", select(2, gone(gun))) check(select(2, gone(late)) == 0 and select(2, gone(first)) == 0, "the glass of the others: %d and %d", select(2, gone(late)), select(2, gone(first))) W.after()
-- The game did not get to the end of it: once, it is done again; twice, it is not.
local function again(glass) W.start(1 | 1 << 2 | 64 << 4 | 64 << 11 | 2 << 28 | 1 << 36 | 2 << 40 | 2 << 42 | glass << 44) equipment.props.EquipWeapon = gun.o.at hand.r, hand.rq = V3(0.15, -0.25, -0.4), Y(0) frames(60) W.reach() frames(500) end
for glass, how in pairs({ [0] = "12", "32", "2", "3" }) do
    mark() again(glass) check(states(44, H.from()) == how or states(44, H.from()) == "" and #how == 1, "written down as %d: %s", glass, states(44, H.from())) check((select(2, gone(gun)) > 0) == (glass < 3) and (since("nobody can see through the sights of the guns") ~= nil) == (glass == 3), "written down as %d: %d are out", glass, select(2, gone(gun)))
    if glass < 3 then put(gun, 2) aims(gun, true, "the scripts again, " .. glass) end
    sim.fire("reset") check(select(2, gone(gun)) == 0 and colour() == PLAIN, "written down as %d: it is not as it was", glass)
end
end
