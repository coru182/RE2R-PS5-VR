-- SPDX-License-Identifier: GPL-3.0-or-later
-- The inside of the game. While the player plays, RE2 draws two cameras in each frame, one on each half of the
-- picture: the left one is its own, the right one is ours, and both go where the player's eyes are: where the eyes of the
-- character are, or behind, where the game has its camera. In menus, maps, films and fades there is one camera, as always,
-- and the headset shows it on a big screen. The player chooses in a menu (core/menu.lua), and with the Sense controllers has the
-- hands of the character (core/hands.lua). From the menu, too, the item box gets things to try (core/box.lua).
-- A line of the log that starts with @ is for the player: the loader turns it into a notification.
local APP, RENDER = "app.ropeway.", "via.render."
local CALM, HIDE_IN, HIDE_OUT, HIDE_WAY, HIDE_EYES = 6, 12, 5, 20, 7 -- frames: with nothing going on before going in, and hidden after going in, out, to another way of drawing and to other eyes
local MARGIN = 1.5                       -- degrees drawn beyond what the headset shows: the head turns while the picture is on its way
local AWAY = 1.2                         -- metres: the player has gone somewhere else in the room
local HUD_FAR, HUD_SIZE = 2.0, 0.8       -- metres, and how much of what the game's camera sees
local ICON_FAR = 2.5
local MENU_FAR, MENU_SIZE = 1.5, 0.75
local n = 0                              -- frames
local S = { calm = 0, hide = 0, blink = 0, way = 1, split = false, off = false, fails = 0, wait = 0, every = 11111, gpu = 0, short = 0, far = 0, twice = 0 }
local main, second                       -- the game's camera and ours: go, cam, out, joint
-- What the player chooses. up and front: of the eyes, in centimetres. blend: one of BLENDS. hands: the player's, not the game's. tilt: of
-- what they hold, in degrees. walk: to where the player looks. raise: the character aims when the gun goes up. torch: the flashlight goes
-- along where the hand points, not as the character holds it. load: "parts", the gun by its parts, or with the button, and then the game does it;
-- "manual", only by its parts: the button takes the magazine out; "belt", the left hand takes ammunition from the belt to the gun and that is all;
-- "button", nothing but it. holster: the guns are put away at the hip and over the shoulder. turn: degrees that the right stick turns at once, 0
-- if it does it little by little. gaze: the picture is sharper where the player looks, 1 yes, 2 more, 3 with a lens there. cross: the crosshair is seen. buzz: how much the controllers move, 2 all, 1 half, 0 nothing. messages: the player is told
-- how it goes and what a gun needs, and not only what fails: it is the loader who does it, see chosen() in src/loader.c
local CHOICE = { first = true, up = 0, front = 0, blend = 1, hands = true, tilt = 0, walk = true, raise = true, torch = false, load = "parts", holster = true, turn = 0, cross = true, buzz = 2, crisp = true, gaze = 0, messages = true }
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
local OWN_EYES = { PLAYER = true, PLAYER_SIGHT = true } -- when something grabs the character, it is seen from behind
for _, f in ipairs(def(APP .. "camera.CameraControlType"):get_fields()) do
    if f:is_static() then TYPES[f:get_data(nil)] = f:get_name() end
end
local kind = "?"
local function camera() local cams = single("camera.CameraSystem") return cams and TYPES[cams:call("get_BusyCameraType")] or "?" end
local function moment() -- whether the player is playing. If not, what is going on
    local flow, gui, fade, cams = single("gamemastering.MainFlowManager"), single("gui.GUIMaster"), single("FadeManager"), single("camera.CameraSystem")
    if not (flow and gui and fade and cams) then return false, "the game is starting" end
    local t = camera()
    if t ~= "INTERPOLATION" and t ~= kind then -- on its way from one to another
        kind = t
        S.kinds = (S.kinds or 0) + 1
        if S.kinds <= 100 then note("camera %s", t) end
    end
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
    { "get_SSRSetting", "set_SSRSetting", const(RENDER .. "RenderConfig.OptionSetting", "OFF") }, -- what shines reflects what is on the screen: another thing for each eye, and it takes many frames to settle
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
    { quality = 0.9 },               -- all the columns. The quality is the part of the full size that is drawn, across and down
    { quality = 0.9, alone = true }, -- the same, each frame by itself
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
-- How much of each picture is new. The game says three of every hundred parts: in a headset that is a trail behind each edge, and around
-- shadows and lights. The first one is what the newer games of the same engine do in theirs.
local BLENDS = { { rate = 10, sharp = 0.333 }, { rate = 4, sharp = 0.2 }, { alone = true } }
local TONE = both(RENDER .. "ToneMapping", { mode = "TemporalAA", rate = "_AntiAliasingBlendRate", sharp = "_Sharpness" })
for _, b in ipairs(BLENDS) do b.mode = const(RENDER .. "ToneMapping.TemporalAA", "Manual") end
local function blend(m, as_it_was) -- what the game says is kept for when it goes back
    local want, had, ours = BLENDS[CHOICE.blend], m.tones, m.our_tones
    if not m.tone then return end
    if as_it_was or WAYS[S.way].half or not want.rate then want = nil end
    for k, c in pairs(TONE) do
        if want then
            local v = c[1]:call(m.tone)
            if abs(v - want[k]) > 0.001 then
                if not ours[k] or abs(v - ours[k]) > 0.001 then had[k] = v end
                c[2]:call(m.tone, want[k])
                ours[k] = want[k]
            end
        elseif had[k] ~= nil then
            c[2]:call(m.tone, had[k])
            had[k], ours[k] = nil, nil
        end
    end
end
local function read(list, o, to) for k, c in pairs(list) do to[k] = c[1]:call(o) end end
local function put(list, o, want) -- only what is different
    for k, c in pairs(list) do
        local v, w = c[1]:call(o), want[k]
        if v ~= w and not (type(w) == "number" and abs(v - w) < 0.001) then c[2]:call(o, w) end
    end
end
local function hold(m, s) put(OUTPUT, m.out, S.want) put(OUTPUT, s.out, S.want) put(WHOLE_GAME, m.config, S.want) blend(m) end
local function choose(m) -- from what the game had
    local w, had = WAYS[S.way], m.had
    S.want = { quality = w.now or w.quality, half = w.half and had.half or false, method = w.half and had.method or NORMAL, smooth = (w.alone or BLENDS[CHOICE.blend].alone) and FXAA or had.smooth,
        sharp = not w.half and (S.sharp or (CHOICE.crisp or CHOICE.gaze > 0) and S.can_sharpen and SHARP) or had.sharp }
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
    local sharp, plain, own = select(9, vr.drawn())
    if sharp == nil then return end
    S.small, S.can_sharpen = sharp or plain, sharp
    note("to make the picture big again: a sharp way %s, a plain one %s; the game itself takes the %s one", tostring(sharp), tostring(plain), own and "sharp" or "plain")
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
    local m = { go = go:add_ref(), cam = cam:add_ref(), out = out:add_ref(), joint = joint:add_ref(), effects = {}, bad = {}, tones = {}, our_tones = {} }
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
local guis = { known = 0, named = {}, names = 0, reticles = {}, crosses = {}, icons = {} }
local aim = 5
local PLACE = fn("via.Transform", "get_Position")
local menu -- core/menu.lua, once it is needed
local function classify(a)
    local g = sdk.to_managed_object(sdk.to_ptr(a))
    local go = g and g:call("get_GameObject")
    if not go then return end
    local what, by, mesh, list = nil, nil, false, {}
    for _, x in ipairs(parts(go)) do
        local name = x:get_type_definition():get_full_name()
        if not what then what, by = name:match("^app%.ropeway%.gui%.(%w+)$"), x end
        mesh = mesh or name == RENDER .. "Mesh"
        list[#list + 1] = name:gsub("^app%.ropeway%.", "")
    end
    local how, far, size = vr.PANEL, HUD_FAR, HUD_SIZE
    if mesh then how = vr.LEAVE
    elseif menu and menu.address() == a then how, far, size = vr.MENU, MENU_FAR, MENU_SIZE
    elseif HIDDEN[what] then how = vr.HIDE
    elseif what == "ShortcutBehavior" then how, guis.weapons = vr.GAZE, { o = by:add_ref(), go = go:add_ref(), x = 960, y = 386 }
    elseif what == "ReticleBehavior" then how, far, size = vr.THING, aim, 1 guis.reticles[a], guis.crosses[a] = how, { o = by:add_ref(), go = go:add_ref() }
    elseif ON_THINGS[what] then how, far, size = vr.THING, ICON_FAR, 1 guis.icons[a] = { go = go:add_ref(), place = go:call("get_Transform"):add_ref() } end
    vr.gui(a, how, far, size)
    guis.known = guis.known + 1
    local name = tostring(go:call("get_Name"))
    if not guis.named[name] and guis.names < 120 then
        guis.named[name], guis.names = true, guis.names + 1
        note("interface %s: %s (%s)", name, how == vr.HIDE and "hidden" or how == vr.LEAVE and "as it is" or string.format("at %.1f m", far), table.concat(list, ", "))
    end
end
local MARK, RED = 0.35, { 1, 0.08, 0.05, 1 } -- seen through the sight of a gun: how big the crosshair is, of its size, and its colour
local function red(on)
    for a, c in pairs(guis.crosses) do
        if not valid(c.go) then guis.crosses[a] = nil
        elseif on or c.was then
            local panel = c.o:get_field("<PanelMain>k__BackingField")
            if on and panel then
                c.was = c.was or panel:call("get_ColorScale")
                local colour = ValueType.new(def("via.Float4"))
                for i, v in ipairs(RED) do colour:write_float(4 * (i - 1), v) end
                panel:call("set_ColorScale", colour)
            elseif panel then
                panel:call("set_ColorScale", c.was)
                c.was = nil
            end
        end
    end
end
local function no_mark() -- the crosshair is as the game has it
    if not S.through then return end
    S.through = false
    try("the mark of the sight", red, false)
end
local function forget()
    no_mark()
    vr.forget()
    guis.known, guis.reticles, guis.crosses, guis.icons, guis.weapons = 0, {}, {}, {}, nil
end
-- What the game draws over something of the scene goes where that is, so both eyes see it there. Seen from the eyes of the character it
-- is closer than for the game's camera: it is made smaller around that point, to look as big as the game wants.
local function over(a, far, point, pos, eye)
    if S.eyes then vr.far(a, far, max(0.2, min(1.5, (point - eye):length() / max(0.1, (point - pos):length()))), point) else vr.far(a, far) end
end
local function icons(pos, turn, eye)
    local front = turn * FRONT
    for a, icon in pairs(guis.icons) do -- the game leaves the object of each icon over what it is for
        if valid(icon.go) then
            local p = PLACE:call(icon.place)
            local far = p:length() > 0.001 and (p - pos):dot(front) or 0
            if far < 0.3 or far > 40 then
                far = S.eyes and max(1, (eye - pos):dot(front) + 1) or ICON_FAR
                p = pos + front * far
            end
            over(a, far, p, pos, eye)
        else
            guis.icons[a] = nil
        end
    end
end
local function goes_on(panel, far)
    for a, how in pairs(guis.reticles) do
        if how ~= panel then guis.reticles[a] = panel vr.gui(a, panel, far, 1) end
        vr.far(a, far)
    end
end
local function reticle(pos, turn, eye, wide, high, side)
    if not next(guis.reticles) then return end
    local spot = S.hands and S.hands.aim()
    local through = spot ~= nil and S.hands.through(spot, { eye - side, eye + side })
    if through or S.through then
        try("the mark of the sight", red, through)
        if through and not S.through then S.sighted = (S.sighted or 0) + 1 if S.sighted <= 5 then note("the player looks through the sight of the gun, at something that is %.1f m away", (spot - eye):length()) end end
        S.through = through
    end
    if not CHOICE.cross and not through then return goes_on(vr.HIDE, aim) end
    if spot then -- over what the gun in the hand points at, as big as the game wants
        local far, k = (spot - eye):length(), through and MARK or 1
        vr.panel(vr.AIM, eye, vr.facing(eye - spot, Vector3f.new(0, 1, 0)), wide * k, high * k)
        return goes_on(vr.AIM, far)
    end
    goes_on(vr.THING, aim)
    local cams, hit = single("camera.CameraSystem"), nil
    for _, k in ipairs({ "Aim", "Character", "Terrain" }) do
        if not hit and cams:call("get_IsHitView" .. k) == true then
            local v = cams:call("get_HitView" .. k .. "Position")
            if v and v:get_field("_HasValue") == true then hit = v:get_field("_Value") end
        end
    end
    local far = hit and (hit - pos):dot(turn * FRONT) or 10
    aim = aim + (max(0.7, min(20, far)) - aim) * 0.3
    for a in pairs(guis.reticles) do over(a, aim, pos + turn * FRONT * aim, pos, eye) end
end

-- The weapons of the four directions, while the player changes from one to another: in the middle of where they look, wherever that is. It goes
-- there by itself, a bit after the head.
local LAGS, FOLLOWS = 10, 0.25           -- degrees that it can be behind, and seconds that it takes
local AS_WIDE, AS_HIGH = 0.7646, 0.43    -- tangents: what the game's camera sees most of the time. It is less when the character aims, and this stays as big
local function middle_of(w) -- of the four that are seen, in pixels of 1920 by 1080
    for _, k in ipairs({ "PanelMain", "PanelSub" }) do
        local panel, at = w.o:get_field(k), {}
        if panel and panel:call("get_ActualVisible") == true then
            for i, side in ipairs({ "Left", "Right", "Top", "Bottom" }) do
                local slot = w.o:get_field(k .. "Slot" .. side)
                at[i] = slot and slot:call("get_GlobalPosition")
                if not at[i] then return nil end
            end
            local x, y, wide, high = (at[1].x + at[2].x) / 2, (at[3].y + at[4].y) / 2, abs(at[1].x - at[2].x), abs(at[3].y - at[4].y)
            if wide > 50 and wide < 800 and high > 50 and high < 800 and x > 200 and x < 1720 and y > 100 and y < 980 then return x, y end
            return nil
        end
    end
end
local function weapons(v)
    local w = guis.weapons
    if not w then return end
    if n % 10 == 0 then
        if not valid(w.go) then guis.weapons = nil return end
        local x, y = middle_of(w)
        if x and abs(x - w.x) + abs(y - w.y) > 25 then -- the one that is chosen can move a bit
            w.x, w.y, w.told = x, y, (w.told or 0) + 1
            if w.told <= 5 then note("the middle of the weapons to choose from is at %.0f %.0f", x, y) end
        end
    end
    local to = vr.facing(v.faced * Vector3f.new(0, 0, 1), Vector3f.new(0, 4, 0) + v.faced * Vector3f.new(0, 1, 0)) -- almost without leaning to a side
    local off = w.turn and deg(2 * math.acos(min(1, abs((w.turn:inverse() * to).w)))) or 180
    w.turn = off > 90 and to or w.turn:slerp(to, max(min(1, S.every / 1e6 / FOLLOWS), (off - LAGS) / max(off, 0.01))):normalized()
    local q, far = v.face * w.turn, HUD_FAR * HUD_SIZE
    vr.panel(vr.GAZE, v.at - q * Vector3f.new((w.x / 960 - 1) * AS_WIDE * far, (1 - w.y / 540) * AS_HIGH * far, 0), q, AS_WIDE, AS_HIGH)
end

---------------------------------------------------------------- the eyes of the character
-- Its body stays. Its head and hair are not drawn, but their shadow is.
local EYES_UP, EYES_FRONT = 0.07, 0.07   -- metres, from the joint of the head, which is where the neck ends, to between the eyes
local SWAY = 0.4                         -- seconds. With each step the head goes up and down and to the sides: that makes people sick, so the view only follows what lasts longer
local LOST = 1                           -- metres: it was taken somewhere else
local DRAWN = { fn(RENDER .. "Mesh", "get_DrawDefault"), fn(RENDER .. "Mesh", "set_DrawDefault") }
local body                               -- of whom the player plays: go, place, head, dress, gone
local function show_head()
    if not body then return end
    for _, g in pairs(body.gone) do try("head", function() if valid(g.go) then DRAWN[2]:call(g.mesh, true) end end) end
    body.gone = {}
end
local function hide_mesh(mesh)
    if mesh and DRAWN[1]:call(mesh) == true then
        local a = mesh:get_address()
        if not body.gone[a] then body.gone[a] = { mesh = mesh:add_ref(), go = mesh:call("get_GameObject"):add_ref() } end
        DRAWN[2]:call(mesh, false)
    end
end
local function hide_head() -- in every frame: with other clothes the game makes them again
    local d = body and body.dress
    if not d then return end
    hide_mesh(d:call("get_Face"))
    hide_mesh(d:call("get_Hair"))
    local hat = d:call("get_AccessoryObject")
    if valid(hat) then hide_mesh(comp(hat, RENDER .. "Mesh")) end
end
local tried = { n = -100 }               -- one without a head, or not yet
local function find_body()
    local people = single("PlayerManager")
    local go = people and people:call("get_CurrentPlayer")
    if not valid(go) then return nil end
    if body and body.go == go and J.get_Valid:call(body.head) == true then return body end
    if tried.go == go:get_address() and n - tried.n < 30 then return nil end
    tried.go, tried.n = go:get_address(), n
    show_head() -- of the one before
    body = nil
    local place = go:call("get_Transform")
    local head, dress = place:call("getJointByName(System.String)", "head"), comp(go, APP .. "survivor.SurvivorCostumeChanger")
    if head then body = { go = go:add_ref(), place = place:add_ref(), head = head:add_ref(), dress = dress and dress:add_ref(), gone = {} } end
    S.bodies = (S.bodies or 0) + 1
    if S.bodies <= 60 then note("the character is %s: head %s, clothes %s", tostring(go:call("get_Name")), tostring(head ~= nil), tostring(dress ~= nil)) end
    return body
end
local function eyes_at(yaw) -- without the sway
    local place = PLACE:call(body.place)
    local off = J.get_Position:call(body.head) - place
    if not body.off or (off - body.off):length() > LOST then body.off = off end
    body.off = body.off + (off - body.off) * min(1, S.every / 1e6 / SWAY)
    return place + body.off + Vector3f.new(0, EYES_UP + CHOICE.up / 100, 0) + around_y(yaw) * Vector3f.new(0, 0, -EYES_FRONT - CHOICE.front / 100)
end
-- The game lights what its camera looks at. From inside, that is a lamp on the forehead.
local lamps = {}
local function lamps_back()
    for _, go in pairs(lamps) do try("lamp", function() if valid(go) then go:call("set_DrawSelf", true) end end) end
    lamps = {}
end
local function lamps_off()
    local all = single("SweetLightManager")
    all = all and all:get_field("ContextList")
    for _, x in ipairs(all and all:get_elements() or {}) do
        local lamp = x:get_field("RefController")
        local go = lamp and lamp:call("get_GameObject")
        if valid(go) and go:call("get_DrawSelf") == true then
            go:call("set_DrawSelf", false)
            local a = go:get_address()
            lamps[a] = lamps[a] or go:add_ref()
        end
    end
end
local function from_behind()
    if S.eyes then note("seen from behind") end
    if S.hands then S.hands.leave() end
    S.eyes = false
    show_head()
    lamps_back()
end
local function see(m, s) -- through those eyes, or from behind
    local want = CHOICE.first and OWN_EYES[kind] == true and find_body() ~= nil
    if want and n % 30 == 0 then try("lamps", lamps_off) end -- other places can have others
    if want == (S.eyes == true) then return end
    if want then
        S.eyes, body.off = true, nil
        note("seen with the eyes of the character")
        try("lamps", lamps_off)
    else
        from_behind()
    end
    m.out:call("Cut")
    s.out:call("Cut")
    S.hide = max(S.hide, HIDE_EYES)
end

---------------------------------------------------------------- in and out
local function whole(m, had) -- the game's camera has all the picture again
    blend(m, true)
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
    no_mark()
    from_behind()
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
    see(m, s)
    S.hide, S.since, S.short, S.far = HIDE_IN, n, 0, 0
    note("inside the game (output %s), way %d; the game's: quality %s, half %s, method %s, anti-aliasing %s, sharpness %s", tostring(m.id), S.way, tostring(m.had.quality), tostring(m.had.half), tostring(m.had.method),
        tostring(m.had.smooth), tostring(m.had.sharp))
end

---------------------------------------------------------------- every frame
local function there() -- whether the character is, to see with its eyes
    if S.eyes and not (valid(body.go) and J.get_Valid:call(body.head) == true) then from_behind() end
    return S.eyes == true
end
local function view(count) -- where the player is in the game: once in each frame, before anything of the character is moved
    local v = S.view
    if v and v.n == n and v.eyes == S.eyes then return v end
    v = { n = n, eyes = S.eyes }
    local turn = J.get_Rotation:call(main.joint)
    v.head, v.facing, v.left, v.left_turn, v.right, v.right_turn = vr.pose()
    centre(v.head, v.facing, count)
    if S.stand then here.pos, S.stand, S.board = v.head, nil, nil end
    if not S.eyes or OWN_EYES[camera()] then world.yaw = yaw_of(turn, world.yaw) end -- the way to another camera is not for the eyes of the character
    v.yaw, v.face, v.back = world.yaw, around_y(world.yaw), around_y(-here.yaw)
    v.place = S.eyes and PLACE:call(body.place) or nil
    v.from, v.moved, v.faced = S.eyes and eyes_at(world.yaw) or J.get_Position:call(main.joint), v.back * (v.head - here.pos), v.back * v.facing
    v.gaze = (v.face * v.faced):normalized()
    v.at = v.from + v.face * v.moved
    S.view = v
    return v
end
function catch_up(v) -- the game can move its character after the view has been made. Returns how much
    if not v.place then return nil end
    local place = PLACE:call(body.place)
    local by = place - v.place
    if by:length() < 1e-5 then return nil end
    v.place, v.from, v.at = place, v.from + by, v.at + by
    return by
end
local function look(count) -- both cameras go to the player's eyes, just before the game draws
    local m, s = main, second
    hold(m, s)
    if there() then hide_head() end -- here, after whatever the game says in its frame
    local pos, turn = J.get_Position:call(m.joint), J.get_Rotation:call(m.joint)
    local w = { pos = J.get_LocalPosition:call(m.joint), turn = J.get_LocalRotation:call(m.joint) }
    for k, c in pairs(C) do w[k] = c[1]:call(m.cam) end
    m.was = w
    local half, wide, high = tan(rad(w.FOV) / 2), nil, nil
    if w.VerticalEnable then wide, high = half * w.AspectRatio, half else wide, high = half, half / w.AspectRatio end

    local v = view(count)
    catch_up(v)
    local gaze, at = v.gaze, v.at
    local side = gaze * Vector3f.new(lens.gap / 2, 0, 0)

    vr.panel(vr.THING, pos, turn, wide, high)
    if S.eyes then vr.panel(vr.PANEL, v.from, v.face, wide, high) else vr.panel(vr.PANEL, pos, turn, wide, high) end
    reticle(pos, turn, at, wide, high, side)
    icons(pos, turn, at)
    try("the weapons to choose from", weapons, v)
    if menu and menu.open then -- where the player was looking when it opened
        S.board = S.board or { at = v.moved, yaw = yaw_of(v.faced, 0) }
        vr.panel(vr.MENU, v.from + v.face * S.board.at, around_y(v.yaw + S.board.yaw), 0.83, 0.467)
    end
    J.set_Rotation:call(m.joint, gaze) J.set_Position:call(m.joint, at - side)
    J.set_Rotation:call(s.joint, gaze) J.set_Position:call(s.joint, at + side)
    -- The true projection of each eye is set aside; this is for whatever only looks at the camera's numbers.
    for _, c in ipairs({ m.cam, s.cam }) do
        C.VerticalEnable[2]:call(c, true) C.FOV[2]:call(c, lens.fov) C.AspectRatio[2]:call(c, lens.aspect)
    end
    C.NearClipPlane[2]:call(s.cam, w.NearClipPlane) C.FarClipPlane[2]:call(s.cam, w.FarClipPlane)
    vr.eyes(m.cam, s.cam, lens[1], lens[2], lens[3], lens[4])
    vr.shot(hidden() and vr.NOTHING or vr.INSIDE, v.head, v.facing, lens[1], lens[2], lens[3], lens[4])
end
local function keep(t) -- what the game changes in its camera
    local m, s = main, second
    bad_off(m)
    same_output(m, s)
    see(m, s)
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

---------------------------------------------------------------- the menu: both sticks pressed and let go
local function remember() -- for when the game is opened another time: the loader writes it down
    local c = CHOICE
    if c.spanish == nil then -- until the player says: the language of the game, or the one there was when there was only one
        c.spanish = vr.SPANISH or try("language", function() return fn("via.gui.GUISystem", "get_MessageLanguage"):call(nil) == const("via.Language", "Spanish") end) == true
        note("the player reads %s", c.spanish and "Spanish" or "English")
    end
    log.info("@keep " .. (1 | (c.first and 0 or 2) | c.blend << 2 | (c.up + 64) << 4 | (c.front + 64) << 11 | (c.hands and 0 or 1) << 18 | (c.walk and 0 or 1) << 19 | (c.tilt // 5 & 15) << 20 | (c.raise and 0 or 1) << 24 | (c.torch and 1 or 0) << 25
        | ({ parts = 0, button = 1, belt = 2, manual = 3 })[c.load] << 26 | (S.reads or 0) << 28 | (c.turn // 15 + 1) // 2 << 30 | (c.cross and 0 or 1) << 32 | (2 - c.buzz) << 33 | (c.crisp and 0 or 1) << 35 | (c.spanish and 2 or 1) << 36
        | (c.holster and 0 or 1) << 38 | (c.messages and 0 or 1) << 39 | (S.holds or 0) << 40 | (S.twins or 0) << 42 | (S.glass or 0) << 44 | c.gaze << 46 | (S.gazes or 0) << 48))
end
local function remind(v)
    local b, up, front, tilt = v >> 2 & 3, (v >> 4 & 127) - 64, (v >> 11 & 127) - 64, ((v >> 20 & 15 ~ 8) - 8) * 5
    local turn, buzz = ({ [0] = 0, 30, 45 })[v >> 30 & 3], 2 - (v >> 33 & 3)
    if v & 1 == 0 or v >> 36 & 3 > 2 or v >> 50 ~= 0 or not BLENDS[b] or abs(up) > 30 or abs(front) > 30 or abs(tilt) > 30 or not turn or buzz < 0 then return end
    local c = CHOICE
    c.first, c.blend, c.up, c.front, c.hands, c.walk, c.tilt, c.raise, c.torch = v & 2 == 0, b, up, front, v >> 18 & 1 == 0, v >> 19 & 1 == 0, tilt, v >> 24 & 1 == 0, v >> 25 & 1 == 1
    c.load, c.turn, c.cross, c.buzz, S.reads = ({ [0] = "parts", "button", "belt", "manual" })[v >> 26 & 3], turn, v >> 32 & 1 == 0, buzz, v >> 28 & 3
    c.crisp, c.spanish, c.holster, c.messages = v >> 35 & 1 == 0, ({ false, true })[v >> 36 & 3], v >> 38 & 1 == 0, v >> 39 & 1 == 0
    S.holds, S.twins, S.glass, c.gaze, S.gazes = v >> 40 & 3, v >> 42 & 3, v >> 44 & 3, v >> 46 & 3, v >> 48 & 3
    if c.gaze > 0 then note("chosen another time: sharper where the player looks, way %d", c.gaze) end
    note("chosen another time: %s, eyes %+d and %+d cm, blend %d, hands %s at %+d degrees, aims %s, walks to %s, flashlight %s, loads by %s, turns %s, crosshair %s, vibration %d, %s, %s, messages %s", c.first and "first person" or "third person", up, front, b,
        c.hands and "of the player" or "of the game", tilt, c.raise and "with the gun up" or "with a button", c.walk and "where the player looks" or "the front", c.torch and "along the hand" or "as it is held", "the " .. c.load,
        turn == 0 and "little by little" or turn .. " degrees at once", c.cross and "on" or "off", buzz, c.crisp and "sharper than the game" or "as sharp as in the game", c.holster and "guns are put away on the body" or "guns are not put away on the body", c.messages and "on" or "only of what fails")
end
local function mark() -- the player says that something is wrong: how everything is at that moment, for whoever reads the report
    S.marks = (S.marks or 0) + 1
    note("MARKED BY THE PLAYER, %d: %s, %s, camera %s, picture %d, %d ms of the GPU", S.marks, S.split and "inside the game" or "on the big screen", tostring(S.why), tostring(kind), n, (S.gpu or 0) // 1000)
    remember()
    if S.split then try("mark", function() numbers("left", main) what_is_drawn(main) end) end
    if S.hands then try("mark, hands", function() note("%s", S.hands.report()) end) end
    log.info("@marked")
end
-- The eyes of the player are looked at only if they choose it. It is written down before the first time, as with the rest of what the game
-- does not do by itself: if it is the last thing that happens twice, it is not tried again until the player chooses it again.
local TWICE, GOES = 2, 3                 -- S.gazes: 0 never tried, 1 and 2 the times that it did not get to the end, 3 it works
local WRITTEN, ENOUGH, NO_EYES = 180, 450, 900 -- frames: for the loader to write it down, that it has to work for, and that the eyes can be missing for
local function follow_eyes()
    local g = S.gaze or {}
    S.gaze = g
    if CHOICE.gaze == 0 or g.off then
        if g.on then vr.follow(0) note("not sharper where the player looks from now on: %s", vr.followed()) end
        g.on, g.since = nil, nil
        return
    end
    if not g.since then
        if not S.split then return end
        if S.gazes == TWICE then
            g.off = true
            note("the game did not get to the end of this the last times: it is not made sharper where the player looks")
            return log.info("@noeyes")
        end
        g.since, g.seen = n, nil
        if S.gazes ~= GOES then
            S.gazes = (S.gazes or 0) + 1
            remember()
        end
    end
    if S.gazes ~= GOES and n - g.since < WRITTEN then return end
    local works, seen = vr.follow(CHOICE.gaze)
    g.on = g.on or n
    if works == nil then
        g.off = true
        note("it cannot be made sharper where the player looks: %s", vr.followed())
        return log.info("@noeyes")
    end
    if works and not g.works then
        g.works = n
        note("sharper where the player looks: %s", vr.followed())
    end
    if g.works and S.gazes ~= GOES and n - g.works > ENOUGH then
        S.gazes = GOES
        remember()
    end
    if seen then g.seen = n end
    if g.works and not g.told and n - max(g.seen or 0, g.works) > NO_EYES then
        g.told = true
        note("the headset does not see the eyes of the player: it is the middle of the view that is sharper")
        log.info("@eyes")
    end
    if n % 900 == 0 and S.split then note("%s; the eyes %s", vr.followed(), seen and "are seen" or "are NOT seen") end
end
local function options()
    if CHOICE.spanish == nil then remember() end
    local function T(en, es) return CHOICE.spanish and es or en end
    local function choice(k, label, help, o, after)
        o[1], o.help = label, help
        o.get = function() return CHOICE[k] end
        o.set = function(v)
            CHOICE[k] = v
            note("the player chooses: %s %s", k, tostring(v))
            remember()
            if after then after() end
        end
        return o
    end
    local function group(label, help, list) return { label, help = help, group = list } end
    local function centimetres(k, label, help) return choice(k, label, help, { low = -30, high = 30, by = 2, unit = " cm" }) end
    return {
        choice("first", T("Camera", "Cámara"), T("First person: through the eyes of the character. When something grabs you, you see it from outside until you get free.",
            "Primera persona: ves con los ojos del personaje. Cuando algo te agarra, lo ves desde afuera hasta que te soltás."),
            { values = { { true, T("First person", "Primera persona") }, { false, T("Third person", "Tercera persona") } } }, function() S.stand = true end),
        { T("Picture", "Imagen"), help = T("Inside the game, or on a big screen in front of you.", "Adentro del juego, o en una pantalla grande adelante tuyo."),
            values = { { true, T("Inside the game", "Adentro del juego") }, { false, T("Big screen", "Pantalla grande") } }, get = function() return S.inside end, set = function(v) S.inside = v vr.inside(v) end },
        { T("Centre the view", "Centrar la vista"), help = T("What you are looking at now becomes the front.", "Lo que estás mirando ahora pasa a ser el frente."), act = vr.recentre },
        group(T("View", "Vista"), T("Where your eyes are, the smoothing and the crosshair.", "Dónde están tus ojos, el suavizado y la mira."), {
            centimetres("up", T("Eye height", "Altura de los ojos"), T("First person only: higher or lower than the eyes of the character.", "Solo en primera persona: más arriba o más abajo que los ojos del personaje.")),
            centimetres("front", T("Eyes forward", "Ojos hacia adelante"), T("First person only: raise it if you see the inside of the neck or of the clothes.", "Solo en primera persona: subilo si ves el cuello o la ropa por dentro.")),
            choice("blend", T("Smoothing", "Suavizado"), T("How much of the pictures before stays in each one. Less of it leaves less of a trail, and rougher edges.", "Cuánto queda de los cuadros anteriores en cada uno. Con menos hay menos rastro, y bordes más serruchados."),
                { values = { { 1, T("Normal", "Normal") }, { 2, T("Little", "Poco") }, { 3, T("None", "Nada") } } }, function() if S.split then change(main, second, HIDE_EYES) end end),
            choice("crisp", T("Sharpness", "Nitidez"), T("The picture is made a little bigger for the headset. The sharper way keeps more detail, with harder outlines.",
                "La imagen se agranda un poco para el visor. La forma más nítida conserva más detalle, con bordes más marcados."),
                { values = { { true, T("Sharper", "Más nítida") }, { false, T("As in the game", "Como en el juego") } } }, function() if S.split then choose(main) end end),
            choice("gaze", T("Sharper where you look", "Más nítida donde mirás"), T("The headset looks at your eyes, and the picture is sharper right there. With a lens: to see if it finds the place, what you look at is bigger.",
                "El visor mira tus ojos y la imagen es más nítida justo ahí. Con lupa: para ver si le acierta, lo que mirás se ve más grande."),
                { values = { { 0, T("No", "No") }, { 1, T("Yes", "Sí") }, { 2, T("Yes, more", "Sí, más") }, { 3, T("With a lens, to try it", "Con lupa, para probar") } } }, function()
                    if S.gaze then S.gaze.off, S.gaze.told = nil, nil end
                    if S.gazes == TWICE then S.gazes = 0 end
                    if S.split then choose(main) end
                end),
            choice("cross", T("Crosshair", "Mira"), T("The one of the game, over what the gun points at. Without it you aim with the sights of the gun.", "La del juego, sobre lo que apunta el arma. Sin ella apuntás con la mira del arma."),
                { values = { { true, T("Shown", "Se ve") }, { false, T("Hidden", "No se ve") } } }) }),
        group(T("Movement", "Movimiento"), T("How you turn, and where you walk to.", "Cómo girás, y hacia dónde caminás."), {
            choice("turn", T("Turning", "Girar"), T("With the right stick. At once is easier on the stomach.", "Con el stick derecho. De golpe marea menos."),
                { values = { { 0, T("Smooth", "Suave") }, { 30, T("30 degrees at once", "30 grados de golpe") }, { 45, T("45 degrees at once", "45 grados de golpe") } } }),
            choice("walk", T("Walk towards", "Caminar hacia"), T("First person with the Sense controllers: to where the left stick forwards takes you.", "En primera persona con los Sense: a dónde te lleva el stick izquierdo hacia adelante."),
                { values = { { true, T("Where you look", "Donde mirás") }, { false, T("The front", "El frente") } } }) }),
        group(T("Hands and guns", "Manos y armas"), T("With the Sense controllers: how you aim, reload and light, and how much they vibrate.", "Con los controles Sense: cómo apuntás, recargás y alumbrás, y cuánto vibran."), {
            choice("hands", T("Hands", "Manos"), T("Yours: with the Sense controllers, in first person, the arms go where your hands are and the gun shoots where you point it.",
                "Las tuyas: con los controles Sense, en primera persona, los brazos van con tus manos y el arma tira a donde apuntás."),
                { values = { { true, T("Yours", "Las tuyas") }, { false, T("The game's", "Las del juego") } } }, function() if S.hands then S.hands.leave() end end),
            choice("load", T("Reload", "Recarga"), T("By hand: part by part, see How to reload. Only by hand: Circle drops the magazine. From the belt: only take the ammunition to the gun.",
                "A mano: por partes, mirá Cómo recargar. Solo a mano: Círculo suelta el cargador. Del cinturón: solo llevás la munición hasta el arma."),
                { values = { { "parts", T("By hand or with Circle", "A mano o con Círculo") }, { "manual", T("Only by hand", "Solo a mano") }, { "belt", T("From the belt", "Del cinturón") }, { "button", T("Only with Circle", "Solo con Círculo") } } }),
            choice("holster", T("Put the gun away", "Guardar el arma"), T("With the right grip: a short gun at your right hip, a long one over your right shoulder. There, and the same way, you take it out.",
                "Con el grip derecho: un arma corta en la cadera derecha, una larga sobre el hombro derecho. Ahí mismo, y de la misma forma, la sacás."),
                { values = { { true, T("At the hip or shoulder", "En la cadera o el hombro") }, { false, T("No", "No") } } }),
            choice("raise", T("Aim", "Apuntar"), T("By yourself: with the gun in front of your eyes the character aims, without any button. It walks slowly while it does.", "Al levantarla: con el arma a la altura de los ojos el personaje apunta sin tocar nada. Mientras apunta, camina despacio."),
                { values = { { true, T("Raising the gun", "Al levantar el arma") }, { false, T("With the button", "Con el botón") } } }),
            choice("tilt", T("Gun angle", "Ángulo del arma"), T("Higher or lower than where your hand points, for the gun to be where you feel it.", "Más arriba o más abajo que tu mano, para que el arma quede donde la sentís."), { low = -30, high = 30, by = 5, unit = T(" degrees", " grados") }),
            choice("torch", T("Flashlight", "Linterna"), T("As the character does: it lights to the side of your little finger. Along your hand: where you point. With that hand at the gun, along the barrel.",
                "Como la agarra el personaje: alumbra del lado del meñique. Con tu mano: hacia donde apuntás. Con esa mano en el arma, sale por el caño."),
                { values = { { false, T("As the character does", "Como el personaje") }, { true, T("Along your hand", "Con tu mano") } } }),
            choice("buzz", T("Vibration", "Vibración"), T("Of the Sense controllers, for what your hands do.", "De los controles Sense, con lo que hacen tus manos."),
                { values = { { 2, T("Normal", "Normal") }, { 1, T("Soft", "Suave") }, { 0, T("None", "Nada") } } }) }),
        { T("Sense buttons", "Botones de los Sense"), help = T("What each one does while you play in first person with your hands.", "Qué hace cada uno mientras jugás en primera persona con tus manos."), page = {
            { T("Right trigger", "Gatillo derecho"), T("Shoot: the character aims by itself", "Disparar: el personaje apunta solo") },
            { T("Right grip", "Grip derecho"), T("Aim", "Apuntar") },
            { T("Right grip at your hip or shoulder", "Grip derecho en la cadera o el hombro"), T("Put the gun away, or take it out", "Guardar el arma, o sacarla") },
            { T("Circle", "Círculo"), T("Reload. If only by hand: magazine out", "Recargar. Si es solo a mano: soltar el cargador") },
            { T("R3, a tap", "R3, un toque"), T("Change ammunition", "Cambiar la munición") },
            { T("Left trigger, a tap", "Gatillo izquierdo, un toque"), T("Flashlight", "Linterna") },
            { T("Left trigger + left stick", "Gatillo izquierdo + stick izquierdo"), T("Change weapon", "Cambiar de arma") },
            { T("Left grip", "Grip izquierdo"), T("Knife or grenade, or hold the gun", "Cuchillo o granada, o sostener el arma") },
            { T("Left grip, and move the right hand", "Grip izquierdo y mover la derecha"), T("Cut with the knife", "Cortar con el cuchillo") },
            { T("Left grip at your belt", "Grip izquierdo en el cinturón"), T("Ammunition: take it to the gun", "Munición: llevala hasta el arma") },
            { T("Cross", "Cruz"), T("Action", "Acción") },
            { T("Triangle", "Triángulo"), T("Inventory", "Inventario") },
            { T("L3", "L3"), T("Run", "Correr") },
            { T("Options", "Options"), T("Pause; held, the map", "Pausa; mantenido, el mapa") },
            { T("L3 + R3", "L3 + R3"), T("This menu", "Este menú") } } },
        { T("How to reload", "Cómo recargar"), help = T("Each kind of gun, part by part. All of it with your left hand and its grip.", "Cada clase de arma, por partes. Todo con la mano izquierda y su grip."), page = {
            { T("Pistol, submachine gun: 1", "Pistola o subfusil: 1"), T("Grip at the butt: the magazine falls", "Grip en la culata: cae el cargador") },
            { T("2", "2"), T("Grip at your belt, and take the new one to it", "Grip en el cinturón, y llevá el nuevo hasta ahí") },
            { T("3, if it was empty", "3, si estaba vacía"), T("Grip on the slide: pull it back and let go", "Grip en la corredera: tirá para atrás y soltá") },
            { T("In a hurry", "Recarga rápida"), T("The new one in your hand, Circle, and it goes in", "El nuevo en la mano, Círculo, y entra") },
            { T("Shotgun: to load it", "Escopeta: para cargarla"), T("Grip at your belt, one shell each time", "Grip en el cinturón, un cartucho cada vez") },
            { T("after each shot", "después de cada tiro"), T("Hold the pump: back and forwards", "Sosteniendo la bomba: para atrás y para adelante") },
            { T("Revolver, grenades: 1", "Revólver o granadas: 1"), T("Grip in the middle of the gun: it opens", "Grip en el medio del arma: se abre") },
            { T("2", "2"), T("Grip at your belt, and take the rounds to it", "Grip en el cinturón, y llevá las balas hasta ahí") },
            { T("3", "3"), T("Grip again, or a flick of the wrist: it closes", "Grip otra vez, o sacudir la muñeca: se cierra") },
            { T("The rest", "Las demás"), T("Grip at your belt, and take it to the gun", "Grip en el cinturón, y llevá la munición al arma") },
            { T("Circle", "Círculo"), T("All of it, as in the game", "Todo eso solo, como en el juego") },
            { T("Circle, if only by hand", "Círculo, si es solo a mano"), T("The magazine falls, or the gun opens", "Cae el cargador, o se abre el arma") } } },
        { T("Fill the item box", "Llenar el baúl"), help = T("X: guns, ammunition, knives, grenades and medicine to try. Open any item box to take them. If you save the game, they stay in it.",
            "X: armas, balas, cuchillos, granadas y curas para probar. Abrí cualquier baúl para sacarlas. Si guardás la partida, quedan ahí."), act = function() log.info(try("item box", fill_box) and "@box" or "@nobox") end },
        group(T("Something is wrong?", "¿Algo anda mal?"), T("Tell what failed: mark the moment, and then send the report.", "Avisá qué falló: marcá el momento y después mandá el informe."), {
            { T("Mark this moment", "Marcar este momento"), help = T("X: the report keeps how everything is right now: where you are, the gun and your hands. Do it as soon as something odd happens.",
                "X: el informe guarda cómo está todo ahora: dónde estás, el arma y tus manos. Hacelo apenas pase algo raro."), act = mark },
            { T("Send the report", "Mandar el informe"), help = T("Where it is, and what it has.", "Dónde está y qué tiene."), page = {
                { "1", T("Close the game, for the report to be whole", "Cerrá el juego, para que el informe esté entero") },
                { "2", T("Copy /data/re2vr/re2vr.txt from the console", "Copiá /data/re2vr/re2vr.txt de la consola") },
                { "3", T("Take it to github.com/coru182/RE2R-PS5-VR", "Llevalo a github.com/coru182/RE2R-PS5-VR") },
                { "", T("Issues, New issue: say what happened", "En Issues, New issue: contá qué pasó") },
                { T("It has", "Tiene"), T("what the mod did, step by step", "lo que hizo el mod, paso a paso") },
                { T("It does not have", "No tiene"), T("names, accounts or network addresses", "nombres, cuentas ni direcciones de red") } } } }),
        choice("messages", T("Debug messages", "Mensajes de debug"), T("What the mod says on the screen: how it goes, and what a gun needs to be loaded. With No it only speaks if something fails, or if you ask for it.",
            "Lo que el mod avisa en pantalla: cómo va, y qué le falta al arma para recargarla. Con No, solo avisa si algo falla o si se lo pedís."),
            { values = { { true, T("Yes", "Sí") }, { false, "No" } } }),
        choice("spanish", "Language / Idioma", T("Of this menu and of the messages.", "De este menú y de los avisos."), { values = { { false, "English" }, { true, "Español" } } }, function() S.reopen = true end),
    }, T("VR options", "Opciones de VR"), T("Left and right: change     X: choose     O: close", "Izquierda y derecha: cambiar     X: elegir     O: cerrar"), T("Left and right: change     X: choose     O: back", "Izquierda y derecha: cambiar     X: elegir     O: volver")
end
local MENU_FAILS, MENU_AGAIN, MENU_WAIT, MENU_HELD = 5, 45, 180, 180 -- times; frames: from one to the next try, to be ready in, once it is asked for, and at most, for the button that closes it
local function with_menu(name, f, ...) -- it can fail without taking anything else with it
    local ok, v = pcall(f, ...)
    if ok then return v end
    failed("menu, " .. name, v)
    S.menu_fails, S.menu_wait = (S.menu_fails or 0) + 1, n + MENU_AGAIN
    if menu then pcall(menu.shut) end
    if S.menu_fails >= MENU_FAILS and menu then
        pcall(menu.close)
        menu = nil
    end
end
local function tapped(playing)
    if menu and menu.open then return menu.shut() end
    if not playing then return vr.recentre() end
    S.board = nil
    S.wanted = n
end
local function open_menu()
    if menu and n >= (S.menu_wait or 0) and with_menu("show", menu.show) then S.wanted = nil return log.info("the menu opens") end
    if menu and n - S.wanted < MENU_WAIT then return end
    CHOICE.first, S.stand, S.wanted = not CHOICE.first, true, nil -- without it, at least this
    remember()
    log.info(CHOICE.first and "@first" or "@third")
end
local function tend_menu(playing, t)
    local taps, buttons, x, y, kept, lamp, turn = vr.pad(S.quiet == true)
    S.stick_x, S.stick_y, S.turn_x, S.buttons = x, y, turn, buttons
    S.wants_light, S.lamp = S.lamp ~= nil and lamp ~= S.lamp, lamp
    if not S.taps then S.taps = taps remind(kept) end
    if taps ~= S.taps then S.taps = taps with_menu("tap", tapped, playing) end
    S.played = playing and (S.played or 0) + 1 or 0
    if not playing then S.wanted = nil end
    if (S.wanted or S.making or S.played > 60 and S.played % 15 == 0) and playing and n >= (S.menu_wait or 0) and (S.menu_fails or 0) < MENU_FAILS then
        S.making = with_menu("prepare", function()
            if not menu then
                local list, title, foot, back = options()
                menu = new_menu({ title = title, foot = foot, back = back, options = list, corner = vr.VERSION })
            end
            return menu.prepare() == false
        end)
    end
    if S.wanted then open_menu() end
    if menu and menu.open then
        if playing then with_menu("step", menu.step, buttons, x, y, t / 1e6) else menu.shut() end
        if S.reopen and menu then -- in the other language
            with_menu("close", menu.close)
            menu, S.wanted = nil, n
        end
        S.reopen = nil
    end
    if menu and menu.open then S.quiet, S.heard = true, n + MENU_HELD else S.quiet = S.quiet and buttons ~= 0 and n < S.heard end -- the button that closes it is not for the game
end
local function same_camera() -- the scene can have gone away with both
    local cams = single("camera.CameraSystem")
    return valid(main.go) and valid(second.go) and cams ~= nil and cams:call("get_MainCamera") == main.go
end
-- The hands: between what the game says of its character and the drawing. They can fail without taking anything else with them.
local HAND_FAILS = 5
local function with_hands(name, f)
    if not S.split or not S.eyes or S.no_hands or not CHOICE.hands then return end
    local ok, e = pcall(f)
    if ok then return end
    failed("hands, " .. name, e)
    S.hand_fails = (S.hand_fails or 0) + 1
    if S.hands then pcall(S.hands.leave) end
    if S.hand_fails >= HAND_FAILS then
        S.no_hands, S.hands = true, nil
        log.info("@hands")
    end
end
re.on_pre_application_entry("LateUpdateBehavior", function()
    with_hands("reach", function()
        if not same_camera() or not there() then return end
        S.hands = S.hands or new_hands()
        S.hands.stepped()
        S.hands.reach(view(S.count))
    end)
end)
re.on_pre_application_entry("UpdateJointExpression", function() if S.hands then with_hands("again", function() if S.view then S.hands.again(S.view) end end) end end)
re.on_application_entry("UpdateJointExpression", function() if S.hands then with_hands("settle", function() S.hands.settle(S.view) end) end end)
local function ask_gun() if S.hands and S.view then with_hands("load", S.hands.ask) end end
re.on_application_entry("UpdateBehavior", ask_gun)
re.on_pre_application_entry("UpdateMotion", ask_gun)
local PUSHED, BACK, R3 = 0.65, 0.35, 4   -- of the way of a stick; and the button under the right one: with it, the stick is for something else
local function turn_at_once(playing) -- whether the right stick is for that
    local x, by, was = S.turn_x or 0, CHOICE.turn, S.turned
    if by == 0 or not playing or not S.split then S.turned = true return false end -- held since before, it does not count
    if S.buttons & R3 ~= 0 then S.turned = true elseif abs(x) < BACK then S.turned = false elseif abs(x) > PUSHED and not was then
        S.turned = true
        try("turn", function()
            single("camera.CameraSystem"):call("addAnglePlayerCamera", rad(x > 0 and -by or by), 0.0)
            main.out:call("Cut") second.out:call("Cut") -- nothing of the picture before is good for this one
        end)
    end
    return true
end
local function tell_hands(playing) -- to the part that reads the controllers
    playing = playing and not (menu and menu.open)
    local doing = (playing and vr.DO_PLAY or 0) | (S.hands and S.hands.doing() or 0) | (turn_at_once(playing) and vr.DO_SNAP or 0)
    if playing and CHOICE.walk and S.split and S.eyes and S.view then
        local a = yaw_of(S.view.faced, 0)
        vr.doing(doing, sin(a), cos(a))
    else
        vr.doing(doing)
    end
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
re.on_application_entry("EndRendering", function()
    put_back()
    if S.hands then S.hands.back() end
end)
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
    local yes, why = moment()
    S.inside = asked
    tend_menu(yes and on, t) -- with the headset off nobody sees it
    tell_hands(yes and on)
    try("the eyes", follow_eyes)
    local plays = yes and on and S.split and S.eyes and not (menu and menu.open)
    if plays and S.hands then with_hands("follow", function() S.hands.follow(S.stick_x, S.stick_y) end) end
    if S.hands and CHOICE.first and CHOICE.hands then try("lamp", function() S.hands.lamp(plays and S.wants_light) end) end -- what the player wants of it goes on in the menus of the game, and while it is seen from outside
    if not asked then yes, why = false, "the player wants the big screen" elseif S.off or not on then yes, why = false, S.off and "it does not work" or "the headset is off" end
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
    if S.hands then try("the sights", S.hands.close) end
    vr.pad(false)
    vr.follow(0)
    if menu then with_menu("close", menu.close) end
    destroy()
    config_back()
end)
log.info("ready to go inside the game")
