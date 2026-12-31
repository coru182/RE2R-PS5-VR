-- SPDX-License-Identifier: GPL-3.0-or-later
-- In place of core/scene.lua: the game's functions are taken over for real, and tests/real.h calls them while "the game draws".
local CAMERA = 0x123400000000
local SOMEBODY = CAMERA + 0x3000
local GUN = CAMERA + 0x3200
local known, told, frames, tapped, lit, shots = 0, 0, 0, 0, nil, 0
local calls, told_calls = { 0, 0, 0, 0, 0 }, false
local function by_name() -- as core/hands.lua does it
    local function take(kind, name, pre, post) sdk.hook(sdk.find_type_definition("app.ropeway." .. kind):get_method(name), pre, post) end
    local function is(a, who) return sdk.to_int64(a) == who end
    take("implement.Gun", "executeFire", function(args)
        local ours = is(args[2], GUN) and sdk.to_int64(args[3]) == 7
        thread.get_hook_storage().ours = ours
    end, function(ret)
        if thread.get_hook_storage().ours then calls[1] = calls[1] + 1 end
        return ret
    end)
    take("survivor.Equipment", "checkActiveMeleeAttack", function(args) thread.get_hook_storage().ours = is(args[2], SOMEBODY) and sdk.to_int64(args[3]) == 46 end, function(ret)
        if not thread.get_hook_storage().ours or sdk.to_int64(ret) & 0xffffffff ~= 0xffffffff then return ret end
        calls[2] = calls[2] + 1
        return sdk.to_ptr(3)
    end)
    take("implement.Melee", "onHitAttack", function(args) if is(args[2], GUN) and is(args[3], SOMEBODY) then calls[3] = calls[3] + 1 end end)
    take("survivor.player.PlayerActionOrderer", "updateShortcut", function() end, function() calls[4] = calls[4] + 1 end)
    take("FlashLight", "updateDrawLight", function(args) thread.get_hook_storage().ours = is(args[2], SOMEBODY) end, function() if thread.get_hook_storage().ours then calls[5] = calls[5] + 1 end end)
end
re.on_pre_application_entry("BeginRendering", function()
    if not vr.attach() then return end
    for _, k in ipairs({ vr.PANEL, vr.THING, vr.MENU }) do vr.panel(k, Vector3f.new(10, 2, 5), Quaternion.new(1, 0, 0, 0), 0.8, 0.45) end
    frames = frames + 1
    local taps, _, _, _, kept = vr.pad(frames % 2 == 0)
    if frames == 1 then
        by_name()
        log.info("kept from before: " .. kept)
        log.info("@keep 549755813889") log.info("@eject") -- who does not want to be told what a gun needs
        log.info("@keep " .. (5 | 6 << 40 | 2 << 44)) log.info("@magazine") log.info("@full") log.info("@unlock") log.info("@empty")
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
    if frames > 20 then vr.follow(1) end
    if frames % 100 == 0 then log.info("the eyes: " .. vr.followed()) end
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
    if not told_calls and math.min(table.unpack(calls)) > 100 then
        told_calls = true
        log.info("by their names: more than 100 of each")
    end
end)
