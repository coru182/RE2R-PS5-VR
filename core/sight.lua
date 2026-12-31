-- SPDX-License-Identifier: GPL-3.0-or-later
-- The sight that a gun has on top. In the game its glass is as solid as the rest of the gun: it is taken out of the model, and for who looks
-- through it the crosshair is a small red mark, over what the gun points at.
--   local s = new_sights()
--   s.has(gun)          whether it has one like that. gun: as in core/hands.lua
--   s.open(gun)         takes its glass out, a level of detail in each frame: for r.study(), in core/reload.lua. gun.sight: its tube, from then on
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

function new_sights()
    local s, on = {}, false
    local TURN, AT = fn("via.Transform", "get_Rotation"), fn("via.Joint", "get_Position")
    local out = {}                       -- the glass that is out, for each model: what was there, in each level of detail, its tube, and of which gun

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
        local at = mesh:get_address()
        for _, was in ipairs(out) do
            if vr.no_glass(was[1], at) then -- another gun with the same model, or the game has made this one again
                was.go, was.mesh, g.sight = g.go, mesh, was.tube
                return true
            end
        end
        local barrel, all, level = TURN:call(g.place):inverse() * (AT:call(muzzle) - PLACE:call(g.place)), { go = g.go, mesh = mesh, called = g.called }, 0
        repeat
            local glass, said, tube = vr.glass(at, barrel.x, barrel.y + OVER, level, all.tube, not SIGHTS[g.called])
            all.tube = all.tube or tube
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
        return #all > 0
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
            if valid(all.go) then for _, glass in ipairs(all) do n = n + vr.glass_back(glass, all.mesh:get_address()) end end
            note("the glass of the sight of the %s: %d triangles are back", all.called, n)
        end
        out = {}
    end
    return s
end
end)()

