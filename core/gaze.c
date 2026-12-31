// SPDX-License-Identifier: GPL-3.0-or-later
/* The picture sharper where the player looks. The game draws the picture of each eye a little smaller than it is seen, and one program of
 * its own makes it big again and sharper, all of it the same. Here that program runs a few more times over the same picture, each one
 * sharper than the one before and on a smaller part of it, around where the player looks. The idea comes from VIVR.
 * Nothing is drawn with more detail than before, and nothing else of what the game does changes. Two of its functions are taken over, the
 * first time that the player wants this:
 *   the one that makes the picture big    writes down in the game's list what else has to run, with the game's own functions
 *   the one that tells the GPU to run     a program always begins at the first square of the picture: for those, at the one of its part
 * Everything is checked before. If something is not as expected, the picture stays as the game makes it. */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "eyes.h"
#include "game.h"
#include "hook.h"
#include "lauxlib.h"

#define FRESH_US 100000u  /* what the scripts said of a frame is good for this long */
#define BLINK_US 300000u  /* with the eyes shut, where they looked before; after this long, straight ahead */
#define STILL 0.022f      /* tangent, 1.3 degrees: the eyes are never still, and the part does not move for less than this */
#define GAME_LEAST 0.1249f /* of the number that says how sharp it is, what the game can have: 1/8 to 1/5 */
#define GAME_MOST 0.2005f
#define LENS 0.11f        /* tangent, 6 degrees to each side: to see where the headset believes that the player looks */
#define BIGGER 1.6f
enum { NO, YES, STRONG, SHOWN }; /* what the player chooses */
enum { LEVELS = 4, N_PARTS = 1024, TRIES = 200 };
static const float SIZE[LEVELS] = {0.36f, 0.29f, 0.23f, 0.18f}; /* tangents: 20, 16, 13 and 10 degrees to each side */
static const float SHARP[2][LEVELS] = {{0.174f, 0.182f, 0.191f, 0.2f}, {0.178f, 0.19f, 0.202f, 0.2128f}}; /* the game has 0.167. 0.2 is the most its program is made for; from 0.227 on it brings out the noise */

static Arena *A;
static Block *V;
static HookSlot *big, *run;
static struct {
    volatile uint64_t at;                 /* when the scripts said it: it is good for a while */
    uint64_t camera[2];
    float x[2], y[2], wide[2], high;      /* where, as a part of the picture of each eye, and how much of it is a tangent of 1 */
    int how;
} want;
static float held[2];                     /* the tangents of where the player looks, still */
/* What the second function has to know of the first one: which things of the lists begin where. */
static struct { volatile uint64_t thing; uint32_t x, y, to_x, to_y; } parts[N_PARTS];
static volatile uint32_t n_parts, told, begun, odd, failed, frames;
static volatile uint64_t program;         /* the sharp one */
static volatile uint32_t wrote, how_said, wrote_start; /* by the system, for the first of them: how many words, what it says of how, and whether it had to be put right */
static const char *volatile why;          /* the last thing that was not as expected */

static uint32_t u32(const void *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t u64(const void *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static float f32(const void *p) { float v; memcpy(&v, p, 4); return v; }
static uint64_t now(void) { return V->f.sceKernelGetProcessTime(); }
static bool active(const HookSlot *s) { return s && s->state == H_ACTIVE; }
static uint32_t count(uint32_t *n) { return __atomic_add_fetch(n, 1, __ATOMIC_RELAXED); }
static void not_as(const char *what) { why = what; count((uint32_t *)&odd); }

/* The last things of the list, 0 is the last one. NULL if there are not so many. */
static uint8_t *last(const uint8_t *list, uint32_t k) {
    const uint32_t here = u32(list + LIST_COUNT), n = u32(list + LIST_N);
    const uint8_t *piece = (const uint8_t *)(uintptr_t)u64(list + LIST_THINGS);
    uint32_t i = here - 1 - k;
    if (here > LIST_PIECE || k >= LIST_PIECE)
        return NULL;
    if (k >= here) {
        if (n < 2)
            return NULL;
        piece = (const uint8_t *)(uintptr_t)u64(list + LIST_PIECES + 8 * ((n - 2) % LIST_KEPT));
        i = LIST_PIECE + here - 1 - k;
    }
    return piece ? (uint8_t *)(uintptr_t)u64(piece + 8 * i) : NULL;
}
static uint32_t half(float v) { /* of a number between 1/8 and 1/4, below 0, in 16 bits */
    return 0xb000u + (uint32_t)((v * 8 - 1) * 1024 + 0.5f);
}
static uint32_t squares(float pixels) { return (uint32_t)((int)pixels + SQUARE - 1) / SQUARE; }
typedef struct { uint32_t x, y, to_x, to_y; } Part;
static bool part_of(Part *p, float x, float y, float wide, float high, uint32_t w, uint32_t h) { /* in squares: all of it inside. False if there is none */
    const float a = (x - wide) / SQUARE + 0.5f, b = (y - high) / SQUARE + 0.5f, c = (x + wide) / SQUARE + 0.5f, d = (y + high) / SQUARE + 0.5f;
    p->x = a > 0 ? (uint32_t)a : 0;
    p->y = b > 0 ? (uint32_t)b : 0;
    p->to_x = c < 0 ? 0 : c < (float)w ? (uint32_t)c : w;
    p->to_y = d < 0 ? 0 : d < (float)h ? (uint32_t)d : h;
    return p->x < p->to_x && p->y < p->to_y;
}
static void forget(uint64_t thing) { /* the game writes its lists over the ones of before: a thing of its own, or another one of ours, can be where one of ours was */
    for (int i = 0; i < N_PARTS; i++)
        if (parts[i].thing == thing)
            parts[i].thing = 0;
}
/* The program once more, on that part, with these numbers. */
static bool again(uint8_t *list, void *numbers, const uint32_t was[8], float sharp, const Part *p) {
    void *(*const write)(uint8_t *, void *, uint32_t) = (void *(*)(uint8_t *, void *, uint32_t))(uintptr_t)(A->base + A->its.numbers);
    void (*const go)(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t) = (void (*)(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t))(uintptr_t)(A->base + A->its.run);
    uint32_t c[8];
    const float v = -sharp;
    memcpy(c, was, sizeof c);
    memcpy(c + 4, &v, 4);
    c[5] = (was[5] & 0xffff0000u) | half(sharp);
    void *const to = write(list, numbers, 0);
    if (!to)
        return false;
    memcpy(to, c, sizeof c);
    go(list, p->to_x, p->to_y, 1, 0);
    const uint8_t *const thing = last(list, 0);
    if (!thing || u32(thing) != IS_RUN || u64(thing + THING_WHAT) != program || (u32(thing + THING_COLUMNS) & 0x1fffff) != p->to_x)
        return false;
    forget((uintptr_t)thing);
    const uint32_t i = __atomic_fetch_add(&n_parts, 1, __ATOMIC_RELAXED) % N_PARTS;
    parts[i].thing = 0;
    __atomic_thread_fence(__ATOMIC_RELEASE);
    parts[i].x = p->x;
    parts[i].y = p->y;
    parts[i].to_x = p->to_x;
    parts[i].to_y = p->to_y;
    __atomic_store_n(&parts[i].thing, (uintptr_t)thing, __ATOMIC_RELEASE);
    count((uint32_t *)&told);
    return true;
}
static uint64_t make_big(uint8_t *layer, uint8_t *list, uint32_t a, uint32_t b) {
    const uint8_t *const before = last(list, 0);
    const uint64_t r = ((uint64_t(*)(uint8_t *, uint8_t *, uint32_t, uint32_t))(uintptr_t)big->tramp)(layer, list, a, b);
    const uint8_t *const thing = last(list, 0), *const first = last(list, 1);
    if (!thing || thing == before || u32(thing) != IS_RUN)
        return r;
    forget((uintptr_t)thing);
    const uint64_t camera = u64(layer + SCENE_CAMERA);
    const int i = camera == want.camera[0] ? 0 : camera == want.camera[1] ? 1 : -1;
    if (i < 0 || want.how == NO || now() - want.at > FRESH_US || failed || !active(run) || u64(layer + SCENE_MIRROR))
        return r;
    /* the last two things are the numbers of the sharp program, and the program */
    const uint64_t numbers = u64(layer + SCENE_NUMBERS), sharp = scene_program(layer, PROGRAM_SHARP);
    const float w = f32(layer + SCENE_BIG + 8) - f32(layer + SCENE_BIG), h = f32(layer + SCENE_BIG + 12) - f32(layer + SCENE_BIG + 4);
    if (!sharp || u64(thing + THING_WHAT) != sharp)
        return r; /* the plain one: there is nothing to make sharper */
    if (!first || u32(first) != IS_NUMBERS || !numbers || u64(first + THING_WHAT) != numbers || u64(list + LIST_PROGRAM) != sharp) {
        not_as("the numbers of the program are not before it");
        return r;
    }
    uint32_t was[8];
    memcpy(was, first + THING_NUMBERS, sizeof was);
    const float in_x = f32(was), in_y = f32(was + 1), is = -f32(was + 4);
    if (!(w >= 256 && w <= 8192 && h >= 256 && h <= 8192) || (u32(thing + THING_COLUMNS) & 0x1fffff) != squares(w) || (u32(thing + THING_COLUMNS + 4) & 0x1fffff) != squares(h)) {
        not_as("the size of the picture");
        return r;
    }
    if (!(in_x > 0.2f && in_x < 1.01f && in_y > 0.2f && in_y < 1.01f) || !(is > GAME_LEAST && is < GAME_MOST) || (was[5] & 0xffff) - half(is) + 1 > 2) {
        not_as("the numbers of the program");
        return r;
    }
    program = sharp;
    Part p;
    const uint32_t squares_x = squares(w), squares_y = squares(h);
    const float x = want.x[i] * w, y = want.y[i] * h, wide = want.wide[i] * w, high = want.high * h;
    for (int k = 0; k < LEVELS; k++)
        if (SHARP[want.how != YES][k] > is && part_of(&p, x, y, SIZE[k] * wide, SIZE[k] * high, squares_x, squares_y) && !again(list, (void *)(uintptr_t)numbers, was, SHARP[want.how != YES][k], &p)) {
            not_as("the list did not take more");
            return r;
        }
    if (want.how == SHOWN && part_of(&p, x, y, LENS * wide, LENS * high, squares_x, squares_y)) { /* the same place of the picture in the middle, and all around it bigger */
        const float at[2] = {x, y};
        for (int k = 0; k < 2; k++) {
            const float to = f32(was + k) / BIGGER, from = f32(was + 2 + k) + at[k] * (f32(was + k) - to);
            memcpy(was + k, &to, 4);
            memcpy(was + 2 + k, &from, 4);
        }
        again(list, (void *)(uintptr_t)numbers, was, SHARP[1][0], &p);
    }
    count((uint32_t *)&frames);
    return r;
}

/* ---- the GPU's orders. A program runs from the square that three registers of it say, 0 as always, to the last one it is given. They go back
 * to 0 right after. The orders that the system writes are looked at: they can say that it begins at 0 whatever the registers have. */
#define ORDER 0xc000ff00u /* what kind of order it is. How long, is in the other bits */
#define ORDER_RUN 0xc0001500u
#define ORDER_SET 0xc0007600u
#define FROM_0 4u
static void look_at(const uint8_t *orders, uint64_t from, uint32_t x, uint32_t y, const uint32_t start[3]) {
    const uint64_t to = u64(orders + ORDERS_NEXT), most = 256;
    if (from < u64(orders + ORDERS_FROM) || to > u64(orders + ORDERS_TO) || from >= to || to - from > most || from & 3) /* they go on somewhere else */
        return;
    uint32_t *const o = (uint32_t *)(uintptr_t)from, n = (uint32_t)(to - from) / 4;
    for (uint32_t i = 0; i + 4 < n; i += (o[i] >> 16 & 0x3fff) + 2) {
        if ((o[i] & ORDER) == ORDER_SET && (o[i + 1] & 0xffff) == START_REGISTER) {
            memcpy(o + i + 2, start, 12);
            wrote_start = 1;
        }
        if ((o[i] & ORDER) == ORDER_RUN && o[i + 1] == x && o[i + 2] == y) {
            how_said = o[i + 4];
            wrote = n;
            if (o[i + 4] & FROM_0)
                o[i + 4] &= ~FROM_0;
        }
    }
}
typedef uint32_t *Dispatch(uint8_t *orders, uint32_t x, uint32_t y, uint32_t z, uint32_t how);
__attribute__((used, visibility("hidden"))) uint32_t *gaze_dispatch(uint8_t *orders, uint32_t x, uint32_t y, uint32_t z, uint32_t how, const uint8_t *thing) {
    Dispatch *const real = (Dispatch *)(uintptr_t)run->tramp;
    if ((uint64_t)(uintptr_t)__builtin_return_address(0) - A->base != A->its.dispatch_from || !program || u64(thing + THING_WHAT) != program)
        return real(orders, x, y, z, how);
    int i = 0;
    while (i < N_PARTS && __atomic_load_n(&parts[i].thing, __ATOMIC_ACQUIRE) != (uintptr_t)thing)
        i++;
    if (i == N_PARTS || parts[i].to_x != x || parts[i].to_y != y)
        return real(orders, x, y, z, how);
    void (*const set)(uint8_t *, uint32_t, const uint32_t *, uint32_t) = (void (*)(uint8_t *, uint32_t, const uint32_t *, uint32_t))(uintptr_t)(A->base + A->its.registers);
    const uint32_t start[3] = {parts[i].x, parts[i].y, 0}, none[3] = {0, 0, 0};
    set(orders, START_REGISTER, start, 3);
    const uint64_t from = u64(orders + ORDERS_NEXT);
    uint32_t *const r = real(orders, x, y, z, how);
    look_at(orders, from, x, y, start);
    set(orders, START_REGISTER, none, 3);
    count((uint32_t *)&begun);
    return r;
}
/* What goes through the lists has the thing in r13, and leaves the sixth argument free. */
__attribute__((naked)) static void dispatch(void) { __asm__("movq %r13, %r9\n jmp gaze_dispatch"); }

/* ---- for eyes.c and the scripts */
void gaze_frame(uint64_t left, uint64_t right, float outer, float inner, float top, float bottom) { /* the frame about to be drawn */
    if (want.how == NO)
        return;
    const uint64_t t = now(), seen = __atomic_load_n(&V->link.gazed, __ATOMIC_ACQUIRE), both = V->link.gaze;
    float at[2] = {0, 0};
    if (seen && t - seen < BLINK_US)
        memcpy(at, &both, sizeof at);
    const float x = at[0] - held[0], y = at[1] - held[1], far = STILL * (1 + at[0] * at[0] + at[1] * at[1]);
    if (x * x + y * y > far * far)
        memcpy(held, at, sizeof held);
    want.camera[0] = left;
    want.camera[1] = right;
    for (int i = 0; i < 2; i++) {
        want.x[i] = (held[0] + (i ? inner : outer)) / (outer + inner);
        want.wide[i] = (1 + held[0] * held[0]) / (outer + inner); /* the same angle takes more of the picture to the sides */
    }
    want.y[0] = want.y[1] = (top - held[1]) / (top + bottom);
    want.high = (1 + held[1] * held[1]) / (top + bottom);
    want.at = t;
}
/* follow(0 no, 1 yes, 2 more, 3 more and with a lens there), in every frame -> how it goes: nil if it cannot be done here, false if not yet,
 * true if it does; and whether the headset sees the eyes: nil if it does not say where they look */
static int l_follow(lua_State *L) {
    const int how = (int)luaL_checkinteger(L, 1);
    const Where *const w = &A->its;
    luaL_argcheck(L, how >= NO && how <= SHOWN, 1, "not a way");
    want.how = how;
    if (how == NO)
        return 0;
    const uint64_t t = now();
    V->link.follow = t;
    if (!w->sharpen || !w->numbers || !w->run || !w->dispatch || !w->dispatch_from || !w->registers) {
        why = "the functions of the game were not found";
        failed = 1;
    }
    if (!failed && !run) /* first the one that knows where each part begins: until it is there, nothing is added */
        run = hooks_own(w->dispatch, (void *)dispatch);
    if (!failed && active(run) && !big)
        big = hooks_own(w->sharpen, (void *)make_big);
    if (!failed && ((run && run->state == H_REJECTED) || (big && big->state == H_REJECTED))) {
        why = "a function of the game could not be taken over";
        failed = 1;
    }
    if (!failed && told > TRIES && !begun) {
        why = "the parts did not begin where they should";
        failed = 1;
    }
    if (failed) lua_pushnil(L);
    else lua_pushboolean(L, frames != 0);
    if (V->link.eyes == EYES_NONE) lua_pushnil(L);
    else lua_pushboolean(L, V->link.gazed && t - V->link.gazed < BLINK_US);
    return 2;
}
static int l_followed(lua_State *L) { /* what to write in the report */
    char s[400];
    const double deg = 57.29578;
    const int n = snprintf(s, sizeof s, "%u pictures of an eye made sharper with %u parts, %u of them where they should; the last at %.1f degrees to the right and %.1f up", frames, told, begun, (atan2(held[0], 1) * deg),
        (atan2(held[1], 1) * deg));
    if (n > 0 && (size_t)n < sizeof s)
        snprintf(s + n, sizeof s - (size_t)n, "; the system wrote %u words%s, 0x%x%s; %u not as expected%s%s", wrote, wrote_start ? " with a start" : "", how_said, how_said & FROM_0 ? ", put right" : "", odd, why ? ": " : "", why ? why : "");
    lua_pushstring(L, s);
    return 1;
}
void gaze_open(lua_State *L, Arena *a) {
    static const luaL_Reg f[] = {{"follow", l_follow}, {"followed", l_followed}, {NULL, NULL}};
    A = a;
    V = (Block *)(void *)((uint8_t *)A + A_VR);
    lua_getglobal(L, "vr");
    luaL_setfuncs(L, f, 0);
    lua_pop(L, 1);
}
