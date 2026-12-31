-- SPDX-License-Identifier: GPL-3.0-or-later
-- Where the guns are put away: a short one at the hip of the right hand, on the other side from the ammunition, and a long one over that
-- shoulder. The grip of that hand leaves there the gun that it has. With nothing in the hand, or with a gun of the other kind, it takes out
-- the last one that was in that place. It is the game who changes the gun, as when the player does it with the four directions or in the
-- inventory, and what is put away is seen where the character carries it.
--   local h = new_holsters({ shake = })
--   h.frame(c)     in each frame, before the arms. c: v, the view; trunk, how the chest is turned; palm, the last place where the right one was
--                  seen, nil if never; seen, whether it is now; grip, of that hand; gun, what it has, by its name, nil if nothing; both, that it is
--                  held with both hands; free, that the character can change it now; bag, its Inventory; cond, its SurvivorCondition; dt.
--                  Returns whether it has asked for another gun
--   h.at           where that hand is, "hip" or "shoulder", nil if in none: there, its grip is not for aiming
--   h.leave()      nobody is there
-- It goes after core/scene.lua and before core/hands.lua, in the same file, and uses what is in the first one.
;(function() -- with room for its own names
local RIGHT = 2
-- metres from the eyes, with the axes of the chest: up, to the right and to the front, from where to where
local PLACES = {
    { name = "hip", kind = "short", up = { -0.95, -0.46 }, right = { 0.06, 0.45 }, front = { -0.35, 0.12 }, unseen = 0.06 },
    { name = "shoulder", kind = "long", up = { -0.25, 0.22 }, right = { -0.02, 0.42 }, front = { -0.5, -0.03 }, unseen = 0.14 },
} -- unseen: how much further it can be when the headset does not see it any more: behind the head it does not
local LEAVES = 0.04                     -- the same, to be out of there, once it is in
local HIDDEN = 2                        -- seconds that such a hand is where it was seen last
local AGAIN = 60                        -- frames between two times that it is felt
local WEAPON, BAG, SLOT = APP .. "EquipmentDefine.WeaponType", APP .. "survivor.Inventory", APP .. "inventory.Slot"

local function short(number) return number < 1000 or number // 100 == 20 or number // 1000 == 3 or number // 1000 == 7 end -- pistols, revolvers, and the smallest of the submachine guns

function new_holsters(tools)
    local h = { at = nil }
    local GET = { slots = fn(BAG, "get_Slots"), main = fn(BAG, "get_MainSlot"), near = fn(BAG, "get_ShortcutSlots"), one = fn(BAG, "getSlot(System.Int32)"), index = fn(SLOT, "get_Index"), type = fn(SLOT, "get_WeaponType"), is_gun = fn(SLOT, "get_IsMainWeapon"),
        can = fn(APP .. "survivor.player.PlayerCondition", "get_EnabledUpdateShortcut") }
    local DO = { away = fn(BAG, "unequipSlot(System.Int32)"), out = fn(BAG, "equipSlot(System.Int32)") }
    local numbers                        -- of each type of weapon, the one in its name
    local last, held = {}, nil           -- of each kind, where it is in the inventory and of what type: the last one that the hand had. And the one that it has
    local since, felt, pressed, told, near_misses = 0, -AGAIN, true, 0, 0

    local function say(f, ...)
        told = told + 1
        if told <= 60 then note(f, ...) end
    end
    local function number_of(type)
        if not numbers then
            numbers = {}
            local t = def(WEAPON)
            for i = 0, 9900, 10 do
                local f = (i % 100 == 0 or i // 1000 == 7) and t:get_field(string.format("WP%04d", i))
                if f then numbers[f:get_data(nil)] = i end
            end
        end
        return numbers[type]
    end
    local function kind_of(slot) -- nil if there is no gun in it
        local number = slot and GET.is_gun:call(slot) == true and number_of(GET.type:call(slot))
        return number and (short(number) and "short" or "long") or nil, number
    end
    local function each(list) -- of the game's lists
        local i, size = -1, list and list:call("get_Count") or 0
        return function()
            i = i + 1
            if i < size then return list:call("get_Item(System.Int32)", i) end
        end
    end
    local function to_take(bag, kind) -- the last one that the hand had of that kind; if it is not there any more, one of the four directions, or any
        local l = last[kind]
        local slot = l and GET.one:call(bag, l.index)
        if slot and kind_of(slot) == kind and GET.type:call(slot) == l.type then return slot end
        for slot in each(l and GET.slots:call(bag)) do if kind_of(slot) == kind and GET.type:call(slot) == l.type then return slot end end
        for _, from in ipairs({ "near", "slots" }) do
            for slot in each(GET[from]:call(bag)) do if kind_of(slot) == kind then return slot end end
        end
    end
    local function place(c)
        if not c.palm or not c.seen and since > HIDDEN then return nil end
        local d = c.trunk:inverse() * (c.palm - c.v.at)
        for _, p in ipairs(PLACES) do
            local by = (h.at == p.name and LEAVES or 0) + (c.seen and 0 or p.unseen)
            local function within(x, r) return x > r[1] - by and x < r[2] + by end
            if within(d.y, p.up) and within(d.x, p.right) and within(-d.z, p.front) then return p, d end
        end
    end
    function h.size(name) -- "short" or "long", nil if that is not the name of a gun
        local number = tonumber(name:match("^wp(%d+)"))
        return number and (short(number) and "short" or "long") or nil
    end
    function h.leave() h.at, since, pressed = nil, HIDDEN + 1, true end
    function h.frame(c)
        since = c.seen and 0 or since + c.dt
        if c.gun ~= held and c.bag then
            held = c.gun
            local slot = held and GET.main:call(c.bag)
            local kind = slot and kind_of(slot)
            if kind then last[kind] = { index = GET.index:call(slot), type = GET.type:call(slot) } end
        end
        local p, d = place(c)
        if c.both or not c.bag then p = nil end -- a long gun up to the face is not being put away
        local grip = c.grip and not pressed
        pressed = c.grip
        if not p then
            h.at = nil
            if grip and c.palm and not c.both and near_misses < 20 then -- beside the body, or behind the eyes: maybe the player was looking for one of them
                local d = c.trunk:inverse() * (c.palm - c.v.at)
                if d.y < -0.4 or d.z > 0 then
                    near_misses = near_misses + 1
                    note("the right hand closes where nothing is put away, %.2f %.2f %.2f from the eyes%s", d.x, d.y, -d.z, c.seen and "" or ", where it was seen last")
                end
            end
            return
        end
        local has = c.gun and h.size(c.gun)
        if h.at ~= p.name then
            h.at = p.name
            if n - felt > AGAIN and (has == p.kind or to_take(c.bag, p.kind)) then felt = n tools.shake(RIGHT, 80, 25) end
        end
        if not grip then return end
        local can = c.free and (not c.cond:get_type_definition():is_a(APP .. "survivor.player.PlayerCondition") or GET.can:call(c.cond) == true)
        local where = string.format("at the %s, %.2f %.2f %.2f from the eyes%s", p.name, d.x, d.y, -d.z, c.seen and "" or ", where it was seen last")
        if not can then return say("the right hand closes %s, but the character is busy", where) end
        if has == p.kind then
            local slot = GET.main:call(c.bag)
            local index = slot and GET.index:call(slot) or -1
            if index < 0 then return say("the right hand closes %s: nobody knows where the %s is in the inventory", where, c.gun) end
            local done = DO.away:call(c.bag, index) == true
            if done then tools.shake(RIGHT, 170, 45) end
            say("the right hand puts the %s away %s: %s", c.gun, where, done and "done" or "the game does not")
            return done
        else
            local slot = to_take(c.bag, p.kind)
            if not slot then return say("the right hand closes %s: there is no gun for that place", where) end
            local index, _, number = GET.index:call(slot), kind_of(slot)
            local done = DO.out:call(c.bag, index) == true
            if done then tools.shake(RIGHT, 170, 45) end
            say("the right hand takes the wp%04d out %s: %s", number or 0, where, done and "done" or "the game does not")
            return done
        end
    end
    return h
end
end)()
