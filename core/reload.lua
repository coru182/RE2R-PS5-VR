-- SPDX-License-Identifier: GPL-3.0-or-later
-- Loading a gun by its parts, as with a real one. The left hand takes the magazine out, and it falls; brings another one from the belt and
-- puts it in; and pulls the slide, if there was nothing left to shoot. Into a shotgun the shells go one by one, and it is pumped after
-- each shot. What opens is opened, filled and closed. Until all of that is done, the trigger does nothing.
-- Which parts a gun has, where they go and what they sound like is in its own movements, the ones that the game plays when the
-- character loads it. They are read once, a few in each frame; what they do not say comes from a table.
-- The bullets are the game's: they go in with its own function, and what it counts is what there is.
--   local r = new_reload({ click = , shake = })
--   r.meet(gun)            a gun that has just come to the hand: what kind it is. gun: as in core/hands.lua
--   r.by_parts(gun)        whether it is loaded this way. If not, what comes from the belt goes in and that is all
--   r.takes(gun, some)     whether what comes from the belt can go in: a magazine only without the one before. some: there is room for bullets
--   r.frame(gun, c)        in each frame, before the arms. c: palm, the left one, nil if it has something else to do; grip, pressed; other,
--                          where that hand goes to hold the gun; held, that it does; clip, what it brings; left, the bullets in the gun;
--                          loads, that the game does it; turns, radians per second of the right hand; seen, whether there is a left one;
--                          shoots, that the trigger has just been pulled; dt. Returns whether that hand is at it
--   r.used(gun)            whether what the left hand brought is not in it any more
--   r.asks(gun)            whether it waits for something else of the left hand than to be held
--   r.button(gun)          the button of loading, for who loads only by hand: the magazine comes out, or it opens and closes
--   r.hand(gun)            where the middle of the closed hand goes, its fingers and its thumb, in the axes of the gun, while it has a part of it
--   r.fired(gun)           it has just shot
--   r.drop(gun)            the left hand opens with what it was bringing
--   r.ask(equipment)       more than once in a frame: the gun forgets that it has to pump unless it is right before it looks
--   r.shut(gun)            whether the trigger does nothing
--   r.pose(gun, with, bring)   the parts, where they have to be, once the game has put them where it wants. bring: puts one in the left hand,
--                          see core/hands.lua
--   r.back()               as the game had them
--   r.study()              in each frame: a bit more of what the movements say
-- It goes after core/scene.lua and before core/hands.lua, in the same file, and uses what is in the first one.
;(function() -- with room for its own names
local V3 = Vector3f.new
local LEFT, RIGHT = 1, 2
local NOTHING, OUT, TOP, AS_IT_IS = V3(0, 0, 0), V3(0, 0, 1), V3(0, 1, 0), Quaternion.new(1, 0, 0, 0)
local GRAVITY, LIES, FAR = 9.8, 20, 6   -- metres per second per second; seconds that a magazine stays on the floor, and metres to it
-- How near the left hand has to be, in metres: to take the magazine out, to put one in, to go for another shell, to take the slide, the same
-- when nothing asks for it, to open, and to go on with the slide
local EJECTS, ENTERS, AGAIN, PULLS, PLAYS, OPENS, LEAVES_IT = 0.13, 0.15, 0.19, 0.2, 0.1, 0.16, 0.36
local UNDER, OVER = 0.03, 0.028         -- metres from the end of the magazine to the middle of the hand that has it; and from the middle of the slide to the palm over it
local SURE = 0.03                       -- and how much closer to the magazine than to where it holds the gun, for a hand that is holding it
local FULLY, HALF = 0.8, 0.35           -- of how far a slide goes: it has been pulled, and it is back
local ALONG = 0.07                      -- metres that the hand that pumps can go to a side
local SLIDES_OUT, GOES_IN, SNAPS, SWINGS = 0.09, 0.12, 0.05, 0.16 -- seconds that each of them takes
local FLICK = 7                         -- radians per second: the right hand closes it by itself
local HANDFUL = 4                       -- shells that the hand takes from the belt
local PUMPS, HUSH = 45, 90              -- frames: how long the gun is asked to pump, and how long its own movement of that is not seen: the hand makes it
local ALONE, MISSES = 1, 120            -- seconds without a left hand, and it is pumped by itself; frames that a shot can take
local HINTS, HINT_AGAIN = 2, 900        -- how many times the player is told what to do, and frames between two of them
-- The parts have the same names in all of the game's guns. _01: the slide, the bolt or the pump. _02: the hammer, or the handle of the bolt.
-- _03: the trigger. _04: the magazine, or the shell. Metres, in the axes of the gun: x to its left, y up, z to its front.
--   out: to where the magazine comes out; long: how much of it is inside; pull: how far the slide goes; stays: it does when nothing is left;
--   grab: from the slide to where the hand takes it. That of a pistol, anywhere from its back end to its middle; port: where the shells go in
-- And for the hand that brings ammunition: mid, from the part to what is in the middle of that hand; up, how it is turned there; wide, it does not
-- close around it. A shell goes with its front out of the side of the thumb.
local ON_END = Quaternion.new(cos(rad(-45)), sin(rad(-45)), 0, 0)
local PISTOL = { kind = "magazine", part = "_04", slide = "_01", out = V3(0, -0.96, -0.28), long = 0.085, pull = 0.04, stays = true, mid = V3(0, -0.04, -0.012) }
local OPEN = { kind = "opens", part = "_04", port = V3(0.02, 0.05, 0.05), opens = true, mid = V3(0, 0, -0.02), up = ON_END }
local SHOTGUN = { kind = "shells", part = "_04", slide = "_01", port = V3(0, -0.02, 0.17), pull = 0.09, mid = V3(0, 0, -0.03), up = ON_END }
local TANK = { kind = "magazine", part = "_04", out = V3(0, -1, 0), long = 0.1, studied = true, mid = V3(0.02, 0, 0), wide = true }
local KINDS = {
    [0] = PISTOL, [100] = PISTOL, [200] = PISTOL, [400] = PISTOL, [600] = PISTOL, [700] = PISTOL, [3000] = PISTOL, [7000] = PISTOL, [7010] = PISTOL, [7020] = PISTOL, [7030] = PISTOL,
    [300] = OPEN, [800] = OPEN, [3200] = OPEN, [4100] = OPEN,
    [1000] = SHOTGUN, [1100] = SHOTGUN,
    [2000] = { kind = "magazine", part = "_04", slide = "_01", out = V3(0, -1, 0), long = 0.12, pull = 0.05, grab = V3(0, 0.02, 0), mid = V3(0, -0.06, -0.01) },
    [2200] = { kind = "magazine", part = "_04", slide = "_02", also = "_01", out = V3(0, -0.97, 0.24), long = 0.1, pull = 0.09, grab = V3(0.03, 0, 0), mid = V3(0, -0.065, 0.05) },
    [4200] = TANK, [4300] = TANK,
}
local PLAIN = { kind = "plain" }
local SOUND = 1                         -- of via.motion.SequenceCategory
local MOTION, U32 = 1, 7                -- of via.motion.MotionType, the ones that have joints; and of via.timeline.PropertyType
local COARSE, FINE, BIT = 12, 120, 6    -- how many pieces of each movement are looked at, the same for the one of loading, and joints in each frame
local MOVED, GONE, BENT = 0.005, 0.08, 20 -- metres that a joint moves, for it to count, and to leave the gun; and degrees that something turns to open it
local QUARTER = math.pi / 4

local function made(j) -- where a joint is in the gun and how it is turned there, as the gun was made
    local p, q = NOTHING, AS_IT_IS
    for _ = 1, 8 do
        local a = j:call("get_BaseLocalRotation")
        p, q = j:call("get_BaseLocalPosition") + a * p, (a * q):normalized()
        j = j:call("get_Parent")
        if not j then break end
    end
    return p, q
end
local function level2(v) return math.sqrt(v.x * v.x + v.y * v.y) end -- how far from the line of the barrel
local function towards(now, to, by) return now < to and min(to, now + by) or max(to, now - by) end
local function turned(a, b) return deg(2 * math.acos(min(1, abs((a:inverse() * b).w)))) end

function new_reload(tools)
    local GUN, ITEM = APP .. "implement.Gun", APP .. "implement.Implement"
    local ROOM, PUT = fn(GUN, "getReloadableBulletNumber"), fn(GUN, "executeReload")
    local MOVES, NODE, TREE = fn(ITEM, "get_Motion"), fn("via.behaviortree.BehaviorTree", "getCurrentNodeName"), fn(ITEM, "get_MotionFsm")
    local PUMP, SHELL = fn(APP .. "survivor.Equipment", "requestPumpAction"), fn(GUN, "createCartridge")
    local SIZE = { fn("via.Joint", "get_LocalScale"), fn("via.Joint", "set_LocalScale") }
    local TURN = fn("via.Transform", "get_Rotation")
    local R = {}
    local was = {}                      -- the joints that are not where the game had them: each one with its place, turn and size
    local shake = tools.shake

    ---------------------------------------------------------------- what they sound like
    local SOUNDS = { of = fn(ITEM, "get_ContainerApp"), has = fn("via.wwise.WwiseContainer", "exists(System.UInt32)"), play = fn(APP .. "WwiseContainerApp", "trigger(System.UInt32)") }
    local function sound(g, what) -- as the game does when the character loads it. Without that, a click
        local list = g.sounds and g.sounds[what]
        local played = false
        if list and #list > 0 then
            played = try("sound", function()
                local from = SOUNDS.of:call(g.o)
                for _, id in ipairs(list) do if from then SOUNDS.play:call(from, id) end end
                return from ~= nil
            end)
        end
        if not played then try("click", tools.click) end
    end

    ---------------------------------------------------------------- what each gun is
    local function joint(g, name)
        local j = name and g.place:call("getJointByName(System.String)", name)
        if not j then return nil end
        local at, turn = made(j)
        return { j = j:add_ref(), name = name, at = at, turn = turn }
    end
    local function pull(g) return g.pull or g.k.pull end
    local function along(g, p) -- where a hand that is there takes the slide, wherever that is now
        local back = g.m.back
        if g.k.grab then return g.slide.at + g.k.grab - V3(0, 0, back) end
        return V3(0, g.over, max(g.back_end, min(g.middle, p.z + back)) - back)
    end
    local function alive(g) -- the game can make a gun again, with other joints: after the item box
        if not valid(g.go) then return false end
        for _, k in ipairs({ "part", "slide", "also" }) do
            if g[k] and J.get_Valid:call(g[k].j) ~= true then
                local again = joint(g, g[k].name)
                if not again then return false end
                g[k] = again
                if k == "part" then g.magazine = again.j end
            end
        end
        return true
    end
    local function ready(g, left) -- all of it in its place
        local stuck = left == 0 and g.k.stays == true and g.slide ~= nil
        g.m = { inside = true, ready = left > 0, stuck = stuck, back = stuck and pull(g) or 0, had = left, swing = 0, n = n, hush = 0, calm = 0 }
    end
    function R.meet(g)
        local number = tonumber(g.called:match("^wp(%d+)"))
        local k = KINDS[number] or PLAIN
        g.part, g.slide, g.also = joint(g, k.part), joint(g, k.slide), joint(g, k.also)
        if not g.part and k.kind == "magazine" or k.studied or k.opens then k = PLAIN end -- until its movements say how it opens
        g.k, g.number = k, number
        g.out = k.out and k.out:normalized()
        if g.slide then -- the barrel goes through the middle of it, and the hammer is where it ends
            local muzzle, hammer = joint(g, "vfx_muzzle1"), joint(g, "_02")
            g.over = muzzle and muzzle.at.y or g.slide.at.y + 0.01
            g.back_end = hammer and abs(hammer.at.z + 0.02) < 0.04 and hammer.at.z + 0.01 or -0.01
            g.middle = max(g.back_end, g.slide.at.z - 0.03)
        end
        if k.kind == "shells" and not g.slide then g.k = PLAIN end
        R.asked = R.asked or {}
        R.asked[#R.asked + 1] = g
    end
    function R.by_parts(g) return (CHOICE.load == "parts" or CHOICE.load == "manual") and g ~= nil and g.k ~= nil and g.k ~= PLAIN and not R.off end
    function R.takes(g, some)
        local m = R.by_parts(g) and g.m
        if not m then return some end
        if g.k.kind == "magazine" then return not m.inside end -- the one that came out could be full
        return some and (g.k.kind == "shells" or m.open == true)
    end
    -- What to do now, for who does not know: the loader turns it into a notification. Each one, only a few times.
    local hints = {}
    local function hint(what)
        if (hints[what] or -HINT_AGAIN) + HINT_AGAIN > n or (hints[what .. "#"] or 0) >= HINTS then return end
        hints[what], hints[what .. "#"] = n, (hints[what .. "#"] or 0) + 1
        log.info("@" .. what)
    end
    function R.stuck(g) -- the trigger was pulled, and it does nothing
        local m, kind = g.m, g.k.kind
        if kind == "magazine" then hint(not m.inside and "magazine" or m.had > 0 and "slide" or CHOICE.load == "manual" and "release" or "eject")
        elseif kind == "shells" then hint(m.had > 0 and "pump" or "shells")
        else hint(m.open and "close" or "open") end
    end
    function R.full(g) hint(g.k.kind == "opens" and "open" or CHOICE.load == "manual" and "release" or "eject") end -- the hand looks for ammunition with the magazine before still in the gun
    local function room(g, now)
        local m = g.m
        if now or not m.room or n % 10 == 0 then m.room = ROOM:call(g.o) or 0 end
        return m.room
    end
    function R.report(g) -- how it is, for the report
        local m = g.m
        if not m or not R.by_parts(g) then return "as the game does" end
        return string.format("by its parts, %s%s%s%s%s, %d in it, room for %d", g.k.kind, m.inside and "" or ", without its magazine", m.open and ", open" or "", m.ready and ", ready" or ", not ready", m.stuck and ", the slide back" or "", m.had, m.room or 0)
    end
    function R.shut(g)
        if not R.by_parts(g) or not g.m or g.m.n < n - 2 then return false end
        local m = g.m
        return not m.ready and (m.had > 0 or (m.room or 0) > 0 or not m.inside or m.open == true) -- with nothing at all to put in it, the game says so
    end
    function R.asks(g) -- to be held is not what it waits for
        local m, kind = g.m, g.k.kind
        if not m or m.n < n - 2 then return false end
        local for_more = (m.room or 0) > 0
        if kind == "magazine" then return not m.inside or not m.ready and (m.had > 0 or for_more) end
        if kind == "shells" then return m.had == 0 and for_more end
        return m.open == true or not m.ready and for_more
    end
    function R.pumps(g) return R.by_parts(g) and g.k.kind == "shells" and g.m ~= nil and g.m.n >= n - 2 and not R.no_pump end -- the player, not the character
    function R.fired(g) if g.m then g.m.shot = true end end
    function R.drop(g) -- what the left hand had
        local m = g.m
        if not (R.by_parts(g) and m and m.from and g.gp and g.k.kind == "magazine" and not m.inside) then return end
        m.fall = { t = 0, at = 0, pos = g.gp + g.gq * m.from, turn = (g.gq * m.from_turn):normalized(), by = NOTHING, side = g.gq * V3(1, 0, 0) }
        m.from = nil
    end

    ---------------------------------------------------------------- what the hands do with it
    local function told(g, f, ...)
        R.steps = (R.steps or 0) + 1
        if R.steps <= 150 then note("the " .. g.called .. ": " .. f, ...) end
    end
    local function put(g, k) -- bullets from the bag of the character
        g.m.mine = n
        PUT:call(g.o, k)
    end
    local function chambered(g, how) -- it can shoot
        local m = g.m
        m.ready, m.stuck, m.grab = m.had > 0, false, nil
        if g.k.kind ~= "shells" or R.deaf then sound(g, g.k.kind == "opens" and "shut" or "front") end
        shake(RIGHT, 200, 45) shake(LEFT, 170, 40)
        told(g, "%s, with %d in it", how, m.had)
    end
    local function eject(g)
        local m = g.m
        m.inside, m.goes_in = false, nil
        m.fall = { t = 0, at = 0 }
        sound(g, "out")
        shake(RIGHT, 120, 40) shake(LEFT, 120, 40)
        told(g, "the magazine comes out, with %d in it and room for %d", m.had, m.room or 0)
    end
    local function open(g)
        room(g, true)
        g.m.open, g.m.ready = true, false
        eject(g)
    end
    local function shut(g, how)
        g.m.open, g.m.inside = false, true
        chambered(g, how)
    end
    function R.button(g)
        local m, kind = g.m, g.k.kind
        if not m or m.n < n - 2 or m.game then return end
        if kind == "opens" then
            if m.open then shut(g, "closed with the button") else open(g) end
        elseif kind == "magazine" and m.inside then
            room(g, true)
            eject(g)
        else hint(kind == "magazine" and "magazine" or m.had > 0 and not m.ready and "pump" or "shells") end
    end
    local function enter(g, clip, k)
        local m = g.m
        local first = m.had == 0
        m.inside, m.goes_in, m.fall = true, { t = 0 }, nil
        sound(g, "in")
        shake(RIGHT, 190, 45) shake(LEFT, 190, 45)
        if room(g, true) > 0 then put(g, k) end
        clip.off = false
        told(g, "%s goes in, %.1f s after it was taken; %s", g.k.kind == "shells" and "a shell" or "a magazine", (n - (clip.n or n)) * S.every / 1e6, first and "there was nothing left" or "there was something left")
    end
    local function forward(g, c) -- the slide, or the pump, with no hand on it
        local m = g.m
        if g.slide and not m.grab and not m.stuck then m.back = towards(m.back, 0, pull(g) * c.dt / SNAPS) end
    end

    local function magazine(g, c, p, other) -- p: the left palm in the axes of the gun. other: how far it is from where it holds the gun
        local m, k = g.m, g.k
        local under = p and (p - (g.part.at + g.out * (k.long + UNDER))):length() or 9
        local needs = m.inside and not m.ready and m.had > 0 -- there is something to shoot, and it is not in its place yet
        if needs and not g.slide then -- nothing to pull in this one
            chambered(g, "loaded")
            needs = false
        end
        if m.grab then -- the slide goes with the hand
            local on = p and c.grip and (p - m.grab.on):length() < LEAVES_IT
            local function front(how)
                m.grab.pulled = false
                if needs then
                    local keep = m.grab -- until the hand opens
                    chambered(g, how)
                    m.grab = keep
                elseif m.back > 0 then sound(g, "front") end
            end
            if on then
                m.back = max(0, min(pull(g), m.grab.back + m.grab.z - p.z))
                if m.back >= FULLY * pull(g) and not m.grab.pulled then
                    m.grab.pulled = true
                    sound(g, "rear")
                    shake(RIGHT, 150, 30) shake(LEFT, 150, 30)
                elseif m.grab.pulled and m.back < HALF * pull(g) then front("its slide is back in its place") end
            else
                if m.grab.pulled then front("its slide is let go") end
                m.grab = nil
            end
            return on
        end
        if c.clip then
            if c.clip.off and not m.inside and under < ENTERS then
                enter(g, c.clip, -1)
                m.used = true
                return true
            end
            return under < ENTERS + 0.1
        end
        if not p then return false end
        local spot = g.slide and along(g, p)
        local near = spot and (p - spot - TOP * OVER):length() or 9
        if near < (needs and PULLS or PLAYS) and near < other + (needs and 0.05 or -0.03) and (needs or c.pressed) then
            if c.pressed then
                m.grab = { z = p.z, back = m.back, on = p, at = spot, pulled = m.back >= FULLY * pull(g) }
                shake(LEFT, 90, 25)
                told(g, "the left hand takes its slide %.1f cm ahead of its middle, from %.1f cm to a side and %.1f over it", 100 * (spot.z + m.back - g.slide.at.z), 100 * (p.x - spot.x), 100 * (p.y - spot.y))
            end
            return true
        end
        if m.inside and under < (m.eyes == "eject" and EJECTS + 0.03 or EJECTS) and under + (c.held and SURE or 0) < other then
            m.eyes = "eject"
            if c.pressed then
                room(g, true)
                eject(g)
            end
            return true
        end
        m.eyes = nil
        return false
    end
    local function shells(g, c, p)
        local m, k = g.m, g.k
        local at = p and (p - k.port):length() or 9
        if c.clip then
            if c.clip.again then
                if at > AGAIN then
                    c.clip.again, c.clip.off = nil, true
                    m.used = room(g, true) <= 0 -- by now the one before is in it
                end
            elseif c.clip.off and at < ENTERS then
                enter(g, c.clip, 1)
                c.clip.again, c.clip.hand = true, (c.clip.hand or HANDFUL) - 1
                m.used = c.clip.hand <= 0 or room(g, true) <= 0
            end
            return at < AGAIN + 0.05
        end
        if m.ready then
            m.front, m.grab, m.alone = nil, nil, nil
            return false
        end
        if not c.seen then -- nobody can pump it: it does it by itself
            m.alone = (m.alone or 0) + c.dt
            if m.alone > ALONE then
                m.alone = nil
                R.pumping = { g = g, n = n }
                chambered(g, "pumped by itself, without the left hand")
            end
            return false
        end
        m.alone = nil
        if not c.held or not p then -- without a hand on it, it stays as it is
            m.front, m.grab = nil, nil
            return false
        end
        if not m.front or p.z > m.front.z or not m.pumped and level2(p - m.front) > ALONG then m.front = p end -- a hand that goes away does not pump it
        m.grab = { on = p }
        m.back = max(0, min(pull(g), (m.front.z - p.z) * 1.4))
        if m.back >= FULLY * pull(g) and not m.pumped then
            m.pumped = true
            if R.deaf then sound(g, "rear") end -- if not, the gun does
            shake(RIGHT, 150, 35) shake(LEFT, 190, 35)
            R.pumping, m.hush = { g = g, n = n }, n + HUSH
        elseif m.pumped and m.back < HALF * pull(g) then
            m.pumped = nil
            if m.had > 0 then
                chambered(g, "pumped")
                m.by_hand = true
            else
                shake(LEFT, 120, 30)
                m.grab, m.front = nil, nil
            end
        end
        return false -- it goes on holding the gun
    end
    local function opens(g, c, p, other)
        local m, k = g.m, g.k
        local at = p and (p - k.port):length() or 9
        if m.open and not c.clip and c.turns > FLICK then shut(g, "closed with a flick") return false end
        if c.clip then
            if m.open and not m.inside and c.clip.off and at < ENTERS then
                enter(g, c.clip, -1)
                m.used = true
                return true
            end
            return at < ENTERS + 0.1
        end
        if not p or at > OPENS or at > other and not m.open then return false end
        if c.pressed then if m.open then shut(g, "closed") else open(g) end end
        return true
    end
    local DOES = { magazine = magazine, shells = shells, opens = opens }

    function R.frame(g, c)
        if not R.by_parts(g) then return false end
        local m = g.m
        if not m or m.n < n - 30 and m.had ~= c.left then ready(g, c.left) m = g.m end -- it was somewhere else in the meantime
        m.n = n
        local was = m.ready
        if c.loads then -- the game does all of it, and it is as new after that
            m.game = true
            return false
        end
        if m.game or c.left > m.had and n - (m.mine or -100) > 40 then ready(g, c.left) m = g.m end -- in a menu too
        local before = m.had
        m.had = c.left
        if m.shot or c.left < before then
            m.shot, m.told_shot = nil, true
            if g.k.kind == "shells" then
                R.proven, m.by_hand = R.proven or m.by_hand, nil
                if not R.no_pump then m.ready, m.front, m.pumped = false, nil, nil end
            elseif c.left == 0 or not m.inside then
                m.ready = false
                m.stuck = g.k.stays == true and m.inside and g.slide ~= nil
                if m.stuck then m.back = pull(g) end
            end
        end
        if not m.ready then room(g, was) end
        if c.shoots and m.ready and m.had > 0 then m.waits = n end -- the trigger, with something to shoot
        if before > m.had or c.left > 0 and m.told_shot then m.waits, m.told_shot = nil, nil end
        if m.waits and n - m.waits > MISSES then
            m.waits, R.misses = nil, (R.misses or 0) + 1
            told(g, "its trigger was pulled and nothing came out, %d times so far", R.misses)
            if m.by_hand and not R.proven and R.misses >= 3 then -- the character pumps it, as always
                R.no_pump = true
                told(g, "the pump of the hand is not enough for it")
            end
        end
        local p = c.palm and g.gp and g.gq:inverse() * (c.palm - g.gp)
        local other = p and c.other and (g.gq:inverse() * (c.other - g.gp) - p):length() or 9
        local at_it = DOES[g.k.kind](g, c, p, other)
        forward(g, c)
        m.swing = towards(m.swing, m.open and 1 or 0, c.dt / SWINGS)
        return at_it
    end
    function R.used(g)
        local used = g.m and g.m.used
        if used then g.m.used = nil end
        return used == true
    end
    function R.hand(g) -- over the slide, with the fingers to its right; or on the pump, that goes with it
        local m = g and g.m
        if not (m and g.slide and R.by_parts(g)) or m.n < n - 2 then return nil end
        if g.k.kind == "shells" then return m.back > 0 and "pump" or nil, V3(0, 0, -m.back) end
        if not m.grab then return nil end
        return "slide", m.grab.at - V3(0, 0, m.back - m.grab.back), V3(-0.94, -0.2, 0.28), V3(-0.28, 0, -0.96)
    end
    -- The gun pumps by itself once it is asked, with its own sound and its own shell; the character does not ask in its place.
    function R.ask(equip)
        local p = R.pumping
        if not p then return end
        local tree = TREE:call(p.g.o)
        local at = tree and tostring(NODE:call(tree, 0)) or ""
        p.from = p.from or at
        if at ~= p.from then
            R.pumping = nil
            if not R.pump_told then R.pump_told = true told(p.g, "it was at %s, and pumps: %s", p.from, at) end
            return
        end
        if n - p.n > PUMPS then
            R.pumping = nil
            R.deaf = (R.deaf or 0) + 1
            if R.deaf <= 3 then told(p.g, "it does not pump by itself, at %s", at) end
            return SHELL:call(p.g.o)
        end
        PUMP:call(equip)
    end
    try("the pump", function()
        sdk.hook(fn(APP .. "survivor.fsmv2.action.SurvivorPumpAction", "onUpdate"), function() if R.gun and R.pumps(R.gun) then return 1 end end)
    end)

    ---------------------------------------------------------------- where the parts are
    local function mine(j) -- to put it back
        for _, w in ipairs(was) do if w[1] == j then return w end end
        local w = { j, J.get_LocalPosition:call(j), J.get_LocalRotation:call(j) }
        was[#was + 1] = w
        return w
    end
    local function hide(j)
        local w = mine(j)
        w[4] = w[4] or SIZE[1]:call(j)
        SIZE[2]:call(j, NOTHING)
    end
    local function goes(j, at, turn)
        mine(j)
        J.set_Position:call(j, at)
        J.set_Rotation:call(j, turn)
    end
    function R.back()
        for i = #was, 1, -1 do
            local w = was[i]
            was[i] = nil
            if J.get_Valid:call(w[1]) == true then
                J.set_LocalPosition:call(w[1], w[2])
                J.set_LocalRotation:call(w[1], w[3])
                if w[4] then SIZE[2]:call(w[1], w[4]) end
            end
        end
    end
    local function falls(g, gp, gq, dt) -- out of the gun, along it; and then to the floor
        local m, f, part = g.m, g.m.fall, g.part
        local floor = body and PLACE:call(body.place).y or -1e9
        f.t = f.t + dt
        if not f.pos then
            local far = g.out and g.k.long or 0
            f.at = towards(f.at, far, dt * max(0.01, far) / SLIDES_OUT)
            local pos, turn = gp + gq * (part.at + (g.out or NOTHING) * f.at), (gq * part.turn):normalized()
            if f.at >= far then
                f.pos, f.turn = pos, turn
                f.by = (g.out and gq * g.out * (0.4 * far / SLIDES_OUT) or NOTHING) + (g.gp and dt > 0 and (gp - g.gp) * (0.5 / dt) or NOTHING)
                if f.by:length() > 3 then f.by = f.by * (3 / f.by:length()) end
                f.side = gq * V3(1, 0, 0)
            end
            return pos, turn
        end
        if f.pos.y <= floor + 0.012 then -- on its side
            f.lies = f.lies or (vr.facing(V3((f.turn * TOP).x, 0, (f.turn * TOP).z + 1e-4), TOP) * Quaternion.new(cos(QUARTER), 0, 0, sin(QUARTER)))
            f.turn = f.turn:slerp(f.lies, min(1, dt * 12)):normalized()
            f.pos = V3(f.pos.x, floor + 0.012, f.pos.z)
        else
            f.by = f.by + V3(0, -GRAVITY * dt, 0)
            f.pos = f.pos + f.by * dt
            local k = sin(1.2 * dt)
            f.turn = (Quaternion.new(cos(1.2 * dt), f.side.x * k, f.side.y * k, f.side.z * k) * f.turn):normalized()
        end
        if f.t > LIES or (f.pos - gp):length() > FAR then m.fall = nil return nil end
        return f.pos, f.turn
    end
    local function stays_at(g, m) -- how far back the game has the slide when there is nothing left
        local by = (J.get_LocalPosition:call(g.slide.j) - g.slide.j:call("get_BaseLocalPosition")):length()
        m.calm = m.by and abs(by - m.by) < 0.0005 and by > 0.01 and by < 0.08 and m.calm + 1 or 0
        m.by = by
        if m.calm < 15 then return end
        g.pull, m.back = by, by
        told(g, "with nothing left its slide stays %.1f cm back", by * 100)
    end
    function R.pose(g, clip, bring)
        local gp, gq = PLACE:call(g.place), TURN:call(g.place)
        local m, k, part = g.m, g.k, g.part
        local dt = R.posed == n and 0 or S.every / 1e6
        R.posed = n
        if R.by_parts(g) and m and m.n >= n - 2 and not m.game and alive(g) then
            part = g.part
            if part then
                if clip then
                    mine(part.j)
                    bring(part.j, part.turn, k.mid, k.up)
                    m.from, m.from_turn = J.get_Position:call(part.j), J.get_Rotation:call(part.j)
                    m.from, m.from_turn = gq:inverse() * (m.from - gp), gq:inverse() * m.from_turn
                elseif m.goes_in and m.from then -- from the hand to under where it goes, and in
                    local e = m.goes_in
                    e.t = e.t + dt / GOES_IN
                    local home, turn = k.kind == "magazine" and part.at or k.port, part.turn
                    local gate = home + (g.out and g.out * k.long or NOTHING)
                    if e.t >= 1 then
                        m.goes_in, m.from = nil, nil
                        if k.kind ~= "magazine" then hide(part.j) end
                    elseif e.t < 0.5 then goes(part.j, gp + gq * m.from:lerp(gate, e.t * 2), (gq * m.from_turn:slerp(turn, e.t * 2)):normalized())
                    else goes(part.j, gp + gq * gate:lerp(home, e.t * 2 - 1), (gq * turn):normalized()) end
                elseif m.fall and k.kind == "magazine" then
                    local pos, turn = falls(g, gp, gq, dt)
                    if pos then goes(part.j, pos, turn) else hide(part.j) end
                elseif not m.inside then hide(part.j) end
            end
            if g.slide and k.stays and not g.pull and m.had == 0 and m.stuck then stays_at(g, m) end
            if g.slide and (m.back > 0 or not m.ready or n < m.hush) then
                for _, s in ipairs({ g.slide, g.also }) do
                    mine(s.j)
                    J.set_Position:call(s.j, gp + gq * (s.at - V3(0, 0, m.back)))
                end
            end
            if g.opened and m.swing > 0 then
                for _, e in ipairs(g.opened) do if J.get_Valid:call(e.j) == true then
                    local w = mine(e.j)
                    J.set_LocalPosition:call(e.j, w[2]:lerp(e.pos, m.swing))
                    J.set_LocalRotation:call(e.j, w[3]:slerp(e.turn, m.swing):normalized())
                end end
            end
        end
        g.gp, g.gq = gp, gq
    end

    ---------------------------------------------------------------- what its movements say
    local INFO, DATA, KEYS, MOVE, BANK = "via.motion.MotionInfo", "via.motion.AnimationTransformData", "via.timeline.ClipKeyDataSet", "via.motion.Motion", "via.motion.MotionBank"
    local LOOK = { banks = fn(MOVE, "getActiveMotionBankCount"), bank = fn(MOVE, "getActiveMotionBank"), id = fn(BANK, "get_BankID"), many = fn(MOVE, "getMotionCount(System.UInt32)"), one = fn(MOVE, "getMotionInfoByIndex(System.UInt32, System.UInt32, via.motion.MotionInfo)"),
        name = fn(INFO, "get_MotionName"), last = fn(INFO, "get_MotionEndFrame"), kind = fn(INFO, "get_MotionType"), where = fn(INFO, "getAnimationTransform"), p = fn(DATA, "get_Position"), q = fn(DATA, "get_Rotation"), has_p = fn(DATA, "get_ValidPosition"), has_q = fn(DATA, "get_ValidRotation"),
        tracks = fn(INFO, "getTracksCount"), keys = fn(INFO, "getSequencePropertyKeyTblByNo(via.motion.SequenceCategory, System.UInt32, System.UInt32, via.timeline.ClipKeyDataSet)"), good = fn(KEYS, "get_IsValid"), count = fn(KEYS, "get_KeyCount"), type = fn(KEYS, "get_PropertyType"),
        when = fn(KEYS, "getFrame"), value = fn(KEYS, "getUIntValue"), hash = fn("via.Joint", "get_NameHash") }
    local function look(g) -- runs a bit in each frame: between two of them the gun can go away, and what is known of the movement with it
        local motion = MOVES:call(g.o)
        if not motion then return end
        motion = motion:add_ref()
        local info, at = sdk.create_instance(INFO):add_ref(), sdk.create_instance(DATA):add_ref()
        local joints, by_name = {}, {}
        for _, j in ipairs(g.place:call("get_Joints"):get_elements()) do
            local e = { j = j:add_ref(), name = tostring(j:call("get_Name")), hash = LOOK.hash:call(j), p = j:call("get_BaseLocalPosition"), q = j:call("get_BaseLocalRotation") }
            local up = j:call("get_Parent")
            if e.name ~= "root" and up then
                local _, axes = made(up)
                e.axes, joints[#joints + 1], by_name[e.name] = axes, e, e
            end
        end
        local function open(m) return LOOK.one:call(motion, m.bank, m.i, info) == true and LOOK.kind:call(info) == MOTION end
        local function rest(m) -- until the next frame
            coroutine.yield()
            return valid(g.go) and (not m or open(m))
        end
        local function sample(e, frame)
            if LOOK.where:call(info, e.hash, frame + 0.0, at) ~= true then return nil end
            return LOOK.has_p:call(at) == true and LOOK.p:call(at) or e.p, LOOK.has_q:call(at) == true and LOOK.q:call(at) or e.q
        end
        local function goes_to(m, e, pieces) -- how far it gets, and how much it turns
            local most = { far = 0, turn = 0, to = NOTHING }
            for k = 0, pieces do
                local p, q = sample(e, m.last * k / pieces)
                if not p then return nil end
                local by, turn = p - e.p, turned(e.q, q)
                if by:length() > most.far then most.far, most.to = by:length(), e.axes * by end -- in the axes of the gun
                most.turn = max(most.turn, turn)
            end
            return (most.far > MOVED or most.turn > 8) and most or nil
        end
        local all, names, seen = {}, {}, {}
        for b = 0, min(16, LOOK.banks:call(motion) or 0) - 1 do
            local bank = LOOK.bank:call(motion, b)
            local id = bank and LOOK.id:call(bank)
            for i = 0, id and not seen[id] and min(80, LOOK.many:call(motion, id) or 0) - 1 or -1 do
                local m = { bank = id, i = i, does = {} }
                if open(m) then
                    m.name, m.last = tostring(LOOK.name:call(info)), LOOK.last:call(info)
                    all[#all + 1], names[#names + 1] = m, string.format("%s %.0f", m.name, m.last)
                    for k, e in ipairs(joints) do
                        m.does[e.name] = goes_to(m, e, COARSE)
                        if k % BIT == 0 and not rest(m) then return end
                    end
                end
                if not rest() then return end
            end
            if id then seen[id] = true end
        end
        note("the %s moves in %d ways: %s", g.called, #all, table.concat(names, ", "):sub(1, 900))
        -- The one of loading: the one in which something leaves the gun; if there are several, one that is called that, and the longest.
        local function best(fits)
            local out, score = nil, 0
            for _, m in ipairs(all) do
                local s = fits(m)
                s = s and s * 1000 + m.last or 0
                if s > score then out, score = m, s end
            end
            return out
        end
        local function named(m, what) return m.name:lower():find(what, 1, true) ~= nil end
        local function leaves(m, name) return m.does[name] ~= nil and m.does[name].far > GONE end
        local part = g.part and by_name[g.part.name]
        local loads = best(function(m)
            local gone = part and leaves(m, part.name)
            for name in pairs(m.does) do gone = gone or leaves(m, name) and name ~= "_00" end
            return gone and (named(m, "reload") and 3 or 1) + (part and leaves(m, part.name) and 1 or 0) or nil
        end)
        local slid = g.slide and best(function(m) local d = m.does[g.slide.name] return d and d.far < 0.2 and d.to.z < -0.8 * d.far and (named(m, "pump") and 3 or 1) or nil end)
        for _, m in ipairs(all) do
            if m == loads or m == slid or named(m, "reload") or named(m, "pump") then
                local said = {}
                for name, d in pairs(m.does) do said[#said + 1] = string.format("%s %.1f cm to %.0f %.0f %.0f, %.0f degrees", name, d.far * 100, d.to.x * 100, d.to.y * 100, d.to.z * 100, d.turn) end
                table.sort(said)
                note("  %s, %.0f frames: %s", m.name, m.last, table.concat(said, "; "):sub(1, 700))
            end
        end
        if not rest() then return end
        local got = { slid = slid and open(slid) and goes_to(slid, by_name[g.slide.name], FINE // 2) or nil }
        local function sounds(m) -- of what it says to the sound engine: when, and which one
            local from, set, out, others = SOUNDS.of:call(g.o), sdk.create_instance(KEYS):add_ref(), {}, 0
            if not from then return out end
            for t = 0, min(12, LOOK.tracks:call(info, SOUND) or 0) - 1 do
                for prop = 0, 7 do
                    if LOOK.keys:call(info, SOUND, t, prop, set) ~= true or LOOK.good:call(set) ~= true then break end
                    for k = 0, LOOK.type:call(set) == U32 and min(40, LOOK.count:call(set)) - 1 or -1 do
                        local id = LOOK.value:call(set, k)
                        if id ~= 0 and SOUNDS.has:call(from, id) == true then out[#out + 1] = { at = LOOK.when:call(set, k), id = id } else others = others + 1 end
                    end
                end
            end
            table.sort(out, function(a, b) return a.at < b.at end)
            local said, tracks = {}, {}
            for i, x in ipairs(out) do said[i] = string.format("%x at %.0f", x.id, x.at) end
            for i = 0, 4 do tracks[i + 1] = string.format("%d", LOOK.tracks:call(info, i) or 0) end -- of each kind: where they could be, if they are somewhere else
            note("  the sounds of %s: %s", m.name, #said > 0 and table.concat(said, ", "):sub(1, 600) or string.format("none; %d numbers that are not of this gun, tracks %s", others, table.concat(tracks, " ")))
            return out
        end
        if loads and open(loads) then
            local m = loads
            if not (part and leaves(m, part.name)) then -- it is another one
                part = nil
                for name, d in pairs(m.does) do if name ~= "_00" and d.far > (part and m.does[part.name].far or GONE) then part = by_name[name] end end
            end
            local step = max(1, math.ceil(m.last / FINE))
            local out1, out2, back, dir, most, widest, slide = nil, nil, 0, nil, 0, nil, g.slide and by_name[g.slide.name]
            local rear, front, far = nil, nil, got.slid and got.slid.far or 0
            for f = 0, m.last, step do
                local p = sample(part, f)
                local by = p and p - part.p or NOTHING
                local d = by:length()
                if d > 0.01 then out1, back = out1 or f, f end
                if d > 0.04 and not dir then dir = (part.axes * by):normalized() end
                if d > GONE then out2 = out2 or f end
                local s = slide and sample(slide, f)
                if s and far > 0.01 then
                    local by = (s - slide.p):length()
                    if by > 0.5 * far and d < 0.01 and out2 then rear = rear or f end
                    if by > 0.3 * far then front = f end
                end
                local open_by = 0
                for name, k in pairs(m.does) do
                    if k.turn > BENT and name ~= part.name and name ~= "_00" then local _, q = sample(by_name[name], f) open_by = open_by + (q and turned(by_name[name].q, q) or 0) end
                end
                if open_by > most + 0.5 then most, widest = open_by, f end
                if f // step % 4 == 3 and not rest(m) then return end
            end
            got.part, got.dir, got.out1, got.out2, got.back, got.rear, got.front = part, dir, out1, out2, back, rear, front
            if widest and most > BENT then
                got.opened = {}
                for name, k in pairs(m.does) do
                    if name ~= part.name and name ~= "_00" and (not g.slide or name ~= g.slide.name) then
                        local p, q = sample(by_name[name], widest)
                        if p then got.opened[#got.opened + 1] = { j = by_name[name].j, pos = p, turn = q, name = name } end
                    end
                end
            end
            note("  loading, as %s does: %s leaves from %s to %s to %.2f %.2f %.2f, and is back at %s; the slide at %s and %s; it opens %.0f degrees at %s", m.name, part.name, tostring(out1), tostring(out2), (dir or NOTHING).x, (dir or NOTHING).y, (dir or NOTHING).z, tostring(back), tostring(rear),
                tostring(front), most, tostring(widest))
            if not rest(m) then return end
            got.sounds = { out = {}, ["in"] = {}, rear = {}, front = {}, shut = {} }
            for _, x in ipairs(sounds(m)) do
                local list = x.at < ((out2 or 0) + back) / 2 and "out" or x.at <= back + 4 and "in" or rear and x.at < (rear + (front or m.last)) / 2 and "rear" or got.opened and "shut" or "front"
                local all = got.sounds[list]
                if #all < 4 then all[#all + 1] = x.id end
            end
        end
        if slid and slid ~= loads and rest() and open(slid) then sounds(slid) end
        return got
    end
    local function learnt(g, got) -- what the table said goes when the gun says something else
        local k = {}
        for name, v in pairs(g.k) do k[name] = v end
        local guess = KINDS[g.number]
        if got.sounds then g.sounds = got.sounds end
        if got.slid and got.slid.far > 0.01 and got.slid.far < 0.15 then g.pull = got.slid.far end
        if got.part and got.dir then
            local own = made(got.part.j)
            if got.opened and guess and guess.opens then -- something turns when the others are loaded too: the arms of a rocket launcher
                for name, v in pairs(guess) do k[name] = v end
                k.kind, g.opened = "opens", got.opened
                g.part = joint(g, got.part.name)
                if own:length() > 0.01 then k.port = own end
            elseif k.kind == "plain" and guess and guess.studied then
                for name, v in pairs(guess) do k[name] = v end
                k.kind, g.part = "magazine", joint(g, got.part.name)
            end
            if k.kind == "magazine" and (not g.out or got.dir:dot(g.out) > 0.85) then g.out = got.dir end -- if not, the hand of the character took it somewhere else at once
        end
        if k.kind == "plain" then return end
        g.k, g.m = k, g.k.kind == k.kind and g.m or nil
        note("  so it is loaded as what has %s: its way out %s, its slide %.1f cm", k.kind == "opens" and "something to open" or k.kind == "shells" and "shells" or "a magazine", g.out and string.format("%.2f %.2f %.2f", g.out.x, g.out.y, g.out.z) or "?", (g.pull or k.pull or 0) * 100)
    end
    local job
    -- The first time ever that this is done, it is written down before. If the game does not get to the end of it twice, it is not done again.
    local NEVER, ONCE, FINE_, TWICE = 0, 1, 2, 3
    function R.study()
        if R.blind or not (R.asked and R.asked[1] or job) then return end
        local reads = S.reads or NEVER
        if reads ~= FINE_ and not R.since then
            if reads == TWICE then R.blind = true return note("the game did not get to the end of this the last times: the movements of the guns are not read") end
            S.reads, R.since = reads == ONCE and TWICE or ONCE, n
            remember()
        end
        if R.since and n - R.since < 180 then return end
        if not job then
            local g = table.remove(R.asked, 1)
            if not valid(g.go) then return end
            job = { g = g, run = coroutine.create(look) }
        end
        local ok, got = coroutine.resume(job.run, job.g)
        if not ok then failed("the movements of the " .. job.g.called, got) end
        if coroutine.status(job.run) ~= "dead" then return end
        local g = job.g
        job = nil
        if S.reads ~= FINE_ then
            S.reads, R.since = FINE_, nil
            remember()
        end
        if ok and got and valid(g.go) then try("what they say", learnt, g, got) end
    end
    return R
end
end)()
