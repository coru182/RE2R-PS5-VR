-- SPDX-License-Identifier: GPL-3.0-or-later
-- The flashlight with every kind of gun. A part of tests/scene.lua. The character here does what the one of the game does: with the flashlight on
-- they carry a long gun at their side, when they aim with it the flashlight is not seen and slips in a hand that opens for the gun, and what is
-- taken out comes from where it was put away. None of that can be seen by the player: the gun and the flashlight are always in their hands in
-- the same way, and with both hands on the gun its light goes where the gun points.
return function(W)
local check, said, lines, condition, equipment, hand, frame, now, near, points, angle = W.check, W.said, W.lines, W.condition, W.equipment, W.hand, W.frame, W.now, W.near, W.points, W.angle
local HOLD, GUN, AIM = 4, 16, 32
local function V3(x, y, z) return Vector3f.new(x, y, z) end
local function X(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), math.sin(a), 0, 0) end
local function Y(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, math.sin(a), 0) end
local function Z(a) a = math.rad(a) / 2 return Quaternion.new(math.cos(a), 0, 0, math.sin(a)) end
local STILL = Y(0)
-- As they were seen in the game when the character aims: how long, and in the axes of the hand how far from the wrist, and how many degrees its
-- front is from the fingers and its top from the thumb. alike: those of the same size are held in the same way.
local GUNS = {
    { "wp0000", 0.16, 0.08, 5, 12 }, { "wp1000", 0.64, 0.10, 22, 12, long = true }, { "wp3000", 0.24, 0.09, 5, 12 }, { "wp2200", 0.44, 0.08, 22, 12, long = true }, { "wp0100", 0.15, 0.08, 5, 12 }, { "wp4200", 0.70, 0.11, 10, 7, long = true },
    { "wp0200", 0.16, 0.09, 5, 12 }, { "wp4300", 0.60, 0.09, 20, 12, long = true }, { "wp0300", 0.17, 0.08, 8, 12 }, { "wp4100", 0.45, 0.10, 22, 14, long = true }, { "wp0600", 0.15, 0.08, 5, 12 }, { "wp8700", 0.90, 0.08, 12, 53, long = true },
    { "wp0700", 0.17, 0.09, 5, 12 }, { "wp8400", 0.45, 0.14, 77, 114, long = true, always = true }, { "wp2000", 0.22, 0.08, 5, 12 }, { "wp7000", 0.18, 0.09, 5, 12 }, { "wp1000", 0.64, 0.10, 22, 12, long = true, again = true },
}
local AT_SIDE = V3(-0.02, -0.07, -0.02) -- where the wrist of the left hand goes with both on a pistol

---------------------------------------------------------------- the character
local g, since, support, gripped = nil, 0, nil, false -- the gun, for how many frames they have had it, where their left hand goes on it, and if it is there
local stance, from, k = "", { STILL, V3(0, 0, 0) }, 0 -- how they stand: it takes some time to get there
local calm = { STILL, STILL }           -- a long gun with nothing to do, and at their side with the flashlight
local SIDE, LYING = { X(35) * Y(22), V3(0.03, 0.04, -0.06) }, { X(60) * Y(-20), V3(0.3, 0.2, -0.25) }
local other = STILL                     -- the hand was made with the gun in another way than how they aim
W.each(function()
    local c = condition.props
    c.IsHold = sim.doing() & AIM ~= 0
    since = since + 1
    local with = c.IsLight == true
    local is = c.IsHold and "aims" or with and "with it" or "calm"
    local to = (not g or not g.long or g.always or is == "aims") and { STILL, V3(0, 0, 0) } or is == "with it" and SIDE or { calm[1], V3(0.02, 0, 0.01) }
    if is ~= stance then stance, from, k = is, { W.had or to[1], W.had_at or to[2] }, 0 end
    k = math.min(1, k + 1 / 15)
    local turn, at = from[1]:slerp(to[1], k):normalized(), from[2]:lerp(to[2], k)
    if since < 25 and g and g.long and not g.always then turn, at = LYING[1]:slerp(turn, since / 25):normalized(), LYING[2]:lerp(at, since / 25) end -- from their back
    W.had, W.had_at = turn, at
    W.loosen((other:inverse() * turn):normalized(), at)
    gripped = c.IsHold and (not with or g and g.long) and true or false
    W.both(gripped and (g and g.ahead or AT_SIDE) or nil, 45)
    W.R_.aims = c.IsHold and g and g.straight or nil -- to the front, with its top up
    W.sees.hides, W.sees.slips = (c.IsHold and with and g and g.long and 8 or 0) + (W.sees.puts_out and 16 or 0), gripped and with and X(50) * Z(30) or nil
end)
W.work(function() -- where the left palm is on the gun, while they aim
    if not (gripped and g and g.w) then return end
    local p, q = W.world(W.L.wrist)
    support = g.w.go.transform.turn:inverse() * (p + q * W.FINGERS.L * 0.09 - g.w.go.transform.pos)
    g.w.support = support
end)

---------------------------------------------------------------- what is seen
local function in_right(w) local r, x = now().right, now().guns[w] return r[2]:inverse() * (x[1] - r[1]), (r[2]:inverse() * x[2]):normalized() end
local function in_left() local l, x = now().wrist, now().lens return l[2]:inverse() * (x[1] - l[1]), (l[2]:inverse() * x[2]):normalized() end
local function apart(a, b) return math.deg(2 * math.acos(math.min(1, math.abs((a:inverse() * b).w)))) end
local function moved(what, p, q, was_p, was_q, far, turn) -- how something is in a hand, from how it was
    local d, a = (p - was_p):length(), apart(q, was_q)
    check(d <= far and a <= turn, "%s: it moves in the hand, %.1f cm and %.1f degrees", what, 100 * d, a)
end
local BACK, OUT = V3(0, 0, -1), V3(0, -1, 0) -- the light comes out of the back of the lamp, and out of that end of the flashlight
local function on_the_gun(what)
    local m = now().guns[g.w][3]
    points(now().lamp[2] * BACK, m[2] * V3(0, 0, 1), what .. ": the light", 0.5)
    near(now().lamp[1], m[1] + m[2] * V3(0, -0.02, 0.04), what .. ": where it comes from", 1e-3)
    check(now().light and not now().torch, "%s: the light is %s, and the flashlight %s", what, now().light and "seen" or "NOT SEEN", now().torch and "too" or "is not")
end
local function in_the_hand(what)
    points(now().lamp[2] * BACK, now().lens[2] * OUT, what .. ": the light", 1)
    near(now().lamp[1], now().lens[1], what .. ": where it comes from", 5e-3)
    check(now().light and now().torch, "%s: the light is %s, and the flashlight %s", what, now().light and "seen" or "NOT SEEN", now().torch and "too" or "is not")
end
local function frames(n, each) for i = 1, n do frame() if each then each(i) end end end
local function press_lamp() sim.pad(0, 0, 0, false, true) frames(3) sim.pad(0) end
local function to_gun(at, turn) hand.l = at + turn * (support or V3(0, 0.02, g.long and 0.3 or 0)) - W.eyes() W.reach() end -- at, turn: of the gun, as it goes with one hand
local function away() hand.l = V3(-0.3, -0.3, -0.25) W.reach() end

---------------------------------------------------------------- with each one of them
for i, x in ipairs(GUNS) do
    local palm = V3(-0.8, -0.2, 0.1):normalized() * x[3]
    x.w = x.again and GUNS[2].w or W.gun(x[1], V3(0, 0.04, x[2]), 0, { front = x[4], roll = x[5], away = palm })
    local turn = (W.R_.weapon.props.BaseLocalRotation * x.w.hangs.fields.OfsetRotation * x.w.muzzle.turn):normalized() -- in the axes of the wrist
    x.straight = turn:inverse()
    local made = X(-61) * W.R_.wrist.turn_first * turn -- in those in which the arms were made: the fingers go to -x
    if x.long then x.ahead = palm + made * V3(0, -0.04, math.min(0.35, x[2] * 0.6)) + V3(0.09, 0, 0) end -- and on a long one: the palm is under its front
end
local LOW, HIGH = V3(0.15, -0.5, -0.35), V3(0.05, -0.12, -0.45)
local function right_to(v) hand.r = v W.reach() end
-- With nothing to do, a long gun is a bit on its side: more than when they aim, from the thumb.
g = GUNS[2] equipment.props.EquipWeapon = g.w.o.at hand.rq = Y(0) right_to(LOW) away()
for _, a in ipairs({ Z(28), Z(-28) }) do
    local t = W.THUMB.R:dot((W.R_.weapon.props.BaseLocalRotation * a * g.w.hangs.fields.OfsetRotation):normalized() * V3(0, 1, 0))
    if not W.least or t < W.least then W.least, calm = t, { a, STILL } end
end
g = GUNS[1] equipment.props.EquipWeapon = g.w.o.at frames(60)
press_lamp() frames(80) in_the_hand("the pistol, with the flashlight on") check(not said("ERROR"), "something fails")
local home_p, home_q = in_left() -- how the flashlight goes in the hand
local home = {} for i, q in ipairs(now().fingers) do home[i] = q end
local function flashlight_is(what)
    in_the_hand(what)
    local p, q = in_left() moved(what .. ", the flashlight", p, q, home_p, home_q, 1e-3, 0.5)
    for i, q in ipairs(home) do local a = apart(q, now().fingers[i]) check(a < 1, "%s: a finger of that hand moves %.1f degrees", what, a) end
end
local function each_one(with) -- with: the light is on when the gun is taken out
    for i = 1, #GUNS do
        g = nil
        local x = GUNS[i]
        local what = x[1] .. (x.again and ", again" or "") .. (with and "" or ", without light at first")
        support = x.w.support -- it is known since the last time
        right_to(LOW) W.wants(x.w) frame() g, since = x, 0 frame()
        check(equipment.props.EquipWeapon == x.w.o.at, "%s: it is not in the hand", what)
        local p, q = in_right(x.w)
        local first_p, first_q = p, q
        local function goes_with_the_hand(j) -- and stays as it is in it, or goes to how it is when they aim little by little
            local how = string.format("%s, %d", what, j)
            points(now().guns[x.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), how .. ": the gun", 1.5) points(now().guns[x.w][3][2] * V3(0, 1, 0), hand.rq * V3(0, 1, 0), how .. ": its top", 1.5)
            local a, b = in_right(x.w)
            moved(how, a, b, p, q, 0.012, 6) p, q = a, b
        end
        frames(70, function(j) goes_with_the_hand(j) if with then flashlight_is(what .. ", " .. j) end end)
        if x.seen or x.always then moved(what .. ", all that time", p, q, first_p, first_q, 1e-3, 0.5) end
        if not with then
            press_lamp() frames(60, function(j) goes_with_the_hand(200 + j) check(now().light, "%s, %d: it has just been put on, and there is no light", what, j) if j > 40 then flashlight_is(what .. ", now with it, " .. j) end end)
        end
        -- With the left hand where that of the character goes: if nobody knows where, they aim to show it. Up to then the light is one of the two.
        local function lit(j) check(now().light, "%s, with that hand on its way, %d: the light is not seen", what, j) end
        local at, turn = now().guns[x.w][1], now().guns[x.w][2]
        to_gun(at, turn) frames(80, lit) check(support ~= nil, "%s: they do not aim to show where that hand goes", what) to_gun(at, turn) frames(30, lit)
        check(sim.doing() & HOLD == HOLD, "%s: it is not held with both hands", what)
        local aimed_p, aimed_q = in_right(x.w)
        local function with_both(j)
            local how = string.format("%s, with both hands, %d", what, j)
            on_the_gun(how) points(now().guns[x.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), how .. ": the gun", 2)
            local a, b = in_right(x.w) moved(how, a, b, aimed_p, aimed_q, 2e-3, 1)
        end
        frames(5, with_both)
        local far = hand.l - hand.r
        local function both_to(v) hand.l, hand.r = v + hand.rq * far, v W.reach() frames(2) end
        far = hand.rq:inverse() * far
        for _, a in ipairs({ Y(-25) * X(15), X(-30), STILL }) do hand.rq = a both_to(LOW) frames(4, with_both) end -- to other places
        check(sim.doing() & AIM == 0, "%s: they aim with it down", what)
        both_to(HIGH) frames(45, function(j) with_both(100 + j) end) check(sim.doing() & AIM == AIM, "%s: they do not aim with it up, with both hands", what)
        both_to(LOW) frames(40, function(j) with_both(200 + j) end)
        -- Without it: the flashlight is in the hand again.
        away() frames(12, lit) frames(35, function(j) if j > 25 then flashlight_is(what .. ", with one hand again, " .. j) end end) x.seen = true
        p, q = in_right(x.w) moved(what .. ", with one hand again", p, q, aimed_p, aimed_q, 2e-3, 1)
        -- They aim with one: with a long gun the game does not show the flashlight, and there are movements that put out its light.
        right_to(HIGH) frames(60, function(j) flashlight_is(what .. ", aiming, " .. j) goes_with_the_hand(300 + j) end) check(sim.doing() & AIM == AIM, "%s: they do not aim", what)
        W.sees.puts_out = true frames(5, function() flashlight_is(what .. ", when its light is put out") end) W.sees.puts_out = nil
        right_to(LOW) frames(40, function(j) flashlight_is(what .. ", down again, " .. j) end) p, q = in_right(x.w) moved(what .. ", down again", p, q, aimed_p, aimed_q, 2e-3, 1)
        if not with then press_lamp() frames(40) check(not now().light, "%s: the light does not go off", what) end
    end
end
local ALL = GUNS
if W.few then GUNS = { ALL[1], ALL[2], ALL[10], ALL[12] } end
each_one(true)
press_lamp() frames(60) check(not now().light and not now().torch, "it does not go off")
GUNS = { ALL[4], ALL[1], ALL[14], ALL[6] }
if W.few then GUNS = { ALL[4] } end
each_one(false)

---- If the game does not take a child of the hand where its joint is put, it is taken there.
do
    W.child.stiff = true
    local x, from = ALL[14], #lines
    x = ALL[4] right_to(LOW) away() W.wants(x.w) g, since = x, 0 press_lamp() frames(90) -- at their side, for the character
    check(said("the wp2200 does not go where the hand has it, but", from), "it does not say that it has to be taken there")
    frames(20, function(j) points(now().guns[x.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), "taken there, " .. j .. ": the gun", 1.5) points(now().guns[x.w][3][2] * V3(0, 1, 0), hand.rq * V3(0, 1, 0), "taken there, " .. j .. ": its top", 1.5) end)
    right_to(HIGH) frames(60, function(j) points(now().guns[x.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), "taken there, up, " .. j .. ": the gun", 1.5) end)
    W.child.stiff = false press_lamp() right_to(LOW) frames(60)
end

---- The first thing that somebody else has is a long gun, held up, and the flashlight goes on. Nothing of theirs has been seen yet.
g, since, support = ALL[4], 100, nil equipment.props.EquipWeapon = g.w.o.at away() right_to(HIGH) W.somebody("pl5000") frames(60)
local p, q = in_right(g.w)
press_lamp()
local stops, aims = 0, nil
frames(260, function(j)
    local how = "the first one of somebody, " .. j
    points(now().guns[g.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), how, 1.5)
    check(now().light, "%s: there is no light", how)
    if sim.doing() & AIM == 0 then stops = stops + 1 elseif stops > 0 then aims = aims or j end
    if j > 200 then flashlight_is(how) end
end)
check(stops > 40 and stops < 150 and aims, "they do not stop for a moment to show how the flashlight goes in the hand: %d frames", stops)

---- Somebody that always holds a pistol up: they stand with the flashlight as at rest then.
local function by_the_player() frames(10) if now().light then press_lamp() frames(20) end press_lamp() end -- the light, and not by itself
do
    local from = #lines
    g, since, support = ALL[1], 100, nil equipment.props.EquipWeapon = g.w.o.at W.somebody("pl6000") by_the_player() frames(90)
    check(sim.doing() & AIM == AIM and said("the flashlight lies in the left hand as the character has it now", from), "with a pistol held up all the time, nobody sees how the flashlight goes in the hand")
    frames(10, function(j) flashlight_is("with a pistol held up all the time, " .. j) end)
end

---- One that takes out a long gun before anything else, with the flashlight on and the hand down: it goes as the hand was made. And if that is no
---- good for a gun, the first one goes as they have it until they aim, and the next one as that one.
do
    local made = W.R_.weapon.props.BaseLocalRotation
    local function straight(what) return function(j)
        points(now().guns[g.w][3][2] * V3(0, 0, 1), hand.rq * V3(0, 0, -1), what .. ", " .. j .. ": the gun", 1.5) points(now().guns[g.w][3][2] * V3(0, 1, 0), hand.rq * V3(0, 1, 0), what .. ", " .. j .. ": its top", 1.5)
    end end
    local function first(who, x) -- they have nothing in the hand yet, and the flashlight on
        right_to(LOW) g, support, equipment.props.EquipWeapon = nil, nil, nil W.somebody(who) by_the_player() frames(60)
        W.wants(x.w) frame() g, since = x, 0 frame()
        check(equipment.props.EquipWeapon == x.w.o.at and now().light, "%s: the first gun is not in the hand, or there is no light", who)
    end
    first("pl7000", ALL[4]) frames(60, straight("the first gun of all"))
    other = X(100) W.R_.weapon.props.BaseLocalRotation = (made * other):normalized()
    local from = #lines
    first("pl8000", ALL[4]) frames(30) check(said("the wp2200 cannot go in the hand as the hand was made", from), "it goes as the hand was made, and that is no good")
    right_to(HIGH) frames(200) straight("once they have aimed with it")(0)
    right_to(LOW) W.wants(ALL[2].w) frame() g, since = ALL[2], 0 frame() frames(60, straight("the next one"))
    check(said("the wp1000 can go in the hand as the wp2200", from), "it does not say how the next one goes")
    other = STILL W.R_.weapon.props.BaseLocalRotation = made
end
check(not said("ERROR") and not said("IT IS NOT DRAWN"), "something fails, or there was no light")
end
