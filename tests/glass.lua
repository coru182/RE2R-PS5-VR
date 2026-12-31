-- SPDX-License-Identifier: GPL-3.0-or-later
-- The glass of a sight, taken out of guns made up as the game has its own (tests/model.h): with panes of all kinds, with nothing to take out,
-- and with models that are not as expected, which have to stay as they are. TDB=file, as for the others: build/scene TDB build/scripts.lua tests/glass.lua
local problems, MESH = 0, "via.render.Mesh"
local BARREL = 0.12 -- metres: the sight is from 3 cm over it on
local function check(ok, f, ...)
    if not ok then
        problems = problems + 1
        print("WRONG: " .. string.format(f, ...))
    end
    return ok
end
local function mesh_of(model) -- what the game draws it with
    local m = sim.make(MESH)
    sim.poke(m, 0x290, model)
    return m
end
local function lines(t) return table.concat(t, "\n    ") end

local function all_of(m, only_look) -- in every level of detail, as core/sight.lua does
    local kept, said, tube, only = vr.glass(m, 0, BARREL + 0.03, 0, nil, only_look)
    local all = { kept }
    for level = 1, kept and tube.levels - 1 or 0 do
        local more, lines = vr.glass(m, 0, BARREL + 0.03, level, tube)
        all[#all + 1] = more
        said[#said + 1] = lines[#lines]
    end
    return kept and all, said, tube, only
end
local function names(t) -- of what only the glass is painted with
    local all = {}
    for i, name in pairs(t or {}) do all[#all + 1] = i .. " " .. name end
    return table.concat(all, ", ")
end

for _, how in ipairs({ "sunk", "one", "flush", "halves", "dome", "rings", "inner", "back" }) do
    for _, sides in ipairs({ 12, 16, 24 }) do
        for _, wide in ipairs({ false, true }) do
            local name = string.format("%s, %d sides, %s bits", how, sides, wide and 32 or 16)
            local model = sim.model({ glass = how, sides = sides, levels = 3, wide = wide })
            local m = mesh_of(model)
            local glass, _, _, free = sim.model_state(model)
            check(glass > 0 and free < 30, "%s: it can be seen through from the start, %d", name, free)
            local kept, said, tube = all_of(m, true)
            local _, gone = sim.model_state(model)
            check(not kept and tube and gone == 0 and lines(said):find("to the back: .* radius [12]%.%d"), "%s: it is touched only to look, %d\n    %s", name, gone, lines(said))
            local only
            kept, said, tube, only = all_of(m)
            check(names(only) == "" and lines(said):find("material 0, wp_body_mat: %d+ triangles, %d+ of them in the way"), "%s: what it is painted with: %s\n    %s", name, names(only), lines(said))
            if check(kept, "%s: nothing is taken out\n    %s", name, lines(said)) then
                local _, gone, others, free, odd = sim.model_state(model)
                check(gone == glass and others == 0 and odd == 0, "%s: %d of %d of the glass go, %d of the rest, %d changed\n    %s", name, gone, glass, others, odd, lines(said))
                check(free == 100, "%s: %d of 100 get to the other side\n    %s", name, free, lines(said))
                check(math.abs(tube.x) < 0.0005 and math.abs(tube.y - 0.19) < 0.0005 and math.abs(tube.back - 0.0225) < 0.004 and math.abs(tube.at_back - 0.016) < 0.001 and
                    (how == "back" or math.abs(tube.front - 0.1075) < 0.004 and math.abs(tube.at_front - 0.016) < 0.001), "%s: it is not where it says\n    %s", name, lines(said))
                check(#kept == 3 and tube.levels == 3, "%s: %d levels of %s", name, #kept, tostring(tube.levels))
                local other = mesh_of((sim.model({ glass = how, sides = sides, levels = 3, wide = wide })))
                for i, k in ipairs(kept) do check(vr.no_glass(k, m) and not vr.no_glass(k, other), "%s: whether %d is out", name, i) end
                check(not all_of(m), "%s: more of it goes the second time", name)
                check(vr.glass_back(kept[1], other) == 0, "%s: it is put back in another one", name)
                local back = 0
                for _, k in ipairs(kept) do back = back + vr.glass_back(k, m) end
                local _, gone, others, _, odd = sim.model_state(model)
                check(back == glass and gone == 0 and others == 0 and odd == 0 and not vr.no_glass(kept[1], m), "%s: it is not as it was: %d of %d, %d %d %d", name, back, glass, gone, others, odd)
                check(vr.glass_back(kept[1], m) == 0, "%s: it is put back twice", name)
            end
        end
    end
end
for _, how in ipairs({ "none", "big" }) do
    local model = sim.model({ glass = how, sides = 16, levels = 2 })
    local kept, said = all_of(mesh_of(model))
    local _, gone, others, free = sim.model_state(model)
    check(not kept and gone + others == 0 and free == (how == "none" and 100 or 0) and said[#said] == "nothing there is a round glass", "%s, without a glass: %d and %d go\n    %s", how, gone, others, lines(said))
end
do -- one of so many pieces that it can be something else
    local model = sim.model({ glass = "sunk", sides = 500, levels = 1 })
    local kept, said = all_of(mesh_of(model))
    local _, gone, others = sim.model_state(model)
    check(not kept and gone + others == 0 and said[#said] == "too much of it would go", "one of many pieces: %d and %d go\n    %s", gone, others, lines(said))
end
do -- two levels that are the same one
    local model, file = sim.model({ glass = "sunk", sides = 16, levels = 3 })
    sim.poke(file, 0x108, file + 0x200)
    local kept, said = all_of(mesh_of(model))
    check(kept and #kept == 2 and said[#said - 1]:find("the same as another"), "a level that is another one: %s", kept and #kept or lines(said))
end
-- What is not as expected stays as it is, and it says why.
local function broken(what, f, why)
    local model, file, vertices, indices = sim.model({ glass = "sunk", sides = 16, levels = 3 })
    local m = mesh_of(model)
    f(model, file, vertices, indices, m)
    local ok, kept, said = pcall(all_of, m)
    check(ok and not kept and type(said) == "table" and #said > 0, "%s: %s", what, ok and (kept and "it goes on" or "it does not say why") or tostring(kept))
    check(not why or said[#said] == why, "%s: it says %s", what, tostring(said[#said]))
    if ok and type(said) == "table" then print(string.format("  %s: %s", what, tostring(said[#said]))) end
    local _, gone, others, _, odd = sim.model_state(model)
    check(gone + others + odd == 0, "%s: it is touched, %d %d %d", what, gone, others, odd)
end
broken("no model", function(_, _, _, _, m) sim.poke(m, 0x290, 0) end)
broken("a model that is a number", function(_, _, _, _, m) sim.poke(m, 0x290, 12345) end)
broken("another object", function(model) sim.poke(model, 0, 0x7000000000) end)
broken("no file yet", function(model) sim.poke(model, 0xf0, 0) end)
broken("another file", function(_, file) sim.poke4(file, 0, 0x1234) end)
broken("a file that is being read", function(_, file) sim.poke4(file, 0x10, 0) end)
broken("a file without an end", function(_, file) sim.poke(file, 0x50, 0) end)
broken("levels out of it", function(_, file) sim.poke(file, 0x80 + 0x38, file + 0xff8) end)
broken("a level out of it", function(_, file) sim.poke(file, 0x100, file + 0x1000) end)
broken("a list of groups out of it", function(_, file) sim.poke(file, 0x208, 0x10000) end)
broken("a group out of it", function(_, file) sim.poke(file, 0x220, file - 0x10) end)
broken("too many parts", function(_, file) sim.poke4(file, 0x240, 0xff00) end, "its groups are not as expected")
broken("a part of another kind, the one with the glass", function(_, file) for level = 0, 2 do sim.poke4(file, 0x268 + 0x100 * level, 0x10000) end end)
broken("a number of triangles that is not", function(_, file) sim.poke4(file, 0x254, 100) end)
broken("triangles after the last one", function(_, file) sim.poke4(file, 0x258, 0x7ffffff0) end)
broken("vertices after the last one", function(_, file) sim.poke4(file, 0x25c, 0xfffffff0) end)
broken("no vertices", function(_, _, vertices) sim.poke4(vertices, 0x10, 0) end)
broken("a few vertices", function(_, _, vertices) sim.poke4(vertices, 0x10, 120) end)
broken("another kind of buffer", function(_, _, vertices) sim.poke(vertices, 0, 0x1234567) end)
broken("a buffer that is somewhere else", function(_, _, _, indices) sim.poke(indices, 0x58, 0x2000000000) end)
broken("a size that is not its own", function(_, file) sim.pokef(file, 0x80 + 0x18 + 0x14, 0.1) end)
do -- of another version, with a part of another kind, painted with something that there is not, and with names that are not there: the glass goes all the same
    for what, f in pairs({ version = function(file) sim.poke4(file, 4, 1808312334) end, ["1 parts of another kind"] = function(file) sim.poke4(file, 0x250, 0x10000) end, ["material 31, ?:"] = function(file) sim.poke4(file, 0x268, 200) end,
        ["material 0, ?: "] = function(file) sim.poke(file, 0x78, file + 0x1000) end, ["material 0, ?:"] = function(file) sim.poke4(file, 0x800, 77) end, ["material 0, ?"] = function(file) sim.poke(file, 0x830, 0x10) end }) do
        local model, file = sim.model({ glass = "sunk", sides = 16, levels = 3 })
        f(file)
        local kept, said = all_of(mesh_of(model))
        local glass, gone, others = sim.model_state(model)
        check(kept and gone == glass and others == 0 and lines(said):find(what, 1, true), "%s: %d of %d of the glass go\n    %s", what, gone, glass, lines(said))
    end
end
for _, how in ipairs({ "sunk", "flush", "back" }) do -- glass that is a part of its own, painted with something of its own
    local model = sim.model({ glass = how, sides = 16, levels = 3, apart = true })
    local kept, said, tube, only = all_of(mesh_of(model), true)
    check(not kept and tube and names(only) == "1 wp_pane_mat" and lines(said):find("material 1, wp_pane_mat: .* it is the glass"), "%s, painted with something else, only looked at: %s\n    %s", how, names(only), lines(said))
    kept, said, tube, only = all_of(mesh_of(model))
    local glass, gone, others = sim.model_state(model)
    check(kept and gone == glass and others == 0 and names(only) == "1 wp_pane_mat", "%s, painted with something else: %d of %d go, %s\n    %s", how, gone, glass, names(only), lines(said))
end
do -- a wrong level does not take the first one away
    local model, file = sim.model({ glass = "sunk", sides = 16, levels = 3 })
    sim.poke4(file, 0x354, 100)
    local kept = all_of(mesh_of(model))
    check(kept and #kept == 2, "with a level that is wrong, %s", kept and #kept or "nothing")
end
print(problems == 0 and "ok    glass" or "WRONG glass (" .. problems .. ")")
return problems
