-- SPDX-License-Identifier: GPL-3.0-or-later
-- In place of core/scene.lua: the game's functions are taken over for real, and tests/real.h calls them while "the game draws".
local CAMERA = 0x123400000000
local SOMEBODY = CAMERA + 0x3000
local GUN = CAMERA + 0x3200
local known, told, frames, tapped, lit, shots = 0, 0, 0, 0, nil, 0
re.on_pre_application_entry("BeginRendering", function()
    if not vr.attach() then return end
    for _, k in ipairs({ vr.PANEL, vr.THING, vr.MENU }) do vr.panel(k, Vector3f.new(10, 2, 5), Quaternion.new(1, 0, 0, 0), 0.8, 0.45) end
    frames = frames + 1
    local taps, _, _, _, kept = vr.pad(frames % 2 == 0)
    if frames == 1 then
        log.info("kept from before: " .. kept)
        log.info("@keep 5")
    end
    if taps ~= tapped then log.info("both sticks: " .. taps) end
    tapped = taps
    local own = vr.lamp(SOMEBODY, frames % 100 > 30 and frames % 3 > 0 or nil)
    if own ~= lit then log.info("the game says of the flashlight: " .. tostring(own)) end
    lit = own
    vr.muzzle(GUN, Vector3f.new(1, 2, 3), Quaternion.new(0.8, 0, 0.6, 0))
    local n, kind, _, was, _, is = vr.shots()
    if n >= 100 and shots < 100 then log.info(("shots %d, of kind %d, the game's at %g %g %g, and %g %g %g"):format(n, kind, was.x, was.y, was.z, is.x, is.y, is.z)) end
    shots = n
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
