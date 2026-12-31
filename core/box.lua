-- SPDX-License-Identifier: GPL-3.0-or-later
-- Things to try in the item box, the one that all of the game's boxes share: guns for whom the player is, with their ammunition, the ones
-- that the game gives as a prize, knives, grenades and medicine. What is in it stays. What is there already, or a gun that the player has,
-- is not put again. The game looks at that list each time a box is opened, and saves it with everything else.
--   fill_box()      how many things it has put, nil if there is no box yet
-- It goes after core/scene.lua, in the same file.
;(function() -- with room for its own names
local MASTER, DEFINE = APP .. "gamemastering.", APP .. "EquipmentDefine."
local ITEM, WEAPON, PARTS, NUMBER = MASTER .. "Item.ID", DEFINE .. "WeaponType", DEFINE .. "WeaponParts", "System.Int32"
local ENTRY, WHO = MASTER .. "InventoryManager.ItemData", APP .. "SurvivorDefine.SurvivorType"
local GUNS = { -- each one's. The first is what they start with: only its bullets
    PL0000 = { "WP0000", "WP0100", "WP1000", "WP3000", "WP4200" },
    PL1000 = { "WP0800", "WP0200", "WP0300", "WP2000", "WP4100", "WP4300" },
}
local OTHERS = { "WP4500", "WP6200", "WP6300" } -- the knife and both grenades
local MEDICINE = { "sm70_000", "sm70_009" } -- the spray, and the three herbs together
local BULLETS, EACH = 2, 3              -- places in the box: for each kind of ammunition, and for each of the last ones
local NONE = 0                          -- of the parts of a gun, and instead of an item

function fill_box()
    local box, things, guns = single("gamemastering.ItemLockerManager"), single("gamemastering.ItemManager"), single("EquipmentManager")
    local list = box and box:get_field("gameSaveData")
    list = list and list:get_field("SaveData")
    list = list and list:call("get_Items")
    if not (list and things and guns and body) then return nil end
    local size, from, has, put, names = list:call("get_Count"), 0, {}, 0, {}
    local blank = fn(ENTRY, "isBlank")
    local function entry(i) return list:call("get_Item(" .. NUMBER .. ")", i) end
    local function empty() -- the next place with nothing in it
        for i = from, size - 1 do
            local e = entry(i)
            if e and blank:call(e) == true then from = i return e end
        end
    end
    local function key(e) local item = e:call("get_ItemId") return item ~= NONE and "item " .. item or "gun " .. e:call("get_WeaponId") end
    for i = 0, size - 1 do
        local e = entry(i)
        if e and blank:call(e) ~= true then has[key(e)] = (has[key(e)] or 0) + 1 end
    end
    local function add(k, times, write) -- until there are that many of it
        while (has[k] or 0) < times do
            local e = empty()
            if not e then return end
            write(e)
            if blank:call(entry(from)) == true then return note("the item box does not take the %s", k) end
            e = entry(from) -- the game can put another one in its place
            has[k], put = (has[k] or 0) + 1, put + 1
            local name = string.format("%s x%d", tostring(e:call("getName")), e:call("get_Count"))
            names[#names + 1] = names[name] == nil and name or nil
            names[name] = (names[name] or 0) + 1
        end
    end
    local bag, cond = comp(body.go, APP .. "survivor.Inventory"), comp(body.go, APP .. "survivor.SurvivorCondition")
    local function carried(w)
        local all = bag and bag:call("getSlots(" .. WEAPON .. ")", w)
        return all ~= nil and all:call("get_Count") > 0
    end
    local function bullets(w)
        local ids, all = {}, things:call("getMainWeaponBulletIDList(" .. WEAPON .. ", " .. PARTS .. ")", w, NONE)
        for i = 0, all and all:call("get_Count") - 1 or -1 do ids[#ids + 1] = all:call("get_Item(" .. NUMBER .. ")", i) end
        return ids
    end
    local set_gun = "setWeapon(" .. table.concat({ WEAPON, PARTS, NUMBER, ITEM, MASTER .. "InventoryManager.ItemExData" }, ", ") .. ")"
    local function gun(w, times) -- full
        local full = guns:call("getMainWeaponMaximumNumber(" .. WEAPON .. ", " .. PARTS .. ")", w, NONE)
        add("gun " .. w, times, function(e) e:call(set_gun, w, NONE, max(1, full), bullets(w)[1] or NONE, nil) end)
    end
    local function item(id, times)
        local full = things:call("getItemMultipleUseMax(" .. ITEM .. ")", id)
        add("item " .. id, times, function(e) e:call("setItem(" .. ITEM .. ", " .. NUMBER .. ")", id, max(1, full)) end)
    end

    local mine
    for name, all in pairs(GUNS) do if cond and cond:call("get_SurvivorType") == const(WHO, name) then mine = all end end
    if mine then
        -- The prizes, as the game itself puts them. When it is loaded, it takes out the ones that the player has not won.
        local prizes = box:get_field("AddItemData_Omake")
        prizes = prizes and prizes:get_field("Items")
        for _, x in ipairs(prizes and prizes:get_elements() or {}) do
            local w = x:get_field("type")
            if not carried(w) then add("gun " .. w, 1, function() box:call("AddWeaponToStrage(" .. MASTER .. "AddItemData.ItemData)", x) end) end
        end
        for i, name in ipairs(mine) do
            local w = const(WEAPON, name)
            if i > 1 and not carried(w) then gun(w, 1) end
            for _, id in ipairs(bullets(w)) do item(id, BULLETS) end
        end
        for _, name in ipairs(OTHERS) do gun(const(WEAPON, name), EACH) end
    end
    for _, name in ipairs(MEDICINE) do item(const(ITEM, name), EACH) end
    note("the item box has %d more things, and room for %d", put, size)
    for _, name in ipairs(names) do note("  %d of %s", names[name], name) end
    return put
end
end)()
