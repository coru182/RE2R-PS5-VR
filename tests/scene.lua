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
    if all and (type(all[name]) == "number" or type(all[name]) == "userdata") then return all[name], true end
    return all and (all[name] and all[name].at or 0)
end
function set_field(a, name, b) O[a].fields = O[a].fields or {} O[a].fields[name] = O[b] end
function set_number(a, name, v) O[a].fields = O[a].fields or {} O[a].fields[name] = v end
-- The game calls one of its own functions, that the scripts hook. own: what it does -> a number. What it gives, after them.
local function call_hooked(type, name, o, own)
    local all, mine, args = debug.getregistry()["recore.hooks"] or {}, {}, { sdk.to_ptr(0x10), sdk.to_ptr(o.at) }
    for _, h in ipairs(all) do if h.method:get_name() == name and h.method:get_declaring_type():get_full_name() == type then mine[#mine + 1] = h end end
    check(#mine == 1, "%s.%s is hooked %d times", type, name, #mine)
    local before = debug.getregistry()["recore.storage"]
    debug.getregistry()["recore.storage"] = {}
    for _, h in ipairs(mine) do if h.pre then check(h.pre(args) == nil, "%s.%s is not called", type, name) end end
    local result = sdk.to_ptr(own() or 0)
    for _, h in ipairs(mine) do if h.post then result = h.post(result) or result end end
    debug.getregistry()["recore.storage"] = before
    return sdk.to_int64(result)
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
    destroy = function(_, go) local o = O[go:get_address()] check(o.valid, "destroyed twice") o.valid = false destroyed[#destroyed + 1] = o if o.name == "re2vr_menu" then for _, p in ipairs(pieces) do p.props.Visible = false end end end,
    set_DrawSelf = function(o, v) o.draw = v end,
}
local CHILD = { stiff = false }
local function above(o) -- what a joint hangs from
    local j = o.up
    if not j then return o.base or CHILD.now(o.go.transform) end
    local p, q = j.pos, j.turn
    while j.up do j = j.up p, q = j.pos + j.turn * p, j.turn * q end
    local b = j.base or CHILD.now(j.go.transform)
    return { pos = b.pos + b.turn * p, turn = b.turn * q }
end
-- An object can be a child of a joint: then it goes where that one goes, at any moment. t.on: the joint; t.off: how far from it and how turned.
-- stiff: it does not see that the joint itself has been moved, only what is above it.
function CHILD.on(t) local j = rawget(t, "on") return j and j.pos and rawget(t, "off") and j or nil end
function CHILD.where(j)
    local b, stiff = above(j), CHILD.stiff and j.game
    return b.pos + b.turn * (stiff and j.game[1] or j.pos), b.turn * (stiff and j.game[2] or j.turn)
end
function CHILD.now(t)
    local j, off = CHILD.on(t), rawget(t, "off")
    if not j then return t end
    local p, q = CHILD.where(j)
    return { pos = p + q * off[1], turn = (q * off[2]):normalized() }
end
CHILD.meta = {
    __index = function(t, k)
        if k ~= "pos" and k ~= "turn" then return nil end
        local j, off = CHILD.on(t), rawget(t, "off")
        if not j then return rawget(t, "alone")[k] end
        local p, q = CHILD.where(j)
        return k == "pos" and p + q * off[1] or k == "turn" and (q * off[2]):normalized() or nil
    end,
    __newindex = function(t, k, v)
        local j, off = CHILD.on(t), rawget(t, "off")
        if k ~= "pos" and k ~= "turn" then rawset(t, k, v) return end
        if not j then rawget(t, "alone")[k] = v return end
        local p, q = CHILD.where(j)
        if k == "pos" then off[1] = q:inverse() * (v - p) else off[2] = (q:inverse() * v):normalized() end
    end }
function CHILD.of(t, j) -- from now on
    t.on, t.alone, t.pos, t.turn = j, { pos = t.pos, turn = t.turn }, nil, nil
    return setmetatable(t, CHILD.meta)
end
M["via.Transform"] = { get_LocalPosition = function(o) return (CHILD.on(o) and o.off[1] or o.pos) * 1 end, get_LocalRotation = function(o) return (CHILD.on(o) and o.off[2] or o.turn or Y(0)) * 1 end,
    set_LocalPosition = function(o, v) if CHILD.on(o) then o.off[1] = v * 1 else o.pos = v * 1 end end, set_LocalRotation = function(o, v) if CHILD.on(o) then o.off[2] = v * 1 else o.turn = v * 1 end end,
    get_ParentJoint = function(o) return o.on and o.on.props.Name or "" end, get_Parent = function(o) return o.on and o.on.go.transform.at end,
    get_Rotation = function(o) return (o.turn or Y(0)) * 1 end, set_Position = function(o, v) o.pos = v * 1 end, set_Rotation = function(o, v) o.turn = v * 1 end, get_Joints = function(o) return list_of(o.joints) end, get_Position = function(o) return (o.pos or V3(0, 0, 0)) * 1 end, getJointByName = function(o, name) return o.named and o.named[name] and o.named[name].at end }
M["via.Joint"] = {
    get_Valid = function(o) return o.go.valid and not o.dead end,
    get_Position = function(o) local b = above(o) return b.pos + b.turn * o.pos end, get_Rotation = function(o) return above(o).turn * o.turn end, get_Parent = function(o) return o.up and o.up.at end,
    get_LocalPosition = function(o) return o.pos * 1 end, get_LocalRotation = function(o) return o.turn * 1 end,
    set_Position = function(o, v) local b = above(o) o.pos = b.turn:inverse() * (v - b.pos) end, set_Rotation = function(o, v) o.turn = above(o).turn:inverse() * v end,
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
M["via.gui.Text"] = { set_Color = function(o, v) o.color = v:get_field("rgba") end }
-- The menu of the mod: goes to an option by its name, inside of the groups that lead to it. press: a button, pressed and let go.
local function chosen(name) -- the only white one that says that
    for _, p in ipairs(pieces) do if p.type == "via.gui.Text" and p.props.Visible ~= false and p.i and p.props.Message == name and p.color == 0xFFFFFFFF then return true end end
end
local function to_option(press, ...)
    for i, name in ipairs({ ... }) do
        if i > 1 then press(0x4000) end
        local k = 0
        while not chosen(name) and k < 20 do press(0x40) k = k + 1 end
        check(k < 20, "the menu does not have %s", name)
    end
end
M["via.gui.PlayObject"] = { get_Next = function(o) return child(o.next_in, o.i + 1) end }
TONGUE = 1 -- the language of the game: English
M["via.gui.GUISystem"] = { get_MessageLanguage = function() return TONGUE end }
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
    if o and (o.dead or o.go and not o.go.valid) and name ~= "get_Valid" then error("used after it was destroyed: " .. type .. "." .. name) end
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
    if sim.hooks(true, no_scenes) == 10 then hooked = true end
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
local crisp = 0 -- how the picture is made big again: 2, the sharp way, once it is known that the game has it
local function drawn_as(quality, half, method, smooth, what, sharp)
    sharp = sharp or not half and crisp or 0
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

local running = {}
local function start_scripts(kept, spanish) -- the ones before, if there are, do nothing any more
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
    local make = new_menu
    new_menu = function(o) MENU = make(o) return MENU end
    for k, f in pairs(was) do re[k] = f end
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
    local function start() start_scripts(kept, spanish) end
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
    -- The weapons to choose from: in the middle of where the player looks, a bit after the head, level, and as big as always.
    do
        local weapons, HOW = interface("Gui_Weapons", "app.ropeway.gui.ShortcutBehavior"), "app.ropeway.gui.ShortcutBehavior"
        local function piece(x, y) return new("via.gui.Panel", { props = { GlobalPosition = V3(x, y, 0), ActualVisible = false } }) end
        local w = part(weapons.go, HOW)
        w.fields = { PanelMain = piece(0, 0), PanelMainSlotLeft = piece(860, 390), PanelMainSlotRight = piece(1060, 390), PanelMainSlotTop = piece(960, 290), PanelMainSlotBottom = piece(960, 490), PanelSub = piece(0, 0), PanelSubSlotLeft = piece(300, 700), PanelSubSlotRight = piece(500, 700),
            PanelSubSlotTop = piece(400, 600), PanelSubSlotBottom = piece(400, 800) }
        drawn_guis[#drawn_guis + 1] = weapons
        local function off(x, y) -- degrees from where the player looks to that pixel, and how far it is
            local d = pixel(R.guis.Gui_Weapons[7], x, y) - between()
            return math.deg(math.acos(math.min(1, d:dot(R.main.turn * V3(0, 0, -1)) / d:length()))), d:length()
        end
        local function middle(what, x, y, most) local a, far = off(x or 960, y or 386) check(a < (most or 0.2) and math.abs(far - 2) < 0.01, "%s: the weapons to choose from are %.1f degrees from where the player looks, at %.2f m", what, a, far) end
        frames(5) middle("at first")
        local function wide() return (pixel(R.guis.Gui_Weapons[7], 1010, 386) - pixel(R.guis.Gui_Weapons[7], 910, 386)):length() end
        local size = wide() same(size, 100 / 960 * 0.7646 * 1.6, "how big they are", 1e-3)
        head.turn = Y(65) * X(-30) wear() frames(1) local a = off(960, 386) check(a > 5 and a < 10.1, "the head turns: they are %.1f degrees behind", a) frames(10) local b = off(960, 386) check(b < 0.8 * a and b > 0.5, "they do not come little by little: %.1f degrees", b) frames(150) middle("after the head")
        head.turn = Y(65) * X(-30) * Quaternion.new(math.cos(0.2), 0, 0, math.sin(0.2)) wear() frames(150) middle("the head leans") local side = pixel(R.guis.Gui_Weapons[7], 1010, 386) - pixel(R.guis.Gui_Weapons[7], 910, 386)
        check(math.abs(side.y) / side:length() < 0.12, "they lean with the head: %.2f", side.y / side:length())
        head.turn = Y(20) * X(-89) wear() frames(150) middle("straight down") head.turn = Y(20) wear() frames(150)
        look_from(18.2, 2.7, 30.5, -90, 15) frames(1) middle("turned with the stick") look_from(20.5, 2.7, 31.8, 0, -10) frames(1) middle("and back")
        part(main_go, "via.Camera").props.FOV = 30.0 frames(3) same(wide(), size, "how big they are when the character aims", 1e-3) part(main_go, "via.Camera").props.FOV = 50.0
        -- Where they are in their own picture is seen once they are; the one that is chosen can move a bit.
        local from, main = #lines, w.fields
        main.PanelMain.props.ActualVisible = true frames(12) middle("seen, with nothing new") check(not said("the middle of the weapons", from), "it says something new")
        for _, k in ipairs({ "Left", "Right", "Top", "Bottom" }) do local p = main["PanelMainSlot" .. k].props p.GlobalPosition = p.GlobalPosition + V3(200, 100, 0) end frames(12) middle("somewhere else in the picture", 1160, 490) check(said("the middle of the weapons to choose from is at 1160 490", from), "it does not say where")
        main.PanelMainSlotTop.props.GlobalPosition = V3(1160, 380, 0) frames(12) middle("the chosen one moves", 1160, 490) main.PanelMain.props.ActualVisible, main.PanelSub.props.ActualVisible = false, true frames(12) middle("the other four", 400, 700)
        main.PanelSubSlotLeft.props.GlobalPosition = V3(500, 700, 0) frames(12) middle("all in one place", 400, 700)
        fail = "get_ActualVisible" from = #lines frames(12) fail = nil check(said("ERROR the weapons to choose from", from) and R.show == vr.INSIDE, "it cannot fail") frames(3) middle("after a failure", 400, 700)
        cam_system.props.BusyCameraType = KIND.ACTION look_from(23, 2, 30, 90) frames(150) middle("seen from outside", 400, 700) cam_system.props.BusyCameraType = KIND.PLAYER look_from(20.5, 2.7, 31.8, 0, -10) frames(30)
        table.remove(drawn_guis) weapons.go.valid = false main.PanelSubSlotLeft.props.GlobalPosition = V3(300, 700, 0) from = #lines
        for _, k in ipairs({ "Left", "Right", "Top", "Bottom" }) do local p = main["PanelSubSlot" .. k].props p.GlobalPosition = p.GlobalPosition + V3(100, 50, 0) end frames(12) check(R.show == vr.INSIDE and not said("the middle of the weapons", from), "without them, it does not go on, or it goes on asking") at_eyes(20, 2.67, 29.88, Y(0), "without the weapons to choose from", 1e-3)
    end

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
    local function helps(what, ends) for i, last in ipairs(ends) do check(reads(last), "%s, the help of option %d is not whole: %s", what, i, last) pad(D) end end -- from the first one, and to it again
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
    local function to(...) to_option(pad, ...) end
    helps("English", { "get free.", "of you.", "the front.", "crosshair.", "walk to.", "vibrate.", "your hands.", "its grip.", "in it.", "the report.", "for it.", "messages." }) check(reads("<  First person  >"), "the last option is not the last")
    to("View") check(reads(">", 6), "what opens is not marked") pad(CROSS) helps("English, the view", { "character.", "clothes.", "edges.", "outlines.", "bigger.", "of the gun." }) check(chosen("Eye height") and reads("O: back", 1) and not reads("Camera"), "the view") pad(CIRCLE) check(open() and chosen("View") and reads("O: close", 1), "it does not go back from the view")
    pad(D) pad(RI) helps("English, moving", { "stomach.", "takes you." }) pad(CIRCLE) pad(D) pad(CROSS) helps("English, the hands", { "point it.", "to the gun.", "take it out.", "it does.", "feel it.", "the barrel.", "hands do." }) pad(CIRCLE) check(chosen("Hands and guns"), "nor from the hands") to("Camera")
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
    check(reads("you get free"), "the first help is not whole") to("View", "Eye height") check(reads("<  +0 cm  >") and reads("higher or lower") and not reads("you get free") and reads("O: back", 1), "the height of the eyes") pad(RI) check(reads("<  +2 cm  >"), "2 cm") pad(RI, 0, 0, 90) check(reads("<  +18 cm  >") or reads("<  +20 cm  >") or reads("<  +16 cm  >"), "it does not go on while it is held") pad(RI, 0, 0, 200) check(reads("<  +30 cm  >"), "there is no end")
    frames(3) at_eyes(20, 2.97, 29.88, Y(0), "30 cm higher", 1e-3) for _ = 1, 15 do pad(L) end check(reads("<  +0 cm  >"), "back to 0")
    pad(D) pad(L) pad(L) check(reads("-4 cm"), "4 cm back") frames(3) at_eyes(20, 2.67, 29.92, Y(0), "4 cm back", 1e-3) pad(RI) pad(RI)
    pad(CIRCLE)
    -- The hands, the angle of what they hold, and where the stick goes: tests of the other part.
    to("Hands and guns", "Hands") check(reads("<  Yours  >") and reads("Sense controllers"), "the hands") to("Gun angle") check(reads("<  +0 degrees  >"), "the angle of the gun") to("Aim") check(reads("<  Raising the gun  >"), "how the player aims")
    to("Flashlight") check(reads("<  As the character does  >") and reads("little finger"), "how the flashlight is held") to("Reload") check(reads("<  By hand or with Circle  >") and reads("How to reload"), "how a gun is loaded") to("Put the gun away") check(reads("<  At the hip or shoulder  >"), "where a gun is put away") to("Vibration") check(reads("<  Normal  >"), "how much they vibrate") pad(CIRCLE)
    to("Movement", "Walk towards") check(reads("<  Where you look  >"), "where the player walks to") to("Turning") check(reads("<  Smooth  >"), "how the player turns") pad(CIRCLE)
    -- How much is blended.
    to("View", "Smoothing") check(reads("<  Normal  >"), "smoothing") pad(RI) frames(20) check(reads("<  Little  >"), "a little") tone_is(1, 4, 0.2, "a little") drawn_as(0.7, false, 0, 1, "a little")
    pad(RI) frames(20) check(reads("<  None  >"), "none") drawn_as(0.7, false, 0, 0, "none") pad(RI) frames(20) tone_is(1, 10, 0.333, "normal again") drawn_as(0.7, false, 0, 1, "normal again")
    sim.programs(true, true) frames(3) crisp = 2 drawn_as(0.7, false, 0, 1, "sharper than the game") check(said("the game itself takes the plain one"), "which way the game takes")
    to("Sharpness") pad(RI) check(reads("<  As in the game  >"), "as in the game") crisp = 0 frames(3) drawn_as(0.7, false, 0, 1, "as sharp as in the game") pad(RI) check(reads("<  Sharper  >"), "sharper") crisp = 2 frames(3) drawn_as(0.7, false, 0, 1, "sharper again")
    from = #lines to("Sharper where you look") check(reads("<  No  >"), "sharper where they look, without being asked to") pad(L) check(reads("<  With a lens, to try it  >") and said("the player chooses: gaze 3", from), "the lens") pad(L) check(reads("<  Yes, more  >"), "more") pad(L) check(reads("<  Yes  >"), "yes")
    local follow, asked_for = vr.follow vr.follow = function(k) asked_for = k return follow(k) end frames(200) check(asked_for == 1, "it does not follow the eyes: %s", tostring(asked_for)) pad(L) check(reads("<  No  >") and asked_for == 0, "it goes on following them") vr.follow = follow
    to("Sharpness") pad(RI) to("Sharper where you look") pad(RI) crisp = 2 frames(3) drawn_as(0.7, false, 0, 1, "sharper where they look, and the rest as in the game") pad(L) crisp = 0 frames(3) drawn_as(0.7, false, 0, 1, "nor there") to("Sharpness") pad(RI) crisp = 2 frames(3)
    -- The big screen: the menu stays, flat.
    pad(CIRCLE) to("Picture") check(reads("<  Inside the game  >"), "the picture") pad(RI) check(select(2, sim.pad()) == false and reads("<  Big screen  >"), "it does not ask for the big screen") head.inside = false wear() frames(10)
    on_the_screen("the big screen, from the menu") check(open() and R.guis.menu[2] == 31 and R.guis.menu[3] == 0, "the menu is not flat") pad(L) check(select(2, sim.pad()) == true, "nor for the inside") head.inside = true wear() frames(30) check(R.show == vr.INSIDE and open(), "it does not come back")
    -- Centred, and closed: the game does not hear the button that closes it.
    to("Centre the view") local before = sim.pad(CROSS) frames(2) check(sim.pad(CROSS) == before + 1 and not open() and deaf(), "it is not centred, or the game hears the button that does it") frames(5) check(deaf(), "the game hears the held button") sim.pad(0) frames(2) check(not deaf(), "the game does not hear the controller again")
    head.pos, head.turn = V3(0.5, 1.2, 0.3) + right * 0.1, Y(50) wear() tap() check(open() and reads("<  First person  >"), "it does not open again") board_at("opened again, somewhere else") head.pos, head.turn = V3(0.5, 1.2, 0.3), Y(20) wear() pad(U) check(chosen("Language / Idioma"), "up from the first one goes to the last one") to("Sense buttons")
    pad(CROSS) check(reads("Shoot: the character aims by itself") and reads("R3, a tap") and not reads("Camera") and not reads("Centre the view") and reads("O: back", 1) and deaf(), "what each button does") pad(D) pad(U) check(reads("R3, a tap"), "it does not stay on the page") board_at("the page, in the same place")
    pad(CIRCLE) check(open() and reads("Camera") and chosen("Sense buttons") and not reads("R3, a tap"), "the circle does not go back to the list") pad(RI) check(reads("R3, a tap"), "the page, to the right") pad(CROSS) check(open() and not reads("R3, a tap"), "back with the cross")
    pad(RI) tap() check(not open(), "both sticks do not close it with the page open") tap() check(open() and reads("Camera") and not reads("R3, a tap"), "it opens in the page") pad(U) check(reads("of the messages"), "the last one") pad(U) pad(U) pad(U) check(reads("knives, grenades"), "the item box is not there") pad(U) pad(CROSS) check(reads("the magazine falls") and reads("How to reload") and not reads("Camera"), "how each gun is loaded") pad(L) pad(CIRCLE) check(not open(), "the circle does not close it")
    -- Closed inside of a group, it opens again from the start.
    tap() to("View", "Crosshair") tap() check(not open(), "both sticks do not close it inside of a group") tap() check(open() and chosen("Camera") and reads("O: close", 1), "it does not open from the start") pad(CIRCLE)
    tap() check(open(), "it does not open a third time") tap() check(not open(), "both sticks do not close it")
    -- Turning at once: each push of the right stick, whoever's it is, is one turn, and then it has to come back. With R3 it is for the weapons.
    do
        local turned, SNAP = {}, 256
        M["app.ropeway.camera.CameraSystem"].addAnglePlayerCamera = function(o, yaw, pitch) turned[#turned + 1] = { yaw, pitch } end
        local function stick(x, b, k) sim.pad(b or 0, 0, 0, false, false, x) frames(k or 3) end
        stick(1) check(#turned == 0 and sim.doing() & SNAP == 0, "little by little, it turns at once") tap() to("Movement", "Turning") pad(RI) check(reads("<  30 degrees at once  >"), "it is not chosen") stick(1) check(#turned == 0, "in the menu, it turns") tap() frames(5)
        local cuts = main_go and part(main_go, "via.render.RenderOutput").cuts or 0
        check(sim.doing() & SNAP == SNAP, "the game turns too: %d", sim.doing()) stick(0) stick(0.5) check(#turned == 0, "a light push turns") stick(1) stick(0.9) stick(0.5) stick(1) check(#turned == 1, "one push turns %d times", #turned) same(turned[1][1], -math.rad(30), "to the right", 1e-6) same(turned[1][2], 0, "it goes up")
        check(part(main_go, "via.render.RenderOutput").cuts > cuts, "the picture before stays in the new one") stick(0) stick(-1) stick(0) check(#turned == 2, "to the left") same(turned[2][1], math.rad(30), "to the left", 1e-6)
        stick(1, 4) stick(1) stick(0) check(#turned == 2, "with R3, it turns") gui.props.IsGuiOpen = true stick(1) check(#turned == 2 and sim.doing() & SNAP == 0, "in a menu of the game, it turns") gui.props.IsGuiOpen = false frames(40) stick(1) check(#turned == 2, "held since the menu, it turns") stick(0)
        head.inside = false wear() frames(10) stick(0) stick(1) check(R.show ~= vr.INSIDE and #turned == 2 and sim.doing() & SNAP == 0, "on the big screen, it turns") head.inside = true wear() frames(30) stick(0)
        tap() to("Movement", "Turning") pad(RI) tap() stick(1) stick(0) check(#turned == 3, "at 45 degrees") same(turned[3][1], -math.rad(45), "45 degrees", 1e-6)
        fail = "addAnglePlayerCamera" from = #lines stick(1) stick(0) fail = nil check(said("ERROR turn", from) and R.show == vr.INSIDE and not deaf(), "it cannot fail") tap() to("Movement", "Turning") pad(RI) check(reads("<  Smooth  >"), "it is not as it was") tap() stick(1) stick(0) check(#turned == 3, "little by little again")
    end
    -- The crosshair.
    do
        frames(3) check(R.guis.Gui_Reticle[1] > 0, "there is no crosshair") tap() to("View", "Crosshair") pad(RI) tap() frames(3) check(R.guis.Gui_Reticle[1] == 0, "the crosshair is seen: %d", R.guis.Gui_Reticle[1]) tap() to("View", "Crosshair") pad(RI) tap() frames(3) check(R.guis.Gui_Reticle[1] > 0, "the crosshair does not come back")
    end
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
    -- The item box gets things to try: in its empty places, and only what is not in it, nor with the player.
    in_scene.GUI_RemainingBullet = donor.go sim.fire("reset") start() frames(200)
    local function id(t, name) return sdk.find_type_definition("app.ropeway." .. t):get_field(name):get_data(nil) end
    local GUN, THING, IN_BOX = "EquipmentDefine.WeaponType", "gamemastering.Item.ID", "app.ropeway.gamemastering.InventoryManager.ItemData"
    local function list(of, t)
        local kind = "System.Collections.Generic.List`1<app.ropeway." .. of .. ">"
        M[kind] = { get_Count = function(o) return #o.list end, get_Item = function(o, i) return o.list[i + 1].at or o.list[i + 1].id end }
        return new(kind, { list = t })
    end
    local places = {}
    for i = 1, 60 do places[i] = new(IN_BOX, { gun = -1, item = 0, n = 0 }) end
    M[IN_BOX] = { isBlank = function(o) return o.gun == -1 and o.item == 0 end, get_ItemId = function(o) return o.item end, get_WeaponId = function(o) return o.gun end, get_Count = function(o) return o.n end, getName = function(o) return o.item == 0 and "a gun" or "a thing" end,
        setWeapon = function(o, w, parts, n, bullet, more) check(parts == 0 and more == nil, "a gun with something of its own") o.gun, o.item, o.n, o.bullet = w, 0, n, bullet end, setItem = function(o, i, n) o.gun, o.item, o.n = -1, i, n end }
    local save = new("app.ropeway.gimmick.action.GimmickItemLockerControl.ItemLockerSaveData")
    local inside = list("gamemastering.InventoryManager.ItemData", places)
    M["app.ropeway.gimmick.action.GimmickItemLockerControl.ItemLockerSaveData"] = { get_Items = function() return inside.at end }
    local bullets_of = { [id(GUN, "WP0000")] = { "sm70_100" }, [id(GUN, "WP0100")] = { "sm70_107" }, [id(GUN, "WP1000")] = { "sm70_101" }, [id(GUN, "WP3000")] = { "sm70_103" }, [id(GUN, "WP4200")] = { "sm70_110" } }
    M["app.ropeway.gamemastering.ItemManager"] = { getItemMultipleUseMax = function(_, i) return i == id(THING, "sm70_100") and 60 or i == id(THING, "sm70_000") and 1 or 20 end,
        getMainWeaponBulletIDList = function(_, w) local t = {} for k, name in ipairs(bullets_of[w] or {}) do t[k] = { id = id(THING, name) } end return list(THING, t).at end }
    M["app.ropeway.EquipmentManager"] = { getMainWeaponMaximumNumber = function(_, w) return w == id(GUN, "WP4500") and 1500 or w == id(GUN, "WP6200") and 0 or 8 end }
    singles["app.ropeway.gamemastering.ItemManager"], singles["app.ropeway.EquipmentManager"] = new("app.ropeway.gamemastering.ItemManager"), new("app.ropeway.EquipmentManager")
    local prizes = {}
    for i, name in ipairs({ "WP2200", "WP7000" }) do prizes[i] = new("app.ropeway.gamemastering.AddItemData.ItemData", { fields = { type = id(GUN, name) } }) end
    local locker = new("app.ropeway.gamemastering.ItemLockerManager", { fields = { gameSaveData = new("app.ropeway.gamemastering.ItemLockerManager.GameSaveData", { fields = { SaveData = save } }),
        AddItemData_Omake = new("app.ropeway.gamemastering.AddItemData", { fields = { Items = new("System.Array", { list = prizes }) } }) } })
    M["app.ropeway.gamemastering.ItemLockerManager"] = { AddWeaponToStrage = function(o, x) -- in the first empty place, a new one
        for i, e in ipairs(places) do if e.gun == -1 and e.item == 0 then places[i] = new(IN_BOX, { gun = O[x:get_address()].fields.type, item = 0, n = -1, prize = true }) return end end end }
    local has = { [id(GUN, "WP3000")] = true } -- in the bag
    add(hero, "app.ropeway.survivor.Inventory") M["app.ropeway.survivor.Inventory"] = { getSlots = function(_, w) return list("inventory.Slot", has[w] and { new("app.ropeway.inventory.Slot") } or {}).at end }
    local who = add(hero, "app.ropeway.survivor.SurvivorCondition", { SurvivorType = id("SurvivorDefine.SurvivorType", "PL0000") })
    places[1].gun, places[1].n, places[3].item, places[3].n = id(GUN, "WP1000"), 2, id(THING, "sm70_100"), 7
    local function fill() from = #lines tap() check(open(), "the menu does not open to fill the box") to("Fill the item box") pad(CROSS) frames(3) check(not open() and not deaf(), "the menu stays after the box is filled") end
    local function in_box() -- how many places each thing has
        local t, k = {}, 0
        for _, e in ipairs(places) do
            if e.gun ~= -1 or e.item ~= 0 then k = k + 1 end
            for name in pairs({ WP0100 = 1, WP1000 = 1, WP3000 = 1, WP4200 = 1, WP4500 = 1, WP6200 = 1, WP6300 = 1, WP2200 = 1, WP7000 = 1, WP2000 = 1, WP0000 = 1 }) do if e.gun == id(GUN, name) then t[name] = (t[name] or 0) + 1 t[name .. "n"], t[name .. "b"] = e.n, e.bullet end end
            for name in pairs({ sm70_000 = 1, sm70_009 = 1, sm70_100 = 1, sm70_101 = 1, sm70_103 = 1, sm70_107 = 1, sm70_110 = 1 }) do if e.gun == -1 and e.item == id(THING, name) then t[name] = (t[name] or 0) + 1 t[name .. "n"] = e.n end end
        end
        return t, k
    end
    fill() check(said("@nobox", from), "without a box, it says that it is full") singles["app.ropeway.gamemastering.ItemLockerManager"] = locker
    fill() check(said("@box", from) and said("the item box has 28 more things, and room for 60", from), "the box is not filled")
    local t, all = in_box()
    for name, k in pairs({ WP0100 = 1, WP1000 = 1, WP3000 = 0, WP4200 = 1, WP4500 = 3, WP6200 = 3, WP6300 = 3, WP2200 = 1, WP7000 = 1, WP2000 = 0, WP0000 = 0, sm70_000 = 3, sm70_009 = 3, sm70_100 = 2, sm70_101 = 2, sm70_103 = 2, sm70_107 = 2, sm70_110 = 2 }) do check((t[name] or 0) == k, "in the box, %d of %s, not %d", t[name] or 0, name, k) end
    check(all == 30 and places[1].n == 2 and places[3].n == 7 and t.WP0100n == 8 and t.WP0100b == id(THING, "sm70_107") and t.WP4500n == 1500 and t.WP4500b == 0 and t.WP6200n == 1 and t.WP2200n == -1 and t.sm70_100n == 60 and t.sm70_000n == 1, "what is in the box: %d places", all)
    fill() check(said("@box", from) and said("has 0 more things", from) and select(2, in_box()) == 30, "it fills the box twice")
    who.props.SurvivorType = id("SurvivorDefine.SurvivorType", "PL2000") for i = 1, 60 do places[i].gun, places[i].item = -1, 0 end for i = 5, 60 do places[i].item = 1000 end
    fill() t, all = in_box() check(said("@box", from) and all == 60 and t.sm70_000 == 3 and t.sm70_009 == 1 and not t.WP4500, "for somebody else, in the places that are left")
    who.props.SurvivorType, places[2].item = id("SurvivorDefine.SurvivorType", "PL0000"), 0 fail = "getMainWeaponBulletIDList" fill() fail = nil check(said("ERROR item box", from) and said("@nobox", from) and R.show == vr.INSIDE, "a failure with the box")
    -- Everything that it says fits, also in the other language.
    local function all_fit(what)
        local function fits(a, b, px, room) local w = MENU.wide(a, px) + MENU.wide(b, px) check(w <= room, "%s: %s %s: %.0f, and there is room for %.0f", what, a, b, w, room) end
        local function look(list)
            for _, e in ipairs(list) do
                fits(e[1], e.get and "" or ">", 32, MENU.room - 24) check(#MENU.lines(e.help or "", 26, MENU.room) <= 2, "%s: the help of %s does not fit", what, e[1])
                for _, v in ipairs(e.values or {}) do fits(e[1], "<  " .. v[2] .. "  >", 32, MENU.room - 24) end
                if e.low then fits(e[1], "<  " .. e.low .. e.unit .. "  >", 32, MENU.room - 24) end
                for _, row in ipairs(e.page or {}) do fits(row[1], row[2], 28, MENU.room - 24) end
                if e.group or e.page then local w = MENU.wide(e[1], 46) + MENU.wide(vr.VERSION, 24) check(w < MENU.room - 40, "%s: over %s there is no room for the version", what, e[1]) end
                if e.group then look(e.group) end
            end
        end
        look(MENU.options)
    end
    all_fit("English")
    -- Something is wrong: the report says how everything is, and the player where the report is.
    from = #lines tap() to("Something is wrong?", "Mark this moment") pad(CROSS) frames(3) check(not open() and said("MARKED BY THE PLAYER, 1: inside the game, playing", from) and said("@marked", from) and said("@keep", from) and said("video memory", from) and not said("ERROR", from), "a moment is not marked")
    from = #lines tap() to("Something is wrong?", "Send the report") pad(CROSS) check(reads("Copy /data/re2vr/re2vr.txt") and reads("RE2R-PS5-VR"), "how the report is sent") pad(CIRCLE) pad(CIRCLE) pad(CIRCLE)
    -- The language: at once, and the menu is there again.
    from = #lines tap() to("Language / Idioma") check(reads("<  English  >"), "the language of the game") pad(RI) frames(60)
    check(open() and reads("Opciones de VR") and reads("Cámara") and not reads("Camera") and said("the player chooses: spanish true", from) and said("the menu opens", from), "the other language") to("Language / Idioma") check(reads("<  Español  >"), "the language is not marked") all_fit("Spanish") pad(CIRCLE) check(not open(), "it does not close in the other language")
    in_scene.GUI_RemainingBullet, find_board().valid = nil, false
    -- Another time: as the player left it, in the player's language.
    from = #lines tap() frames(200) local number
    for i = from + 1, #lines do number = tonumber(lines[i]:match("@keep (%d+)")) or number end
    in_scene.GUI_RemainingBullet = donor.go
    sim.fire("reset") kept = number start() frames(100) same3(between(), 20.5, 2.7, 31.8, "in third person from the start") check(said("chosen another time: third person, eyes +0 and +0 cm, blend 1", from), "what was chosen before: %s", tostring(number))
    tap() check(open() and reads("Opciones de VR") and reads(vr.VERSION) and vr.VERSION:match("^%d+%.%d+%.%d+[%w-]* build %d+$") and reads("<  Tercera persona  >") and reads("O: cerrar"), "the menu in Spanish") helps("Spanish", { "soltás.", "tuyo.", "frente.", "la mira.", "caminás.", "vibran.", "manos.", "su grip.", "ahí.", "el informe.", "pedís.", "avisos." }) check(reads("<  Tercera persona  >"), "the last option in Spanish is not the last")
    to("Vista") pad(CROSS) helps("Spanish, the view", { "personaje.", "dentro.", "serruchados.", "marcados.", "más grande.", "del arma." }) check(reads("O: volver", 1), "back, in Spanish") pad(CIRCLE) to("Movimiento") pad(CROSS) helps("Spanish, moving", { "menos.", "adelante." }) pad(CIRCLE)
    to("Manos y armas") pad(CROSS) helps("Spanish, the hands", { "apuntás.", "hasta el arma.", "la sacás.", "despacio.", "sentís.", "el caño.", "tus manos." }) pad(CIRCLE) to("Cómo recargar") pad(CROSS) check(reads("cae el cargador"), "how each gun is loaded, in Spanish") pad(CIRCLE)
    from = #lines to("Cámara") pad(L) to("Vista", "Altura de los ojos") pad(RI) to("Ojos hacia adelante") pad(L) pad(L) to("Suavizado") pad(RI) frames(20) to("Nitidez") pad(RI) check(reads("<  Como en el juego  >"), "the sharpness in Spanish") to("Mira") pad(RI) check(reads("<  No se ve  >"), "the crosshair in Spanish") pad(CIRCLE)
    to("Movimiento", "Girar") pad(L) check(reads("<  45 grados de golpe  >"), "turning in Spanish") to("Caminar hacia") pad(RI) pad(CIRCLE)
    to("Manos y armas", "Manos") pad(RI) check(reads("<  Las del juego  >"), "the hands in Spanish") to("Ángulo del arma") pad(L) pad(L) pad(L) check(reads("<  -15 grados  >"), "the angle in Spanish") to("Apuntar") pad(RI) check(reads("<  Con el botón  >"), "aiming in Spanish")
    to("Linterna") pad(RI) check(reads("<  Con tu mano  >"), "the flashlight in Spanish") to("Recarga") pad(L) check(reads("<  Solo con Círculo  >"), "loading in Spanish") to("Guardar el arma") pad(RI) check(reads("<  No  >"), "the guns are put away, in Spanish") to("Vibración") pad(RI) check(reads("<  Suave  >"), "how much they vibrate, in Spanish") pad(CIRCLE)
    to("Mensajes de debug") check(reads("<  Sí  >"), "it does not say how it goes") pad(RI) check(reads("<  No  >") and said("the player chooses: messages false", from), "only what fails, in Spanish") frames(20)
    for i = from + 1, #lines do number = tonumber(lines[i]:match("@keep (%d+)")) or number end
    sim.fire("reset") kept, from = number, #lines start() frames(100) check(said("chosen another time: first person, eyes +2 and -4 cm, blend 2, hands of the game at -15 degrees, aims with a button, walks to the front, flashlight along the hand, loads by the button, turns 45 degrees at once, crosshair off, vibration 1, as sharp as in the game, guns are not put away on the body, messages only of what fails", from), "what was chosen before, again: %s", tostring(number)) at_eyes(20, 2.69, 29.92, Y(0), "as it was chosen before", 1e-3) tone_is(1, 4, 0.2, "as it was chosen before")
    for _, wrong in ipairs({ 2, 1, 0xFFFFFFFF, 1 | 1 << 2 | 127 << 4 | 64 << 11, 1 | 1 << 2 | 64 << 4 | 64 << 11 | 7 << 20, 1 | 1 << 2 | 64 << 4 | 64 << 11 | 3 << 36, 1 | 1 << 2 | 64 << 4 | 64 << 11 | 1 << 50, 1 | 1 << 2 | 64 << 4 | 64 << 11 | 3 << 30, 1 | 1 << 2 | 64 << 4 | 64 << 11 | 3 << 33 }) do sim.fire("reset") kept, from = wrong, #lines start() frames(100) check(not said("chosen another time", from), "it believes %d", wrong) at_eyes(20, 2.67, 29.88, Y(0), "with something else written down", 1e-3) end
    for number, how in pairs({ [1 | 1 << 2 | 64 << 4 | 64 << 11] = "the parts, turns little by little, crosshair on, vibration 2, sharper than the game, guns are put away on the body", [1 | 1 << 2 | 64 << 4 | 64 << 11 | 3 << 26] = "the manual, turns little by little", [1 | 1 << 2 | 64 << 4 | 64 << 11 | 2 << 36 | 1 << 38] = "the parts, turns little by little, crosshair on, vibration 2, sharper than the game, guns are not put away on the body", [1 | 1 << 2 | 64 << 4 | 64 << 11 | 1 << 26] = "the button, turns little by little", [1 | 1 << 2 | 64 << 4 | 64 << 11 | 1 << 27 | 1 << 30] = "the belt, turns 30 degrees at once" }) do
        sim.fire("reset") kept, from = number, #lines start() frames(100) check(said("loads by " .. how, from), "what was written down: %d is not %s", number, how)
    end
    -- The language, before the player says: the one of the game, or the one that the versions before had.
    for _, t in ipairs({ { 0, false, 1, "Camera", 1 }, { 0, false, 5, "Cámara", 2 }, { 0, false, 2, "Camera", 1 }, { 1 | 1 << 2 | 64 << 4 | 64 << 11, true, 1, "Cámara", 2 }, { 1 | 1 << 2 | 64 << 4 | 64 << 11 | 1 << 36, false, 5, "Camera", 1 }, { 1 | 1 << 2 | 64 << 4 | 64 << 11 | 2 << 36, true, 1, "Cámara", 2 } }) do
        sim.fire("reset") kept, spanish, TONGUE, from = t[1], t[2], t[3], #lines start() frames(100) tap() local k = t[1] >> 36
        for i = from + 1, #lines do local v = tonumber(lines[i]:match("@keep (%d+)")) k = v and v >> 36 or k end
        check(open() and reads(t[4]) and k == t[5], "with %d, %s and the game in %d, the menu is not in the right language: %d", t[1], tostring(t[2]), t[3], k) pad(CIRCLE)
    end
    TONGUE, spanish = 1, false
    -- The mod goes away: everything as it was.
    sim.fire("reset") headless(false, "the mod is gone") on_the_screen_now = nil
    for _, g in ipairs(created) do check(not g.valid or g.name ~= "re2vr_right_eye" and g.name ~= "re2vr_menu", "%s stays", g.name) end
    check(renderer.props.SSRSetting == 1 and not deaf(), "something stays when the mod goes away")
end
---------------------------------------------------------------- one more: the player's hands
local function sums() -- the ones of core/bones.c, with whatever numbers
    local seed = 7
    local function some() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 1073741824 - 1 end
    local function vector() local v repeat v = V3(some(), some(), some()) until v:length() > 0.1 return v end
    local function turn() local q repeat q = Quaternion.new(some(), some(), some(), some()) until q:dot(q) > 0.05 return q:normalized() end
    local worst = { front = 0, up = 0, hand = 0, between = 0, roll = 0, upper = 0, fore = 0, wrist = 0, side = 0, hinge = 0 }
    local function off(k, d) worst[k] = math.max(worst[k], d == d and math.abs(d) or 1e9) end
    for i = 1, 1500 do
        local f, u = vector():normalized(), vector()
        if i % 50 == 0 then f = V3(0, i % 100 == 0 and 1 or -1, 0) u = V3(0, 1, 0) end -- straight up or down: any top will do
        local q = vr.facing(f * 3, u)
        local z, y, x = q * V3(0, 0, 1), q * V3(0, 1, 0), q * V3(1, 0, 0)
        off("front", (z - f):length()) off("hand", (y:cross(z) - x):length())
        local rest = u - f * u:dot(f)
        if rest:length() > 0.05 then off("up", (y - rest:normalized()):length()) end
        local b = i % 60 == 0 and f * -1 or vector():normalized()
        off("between", (vr.between(f, b) * f - b):length())
        local a = some() * 3
        off("roll", vr.roll(q, Quaternion.new(math.cos(a / 2), b.x * math.sin(a / 2), b.y * math.sin(a / 2), b.z * math.sin(a / 2)) * q, b) - a)
        -- An arm: any place, any bend, and joints with axes of their own.
        local s, sq, eq = vector() * 5, turn(), turn()
        local e = s + vector():normalized() * 0.3
        local w = e + vector():normalized() * 0.25
        local n = (e - s):cross(w - e)
        if n:length() > 0.01 then
            local hinge = sq:inverse() * n:normalized()
            local where, d = vector():normalized(), 0.01 + 0.4 * (some() + 1) -- from too near to too far for it
            local to, pole = s + where * d, vector()
            local nsq, neq, nw = vr.bend(s, sq, e, eq, w, to, pole, hinge)
            local ne = s + nsq * (sq:inverse() * (e - s))
            off("wrist", (nw - (s + where * math.max(0.061, math.min(0.5489, d)))):length()) off("upper", (ne - s):length() - 0.3) off("fore", (ne + neq * (eq:inverse() * (w - e)) - nw):length())
            local way = (nw - s):normalized()
            local out, side = (ne - s) - way * (ne - s):dot(way), pole - way * pole:dot(way)
            if out:length() > 0.02 and side:length() > 0.05 then off("side", (out:normalized() - side:normalized()):length()) end
            local bent = (ne - s):cross(nw - ne)
            if bent:length() > 0.01 then off("hinge", (nsq * hinge - bent:normalized()):length()) end
        end
    end
    for k, d in pairs(worst) do check(d < 5e-3, "the sums of the arms, %s: %.4f", k, d) end
end
local function hands()
    local PLAY, HANDS, HOLD, WALK, GUN, AIM, READY, GRIP = 1, 2, 4, 8, 16, 32, 64, 0x400 -- what the hands are at, for the part that reads the controllers, and the grip of the left one
    sums()
    ---- The character. It faces +z, its left is +x. Where each joint is as it was made, with the arms open; each one has axes of its own.
    local hero = object("pl0000")
    local T = hero.transform
    T.pos, T.turn, T.named = V3(20, 1, 30), Y(180), {} -- looks to -z, as the camera
    local function joint(name, up, place, turn)
        local j = new("via.Joint", { go = hero, up = up, at_first = place, turn_first = turn, props = { Name = name } })
        local p, q = up and up.at_first or V3(0, 0, 0), up and up.turn_first or Y(0)
        j.pos, j.turn = q:inverse() * (place - p), q:inverse() * turn
        j.props.BaseLocalPosition, j.props.BaseLocalRotation = j.pos * 1, j.turn * 1
        T.joints[#T.joints + 1], T.named[name] = j, j
        return j
    end
    local root = joint("root", nil, V3(0, 0, 0), Y(0))
    local cog = joint("COG", joint("Null_Offset", root, V3(0, 0, 0), Y(0)), V3(0, 0.95, 0), X(90))
    local spine = joint("spine_2", joint("hips", cog, V3(0, 0.95, 0), Y(90)), V3(0, 1.37, 0), Y(90) * X(90))
    local skull = joint("head", joint("neck_0", spine, V3(0, 1.52, -0.02), Y(0)), V3(0, 1.62, 0), Y(0))
    -- In the part of the guns that are loaded by their parts the hands are as those of the game: one is the other in a mirror, with the fingers to a
    -- side of the wrist, the thumb to its front and the palm down. And how the arms were made says something else: there the thumbs do not go to the front.
    local real_hands = PART == "reload" or PART == "holsters" or PART == "quick" or PART == "grasp" or PART == "sight" or PART == "torch"
    local TWIST = real_hands and X(61) or Y(0)
    local DRAWN = Y(90) * X(180)        -- and the axes of the joints of the left fingers are not as in the mirror
    local function other_side(q) return Quaternion.new(q.w, q.x, -q.y, -q.z) end
    local function real_fingers(a, side, x)
        for i, at in ipairs({ { "thumb", 2.5, -1, 3 }, { "index", 8.8, 0.2, 3.2 }, { "middle", 8.6, 0.5, 0.7 }, { "ring", 8, 0.2, -1.5 }, { "little", 7.2, -0.3, -3.4 } }) do -- centimetres, in the axes of the wrist
            local up, p, turn = a.wrist, V3(at[2] * x, at[3], at[4]) * 0.01, a.wrist.turn_first
            local function part(k, place, bent)
                local before = up.drawn
                turn = (turn * (x > 0 and bent or other_side(bent))):normalized()
                up = joint(string.format("%s_hand_%s_%d", side, at[1], k), up, a.wrist.at_first + TWIST * place, x > 0 and (turn * DRAWN):normalized() or turn)
                up.drawn, up.before = x > 0 and DRAWN or Y(0), before or Y(0)
                a.fingers[#a.fingers + 1] = up
            end
            if i > 3 then part(0, p * 0.4, Y(-3 * i)) end -- inside of the palm
            for k = 1, 3 do part(i > 3 and k or k - 1, p + V3(0.03 * x, -0.01, 0) * (k - 1), Y(2 * i) * X(i)) end
        end
    end
    local function arm(side, x, axes, lift) -- x: 1 to its left. lift: of the wrist: with it, how the arm was made says that the elbow bends to another side
        local a = { x = x }
        lift = lift or V3(0, 0, 0)
        a.clavicle = joint(side .. "_arm_clavicle", spine, V3(0.03 * x, 1.47, 0), axes)
        a.shoulder = joint(side .. "_arm_humerus", a.clavicle, V3(0.17 * x, 1.46, -0.01), axes * X(30))
        a.elbow = joint(side .. "_arm_radius", a.shoulder, V3(0.45 * x, 1.46, -0.02), axes * X(-40))
        a.wrist = joint(side .. "_arm_wrist", a.elbow, V3(0.70 * x, 1.46, 0) + lift, real_hands and TWIST or axes * X(100))
        a.fingers = {}
        if real_hands then real_fingers(a, side, x) return a end
        for i, at in ipairs({ { "thumb", 0.03, 0.03, 0.035, 5 }, { "index", 0.09, 0.03, 0.04, 0 }, { "middle", 0.095, 0.0, 0.05, 6 }, { "ring", 0.085, -0.02, 0.04, 20 }, { "little", 0.07, -0.03, 0.04, 50 } }) do -- its first joint out of the palm, how long each part is, and how bent
            local name, up, p, first = table.remove(at, 1), a.wrist, V3(0.70 + at[1], 1.46, at[2]), 0
            if i > 3 then up, first = joint(side .. "_hand_" .. name .. "_0", up, V3(0.73 * x, 1.43, 0.025) + lift, axes * X(40)), 1 a.fingers[#a.fingers + 1] = up end -- inside of the palm: it says nothing either
            for k = 1, 3 do
                up = joint(string.format("%s_hand_%s_%d", side, name, k - 1 + first), up, V3(p.x * x, p.y, p.z) + lift, axes * Y(10 * k))
                a.fingers[#a.fingers + 1] = up
                p = p + V3(math.cos(math.rad(at[4] * k)), -math.sin(math.rad(at[4] * k)), 0) * at[3]
            end
        end
        return a
    end
    local L, R_ = arm("l", 1, Y(-90) * X(35)), arm("r", -1, X(180) * Y(70) * X(10), V3(0, 0.01, -0.018))
    local function as_other(i) return (L.fingers[i].before:inverse() * other_side(R_.fingers[i].turn) * L.fingers[i].drawn):normalized() end -- how a joint of the left hand has to be to do what that of the right one does
    R_.weapon = joint("r_weapon", R_.wrist, R_.wrist.at_first + V3(-0.06, -0.01, 0.02), Y(33) * X(-20)) -- what the hand has hangs from here
    -- How the animation has it: each joint, turned from there, in the axes of the character.
    local function pose(j, turn) j.turn = j.up.turn_first:inverse() * turn * j.turn_first end
    local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
    local function world(j) local b = above(j) return b.pos + b.turn * j.pos, b.turn * j.turn end
    local loose = Y(0)                  -- how what is in the hand turns there, in a reload or with the knife
    local two, held_at, held_turn -- where the game wants the left hand from the right one, with both on the gun, and where it gets to
    local changing                      -- for how many frames the character has been going from one gun to another. With that, the gun goes in the hand from where it was put away
    local function animation(t) -- the game's own movement: the elbows bent, everything a little to one side and to the other
        local s = math.sin(t / 9)
        cog.pos, cog.turn = V3(0.01 * s, 0.95, 0), Y(4 * s) * X(90)
        pose(spine, Y(6 * s) * X(5))
        pose(L.shoulder, Z(-65 + 4 * s)) pose(L.elbow, Y(-80)) pose(L.wrist, X(20 * s))
        if two then pose(R_.shoulder, Y(60) * Z(80 + 3 * s)) pose(R_.elbow, Y(100)) else pose(R_.shoulder, Z(65 + 3 * s)) pose(R_.elbow, Y(95)) end -- with both hands on a gun, that one is closer to the body
        pose(R_.wrist, X(10) * Y(5 * s) * TWIST:inverse() * TWIST:inverse()) -- with the gun straight, or almost
        if R_.aims then M["via.Joint"].set_Rotation(R_.wrist, T.turn * R_.aims) end -- or straight, whatever the arm does
        R_.weapon.turn = R_.weapon.props.BaseLocalRotation * (changing and (X(60 - changing) * Y(changing / 2)):normalized() or loose)
        R_.weapon.pos = R_.weapon.props.BaseLocalPosition + (changing and V3(0.3, 0.2, -0.25) * (1 - changing / 60) or R_.slid or V3(0, 0, 0))
        for i, j in ipairs(R_.fingers) do j.turn = (j.props.BaseLocalRotation * Z((real_hands and 30 + i or 0) - (changing and 35 or 0))):normalized() end -- around the butt, or open
    end
    ---- What is in the right hand: the gun, whose muzzle is ahead of the wrist and a bit up, or the knife. Each one has axes of its own.
    local condition = add(hero, real_hands and "app.ropeway.survivor.player.PlayerCondition" or "app.ropeway.survivor.SurvivorCondition", { CharacterControllerEnabled = true, EnabledUpdateShortcut = true })
    condition.type = "app.ropeway.survivor.SurvivorCondition" -- as the scripts look for it
    if PART ~= "holsters" then add(hero, "app.ropeway.survivor.Inventory", {}) end -- there, the game gives it to them later
    local equipment = add(hero, "app.ropeway.survivor.Equipment", {})
    add(hero, "app.ropeway.IkArmFit").fields = { UpdateTiming = 3 }
    local dark -- what the game says of where the character is, after the scripts
    M["app.ropeway.survivor.SurvivorCondition"] = { resetLightParam = function(o) for _, k in ipairs({ "IsLight", "OnFlashLight", "TakeFlashLight" }) do o.props[k] = dark() end end }
    M["app.ropeway.fsmv2.player.SwitchLight"] = { callSwitchLightSound = function(o) check(o.props.IsCallSound == false and o.fields["<Condition>k__BackingField"] == condition, "whose flashlight clicks") o.clicks = (o.clicks or 0) + 1 count.clicks = (count.clicks or 0) + 1 end }
    M["app.ropeway.ExtraJoint"] = { get_Position = function(o) return (world(o.joint())) end, get_Rotation = function(o) return select(2, world(o.joint())) end, get_Parent = function(o) return o.joint().at end }
    M["app.ropeway.ExtraJoint.Parameter"] = { get_ParentJointNameForm = function(o) return o.name end, set_ParentJointNameForm = function(o, v) o.name, o.named = o.stubborn and o.name or v, (o.named or 0) + 1 end }
    M["app.ropeway.implement.Arm"] = { get_IsEquiped = function(o) return equipment.props.EquipWeapon == o.at and not o.of.put_away end }
    M["app.ropeway.implement.Implement"] = { get_AttachJoint = function(o) return o.of.hangs.at end, get_MotionFsm = function(o) return o.of.tree and o.of.tree.at end, get_Motion = function(o) return o.of.motion.at end }
    -- What a gun does when it is asked to load: it forgets that if it was not right before it looks. In the middle, what there is room for goes
    -- in: all of it, or one by one until somebody says that it is enough.
    local everything = {}
    local function put_in(w, k)
        k = k < 0 and w.room or math.min(k, w.room)
        w.room, w.o.props.BulletNumber = w.room - k, w.o.props.BulletNumber + k
    end
    local function machine(w)
        if w.pumping then w.pumping = w.pumping - 1 if w.pumping <= 0 then w.pumping, w.tree.node = nil, "Idle" end return end
        if w.pump_asked and w.tree.node == "Idle" and not w.no_pump then w.pumping, w.tree.node, w.pumps = 40, "PumpAction", (w.pumps or 0) + 1 return end
        local asked = w.asked and not (w.busy and w.busy > 0)
        w.asked, w.busy = false, w.busy and w.busy - 1
        if w.busy and w.busy >= 0 then w.tree.node = w.busy > 0 and "Fire" or "Idle" end
        if w.tree.node == "Idle" then
            if asked and not w.deaf then w.tree.node, w.done, w.enough, w.loads = w.its_name or "WeaponReload", 0, 0, (w.loads or 0) + 1 end
        else
            local was = w.done
            w.done = was + w.motion.speed
            if w.one_by_one then
                if w.done // 40 > was // 40 then put_in(w, 1) if w.room == 0 or w.enough > 0 or w.one_by_one == "each" then w.tree.node = "Idle" end end
            else
                if was < 60 and w.done >= 60 and not w.empty_handed then put_in(w, -1) end
                if w.done >= 120 then w.tree.node = "Idle" end
            end
        end
    end
    M["app.ropeway.implement.Gun"] = { getReloadableBulletNumber = function(o) return o.of.room end, executeReload = function(o, k) o.of.direct = (o.of.direct or 0) + 1 put_in(o.of, k) end, executeEndReload = function(o) o.of.enough = o.of.enough + 1 end }
    -- Another gun: the game waits for it, and the character gets the order right after the four directions are read. Half way through, it is another one.
    M["app.ropeway.survivor.Equipment"] = { requestReload = function(o) everything[o.props.EquipWeapon].asked = true end, get_WaitChangeWeapon = function(o) return o.waits == true end, get_ActivateType = function(o) return o.forced or o.props.MainType or 0 end,
        updateEquip = function(o) o.waits, o.props.EquipWeapon = false, o.props.MainWeapon end }
    local BARE, ORDERS = sdk.find_type_definition("app.ropeway.EquipmentDefine.WeaponType"):get_field("BareHand"):get_data(nil), "app.ropeway.survivor.player.PlayerActionOrderer"
    local asked_for
    local function wants(w, late) equipment.props.MainType, equipment.props.MainWeapon, equipment.waits = w and BARE + 5 or BARE, w and not late and w.o.at or nil, true end -- late: the game still has to make it
    local function orders()
        local after -- the last one that hooks it, if the scripts have started more than once
        for _, h in ipairs(debug.getregistry()["recore.hooks"] or {}) do if h.method:get_name() == "updateShortcut" and h.method:get_declaring_type():get_full_name() == ORDERS then after = h.post end end
        if asked_for then asked_for() asked_for = nil end
        if after then after(sdk.to_ptr(0)) end
        if equipment.waits and not changing then changing, count.orders = 0, (count.orders or 0) + 1 end
        if not changing then return end
        changing, condition.props.IsChangeWeapon = changing + 1, true
        if changing == 30 and equipment.waits then M["app.ropeway.survivor.Equipment"].updateEquip(equipment) end
        if changing == 60 then changing, condition.props.IsChangeWeapon = nil, false end
    end
    M["via.behaviortree.BehaviorTree"] = { getCurrentNodeName = function(o, layer) check(layer == 0, "another layer") return o.node end }
    M["via.motion.Animation"] = { get_PlaySpeed = function(o) return o.speed end, set_PlaySpeed = function(o, v) o.speed = v end }
    local function held(name, type, props, how) -- how: front, from where the fingers go; roll, of its top from the thumb; away, from the wrist; own, its axes; joint, from which one it hangs
        local go = object(name)
        local w = { go = go, front = how.front or 0, roll = how.roll or 0, own = how.own or Y(0) }
        go.transform.named, go.transform.pos, go.transform.turn = {}, V3(0, -50, 0), Y(0)
        w.o = add(go, type, props)
        w.o.of = w
        w.hangs = new("app.ropeway.implement.Implement.JointConstraintInfo", { fields = { Joint = how.joint or R_.weapon } })
        local to, turn = R_.weapon.turn_first:inverse(), nil
        turn = to * TWIST * vr.facing(V3(-1, 0, 0), V3(0, 0, 1)) * X(-w.front) * Z(w.roll) * w.own -- in the axes in which the arms were made: the fingers to -x, the thumb to +z
        w.hangs.fields.OfsetPosition, w.hangs.fields.OfsetRotation = to * (TWIST * (how.away or V3(-0.08, -0.02, 0.01)) - (R_.weapon.at_first - R_.wrist.at_first)), turn:normalized()
        everything[w.o.at] = w
        if real_hands and not how.joint then w.hangs.fields.Joint, w.on = nil, R_.weapon CHILD.of(go.transform, R_.weapon) end -- in the hand it is a child of that joint
        return w
    end
    local function gun(name, muzzle_at, kind, how, muzzle_turn)
        local w = held(name, "app.ropeway.implement.Gun", {}, how)
        local go = w.go
        local function own(name, place, turn)
            local j = new("via.Joint", { go = go, pos = w.own:inverse() * place, turn = w.own:inverse() * turn, props = { Name = name } })
            go.transform.named[name], go.transform.joints[#go.transform.joints + 1] = j, j
            return j
        end
        w.wrong, w.muzzle = own("root", V3(0, 0, 0), X(90)), own("vfx_muzzle1", muzzle_at, muzzle_turn or Y(0))
        w.magazine = own("Magazine", V3(0, -0.06, -0.02), X(-10) * Y(70))
        w.param = new("app.ropeway.ExtraJoint.Parameter", { name = "root" })
        w.bullet = new("app.ropeway.FireBulletParam", { props = { FireBulletType = kind, MuzzleJointParameter = w.param.at } })
        local extra = new("app.ropeway.ExtraJoint", { joint = function() return go.transform.named[w.param.name] end })
        for k, v in pairs({ FireBulletParam = w.bullet.at, MuzzleJoint = extra.at, BulletNumber = 12, LaserSightTipPosition = V3(0, 0, 0) }) do w.o.props[k] = v end
        w.shells = new("app.ropeway.weapon.generator.ShellGeneratorBase")
        w.o.props.ShellGenerator = w.shells.at
        w.tree, w.motion, w.room = new("via.motion.MotionFsm2", { node = "Idle" }), new("via.motion.Motion", { speed = 1.0 }), 0
        return w
    end
    local pistol, shotgun = gun("wp0000", V3(0, 0.05, 0.16), 0, { front = 15, roll = 61 }), gun("wp1000", V3(0, 0.03, 0.7), 2, { front = 25, roll = 61, own = Y(90) * X(20) })
    local thrower, slung = gun("wp4100", V3(0, 0.05, 0.4), 0, {}), gun("wp2000", V3(0, 0.05, 0.4), 0, { joint = spine, away = V3(0.3, 0.3, 0.3) }) -- that one is not in the hand
    thrower.shells = new("app.ropeway.weapon.generator.ThrowGrenadeGenerator") thrower.o.props.ShellGenerator = thrower.shells.at
    local tilted = gun("wp3000", V3(0, 0.05, 0.16), 0, { front = 15, roll = 61 }, Z(90)) -- the top of its muzzle is +x
    local launcher = gun("wp8400", V3(-0.12, 0.1, 0.6), 3, { front = 88, roll = 20, away = V3(0.4, 0.5, 0.2), own = Z(40) }) -- its front is not where the fingers go, and it is far from the wrist
    local other_way = vr.facing(V3(1, 0, 0), V3(0, 0, 1)) -- a muzzle that has another front: +x, with +z up
    local odd = gun("wp8700", V3(0, 0.1, 0.5), 3, { front = 30, roll = 61 }, other_way:inverse())
    local knife = held("wp4500", "app.ropeway.implement.Melee", {}, { front = -70, roll = 10, away = V3(-0.1, -0.01, 0.02) })
    local function seat(w) -- the game puts it where it hangs from
        local h, t = w.hangs.fields, w.go.transform
        if not h.Joint and rawget(t, "alone") and t.on and t.on.pos then -- a child of that joint: it is put there once
            if w.put ~= h.OfsetPosition then w.put, t.off = h.OfsetPosition, { h.OfsetPosition * 1, h.OfsetRotation * 1 } end
            return
        end
        w.put, t.off = nil, nil -- if it goes with a joint, it is taken there in each frame
        local p, q = world(h.Joint or w.on)
        t.pos, t.turn = p + q * h.OfsetPosition, (q * h.OfsetRotation):normalized()
    end
    equipment.props.EquipWeapon = pistol.o.at
    ---- The flashlight, in the left hand: the light comes out of -y, on the side of the little finger.
    local torch, lamp = object("Flashlight"), object("IESLight")
    local lens = new("via.Joint", { go = torch, pos = V3(0, -0.07, 0), turn = Y(0), props = { Name = "lens" } })
    local lens_of = new("app.ropeway.ExtraJoint", { joint = function() return lens end })
    local light = add(torch, "app.ropeway.FlashLight", { IESLightGameObject = lamp.at, LightJoint = lens_of.at, TargetPosition = V3(0, 0, 0) })
    -- What can be seen of it: the movement of the character says it in each frame. One that is put away is not drawn, and its light hangs from it.
    local sees = { hides = 0 }
    do
    local NOW, BODY, SOURCE, FLASH = "<Current>k__BackingField", 8, 16, "app.ropeway.FlashLight"
    local shows = new("app.ropeway.ValueTrigger`1<app.ropeway.EquipmentDefine.DisplayControlTarget>", { fields = { [NOW] = 0xff } })
    equipment.fields = { ["<DisplayControlTarget>k__BackingField"] = shows }
    function sees.light_up() -- the game's own part, with whoever hooks it: the last one, if the scripts have started more than once
        local registry, hook = debug.getregistry(), nil
        for _, h in ipairs(registry["recore.hooks"] or {}) do if h.method:get_name() == "updateDrawLight" and h.method:get_declaring_type():get_full_name() == FLASH then hook = h end end
        local before, said = registry["recore.storage"], 0xff & ~sees.hides
        registry["recore.storage"], shows.fields[NOW] = {}, said
        if hook then check(hook.pre({ sdk.to_ptr(0x10), sdk.to_ptr(light.at) }) == nil, "the light of the flashlight is not the game's any more") end
        local what, on = shows.fields[NOW], condition.props.OnFlashLight == true
        torch.draw, lamp.own, torch.body = condition.props.TakeFlashLight == true, on and what & SOURCE ~= 0, what & BODY ~= 0
        if hook then hook.post(sdk.to_ptr(0)) end
        registry["recore.storage"] = before
        check(shows.fields[NOW] == said, "what can be seen of the character is not as the game says after that: %x", shows.fields[NOW])
        lamp.draw = lamp.own and torch.draw
    end
    end
    condition.props.FlashLight = torch.at
    lamp.transform.pos, lamp.transform.turn = V3(0, 0, 0), X(35)

    ---- A frame of the game: it moves its character, puts what it has in its hands there, and goes after the hands itself.
    local t, late, wall, stage, fights = 0, true, nil, true, false
    local before, moves = {}, true
    local darkness, slow = nil, false   -- where the character is, nil if nobody asks; the game takes its time to do something with the flashlight
    dark = function() return sim.dark(condition.at, darkness == true) end
    local grasp = 60                    -- how the fingers of its left hand are bent with both on the gun, in degrees
    local slides = V3(0, 0, 0)          -- what the game moves its character after its scripts, twice
    local pushed = 0                    -- into the wall
    local its_own                       -- the flashlight, as the game puts it in the hand
    local game_too
    local at_work, late                 -- what else the game does as it moves its character, and where what is in the hand is after the scripts
    local own = {}                      -- each arm as the game has it: where its joints are, and how they are turned
    local function carried() -- what is in each hand
        local w = everything[equipment.props.EquipWeapon]
        for _, x in pairs(everything) do -- what is not in the hand is not a child of it: it copies the place of a joint of the back
            local t = x.go.transform
            if x.on and x ~= w and not x.stowed then t.alone, t.off, t.on, x.put, x.hangs.fields.Joint, x.stowed = { pos = t.pos, turn = t.turn }, nil, nil, nil, spine, true end
        end
        if w and w.stowed then w.go.transform.on, w.hangs.fields.Joint, w.stowed = w.on, nil, nil end
        if w and not w.put_away then seat(w) end
        local p, q = world(L.wrist)
        local held = q * L.wrist.turn_first:inverse() * TWIST -- from how it was made: the fingers to +x, the thumb to +z
        torch.transform.turn = (held * vr.facing(V3(0, 1, 0), V3(0, 0, 1))):normalized()
        torch.transform.pos = p + held * V3(0.09, -0.01, 0.02)
        if sees.slips then torch.transform.pos, torch.transform.turn = torch.transform.pos + held * V3(-0.02, 0.03, 0.04), (torch.transform.turn * sees.slips):normalized() end -- that hand opens
    end
    local function walls(p) return wall and V3(p.x, p.y, math.max(p.z, wall)) or p end
    the_game = function()
        t = moves and t + 1 or t
        if game_too then game_too() end
        sim.fire("pre:UpdateBehavior") orders() sim.fire("post:UpdateBehavior")
        for _, w in pairs(everything) do if w.tree and not w.later then machine(w) end w.asked, w.pump_asked = false, false end
        sim.fire("pre:UpdateMotion")
        for _, w in pairs(everything) do if w.tree and w.later then machine(w) end end
        if (walls(T.pos) - T.pos):length() > 1e-6 then pushed = pushed + 1 end
        T.pos = walls(T.pos)
        animation(t)
        for k, a in pairs({ L = L, R = R_ }) do
            local s, sq = world(a.shoulder)
            local e, eq = world(a.elbow)
            local w, wq = world(a.wrist)
            own[k] = { s, sq, e, eq, w, wq }
        end
        if two then -- both hands on the gun: the left one goes to where it has to be
            local p, q = world(R_.wrist)
            local g = q * R_.wrist.turn_first:inverse() * TWIST
            local s, e, w = world(L.shoulder), world(L.elbow), world(L.wrist)
            local a, b = vr.bend(s, select(2, world(L.shoulder)), e, select(2, world(L.elbow)), w, p + g * two, V3(0, -1, 0), L.shoulder.turn_first:inverse() * V3(0, -1, 0))
            M["via.Joint"].set_Rotation(L.shoulder, a) M["via.Joint"].set_Rotation(L.elbow, b) M["via.Joint"].set_Rotation(L.wrist, (g * Z(180) * TWIST:inverse() * L.wrist.turn_first):normalized()) -- one palm to the other
            w, a = world(L.wrist)
            held_at, held_turn = g:inverse() * (w - p), q:inverse() * a
        end
        for _, j in ipairs(L.fingers) do j.turn = (j.props.BaseLocalRotation * X(two and grasp or 10)):normalized() end
        R_.weapon.game = { R_.weapon.pos * 1, R_.weapon.turn * 1 }
        carried()
        if at_work then at_work() end
        before = {}
        for i, j in ipairs(T.joints) do before[i] = { j.pos * 1, j.turn * 1 } end
        sim.fire("pre:LateUpdateBehavior")
        local w = everything[equipment.props.EquipWeapon]
        late = w and { w.go.transform.pos * 1, w.go.transform.turn * 1 }
        T.pos = T.pos + slides
        if fights == "all" then animation(t) end
        local cp, cq = main_go.transform.joints[1], nil
        cp, cq = M["via.Joint"].get_Position(cp), M["via.Joint"].get_Rotation(cp)
        sees.light_up()
        if condition.props.OnFlashLight then -- it goes where the camera looks, and the light comes out of its back. Without light, nobody moves it
            light.props.TargetPosition = cp + cq * V3(0, 0, -8)
            lamp.transform.pos = (world(lens)) + V3(0, 0.05, 0)
            lamp.transform.turn = vr.facing(lamp.transform.pos - light.props.TargetPosition, V3(0, 1, 0))
        end
        if fights == "late" then pose(L.elbow, Y(-20)) end
        if darkness ~= nil then
            local on = dark()
            if not slow and (condition.props.IsLight == true) ~= on then -- its character takes it out, or puts it away
                count.switched = (count.switched or 0) + 1
                for _, k in ipairs({ "IsLight", "OnFlashLight", "TakeFlashLight" }) do condition.props[k] = on end
            end
            check(sim.dark(hero.at, true) and not sim.dark(hero.at, false), "the flashlight of somebody else")
        end
        if stage then
            sim.fire("pre:UpdateJointExpression")
            if fights == "last" then pose(L.elbow, Y(-20)) end
            carried()
            its_own = { torch.transform.pos * 1, torch.transform.turn * 1 }
            sim.fire("post:UpdateJointExpression")
        end
        T.pos = T.pos + slides
    end
    local had = frame
    local function frame()
        had()
        for i, j in ipairs(T.joints) do -- after the frame the game finds its character as it was
            if hero.valid and j.go.valid then
                same3(j.pos, before[i][1].x, before[i][1].y, before[i][1].z, "after the frame, the place of " .. j.props.Name, 1e-4)
                same_turn(j.turn, before[i][2], "after the frame, the turn of " .. j.props.Name)
            end
        end
        for _, w in pairs(everything) do -- and what is in their hand
            local off = w.put and rawget(w.go.transform, "off")
            if off then same3(off[1], w.put.x, w.put.y, w.put.z, "after the frame, where the " .. w.go.name .. " is in the hand", 1e-4) same_turn(off[2], w.hangs.fields.OfsetRotation, "after the frame, how the " .. w.go.name .. " is turned there") end
        end
    end
    local function frames(k) for _ = 1, k do frame() end end

    singles["app.ropeway.PlayerManager"] = new("app.ropeway.PlayerManager", { props = { CurrentPlayer = hero.at } })
    singles["app.ropeway.SweetLightManager"] = new("app.ropeway.SweetLightManager", { fields = {} })
    M["via.GameObject"].get_DrawSelf = function(o) return o.draw end
    M["via.GameObject"].get_Draw = M["via.GameObject"].get_DrawSelf
    rays.props.IsRayTracingOn = false
    play(true) cam_system.props.BusyCameraType = KIND.PLAYER
    GPU = 8500
    ---- What is seen in the middle of the drawing.
    local now, watch, each
    seen = function()
        now = { wrist = { world(L.wrist) }, right = { world(R_.wrist) }, head = (world(skull)), sl = (world(L.shoulder)), sr = (world(R_.shoulder)), el = (world(L.elbow)), er = (world(R_.elbow)), cog = { world(cog) },
            upper = { L = select(2, world(L.shoulder)), R = select(2, world(R_.shoulder)) }, fore = { L = select(2, world(L.elbow)), R = select(2, world(R_.elbow)) },
            muzzle = { world(pistol.muzzle) }, long = { world(shotgun.muzzle) }, tilted = { world(tilted.muzzle) }, guns = {}, lens = { world(lens) }, lamp = { lamp.transform.pos * 1, lamp.transform.turn * 1 }, light = lamp.draw, torch = torch.draw and torch.body, place = T.pos * 1, fingers = {}, grip = {} }
        for i, j in ipairs(L.fingers) do now.fingers[i] = j.turn * 1 end
        for i, j in ipairs(R_.fingers) do now.grip[i] = j.turn * 1 end
        for _, w in pairs(everything) do now.guns[w] = { w.go.transform.pos * 1, w.go.transform.turn * 1, w.muzzle and { world(w.muzzle) }, w.magazine and { world(w.magazine) } } end
        if watch then watch() end
    end
    local function angle(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a:dot(b) / (a:length() * b:length()))))) end
    local function points(a, b, what, most) local d = angle(a, b) check(d < (most or 0.5), "%s: %.2f degrees away: %s, not %s", what, d, tostring(a), tostring(b)) end
    local function near(a, b, what, most) local d = (a - b):length() check(d < (most or 2e-3), "%s: %.4f m away: %s, not %s", what, d, tostring(a), tostring(b)) end
    local f, u = V3(1, 0, 0), V3(0, 0, 1) -- to where the fingers go, and to where the thumb is: from the wrist to the middle finger, and from the little one to the index
    if real_hands then f, u = V3(8.6, 0.5, 0.7):normalized(), V3(8.8 - 7.2, 0.2 + 0.3, 3.2 + 3.4) u = (u - f * u:dot(f)):normalized() end
    local FINGERS = { L = L.wrist.turn_first:inverse() * TWIST * f, R = R_.wrist.turn_first:inverse() * TWIST * V3(-f.x, f.y, f.z) }
    local THUMB = { L = L.wrist.turn_first:inverse() * TWIST * u, R = R_.wrist.turn_first:inverse() * TWIST * V3(-u.x, u.y, u.z) }

    start_scripts(0, false)
    look_from(20.5, 2.7, 31.8, 0, -10)
    ---- Without the controllers, nothing of the character moves but for the game.
    local game = {}
    frames(80)
    local eye = (R.main.pos + R.second.pos) * 0.5
    same3(now.place, 20, 1, 30, "the character") check(R.show == vr.INSIDE, "it is not inside")
    do
        local c = { world(cog) }
        near(now.cog[1], c[1], "without hands, the body moves", 1e-5)
        check(sim.doing() == PLAY | WALK, "without hands, what it is doing: %d", sim.doing())
        check(pistol.bullet.props.FireBulletType == 0 and pistol.param.name == "root", "without hands, the gun does not shoot as it did")
    end

    ---- The hands: in the axes of the player, who looked to 20 degrees when the view was centred. The controllers point 15 degrees over them.
    local centre, facing = head.pos * 1, Y(20)
    local hand = { l = V3(-0.2, -0.3, -0.35), lq = Y(0), r = V3(0.15, -0.25, -0.4), rq = Y(0), left = true, right = true }
    local function reach() sim.hands(hand.left and centre + facing * hand.l or nil, facing * hand.lq * X(15), hand.right and centre + facing * hand.r or nil, facing * hand.rq * X(15)) end
    reach() frames(30)
    check(said("the left hand is seen") and said("the right hand is seen") and said("arms: l_arm_humerus l_arm_radius l_arm_wrist") and said("all of it hangs from COG"), "it does not say what the arms are")
    local at_eyes = T.pos + V3(0, 1.62 + 0.07, -0.07)
    local face = Y(0)
    local function hand_is(what, side, place, front, top, most)
        local w = side == "L" and now.wrist or now.right
        near(w[1] + w[2] * FINGERS[side] * 0.09, place, what .. ": the palm", most)
        if front then points(w[2] * FINGERS[side], front, what .. ": the fingers") end
        if top then points(w[2] * THUMB[side], top, what .. ": the thumb") end
    end
    local twisted -- the most that a forearm has turned
    local function eyes() return (R.main.pos + R.second.pos) * 0.5 end
    local function where(v) return eyes() - face * (facing:inverse() * (head.pos - centre)) + face * v end
    local function body_is(what) -- the neck under the eyes, the shoulders to the sides of where the player looks, the arms as long as they are
        local gaze = R.main.turn
        near(now.head, eyes() - gaze * V3(0, 0.07, -0.07), what .. ": the neck", 3e-3)
        for k, a in pairs({ left = { now.sl, now.el, now.wrist[1], L }, right = { now.sr, now.er, now.right[1], R_ } }) do
            same((a[2] - a[1]):length(), (a[4].elbow.at_first - a[4].shoulder.at_first):length(), what .. ": the upper arm, " .. k, 1e-3)
            same((a[3] - a[2]):length(), (a[4].wrist.at_first - a[4].elbow.at_first):length(), what .. ": the forearm, " .. k, 1e-3)
            local side = k == "left" and "L" or "R" -- around what the animation bends the elbow: up, with the arms open
            local off = math.abs((now.upper[side] * (a[4].shoulder.turn_first:inverse() * V3(0, 1, 0))):dot((a[3] - a[2]):normalized()))
            check(off < 0.07, "%s: the elbow bends to another side, %s: %.3f", what, k, off)
            -- Half of the turn of the hand is of the forearm.
            local g, axis = own[side], (a[3] - a[2]):normalized()
            local _, plain = vr.bend(g[1], g[2], g[3], g[4], g[5], g[1] + a[3] - a[1], a[2] - (a[1] + a[3]) * 0.5, a[4].shoulder.turn_first:inverse() * V3(0, side == "L" and -1 or 1, 0))
            local all, half = vr.roll(plain * (g[4]:inverse() * g[6]), (side == "L" and now.wrist or now.right)[2], axis), vr.roll(plain, now.fore[side], axis)
            if math.abs(all) < 1.5 then same(half, all / 2, what .. ": the turn of the forearm, " .. k, 0.06) twisted = math.max(twisted or 0, math.abs(half)) end
        end
    end
    hand_is("both hands ahead, left", "L", where(hand.l), V3(0, 0, -1), V3(0, 1, 0)) hand_is("both hands ahead, right", "R", where(hand.r)) body_is("both hands ahead")
    points(now.muzzle[2] * V3(0, 0, 1), V3(0, 0, -1), "the gun") points(now.muzzle[2] * V3(0, 1, 0), V3(0, 1, 0), "the top of the gun")
    check(pistol.bullet.props.FireBulletType == 3 and pistol.param.name == "vfx_muzzle1", "it does not shoot where it points: %s from %s", tostring(pistol.bullet.props.FireBulletType), tostring(pistol.param.name))
    check(now.el.y < now.sl.y - 0.1 and now.er.y < now.sr.y - 0.1, "the elbows are up") check(now.sr.x > eyes().x + 0.05 and now.sl.x < eyes().x - 0.05, "the shoulders are not to the sides")
    check(sim.doing() == PLAY | HANDS | WALK | GUN | AIM, "with hands, what it is doing: %d", sim.doing())
    check(said("fingers: 17 and 17 joints; one hand is the other in a mirror; 17 are in both, at 0.0 mm from there at most, and their axes at " .. (real_hands and 180 or 164) .. " degrees"), "it does not say whether one hand is the other in a mirror")
    if real_hands then -- the guns that are loaded by their parts
        return part_of(PART == "torch" and "tests/torch.lua" or "tests/reload.lua")({ child = CHILD, torch = torch, lamp = lamp, sees = sees, loosen = function(q, p) loose, R_.slid = q, p end, check = check, said = said, lines = lines, new = new, M = M, O = O, gun = gun, everything = everything, equipment = equipment, condition = condition, hand = hand, reach = reach, frame = frame, frames = frames, R_ = R_, L = L, hero = hero, T = T, list_of = list_of,
            now = function() return now end, eyes = eyes, near = near, points = points, same_turn = same_turn, world = world, angle = angle, KIND = KIND, cam_system = cam_system, gui = gui, bullets = bullets, reticle = reticle, interface = function(name) local g = interface(name, "app.ropeway.gui.RemainingBulletBehavior") drawn_guis[#drawn_guis + 1] = g return function() for i, x in ipairs(drawn_guis) do if x == g then table.remove(drawn_guis, i) return end end end end, guis = function() return R.guis end, cameras = function() return R.main.pos, R.second.pos end, in_scene = in_scene, to_option = to_option, start = function(kept) start_scripts(kept, false) end, shown = function() return R.show end,
            somebody = function(name) -- the player is another one for a moment, and then this one with another name
                local o, who = object("pl9000"), singles["app.ropeway.PlayerManager"].props
                o.transform.pos, o.transform.named = V3(5, 0, 5), { head = new("via.Joint", { go = o, pos = V3(5, 1.5, 5), turn = Y(0), base = { pos = V3(0, 0, 0), turn = Y(0) } }) }
                who.CurrentPlayer = o.at frames(20) hero.name = name who.CurrentPlayer = hero.at frames(1)
            end,
            both = function(v, g) two, grasp = v, g or 60 end, work = function(f) at_work = f end, call_hooked = call_hooked, wants = wants, orders = function() return count.orders or 0 end, FINGERS = FINGERS, fail = function(name) fail = name end, watch = function(f) watch = f end, each = function(f) game_too = f end, where = where, face = function() return face end,
            skips = function(type, name) for _, h in ipairs(debug.getregistry()["recore.hooks"] or {}) do if h.method:get_name() == name and h.method:get_declaring_type():get_full_name() == type then return h.pre({}) == 1 end end end,
            part = PART, look = function(q) head.turn = facing * q wear() end, THUMB = THUMB, hand_is = hand_is, as_other = as_other, created = created, destroyed = destroyed, press = function(b) sim.pad(b) frames(2) sim.pad(0) frames(1) end, clicks = function() return count.clicks or 0 end, sim_doing = function() return sim.doing() end, back = function(w, name) return w.part[name].up.turn:inverse() end })
    end
    -- Pointing somewhere else, with the hand turned, and the player looking somewhere else.
    hand.r, hand.rq = V3(0.25, -0.1, -0.35), Y(-30) * X(25) * Z(20)
    hand.l, hand.lq = V3(-0.3, -0.45, -0.1), Y(60) * X(-40) * Z(-35)
    head.pos, head.turn = centre + facing * V3(0.12, -0.1, -0.15), facing * Y(35) * X(-20) wear() reach() frames(12)
    local function both_are(what, most)
        hand_is(what .. ", left", "L", where(hand.l), face * hand.lq * V3(0, 0, -1), face * hand.lq * V3(0, 1, 0), most)
        hand_is(what .. ", right", "R", where(hand.r), nil, nil, most)
        points(now.muzzle[2] * V3(0, 0, 1), face * hand.rq * V3(0, 0, -1), what .. ", the gun") points(now.muzzle[2] * V3(0, 1, 0), face * hand.rq * V3(0, 1, 0), what .. ", its top", 1)
        body_is(what)
    end
    both_are("to the sides")
    -- A shot leaves from the gun that the player sees and goes where it points, wherever the game has it by then. Not for another gun, nor
    -- if the scripts have stopped.
    local cp, cq = V3(19.4, 1.9, 30.2), Y(130) * X(35)
    local function shot(what, w, key, how)
        for _, why in ipairs({ "shot", "look", "stream" }) do
            local p, x, y, z = sim.aim(w.o.at, cp, cq, why)
            local want = { cp, cq }
            if key then local at = key == true and now.guns[w][3] or now[key] want = { at[1], at[2] * (how or Y(0)) } end
            near(p, want[1], what .. ": where a " .. why .. " is from", 1e-5) points(z, want[2] * V3(0, 0, 1), what .. ": where a " .. why .. " goes", 0.05) points(x, want[2] * V3(1, 0, 0), what .. ": the side of a " .. why, 0.05) points(y, want[2] * V3(0, 1, 0), what .. ": the top of a " .. why, 0.05)
        end
    end
    local from = #lines
    shot("to the sides", pistol, "muzzle") shot("the gun of somebody else", shotgun) check(not said("shot ", from), "it says of a shot before it knows")
    local shaken = select(5, sim.doing()) frame() check(said("shot 2, of kind 3: as the game says", from) and select(5, sim.doing()) == shaken, "the shot of somebody else")
    hand.rq = Y(-60) * X(10) reach() frames(3) sim.aim(pistol.o.at, cp, cq, "shot", 0) frame() check(said("shot 3, of kind 0: by the hand, ", from) and select(5, sim.doing()) ~= shaken and select(5, sim.doing()) & 0xffffff ~= 0, "a shot by the hand is not said, or not felt") shot("the hand turned", pistol, "muzzle")
    shaken = select(5, sim.doing()) frames(3) sim.wait(600000) shot("the scripts have stopped", pistol) frame() shot("they go on", pistol, "muzzle") hand.rq = Y(-30) * X(25) * Z(20) reach() frames(3)
    -- The game takes other parameters for the gun: it goes on shooting by the hand, and the ones before are as they were.
    do
        local old, old_param = pistol.bullet, pistol.param
        pistol.param = new("app.ropeway.ExtraJoint.Parameter", { name = "root" })
        pistol.bullet = new("app.ropeway.FireBulletParam", { props = { FireBulletType = 1, MuzzleJointParameter = pistol.param.at } })
        pistol.o.props.FireBulletParam = pistol.bullet.at frames(3)
        check(pistol.bullet.props.FireBulletType == 3 and pistol.param.name == "vfx_muzzle1" and old.props.FireBulletType == 0 and old_param.name == "root", "with other parameters: %s, and the ones before: %s", tostring(pistol.bullet.props.FireBulletType), tostring(old.props.FireBulletType))
        pistol.o.props.FireBulletParam, pistol.bullet, pistol.param = old.at, old, old_param frames(3) check(old.props.FireBulletType == 3 and old_param.name == "vfx_muzzle1", "with the first ones again")
    end
    -- The player turns with the stick: everything goes around.
    look_from(18.2, 2.7, 30.5, -90, 15) face = Y(-90) frames(2) both_are("turned with the stick")
    look_from(20.5, 2.7, 31.8, 0, -10) face = Y(0) frames(2)
    -- The chest goes after the head when it turns a lot, or for a while.
    local function chest() local d = now.sr - now.sl return math.deg(math.atan(-d.z, d.x)) end
    moves = false
    head.pos, head.turn = centre * 1, facing * Y(80) wear() hand.l, hand.lq, hand.r, hand.rq = V3(-0.35, -0.3, 0.1), Y(80), V3(-0.3, -0.3, -0.2), Y(80) reach() frames(1)
    check(chest() > 25 and chest() < 60, "the chest does not go with the head: %.0f", chest()) frames(500) check(math.abs(chest() - 80) < 3, "the chest does not go after the head: %.0f", chest())
    head.turn = facing * Y(0) wear() frames(500) check(math.abs(chest()) < 3, "nor back: %.0f", chest())
    moves = true
    -- Too far for the arm: it stops on the way, but it still points where the hand does.
    hand.l, hand.lq, hand.r, hand.rq = V3(-0.2, -0.3, -0.35), Y(0), V3(0.2, -0.2, -1.2), Y(10) reach() frames(12)
    points(now.muzzle[2] * V3(0, 0, 1), Y(10) * V3(0, 0, -1), "out of reach, the gun") same((now.right[1] - now.sr):length(), 0.998 * ((now.er - now.sr):length() + (now.right[1] - now.er):length()), "out of reach, the arm", 5e-3)
    -- The gun is on the hand from the end, or from before: the same. Without that moment of the frame, almost the same.
    hand.r = V3(0.15, -0.25, -0.4) reach() stage = false frames(20) both_are("without the last moment", 3e-3) stage = true frames(5)
    -- The game moves the left arm after, or at the very end.
    fights = "late" frames(5) both_are("the game moves the arm") fights = "last" frames(5) both_are("the game moves the arm at the end") fights = "all" frames(5) both_are("the game moves all of it again") fights = false
    slides = V3(0.02, 0, 0.01) frames(5) both_are("the game moves its character late") slides = V3(0, 0, 0) frames(5) both_are("and not any more")
    check(twisted > 0.2, "no forearm has turned: %.2f", twisted)

    ---- The reticle goes where the gun points, at what it hits.
    hand.r, hand.rq = V3(0.15, -0.25, -0.4), Y(-20) * X(-5) reach() frames(10)
    local far = 4
    local function shoots_at() pistol.o.props.LaserSightTipPosition = now.muzzle[1] + now.muzzle[2] * V3(0, 0, far) end
    for _ = 1, 40 do frame() shoots_at() end
    local spot = now.muzzle[1] + now.muzzle[2] * V3(0, 0, 4)
    local function pixel(m, x, y) return V3(m[1] * x + m[5] * y + m[13], m[2] * x + m[6] * y + m[14], m[3] * x + m[7] * y + m[15]) end
    near(pixel(R.guis.Gui_Reticle[7], 960, 540), spot, "the reticle", 0.02)
    local size = (pixel(R.guis.Gui_Reticle[7], 1010, 540) - pixel(R.guis.Gui_Reticle[7], 910, 540)):length() / (spot - eyes()):length()
    same(size, 100 / 960 * math.tan(math.rad(25)) * 1.7777778, "the size of the reticle", 1e-3)
    local function reticle_far() return (pixel(R.guis.Gui_Reticle[7], 960, 540) - now.muzzle[1]):length() end
    far = 8 shoots_at() frame() shoots_at() frame() local d = reticle_far() check(d > 4.5 and d < 7.7, "the reticle jumps: %.1f", d) far = 100 for _ = 1, 40 do frame() shoots_at() end same(reticle_far(), 30, "the reticle is too far", 0.1)
    far = 0.3 for _ = 1, 40 do frame() shoots_at() end same(reticle_far(), 0.7, "the reticle is too near", 0.02)
    -- Each bullet is felt in the hand that shoots.
    local shaken = select(5, sim.doing()) frames(3) check(select(5, sim.doing()) == shaken, "it shakes for nothing") pistol.o.props.BulletNumber = 11 frames(2) check(select(5, sim.doing()) ~= shaken and select(4, sim.doing()) & 0xffffff == 0, "a shot is not felt")

    -- Guns that do not shoot by the hand: one that throws, and one that is not in it.
    local function by_the_camera(what, w)
        equipment.props.EquipWeapon = w.o.at frames(40)
        local p, q = M["via.Joint"].get_Position(main_go.transform.joints[1]), M["via.Joint"].get_Rotation(main_go.transform.joints[1])
        points(pixel(R.guis.Gui_Reticle[7], 960, 540) - p, q * V3(0, 0, -1), what .. ": the reticle") hand_is(what, "R", where(hand.r), nil)
    end
    by_the_camera("a grenade", thrower) shot("a grenade", thrower) check(sim.doing() & GUN == GUN, "with a grenade launcher, the trigger does not aim") check(thrower.bullet.props.FireBulletType == 0 and thrower.param.name == "root", "a grenade does not go as it did")
    by_the_camera("a gun that hangs", slung) shot("a gun that hangs", slung) check(said("the wp2000 hangs from spine_2: put away"), "it takes a gun that is not in the hand")
    equipment.props.EquipWeapon = pistol.o.at condition.props.IsAttack = true frames(20) both_are("shooting", 5e-3) condition.props.IsAttack = false

    ---- The left hand near the gun takes it, and lets go of it.
    local pistol_two, from = V3(-0.04, -0.02, -0.02), #lines
    hand.r = V3(0.1, -0.42, -0.3)
    local function near_hand() return (now.wrist[1] + now.wrist[2] * FINGERS.L * 0.09 - where(hand.l)):length() < 5e-3 end
    local function smooth_turn(what) -- of the long gun
        local most, all, from = 0, 0, now.long[2] * V3(0, 0, 1)
        for _ = 1, 12 do local was = now.long[2] * V3(0, 0, 1) frame() most = math.max(most, angle(now.long[2] * V3(0, 0, 1), was)) end
        all = angle(now.long[2] * V3(0, 0, 1), from) check(all > 5 and most < 0.35 * all, "%s: it turns %.1f degrees at once of %.1f", what, most, all)
    end
    hand.l, hand.lq = V3(-0.3, -0.4, -0.2), Y(0) reach() frames(60) check(sim.doing() & (HOLD | AIM) == 0, "it takes the gun from afar") both_are("the gun in one hand")
    local function on_gun() return now.right[1] + now.right[2] * R_.wrist.turn_first:inverse() * held_at end -- where the game has it
    local function to_gun() hand.l = face:inverse() * (on_gun() + now.right[2] * held_turn * FINGERS.L * 0.09 - where(V3(0, 0, 0))) end
    -- Nobody has seen yet where that hand goes on this gun: with the left one near, the character aims, and it takes it.
    hand.l = hand.r + V3(-0.08, -0.05, -0.05) reach() frames(20) local on = select(4, sim.doing())
    check(sim.doing() & (HOLD | AIM) == HOLD | AIM and near_hand(), "near a gun that it does not know, it does not aim: %d", sim.doing())
    two = pistol_two condition.props.IsHold, condition.props.EnableAttack = true, true frames(30) check(sim.doing() & READY == READY and near_hand(), "it takes the gun before it knows where")
    to_gun() reach() frames(30) check(sim.doing() & (HOLD | AIM) == HOLD, "it does not take the gun, or goes on asking to aim: %d", sim.doing()) check(select(4, sim.doing()) ~= on and select(4, sim.doing()) & 0xffffff ~= 0, "and it is not felt")
    check(said("wp0000 with both hands: the left palm at", from) and said("the left hand takes the wp0000", from), "it does not say that it takes the gun")
    local function on_it(what) near(now.wrist[1], on_gun(), what, 5e-3) points(now.muzzle[2] * V3(0, 0, 1), face * hand.rq * V3(0, 0, -1), what .. ", the gun", 0.6) end
    on_it("the left hand on the gun")
    pistol.o.props.BulletNumber = 10 local _, _, _, one, other = sim.doing() frames(2) check(select(4, sim.doing()) ~= one and select(5, sim.doing()) ~= other, "a shot with both hands is not felt in both")
    -- The game does not aim any more: the hand is still there, with its fingers around the gun. Away from it, they are the game's.
    local had, had_turn = held_at, held_turn
    local function kept(what)
        near(now.wrist[1], now.right[1] + now.right[2] * R_.wrist.turn_first:inverse() * had, what, 5e-3)
        same_turn(now.wrist[2]:normalized(), (now.right[2] * had_turn):normalized(), what .. ", its turn", 1e-4)
        points(now.muzzle[2] * V3(0, 0, 1), face * hand.rq * V3(0, 0, -1), what .. ", the gun", 0.6)
    end
    local function fingers(what, bent) for i, q in ipairs(now.fingers) do same_turn(q, (L.fingers[i].props.BaseLocalRotation * X(bent)):normalized(), what .. ": the fingers") end end
    frames(40) fingers("aiming", 60) two, condition.props.IsHold, condition.props.EnableAttack = nil, false, false frames(60)
    check(sim.doing() & (HOLD | READY | AIM) == HOLD, "with the gun down it lets go of it: %d", sim.doing()) kept("the left hand on the gun, that is down") fingers("the left hand on the gun", 60)
    hand.r, hand.l = hand.r + V3(0.05, 0.03, 0.1), hand.l + V3(0.05, 0.03, 0.1) reach() frames(12) kept("the gun somewhere else, with both hands")
    local taken = hand.l * 1
    hand.l = taken + V3(-0.2, 0, 0) reach() frames(20) check(sim.doing() & HOLD == HOLD, "it lets go of the gun too soon") kept("a bit away from it")
    hand.l = taken + V3(-0.3, 0, 0) reach() frames(20) check(sim.doing() & HOLD == 0 and near_hand(), "it does not let go of the gun") fingers("away from the gun", 10) check(said("the left hand lets go of the wp0000", from), "it does not say that it lets go of it")
    -- It takes it again by itself, without aiming; with its grip pressed, it stays on it.
    hand.l = taken + V3(-0.2, 0, 0) reach() frames(20) check(sim.doing() & HOLD == HOLD and near_hand(), "its grip is not for the gun, or it takes it from too far") hand.l = taken + V3(-0.1, 0, 0) reach() frames(10) check(near_hand(), "it takes the gun as soon as it is near") frames(35) kept("taken again") check(sim.doing() & AIM == 0, "it aims to take a gun that it knows")
    sim.pad(GRIP) frames(2) hand.l = taken + V3(-0.45, 0, 0) reach() frames(20) kept("with the grip") sim.pad(0) frames(20) check(sim.doing() & HOLD == 0 and near_hand(), "without the grip, it does not let go of it")
    sim.pad(GRIP) frames(2) hand.l = taken + V3(-0.3, 0, 0) reach() frames(20) check(sim.doing() & HOLD == 0 and near_hand(), "a grip from before takes it") sim.pad(0) hand.l = taken + V3(-0.21, 0, 0) reach() frames(20) check(near_hand(), "taken from too far") sim.pad(GRIP) frames(20) kept("taken with the grip") hand.l = taken + V3(-0.7, 0, 0) reach() frames(20) check(sim.doing() & HOLD == 0 and near_hand(), "the grip holds from anywhere") sim.pad(0)
    -- Out of sight it stays on it, and with a reload in between too.
    hand.l = taken * 1 reach() frames(20) hand.left = false reach() frames(80) kept("the left hand is not seen") hand.left = true reach() frames(20) kept("it is seen again")
    condition.props.IsReload, two, grasp = true, V3(-0.12, -0.1, 0.03), 35 frames(20) on_it("in a reload") fingers("in a reload", 35) condition.props.IsReload, two, grasp = false, nil, 60 hand.l = taken + V3(-0.2, 0, 0) reach() frames(20) kept("after a reload")
    hand.l = V3(-0.3, -0.3, -0.2) reach() frames(20) check(near_hand() and sim.doing() & HOLD == 0, "away from the gun")
    -- With the gun up to the eyes the character aims, and not with it down, or if the player wants a button for that.
    local function aims(what, yes, k) reach() frames(k or 40) check(sim.doing() & AIM == (yes and AIM or 0), "%s: it aims, or it does not: %d", what, sim.doing()) end
    aims("down", false) hand.r = V3(0.05, -0.2, -0.45) aims("at once", false, 4) aims("up", true, 6) hand.r = V3(0.05, -0.33, -0.45) aims("a bit lower", true) hand.r = V3(0.05, -0.42, -0.4) aims("only for a moment", true, 20) aims("lower", false, 20)
    hand.r = V3(0.05, -0.33, -0.45) aims("not so high", false) hand.r, hand.rq = V3(0.05, -0.2, -0.45), Y(35) aims("up, to a side", false) hand.rq = Y(15) aims("up, almost ahead", true) hand.rq = Y(35) aims("up, and to a side", true) hand.rq = Y(50) aims("too far to a side", false)
    hand.r, hand.rq = V3(0.1, -0.25, -0.3), Y(0)
    two, condition.props.IsHold = pistol_two, true reach() frames(40)
    -- A long gun goes from one hand to the other.
    equipment.props.EquipWeapon = shotgun.o.at two = V3(-0.32, -0.02, 0.02)
    hand.r, hand.rq = V3(0.05, -0.3, -0.12), Y(0) reach() frames(60)
    check(shotgun.bullet.props.FireBulletType == 3 and sim.doing() & HOLD == 0, "the shotgun") points(now.long[2] * V3(0, 0, 1), V3(0, 0, -1), "the shotgun with one hand") shot("the shotgun", shotgun, "long") shot("the pistol, that is not in the hand", pistol)
    to_gun() reach() frames(20) check(sim.doing() & HOLD == HOLD, "it does not take the shotgun")
    local was = now.long[2] * V3(0, 0, 1)
    hand.l = hand.l + V3(0.12, 0.08, 0) reach() frames(20) check(sim.doing() & HOLD == HOLD, "it lets go of the shotgun")
    local moved = now.long[2] * V3(0, 0, 1)
    check(moved.x > was.x + 0.15 and moved.y > was.y + 0.1, "the shotgun does not go with the left hand: %s, %s", tostring(was), tostring(moved))
    hand.l = hand.l + V3(-0.7, 0, 0) reach() smooth_turn("letting go of the shotgun") frames(20) check(sim.doing() & HOLD == 0, "it does not let go of the shotgun") points(now.long[2] * V3(0, 0, 1), V3(0, 0, -1), "the shotgun with one hand again")
    -- While it reloads, the left hand does it, wherever the player's is.
    hand.r = V3(-0.05, -0.3, -0.12) reach() condition.props.IsReload, loose = true, X(50) frames(20) near(now.wrist[1], on_gun(), "the left hand does not reload", 5e-3) condition.props.IsReload, loose = false, Y(0)
    frames(2) points(now.long[2] * V3(0, 0, 1), V3(0, 0, -1), "the shotgun after it was reloaded")
    hand.left = false reach() frames(80) near(now.wrist[1], on_gun(), "aiming, a left hand that is not seen goes to the gun", 5e-3) hand.left = true
    condition.props.IsHold, two = false, nil equipment.props.EquipWeapon = pistol.o.at
    hand.l, hand.lq, hand.r, hand.rq = V3(-0.2, -0.3, -0.35), Y(0), V3(0.15, -0.25, -0.4), Y(0) reach() frames(60) both_are("with the pistol again")

    ---- A gun whose top is not the one of all the others: it is, until the game aims with it.
    from, t = #lines, 1745 equipment.props.EquipWeapon = tilted.o.at frames(60) -- from one moment of its movement: in some others, two of its sides are up as much
    local function is_up(what, side) points(now.tilted[2] * V3(0, 0, 1), V3(0, 0, -1), what .. ", its front") points(now.tilted[2] * side, V3(0, 1, 0), what .. ", its top", 0.6) end
    is_up("before it aims with it", V3(0, 1, 0)) check(said("the wp3000", from) and said("its top is +y as in the others", from), "it does not say which is its top")
    two, condition.props.IsHold = pistol_two, true frames(75) is_up("before it is sure", V3(0, 1, 0))
    local most, all, first = 0, 0, now.tilted[2] * V3(1, 0, 0)
    for _ = 1, 40 do local was = now.tilted[2] * V3(1, 0, 0) frame() most, all = math.max(most, angle(was, now.tilted[2] * V3(1, 0, 0))), angle(first, now.tilted[2] * V3(1, 0, 0)) end
    check(all > 80 and most < 30, "it is put straight at once, or not at all: %.1f degrees, %.1f in one frame", all, most) is_up("aiming with it", V3(1, 0, 0)) check(said("its top is +x as the game aims", from), "it does not say that it was not its top")
    two, condition.props.IsHold = nil, false frames(60) is_up("not any more", V3(1, 0, 0)) equipment.props.EquipWeapon = pistol.o.at frames(60) both_are("with the pistol, that was straight") equipment.props.EquipWeapon = tilted.o.at frames(30) is_up("with that one again", V3(1, 0, 0)) equipment.props.EquipWeapon = pistol.o.at frames(60)
    -- One that is for one hand: the game has the left one away from it.
    local single = gun("wp5000", V3(0, 0.05, 0.4), 0, {})
    from = #lines equipment.props.EquipWeapon = single.o.at two, condition.props.IsHold = V3(0.03, -0.3, -0.12), true frames(60) check(said("the left palm at", from) and said("it is for one hand", from), "it does not say that it is for one hand")
    to_gun() reach() frames(20) check(sim.doing() & HOLD == 0 and near_hand(), "it takes with both hands a gun for one") two, condition.props.IsHold = nil, false
    hand.l, hand.lq = V3(-0.2, -0.3, -0.35), Y(0) reach() equipment.props.EquipWeapon = pistol.o.at frames(60) both_are("the pistol, after the one for one hand")

    ---- A gun is straight from the first moment in which it is seen, while the character still takes it out, and it is on the hand for what
    ---- the game does with it before the end of the frame: its shells, its laser.
    local function straight(what, w, turn, most) -- turn: from its own axes to where its front is +z and its top +y
        local at = now.guns[w][3] points(at[2] * (turn or Y(0)) * V3(0, 0, 1), face * hand.rq * V3(0, 0, -1), what .. ", its front", most) points(at[2] * (turn or Y(0)) * V3(0, 1, 0), face * hand.rq * V3(0, 1, 0), what .. ", its top", most)
        near(late[1], now.guns[w][1], what .. ", before the end of the frame", 1e-3) same_turn(late[2], now.guns[w][2], what .. ", its turn before the end of the frame")
    end
    local fresh = gun("wp2200", V3(0, 0.04, 0.3), 0, { front = 20, roll = 12, own = X(-50) })
    hand.rq = Y(-12) * X(15) * Z(10) reach() frames(10)
    from = #lines fresh.put_away, condition.props.IsChangeWeapon = true, true equipment.props.EquipWeapon = fresh.o.at frames(5) check(not said("the wp2200, as it comes out", from), "it is not in the hand yet") fresh.put_away = false
    for k = 1, 20 do loose = X(60 - 3 * k) * Y(2 * k) frame() straight("taken out, " .. k, fresh) end check(said("the wp2200 hangs from r_weapon", from) and said("the wp2200, as it comes out", from) and said("the wp2200 is made of: root 0 0 0, vfx_muzzle1 0 -20 22, Magazine 0 -2 -6; its magazine: Magazine", from), "it does not say how the gun is held")
    loose, condition.props.IsChangeWeapon = Y(0), false frames(1) straight("out", fresh, nil, 1) frames(20) straight("a while after", fresh) shot("a new gun", fresh, true)
    equipment.props.EquipWeapon = pistol.o.at frames(20) condition.props.IsChangeWeapon, loose = true, X(30) equipment.props.EquipWeapon = fresh.o.at frame() straight("another time, at once", fresh) loose, condition.props.IsChangeWeapon = Y(0), false frame() straight("another time", fresh)
    -- Another one of its kind is held like it, even if it comes out in the middle of something.
    do local wrist, twin = now.right[2] * 1, gun("wp2200", V3(0, 0.04, 0.3), 0, { front = 20, roll = 12, own = X(-50) }) equipment.props.EquipWeapon = pistol.o.at frames(20) condition.props.IsChangeWeapon, loose = true, X(30) equipment.props.EquipWeapon = twin.o.at frames(2) same_turn(now.right[2]:normalized(), wrist:normalized(), "another of its kind, the hand", 2e-3) loose, condition.props.IsChangeWeapon = Y(0), false frame() straight("another of its kind", twin) end
    -- One that is far from the wrist and does not go where the fingers do: the same.
    from = #lines equipment.props.EquipWeapon = launcher.o.at frame() straight("the launcher", launcher) frames(30) straight("the launcher, after a while", launcher) shot("the launcher", launcher, true) check(not said("is not held by the hand", from) and sim.doing() & GUN == GUN, "the launcher is not held by the hand")
    condition.props.IsReload, loose = true, X(35) frames(10) condition.props.IsReload, loose = false, Y(0) frame() straight("the launcher, loaded", launcher)
    -- With the four directions: the character does not do anything for it, and in the next frame the gun is in the hand, as it is always held.
    do
        local function ask(w, late) asked_for = function() wants(w, late) end end
        local function as_held(w) return { now.right[2]:inverse() * (now.guns[w][1] - now.right[1]), (now.right[2]:inverse() * now.guns[w][2]):normalized(), now.grip } end
        local function same_as(what, w, how, most) local a = as_held(w) near(a[1], how[1], what .. ": where it is in the hand", most) same_turn(a[2], how[2], what .. ": how it is turned in the hand", most) for i, q in ipairs(how[3]) do same_turn(a[3][i], q, what .. ": a finger", most) end end
        equipment.props.EquipWeapon = fresh.o.at frames(80) local small = as_held(fresh) equipment.props.EquipWeapon = pistol.o.at frames(80) local first = as_held(pistol)
        local function changed(what, w) check(equipment.props.EquipWeapon == (w and w.o.at) and not equipment.waits and not changing and not count.orders, "%s: it is not another gun at once: %s, %s", what, tostring(equipment.waits), tostring(count.orders)) end
        from = #lines ask(fresh) frame() changed("a direction", fresh) check(said("another gun at once, 0 frames after it was asked for: wp2200", from), "it does not say that it is another gun") frame() straight("another gun", fresh) same_as("another gun", fresh, small)
        for k = 1, 60 do frame() same_as("another gun, " .. k, fresh, small) end ask(nil) frame() changed("nothing", nil) frame() hand_is("nothing in the hand", "R", where(hand.r)) ask(pistol) frame() changed("from nothing", pistol) frame() both_are("from nothing") same_as("from nothing", pistol, first)
        -- One that the game still has to make: the character begins to move, but what is in the hand is as always, before and after.
        ask(fresh, true) frames(3) check(changing and equipment.props.EquipWeapon == pistol.o.at, "it is changed for one that does not exist yet") for k = 1, 10 do frame() both_are("until it is made, " .. k) same_as("until it is made, " .. k, pistol, first) end
        equipment.props.MainWeapon = fresh.o.at frame() check(equipment.props.EquipWeapon == fresh.o.at and changing, "once it is made, it is not in the hand") frame() for k = 1, 60 do frame() straight("while the character moves, " .. k, fresh) same_as("while the character moves, " .. k, fresh, small) end check(not changing and count.orders == 1, "the character does it more than once")
        -- One that they have not held yet, with all of that: as the last one, until the character stops.
        local unknown = gun("wp2300", V3(0, 0.04, 0.3), 0, { front = 10, roll = 12 }) ask(unknown, true) frames(3) equipment.props.MainWeapon = unknown.o.at frames(2) local at = as_held(unknown) for k = 1, 50 do frame() straight("one that is new, " .. k, unknown) same_as("one that is new, " .. k, unknown, at) end
        local most = 0 for k = 1, 60 do local was = as_held(unknown)[1] frame() straight("one that is new, at rest, " .. k, unknown, nil, 3) most = math.max(most, (as_held(unknown)[1] - was):length()) end check(most < 0.01, "it jumps in the hand: %.3f m", most) check(not changing and count.orders == 2, "how many times the character does it: %s", tostring(count.orders))
        -- The character can have it in any other way: the gun does not go with them, nor if the game moves them twice in a frame.
        ask(fresh) frame() loose = X(30) for k = 1, 150 do frame() same_as("in another way, " .. k, fresh, small) end
        -- How it goes in the hand is how they have it when they aim. It gets there little by little, and it stays when they do not any more.
        do
            condition.props.IsHold = true for k = 1, 36 do frame() same_as("about to aim, " .. k, fresh, { small[1], small[2], {} }) end
            local most, all, from = 0, 0, as_held(fresh)[2] for k = 1, 44 do local was = as_held(fresh)[2] frame() most, all = math.max(most, 2 * angle(as_held(fresh)[2], was)), 2 * angle(as_held(fresh)[2], from) end check(all > 25 and most < 8, "it goes to where they aim with it: %.1f degrees in all, %.1f in one frame", all, most) straight("as they aim", fresh)
            local aimed = as_held(fresh) condition.props.IsHold, loose = false, Y(0) for k = 1, 60 do frame() same_as("they do not aim any more, " .. k, fresh, { aimed[1], aimed[2], {} }) end condition.props.IsHold = true frames(200) condition.props.IsHold = false frames(20) for i, x in ipairs(as_held(fresh)) do if i < 3 then small[i] = x end end
        end
        loose = Y(0) frames(60) fights = "all" ask(pistol) frame() loose = X(30) for k = 1, 20 do frame() same_as("moved twice in a frame, " .. k, pistol, first) end fights, loose = false, Y(0) frames(60)
        -- One that is never made: it is the character who does it. And so it is with what the game does not give to the player, in a reload, with the knife, and in third person.
        ask(fresh, true) frames(2) equipment.props.MainWeapon = nil frames(70) check(equipment.props.EquipWeapon == nil and count.orders == 3, "one that never comes: %s", tostring(count.orders)) wants(pistol) frames(3) check(equipment.props.EquipWeapon == pistol.o.at, "nor the next one") frames(60)
        local function by_the_game(what, begins, ends) begins() ask(fresh) frames(2) check(equipment.props.EquipWeapon ~= fresh.o.at and equipment.waits, "%s: the gun is changed", what) ends() frames(3) check(equipment.props.EquipWeapon == fresh.o.at, "%s: and then it is not", what) frames(70) ask(pistol) frames(5) check(equipment.props.EquipWeapon == pistol.o.at, "%s: nor back", what) frames(60) end
        for _, k in ipairs({ "IsReload", "IsJack", "IsEvent", "IsAttack", "IsPumpAction", "IsChangeBullet", "IsKnifeAction", "IsSupportHold" }) do by_the_game(k, function() condition.props[k] = true frames(2) end, function() condition.props[k] = false end) end
        by_the_game("forced", function() equipment.forced = BARE + 9 end, function() equipment.forced = nil end)
        by_the_game("with the knife", function() equipment.props.SubWeapon, equipment.props.EquipWeapon = knife.o.at, knife.o.at frames(5) end, function() equipment.props.SubWeapon = nil end)
        local many = count.orders cam_system.props.BusyCameraType = KIND.ACTION frames(5) ask(fresh) frames(20) check(count.orders == many + 1 and equipment.props.EquipWeapon == pistol.o.at, "in third person, it is not the character who does it") frames(50) check(equipment.props.EquipWeapon == fresh.o.at, "nor at all") cam_system.props.BusyCameraType = KIND.PLAYER frames(30)
        hand.right = false reach() frames(60) many = count.orders ask(pistol) frames(20) check(count.orders == many + 1 and equipment.props.EquipWeapon == fresh.o.at, "without a hand, it is not the character who does it") frames(50) hand.right = true reach() frames(60) both_are("with the pistol, after all that")
        fail = "updateEquip" from = #lines ask(fresh) frames(2) fail = nil check(said("ERROR another gun", from), "it does not say that it could not") frames(70) check(equipment.props.EquipWeapon == fresh.o.at, "without that, the character does not do it") ask(pistol) frames(70)
    end
    -- One whose muzzle has another front: until the game aims with it, nobody knows.
    equipment.props.EquipWeapon = odd.o.at frames(10) points(now.guns[odd][3][2] * V3(0, 0, 1), face * hand.rq * V3(0, 0, -1), "an odd gun, at first")
    two, condition.props.IsHold = pistol_two, true at_work = function() -- the game aims to where its camera looks
        local q, h = select(2, world(R_.weapon)), odd.hangs.fields
        if not h.set then h.set, h.OfsetRotation = true, (q:inverse() * Y(180)):normalized() seat(odd) end
    end
    from = #lines frames(120) straight("an odd gun, once it aims", odd, other_way, 5) shot("an odd gun", odd, true, other_way) check(said("its front is +x", from), "it does not say that it has another front")
    two, condition.props.IsHold, at_work = nil, false, nil frames(60) straight("an odd gun, down", odd, other_way, 5) equipment.props.EquipWeapon = pistol.o.at frames(30)

    ---- The flash comes out where the gun is seen: the game makes it while the gun is in the hand of its own animation.
    local function flash(what, w, by_the_hand)
        local at, was, after, here, still, moved
        frame() at = now.guns[w]
        at_work = function()
            local g, its = w.go.transform, everything[equipment.props.EquipWeapon].go.transform
            still = its.pos * 1
            was = { g.pos * 1, g.turn * 1 }
            call_hooked("app.ropeway.implement.Gun", "executeFire", w.o, function() here, moved = { g.pos * 1, g.turn * 1 }, (its.pos - still):length() sim.aim(w.o.at, cp, cq, "shot") end)
            after = { g.pos * 1, g.turn * 1 }
        end
        frame() at_work = nil
        near(here[1], (by_the_hand and at or was)[1], what .. ": the place of the flash", 1e-5) same_turn(here[2], (by_the_hand and at or was)[2], what .. ": the turn of the flash")
        near(after[1], was[1], what .. ": the gun after the flash", 1e-5) same_turn(after[2], was[2], what .. ": the turn of the gun after the flash") check(not by_the_hand or (at[1] - was[1]):length() > 0.05, "%s: the flash proves nothing", what) check(by_the_hand or moved == 0, "%s: the gun in the hand moves", what)
    end
    from = #lines flash("the pistol", pistol, true) check(said("by the hand, 0.00 m from where the gun ends and 0.0 degrees from where it points; the flash, from the gun", from), "it does not say where the flash was") flash("the gun of somebody else", shotgun, false)
    hand.right = false reach() frames(60) flash("the right hand is not seen", pistol, false) hand.right = true reach() frames(20)
    equipment.props.EquipWeapon = thrower.o.at frames(5) flash("a grenade", thrower, false) equipment.props.EquipWeapon = pistol.o.at frames(20)

    ---- Ammunition by hand: the left grip at the belt takes it, and near the gun it goes in. The gun does the rest by itself, faster.
    local BELT, by_gun = V3(-0.12, -0.62, -0.05), nil
    hand.r, hand.rq, hand.l, hand.lq = V3(0.12, -0.3, -0.35), Y(0), V3(-0.25, -0.35, -0.3), Y(0) by_gun = hand.r + V3(-0.05, -0.08, 0)
    local function felt(k) return select(k, sim.doing()) end
    local function to_belt(what) hand.l = BELT * 1 reach() frames(4) end
    local function take() local was = felt(4) sim.pad(GRIP) frames(3) return felt(4) ~= was end
    local function bring() hand.l = by_gun * 1 reach() frames(2) end
    local function away() sim.pad(0) hand.l = V3(-0.3, -0.3, -0.35) reach() frames(10) end
    pistol.room, pistol.loads, pistol.o.props.BulletNumber = 0, 0, 12 away() to_belt() check(sim.doing() & HOLD == HOLD, "with a full gun, the grip at the belt takes the knife out") from = #lines take() check(said("the left hand finds no ammunition for this gun", from) and sim.doing() & HOLD == HOLD, "it takes ammunition with a full gun") bring() frames(30) check(pistol.loads == 0 and not pistol.direct, "a full gun is loaded") away()
    pistol.room = 5 check(sim.doing() & HOLD == 0, "far from the belt, the grip is for ammunition") local was = felt(4) to_belt() frames(16) check(sim.doing() & HOLD == HOLD and felt(4) ~= was, "at the belt, the grip is not for ammunition: %d", sim.doing())
    from = #lines check(take() and said("the left hand takes ammunition: there is room for 5", from), "it does not take the ammunition") hand.l = hand.l + V3(0, 0.03, 0) reach() frames(5) check(pistol.loads == 0, "it goes in at the belt")
    local its_place, its_turn = pistol.magazine.pos * 1, pistol.magazine.turn * 1 -- in the hand, as the right one has the gun, but in a mirror: and after the frame, in the gun
    local function mirrored(v) return V3(-v.y, v.z, v.x) end -- the right hand as the arms were made, with the fingers to -x, the thumb to +z and the palm to -y: to the left one as the player has it, to -z, +y and +x
    local as_held = vr.facing(V3(-1, 0, 0), V3(0, 0, 1)) * X(-pistol.front) * Z(pistol.roll) as_held = vr.facing(mirrored(as_held * V3(0, 0, 1)), mirrored(as_held * V3(0, 1, 0)))
    hand.lq = Y(30) * X(-20) reach() frames(5) near(now.guns[pistol][4][1], where(hand.l) + face * hand.lq * (V3(0, 0, 0.09) + mirrored(V3(-0.08, -0.02, 0.01))), "the magazine in the hand", 2e-3)
    same_turn(now.guns[pistol][4][2]:normalized(), (face * hand.lq * as_held * X(-10) * Y(70)):normalized(), "how the magazine is in the hand", 1e-3)
    near(pistol.magazine.pos, its_place, "after the frame, the magazine", 1e-5) same_turn(pistol.magazine.turn, its_turn, "after the frame, how the magazine is") hand.lq = Y(0) reach()
    sim.pad(0) frames(2) bring() frames(30) check(pistol.loads == 0 and not pistol.direct and pistol.room == 5, "it goes in after the hand let go of it") near(now.guns[pistol][4][1], now.guns[pistol][1] + now.guns[pistol][2] * its_place, "the magazine is not in the gun", 1e-5) away()
    to_belt() take() from = #lines sim.pad(GRIP, 0, 0, false, true) frames(3) check(not said("the player wants the flashlight", from) and not condition.props.TakeFlashLight, "the finger of a hand with ammunition is for the flashlight") away()
    -- All of it.
    to_belt() take() was = felt(4) local right_was = felt(5) bring() check(pistol.loads == 1 and pistol.motion.speed == 3 and felt(4) ~= was and felt(5) ~= right_was, "it does not go in: %s times, %s times faster", tostring(pistol.loads), tostring(pistol.motion.speed)) check(count.requestReload < 12, "it asks %d times", count.requestReload)
    from = #lines frames(20) check(pistol.o.props.BulletNumber == 17 and pistol.room == 0 and pistol.motion.speed == 1.5, "loaded: %d bullets, %s times faster", pistol.o.props.BulletNumber, tostring(pistol.motion.speed)) frames(50) check(pistol.motion.speed == 1 and pistol.tree.node == "Idle" and pistol.loads == 1 and not pistol.direct and said("the wp0000 loads: 5 more in it", from), "it does not end: %s", tostring(pistol.motion.speed)) away() both_are("after it was loaded")
    -- A gun that looks later in the frame, and one that is at something else for a moment.
    for _, what in ipairs({ "later", "busy", "of another name" }) do pistol.room, pistol.loads, pistol.later, pistol.busy, pistol.its_name = 2, 0, what == "later" or nil, what == "busy" and 40 or nil, what == "of another name" and "Load" or nil to_belt() take() bring() frames(130) check(pistol.loads == 1 and not pistol.direct and pistol.room == 0, "%s: it loads %d times, %s by us", what, pistol.loads, tostring(pistol.direct)) check(pistol.motion.speed == 1, "%s: it goes on faster", what) pistol.later, pistol.busy, pistol.its_name = nil, nil, nil away() end pistol.loads, pistol.o.props.BulletNumber = 1, 17
    -- With the gun down there too, next to it the grip is for the gun.
    local single = gun("wp5000", V3(0, 0.05, 0.4), 0, {}) single.room, single.loads = 5, 0 equipment.props.EquipWeapon = single.o.at hand.r = V3(0.05, -0.5, -0.05) frames(30) from = #lines
    hand.l = hand.r + V3(-0.21, -0.02, -0.1) reach() frames(5) take() check(said("the left hand closes near the belt", from) and not said("takes ammunition", from), "next to the gun, it takes ammunition") sim.pad(0) hand.l = hand.r + V3(-0.3, -0.02, -0.1) reach() frames(16) take() check(said("the left hand takes ammunition", from), "away from the gun, it does not take ammunition") away() equipment.props.EquipWeapon, hand.r = pistol.o.at, V3(0.12, -0.3, -0.35) reach() frames(40)
    -- A gun that does not do it by itself, or that does nothing with it: it is put in. One that is put away in the middle goes on as it was.
    pistol.room, pistol.deaf, from = 3, true, #lines to_belt() take() bring() frames(70) check(pistol.o.props.BulletNumber == 20 and pistol.direct == 1 and pistol.loads == 1 and pistol.motion.speed == 1 and said("the wp0000 does not do it by itself: 3 more in it", from), "a gun that does not listen: %d", pistol.o.props.BulletNumber) pistol.deaf = false away()
    pistol.room, pistol.empty_handed = 2, true to_belt() take() bring() frames(80) check(pistol.o.props.BulletNumber == 22 and pistol.direct == 2 and pistol.motion.speed == 1, "a gun that loads nothing: %d", pistol.o.props.BulletNumber) pistol.empty_handed = false away()
    pistol.room = 4 to_belt() take() bring() check(pistol.motion.speed == 3, "it does not begin") equipment.props.EquipWeapon = fresh.o.at frames(3) check(pistol.motion.speed == 1, "put away, it goes on faster") equipment.props.EquipWeapon = pistol.o.at frames(60) away()
    pistol.room = 4 to_belt() take() bring() condition.props.IsReload = true frames(3) check(pistol.motion.speed == 1, "with the reload of the game, it goes on faster") condition.props.IsReload = false frames(60) away()
    pistol.room = 4 to_belt() take() bring() check(pistol.motion.speed == 3, "it does not begin again") hand.left, hand.right = false, false reach() frames(60) check(pistol.motion.speed == 1, "without hands, it goes on faster") hand.left, hand.right = true, true reach() frames(30) away()
    -- One by one, until the player shoots.
    shotgun.one_by_one, shotgun.room, shotgun.o.props.BulletNumber = true, 6, 0 equipment.props.EquipWeapon = shotgun.o.at frames(40) to_belt() take() bring() frames(16) check(shotgun.o.props.BulletNumber == 1 and shotgun.motion.speed == 1.5, "one by one: %d", shotgun.o.props.BulletNumber) frames(56) check(shotgun.o.props.BulletNumber == 3, "one by one, a while after: %d", shotgun.o.props.BulletNumber)
    away() frames(200) check(shotgun.o.props.BulletNumber == 6 and shotgun.loads == 1 and shotgun.motion.speed == 1, "one by one, all: %d, asked %d times", shotgun.o.props.BulletNumber, shotgun.loads) shotgun.one_by_one, shotgun.room, shotgun.o.props.BulletNumber, shotgun.loads, from = "each", 3, 0, 0, #lines to_belt() take() bring() away() frames(140)
    check(shotgun.o.props.BulletNumber == 3 and shotgun.loads == 3 and shotgun.motion.speed == 1 and not shotgun.direct and said("the wp1000 loads: 3 more in it", from), "one each time: %d, asked %d times", shotgun.o.props.BulletNumber, shotgun.loads) shotgun.one_by_one, shotgun.room, shotgun.o.props.BulletNumber = true, 6, 0 to_belt() take() bring() frames(72)
    condition.props.IsAttack = true frames(5) check(shotgun.enough == 1, "it does not stop to shoot: %d", shotgun.enough) frames(30) condition.props.IsAttack = false frames(10) check(shotgun.o.props.BulletNumber == 4 and shotgun.motion.speed == 1, "it goes on after a shot: %d", shotgun.o.props.BulletNumber) away() equipment.props.EquipWeapon = pistol.o.at frames(40)
    -- The hand that is on the gun does not take it, nor the one that has closed before it gets to the belt.
    pistol.room, pistol.loads, from = 4, 0, #lines hand.r = V3(0, -0.5, -0.12) reach() condition.props.IsHold, two = true, pistol_two frames(20) to_gun() reach() frames(20) check(sim.doing() & HOLD == HOLD and hand.l.y < -0.5, "it does not take the gun at the belt") take() frames(10) check(not said("takes ammunition", from) and sim.doing() & HOLD == HOLD, "with the hand on the gun, it takes ammunition") condition.props.IsHold, two = false, nil away()
    hand.r = V3(0.12, -0.3, -0.35) reach() sim.pad(GRIP) frames(5) from = #lines to_belt() frames(20) check(not said("takes ammunition", from), "a closed hand takes ammunition") bring() frames(20) check(pistol.loads == 0, "a closed hand loads") away()

    ---- The knife: the player's arms, and it cuts when it moves fast. Each time that it turns back is another cut.
    local function active(own) return call_hooked("app.ropeway.survivor.Equipment", "checkActiveMeleeAttack", equipment, function() return own or 0xffffffff end) & 0xffffffff end
    local function slash(what, by, k) -- -> in how many frames it cuts, and how many times it begins
        local cuts, begins, was = 0, 0, false
        for _ = 1, k do
            hand.r = hand.r + by reach() frame()
            local yes = active() == 0
            cuts, begins, was = cuts + (yes and 1 or 0), begins + (yes and not was and 1 or 0), yes
        end
        return cuts, begins
    end
    sim.pad(0) equipment.props.SubWeapon = knife.o.at hand.r = V3(0.15, -0.25, -0.4) reach() frames(10) check(active() == 0xffffffff, "without the knife, it cuts") both_are("with the gun, before the knife")
    condition.props.IsSupportHold = true frames(10) check(sim.doing() & HANDS == HANDS, "as the knife comes out, the arms are the game's") both_are("as the knife comes out") condition.props.IsSupportHold = false
    sim.pad(GRIP) condition.props.IsKnifeAction, condition.props.IsSupportHold = true, true equipment.props.EquipWeapon = knife.o.at frames(2) hand_is("the knife, at once", "R", where(hand.r), V3(0, 0, -1), V3(0, 1, 0)) hand_is("the knife, at once, left", "L", where(hand.l), V3(0, 0, -1), V3(0, 1, 0))
    check(sim.doing() & (HANDS | HOLD | GUN | AIM) == HANDS, "with the knife, what it is doing: %d", sim.doing()) near(late[1], now.guns[knife][1], "the knife, before the end of the frame", 1e-4) same_turn(late[2], now.guns[knife][2], "the turn of the knife, before the end of the frame")
    local cuts, begins = slash("slowly", V3(-0.008, 0, 0), 20) check(cuts == 0 and active() == 0xffffffff, "it cuts when it moves slowly") from = #lines
    was = felt(5) cuts, begins = slash("fast", V3(0.035, 0.01, 0), 10) check(cuts >= 7 and begins == 1 and felt(5) ~= was and said("the wp4500 cuts, at 3.", from), "it does not cut: in %d frames, %d times", cuts, begins) check(active(3) == 3, "the blow of the game is another one")
    cuts, begins = slash("back", V3(-0.035, -0.01, 0), 10) check(begins == 1 and cuts >= 6 and cuts <= 9, "back, it is not another cut: in %d frames, %d times", cuts, begins) cuts = slash("stopped", V3(0, 0, 0), 12) check(cuts > 2 and cuts < 8 and active() == 0xffffffff, "it goes on when it stops: %d frames", cuts)
    -- The character that walks does not cut. What is hit is felt.
    slides = V3(0.03, 0, 0.02) cuts = slash("walking", V3(0, 0, 0), 10) check(cuts == 0, "it cuts because the character moves") slides = V3(0, 0, 0) slash("fast", V3(0.035, 0, 0), 4) was, from = felt(5), #lines call_hooked("app.ropeway.implement.Melee", "onHitAttack", knife.o, function() end) frame() check(felt(5) ~= was and said("the wp4500 hits something", from), "a hit is not felt") slash("back", V3(-0.035, 0, 0), 4) frames(20)
    -- With the trigger, the blow is the game's, with its arms.
    condition.props.IsAttack = true frames(20) local g = own.R near((now.right[1] - now.sr), (world(R_.wrist)) - (world(R_.shoulder)), "the blow of the game", 0.02) slash("a blow", V3(0.035, 0, 0), 5) check(active() == 0xffffffff, "it cuts in a blow of the game") condition.props.IsAttack = false hand.r = V3(0.15, -0.25, -0.4) reach() frames(20) hand_is("after a blow with the knife", "R", where(hand.r), V3(0, 0, -1), V3(0, 1, 0))
    condition.props.IsKnifeAction, condition.props.IsSupportHold = false, false equipment.props.EquipWeapon = pistol.o.at sim.pad(0) frames(2) check(active() == 0xffffffff, "put away, it cuts") frames(20) both_are("with the gun, after the knife")
    -- Something to throw goes as the game says.
    equipment.props.SubWeapon, condition.props.IsSupportHold = thrower.o.at, true equipment.props.EquipWeapon = thrower.o.at frames(20) check(sim.doing() & (HANDS | HOLD | GUN | AIM) == 0, "with a grenade, what it is doing: %d", sim.doing()) condition.props.IsSupportHold = false equipment.props.EquipWeapon, equipment.props.SubWeapon = pistol.o.at, nil frames(30) both_are("after a grenade")

    ---- The flashlight goes on where it is dark. What the left trigger says goes before that, at once and without the arms of the character:
    ---- on, it stays; off, it stays too until it gets dark another time.
    local function press_lamp(k) local was = select(4, sim.doing()) sim.pad(0, 0, 0, false, true) frames(k or 3) check(select(4, sim.doing()) ~= was, "what the left trigger does is not felt") end
    do
    local function lit(what, yes, k) frames(k or 3) for _, k in ipairs({ "IsLight", "OnFlashLight", "TakeFlashLight" }) do check((condition.props[k] or false) == yes, "%s: the flashlight is %s, %s", what, condition.props[k] and "on" or "off", k) end end
    local by_itself = count.switched or 0
    from, darkness = #lines, false lit("with light", false) check(count.clicks == nil and count.resetLightParam == nil, "it clicks for nothing") darkness = true lit("in the dark, at once", false, 25) lit("in the dark", true, 12) check(count.clicks == 1 and said("the flashlight goes on by itself", from), "it goes on without a click: %s", tostring(count.clicks))
    darkness = false lit("with light again, at once", true, 85) lit("with light again", false, 12) check(count.clicks == 2 and said("the flashlight goes off by itself", from), "it goes off without a click: %s", tostring(count.clicks))
    for k = 1, 8 do darkness = k % 2 == 1 lit("at the edge of the dark, off", false, 25) end darkness = true frames(40) for k = 1, 8 do darkness = k % 2 == 0 lit("at the edge of the dark, on", true, 80) end darkness = false lit("and out of there", false, 100)
    local clicks, sets = count.clicks, count.resetLightParam
    from, slow = #lines, true press_lamp(1) lit("asked for, at once", true, 1) check(count.clicks == clicks + 1 and count.resetLightParam == sets + 1 and said("the player wants the flashlight on; it was put away and off", from), "it does not click, or not once: %s, %s", tostring(count.clicks), tostring(count.resetLightParam)) slow = false
    lit("asked for, a while after", true, 200) darkness = true frames(80) darkness = false lit("asked for, after the dark", true, 200) press_lamp() lit("not any more", false, 100)
    darkness = true lit("in the dark, just after", false) lit("in the dark, a bit after", true, 70)
    press_lamp() lit("off in the dark", false, 300) darkness = false frames(20) darkness = true lit("off in the dark, with a light in between", false, 50) lit("off in the dark, a while after a light in between", true, 30)
    press_lamp() press_lamp() lit("off and on", true, 100) press_lamp() lit("off again", false, 100)
    -- The game puts it away, or takes it out: it is as the player wants. Not while its arms do that, nor in a film.
    press_lamp() lit("on again", true) slow, from = true, #lines for _, k in ipairs({ "IsLight", "OnFlashLight", "TakeFlashLight" }) do condition.props[k] = false end lit("put away by the game", true, 1) check(said("the game had the flashlight in another way: it is on again, 1 times so far", from), "it does not say that the game did that")
    for _, k in ipairs({ "IsSwitchLight", "IsEvent", "IsJack" }) do condition.props[k], condition.props.TakeFlashLight = true, false frames(5) check(condition.props.TakeFlashLight == false, "%s, and it takes the flashlight out", k) condition.props[k] = false lit("after " .. k, true) end
    local its = condition.props.FlashLight condition.props.FlashLight, condition.props.TakeFlashLight = nil, false frames(5) check(condition.props.TakeFlashLight == false, "it takes out a flashlight that is not there") condition.props.FlashLight = its slow = false lit("it is there again", true)
    -- In the menus of the game, on the big screen and without the hands it goes on. In third person it does not.
    darkness = false lit("with light, before the menus", true) gui.props.IsGuiOpen = true lit("in a menu", true, 100) gui.props.IsGuiOpen = false lit("after a menu", true, 100) head.inside = false wear() lit("on the big screen", true, 100) head.inside = true wear() frames(60)
    cam_system.props.BusyCameraType = KIND.ACTION lit("grabbed", true, 100) cam_system.props.BusyCameraType = KIND.PLAYER frames(40) hand.left, hand.right = false, false reach() lit("without hands", true, 150) hand.left, hand.right = true, true reach() lit("with hands", true, 20)
    check((count.switched or 0) == by_itself, "it is the character who takes it out, or puts it away: %d times", (count.switched or 0) - by_itself)
    press_lamp() lit("the last time", false) frames(60)
    -- By itself, and the arms are not the player's: then it is the character who does it. And as they find it, it goes on.
    darkness = true frames(120) press_lamp() press_lamp() darkness = false frames(10) press_lamp() darkness = true frames(200) check(condition.props.TakeFlashLight == true, "in the dark once more, it is not on")
    by_itself = count.switched or 0 cam_system.props.BusyCameraType = KIND.ACTION frames(5) darkness = false lit("grabbed, with light", false, 5) check(count.switched == by_itself + 1, "grabbed, the game does not do it") darkness = true lit("grabbed, in the dark", true, 5) check(count.switched == by_itself + 2, "grabbed, in the dark, neither") cam_system.props.BusyCameraType = KIND.PLAYER lit("free again, in the dark", true, 60)
    darkness = false lit("the last light", false, 100) darkness = nil frames(60) both_are("after the flashlight")
    end

    ---- In the left hand, as the character holds it: the hand is as without it, and the light comes out on the side of the little finger.
    press_lamp() frames(60) check(said("the flashlight: the light comes out of its -y"), "it does not find where the light comes out")
    local BACK = V3(0, 0, -1) -- the light comes out of the back of the lamp
    local function lit(what, front) points(now.lens[2] * V3(0, -1, 0), front, what .. ": the flashlight", 1) points(now.lamp[2] * BACK, front, what .. ": its light", 1) near(now.lamp[1], now.lens[1], what .. ": the place of its light", 5e-3) check(now.light and now.torch, "%s: its light is %s and the flashlight %s", what, now.light and "seen" or "not seen", now.torch and "is" or "is not") end
    local function has(what, asked, on, out) for k, yes in pairs({ IsLight = asked, OnFlashLight = on, TakeFlashLight = out }) do check((condition.props[k] or false) == yes, "%s: %s is %s", what, k, tostring(condition.props[k])) end end
    local function held(what) hand_is(what, "L", where(hand.l), face * hand.lq * V3(0, 0, -1), face * hand.lq * V3(0, 1, 0)) end
    lit("ahead", V3(0, -1, 0)) held("with the flashlight") hand.lq = Y(40) * X(20) reach() frames(15) lit("to a side", face * hand.lq * V3(0, -1, 0)) held("with the flashlight, to a side")
    -- Along the hand: the same hand, and the flashlight lies on it. After the frame the game finds it as it was.
    in_scene.GUI_RemainingBullet = bullets.go frames(60)
    local function choose(name, way, each) -- of the hands and guns; way: the button that changes it
        local function step(t) for _ = 1, t do frame() if each then each() end end end
        local function press(b) sim.pad(b) step(2) sim.pad(0) step(1) end
        sim.pad(6) step(3) sim.pad(0, 0, 0, true) step(3) to_option(press, "Hands and guns", name) press(way) press(0x2000) press(0x2000) step(12)
    end
    local most, was = 0, now.lens[2] * V3(0, -1, 0) choose("Flashlight", 0x20, function() most, was = math.max(most, angle(was, now.lens[2] * V3(0, -1, 0))), now.lens[2] * V3(0, -1, 0) end)
    check(said("the player chooses: torch true"), "the flashlight is not chosen") lit("along the hand", face * hand.lq * V3(0, 0, -1)) held("with the flashlight on it")
    -- Ammunition with the button only.
    from = #lines choose("Reload", 0x80) check(said("the player chooses: load button", from), "the button only is not chosen") local was_l, was_q = hand.l, hand.lq to_belt() frames(16) check(sim.doing() & HOLD == 0, "with the button only, the belt has ammunition") take() check(not said("the left hand takes ammunition", from), "with the button only, it takes ammunition")
    sim.pad(0) frames(2) choose("Reload", 0x80) check(said("the player chooses: load belt", from), "from the belt is not chosen") frames(16) check(sim.doing() & HOLD == HOLD, "by hand again, the belt has no ammunition") hand.l, hand.lq = was_l, was_q reach() frames(20)
    near(now.lens[1], where(hand.l) + face * hand.lq * V3(0.01, 0.035, -0.05), "where the flashlight lies", 3e-3) check(most > 5 and most < 20, "it turns %.0f degrees in one frame", most)
    hand.lq = Y(-30) * X(-35) * Z(50) reach() frames(3) lit("along the hand, turned", face * hand.lq * V3(0, 0, -1)) held("with the flashlight on it, turned")
    near(torch.transform.pos, its_own[1], "after the frame, the flashlight", 1e-5) same_turn(torch.transform.turn, its_own[2], "after the frame, its turn") check((now.lens[1] - (its_own[1] + its_own[2] * V3(0, -0.07, 0))):length() > 0.05, "the flashlight is not moved")
    -- With both hands on the gun, there is no flashlight in the left one: the character stands as without it, and the gun has its light.
    do
    condition.props.IsHold, two = true, pistol_two frames(40) to_gun() reach() local ahead = 0 for _ = 1, 60 do frame() if sim.doing() & HOLD ~= 0 then ahead = ahead + 1 end end
    local function on_the_gun(what) points(now.lamp[2] * BACK, now.muzzle[2] * V3(0, 0, 1), what .. ": its light", 0.5) near(now.lamp[1], now.muzzle[1] + now.muzzle[2] * V3(0, -0.02, 0.04), what .. ": the place of its light", 1e-3) check(now.light and not now.torch, "%s: its light is %s and the flashlight %s", what, now.light and "seen" or "not seen", now.torch and "is" or "is not") end
    check(sim.doing() & HOLD == HOLD and ahead > 20, "with the flashlight, it does not take the gun") has("with both on the gun", false, true, true) on_the_gun("with both on the gun")
    hand.rq = Y(-35) * X(20) reach() frames(3) on_the_gun("with both on the gun, somewhere else") hand.rq = Y(0) reach() condition.props.IsHold = false frames(30) check(sim.doing() & HOLD == HOLD, "down, it lets go of the gun") on_the_gun("with both on the gun, down")
    from = #lines press_lamp() has("off, with both on the gun", false, false, false) press_lamp() has("on again, with both on the gun", false, true, true) on_the_gun("on again, with both on the gun") frames(100) has("a while after", false, true, true) check(not said("in another way", from), "the game is said to do what the scripts do")
    local shaken = count.resetLightParam gui.props.IsGuiOpen = true frames(2) has("in a menu", true, true, true) gui.props.IsGuiOpen = false frames(60) has("after a menu, with both on the gun", false, true, true) check(count.resetLightParam <= shaken + 2, "it is taken out and put away all the time: %d", count.resetLightParam - shaken)
    condition.props.OnFlashLight = false frames(2) has("put out by the game, with both on the gun", false, true, true) check(said("the game had the flashlight in another way: it is on again", from), "it does not say that the game put it out")
    for _, k in ipairs({ "IsReload", "IsPumpAction", "IsChangeBullet", "IsChangeWeapon" }) do condition.props[k] = true hand.l = V3(-0.3, -0.1, -0.35) reach() frames(40) has(k .. ", with the flashlight away", false, true, true) condition.props[k] = false frames(45) has("after " .. k, true, true, true) to_gun() reach() frames(40) has("and at the gun again, after " .. k, false, true, true) end
    two = nil hand.l, hand.lq = V3(-0.2, -0.3, -0.35), Y(40) * X(20) reach() frames(10) has("just away from the gun", false, true, true) frames(30) has("away from the gun", true, true, true) lit("away from the gun again", face * hand.lq * V3(0, 0, -1)) choose("Flashlight", 0x20) frames(12) lit("as the character holds it again", face * hand.lq * V3(0, -1, 0)) held("the same hand") in_scene.GUI_RemainingBullet = nil
    -- While the character takes it out or puts it away, the gun can turn in its hand: nothing is learnt of that.
    from = #lines local was = now.right[2] * 1 condition.props.IsSwitchLight, loose = true, X(35) frames(30) same_turn(now.right[2]:normalized(), was:normalized(), "while it is taken out, the right hand", 0.05) condition.props.IsSwitchLight, loose = false, Y(0) frame() both_are("once it is out")
    -- A gun that has never been held with both hands: with the flashlight, the character has to put it away to show where that hand goes.
    do
        local new_one = gun("wp0800", V3(0, 0.05, 0.16), 0, { front = 15, roll = 61 }) equipment.props.EquipWeapon = new_one.o.at frames(70) check(condition.props.TakeFlashLight == true, "the flashlight is gone with another gun")
        condition.props.IsHold, two = true, V3(0.03, -0.3, -0.12) frames(80) check(not said("the wp0800 with both hands", from), "where the left hand goes is learnt with the flashlight in it") condition.props.IsHold, two = false, nil
        hand.l = hand.r + V3(-0.08, -0.05, 0.02) reach() frames(40) check(sim.doing() & AIM == AIM, "it does not aim to see where that hand goes") has("to see where that hand goes", false, true, true) condition.props.IsHold, two = true, pistol_two frames(100) check(said("the wp0800 with both hands", from) and sim.doing() & HOLD == HOLD, "it does not take it, once it is seen") has("once it is seen", false, true, true)
        condition.props.IsHold, two = false, nil hand.l = V3(-0.2, -0.3, -0.35) equipment.props.EquipWeapon = pistol.o.at reach() frames(60) has("with the pistol again", true, true, true)
    end
    -- Not in the hand, it goes where the player looks.
    end
    press_lamp() condition.props.OnFlashLight = true head.turn = facing * Y(30) * X(-15) wear() frames(30) points(now.lamp[2] * BACK, Y(30) * X(-15) * V3(0, 0, -1), "the light on the chest", 0.5) head.turn = facing * Y(0) wear() frames(300)

    ---- The game's arms: with a blow, a throw or a film. Then the player's again.
    local function free(what, k) -- the arms bend as the game says
        local rl = (now.right[1] - now.sr):length()
        local p1, p2 = world(R_.wrist), world(R_.shoulder)
        same(rl, (p1 - p2):length(), what .. ": the right arm", 1e-3)
        p1, p2 = world(L.wrist), world(L.shoulder)
        same((now.wrist[1] - now.sl):length(), (p1 - p2):length(), what .. ": the left arm", 1e-3)
    end
    local function smooth(what, k) -- the hands go little by little
        local from, most = { now.wrist[1], now.right[1] }, 0
        for _ = 1, k do
            local was = { now.wrist[1], now.right[1] } frame()
            most = math.max(most, (now.wrist[1] - was[1]):length(), (now.right[1] - was[2]):length())
        end
        local all = math.max((now.wrist[1] - from[1]):length(), (now.right[1] - from[2]):length())
        check(all > 0.05 and most < 0.35 * all, "%s: a hand jumps %.3f m of %.3f", what, most, all)
    end
    for _, k in ipairs({ "IsKnifeAction", "IsSupportHold", "IsJack", "IsEvent" }) do
        condition.props[k], loose = true, X(40) smooth("to " .. k, 20) free(k) shot(k, pistol) check(sim.doing() & (HANDS | HOLD | GUN | AIM) == (k == "IsSupportHold" and 0 or HANDS), "%s: what it is doing: %d", k, sim.doing()) condition.props[k], loose = false, Y(0) smooth("from " .. k, 11) both_are("after " .. k)
    end
    equipment.props.EquipWeapon = nil frames(10) hand_is("without a gun", "R", where(hand.r), V3(0, 0, -1), V3(0, 1, 0)) check(sim.doing() & (HANDS | HOLD | GUN | AIM) == HANDS, "without a gun, it aims: %d", sim.doing()) condition.props.IsAttack = true frames(20) free("a blow") condition.props.IsAttack = false equipment.props.EquipWeapon = pistol.o.at frames(20) both_are("after a blow")

    ---- A hand that is not seen: for a moment it stays, then the game has it. Without any, everything is the game's.
    hand.right = false reach() frames(30) hand_is("not seen for a moment", "R", where(hand.r)) frames(40) hand_is("one is not seen", "L", where(hand.l)) check(said("the right hand is not seen any more"), "it does not say that a hand is not seen")
    check(pistol.bullet.props.FireBulletType == 0 and pistol.param.name == "root", "the right hand is not seen, but the gun goes by it") shot("the right hand is not seen", pistol) hand.right = true reach() frames(20) both_are("the right one again") check(pistol.bullet.props.FireBulletType == 3 and pistol.param.name == "vfx_muzzle1", "and the gun does not")
    hand.right = false reach() frames(60)
    hand.left = false reach() frames(80) near(now.cog[1], (world(cog)), "no hand is seen", 1e-5) check(sim.doing() == PLAY | WALK and pistol.bullet.props.FireBulletType == 0 and pistol.param.name == "root" and shotgun.bullet.props.FireBulletType == 2, "no hand is seen, but the gun goes by it")
    hand.left, hand.right = true, true reach() frames(30) both_are("seen again")
    -- From behind: grabbed, or because the player wants.
    cam_system.props.BusyCameraType = KIND.ACTION frames(5) near(now.cog[1], (world(cog)), "grabbed", 1e-5) check(pistol.bullet.props.FireBulletType == 0, "grabbed, the gun goes by the hand") shot("grabbed", pistol) cam_system.props.BusyCameraType = KIND.PLAYER frames(30) both_are("free again")
    head.inside = false wear() frames(20) near(now.cog[1], (world(cog)), "on the big screen", 1e-5) check(sim.doing() == PLAY, "on the big screen, what it is doing: %d", sim.doing()) head.inside = true wear() frames(40) both_are("inside again")
    gui.props.IsGuiOpen = true frames(5) check(sim.doing() == 0, "in a menu, what it is doing: %d", sim.doing()) gui.props.IsGuiOpen = false frames(40) both_are("after a menu")

    ---- The player walks around the room: the character goes after them, up to a wall. The view is where the head is.
    moves = false hand.l, hand.r = hand.l * 1, hand.r * 1 frames(200)
    local start, first = T.pos * 1, eyes()
    for k = 1, 60 do head.pos = centre + facing * V3(0, 0, -0.01 * k) wear() frame() near(eyes(), first + V3(0, 0, -0.01 * k), "walking around the room", 5e-3) end
    frames(100) near(eyes(), first + V3(0, 0, -0.6), "after the walk", 5e-3) local off = eyes() - T.pos - V3(0, 1.69, -0.07) check(math.sqrt(off.x ^ 2 + off.z ^ 2) < 0.09, "the character does not walk after the player: %s, from %s, with the head %s from it", tostring(T.pos), tostring(start), tostring(off))
    wall = T.pos.z - 0.1 local at = eyes() for k = 1, 50 do head.pos = centre + facing * V3(0, 0, -0.6 - 0.01 * k) wear() frame() end pushed = 0 frames(60)
    near(eyes(), at + V3(0, 0, -0.5), "leaning over a wall", 5e-3) same(T.pos.z, wall, "the wall", 0.021) check(pushed > 0 and pushed < 8, "it pushes the wall %d times in 60 frames", pushed) wall = nil
    sim.pad(0, 0, 1) frames(60) local z = T.pos.z frames(30) same(T.pos.z, z, "it walks while the stick does", 1e-6) sim.pad(0) frames(100) check(T.pos.z < z - 0.3, "it does not go on after the stick")
    for _, k in ipairs({ "IsEvent", "IsJack", "IsAttack", "CharacterControllerEnabled" }) do
        condition.props[k] = k ~= "CharacterControllerEnabled" head.pos = centre + facing * V3(0.4, 0, 0) wear() frames(3) z = T.pos.x frames(30) same(T.pos.x, z, k .. ", and it walks", 1e-6)
        if k == "CharacterControllerEnabled" then -- the body goes after the head up to where it can
            local x, z = 0.4 - (eyes() - T.pos).x, -0.07 - (eyes() - T.pos).z -- over the character
            local function away(dx, y, what, flat, up)
                head.pos = centre + facing * V3(x + dx, y, z) wear() frames(3)
                local d = now.head - (world(skull)) near(eyes(), T.pos + V3(dx, 1.69 + y, -0.07), what .. ": the view", 0.01)
                same(math.sqrt(d.x ^ 2 + d.z ^ 2), flat, what .. ": how far the body goes", 0.03) same(d.y, up, what .. ": how high it goes", 0.01)
            end
            away(0.5, 0, "half a metre to a side", 0.5, 0) away(0.92, 0, "far to a side", 0.8, 0) away(0, 0.5, "over a chair", 0, 0.2) away(0, -0.3, "on the knees", 0, -0.3) away(0, -0.8, "on the floor", 0, -0.4)
        end
        condition.props[k] = k == "CharacterControllerEnabled" head.pos = centre * 1 wear() frames(120)
    end
    frames(100) moves = true

    ---- What the player chooses: where the gun points, where they walk to, and the game's hands.
    head.turn = facing * Y(30) wear() frames(3) local d, s, c = sim.doing() same(s, 0.5, "the sine of where it walks", 1e-3) same(c, math.cos(math.rad(30)), "and the cosine", 1e-3) head.turn = facing * Y(0) wear() frames(3)
    in_scene.GUI_RemainingBullet = bullets.go frames(60)
    local function press(b) sim.pad(b) frames(2) sim.pad(0) frames(1) end
    local function tap() sim.pad(6) frames(3) sim.pad(0, 0, 0, true) frames(3) end
    tap() check(sim.doing() & PLAY == 0, "in the menu of the mod it plays")
    head.pos = centre + facing * V3(0.4, 0, 0) wear() frames(3) local x = T.pos.x frames(30) same(T.pos.x, x, "in the menu of the mod, the character walks", 1e-6) head.pos = centre * 1 wear() frames(3)
    local function to(...) to_option(press, ...) end
    to("Hands and guns", "Hands") press(0x20) frames(3) near(now.cog[1], (world(cog)), "with the game's hands", 1e-5) check(pistol.bullet.props.FireBulletType == 0, "with the game's hands, the gun goes by the player's") press(0x80) frames(20)
    to("Gun angle") press(0x20) press(0x20) frames(3) points(now.muzzle[2] * V3(0, 0, 1), face * hand.rq * X(10) * V3(0, 0, -1), "10 degrees up") press(0x80) press(0x80) to("Aim") press(0x20) press(0x2000) press(0x2000) frames(40) check(sim.doing() == PLAY | HANDS | WALK | GUN, "with a button to aim, what it is doing: %d", sim.doing())
    tap() to("Hands and guns", "Aim") press(0x20) press(0x2000) to("Movement", "Walk towards") press(0x20) press(0x2000) press(0x2000) frames(12) check(sim.doing() == PLAY | HANDS | GUN | AIM, "to the front, what it is doing: %d", sim.doing())
    tap() to("Movement", "Walk towards") press(0x20) press(0x2000) press(0x2000) frames(20) both_are("as it was")
    from = #lines tap() to("Something is wrong?", "Mark this moment") press(0x4000) frames(12) check(said("hands: of the player; the left one", from) and said("; wp0000, its end at ", from) and said("; the character, at ", from) and said("@marked", from) and not said("ERROR", from), "a moment with the hands is not marked")

    ---- Another character, one without arms, and one that goes away.
    local other = object("pl9000")
    other.transform.pos, other.transform.named = V3(5, 0, 5), { head = new("via.Joint", { go = other, pos = V3(5, 1.5, 5), turn = Y(0), base = { pos = V3(0, 0, 0), turn = Y(0) } }) }
    singles["app.ropeway.PlayerManager"].props.CurrentPlayer = other.at frames(20) check(said("does not have the arms") and R.show == vr.INSIDE and pistol.bullet.props.FireBulletType == 0, "a character without arms")
    singles["app.ropeway.PlayerManager"].props.CurrentPlayer = hero.at frames(60) both_are("the first one again", 5e-3)
    hand.l = hand.r + V3(-0.1, -0.03, 0.02) reach() frames(20) check(sim.doing() & HOLD == HOLD and not near_hand(), "it does not know how it held the gun: %d", sim.doing()) hand.l = V3(-0.2, -0.3, -0.35) reach() frames(20)
    ---- Something fails: the arms are the game's, and the rest goes on. After some times, for good.
    local from = #lines
    fail = "get_MuzzleJoint" frame() fail = nil check(said("ERROR hands", from) and R.show == vr.INSIDE, "one failure of the hands") frames(40) both_are("after a failure")
    fail = "get_FlashLight" frame() fail = nil frames(40) both_are("after another failure")
    fail = "get_EquipWeapon" frames(10) fail = nil check(said("@hands", from) and R.show == vr.INSIDE, "it does not give up") frames(20) near(now.cog[1], (world(cog)), "given up", 1e-5) check(sim.doing() == PLAY | WALK, "given up, what it is doing: %d", sim.doing())
    sim.fire("reset") check(pistol.bullet.props.FireBulletType == 0 and pistol.param.name == "root", "the gun when the mod goes away")
end
if PART == "person" then person() return finish() end
if PART == "hands" or PART == "reload" or PART == "holsters" or PART == "quick" or PART == "grasp" or PART == "sight" or PART == "torch" then hands() return finish() end

---------------------------------------------------------------- 1. the title: nothing changes
if PART then start_scripts(0, false) else check(sim.load_script(SCENE, "scene.lua"), "the script does not load") end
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

if PART and PART:find("^gaze") then
    part_of("tests/gaze.lua")({ check = check, said = said, lines = lines, frame = frame, edges = { t, i, v }, ACTIVE = sim.ACTIVE, REJECTED = sim.REJECTED, start = function(kept) start_scripts(kept, false) end,
        cameras = function() local s = second() return part(main_go, "via.Camera").at, s and part(s, "via.Camera") and part(s, "via.Camera").at or 1 end })
    return finish()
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
crisp = 2 sim.programs(true, true) every = 16683 again("at 120 Hz") drawn_as(0.7, false, 0, 1, "at 120 Hz") next_way(2, "way 2 at 120 Hz") next_way(3, "way 3 at 120 Hz") next_way(4, "way 4 at 120 Hz") check(not slowed, "it asks for what it has") next_way(1, "way 1 at 120 Hz")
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
