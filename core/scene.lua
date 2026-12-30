-- SPDX-License-Identifier: GPL-3.0-or-later
-- The inside of the game. While the player plays, RE2 draws two cameras in each frame, one on each half of the
-- picture: the left one is its own, the right one is ours, and both go where the player's eyes are. In menus,
-- maps, films and fades there is one camera, as always, and the headset shows it on a big screen.
-- A line of the log that starts with @ is for the player: the loader turns it into a notification.
local APP, RENDER = "app.ropeway.", "via.render."
local CALM, HIDE_IN, HIDE_OUT, HIDE_WAY = 6, 12, 5, 20 -- frames: with nothing going on before going in, and hidden after going in, out and to another way of drawing
local MARGIN = 1.5                       -- degrees drawn beyond what the headset shows: the head turns while the picture is on its way
local AWAY = 1.2                         -- metres: the player has gone somewhere else in the room
local HUD_FAR, HUD_SIZE = 2.0, 0.8       -- metres, and how much of what the game's camera sees
local ICON_FAR = 2.5
local n = 0                              -- frames
local S = { calm = 0, hide = 0, blink = 0, way = 1, split = false, off = false, fails = 0, wait = 0, every = 11111, gpu = 0, short = 0, far = 0, twice = 0 }
local main, second                       -- the game's camera and ours: go, cam, out, joint
__vr = S

---------------------------------------------------------------- tools
local sin, cos, tan, atan, rad, deg, min, max, abs = math.sin, math.cos, math.tan, math.atan, math.rad, math.deg, math.min, math.max, math.abs
local told, errors = {}, 0
local function note(f, ...) log.info(string.format(f, ...)) end
local function failed(name, e)
    errors = errors + 1
    e = "ERROR " .. name .. ": " .. tostring(e)
    told[e] = (told[e] or 0) + 1
    if told[e] <= 3 then log.info(e) end
end
local function try(name, f, ...) -- one failure does not stop the rest
    local ok, a, b = pcall(f, ...)
    if ok then return a, b end
    failed(name, a)
end
local function def(t) return sdk.find_type_definition(t) or error(t .. " does not exist") end
local function fn(t, m) return def(t):get_method(m) or error(t .. "." .. m .. " does not exist") end
local function const(t, name) return def(t):get_field(name):get_data(nil) end
local function single(t) return sdk.get_managed_singleton(APP .. t) end
local COMPONENT, CREATE = "getComponent(System.Type)", "createComponent(System.Type)"
local function comp(go, t) return go:call(COMPONENT, sdk.typeof(t)) end
local function parts(go)
    local all = go:call("get_Components")
    return all and all:get_elements() or {}
end
local function valid(o) return o ~= nil and o:call("get_Valid") == true end
local function rect(l, t, r, b)
    local v = ValueType.new(def("via.Rect"))
    v:set_field("l", l + 0.0) v:set_field("t", t + 0.0) v:set_field("r", r + 0.0) v:set_field("b", b + 0.0)
    return v
end
-- Used in every frame.
local J = {}
for _, k in ipairs({ "get_Position", "get_Rotation", "get_LocalPosition", "get_LocalRotation", "set_Position", "set_Rotation", "set_LocalPosition", "set_LocalRotation", "get_Valid" }) do J[k] = fn("via.Joint", k) end
local function both(t, names) -- name = { how it is read, how it is written }
    local out = {}
    for k, name in pairs(names) do out[k] = { fn(t, "get" .. name), fn(t, "set" .. name) } end
    return out
end
local C = both("via.Camera", { FOV = "_FOV", AspectRatio = "_AspectRatio", VerticalEnable = "_VerticalEnable", NearClipPlane = "_NearClipPlane", FarClipPlane = "_FarClipPlane" })

---------------------------------------------------------------- where the player looks
local FRONT = Vector3f.new(0, 0, -1)
local function around_y(a) return Quaternion.new(cos(a / 2), 0, sin(a / 2), 0) end -- w, x, y, z
local function yaw_of(q, before)
    local f = q * FRONT
    if f.x * f.x + f.z * f.z < 0.01 then return before end -- straight up or down
    return atan(-f.x, -f.z)
end
local here = { yaw = 0 }  -- the head when the view was centred
local world = { yaw = 0 } -- where the game's camera looks, level: the horizon stays where it is
local function centre(pos, turn, count)
    if here.pos and here.count == count and (pos - here.pos):length() < AWAY then return end
    here.pos, here.yaw, here.count = pos, yaw_of(turn, here.yaw), count
    note("centred: head at %.2f %.2f %.2f, looking to %.0f degrees", pos.x, pos.y, pos.z, deg(here.yaw))
end
local lens -- what each eye draws, in tangents: outwards, inwards, up, down
local function open_lens()
    local o, i, t, b, gap = vr.lens()
    local function wider(v) return tan(atan(v) + rad(MARGIN)) end
    lens = { wider(o), wider(i), wider(t), wider(b), gap = gap }
    lens.fov = deg(2 * atan((lens[3] + lens[4]) / 2))
    lens.aspect = 2 * lens[1] / (lens[3] + lens[4]) -- as wide to both sides as the outer one: it has to cover what the eye sees
end

---------------------------------------------------------------- when
local TYPES, WATCHED = {}, { PLAYER = true, PLAYER_SIGHT = true, ACTION = true }
for _, f in ipairs(def(APP .. "camera.CameraControlType"):get_fields()) do
    if f:is_static() then TYPES[f:get_data(nil)] = f:get_name() end
end
local kind = "?"
local function moment() -- whether the player is playing. If not, what is going on
    local flow, gui, fade, cams = single("gamemastering.MainFlowManager"), single("gui.GUIMaster"), single("FadeManager"), single("camera.CameraSystem")
    if not (flow and gui and fade and cams) then return false, "the game is starting" end
    local t = TYPES[cams:call("get_BusyCameraType")] or "?"
    if t ~= "INTERPOLATION" then kind = t end -- on its way from one to another
    if flow:call("get_IsInGameNotPause") ~= true then return false, "not playing" end
    if gui:call("get_IsGuiOpen") == true then return false, "a menu" end
    if gui:call("get_IsOpenMap") == true then return false, "the map" end
    if fade:call("isFadeOutAny") == true then return false, "a fade" end
    if not WATCHED[kind] then return false, "camera " .. kind end
    return true, "playing"
end

---------------------------------------------------------------- settings that do not go with two eyes
-- Of the whole game: they are left like this while the player wants to be inside.
local CONFIG = {
    { "getLensDistortionSetting", "setLensDistortionSetting", const(RENDER .. "RenderConfig.LensDistortionSetting", "OFF") },
    { "get_TransparentBufferQuality", "set_TransparentBufferQuality", const(RENDER .. "RenderConfig.Quality", "NONE") }, -- light in the air: wrong with these projections
    { "get_MotionBlurEnable", "set_MotionBlurEnable", false },
    { "get_DepthOfFiledEnable", "set_DepthOfFiledEnable", false },
    { "get_ChromaticAberration", "set_ChromaticAberration", false },
    { "get_FilmGrainEnable", "set_FilmGrainEnable", false },
    { "get_LensFlareEnable", "set_LensFlareEnable", false },
    { "get_ShadowQuality", "set_ShadowQuality", const(RENDER .. "RenderConfig.Quality", "STANDARD") }, -- this, and no shade in the corners: what the game itself does for 120 frames per second
    { "get_AOSetting", "set_AOSetting", const(RENDER .. "RenderConfig.Quality", "LOWEST") },
}
local function config() return sdk.call_native_func(sdk.get_native_singleton(RENDER .. "Renderer"), def(RENDER .. "Renderer"), "get_RenderConfig") end
local function config_on()
    if S.config then return end
    local c, was = config(), {}
    S.config = {}
    for i, k in ipairs(CONFIG) do
        try(k[2], function()
            local v = c:call(k[1])
            was[#was + 1] = k[1]:gsub("^get_?", "") .. " " .. tostring(v)
            if v ~= nil and v ~= k[3] then S.config[i] = { v } c:call(k[2], k[3]) end
        end)
    end
    note("settings before: %s", table.concat(was, ", "))
end
local function config_back()
    if not S.config then return end
    local c = config()
    for i, k in ipairs(CONFIG) do
        local v = S.config[i]
        if v then try(k[2], function() c:call(k[2], v[1]) end) end
    end
    S.config = nil
    log.info("settings as they were")
end
-- Of the game's camera: only while inside. What is off stays off, although the game turns it on again.
local BAD = { MotionBlur = true, DepthOfField = true, PolynomialLens = true, SSAOControl = true }
local BAD_LDR = { "RadialBlur", "LensDistortion", "FilmGrain" }
local function bad_off(m)
    for _, b in ipairs(m.bad) do
        if b.get:call(b.o) == true then b.set:call(b.o, false) b.was = true end
    end
end
local function bad_back(m)
    for _, b in ipairs(m.bad) do
        if b.was then b.was = nil try(b.name, function() b.set:call(b.o, true) end) end
    end
end
local rays = { t = -100, n = 0 }
local function rays_off() -- two cameras and ray tracing: the game crashes. True once it has been off for a while
    local m = sdk.get_managed_singleton("hikako.raytracing.RayTracingManager")
    local on = m ~= nil and m:call("get_IsRayTracingOn") == true
    if rays.on ~= on then rays.on = on note("ray tracing: %s", on and "on" or "off") end
    if on and n - rays.t > 60 then
        if rays.n < 3 then
            rays.t, rays.n = n, rays.n + 1
            log.info("turning ray tracing off")
            m:call("set_IsRayTracingOn", false)
        elseif not rays.told then
            rays.told = true
            log.info("@rays")
        end
    end
    return not on and (rays.n == 0 or n - rays.t > 45)
end

---------------------------------------------------------------- ways of drawing
-- The headset wants 90 pictures per second: one that it shows twice looks double as soon as anything moves. The game draws one column of
-- every two in each frame and fills in the others with the frame before; then it blends all of it with the ones before, to smooth the
-- edges. When the head turns, both can leave a trail. So each eye gets all of its columns, at less than the full size. The player goes
-- from one of these ways to the next with the headset on, to see which one looks best.
local WAYS = {
    { quality = 0.7 },               -- all the columns. The quality is the part of the full size that is drawn, across and down
    { quality = 0.7, alone = true }, -- the same, each frame by itself
    { quality = 1.0, half = true },  -- the game's own
    { quality = 0.8, slow = true },  -- 60 pictures per second and each one twice: for when the game cannot make more
}
local OWN_WAY, SLOW_WAY = 3, 4
-- Never all the columns at the full size: then each eye's pictures are as big as the game's own ones, and leaving crashed the game.
local LEAST, MOST, STEP = 0.5, 0.9, 0.1
local FULL, ROOM = 0.9, 0.8              -- of the time there is for each picture, what the GPU can take: beyond the first the quality goes down; a better one has to fit in the second
local FIXED = 0.4                        -- of what the GPU does, how much does not depend on the size
local OWN, WHOLE, MB = 4.15, 8.3, 60     -- millions of pixels for both eyes: the game's own way, and all the columns at full size. Video memory for each million
local BLINK, DARK = 0.6, 0.2             -- seconds: under two times per second, which does not bother
local NORMAL, FXAA = const(RENDER .. "RenderConfig.RenderingMethod", "Normal"), const(RENDER .. "RenderConfig.AntiAliasingType", "FXAA")
local OUTPUT = both(RENDER .. "RenderOutput", { quality = "_ImageQuality", half = "_Interleave" })
local WHOLE_GAME = both(RENDER .. "RenderConfig", { method = "RenderingMethod", smooth = "_AntiAliasing", sharp = "_SharpnessSetting" })
local SHARP, PLAIN_SIZE = const(RENDER .. "RenderConfig.SharpnessType", "FidelityFXCAS"), const(RENDER .. "RenderConfig.SharpnessType", "Default")
local function read(list, o, to) for k, c in pairs(list) do to[k] = c[1]:call(o) end end
local function put(list, o, want) -- only what is different
    for k, c in pairs(list) do
        local v, w = c[1]:call(o), want[k]
        if v ~= w and not (type(w) == "number" and abs(v - w) < 0.001) then c[2]:call(o, w) end
    end
end
local function hold(m, s) put(OUTPUT, m.out, S.want) put(OUTPUT, s.out, S.want) put(WHOLE_GAME, m.config, S.want) end
local function choose(m) -- from what the game had
    local w, had = WAYS[S.way], m.had
    S.want = { quality = w.now or w.quality, half = w.half and had.half or false, method = w.half and had.method or NORMAL, smooth = w.alone and FXAA or had.smooth,
        sharp = not w.half and S.sharp or had.sharp }
end
local function memory() -- MB: in use, and all there is
    local t = RENDER .. "Renderer"
    return fn(t, "get_UsedVramSize64"):call(nil) // 1048576, fn(t, "get_VramSize64"):call(nil) // 1048576
end
local function told_way() -- how the way in use has gone
    local w = WAYS[S.way]
    if (w.us or 0) == 0 then return end
    note("way %d, quality %.2f: %.1f frames per second, %.1f in its worst second; the GPU busy %d%% of the time, %d%% at most", S.way, w.now or w.quality, w.frames * 1e6 / w.us, w.worst,
        math.floor(100 * w.busy / w.seconds), math.floor(100 * w.load))
end
local function size_of(w, quality) w.now, w.frames, w.us, w.worst, w.busy, w.seconds, w.load = quality, nil, nil, nil, nil, nil, nil end
local function change(m, s, hide)
    choose(m)
    hold(m, s)
    m.out:call("Cut")
    s.out:call("Cut")
    S.hide, S.since, S.numbers, S.short, S.far = hide, n, nil, 0, 0
end
local function fits(size)
    local used, all = memory()
    return all == 0 or all - used >= (WHOLE * size ^ 2 - OWN) * MB, used, all
end
local function possible(k) -- the game's own way always is
    local w = WAYS[k]
    if w.half then return true end
    if S.small == false then return false end
    local ok, used, all = fits(w.now or w.quality)
    if not ok then note("way %d does not fit: %d of %d MB of video memory in use", k, used, all) end
    return ok
end
local function headset_for(w) -- 90 pictures per second or 60: it turns off for a moment
    local slow = w.slow == true
    if slow == (S.slowed == true) or slow and S.every > 14000 then return end
    S.slowed = slow
    vr.slow(slow)
end
local function use_way(m, s, k)
    told_way()
    S.way = k
    change(m, s, HIDE_WAY)
    headset_for(WAYS[k])
end
local function next_way(m, s)
    local k = S.way
    repeat k = k % #WAYS + 1 until possible(k)
    use_way(m, s, k)
    local second = 1e6 / S.every
    S.period, S.dark = math.floor(BLINK * second), math.floor(DARK * second)
    S.blink = S.period * k + S.period - S.dark
    log.info("@way " .. k)
end
local function programs(m, s) -- what is drawn at less than the full size needs one of two to be made big again
    local sharp, plain = select(9, vr.drawn())
    if sharp == nil then return end
    S.small = sharp or plain
    note("to make the picture big again: a sharp way %s, a plain one %s", tostring(sharp), tostring(plain))
    if sharp ~= plain then S.sharp = sharp and SHARP or PLAIN_SIZE end
    if S.small or WAYS[S.way].half then choose(m) else next_way(m, s) end
end
local function hidden() -- after each change, and once for each number of the way
    return S.hide > 0 or (S.blink > 0 and S.blink <= S.period * S.way and (S.blink - 1) % S.period >= S.period - S.dark)
end
local function pace(m, s, t) -- t: microseconds. If the game does not hold the pace of the headset, it draws less
    if S.hide > 0 or n - S.since < 120 or not S.from then S.from, S.first = t, n return end
    if t - S.from < 1e6 then return end
    local w, us, want = WAYS[S.way], t - S.from, 1e6 / S.every
    local rate, load = (n - S.first) * 1e6 / us, S.gpu / S.every
    w.frames, w.us, w.worst = (w.frames or 0) + n - S.first, (w.us or 0) + us, min(w.worst or rate, rate)
    w.busy, w.seconds, w.load = (w.busy or 0) + load, (w.seconds or 0) + 1, max(w.load or 0, load)
    S.from, S.first = t, n
    S.short = (rate < want * 0.97 or load > FULL) and S.short + 1 or 0
    S.far = rate < want * 0.83 and S.far + 1 or 0
    local is = w.now or w.quality
    if S.short >= 2 and load > ROOM and is > LEAST + 0.001 and (w.half or S.small ~= false) then
        local less = max(LEAST, min(is - STEP / 2, math.floor(is * (ROOM / load) ^ 0.5 * 20) / 20))
        note("way %d: %.1f frames per second with the GPU busy %d%% of the time, down to a quality of %.2f", S.way, rate, math.floor(100 * load), less)
        size_of(w, less)
        w.low = true
        change(m, s, 8)
    elseif S.far >= 10 and S.every < 14000 and not w.slow then -- something else is what takes so long
        note("way %d: only %.1f frames per second for ten seconds, with the GPU busy %d%% of the time", S.way, rate, math.floor(100 * load))
        use_way(m, s, SLOW_WAY)
        log.info("@slow")
    end
end
local function improve(w) -- while nobody sees it: what the GPU has left over goes to a better picture
    local is, load = w.now or w.quality, w.load
    if w.half or not load or w.seconds < (w.low and 60 or 10) or is > MOST - 0.001 then return end
    local more = is + STEP
    local then_ = load * (FIXED + (1 - FIXED) * (more / is) ^ 2)
    if then_ > ROOM or not fits(more) then return end
    note("way %d: the GPU is busy %d%% of the time at most, up to a quality of %.2f", S.way, math.floor(100 * load), more)
    size_of(w, more)
end

---------------------------------------------------------------- the second camera
local PLAIN = { ["System.Single"] = true, ["System.Boolean"] = true, ["System.Int32"] = true, ["System.UInt32"] = true, ["System.Byte"] = true, ["System.UInt16"] = true, ["System.Int16"] = true,
    ["via.vec2"] = true, ["via.vec3"] = true, ["via.vec4"] = true, ["via.Color"] = true }
local function plain(t)
    local name = t:get_full_name()
    if PLAIN[name] or name:find("ResourceHolder$") and not name:find("RenderTarget") then return true end
    local p = t:get_parent_type()
    return p ~= nil and p:get_full_name() == "System.Enum"
end
local PAIRS = {}
local function settings(td) -- of a component: each get_X with its set_X, looked for only once
    local key = td:get_full_name()
    if PAIRS[key] then return PAIRS[key] end
    local out = {}
    while td and td:get_full_name() ~= "via.Component" do
        local get = {}
        for _, m in ipairs(td:get_methods()) do
            local name = m:get_name()
            if name:sub(1, 3) == "get" and m:get_num_params() == 0 then get[name:sub(4)] = m end
        end
        for _, m in ipairs(td:get_methods()) do
            local name = m:get_name()
            local g = name:sub(1, 3) == "set" and m:get_num_params() == 1 and get[name:sub(4)]
            local t = g and m:get_param_types()[1]
            if t and plain(t) then
                local tn = t:get_full_name()
                out[#out + 1] = { g, m, not tn:find("^via%.vec") and tn ~= "via.Color" and not tn:find("ResourceHolder$") }
            end
        end
        td = td:get_parent_type()
    end
    PAIRS[key] = out
    return out
end
local function copy(from, to)
    local k, bad = 0, 0
    for _, a in ipairs(settings(from:get_type_definition())) do
        local ok = pcall(function()
            local v = a[1]:call(from)
            if v ~= nil then a[2]:call(to, v) k = k + 1 end
        end)
        if not ok then bad = bad + 1 end
    end
    return k, bad
end
local function follow(from, to) -- the game changes these with the place: what is different goes to the other eye
    for _, a in ipairs(settings(from:get_type_definition())) do
        if a[3] then
            local v = a[1]:call(from)
            if v ~= nil and v ~= a[1]:call(to) then a[2]:call(to, v) end
        end
    end
end
-- Effects that a second camera can have; none of the ones that do not go with two eyes. Ray tracing least of all: each
-- one updates the skin of the same characters on its own thread.
local EFFECTS = {}
for _, k in ipairs({ "ToneMapping", "LDRPostProcess", "SSSSSControl", "SubsurfaceSettings", "FXAA", "Fog", "SSRControl", "LightShaftFilterControl", "SoftBloom", "FFTBloom" }) do EFFECTS[RENDER .. k] = k end
local SHARED = { "ColorCorrect", "ImagePlane", "HazeFilter", "ColorDeficiencySimulation" }
local function share(from, to) -- the colour tables and the like: the same objects for both, so both eyes have the same colours
    for _, k in ipairs(SHARED) do
        local v = from:call("get_" .. k)
        if v and v ~= to:call("get_" .. k) then to:call("set_" .. k, v) end
    end
end
local function find_main()
    local cams = single("camera.CameraSystem")
    local go = cams and cams:call("get_MainCamera")
    if not valid(go) then return nil end
    if main and main.go == go and J.get_Valid:call(main.joint) == true then return main end
    local cam, out, joints = comp(go, "via.Camera"), comp(go, RENDER .. "RenderOutput"), go:call("get_Transform"):call("get_Joints")
    local joint = joints and joints:get_element(0)
    if not (cam and out and joint) then return nil end
    local m = { go = go:add_ref(), cam = cam:add_ref(), out = out:add_ref(), joint = joint:add_ref(), effects = {}, bad = {} }
    local function bad(name, o)
        local td = o and o:get_type_definition()
        local get, set = td and td:get_method("get_Enabled"), td and td:get_method("set_Enabled")
        if get and set then m.bad[#m.bad + 1] = { name = name, o = o:add_ref(), get = get, set = set } end
    end
    local list = {}
    for _, x in ipairs(parts(go)) do
        local td = x:get_type_definition()
        local name = td:get_full_name()
        local short = name:match("^via%.render%.(%w+)$")
        local on = short and td:get_method("get_Enabled")
        list[#list + 1] = (short or name) .. (on and on:call(x) == false and " (off)" or "")
        if EFFECTS[name] then m.effects[#m.effects + 1] = { name = name, from = x:add_ref() } end
        if BAD[short] then bad(short, x) end
        if short == "LDRPostProcess" then
            for _, k in ipairs(BAD_LDR) do bad(k, x:call("get_" .. k)) end
        end
        if short == "ToneMapping" then m.tone = x:add_ref() end
    end
    note("the game's camera is %s: %s", tostring(go:call("get_Name")), table.concat(list, ", "))
    local p = sdk.get_primary_camera()
    if p ~= cam then note("the primary camera is another one: %s", tostring(p and p:call("get_GameObject"):call("get_Name"))) end
    return m
end
local function build(m)
    local go = fn("via.GameObject", "create(System.String, via.Folder)"):call(nil, "re2vr_right_eye", m.go:call("get_Folder"))
    local s = { go = go:add_ref(), pairs = {} }
    second = s
    s.cam = go:call(CREATE, sdk.typeof("via.Camera")):add_ref()
    local k, bad = copy(m.cam, s.cam)
    s.out = go:call(CREATE, sdk.typeof(RENDER .. "RenderOutput")):add_ref()
    s.out:call("set_RenderOutputID", 2) -- the first one has to be the game's: it is the one it looks for
    s.out:call("set_ManualAspectUse", true)
    s.joint = go:call("get_Transform"):call("get_Joints"):get_element(0):add_ref()
    local list = { string.format("camera %d settings, %d failed", k, bad) }
    for _, e in ipairs(m.effects) do
        try(e.name, function()
            local x = go:call(CREATE, sdk.typeof(e.name))
            if not x then return end
            k, bad = copy(e.from, x)
            if EFFECTS[e.name] == "LDRPostProcess" then s.ldr = x:add_ref() share(e.from, x) end
            s.pairs[#s.pairs + 1] = { e.from, x:add_ref() }
            list[#list + 1] = string.format("%s %d, %d", EFFECTS[e.name], k, bad)
        end)
    end
    note("the other eye's camera: %s", table.concat(list, "; "))
end
local function same_output(m, s) -- what the game says of its camera's output goes for both
    for _, k in ipairs({ "HorizontalScreenScale", "Cutscene" }) do
        local v = m.out:call("get_" .. k)
        if v ~= s[k] then
            s[k] = v
            s.out:call("set_" .. k, v)
            if (S.outputs or 0) < 30 then S.outputs = (S.outputs or 0) + 1 note("%s %s", k, tostring(v)) end
        end
    end
end
local function numbers(tag, c)
    local p, q, r = J.get_Position:call(c.joint), J.get_Rotation:call(c.joint), c.out:call("get_Region")
    note("%s: at %.2f %.2f %.2f, turn %.3f %.3f %.3f %.3f, fov %s, vertical %s, aspect %s, near %s, far %s", tag, p.x, p.y, p.z, q.x, q.y, q.z, q.w, tostring(C.FOV[1]:call(c.cam)),
        tostring(C.VerticalEnable[1]:call(c.cam)), tostring(C.AspectRatio[1]:call(c.cam)), tostring(C.NearClipPlane[1]:call(c.cam)), tostring(C.FarClipPlane[1]:call(c.cam)))
    note("%s: output %s, region %.2f %.2f %.2f %.2f, quality %s, scale %s, interleaved %s, type %s, mode %s, distortion %s, own layer %s, film %s", tag, tostring(c.out:call("get_RenderOutputID")),
        r:get_field("l"), r:get_field("t"), r:get_field("r"), r:get_field("b"), tostring(c.out:call("get_ImageQuality")), tostring(c.out:call("get_HorizontalScreenScale")), tostring(c.out:call("get_Interleave")),
        tostring(c.out:call("getOutputType")), tostring(c.out:call("getRenderMode")), tostring(c.out:call("get_DistortionType")), tostring(c.out:call("get_UseCustomSceneLayer")), tostring(c.out:call("get_Cutscene")))
end
local function what_is_drawn(m)
    local function size(w, h, half, times) return string.format("%d x %d%s in %d frames", w, h, half and ", half of its columns" or "", times) end
    local a, b, c, d, e, f, g, h = vr.drawn()
    local used, all = memory()
    note("way %d: left %s; right %s; video memory %d of %d MB; method %s, anti-aliasing %s, sharpness %s, temporal %s", S.way, size(a, b, c, d), size(e, f, g, h), used, all,
        tostring(WHOLE_GAME.method[1]:call(m.config)), tostring(WHOLE_GAME.smooth[1]:call(m.config)), tostring(WHOLE_GAME.sharp[1]:call(m.config)), tostring(m.tone and m.tone:call("getTemporalAA")))
end

---------------------------------------------------------------- interfaces: they float where the game's camera looks
local HIDDEN = { PillarBoxBehavior = true, GameOverFadeBehavior = true, DangerScreenBehavior = true } -- they cover the screen
local ON_THINGS = { ReticleBehavior = true, FloatIconBehavior = true, RogueFloatIconBehavior = true, CombatIconBehavior = true, DefenseItemIconBehavior = true, DefenseUpIconBehavior = true,
    ZombieFinishIconBehavior = true, RogueEnemyGaugeBehavior = true, RogueFlyTextBehavior = true } -- on something of the scene: exactly over it
local guis = { known = 0, named = {}, names = 0, reticles = {} }
local aim = 5
local function classify(a)
    local g = sdk.to_managed_object(sdk.to_ptr(a))
    local go = g and g:call("get_GameObject")
    if not go then return end
    local what, mesh, list = nil, false, {}
    for _, x in ipairs(parts(go)) do
        local name = x:get_type_definition():get_full_name()
        what = what or name:match("^app%.ropeway%.gui%.(%w+)$")
        mesh = mesh or name == RENDER .. "Mesh"
        list[#list + 1] = name:gsub("^app%.ropeway%.", "")
    end
    local how, far, size = vr.PANEL, HUD_FAR, HUD_SIZE
    if mesh then how = vr.LEAVE elseif HIDDEN[what] then how = vr.HIDE elseif what == "ReticleBehavior" then far, size = aim, 1 guis.reticles[a] = true elseif ON_THINGS[what] then far, size = ICON_FAR, 1 end
    vr.gui(a, how, far, size)
    guis.known = guis.known + 1
    local name = tostring(go:call("get_Name"))
    if not guis.named[name] and guis.names < 120 then
        guis.named[name], guis.names = true, guis.names + 1
        note("interface %s: %s (%s)", name, how == vr.HIDE and "hidden" or how == vr.LEAVE and "as it is" or string.format("at %.1f m", far), table.concat(list, ", "))
    end
end
local function forget()
    vr.forget()
    guis.known, guis.reticles = 0, {}
end
-- The reticle goes as far as what it points at, so both eyes see it there.
local function reticle(pos, turn)
    if not next(guis.reticles) then return end
    local cams, hit = single("camera.CameraSystem"), nil
    for _, k in ipairs({ "Aim", "Character", "Terrain" }) do
        if not hit and cams:call("get_IsHitView" .. k) == true then
            local v = cams:call("get_HitView" .. k .. "Position")
            if v and v:get_field("_HasValue") == true then hit = v:get_field("_Value") end
        end
    end
    local far = hit and (hit - pos):dot(turn * FRONT) or 10
    aim = aim + (max(0.7, min(20, far)) - aim) * 0.3
    for a in pairs(guis.reticles) do vr.far(a, aim) end
end

---------------------------------------------------------------- in and out
local function whole(m, had) -- the game's camera has all the picture again
    if m.vignette then m.tone:call("setVignetting", m.vignette) m.vignette = nil end
    bad_back(m)
    m.out:call("set_Region", rect(0, 0, 1, 1))
    m.out:call("set_ManualAspectUse", m.manual == true)
    m.out:call("set_RenderOutputID", m.id or 31)
    if had then put(OUTPUT, m.out, had) end
    m.out:call("Cut")
end
local function put_back() -- the game never sees its camera moved
    local m = main
    local w = m and m.was
    if not w then return end
    m.was = nil
    try("camera back", function()
        J.set_LocalRotation:call(m.joint, w.turn)
        J.set_LocalPosition:call(m.joint, w.pos)
    end)
    try("lens back", function() for k, c in pairs(C) do if w[k] ~= nil then c[2]:call(m.cam, w[k]) end end end)
end
local function leave(why)
    if not S.split then return end
    S.split, S.calm, S.hide, S.blink, S.from = false, 0, HIDE_OUT, 0, nil
    put_back()
    local m, s = main, second
    if m then
        local had = m.had
        m.had = nil
        if had then try("way of drawing", function() put(WHOLE_GAME, m.config, had) end) end
        try("whole picture", function() if valid(m.go) then whole(m, had) end end)
    end
    if s then
        try("other eye", function()
            if not valid(s.go) then second = nil return end
            s.out:call("set_Region", rect(0, 0, 0, 0))
            s.go:call("set_DrawSelf", false)
        end)
    end
    note("on the big screen: %s", tostring(why))
end
local function destroy()
    local s = second
    second = nil
    if s then try("other eye", function() if valid(s.go) then fn("via.GameObject", "destroy(via.GameObject)"):call(nil, s.go) end end) end
end
local function enter()
    local ready, all = vr.attach()
    if not ready or not rays_off() then return end
    local m = find_main()
    if not m then return end
    if not all and not S.told then
        S.told, S.way = true, OWN_WAY -- the only one that goes without that function
        log.info("the function of the scenes was not taken over: things near the edges can leave a trail")
    end
    improve(WAYS[S.way])
    if not possible(S.way) then
        S.way = OWN_WAY
        log.info("@way " .. OWN_WAY)
    end
    if m ~= main then
        if main then log.info("the game has another camera") end
        destroy()
        forget()
        main = m
    end
    if second and not valid(second.go) then second = nil log.info("the other eye's camera went away with the scene") end
    open_lens()
    config_on()
    if not second then build(m) end
    local s = second
    m.id, m.manual = m.out:call("get_RenderOutputID"), m.out:call("get_ManualAspectUse")
    m.config, m.had = config():add_ref(), {}
    read(OUTPUT, m.out, m.had)
    read(WHOLE_GAME, m.config, m.had)
    choose(m)
    S.split = true -- from here, leave() undoes it
    if m.id ~= 1 then m.out:call("set_RenderOutputID", 1) end
    m.out:call("set_ManualAspectUse", true) -- half the picture, but the game goes on seeing a camera as wide as the screen
    m.out:call("set_Region", rect(0, 0, 0.5, 1))
    if m.tone then
        local off = const(RENDER .. "ToneMapping.Vignetting", "Disable")
        local v = m.tone:call("getVignetting")
        if v ~= nil and v ~= off then m.vignette = v m.tone:call("setVignetting", off) end
    end
    bad_off(m)
    same_output(m, s)
    hold(m, s)
    s.out:call("set_Region", rect(0.5, 0, 1, 1))
    s.go:call("set_DrawSelf", true)
    m.out:call("Cut")
    s.out:call("Cut")
    S.hide, S.since, S.short, S.far = HIDE_IN, n, 0, 0
    note("inside the game (output %s), way %d; the game's: quality %s, half %s, method %s, anti-aliasing %s, sharpness %s", tostring(m.id), S.way, tostring(m.had.quality), tostring(m.had.half), tostring(m.had.method),
        tostring(m.had.smooth), tostring(m.had.sharp))
end

---------------------------------------------------------------- every frame
local function look(count) -- both cameras go to the player's eyes, just before the game draws
    local m, s = main, second
    hold(m, s)
    local pos, turn = J.get_Position:call(m.joint), J.get_Rotation:call(m.joint)
    local w = { pos = J.get_LocalPosition:call(m.joint), turn = J.get_LocalRotation:call(m.joint) }
    for k, c in pairs(C) do w[k] = c[1]:call(m.cam) end
    m.was = w
    local half = tan(rad(w.FOV) / 2)
    if w.VerticalEnable then vr.panel(pos, turn, half * w.AspectRatio, half) else vr.panel(pos, turn, half, half / w.AspectRatio) end
    reticle(pos, turn)

    local head, facing = vr.pose()
    centre(head, facing, count)
    world.yaw = yaw_of(turn, world.yaw)
    local face, back = around_y(world.yaw), around_y(-here.yaw)
    local gaze = (face * (back * facing)):normalized()
    local at, side = pos + face * (back * (head - here.pos)), gaze * Vector3f.new(lens.gap / 2, 0, 0)
    J.set_Rotation:call(m.joint, gaze) J.set_Position:call(m.joint, at - side)
    J.set_Rotation:call(s.joint, gaze) J.set_Position:call(s.joint, at + side)
    -- The true projection of each eye is set aside; this is for whatever only looks at the camera's numbers.
    for _, c in ipairs({ m.cam, s.cam }) do
        C.VerticalEnable[2]:call(c, true) C.FOV[2]:call(c, lens.fov) C.AspectRatio[2]:call(c, lens.aspect)
    end
    C.NearClipPlane[2]:call(s.cam, w.NearClipPlane) C.FarClipPlane[2]:call(s.cam, w.FarClipPlane)
    vr.eyes(m.cam, s.cam, lens[1], lens[2], lens[3], lens[4])
    vr.shot(hidden() and vr.NOTHING or vr.INSIDE, head, facing, lens[1], lens[2], lens[3], lens[4])
end
local function keep(t) -- what the game changes in its camera
    local m, s = main, second
    bad_off(m)
    same_output(m, s)
    if S.small == nil then programs(m, s) end
    pace(m, s, t)
    if #s.pairs == 0 then return end
    S.pair = (S.pair or 0) % #s.pairs + 1
    local p = s.pairs[S.pair]
    follow(p[1], p[2])
    if s.ldr == p[2] then share(p[1], p[2]) end
end
local function trouble(name, e)
    failed(name, e)
    leave("something failed")
    destroy()
    S.fails, S.wait = S.fails + 1, n + 120
    if S.fails >= 5 and not S.off then
        S.off = true
        log.info("@screen")
        config_back()
    end
end
local function same_camera() -- the scene can have gone away with both
    local cams = single("camera.CameraSystem")
    return valid(main.go) and valid(second.go) and cams ~= nil and cams:call("get_MainCamera") == main.go
end
re.on_pre_application_entry("BeginRendering", function()
    if S.split then
        local ok, e = pcall(function() if same_camera() then look(S.count) else leave("another camera") end end)
        if not ok then trouble("look", e) end
    end
    if S.hide > 0 then
        S.hide = S.hide - 1
        if not S.split then vr.shot(vr.NOTHING) end
    elseif S.blink > 0 then
        S.blink = S.blink - 1
    end
end)
re.on_application_entry("EndRendering", put_back)
re.on_frame(function()
    n = n + 1
    local asked, count, on, way, t, every, gpu = vr.asks()
    local another = S.asked ~= nil and way ~= S.asked
    S.count, S.asked, S.every, S.gpu = count, way, every, gpu
    local twice, who = vr.twice()
    if twice ~= S.twice then
        S.twice = twice
        if twice <= 20 then note("the game gave a block of video memory back twice, %d so far: %s", twice, who) end
    end
    local yes, why = false, "the player wants the big screen"
    if asked and on and not S.off then yes, why = moment() elseif asked then why = S.off and "it does not work" or "the headset is off" end
    if why ~= S.why then
        S.why, S.changes = why, (S.changes or 0) + 1
        if S.changes <= 200 then note("now: %s", why) end
    end
    S.calm = yes and S.calm + 1 or 0
    if S.split then
        local ok, e = pcall(function()
            if not yes then leave(why) elseif same_camera() then
                if another then next_way(main, second) end
                keep(t)
            end
        end)
        if not ok then trouble("keep", e) end
    elseif S.calm >= CALM and n >= S.wait then
        local ok, e = pcall(enter)
        if not ok then trouble("enter", e) end
    end
    if S.config and not asked then config_back() end
    if guis.known >= 300 then forget() end
    for _ = 1, 8 do
        local a = vr.new_gui()
        if not a then break end
        try("interface", classify, a)
    end
    if S.split and not S.numbers and n - S.since > 40 then
        S.numbers = true
        try("numbers", function() numbers("left", main) numbers("right", second) what_is_drawn(main) end)
    end
    if n % 900 == 0 and S.split then
        local ms, most, kb = __cost()
        note("scripts: %.2f ms per frame, %.2f at most, %d KB, %d interfaces, %d errors", ms, most, kb, guis.known, errors)
        told_way()
    end
end)
re.on_script_reset(function()
    leave("the mod is going away")
    destroy()
    config_back()
end)
log.info("ready to go inside the game")
