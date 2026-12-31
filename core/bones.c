// SPDX-License-Identifier: GPL-3.0-or-later
/* Sums for the character's arms, for core/hands.lua: a turn that looks somewhere, and an elbow that bends as much as it takes. */
#include <math.h>
#include <string.h>

#include "eyes.h"
#include "lauxlib.h"
#include "recore.h"

typedef struct { float x, y, z; } Vec;
typedef struct { float x, y, z, w; } Quat;
static Vec add(Vec a, Vec b) { return (Vec){a.x + b.x, a.y + b.y, a.z + b.z}; }
static Vec sub(Vec a, Vec b) { return (Vec){a.x - b.x, a.y - b.y, a.z - b.z}; }
static Vec scale(Vec a, float k) { return (Vec){a.x * k, a.y * k, a.z * k}; }
static float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static Vec cross(Vec a, Vec b) { return (Vec){a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static float length(Vec a) { return sqrtf(dot(a, a)); }
static Vec unit(Vec a) { const float l = length(a); return l > 0 ? scale(a, 1 / l) : a; }
static Quat times(Quat a, Quat b) {
    return (Quat){a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
                  a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}
static Quat back(Quat q) { return (Quat){-q.x, -q.y, -q.z, q.w}; }
static Vec turned(Quat q, Vec v) {
    const Vec u = {q.x, q.y, q.z}, t = scale(cross(u, v), 2);
    return add(add(v, scale(t, q.w)), cross(u, t));
}
static Vec beside(Vec a, Vec want) { /* a unit vector at a right angle to a: the closest to want, if there is one */
    const Vec n = unit(a);
    Vec s = sub(want, scale(n, dot(want, n)));
    if (length(s) < 1e-3f) {
        const Vec other = fabsf(n.y) < 0.9f ? (Vec){0, 1, 0} : (Vec){1, 0, 0};
        s = sub(other, scale(n, dot(other, n)));
    }
    return unit(s);
}
static Quat facing(Vec front, Vec up) { /* its z goes along front, and its y as close to up as it can */
    const Vec f = unit(front), y = beside(f, up), x = cross(y, f);
    const float t = x.x + y.y + f.z;
    float s;
    if (t > 0) {
        s = sqrtf(t + 1) * 2;
        return (Quat){(y.z - f.y) / s, (f.x - x.z) / s, (x.y - y.x) / s, s / 4};
    }
    if (x.x > y.y && x.x > f.z) {
        s = sqrtf(1 + x.x - y.y - f.z) * 2;
        return (Quat){s / 4, (y.x + x.y) / s, (f.x + x.z) / s, (y.z - f.y) / s};
    }
    if (y.y > f.z) {
        s = sqrtf(1 + y.y - x.x - f.z) * 2;
        return (Quat){(y.x + x.y) / s, s / 4, (f.y + y.z) / s, (f.x - x.z) / s};
    }
    s = sqrtf(1 + f.z - x.x - y.y) * 2;
    return (Quat){(f.x + x.z) / s, (f.y + y.z) / s, s / 4, (x.y - y.x) / s};
}

static Vec vec(lua_State *L, int i) {
    const float *v = recore_to_vec(L, i);
    if (!v)
        luaL_argerror(L, i, "a vector");
    return (Vec){v[0], v[1], v[2]};
}
static Quat quat(lua_State *L, int i) {
    const float *v = recore_to_vec(L, i);
    if (!v)
        luaL_argerror(L, i, "a quaternion");
    return (Quat){v[0], v[1], v[2], v[3]};
}
static void push(lua_State *L, Vec v) { recore_push_vec(L, 3, &v.x); }
static void push_turn(lua_State *L, Quat q) {
    const float l = sqrtf(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    q = (Quat){q.x / l, q.y / l, q.z / l, q.w / l};
    recore_push_vec(L, 5, &q.x);
}
static int l_facing(lua_State *L) { /* facing(front, up) */
    push_turn(L, facing(vec(L, 1), vec(L, 2)));
    return 1;
}
static int l_between(lua_State *L) { /* between(a, b): the shortest turn that takes a to where b points */
    const Vec a = unit(vec(L, 1)), b = unit(vec(L, 2)), c = cross(a, b);
    const float d = dot(a, b);
    push_turn(L, d < -0.9999f ? (Quat){beside(a, a).x, beside(a, a).y, beside(a, a).z, 0} : (Quat){c.x, c.y, c.z, 1 + d});
    return 1;
}
static int l_roll(lua_State *L) { /* roll(turn, other, axis): how much turn has to go around the axis to be as close to the other as that takes it, in radians */
    const Quat r = times(quat(L, 2), back(quat(L, 1)));
    const double pi = 3.14159265358979323846, a = 2 * atan2(dot((Vec){r.x, r.y, r.z}, unit(vec(L, 3))), r.w);
    lua_pushnumber(L, a > pi ? a - 2 * pi : a < -pi ? a + 2 * pi : a);
    return 1;
}
/* bend(shoulder, its turn, elbow, its turn, wrist, where the wrist has to be, to which side the elbow goes, hinge)
 *   -> the new turns of the shoulder and of the elbow, and where the wrist gets to
 * hinge: what the elbow bends around, in the shoulder's own axes: upper arm times forearm. */
static int l_bend(lua_State *L) {
    const Vec s = vec(L, 1), e = vec(L, 3), w = vec(L, 5), to = vec(L, 6), pole = vec(L, 7), hinge = vec(L, 8);
    const Quat sq = quat(L, 2), eq = quat(L, 4);
    const float a = length(sub(e, s)), b = length(sub(w, e));
    luaL_argcheck(L, a > 0.01f && b > 0.01f, 3, "an arm without length");
    const Vec way = sub(to, s);
    float d = length(way);
    const float most = (a + b) * 0.998f, least = fabsf(a - b) + 0.02f * (a + b);
    const Vec n = d > 1e-4f ? scale(way, 1 / d) : unit(sub(w, s));
    d = d > most ? most : d < least ? least : d;
    const float along = (a * a - b * b + d * d) / (2 * d), out = sqrtf(fmaxf(0, a * a - along * along));
    const Vec p = beside(n, pole), axis = cross(p, n), new_e = add(s, add(scale(n, along), scale(p, out))), new_w = add(s, scale(n, d));
    /* the upper arm takes its hinge with it, and then the forearm turns around that */
    const Quat upper = times(facing(sub(new_e, s), axis), back(facing(sub(e, s), turned(sq, hinge))));
    const Quat fore = times(facing(sub(new_w, new_e), axis), back(facing(turned(upper, sub(w, e)), axis)));
    push_turn(L, times(upper, sq));
    push_turn(L, times(fore, times(upper, eq)));
    push(L, new_w);
    return 3;
}
void bones_open(lua_State *L) {
    static const luaL_Reg f[] = {{"facing", l_facing}, {"between", l_between}, {"roll", l_roll}, {"bend", l_bend}, {NULL, NULL}};
    lua_getglobal(L, "vr");
    luaL_setfuncs(L, f, 0);
    lua_pop(L, 1);
}
