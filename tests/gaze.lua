-- SPDX-License-Identifier: GPL-3.0-or-later
-- The picture sharper where the player looks. A part of tests/scene.lua, with the player already in the game. In every frame the game makes the
-- picture of each eye big (tests/sharp.h), and here is what each place of it ended up with. PART: gaze; gaze-refused, the game's functions cannot
-- be taken over; gaze-lost, what tells the GPU is another place of the game.
return function(W)
local check, said, lines, frame = W.check, W.said, W.lines, W.frame
local WIDE, HIGH = 1920, 2160
local GAME, YES, MORE, LENS = 0.16656, 0.2, 0.2128, 0.178
local OUT, IN, UP = W.edges[1], W.edges[2], W.edges[3]
local function kept(way, guard) return 1 | 1 << 2 | 64 << 4 | 64 << 11 | way << 46 | guard << 48 end
local at                                -- where the player looks, as tangents. nil: their eyes are not seen. false: the headset cannot say
local how, ran, squares, back, asks = {}, 0, 0, true, false
local guard, way
local function one() -- a frame: the headset, the game, and its two pictures
    if at then asks = sim.look(at[1], at[2]) elseif at == nil then asks = sim.look() else asks = sim.look(false) end
    frame()
    for e, cam in ipairs({ W.cameras() }) do ran, squares, back = sim.big(e, how.camera or cam, how.wide or WIDE, how.high or HIGH, how) if not how.any then check(back, "what comes after does not begin at the first square") end end
    for i = #lines, math.max(1, #lines - 12), -1 do
        local v = tonumber(lines[i]:match("@keep (%d+)"))
        if v then way, guard = v >> 46 & 3, v >> 48 & 3 break end
    end
end
local function frames(k) for _ = 1, k do one() end end
local function pixel(e, x, y) return (x + (e == 1 and OUT or IN)) / (OUT + IN) * WIDE, (UP - y) / (2 * UP) * HIGH end
local function sharp(e, x, y) return sim.square(e, pixel(e, x, y)) end
local function is(x, y, much, what)
    for e = 1, 2 do
        local v, _, _, times, same = sharp(e, x, y)
        check(v and math.abs(v - much) < 1e-4, "%s, eye %d at %.2f %.2f: %s, not %.4f", what, e, x, y, tostring(v), much)
        check(same, "%s, eye %d: the two numbers that say how sharp are not the same", what, e)
        check(times >= 1, "%s: a place without a picture", what)
    end
end
local function as_game(what)
    check(ran == 1 and squares == math.ceil((how.wide or WIDE) / 16) * math.ceil((how.high or HIGH) / 16), "%s: the picture is not the game's: %d times, %d squares", what, ran, squares)
end
local function start(number) how, W.lines_from = {}, #lines sim.fire("reset") W.start(number) end

sim.programs(true, true)
if PART == "gaze-refused" then
    at = { 0.2, 0.1 } start(kept(1, 3)) local from = #lines frames(100)
    check(sim.sharp_hooks(W.REJECTED) == 1, "it does not begin with the one that tells the GPU") frames(20) as_game("refused")
    check(said("@noeyes", from) and said("could not be taken over", from), "the player does not know that it cannot be") check(sim.sharp_hooks(W.REJECTED) == 1, "it goes on after the first one is refused")
    frames(30) check(not asks, "the eyes are looked at for nothing") return
end
if PART == "gaze-lost" then
    at = { 0.2, 0.1 } start(kept(1, 3)) local from = #lines how.elsewhere = 1
    for _ = 1, 10 do frames(12) sim.sharp_hooks(W.ACTIVE) end
    frames(60) check(said("@noeyes", from) and said("did not begin where they should", from), "it does not see that its parts are not where they should") as_game("lost") return
end

---------------------------------------------------------------- not chosen: nothing is taken over, and nobody looks at the eyes
at = { 0.2, 0.1 }
frames(200) check(sim.sharp_hooks(W.ACTIVE) == 0 and not asks, "it looks at the eyes without being asked to") as_game("not chosen")

---------------------------------------------------------------- chosen, for the first time: it is written down before
start(kept(1, 0)) frames(100) check(sim.sharp_hooks(W.ACTIVE) == 0 and guard == 1 and way == 1 and not asks, "it is not written down before the first time: %s %s", tostring(way), tostring(guard)) as_game("before")
check(said("chosen another time: sharper where the player looks, way 1"), "it does not say what was chosen")
frames(200) check(asks, "it does not ask for the eyes") as_game("with only one of the two") check(sim.sharp_hooks(W.ACTIVE) >= 1, "it does not take over the first one")
frames(5) check(sim.sharp_hooks(W.ACTIVE) == 2, "it does not take over the second one") frames(30)
is(0.2, 0.1, YES, "where they look") is(-0.6, 0.1, GAME, "to the left") is(0.2, -0.7, GAME, "below") is(0.2 + 0.27, 0.1, 0.182, "at its side") is(0.2, 0.1 + 0.33, 0.174, "above it")
check(ran == 5, "%d parts and not 4", ran - 1) check(squares < 1.3 * 120 * 135, "too much of it is made again: %d", squares)
check(said("sharper where the player looks: "), "it does not say that it works") check(guard == 1, "it was too soon to say that it works") frames(480) check(guard == 3 and way == 1, "it does not write down that it works: %s", tostring(guard))

---------------------------------------------------------------- everywhere: where they look is sharp, in the two eyes, and nothing is sharper than that
for _, p in ipairs({ { 0, 0 }, { -0.4, 0.3 }, { 0.5, -0.5 }, { 0.8, 0.8 }, { -0.9, -0.9 }, { 0, 1.2 } }) do
    at = p frames(3) is(p[1], p[2], YES, "looking there")
    local most = 0
    for x = -9, 9 do for y = -13, 13 do for e = 1, 2 do local v = sharp(e, x / 10, y / 10) if v then most = math.max(most, v) end end end end
    check(most < YES + 1e-4, "something is sharper than it should: %.3f", most)
    for e = 1, 2 do local a, b, x, y = sharp(e, p[1], p[2]) x, y = pixel(e, p[1], p[2]) local _, u, v = sharp(e, p[1], p[2]) check(math.abs(u - (x + 0.5) * 0.9 + 0.5 - 0.05) < 0.6 and math.abs(v - (y + 0.5) * 0.9 + 0.5 - 0.05) < 0.6, "the picture moved: %.2f for %.2f", u, x) end
end
for _, p in ipairs({ { -3, 0 }, { 5, -5 }, { 1000, 1000 }, { 0 / 0, 0 }, { -1e30, 1e30 } }) do at = p frames(3) check(ran >= 1 and ran <= 5 and squares <= 5 * 120 * 135, "looking to where nothing is drawn: %d, %d", ran, squares) end -- no harm
at = { 1.95, 0 } frames(3) check(ran >= 1, "at the edge")

---------------------------------------------------------------- still: a little does not move it, more does
at = { 0, 0 } frames(3) local x0 = {} local function edge() for i = 0, 119 do if sim.square(1, i * 16 + 8, HIGH / 2) > GAME + 1e-3 then return i end end end
local was = edge() at = { 0.015, 0.01 } frames(3) check(edge() == was, "it moves with less than a degree") at = { 0.05, 0 } frames(2) check(edge() ~= was, "it does not follow the eyes")
-- With the eyes shut it stays for a while, and then it is the middle.
at = { 0.5, 0.3 } frames(3) at = nil frames(15) is(0.5, 0.3, YES, "a blink") frames(30) is(0, 0, YES, "without eyes: the middle") is(0.5, 0.75, GAME, "without eyes, where they looked before")
local from = #lines frames(1000) check(said("@eyes", from) and said("does not see the eyes", from), "the player does not know that their eyes are not seen") from = #lines frames(1000) check(not said("@eyes", from), "it says it twice")
at = { 0.5, 0.3 } frames(3) is(0.5, 0.3, YES, "the eyes are back")

---------------------------------------------------------------- the lists of the game: other things before, in whatever place, at the end of a piece and at the beginning of another
for i = 0, 40 do how = { before = i } frames(1) check(ran == 5, "after %d other things: %d", i, ran) is(0.5, 0.3, YES, "after other things") end
how = {}
---- How the system tells the GPU: as we think, saying that it begins at the first square, or writing where it begins by itself.
for i = 0, 2 do how = { system = i } frames(2) check(ran == 5 and back, "the system in another way, %d: %d", i, ran) is(0.5, 0.3, YES, "the system in way " .. i) is(-0.6, 0.1, GAME, "the system in way " .. i) end
---- What is not for this: the plain program, a mirror, another camera, another size, numbers that nobody knows.
how = { plain = 1 } frames(2) check(ran == 0, "the plain program is not left alone") how = { mirror = 1 } frames(2) as_game("a mirror") how = { camera = 0x1234 } frames(2) as_game("another camera")
how = { wide = 128, high = 128 } frames(2) as_game("a tiny one") for i = 1, 3 do how = { broken = i } frames(2) check(ran == (i == 3 and 2 or 1), "numbers that nobody knows, %d: %d", i, ran) end
how = { wide = 1725, high = 1941 } WIDE, HIGH = 1725, 1941 frames(3) check(ran == 5, "not a multiple of 16") is(0.5, 0.3, YES, "not a multiple of 16") WIDE, HIGH = 1920, 2160
how = { before = 14, refuse = 1 } frames(2) check(ran >= 1, "the list is full") how = {} frames(3) is(0.5, 0.3, YES, "after all that") check(ran == 5, "it does not go on: %d", ran)

---------------------------------------------------------------- the other ways
start(kept(2, 3)) frames(100) is(0.5, 0.3, MORE, "more") is(-0.6, 0.1, GAME, "more, to the left") check(ran == 5, "more: %d", ran)
start(kept(3, 3)) frames(100) check(ran == 6, "with a lens: %d", ran) is(0.5, 0.3, LENS, "in the lens")
for e = 1, 2 do
    local x, y = pixel(e, 0.5, 0.3) local _, u, v = sim.square(e, x, y) check(math.abs(u - x * 0.9 + 0.05) < 0.6 and math.abs(v - y * 0.9 + 0.05) < 0.6, "the lens is not on what they look at: %.1f %.1f for %.1f %.1f", u, v, x, y)
    local _, a = sim.square(e, x - 32, y) local _, b = sim.square(e, x + 32, y) check(math.abs((b - a) - 64 * 0.9 / 1.6) < 0.1, "the lens is not a lens: %.1f", b - a)
    local _, a = sim.square(e, x, y - 32) local _, b = sim.square(e, x, y + 32) if a and b then local _, _, c = sim.square(e, x, y - 32) local _, _, d = sim.square(e, x, y + 32) check(math.abs((d - c) - 64 * 0.9 / 1.6) < 0.1, "nor from top to bottom: %.1f", d - c) end
end
---- It did not get to the end twice: not again, and the player knows.
from = #lines start(kept(1, 2)) frames(300) as_game("after two failures") check(not asks and said("@noeyes", from), "it tries a third time")
---- The headset cannot say where they look: as without eyes.
at = false start(kept(1, 3)) frames(100) is(0, 0, YES, "a headset without eyes")
---- Not any more: at once, and the eyes are left alone.
at = { 0.2, 0.1 } sim.fire("reset") sim.big(1, (W.cameras()), WIDE, HIGH, {}) start(kept(0, 3)) frames(100) as_game("not any more") check(not asks, "the eyes are still looked at")
check(not said("attempt to"), "a script failed")
end
