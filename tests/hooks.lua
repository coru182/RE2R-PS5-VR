-- SPDX-License-Identifier: GPL-3.0-or-later
-- In place of core/scene.lua: the game's functions are taken over for real, and tests/real.h calls them while "the game draws".
local CAMERA = 0x123400000000
local known, told = 0, 0
re.on_pre_application_entry("BeginRendering", function()
    if not vr.attach() then return end
    vr.panel(Vector3f.new(10, 2, 5), Quaternion.new(1, 0, 0, 0), 0.8, 0.45)
    vr.eyes(CAMERA, CAMERA + 0x1000, 1.842, 0.947, 1.4, 1.2)
    vr.shot(vr.SCREEN)
    local a = vr.new_gui()
    if a then
        known = known + 1
        vr.gui(a, known == 1 and vr.PANEL or vr.HIDE, 2, 0.5)
        log.info("interface " .. known)
    end
    local n, who = vr.twice()
    if n >= 100 and told < 100 then log.info("given back twice " .. n .. ": " .. who) end
    told = n
end)
