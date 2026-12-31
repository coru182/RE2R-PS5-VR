-- SPDX-License-Identifier: GPL-3.0-or-later
-- The sight that a gun has on top. In the game its glass is not as clear as one to look through: it is taken out of the model, and for who
-- looks through it the crosshair is a small red mark, over what the gun points at.
--   local s = new_sights()
--   s.has(gun)          whether it has one like that. gun: as in core/hands.lua
--   s.open(gun)         takes its glass out, a level of detail in each frame: for r.study(), in core/reload.lua. gun.sight: its tube, from then on.
--                       It does that in two ways: its triangles go, and what the model is painted with there is not drawn, if that is only glass
--   s.through(gun, spot, eyes)   whether one of those eyes sees that place through it
--   s.back()            the glass is there again
-- It goes after core/scene.lua and before core/reload.lua, in the same file, and uses what is in the first one.
;(function() -- with room for its own names
local MODEL, MUZZLE = "via.render.Mesh", "vfx_muzzle1"
local SIGHTS = { wp2200 = true, wp3000 = false } -- by the name of the gun. false: it is only looked at, for whoever reads the report
local OVER = 0.025                      -- metres over the barrel: what is higher than that is the sight
local BEHIND = 0.02                     -- and that the glass is at least that far from the eye
local CLEAR, STAYS = 0.95, 1.1          -- how much of the width of the tube counts, and once it is seen through
local COMES = 300                       -- frames that a model can take to come
local GLASS = { "glass", "lens", "reticle" } -- in the names of what a model is painted with

function new_sights()
    local s, on = {}, false
    local TURN, AT = fn("via.Transform", "get_Rotation"), fn("via.Joint", "get_Position")
    local out = {}                       -- the glass that is out, for each model: what was there, in each level of detail, its tube, what is not drawn, and of which guns

    local function paints(all, only) -- finds what is only glass. only: the names of what nothing else is painted with, by their numbers
        local mesh, said, take = all.on[1].mesh, {}, SIGHTS[all.called]
        for i = 0, min(64, mesh:call("get_MaterialNum") or 0) - 1 do
            local name, how = tostring(mesh:call("getMaterialName", i)), ""
            local glass = only[i] ~= nil and only[i] == name
            for _, k in ipairs(GLASS) do glass = glass or name:lower():find(k, 1, true) ~= nil end
            if mesh:call("getMaterialsEnable", i) ~= true then how = ", which was not drawn"
            elseif glass and take then all.paints[#all.paints + 1], how = i, ", which is not drawn any more"
            elseif glass then how = ", which is glass" end
            said[#said + 1] = string.format("%d %s%s", i, name, how)
        end
        note("the sight of the %s: the model is painted with %s", all.called, #said > 0 and table.concat(said, "; "):sub(1, 700) or "nothing that has a name")
    end
    local function draw(all, x, yes) for _, i in ipairs(all.paints) do x.mesh:call("setMaterialsEnable", i, yes) end end -- x: of the guns
    function s.has(g) return SIGHTS[g.called] ~= nil end
    function s.open(g)
        local mesh, muzzle = comp(g.go, MODEL), g.place:call("getJointByName(System.String)", MUZZLE)
        if not (mesh and muzzle) then return nil end
        mesh, muzzle = mesh:add_ref(), muzzle:add_ref()
        local waited = 0
        while mesh:call("get_MeshReady") ~= true do
            coroutine.yield()
            waited = waited + 1
            if not valid(g.go) or waited > COMES then return nil end
        end
        local at, its = mesh:get_address(), { go = g.go, mesh = mesh }
        for _, was in ipairs(out) do
            if was[1] and vr.no_glass(was[1], at) then -- another gun with the same model, or the game has made this one again
                was.on[#was.on + 1], g.sight = its, was.tube
                draw(was, its, false)
                return true
            end
        end
        local barrel, all, level, only = TURN:call(g.place):inverse() * (AT:call(muzzle) - PLACE:call(g.place)), { on = { its }, called = g.called, paints = {} }, 0, nil
        repeat
            local glass, said, tube, glassy = vr.glass(at, barrel.x, barrel.y + OVER, level, all.tube, not SIGHTS[g.called])
            all.tube, only = all.tube or tube, only or glassy
            if glass then
                if #all == 0 then out[#out + 1] = all end
                all[#all + 1] = glass
                g.sight = all.tube
            end
            for _, line in ipairs(said) do note("the sight of the %s: %s", g.called, line) end
            level = level + 1
            coroutine.yield()
            if not valid(g.go) then return nil end
        until #all == 0 or level >= all.tube.levels
        paints(all, only or {})
        if #all == 0 and #all.paints > 0 then out[#out + 1] = all end
        draw(all, its, false)
        return #all > 0 or #all.paints > 0
    end
    function s.through(g, spot, eyes)
        local t = g and g.sight
        local was = on
        on = false
        if not t then return false end
        local q, place = TURN:call(g.place):inverse(), PLACE:call(g.place)
        local to, k = q * (spot - place), was and STAYS or CLEAR
        for _, eye in ipairs(eyes) do
            local from = q * (eye - place)
            local way, gap = to - from, t.back - from.z
            local function inside(z, r) -- of the tube, where that line gets to there
                local p = from + way * ((z - from.z) / way.z)
                return (p.x - t.x) ^ 2 + (p.y - t.y) ^ 2 < (k * r) ^ 2
            end
            on = on or gap > BEHIND and to.z > t.front and inside(t.back, t.at_back) and inside(t.front, t.at_front)
        end
        return on
    end
    function s.back()
        for _, all in ipairs(out) do
            local n = 0
            for _, x in ipairs(all.on) do
                if valid(x.go) then
                    for _, glass in ipairs(all) do n = n + vr.glass_back(glass, x.mesh:get_address()) end
                    draw(all, x, true)
                end
            end
            note("the glass of the sight of the %s: %d triangles are back, and %d of what it is painted with", all.called, n, #all.paints)
        end
        out = {}
    end
    return s
end
end)()

