-- SPDX-License-Identifier: GPL-3.0-or-later
-- The game, as far as core/scene.lua can tell, and what has to happen in it. Run by tests/scene.c.
local bad = 0
local abs, no_scenes = math.abs, false
local function check(ok, what, ...)
    if ok then return end
    bad = bad + 1
    if bad <= 40 then print("  WRONG: " .. string.format(what, ...)) end
end
local function same(a, b, what, eps)
    check(type(a) == "number" and math.abs(a - b) < (eps or 1e-4), "%s: %s, not %s", what, tostring(a), tostring(b))
end
local function same3(a, x, y, z, what, eps)
    check(a and math.abs(a.x - x) < (eps or 1e-4) and math.abs(a.y - y) < (eps or 1e-4) and math.abs(a.z - z) < (eps or 1e-4), "%s: %s, not %.4f %.4f %.4f", what, tostring(a), x, y, z)
end
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function same_turn(a, b, what)
    local d = a and math.abs(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w) or 0
    check(math.abs(d - 1) < 1e-5, "%s: %s, not %s", what, tostring(a), tostring(b))
end

---------------------------------------------------------------- the log
local lines = {}
function heard(level, m) lines[#lines + 1] = m end
local function said(text, from)
    for i = from or 1, #lines do if lines[i]:find(text, 1, true) then return true end end
end

---------------------------------------------------------------- objects
local O, count = {}, {}
local function new(type, o)
    o = o or {}
    o.at, o.type, o.props = sim.make(type), type, o.props or {}
    O[o.at] = o
    return o
end
local function list_of(t)
    local a = new("System.Array", { list = t })
    return a.at
end
function array(a, i)
    local l = O[a] and O[a].list
    if not l then return nil end
    if i < 0 then return #l end
    return l[i + 1] and l[i + 1].at
end
local types = {}
function type_object(name)
    if not types[name] then types[name] = new("System.RuntimeType", { of = name }) end
    return types[name].at
end
local pieces, texts = {}, {}
function new_piece(name) -- of an interface: without a name of its own, as the game gives them
    local o = new(name, { piece = true })
    sim.poke(o.at, 0x10, 0) sim.poke4(o.at, 0x50, 0x41)
    pieces[#pieces + 1] = o
    return o.at
end
function new_text(s) local o = new("System.String", { text = s }) texts[o.at] = s return o.at end
function field(a, name) -- nil: it has no such field
    local all = O[a] and O[a].fields
    return all and (all[name] and all[name].at or 0)
end
local folder = new("via.Folder")
local function object(name)
    local go = new("via.GameObject", { name = name, parts = {}, valid = true, draw = true })
    go.transform = new("via.Transform", { go = go, joints = {} })
    return go
end
local function add(go, type, props)
    local x = new(type, { go = go, props = props })
    go.parts[#go.parts + 1] = x
    if type == "via.Camera" then -- a camera gives its object one joint
        go.transform.joints = { new("via.Joint", { go = go, pos = V3(0, 0, 0), turn = Y(0), base = { pos = V3(0, 0, 0), turn = Y(0) } }) }
    end
    return x
end
local function part(go, type) for _, x in ipairs(go.parts) do if x.type == type then return x end end end

---------------------------------------------------------------- what the methods do
local M = {}
local cam_system, main_go
local created, destroyed, primary = {}, {}, nil
local scene_now, in_scene = new("via.Scene"), {}
M["via.SceneManager"] = { get_MainView = function() return new("via.SceneView").at end, get_CurrentScene = function() return scene_now.at end }
M["via.Scene"] = { findGameObject = function(_, name) return in_scene[name] and in_scene[name].at end }
M["via.SceneView"] = { get_PrimaryCamera = function() return part(primary or main_go, "via.Camera").at end }
M["via.Component"] = { get_GameObject = function(o) return o.go.at end }
M["via.GameObject"] = {
    get_Valid = function(o) return o.valid end, get_Name = function(o) return o.name end, get_Folder = function(o) return folder.at end,
    get_Transform = function(o) return o.transform.at end, get_Components = function(o) return list_of({ o.transform, table.unpack(o.parts) }) end,
    ["getComponent"] = function(o, t) local x = part(o, O[t:get_address()].of) return x and x.at end,
    ["createComponent"] = function(o, t) return add(o, O[t:get_address()].of).at end,
    create = function(_, name, f) check(f:get_address() == folder.at, "created somewhere else") created[#created + 1] = object(name) return created[#created].at end,
    destroy = function(_, go) local o = O[go:get_address()] check(o.valid, "destroyed twice") o.valid = false destroyed[#destroyed + 1] = o end,
    set_DrawSelf = function(o, v) o.draw = v end,
}
M["via.Transform"] = { get_Joints = function(o) return list_of(o.joints) end, get_Position = function(o) return (o.pos or V3(0, 0, 0)) * 1 end, getJointByName = function(o, name) return o.named and o.named[name] and o.named[name].at end }
M["via.Joint"] = {
    get_Valid = function(o) return o.go.valid end,
    get_Position = function(o) return o.base.pos + o.base.turn * o.pos end, get_Rotation = function(o) return o.base.turn * o.turn end,
    get_LocalPosition = function(o) return o.pos * 1 end, get_LocalRotation = function(o) return o.turn * 1 end,
    set_Position = function(o, v) o.pos = o.base.turn:inverse() * (v - o.base.pos) end, set_Rotation = function(o, v) o.turn = o.base.turn:inverse() * v end,
    set_LocalPosition = function(o, v) o.pos = v * 1 end, set_LocalRotation = function(o, v) o.turn = v * 1 end,
}
-- An interface has its pieces some frames after it knows which file they are in. Two pieces with the same name do not go together, nor does one without it.
local function give_view(g, go, o)
    local view = new("via.gui.View", { children = {} })
    g.view = view
    sim.poke(g.at, 0x10, go.at) sim.poke(g.at, 0x78, view.at) sim.poke4(g.at, 0x50, g.outputs or 1)
    sim.poke(g.at, 0x40, o and o.texture and 1 or 0)
    sim.poke4(view.at, 0x1d8, o and o.world and 1 or 0)
    sim.pokef(view.at, 0x1e0, 1920.0) sim.pokef(view.at, 0x1e4, 1080.0)
end
M["via.gui.GUI"] = {
    set_RenderOutputID = function(o, v) o.outputs = v end,
    set_Asset = function(o, v)
        give_view(o, o.go)
        o.waits, o.props.Asset = 2, v:get_address()
        for i = 1, 3 do o.view.children[i] = new("via.gui.Panel", { next_in = o.view.children, i = i }) end
    end,
    get_Ready = function(o) o.waits = o.waits - 1 return o.waits < 0 end,
    get_View = function(o) return o.view.at end,
}
local function child(l, i) return l[i] and l[i].at end
M["via.gui.TransformObject"] = {
    get_Child = function(o) return child(o.children, 1) end,
    addChild = function(o, p)
        p = O[p:get_address()]
        local name = sim.peek4(p.at, 0x10) | sim.peek4(p.at, 0x14) << 32
        for _, c in ipairs(o.children) do if c.name == name then return false end end
        if not texts[name - 0x14] or sim.peek4(p.at, 0x50) & 0x40 ~= 0 then return false end
        p.name, p.next_in, p.i = name, o.children, #o.children + 1
        o.children[p.i] = p
        return true
    end,
}
M["via.gui.PlayObject"] = { get_Next = function(o) return child(o.next_in, o.i + 1) end }
M["via.render.RenderOutput"] = { Cut = function(o) o.cuts = (o.cuts or 0) + 1 end }
local renderer = new("via.render.RenderConfig", { props = { SSRSetting = 1, RenderingMethod = 2, AntiAliasing = 1, SharpnessSetting = 0, LensDistortionSetting = 0, TransparentBufferQuality = 3, MotionBlurEnable = true, DepthOfFiledEnable = true, ChromaticAberration = false, FilmGrainEnable = true, LensFlareEnable = true, ShadowQuality = 3, AOSetting = 1 } })
local used_memory = 1000
M["via.render.Renderer"] = { get_RenderConfig = function() return renderer.at end, get_UsedVramSize64 = function() return used_memory << 20 end, get_VramSize64 = function() return 4096 << 20 end }
local fail -- a method that fails now
local DEFAULT = { ["System.Boolean"] = false, ["System.Single"] = 1.5, ["System.Int32"] = 0, ["System.UInt32"] = 0, ["System.UInt16"] = 0, ["System.Int16"] = 0, ["System.Byte"] = 0 }
function called(type, name, at, returns, ...)
    count[name] = (count[name] or 0) + 1
    if fail == name then error("the simulated " .. name .. " fails") end
    local o = O[at]
    if o and o.go and not o.go.valid and name ~= "get_Valid" then error("used after it was destroyed: " .. type .. "." .. name) end
    local f = M[type] and M[type][name]
    if f then
        local v = f(o, ...)
        return v
    end
    local get, set = name:match("^get_?(.+)"), name:match("^set_?(.+)")
    if get and select("#", ...) == 0 then
        local v = o.props[get]
        if v == nil then v = DEFAULT[returns] end
        if v == nil and returns:find("^via%.vec") then v = ({ ["via.vec2"] = Vector2f, ["via.vec3"] = Vector3f, ["via.vec4"] = Vector4f })[returns].new(1, 2, 3, 4) end
        if v == nil and sdk.find_type_definition(returns) and sdk.find_type_definition(returns):get_parent_type() and sdk.find_type_definition(returns):get_parent_type():get_full_name() == "System.Enum" then v = 0 end
        if type == "System.table" then v = v.at end
        if returns == "System.Single" then v = v + 0.0 end
        return v
    end
    if set then
        local v = ...
        o.sets = (o.sets or 0) + 1
        if _G.type(v) == "userdata" and getmetatable(v).__name == "REManagedObject" then v = v:get_address() end
        o.props[set] = v
        return
    end
    error("the simulated game does not know " .. type .. "." .. name)
end

---------------------------------------------------------------- the game
local KIND = {}
for _, f in ipairs(sdk.find_type_definition("app.ropeway.camera.CameraControlType"):get_fields()) do if f:is_static() then KIND[f:get_name()] = f:get_data(nil) end end
local flow = new("app.ropeway.gamemastering.MainFlowManager", { props = { IsInGameNotPause = false } })
local gui = new("app.ropeway.gui.GUIMaster", { props = { IsGuiOpen = false, IsOpenMap = false } })
local fade = new("app.ropeway.FadeManager", { props = {} })
M["app.ropeway.FadeManager"] = { isFadeOutAny = function(o) return o.out == true end }
cam_system = new("app.ropeway.camera.CameraSystem", { props = { BusyCameraType = KIND.TITLE, IsHitViewAim = false, IsHitViewCharacter = false, IsHitViewTerrain = false } })
M["app.ropeway.camera.CameraSystem"] = { get_MainCamera = function() return main_go and main_go.at end }
local rays = new("hikako.raytracing.RayTracingManager", { props = { IsRayTracingOn = true } })
local singles = { ["app.ropeway.gamemastering.MainFlowManager"] = flow, ["app.ropeway.gui.GUIMaster"] = gui, ["app.ropeway.FadeManager"] = fade, ["app.ropeway.camera.CameraSystem"] = cam_system, ["hikako.raytracing.RayTracingManager"] = rays }
local native = new("System.Object")
function singleton(name, is_native) if is_native then return native.at end return singles[name] and singles[name].at end

local function rect(l, t, r, b)
    local v = ValueType.new(sdk.find_type_definition("via.Rect"))
    v:set_field("l", l) v:set_field("t", t) v:set_field("r", r) v:set_field("b", b)
    return v
end
local function region(o) local r = o.props.Region return string.format("%g %g %g %g", r:get_field("l"), r:get_field("t"), r:get_field("r"), r:get_field("b")) end
local function game_camera(name)
    local go = object(name)
    local cam = add(go, "via.Camera", { FOV = 50.0, AspectRatio = 1.7777778, VerticalEnable = true, NearClipPlane = 0.05, FarClipPlane = 900.0 })
    go.transform.joints[1].pos, go.transform.joints[1].turn = V3(0, 0.1, 0), Y(0)
    add(go, "via.render.RenderOutput", { RenderOutputID = 31, ManualAspectUse = false, Region = rect(0.0, 0.0, 1.0, 1.0), ImageQuality = 0.75, HorizontalScreenScale = 1.0, Interleave = true })
    add(go, "via.render.ToneMapping", { Vignetting = 0, EV = 0.5, TemporalAA = 4, AntiAliasingBlendRate = 32.0, Sharpness = 0.5 })
    local color, blur, grain, bend = new("via.render.LDRColorCorrect"), new("via.render.LDRRadialBlur", { props = { Enabled = true } }), new("via.render.LDRFilmGrain", { props = { Enabled = true } }), new("via.render.LDRLensDistortion", { props = { Enabled = false } })
    local ldr = add(go, "via.render.LDRPostProcess", { Enabled = true, ColorCorrect = color.at, RadialBlur = blur.at, FilmGrain = grain.at, LensDistortion = bend.at })
    add(go, "via.render.SSAOControl", { Enabled = true })
    add(go, "via.render.MotionBlur", { Enabled = true })
    add(go, "via.render.DepthOfField", { Enabled = false })
    add(go, "via.render.ExperimentalRayTrace", {})
    return go
end
-- An interface on the screen, or in the world, or on a texture.
local function interface(name, behaviour, o)
    local go = object(name)
    local g = add(go, "via.gui.GUI", { Asset = new("via.gui.GUIResourceHolder").at, Segment = 7 })
    if behaviour then add(go, behaviour) end
    g.name = name
    give_view(g, go, o)
    if o and o.mesh then add(go, "via.render.Mesh") end
    return g
end
main_go = game_camera("Main Camera")
local reticle = interface("Gui_Reticle", "app.ropeway.gui.ReticleBehavior")
local bullets = interface("Gui_Bullets", "app.ropeway.gui.RemainingBulletBehavior")
local danger = interface("Gui_Danger", "app.ropeway.gui.DangerScreenBehavior")
local dial = interface("Gui_Dial", "app.ropeway.gui.GimmickSafeBoxDialBehavior", { world = true })
local pc = interface("Gui_Pc", "app.ropeway.gui.GimmickPcGuiBehavior", { texture = true })
local drawn_guis = { reticle, bullets, danger, dial, pc }

local head = { pos = V3(0.5, 1.2, 0.3), turn = Y(20), inside = true, centre = 1, on = true, change = 0 }
local function wear() sim.headset(head.pos, head.turn, head.inside, head.centre, head.on, head.change) end
wear()

local number, R = 1000, nil
local function camera_now(go)
    local j, c, o = go.transform.joints[1], part(go, "via.Camera"), part(go, "via.render.RenderOutput")
    return { pos = M["via.Joint"].get_Position(j), turn = M["via.Joint"].get_Rotation(j), local_pos = j.pos * 1, local_turn = j.turn * 1, fov = c.props.FOV, aspect = c.props.AspectRatio, vertical = c.props.VerticalEnable, near = c.props.NearClipPlane,
        far = c.props.FarClipPlane, id = o.props.RenderOutputID, region = o.props.Region and region(o), quality = o.props.ImageQuality, half = o.props.Interleave == true, film = o.props.Cutscene, manual = o.props.ManualAspectUse, draw = go.draw, projection = nil }
end
local hooked = false
-- How long things take: the GPU, at a quality of 0.7, and the game's own code. The headset wants a picture so often, and turns off for a moment to want another thing.
local GPU, CPU, every, slowed, back_in = 7000, 5000, 11122, false, nil
local function clock()
    if sim.slow() ~= slowed then slowed, back_in, head.on = sim.slow(), 200, false wear() end
    if back_in then
        back_in = back_in - 1
        if back_in == 0 then back_in, every, head.on = nil, slowed and 16683 or 11122, true wear() end
    end
    local q = R and R.main.half and 0.7 or R and R.main.quality or 0.7
    local gpu = GPU * (0.4 + 0.6 * (q / 0.7) ^ 2)
    sim.pace(math.floor(math.max(every, gpu, CPU)), math.floor(gpu), every)
end
local function second() for _, g in ipairs(created) do if g.valid and g.name == "re2vr_right_eye" then return g end end end
local function nothing() end
local the_game, seen = nothing, nothing -- what the game does before it draws, and a look at how things are then
local function frame() -- one of the game's
    the_game()
    local game_sees = camera_now(main_go)
    sim.fire("pre:BeginRendering")
    seen()
    R = { n = number, main = camera_now(main_go), guis = {} }
    local s = second()
    if s and part(s, "via.render.RenderOutput") then
        R.second = camera_now(s)
        if hooked then R.second.projection, R.second.mirror = sim.projection(part(s, "via.Camera").at), sim.mirror(part(s, "via.Camera").at) end
    end
    if hooked then
        R.main.projection = sim.projection(part(main_go, "via.Camera").at)
        R.main.mirror = sim.mirror(part(main_go, "via.Camera").at)
        R.other = sim.projection(rays.at)
        for _, g in ipairs(drawn_guis) do R.guis[g.name] = { sim.draw(g.at) } end
    end
    R.show, R.pos, R.turn, R.edges = sim.shot(number)
    R.method, R.smooth, R.sharp = renderer.props.RenderingMethod, renderer.props.AntiAliasing, renderer.props.SharpnessSetting
    if hooked and s then -- half of the picture for each, as big as its quality says
        for _, e in ipairs({ { main_go, R.main }, { s, R.second } }) do
            local q = e[2] and e[2].quality or 0
            check(sim.scene(part(e[1], "via.Camera").at, 1920 * q, 2160 * q, e[2] and e[2].half and R.method == 2) == 1, "the matrices of a scene were not made")
        end
    end
    sim.fire("post:EndRendering")
    sim.eyes_done()
    local after = camera_now(main_go)
    same_turn(after.local_turn, game_sees.local_turn, "the game's camera turn after the frame")
    same3(after.local_pos, game_sees.local_pos.x, game_sees.local_pos.y, game_sees.local_pos.z, "the game's camera place after the frame", 1e-6)
    for _, k in ipairs({ "fov", "vertical", "aspect", "near", "far" }) do check(after[k] == game_sees[k], "the game's camera %s after the frame: %s, not %s", k, tostring(after[k]), tostring(game_sees[k])) end
    clock()
    number = sim.next_frame()
    sim.fire("frame")
    if hooked then
        local p = sim.projection(part(main_go, "via.Camera").at)
        check(p[1] == 100 and p[6] == 105 and sim.mirror(part(main_go, "via.Camera").at)[9] == 324, "a projection changed outside of the drawing")
    end
    if sim.hooks(true, no_scenes) == 7 then hooked = true end
end
local function frames(k) for _ = 1, k do frame() end end
local function look_from(x, y, z, yaw, pitch)
    local b = main_go.transform.joints[1].base
    b.turn = Y(yaw) * X(pitch or 0)
    b.pos = V3(x, y, z) - b.turn * main_go.transform.joints[1].pos
end
local function play(on) flow.props.IsInGameNotPause = on end

-- The quality goes both ways from the one that most of this starts with. The last part starts with the real one.
local AS_IT_IS, times = SCENE, nil
SCENE, times = SCENE:gsub("{ quality = 0%.9", "{ quality = 0.7")
check(times == 2, "the quality of the first two ways")

---------------------------------------------------------------- how things are
local function drawn_as(quality, half, method, smooth, what, sharp)
    for k, e in pairs({ left = R.main, right = R.second }) do
        check(e and abs(e.quality - quality) < 1e-6 and e.half == half, "%s: %s at %s, half %s", what, k, tostring(e and e.quality), tostring(e and e.half))
    end
    check(R.method == method and R.smooth == smooth and R.sharp == (sharp or 0), "%s: method %s, anti-aliasing %s, sharpness %s", what, tostring(R.method), tostring(R.smooth), tostring(R.sharp))
end
local function tone_is(mode, rate, sharp, what)
    for k, go in pairs({ left = main_go, right = second() }) do
        local p = part(go, "via.render.ToneMapping").props
        check(p.TemporalAA == mode and abs(p.AntiAliasingBlendRate - rate) < 1e-6 and abs(p.Sharpness - sharp) < 1e-6, "%s: %s blends as %s, %s, %s", what, k, tostring(p.TemporalAA), tostring(p.AntiAliasingBlendRate), tostring(p.Sharpness))
    end
end
local function on_the_screen(what)
    local m = R.main
    check(m.region == "0 0 1 1" and m.id == 31 and m.manual == false, "%s: the game's picture is not whole: %s, output %s", what, m.region, tostring(m.id))
    check(m.quality == 0.75 and m.half == true and R.method == 2 and R.smooth == 1 and R.sharp == 0, "%s: its way of drawing: %s, half %s, method %s, anti-aliasing %s, sharpness %s", what, tostring(m.quality), tostring(m.half), tostring(R.method), tostring(R.smooth), tostring(R.sharp))
    check(m.fov == 50 and same_turn(m.turn, main_go.transform.joints[1].base.turn, what) == nil, "%s: its camera moved", what)
    check(not R.second or not R.second.draw and R.second.region == "0 0 0 0", "%s: the other eye still draws", what)
    check(part(main_go, "via.render.MotionBlur").props.Enabled == true and part(main_go, "via.render.SSAOControl").props.Enabled == true and part(main_go, "via.render.DepthOfField").props.Enabled == false, "%s: effects", what)
    local tone = part(main_go, "via.render.ToneMapping").props
    check(tone.Vignetting == 0, "%s: dark corners", what)
    check(tone.TemporalAA == 4 and tone.AntiAliasingBlendRate == 32 and tone.Sharpness == 0.5, "%s: it blends as %s, %s, %s", what, tostring(tone.TemporalAA), tostring(tone.AntiAliasingBlendRate), tostring(tone.Sharpness))
end
local function finish() -- what the script asked for exists in the game
    for _, group in ipairs({ "methods not found", "types not found", "fields not found", "unimplemented API", "game calls", "game field reads", "unsupported ValueType fields", "avisos", "warnings", "errors in events", "could not create" }) do
        for k, times in pairs(sim.stats()[group] or {}) do check(k:find(":get_Enabled$"), "%s: %s (%d)", group, k, times) end -- not every component has that one
    end
    return bad
end

---------------------------------------------------------------- the other part of the test: the eyes of the character, and the menu
local function person()
    -- Whom the player plays: 1.6 m from the floor to the joint of the head, which leans a little to the front.
    local hero = object("pl0000")
    local neck = V3(0, 1.6, -0.05)
    hero.transform.pos = V3(20, 1, 30)
    local head_joint = new("via.Joint", { go = hero, pos = V3(0, 0, 0), turn = Y(0), base = { pos = V3(0, 0, 0), turn = Y(0) } })
    hero.transform.named = { head = head_joint }
    local function stand(place, off) hero.transform.pos, head_joint.pos = place, place + (off or neck) end
    stand(V3(20, 1, 30))
    local function mesh(name) local go = object(name) return add(go, "via.render.Mesh", { DrawDefault = true, DrawShadowCast = true }) end
    local face, hair, hat, body = mesh("face"), mesh("hair"), mesh("hat"), mesh("body")
    local dress = add(hero, "app.ropeway.survivor.SurvivorCostumeChanger", { Face = face.at, Hair = hair.at, AccessoryObject = hat.go.at, Body = body.at })
    singles["app.ropeway.PlayerManager"] = new("app.ropeway.PlayerManager", { props = { CurrentPlayer = hero.at } })
    local lamp = object("SweetLight")
    lamp.props.DrawSelf = true
    M["via.GameObject"].get_DrawSelf = function(o) return o.draw end
    local lights = new("System.Array", { list = { new("app.ropeway.SweetLightManager.Context", { fields = { RefController = add(lamp, "app.ropeway.SweetLightController") } }), new("app.ropeway.SweetLightManager.Context", { fields = {} }) } })
    singles["app.ropeway.SweetLightManager"] = new("app.ropeway.SweetLightManager", { fields = { ContextList = lights } })
    local function headless(yes, what)
        for k, v in pairs({ face = face, hair = hair, hat = hat }) do check(v.props.DrawDefault == not yes and v.props.DrawShadowCast == true, "%s: the %s is %s", what, k, v.props.DrawDefault and "drawn" or "not drawn") end
        check(body.props.DrawDefault == true, "%s: the body is not drawn", what)
        check(lamp.draw == not yes, "%s: the lamp is %s", what, lamp.draw and "on" or "off")
    end
    -- An icon over a door, one whose object stays at the origin, and the first one of the interfaces, whose file the menu borrows.
    local door = interface("Gui_Door", "app.ropeway.gui.FloatIconBehavior")
    local lost = interface("Gui_Lost", "app.ropeway.gui.CombatIconBehavior")
    drawn_guis[#drawn_guis + 1] = door drawn_guis[#drawn_guis + 1] = lost
    local donor = interface("GUI_RemainingBullet", "app.ropeway.gui.RemainingBulletBehavior")
    donor.props.Asset = new("via.gui.GUIResourceHolder").at

    local UP, FRONT = 0.07, 0.07
    GPU = 8500 -- no room for a better picture
    local kept, spanish = 0, false
    local running = {}
    local function start() -- the one before, if there is one, does nothing any more
        local mine, was = { on = true }, {}
        running.on, running = false, mine
        for _, k in ipairs({ "on_frame", "on_script_reset", "on_pre_application_entry", "on_application_entry" }) do
            was[k] = re[k]
            re[k] = function(a, b)
                local f = b or a
                local function only() if mine.on then return f() end end
                if b then was[k](a, only) else was[k](only) end
            end
        end
        sim.kept(kept, spanish)
        check(sim.load_script(SCENE, "scene.lua"), "the script does not load")
        for k, f in pairs(was) do re[k] = f end
    end
    start()
    rays.props.IsRayTracingOn = false
    play(true) cam_system.props.BusyCameraType = KIND.PLAYER
    -- The game's camera is 1.8 m behind and 0.5 m to the right, looking to -z, a little down.
    look_from(20.5, 2.7, 31.8, 0, -10)
    frames(80)
    check(R.show == vr.INSIDE and said("seen with the eyes of the character"), "it is not in first person: %s", tostring(R.show))
    local function between() return (R.main.pos + R.second.pos) * 0.5 end
    local function at_eyes(x, y, z, turn, what, eps) same3(between(), x, y, z, what, eps) same_turn(R.main.turn, turn, what .. ", turn") same_turn(R.second.turn, turn, what .. ", right turn") end
    at_eyes(20, 1 + 1.6 + UP, 30 - 0.05 - FRONT, Y(0), "in first person")
    same3(R.second.pos - R.main.pos, 0.06, 0, 0, "between the eyes")
    headless(true, "in first person")
    -- The head of the player moves in the room: 10 cm to the right, 20 forward and 5 up, and looks to the left. The view was centred looking to 20.
    local right, front = Y(20) * V3(1, 0, 0), Y(20) * V3(0, 0, -1)
    head.pos, head.turn = V3(0.5, 1.2, 0.3) + right * 0.1 + front * 0.2 + V3(0, 0.05, 0), Y(65)
    wear() frame()
    at_eyes(20.1, 2.72, 29.68, Y(45), "the head moves")
    head.pos, head.turn = V3(0.5, 1.2, 0.3), Y(20) wear() frame()
    -- The stick turns the game's camera around the character: the eyes stay over its body, and look there.
    look_from(18.2, 2.7, 30.5, -90, 15) frame()
    at_eyes(20 + FRONT, 2.67, 29.95, Y(-90), "turned with the stick")
    look_from(20.5, 2.7, 31.8, 0, -10) frame()
    -- Each step moves the head 3 cm up and down, three times per second: almost nothing of it is left. What lasts stays.
    local least, most = 100, -100
    for k = 1, 270 do
        stand(V3(20, 1, 30 - k * 0.015), neck + V3(0, 0.03 * math.sin(k / 90 * 3 * 2 * math.pi), 0))
        frame()
        local p = between()
        same(p.z, 30 - k * 0.015 - 0.05 - FRONT, "walking", 1e-3)
        if k > 90 then least, most = math.min(least, p.y), math.max(most, p.y) end
    end
    check(most - least < 0.012 and most - least > 0.001, "the steps move the view %.4f m", most - least)
    stand(V3(20, 1, 30), neck) frame()
    at_eyes(20, 2.67, 29.88, Y(0), "back at once: it is far", 0.02)
    stand(V3(20, 1, 30), V3(0, 1.2, -0.3)) frame()
    check(between().y > 2.6, "it bends down at once") frames(250)
    at_eyes(20, 1 + 1.2 + UP, 30 - 0.3 - FRONT, Y(0), "bent down", 2e-3)
    stand(V3(20, 1, 30), neck) frames(400)

    -- Interfaces: what is on the screen goes in front of the eyes, level. What is over something of the scene, over it, as big as the game's camera sees it.
    local function pixel(m, x, y) return V3(m[1] * x + m[5] * y + m[13], m[2] * x + m[6] * y + m[14], m[3] * x + m[7] * y + m[15]) end
    local h, w = math.tan(math.rad(25)), math.tan(math.rad(25)) * 1.7777778
    local m = R.guis.Gui_Bullets[7]
    same3(pixel(m, 960, 540), 20, 2.67, 29.88 - 2, "the bullets", 2e-3) same3(pixel(m, 0, 0), 20 - 1.6 * w, 2.67 + 1.6 * h, 27.88, "the bullets, top left", 2e-3)
    local eye, cam, look = V3(20, 2.67, 29.88), V3(20.5, 2.7, 31.8), X(-10)
    local function on_thing(name, p, what) -- the game draws it at the pixel where its camera sees p, 100 pixels wide
        local v = look:inverse() * (p - cam)
        local x, y = 960 + v.x / -v.z / w * 960, 540 - v.y / -v.z / h * 540
        local m = R.guis[name][7]
        same3(pixel(m, x, y), p.x, p.y, p.z, what .. ": its place", 5e-3)
        local size = (pixel(m, x + 50, y) - pixel(m, x - 50, y)):length()
        same(size / (p - eye):length(), 100 / 960 * w * -v.z / (p - cam):length(), what .. ": its size", 1e-3)
    end
    door.go.transform.pos = V3(20.3, 2.1, 28.2)
    frames(3) on_thing("Gui_Door", V3(20.3, 2.1, 28.2), "the icon of a door")
    local ahead = cam + look * V3(0, 0, -1) * ((eye - cam):dot(look * V3(0, 0, -1)) + 1)
    on_thing("Gui_Lost", ahead, "an icon that does not say where")
    local hit = ValueType.new(sdk.find_type_definition("System.Nullable`1<via.vec3>"))
    local target = cam + look * V3(0, 0, -6)
    hit:set_field("_HasValue", true) hit:set_field("_Value", target)
    cam_system.props.IsHitViewTerrain, cam_system.props.HitViewTerrainPosition = true, hit
    frames(80) on_thing("Gui_Reticle", target, "the reticle")
    door.go.valid = false frames(3) door.go.valid = true

    -- When something grabs the character, the view goes out. On the way there, it does not turn.
    cam_system.props.BusyCameraType = KIND.INTERPOLATION look_from(22, 2, 30, 70) frames(3)
    at_eyes(20, 2.67, 29.88, Y(0), "on its way to another camera", 1e-3)
    cam_system.props.BusyCameraType = KIND.ACTION look_from(23, 2, 30, 90) frames(2)
    check(R.show == vr.NOTHING, "the change is seen") same3(between(), 23, 2, 30, "grabbed") same_turn(R.main.turn, Y(90), "grabbed") headless(false, "grabbed")
    frames(10) check(R.show == vr.INSIDE, "it stays hidden while it is grabbed")
    cam_system.props.BusyCameraType = KIND.INTERPOLATION look_from(21, 2, 31, 40) frames(5) same3(between(), 21, 2, 31, "on its way back")
    cam_system.props.BusyCameraType = KIND.PLAYER look_from(20.5, 2.7, 31.8, 0, -10) frames(2)
    check(R.show == vr.NOTHING, "the change back is seen") frames(10) check(R.show == vr.INSIDE, "it stays hidden") at_eyes(20, 2.67, 29.88, Y(0), "free again", 1e-3) headless(true, "free again")
    -- In a menu of the game everything is as it was. Other clothes: the new head goes away too, and the old one comes back.
    gui.props.IsGuiOpen = true frames(3) headless(false, "in a menu of the game") gui.props.IsGuiOpen = false frames(30) headless(true, "after a menu of the game")
    local before = hair
    hair = mesh("other hair") dress.props.Hair = hair.at frames(2) headless(true, "with other hair")
    -- The game says in every frame that the face has to be drawn, and has another lamp in another place.
    local drawn = {}
    the_game, seen = function() face.props.DrawDefault = true end, function() drawn[#drawn + 1] = face.props.DrawDefault end
    frames(3) check(#drawn == 3 and not drawn[1] and not drawn[2] and not drawn[3], "the game draws the face again") the_game, seen = nothing, nothing
    local first_lamp = lamp
    lamp = object("SweetLight 2") lamp.draw = true
    lights.list[3] = new("app.ropeway.SweetLightManager.Context", { fields = { RefController = add(lamp, "app.ropeway.SweetLightController") } }) frames(31) headless(true, "with another lamp") check(first_lamp.draw == false, "the first lamp is on again")
    head.inside = false wear() frames(10) headless(false, "on the big screen") check(first_lamp.draw == true, "the first lamp stays off") check(before.props.DrawDefault == true, "the hair of before stays hidden") head.inside = true wear() frames(30)
    -- Another character, and one that goes away with the scene.
    local other = object("pl1000")
    other.transform.pos = V3(5, 0, 5)
    other.transform.named = { head = new("via.Joint", { go = other, pos = V3(5, 1.5, 5), turn = Y(0), base = { pos = V3(0, 0, 0), turn = Y(0) } }) }
    singles["app.ropeway.PlayerManager"].props.CurrentPlayer = other.at
    look_from(5, 1.6, 7, 0) frames(3) at_eyes(5, 1.5 + UP, 5 - FRONT, Y(0), "another character") check(face.props.DrawDefault == true and hair.props.DrawDefault == true, "the first character has no head")
    other.valid = false frames(2) same3(between(), 5, 1.6, 7, "without a character") check(errors_of == nil and R.show ~= nil, "it fails without a character")
    singles["app.ropeway.PlayerManager"].props.CurrentPlayer = hero.at look_from(20.5, 2.7, 31.8, 0, -10) frames(20) at_eyes(20, 2.67, 29.88, Y(0), "the first one again", 1e-3)

    ---------------------------------------------------------------- the menu
    local TAPPED, CROSS, CIRCLE, L, RI, U, D = 6, 0x4000, 0x2000, 0x80, 0x20, 0x10, 0x40
    local asked = sim.pad()
    local board
    local function pad(b, x, y, k) sim.pad(b, x or 0, y or 0) frames(k or 2) sim.pad(0) frames(1) end
    local function tap() sim.pad(TAPPED) frames(3) sim.pad(0, 0, 0, true) frames(2) end
    local function find_board() for _, g in ipairs(created) do if g.valid and g.name == "re2vr_menu" then return g end end end
    local function open() board = find_board() return board ~= nil and board.draw == true end
    local function reads(s, times) -- some text that is seen says it; times: so many of them, not one more
        local k = 0
        for _, p in ipairs(pieces) do if p.type == "via.gui.Text" and p.props.Visible ~= false and p.i and (p.props.Message or ""):find(s, 1, true) then k = k + 1 end end
        return times and k == times or not times and k > 0
    end
    local function deaf() local all, none = sim.input() check(all ~= none, "the game hears some of the controller") return none end
    -- Without the interface that it borrows, the camera changes at once.
    local from = #lines
    frames(100) check(not find_board(), "a menu without a file") check(select(3, sim.pad()) == true, "the taps are not for the scripts")
    tap() frames(170) check(not said("@third", from) and not deaf(), "it does not wait for the menu") frames(30) check(said("@third", from) and said("@keep", from), "the player does not know of the change") same3(between(), 20.5, 2.7, 31.8, "changed without a menu") headless(false, "changed without a menu")
    tap() frames(200) check(said("@first", from), "nor of the one back") at_eyes(20, 2.67, 29.88, Y(0), "and back without a menu", 1e-3)
    in_scene.GUI_RemainingBullet = donor.go
    frames(60)
    local gui_of = part(find_board(), "via.gui.GUI")
    drawn_guis[#drawn_guis + 1] = gui_of gui_of.name = "menu"
    check(not open() and gui_of.props.Asset == donor.props.Asset and gui_of.props.Segment == 7, "the board is not ready, or it is seen")
    for _, p in ipairs(gui_of.view.children) do check(p.type ~= "via.gui.Panel" or p.props.ForceInvisible == true, "the interface that it borrows is seen") end
    check(not deaf(), "the game does not hear the controller")
    head.pos, head.turn = V3(0.5, 1.2, 0.3) + right * 0.1, Y(50) wear() -- 10 cm to the right, looking 30 degrees to the left
    tap()
    check(open() and reads("Camera") and reads("<  First person  >") and reads("Centre the view") and reads("through the eyes"), "the menu does not open")
    check(deaf(), "the game hears the controller while the menu is open")
    local function board_at(what)
        local m, c = R.guis.menu[7], V3(20.1, 2.67, 29.88) + Y(30) * V3(0, 0, -1.5)
        same3(pixel(m, 960, 540), c.x, c.y, c.z, what, 3e-3)
        local a = c + Y(30) * V3(-0.83 * 1.5 * 0.75, 0.467 * 1.5 * 0.75, 0)
        same3(pixel(m, 0, 0), a.x, a.y, a.z, what .. ", top left", 3e-3)
    end
    board_at("the menu is where the player looks") head.turn = Y(-40) wear() frames(3) board_at("the menu does not follow the head") head.pos, head.turn = V3(0.5, 1.2, 0.3), Y(20) wear()
    -- First or third person.
    from = #lines
    pad(RI) check(reads("<  Third person  >") and said("@keep 87", from) == nil and said("@keep", from), "it does not change to third person") frames(12)
    same3(between(), 20.5, 2.7, 31.8, "in third person, with the menu") check(open(), "the menu closes with a change")
    pad(L) frames(12) check(reads("<  First person  >"), "it does not change back") at_eyes(20, 2.67, 29.88, Y(0), "in first person again", 1e-3)
    pad(0, 0.9) check(reads("<  Third person  >"), "the stick does not change it") pad(CROSS) check(reads("<  First person  >"), "nor does the cross") frames(12)
    -- Where the head was does not count for the other camera: the player stays where the change found them.
    head.pos = V3(0.5, 1.2, 0.3) + right * 0.3 wear() frames(2) at_eyes(20.3, 2.67, 29.88, Y(0), "30 cm to the right", 1e-3) pad(RI) frames(12) same3(between(), 20.5, 2.7, 31.8, "in third person, from there")
    head.pos = V3(0.5, 1.2, 0.3) wear() pad(L) frames(12) at_eyes(20, 2.67, 29.88, Y(0), "in first person, from there", 1e-3)
    -- The eyes: higher and to the front. Held, it goes on.
    check(reads("you get free"), "the first help is not whole") pad(D) check(reads("<  +0 cm  >") and reads("higher or lower") and not reads("you get free") and reads("O: close", 1), "the height of the eyes") pad(RI) check(reads("<  +2 cm  >"), "2 cm") pad(RI, 0, 0, 90) check(reads("<  +18 cm  >") or reads("<  +20 cm  >") or reads("<  +16 cm  >"), "it does not go on while it is held") pad(RI, 0, 0, 200) check(reads("<  +30 cm  >"), "there is no end")
    frames(3) at_eyes(20, 2.97, 29.88, Y(0), "30 cm higher", 1e-3) for _ = 1, 15 do pad(L) end check(reads("<  +0 cm  >"), "back to 0")
    pad(D) pad(L) pad(L) check(reads("-4 cm"), "4 cm back") frames(3) at_eyes(20, 2.67, 29.92, Y(0), "4 cm back", 1e-3) pad(RI) pad(RI)
    -- How much is blended.
    pad(D) check(reads("<  Normal  >"), "smoothing") pad(RI) frames(20) check(reads("<  Little  >"), "a little") tone_is(1, 4, 0.2, "a little") drawn_as(0.7, false, 0, 1, "a little")
    pad(RI) frames(20) check(reads("<  None  >"), "none") drawn_as(0.7, false, 0, 0, "none") pad(RI) frames(20) tone_is(1, 10, 0.333, "normal again") drawn_as(0.7, false, 0, 1, "normal again")
    -- The big screen: the menu stays, flat.
    pad(D) check(reads("<  Inside the game  >"), "the picture") pad(RI) check(select(2, sim.pad()) == false and reads("<  Big screen  >"), "it does not ask for the big screen") head.inside = false wear() frames(10)
    on_the_screen("the big screen, from the menu") check(open() and R.guis.menu[2] == 31 and R.guis.menu[3] == 0, "the menu is not flat") pad(L) check(select(2, sim.pad()) == true, "nor for the inside") head.inside = true wear() frames(30) check(R.show == vr.INSIDE and open(), "it does not come back")
    -- Centred, and closed: the game does not hear the button that closes it.
    pad(D) local before = sim.pad(CROSS) frames(2) check(sim.pad(CROSS) == before + 1 and not open() and deaf(), "it is not centred, or the game hears the button that does it") frames(5) check(deaf(), "the game hears the held button") sim.pad(0) frames(2) check(not deaf(), "the game does not hear the controller again")
    head.pos, head.turn = V3(0.5, 1.2, 0.3) + right * 0.1, Y(50) wear() tap() check(open() and reads("<  First person  >"), "it does not open again") board_at("opened again, somewhere else") head.pos, head.turn = V3(0.5, 1.2, 0.3), Y(20) wear() pad(U) check(reads("What you are looking at"), "up from the first one goes to the last one") pad(CIRCLE) check(not open(), "the circle does not close it")
    tap() check(open(), "it does not open a third time") tap() check(not open(), "both sticks do not close it")
    -- While the game is in something else, it closes, and both sticks centre the view.
    tap() check(open(), "a fourth time") cam_system.props.BusyCameraType = KIND.EVENT frames(3) check(not open() and not deaf(), "it stays in a film")
    before = sim.pad() tap() check(sim.pad() == before + 1 and not open(), "in a film, both sticks do not centre the view") cam_system.props.BusyCameraType = KIND.PLAYER frames(30)
    -- Whatever happens to the headset, the game hears its controller again: it is turned off, what reads the buttons stops, or one of them stays pressed.
    tap() check(open() and deaf(), "a fifth time, before the headset is off") head.on = false wear() frames(3) check(not open() and not deaf(), "the menu stays without a headset") head.on = true wear() frames(30)
    tap() check(open() and deaf(), "with the headset again") sim.stopped(true) frames(100) check(deaf(), "it gives up too soon") frames(40) check(not deaf(), "the game never hears the controller again") sim.stopped(false) frames(2) check(open() and deaf(), "it goes on")
    sim.pad(CIRCLE) frames(150) check(not open() and deaf(), "the game hears the button that closes it") frames(50) check(not deaf(), "a button that stays pressed") sim.pad(0) frames(2)
    -- It goes away with the scene, and is made again.
    tap() check(open(), "a fifth time") local old = board old.valid = false frames(3) check(not deaf(), "the game does not hear the controller after the menu is gone") frames(60) check(find_board() ~= nil and find_board() ~= old, "it is not made again") tap() check(open(), "the new one does not open") tap()
    gui.props.IsGuiOpen = true find_board().valid = false frames(5) gui.props.IsGuiOpen = false frames(5) check(not find_board(), "it does not wait to make it") tap() frames(3) check(open(), "asked for at once, it does not open when it is ready") tap() check(not open(), "nor close")
    -- Something in it fails: the rest goes on, and the camera changes without it.
    from = #lines fail = "set_Message" find_board().valid = false frames(60) for _, p in ipairs(pieces) do p.props.Visible = false end tap() frames(20) check(said("ERROR menu, show", from) and find_board() ~= nil and not deaf(), "one failure is too much for it") fail = nil frames(40)
    check(open() and deaf() and reads("Camera"), "it does not open after a failure") tap() check(not open(), "nor close after it")
    from = #lines fail = "set_Message" find_board().valid = false frames(60) for _, p in ipairs(pieces) do p.props.Visible = false end for _ = 1, 2 do tap() frames(200) end fail = nil
    check(said("@third", from) and said("@first", from) and find_board() == nil and R.show == vr.INSIDE and not deaf(), "a failure in the menu") from = #lines tap() frames(200) check(said("@third", from), "without the menu, the camera does not change") tap() frames(200) check(said("@first", from), "nor back")
    -- Another time: as the player left it, in the player's language.
    from = #lines tap() frames(200) local number
    for i = from + 1, #lines do number = tonumber(lines[i]:match("@keep (%d+)")) or number end
    sim.fire("reset") kept, spanish = number, true start() frames(100) same3(between(), 20.5, 2.7, 31.8, "in third person from the start") check(said("chosen another time: third person, eyes +0 and +0 cm, blend 1", from), "what was chosen before: %s", tostring(number))
    tap() check(open() and reads("Opciones de VR") and reads("<  Tercera persona  >") and reads("O: cerrar"), "the menu in Spanish") from = #lines pad(L) pad(D) pad(RI) pad(D) pad(L) pad(L) pad(D) pad(RI) frames(20)
    for i = from + 1, #lines do number = tonumber(lines[i]:match("@keep (%d+)")) or number end
    sim.fire("reset") kept, spanish, from = number, false, #lines start() frames(100) check(said("chosen another time: first person, eyes +2 and -4 cm, blend 2", from), "what was chosen before, again: %s", tostring(number)) at_eyes(20, 2.69, 29.92, Y(0), "as it was chosen before", 1e-3) tone_is(1, 4, 0.2, "as it was chosen before")
    for _, wrong in ipairs({ 2, 1, 0xFFFFFFFF, 1 | 1 << 2 | 127 << 4 | 64 << 11 }) do sim.fire("reset") kept, from = wrong, #lines start() frames(100) check(not said("chosen another time", from), "it believes %d", wrong) at_eyes(20, 2.67, 29.88, Y(0), "with something else written down", 1e-3) end
    -- The mod goes away: everything as it was.
    sim.fire("reset") headless(false, "the mod is gone") on_the_screen_now = nil
    for _, g in ipairs(created) do check(not g.valid or g.name ~= "re2vr_right_eye" and g.name ~= "re2vr_menu", "%s stays", g.name) end
    check(renderer.props.SSRSetting == 1 and not deaf(), "something stays when the mod goes away")
end
if PART == "person" then person() return finish() end

---------------------------------------------------------------- 1. the title: nothing changes
check(sim.load_script(SCENE, "scene.lua"), "the script does not load")
local out = part(main_go, "via.render.RenderOutput")
frames(30)
check(R.show == nil and #created == 0 and out.sets == nil, "something changed in the title")
check(said("now: not playing"), "it does not say why")

---------------------------------------------------------------- 2. the game starts
play(true) cam_system.props.BusyCameraType = KIND.PLAYER
look_from(10, 2, 5, 90, -30)
frames(20)
check(rays.props.IsRayTracingOn == false, "ray tracing is still on")
check(#created == 0, "it did not wait for ray tracing to go away")
local before = { config = {}, id = out.props.RenderOutputID }
frames(60)
check(#created == 1, "%d cameras", #created)
local r = R.second
check(r and r.id == 2 and r.region == "0.5 0 1 1" and r.draw and r.manual, "the right eye's output: %s", r and r.region or "none")
check(R.main.id == 1 and R.main.region == "0 0 0.5 1" and R.main.manual, "the left eye's output: %s", R.main.region)
drawn_as(0.7, false, 0, 1, "all the columns")
check(R.show == vr.INSIDE, "it does not show the inside: %s", tostring(R.show))
tone_is(1, 10, 0.333, "how much is blended")
check(renderer.props.SSRSetting == 0, "reflections of what is on the screen")
check(renderer.props.LensDistortionSetting == 2 and renderer.props.TransparentBufferQuality == 5 and renderer.props.MotionBlurEnable == false and renderer.props.FilmGrainEnable == false and
    renderer.props.ShadowQuality == 2 and renderer.props.AOSetting == 0, "the settings of the game")
check(part(main_go, "via.render.MotionBlur").props.Enabled == false and part(main_go, "via.render.SSAOControl").props.Enabled == false, "motion blur or the shade in the corners is on")
check(part(main_go, "via.render.ToneMapping").props.Vignetting == 2, "dark corners: %s", tostring(part(main_go, "via.render.ToneMapping").props.Vignetting))
check(part(created[1], "via.render.LDRPostProcess").props.ColorCorrect == part(main_go, "via.render.LDRPostProcess").props.ColorCorrect, "the eyes do not share their colours")
check(not part(created[1], "via.render.MotionBlur") and not part(created[1], "via.render.SSAOControl") and not part(created[1], "via.render.ExperimentalRayTrace"), "an effect that does not go with two eyes")
check(out.cuts == 1 and part(created[1], "via.render.RenderOutput").cuts == 1, "the history of the picture was not cut")

---------------------------------------------------------------- 3. where the eyes are
local function eyes(what, x, y, z, right, turn) -- the middle, half the distance between the eyes to the right, and where they look
    same3(R.main.pos, x - right.x, y - right.y, z - right.z, what .. ", left eye") same3(R.second.pos, x + right.x, y + right.y, z + right.z, what .. ", right eye")
    same_turn(R.main.turn, turn, what .. ", left turn") same_turn(R.second.turn, turn, what .. ", right turn")
end
-- Yaw of 90: the camera looks to -x, and its right is -z. The pitch of the game's camera is not the head's.
eyes("centred", 10, 2, 5, V3(0, 0, -0.03), Y(90))
same3(R.pos, 0.5, 1.2, 0.3, "the head of the shot") same_turn(R.turn, Y(20), "the turn of the shot")
local t = math.tan(math.atan(1.842) + math.rad(1.5))
local i = math.tan(math.atan(0.947) + math.rad(1.5))
local v = math.tan(math.atan(1.329) + math.rad(1.5))
for k, e in ipairs({ t, i, v, v, i, t, v, v }) do same(R.edges[k], e, "edge " .. k) end
same(R.main.fov, math.deg(2 * math.atan(v)), "field of view", 1e-3) same(R.main.aspect, t / v, "aspect") check(R.main.vertical == true, "not vertical")
same(R.second.near, 0.05, "near") same(R.second.far, 900, "far", 1e-3)
local p, q = R.main.projection, R.second.projection
same(p[1], 2 / (t + i), "left x") same(p[6], 1 / v, "left y") same(p[9], (i - t) / (t + i), "left centre") same(p[10], 0, "left height")
same(q[1], 2 / (t + i), "right x") same(q[9], (t - i) / (t + i), "right centre") check(p[11] == 110 and p[15] == 114 and R.other[1] == 100, "the rest of the projection changed")
for _, e in ipairs({ R.main, R.second }) do -- in a mirror, left and right are the other way round
    local a, b = e.projection, e.mirror
    check(b[1] == a[1] and b[6] == a[6] and b[9] == -a[9] and b[10] == a[10] and b[11] == 326 and b[2] == 317, "the projection in a mirror")
end

-- The head moves 10 cm to its right, 5 up and 20 forward, turns 30 to the left and looks 10 up. The player also turns with the stick.
local side, front = Y(20) * V3(1, 0, 0), Y(20) * V3(0, 0, -1)
head.pos = V3(0.5, 1.2, 0.3) + side * 0.1 + V3(0, 0.05, 0) + front * 0.2
head.turn = Y(50) * X(10)
wear()
look_from(10, 2, 5, 180, 25)
frame()
-- Yaw of 180: looks to +z, its right is -x.
local turn = Y(210) * X(10)
eyes("moved", 10 - 0.1, 2 + 0.05, 5 + 0.2, turn * V3(0.03, 0, 0), turn)
same3(R.pos, head.pos.x, head.pos.y, head.pos.z, "the moved head of the shot") same_turn(R.turn, head.turn, "the moved turn of the shot")
-- Straight down, the camera keeps the direction it had.
look_from(10, 2, 5, 180, -90)
frame()
eyes("straight down", 10 - 0.1, 2 + 0.05, 5 + 0.2, turn * V3(0.03, 0, 0), turn)
-- Centred with the sticks: where the head is now is the new reference.
head.centre = 2 wear() look_from(10, 2, 5, 0, 0)
frames(2)
eyes("centred again", 10, 2, 5, X(10) * V3(0.03, 0, 0), X(10))
-- In another place of the room.
head.pos = head.pos + V3(2, 0, 0) wear()
frame()
eyes("in another place", 10, 2, 5, X(10) * V3(0.03, 0, 0), X(10))
head.turn = Y(20) head.centre = 3 wear()

---------------------------------------------------------------- 4. interfaces
look_from(1, 2, 3, 90, 20)
frames(3)
local function shown(name, times, outputs, type, what) local d = R.guis[name] check(d[1] == times and (times == 0 or d[2] == outputs and d[3] == type), "%s: drawn %d, outputs %d, type %d", what, d[1], d[2], d[3]) return d[7] end
shown("Gui_Danger", 0, 0, 0, "what covers the screen") shown("Gui_Pc", 1, 1, 0, "a screen of the scene") shown("Gui_Dial", 1, 31, 1, "in the world")
local function pixel(m, x, y) return V3(m[1] * x + m[5] * y + m[13], m[2] * x + m[6] * y + m[14], m[3] * x + m[7] * y + m[15]) end
local turn, at = Y(90) * X(20), V3(1, 2, 3)
local function on_panel(m, far, size, what)
    local h = math.tan(math.rad(25)) * far * size
    local w = h * 1.7777778
    local c = at + turn * V3(0, 0, -far)
    local a, b, e = turn * V3(-w, h, 0), turn * V3(w, -h, 0), turn * V3(0, 0, 0)
    local g = pixel(m, 960, 540) same3(g, c.x, c.y, c.z, what .. ", centre", 1e-3)
    g = pixel(m, 0, 0) same3(g, c.x + a.x, c.y + a.y, c.z + a.z, what .. ", top left", 1e-3)
    g = pixel(m, 1920, 1080) same3(g, c.x + b.x, c.y + b.y, c.z + b.z, what .. ", bottom right", 1e-3)
end
on_panel(shown("Gui_Bullets", 1, 31, 1, "the bullets"), 2, 0.8, "the bullets")
local d = R.guis.Gui_Bullets
check(d[4] == 1 and d[5] == 0 and d[6] == 1, "the bullets are not over everything with their own colours")
check(sim.peek4(bullets.view.at, 0x1d8) == 0 and sim.peek4(bullets.at, 0x50) == 1, "the interface did not go back to what it was")
-- The reticle goes to what it points at: 4 metres ahead of the game's camera.
local hit = ValueType.new(sdk.find_type_definition("System.Nullable`1<via.vec3>"))
hit:set_field("_HasValue", true) hit:set_field("_Value", at + turn * V3(0, 0, -4))
cam_system.props.IsHitViewTerrain, cam_system.props.HitViewTerrainPosition = true, hit
frames(60)
on_panel(shown("Gui_Reticle", 1, 31, 1, "the reticle"), 4, 1, "the reticle")
local late = interface("Gui_Late", nil, { mesh = true })
drawn_guis[#drawn_guis + 1] = late
frame() shown("Gui_Late", 0, 0, 0, "a new one, before it is known") frame() shown("Gui_Late", 1, 1, 0, "with a mesh of its own")

---------------------------------------------------------------- 5. what the game changes in its camera
out.props.ImageQuality, out.props.Interleave, out.props.Cutscene, renderer.props.RenderingMethod = 0.6, true, true, 2
frame() drawn_as(0.7, false, 0, 1, "after the game changes it")
part(main_go, "via.render.ToneMapping").props.EV = 0.9
part(main_go, "via.render.MotionBlur").props.Enabled = true
frames(20)
check(R.second.film == true, "the other eye is not in a film") same(part(created[1], "via.render.ToneMapping").props.EV, 0.9, "the other eye's light")
check(part(main_go, "via.render.MotionBlur").props.Enabled == false, "the game turned motion blur on")

---------------------------------------------------------------- 6. a menu, and back
gui.props.IsGuiOpen = true
frame() check(R.show == vr.INSIDE, "it left in the middle of a frame")
frame() check(R.show == vr.NOTHING, "the change is seen") on_the_screen("a menu")
check(R.guis.Gui_Bullets[2] == 1 and R.guis.Gui_Bullets[3] == 0, "the menu is not flat")
frames(5) check(R.show == nil, "the menu is hidden")
check(renderer.props.MotionBlurEnable == false, "the settings came back in a menu")
gui.props.IsGuiOpen = false
frames(5) check(R.show == nil, "it came back too soon")
frames(3) check(R.show == vr.NOTHING and R.main.region == "0 0 0.5 1", "it does not come back")
frames(12) check(R.show == vr.INSIDE and #created == 1, "it did not come back inside")
for what, f in pairs({ ["a film"] = function(on) cam_system.props.BusyCameraType = on and KIND.EVENT or KIND.PLAYER end, ["the map"] = function(on) gui.props.IsOpenMap = on end, ["a fade"] = function(on) fade.out = on end,
    ["the headset off"] = function(on) head.on = not on wear() end }) do
    f(true) frames(2) on_the_screen(what) frames(20) check(R.show == nil, "%s is hidden", what) f(false) frames(22) check(R.show == vr.INSIDE, "after %s: %s", what, tostring(R.show))
end
cam_system.props.BusyCameraType = KIND.INTERPOLATION frames(5) check(R.show == vr.INSIDE, "from one camera to another it goes out")
cam_system.props.BusyCameraType = KIND.PLAYER_SIGHT frames(5) check(R.show == vr.INSIDE, "it goes out to aim")
cam_system.props.BusyCameraType = KIND.PLAYER

---------------------------------------------------------------- 7. another place of the game: its camera and ours go away with the old one
local old = main_go
created[1].valid, old.valid = false, false
main_go = game_camera("Main Camera")
look_from(3, 1, 2, 0)
frames(2) on_the_screen("a new scene") frames(30)
check(#created == 2 and R.show == vr.INSIDE and R.main.region == "0 0 0.5 1", "it does not go into the new scene")
-- The camera changes, but the old one is still there.
local old, ours = main_go, created[2]
main_go = game_camera("Another Camera")
frames(40)
check(#created == 3 and not ours.valid and R.show == vr.INSIDE, "it does not go to the new camera")
check(region(part(old, "via.render.RenderOutput")) == "0 0 1 1" and part(old, "via.render.RenderOutput").props.RenderOutputID == 31, "the old camera did not get its picture back")
-- Only ours goes away.
created[3].valid = false
frames(40) check(#created == 4 and R.show == vr.INSIDE, "it does not make its camera again")

---------------------------------------------------------------- 8. the player asks for the big screen
head.inside = false wear()
frames(20) on_the_screen("asked by the player") check(R.show == nil, "hidden")
check(renderer.props.LensDistortionSetting == 0 and renderer.props.TransparentBufferQuality == 3 and renderer.props.MotionBlurEnable == true and renderer.props.DepthOfFiledEnable == true and renderer.props.FilmGrainEnable == true and
    renderer.props.LensFlareEnable == true and renderer.props.ChromaticAberration == false and renderer.props.ShadowQuality == 3 and renderer.props.AOSetting == 1 and renderer.props.SSRSetting == 1, "the settings of the game did not come back")
head.inside = true wear() frames(22) check(R.show == vr.INSIDE, "and inside again")

---------------------------------------------------------------- 9. something fails
local from = #lines
fail = "set_Position" frame() fail = nil
frame() on_the_screen("after a failure") check(said("ERROR look", from), "it says nothing of the failure")
frames(60) check(R.show == nil, "it did not wait") frames(100) check(R.show == vr.INSIDE, "it does not try again")
fail = "get_HitViewTerrainPosition" frame() fail = nil frame() on_the_screen("after another failure") frames(160) check(R.show == vr.INSIDE, "it does not try a second time")
fail = "createComponent" created[#created].valid = false frames(20) check(second() == nil, "half a camera is left") on_the_screen("after a failure to make the camera") fail = nil
frames(160) check(R.show == vr.INSIDE, "it does not make the camera after a failure")
fail = "set_Rotation" frames(400) fail = nil
check(said("@screen", from), "the player does not know") frames(300) on_the_screen("given up") check(R.show == nil and renderer.props.MotionBlurEnable == true, "it goes on trying")

---------------------------------------------------------------- 10. the ways of drawing: the script is loaded again, as it gave up
check(sim.load_script(SCENE, "scene.lua"), "the script does not load again")
frames(100) check(R.show == vr.INSIDE, "it does not go in after it is loaded again")
local function next_way(blinks, what) -- how many times the picture goes away after it is back
    head.change = head.change + 1 wear()
    local from, seen, gone, last = #lines, false, 0, nil
    frame() -- the one in which it is asked for is already on its way
    for _ = 1, 60 + 54 * (blinks + 1) do
        frame()
        check(R.show == vr.INSIDE or R.show == vr.NOTHING, "%s: neither inside nor hidden: %s", what, tostring(R.show))
        if R.show == vr.INSIDE then seen = true elseif seen and last == vr.INSIDE then gone = gone + 1 end
        last = R.show
    end
    check(gone == blinks and last == vr.INSIDE, "%s: it went away %d times, not %d", what, gone, blinks)
    check(said("@way " .. blinks, from), "%s: the player does not know", what)
end
local function other_pace(way, what) -- to the one of 60 pictures per second, or from it: the headset turns off for a moment
    local from, was = #lines, slowed
    head.change = head.change + 1 wear() frames(20)
    check(slowed ~= was and said("@way " .. way, from), "%s: the headset does not change", what)
    on_the_screen(what .. ", while the headset is off") frames(250)
    check(R.show == vr.INSIDE and slowed == not was, "%s: it does not come back inside", what)
end
local function menu(what) gui.props.IsGuiOpen = true frames(3) on_the_screen(what) gui.props.IsGuiOpen = false frames(40) check(R.show == vr.INSIDE, "it does not come back: %s", what) end
drawn_as(0.7, false, 0, 1, "way 1")
next_way(2, "way 2") drawn_as(0.7, false, 0, 0, "way 2") check(said("left 1344 x 1512 in", #lines - 12), "the size of what is drawn")
next_way(3, "way 3") drawn_as(1, true, 2, 1, "way 3") check(said("left 1920 x 2160, half of its columns", #lines - 12), "the size of the game's own")
other_pace(4, "way 4") drawn_as(0.8, false, 0, 1, "way 4")
-- A menu puts all of the game's back, and the same way goes on after it. In there, the button does nothing.
gui.props.IsGuiOpen = true frames(3) on_the_screen("a menu, from way 4")
head.change = head.change + 1 wear() frames(5)
gui.props.IsGuiOpen = false frames(40) drawn_as(0.8, false, 0, 1, "way 4 after a menu") check(R.show == vr.INSIDE and slowed, "it does not come back to way 4")
other_pace(1, "from way 4 to 1") drawn_as(0.7, false, 0, 1, "way 1 again")
-- The GPU has room: after a while and a menu, a better picture. Then another one does not fit in the time there is.
menu("too soon") drawn_as(0.7, false, 0, 1, "after a menu that came too soon")
frames(1000) drawn_as(0.7, false, 0, 1, "it gets better while it is seen") menu("the GPU has room") drawn_as(0.8, false, 0, 1, "the GPU had room")
frames(1000) menu("the GPU has no more room") drawn_as(0.8, false, 0, 1, "the GPU had no more room")
-- With little memory, no better one, and what does not fit is left out.
GPU = 5000 used_memory = 4050 frames(1000) from = #lines menu("little memory") check(said("way 1 does not fit", from) and said("@way 3", from), "the player does not know that there is no memory") drawn_as(1, true, 2, 1, "way 3, with little memory")
used_memory = 1000 other_pace(4, "way 4, with memory again") other_pace(1, "way 1, with memory again") drawn_as(0.8, false, 0, 1, "way 1, with memory again") used_memory = 3990
frames(1000) menu("no memory for a better one") drawn_as(0.8, false, 0, 1, "no memory for a better one") used_memory = 1000
-- The scene is too much for the GPU: it draws less, until it can, and does not try the larger one again for a while.
GPU = 9500 frames(400) drawn_as(0.7, false, 0, 1, "too much for the GPU") check(said("down to a quality of 0.7"), "it does not say that it draws less")
GPU = 5000 frames(1500) menu("after it was too much") drawn_as(0.7, false, 0, 1, "it tries the larger one again too soon")
frames(5000) menu("long after it was too much") drawn_as(0.8, false, 0, 1, "it never tries the larger one again")
GPU = 11500 frames(400) drawn_as(0.6, false, 0, 1, "a little less") GPU = 15500 frames(600) drawn_as(0.5, false, 0, 1, "the least") frames(3000) drawn_as(0.5, false, 0, 1, "it goes on at the least") check(not slowed, "it gives up although it almost holds the pace")
GPU = 7000 frames(200)
-- For a moment, or by little, nothing happens.
CPU = 40000 frames(20) CPU = 5000 frames(400) CPU = 12500 frames(3000) check(not slowed and R.main.quality == 0.5, "80 pictures per second are better than 60") CPU = 5000
-- It is not the GPU, and it is a lot: 60 pictures per second.
from = #lines CPU = 14500 frames(1200) check(slowed and said("@slow", from) and not said("@way", from), "it does not go to 60 pictures per second") frames(100) drawn_as(0.8, false, 0, 1, "60 pictures per second")
frames(3000) check(slowed and R.show == vr.INSIDE and R.main.quality == 0.8, "it does not stay at 60") CPU = 5000
other_pace(1, "from 60 to way 1") next_way(2, "way 2 again") next_way(3, "way 3 again") check(said("way 2, quality 0.70: 89.9 frames per second", #lines - 20), "it does not say how it went")
head.inside = false wear() frames(20) on_the_screen("out, from way 3") head.inside = true wear() frames(30)
-- One of the two programs that make the picture big again is not in the game: the other one. None of them: only what is drawn at its full size.
local function again(what) -- the script gives up, and is loaded again
    fail = "set_Rotation" frames(700) fail = nil frames(2)
    check(sim.load_script(SCENE, "scene.lua"), "the script does not load again: %s", what) frames(240)
    check(R.show == vr.INSIDE, "it does not go in: %s", what)
end
sim.programs(false, true) again("only the plain one") drawn_as(0.7, false, 0, 1, "only the plain one", 1) next_way(2, "way 2, plain") next_way(3, "way 3, plain") drawn_as(1, true, 2, 1, "way 3, plain")
sim.programs(true, false) again("only the sharp one") drawn_as(0.7, false, 0, 1, "only the sharp one", 2) menu("a menu, sharp")
from = #lines sim.programs(false, false) again("none of them") frames(60) drawn_as(1, true, 2, 1, "none of them") check(said("@way 3", from), "the player does not know")
next_way(3, "way 3, the only one")
-- The headset only takes 120 Hz: 60 pictures per second from the start, and the last way has nothing to ask for.
sim.programs(true, true) every = 16683 again("at 120 Hz") drawn_as(0.7, false, 0, 1, "at 120 Hz") next_way(2, "way 2 at 120 Hz") next_way(3, "way 3 at 120 Hz") next_way(4, "way 4 at 120 Hz") check(not slowed, "it asks for what it has") next_way(1, "way 1 at 120 Hz")
CPU = 25000 frames(3000) check(not slowed and R.show == vr.INSIDE, "it asks for less than 60") CPU, every = 5000, 11122
-- The function of the scenes could not be taken over: only the game's own way.
no_scenes = true again("without the function of the scenes") drawn_as(1, true, 2, 1, "without the function of the scenes") no_scenes = false
-- As it is, with what the GPU needed on the console: it starts at the best quality there is, and stays. With more to draw it goes down, and
-- with little memory the game draws its own way.
SCENE, GPU = AS_IT_IS, 5600
again("as it is") drawn_as(0.9, false, 0, 1, "as it is") frames(3000) menu("as it is, later") drawn_as(0.9, false, 0, 1, "as it is, later")
GPU = 7500 frames(500) drawn_as(0.8, false, 0, 1, "as it is, with more to draw") GPU = 5600
used_memory = 4096 - 140 again("as it is, with little memory") drawn_as(1, true, 2, 1, "as it is, with little memory") used_memory = 1000

---------------------------------------------------------------- video memory: a block that is given back twice does not get to the game
local block = 0x23f07d3000
local h = 0x50c5d1f
for i = 0, 6 do h = ((h ~ (block >> (8 * i) & 255)) * 0x1000193) & 0xffffffff end
check(sim.give_back(block, h & 0x7ffff), "a block at its place") check(sim.give_back(block, ((h & 0x7ffff) + 7) & 0x7ffff), "a block after its place") check(sim.give_back(block, ((h & 0x7ffff) - 1) & 0x7ffff), "a block right before its place")
from = #lines frame() check(not said("twice", from), "it speaks of nothing")
check(not sim.give_back(block), "a block that is not there got to the game") frame() check(said("back twice, 1 so far: 0x23f07d3000, from", from), "it does not say that a block was given back twice")

return finish()
