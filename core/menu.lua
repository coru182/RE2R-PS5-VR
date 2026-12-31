
-- SPDX-License-Identifier: GPL-3.0-or-later
-- The menu: a board made with the game's own pieces, rectangles and texts of via.gui, in an interface of ours. It borrows the
-- file of one of the game's interfaces, with all that is in it hidden. It does not know what its options do.
--   local m = new_menu({ title = , foot = , back = , corner = , options = { ... } })    foot: what the buttons do; back: the same, inside of
--                                     one of its options; corner: over it, small. An option: { label, help = , and
--       get = , set = , values = { { value, text }... }                one of a list
--       get = , set = , low = , high = , by = , unit =                 a number
--       act = function() end                                           something to do
--       group = { ... } }                                              more options
--       page = { { text, text }... } }                                 something to read
--   m.prepare()                       now and then while the player plays: true once it can be opened, false while it is being made: then, in
--                                     every frame, so nobody sees what it borrows
--   m.show()  m.shut()  m.open
--   m.step(buttons, x, y, seconds)    in every frame, with the controller as the system gives it
--   m.address()                       of its via.gui.GUI
-- It goes after core/scene.lua, in the same file.
;(function() -- with room for its own names
local UP, RIGHT, DOWN, LEFT, CIRCLE, CROSS = 0x10, 0x20, 0x40, 0x80, 0x2000, 0x4000
local WAYS = UP | RIGHT | DOWN | LEFT
local FIRST, NEXT = 0.38, 0.09          -- seconds: held, before it repeats and between repeats
local WHITE, SOFT, GREY, LINE = 0xFFFFFFFF, 0xFFD0D0D0, 0xFF989898, 0x60FFFFFF -- alpha, blue, green, red
local BOARD, ROW, EDGE, THIN = 1040, 56, 44, 48 -- pixels, of 1920 x 1080. THIN: a row of a page
local DONORS = { "GUI_RemainingBullet", "GUI_Reticle", "GUI_CombatIcon", "GUI_Shortcut" }
local KIND = { box = "via.gui.Rect", text = "via.gui.Text" }
-- The width of each letter, from the space to the tilde, in hundredths of its size: measured on the console with the game's font.
local WIDE = {}
for i, w in ipairs({ 33, 25, 36, 68, 58, 87, 75, 22, 41, 41, 47, 61, 26, 42, 26, 46, 68, 68, 68, 68, 68, 68, 68, 68, 68, 68, 35, 35, 56, 61, 56, 54, 90, 74, 65, 76, 83, 59, 60, 88, 83, 30, 47, 71, 56, 97, 82, 92, 62, 92, 66, 58, 64, 81, 74,
    108, 76, 71, 69, 40, 46, 40, 50, 50, 33, 57, 65, 53, 64, 60, 35, 60, 58, 26, 26, 54, 27, 86, 58, 65, 65, 64, 35, 42, 36, 58, 52, 74, 53, 53, 49, 34, 28, 34, 61 }) do WIDE[31 + i] = w end
for i, c in utf8.codes("áéíóúñÁÉÍÓÚÑ¿¡") do WIDE[c] = WIDE[({ [0xE1] = 97, [0xE9] = 101, [0xED] = 105, [0xF3] = 111, [0xFA] = 117, [0xF1] = 110, [0xC1] = 65, [0xC9] = 69, [0xCD] = 73, [0xD3] = 79, [0xDA] = 85, [0xD1] = 78, [0xBF] = 63, [0xA1] = 33 })[c]] end
local EM, RAISE = 0.895, 0.28           -- from the height of a line to the size of its letters, and how much lower the font sits
local function wide(s, px)
    local w = 0
    for _, c in utf8.codes(s) do w = w + (WIDE[c] or 60) end
    return w * px * EM / 100
end
local function lines(s, px, most)       -- cut where the words end
    local out, now = {}, ""
    for word in s:gmatch("%S+") do
        local longer = now == "" and word or now .. " " .. word
        if now ~= "" and wide(longer, px) > most then out[#out + 1], now = now, word else now = longer end
    end
    out[#out + 1] = now
    return out
end
local M = {}                            -- methods, looked for only once
local function call(o, t, name, ...)
    local k = t .. name
    local m = M[k]
    if not m then
        m = sdk.find_type_definition(t):get_method(name) or error(t .. "." .. name .. " does not exist")
        M[k] = m
    end
    return m:call(o, ...)
end
-- The game does not take two pieces with the same name, and the new ones have none. The name is a pointer to its letters: here, to
-- the ones of a text of the game that stays.
local names = {}
local function name_of(k)
    names[k] = names[k] or sdk.create_managed_string("re2vr_" .. k):add_ref()
    return names[k]:get_address() + 0x14
end

function new_menu(o)
    local m, at = { open = false, options = o.options, wide = wide, lines = lines, room = BOARD - 2 * EDGE }, 1
    local go, gui, view, pool, used, made, asked
    local last, held, again = 0, 0, 0
    local page                          -- the option whose page is open
    local now, above                    -- the list that is seen, and the ones that led to it, each one with where it was
    local size, colour

    ---------------------------------------------------------------- its pieces
    local function forget() go, gui, view, asked, pool, used, made = nil, nil, nil, nil, { box = {}, text = {} }, { box = 0, text = 0 }, 0 end
    forget()
    local function alive() return go ~= nil and go:call("get_Valid") == true end
    function m.address() return gui and gui:get_address() end
    function m.prepare()
        if go and not alive() then forget() m.open = false end -- it went away with the scene
        if view then return true end
        if not go then
            local scenes = sdk.find_type_definition("via.SceneManager")
            local scene, GUI = sdk.call_native_func(sdk.get_native_singleton("via.SceneManager"), scenes, "get_CurrentScene"), sdk.typeof("via.gui.GUI")
            for _, name in ipairs(DONORS) do
                local from = scene and scene:call("findGameObject(System.String)", name)
                local its = from and from:call("getComponent(System.Type)", GUI)
                local file = its and its:call("get_Asset")
                if file then
                    go = sdk.find_type_definition("via.GameObject"):get_method("create(System.String, via.Folder)"):call(nil, "re2vr_menu", from:call("get_Folder")):add_ref()
                    gui = go:call("createComponent(System.Type)", GUI):add_ref()
                    gui:call("set_Segment", its:call("get_Segment") or 0)
                    gui:call("set_RenderOutputID", 31)
                    gui:call("set_Asset", file)
                    log.info("the menu is made with the file of " .. name)
                    return false
                end
            end
            return nil -- nothing to borrow from yet
        end
        if gui:call("get_Ready") ~= true then return false end
        local v = gui:call("get_View")
        if not v then return false end
        local piece, k = v:call("get_Child"), 0
        while piece and k < 300 do
            piece:call("set_ForceInvisible", true)
            piece, k = piece:call("get_Next"), k + 1
        end
        go:call("set_DrawSelf", false)
        view = v:add_ref()
        log.info(string.format("the menu is ready, %d pieces hidden", k))
        return true
    end
    local function measure(piece, t, name, w, h)
        size = size or ValueType.new(sdk.find_type_definition("via.Size"))
        size:set_field("w", w + 0.0) size:set_field("h", h + 0.0)
        call(piece, t, name, size)
    end
    local function make(kind)
        local t = KIND[kind]
        local piece = sdk.create_instance(t)
        if not piece then error("no " .. t) end
        piece = piece:add_ref()
        made = made + 1
        local flags = piece:read_dword(0x50)
        piece:write_qword(0x10, name_of(made))
        if flags & 0x40 ~= 0 then piece:write_dword(0x50, flags & ~0x40) end -- the letters are not for it to free
        if view:call("addChild", piece) ~= true then error("the game does not take a " .. t) end
        piece:call("set_ControlPoint", 0)
        if kind == "text" then
            piece:call("set_AutoWrap", false) piece:call("set_DisableMessageTag", true)
            piece:call("set_PageAlignment", 0) piece:call("set_LetterAlignment", 0)
            piece:call("set_GlowEnable", false) piece:call("set_ShadowEnable", false)
            piece:call("set_FontSlot", 0)
            measure(piece, t, "set_RegionSize", 1900, 200)
        end
        return { piece = piece, on = true }
    end
    local function put(kind, x, y, w, h, c, s) -- the next one, over the ones before: only what is different
        local n = used[kind] + 1
        local e, t, order = pool[kind][n], KIND[kind], (used.box + used.text + 1) * 4
        if not e then e = make(kind) pool[kind][n] = e end
        used[kind] = n
        if e.order ~= order then call(e.piece, "via.gui.PlayObject", "set_Priority", order) e.order = order end
        if e.x ~= x or e.y ~= y then call(e.piece, t, "set_Position", Vector3f.new(x, y, 0)) e.x, e.y = x, y end
        if e.w ~= w or e.h ~= h then measure(e.piece, t, kind == "box" and "set_Size" or "set_FontSize", w, h) e.w, e.h = w, h end
        if e.c ~= c then
            colour = colour or ValueType.new(sdk.find_type_definition("via.Color"))
            colour:set_field("rgba", c)
            call(e.piece, t, "set_Color", colour)
            e.c = c
        end
        if s and e.s ~= s then call(e.piece, t, "set_Message", s) e.s = s end
        if not e.on then call(e.piece, "via.gui.PlayObject", "set_Visible", true) e.on = true end
    end
    local function box(x, y, w, h, c) put("box", x, y, w, h, c) end
    local function write(s, x, y, px, c, side) -- side: 1 to end at x
        put("text", x - (side and wide(s, px) * side or 0), y - px * RAISE, px * EM, px * EM, c, s)
    end

    ---------------------------------------------------------------- how it looks
    local function value(x)
        local v = x.get()
        for _, c in ipairs(x.values or {}) do if c[1] == v then return c[2] end end
        return string.format("%+d%s", v, x.unit or "")
    end
    local function board(h, title, foot) -- where it is
        used.box, used.text = 0, 0
        local x, y = (1920 - BOARD) / 2, (1080 - h) / 2
        local right, low = x + BOARD - EDGE, y + h
        box(x, y, BOARD, h, 0xF0100F0E)
        box(x, y, BOARD, 2, LINE) box(x, low - 2, BOARD, 2, LINE)
        write(title, x + EDGE, y + 32, 46, WHITE)
        if o.corner then write(o.corner, right, y + 52, 24, GREY, 1) end
        box(x + EDGE, y + 98, BOARD - 2 * EDGE, 1, LINE)
        write(foot, right, low - 44, 24, GREY, 1)
        return x, y, right, low
    end
    local function read_page()
        local x, y, right = board(118 + #page.page * THIN + 74, page[1], o.back)
        for i, e in ipairs(page.page) do
            local top = y + 108 + (i - 1) * THIN
            if i % 2 == 1 then box(x + EDGE - 16, top, BOARD - 2 * EDGE + 32, THIN, 0x20A8A8A8) end
            write(e[1], x + EDGE, top + 10, 28, SOFT)
            write(e[2], right, top + 10, 28, WHITE, 1)
        end
    end
    local function list()
        local x, y, right, low = board(118 + #now.options * ROW + 156, now.title, above[1] and o.back or o.foot)
        for i, e in ipairs(now.options) do
            local top, on = y + 108 + (i - 1) * ROW, i == at
            if on then
                box(x + EDGE - 16, top + 2, BOARD - 2 * EDGE + 32, ROW - 4, 0x50A8A8A8)
                box(x + EDGE - 16, top + 2, 4, ROW - 4, WHITE)
            end
            write(e[1], x + EDGE, top + 12, 32, on and WHITE or SOFT)
            if e.get then
                local v = value(e)
                if on then v = "<  " .. v .. "  >" end
                write(v, right, top + 12, 32, on and WHITE or SOFT, 1)
            elseif e.group or e.page then
                write(">", right, top + 12, 32, on and WHITE or GREY, 1)
            end
        end
        box(x + EDGE, low - 146, BOARD - 2 * EDGE, 1, LINE)
        for i, s in ipairs(lines(now.options[at].help or "", 26, BOARD - 2 * EDGE)) do if i <= 2 then write(s, x + EDGE, low - 132 + (i - 1) * 34, 26, SOFT) end end
    end
    local function draw()
        if page then read_page() else list() end
        for kind, all in pairs(pool) do
            for i = used[kind] + 1, #all do
                local e = all[i]
                if e.on then call(e.piece, "via.gui.PlayObject", "set_Visible", false) e.on = false end
            end
        end
    end

    ---------------------------------------------------------------- how it is used
    function m.show()
        if not (view and alive()) then return false end
        m.open, at, last, held, page = true, 1, ~0, 0, nil -- what is pressed now does not count
        now, above = { title = o.title, options = o.options }, {}
        draw()
        go:call("set_DrawSelf", true)
        return true
    end
    function m.shut()
        if not m.open then return end
        m.open = false
        if alive() then go:call("set_DrawSelf", false) end
    end
    local function change(x, by)
        local v = x.get()
        if x.values then
            local k = 1
            for i, c in ipairs(x.values) do if c[1] == v then k = i end end
            v = x.values[(k - 1 + by) % #x.values + 1][1]
        else
            v = math.max(x.low, math.min(x.high, v + by * x.by))
        end
        if v ~= x.get() then x.set(v) end
    end
    local function press(b, fresh)
        local x = now.options[at]
        if page then
            if b & (CIRCLE | CROSS | LEFT) ~= 0 and fresh then page = nil end
        elseif b & (UP | DOWN) ~= 0 then
            at = (at - 1 + (b & DOWN ~= 0 and 1 or -1)) % #now.options + 1
        elseif b & CIRCLE ~= 0 then
            if not above[1] then return m.shut() end
            now, at = above[#above].list, above[#above].at
            above[#above] = nil
        elseif x.group then
            if b & (CROSS | RIGHT) ~= 0 and fresh then
                above[#above + 1] = { list = now, at = at }
                now, at = { title = x[1], options = x.group }, 1
            end
        elseif x.page then
            if b & (CROSS | RIGHT) ~= 0 and fresh then page = x end
        elseif b & CROSS ~= 0 and x.act then
            m.shut()
            return x.act()
        elseif x.get and (b & (LEFT | RIGHT) ~= 0 and (fresh or not x.values) or b & CROSS ~= 0 and fresh) then
            change(x, b & LEFT ~= 0 and -1 or 1)
        end
        if m.open then draw() end
    end
    function m.step(b, x, y, t)
        if not m.open then return end
        if not alive() then m.open = false return end
        if b & WAYS == 0 then b = b | (y > 0.6 and UP or y < -0.6 and DOWN or x < -0.6 and LEFT or x > 0.6 and RIGHT or 0) end
        local down = b & ~last
        last = b
        if down ~= 0 then
            held, again = down & WAYS, t + FIRST
            press(down, true)
        elseif b & held == 0 then
            held = 0
        elseif t >= again then
            again = t + NEXT
            press(held, false)
        end
    end
    function m.close() -- for good
        m.shut()
        if alive() then sdk.find_type_definition("via.GameObject"):get_method("destroy(via.GameObject)"):call(nil, go) end
        forget()
    end
    return m
end
end)()
