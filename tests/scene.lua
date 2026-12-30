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
M["via.SceneManager"] = { get_MainView = function() return new("via.SceneView").at end }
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
M["via.Transform"] = { get_Joints = function(o) return list_of(o.joints) end }
M["via.Joint"] = {
    get_Valid = function(o) return o.go.valid end,
    get_Position = function(o) return o.base.pos + o.base.turn * o.pos end, get_Rotation = function(o) return o.base.turn * o.turn end,
    get_LocalPosition = function(o) return o.pos * 1 end, get_LocalRotation = function(o) return o.turn * 1 end,
    set_Position = function(o, v) o.pos = o.base.turn:inverse() * (v - o.base.pos) end, set_Rotation = function(o, v) o.turn = o.base.turn:inverse() * v end,
    set_LocalPosition = function(o, v) o.pos = v * 1 end, set_LocalRotation = function(o, v) o.turn = v * 1 end,
}
M["via.render.RenderOutput"] = { Cut = function(o) o.cuts = (o.cuts or 0) + 1 end }
local renderer = new("via.render.RenderConfig", { props = { RenderingMethod = 2, AntiAliasing = 1, SharpnessSetting = 0, LensDistortionSetting = 0, TransparentBufferQuality = 3, MotionBlurEnable = true, DepthOfFiledEnable = true, ChromaticAberration = false, FilmGrainEnable = true, LensFlareEnable = true } })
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
    local tone = add(go, "via.render.ToneMapping", { Vignetting = 0, EV = 0.5 })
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
    local g = add(go, "via.gui.GUI")
    if behaviour then add(go, behaviour) end
    local view = new("via.gui.View")
    g.view, g.name = view, name
    sim.poke(g.at, 0x10, go.at) sim.poke(g.at, 0x78, view.at) sim.poke4(g.at, 0x50, 1)
    sim.poke(g.at, 0x40, o and o.texture and 1 or 0)
    sim.poke4(view.at, 0x1d8, o and o.world and 1 or 0)
    sim.pokef(view.at, 0x1e0, 1920.0) sim.pokef(view.at, 0x1e4, 1080.0)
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
local function second() for _, g in ipairs(created) do if g.valid then return g end end end
local function frame() -- one of the game's
    local game_sees = camera_now(main_go)
    sim.fire("pre:BeginRendering")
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
    number = sim.next_frame()
    sim.fire("frame")
    if hooked then
        local p = sim.projection(part(main_go, "via.Camera").at)
        check(p[1] == 100 and p[6] == 105 and sim.mirror(part(main_go, "via.Camera").at)[9] == 324, "a projection changed outside of the drawing")
    end
    if sim.hooks(true, no_scenes) == 5 then hooked = true end
end
local function frames(k) for _ = 1, k do frame() end end
local function look_from(x, y, z, yaw, pitch)
    local b = main_go.transform.joints[1].base
    b.turn = Y(yaw) * X(pitch or 0)
    b.pos = V3(x, y, z) - b.turn * main_go.transform.joints[1].pos
end
local function play(on) flow.props.IsInGameNotPause = on end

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
local function drawn_as(quality, half, method, smooth, what, sharp)
    for k, e in pairs({ left = R.main, right = R.second }) do
        check(e and abs(e.quality - quality) < 1e-6 and e.half == half, "%s: %s at %s, half %s", what, k, tostring(e and e.quality), tostring(e and e.half))
    end
    check(R.method == method and R.smooth == smooth and R.sharp == (sharp or 0), "%s: method %s, anti-aliasing %s, sharpness %s", what, tostring(R.method), tostring(R.smooth), tostring(R.sharp))
end
drawn_as(0.8, false, 0, 1, "all the columns")
check(R.show == vr.INSIDE, "it does not show the inside: %s", tostring(R.show))
check(renderer.props.LensDistortionSetting == 2 and renderer.props.TransparentBufferQuality == 5 and renderer.props.MotionBlurEnable == false and renderer.props.FilmGrainEnable == false, "the settings of the game")
check(part(main_go, "via.render.MotionBlur").props.Enabled == false, "motion blur is on")
check(part(main_go, "via.render.ToneMapping").props.Vignetting == 2, "dark corners: %s", tostring(part(main_go, "via.render.ToneMapping").props.Vignetting))
check(part(created[1], "via.render.LDRPostProcess").props.ColorCorrect == part(main_go, "via.render.LDRPostProcess").props.ColorCorrect, "the eyes do not share their colours")
check(not part(created[1], "via.render.MotionBlur") and not part(created[1], "via.render.ExperimentalRayTrace"), "an effect that does not go with two eyes")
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
frame() drawn_as(0.8, false, 0, 1, "after the game changes it")
part(main_go, "via.render.ToneMapping").props.EV = 0.9
part(main_go, "via.render.MotionBlur").props.Enabled = true
frames(20)
check(R.second.film == true, "the other eye is not in a film") same(part(created[1], "via.render.ToneMapping").props.EV, 0.9, "the other eye's light")
check(part(main_go, "via.render.MotionBlur").props.Enabled == false, "the game turned motion blur on")

---------------------------------------------------------------- 6. a menu, and back
local function on_the_screen(what)
    local m = R.main
    check(m.region == "0 0 1 1" and m.id == 31 and m.manual == false, "%s: the game's picture is not whole: %s, output %s", what, m.region, tostring(m.id))
    check(m.quality == 0.75 and m.half == true and R.method == 2 and R.smooth == 1 and R.sharp == 0, "%s: its way of drawing: %s, half %s, method %s, anti-aliasing %s, sharpness %s", what, tostring(m.quality), tostring(m.half), tostring(R.method), tostring(R.smooth), tostring(R.sharp))
    check(m.fov == 50 and same_turn(m.turn, main_go.transform.joints[1].base.turn, what) == nil, "%s: its camera moved", what)
    check(not R.second or not R.second.draw and R.second.region == "0 0 0 0", "%s: the other eye still draws", what)
    check(part(main_go, "via.render.MotionBlur").props.Enabled == true and part(main_go, "via.render.DepthOfField").props.Enabled == false, "%s: effects", what)
    check(part(main_go, "via.render.ToneMapping").props.Vignetting == 0, "%s: dark corners", what)
end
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
    renderer.props.LensFlareEnable == true and renderer.props.ChromaticAberration == false, "the settings of the game did not come back")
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
    for _ = 1, 60 + 36 * blinks do
        frame()
        check(R.show == vr.INSIDE or R.show == vr.NOTHING, "%s: neither inside nor hidden: %s", what, tostring(R.show))
        if R.show == vr.INSIDE then seen = true elseif seen and last == vr.INSIDE then gone = gone + 1 end
        last = R.show
    end
    check(gone == blinks and last == vr.INSIDE, "%s: it went away %d times, not %d", what, gone, blinks)
    check(said("@way " .. blinks, from), "%s: the player does not know", what)
end
drawn_as(0.8, false, 0, 1, "way 1")
next_way(2, "way 2") drawn_as(1, true, 2, 1, "way 2") check(said("left 1920 x 2160, half of its columns in", #lines - 12), "the size of the half")
sim.programs(true, true) -- the game has needed its file by now
next_way(3, "way 3") drawn_as(0.8, false, 0, 0, "way 3") check(said("a sharp way true, a plain one true"), "it does not say how the picture is made big again")
next_way(4, "way 4") drawn_as(0.8, false, 0, 1, "way 4")
-- The head is still for the picture, although it moves.
local pos, turn, at = R.pos, R.turn, R.main.pos
head.pos, head.turn = head.pos + V3(0.1, 0, 0), Y(40) wear() frames(3)
same3(R.pos, pos.x, pos.y, pos.z, "the still head") same_turn(R.turn, turn, "the turn of the still head") same3(R.main.pos, at.x, at.y, at.z, "the left eye of the still head")
head.centre = head.centre + 1 wear() frames(2)
same3(R.pos, head.pos.x, head.pos.y, head.pos.z, "the still head, centred again") same_turn(R.turn, head.turn, "its turn, centred again")
-- A menu puts all of the game's back, and the same way goes on after it. In there, the button does nothing.
gui.props.IsGuiOpen = true frames(3) on_the_screen("a menu, from way 4")
head.change = head.change + 1 wear() frames(5)
gui.props.IsGuiOpen = false frames(40) drawn_as(0.8, false, 0, 1, "way 4 after a menu") check(R.show == vr.INSIDE, "it does not come back to way 4")
used_memory = 3900 -- with little memory, the largest is left out
next_way(1, "way 1 again, as 5 does not fit") check(said("way 5 does not fit"), "it does not say why")
used_memory = 4050 -- and with almost none, all but the game's own
gui.props.IsGuiOpen = true frames(3) from = #lines gui.props.IsGuiOpen = false frames(40) drawn_as(1, true, 2, 1, "almost no memory") check(said("@way 2", from), "the player does not know that there is no memory")
next_way(2, "way 2, the only one")
used_memory = 1000 next_way(3, "way 3, as there is memory again") next_way(4, "way 4, before way 5") next_way(5, "way 5, with memory") next_way(1, "way 1 with memory") next_way(2, "way 2 again") next_way(3, "way 3 again") next_way(4, "way 4 again")
next_way(5, "way 5") drawn_as(1, false, 0, 1, "way 5") check(said("left 1920 x 2160 in", #lines - 12), "the size of what is drawn")
-- The game is slow: it draws less, a little at a time, and stays there.
sim.pace(20000) frames(250) check(R.main.quality < 0.95 and R.main.quality == R.second.quality, "slow, and the quality is %s", tostring(R.main.quality))
frames(1500) drawn_as(0.6, false, 0, 1, "the least") sim.pace(16683) frames(300) drawn_as(0.6, false, 0, 1, "after it was slow")
next_way(1, "way 1 after it was slow") drawn_as(0.8, false, 0, 1, "way 1 after it was slow") check(said("way 5: 5", #lines - 40), "it does not say how it went")
sim.pace(33366) frames(50) sim.pace(16683) frames(400) drawn_as(0.8, false, 0, 1, "slow for only a moment")
head.inside = false wear() frames(20) on_the_screen("out, from way 1") head.inside = true wear() frames(30)
-- One of the two programs that make the picture big again is not in the game: the other one. None of them: only what is drawn at its full size.
local function again(what) -- the script gives up, and is loaded again
    fail = "set_Rotation" frames(700) fail = nil frames(2)
    check(sim.load_script(SCENE, "scene.lua"), "the script does not load again: %s", what) frames(180)
    check(R.show == vr.INSIDE, "it does not go in: %s", what)
end
sim.programs(false, true) again("only the plain one") drawn_as(0.8, false, 0, 1, "only the plain one", 1) next_way(2, "way 2, plain") drawn_as(1, true, 2, 1, "way 2, plain")
sim.programs(true, false) again("only the sharp one") drawn_as(0.8, false, 0, 1, "only the sharp one", 2)
gui.props.IsGuiOpen = true frames(3) on_the_screen("a menu, sharp") gui.props.IsGuiOpen = false frames(40)
from = #lines sim.programs(false, false) again("none of them") frames(60) drawn_as(1, true, 2, 1, "none of them") check(said("@way 2", from), "the player does not know")
next_way(5, "way 5 without them") sim.pace(20000) frames(400) drawn_as(1, false, 0, 1, "slow without them") sim.pace(16683) next_way(2, "way 2 without them")
-- The function of the scenes could not be taken over: only the game's own way.
no_scenes = true again("without the function of the scenes") drawn_as(1, true, 2, 1, "without the function of the scenes")

---------------------------------------------------------------- 11. what the script asked for exists in the game
for _, group in ipairs({ "methods not found", "types not found", "fields not found", "unimplemented API", "game calls", "game field reads", "unsupported ValueType fields", "avisos", "warnings", "errors in events", "could not create" }) do
    for k, times in pairs(sim.stats()[group] or {}) do check(k:find(":get_Enabled$"), "%s: %s (%d)", group, k, times) end -- not every component has that one
end
return bad
