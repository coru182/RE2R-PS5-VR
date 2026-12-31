// SPDX-License-Identifier: GPL-3.0-or-later
/* Ten functions of the game are taken over. Nine do nothing new until a script asks for it:
 *   the projection of a camera      each eye sees more towards its own side, which a camera cannot do
 *   the reflection in a mirror      the same, for what the camera sees in it
 *   the matrices of a scene         the same, where the game goes without it: to blend each frame with the ones before
 *   the drawing of an interface     what goes on the screen (bullets, icons, texts) is placed in the world
 *   the place of an interface       where: on a panel that covers what the game's own camera sees
 *   what the controller says        nothing, while the player is in the menu
 *   whether it is dark              the player wants the flashlight, or not
 *   from where a gun shoots         out of the one in the player's hand, and to where it points. Two of them: for what flies and for what
 *                                   comes out in a stream
 * The first five between the start of BeginRendering and the end of EndRendering only: outside of that the game
 * finds everything as it left it. The ones of the interfaces are called from several threads.
 * The last one, which gives a block of video memory back, only leaves out what would crash the game. */
#include "eyes.h"

#include <stdio.h>
#include <string.h>

#include "game.h"
#include "hook.h"
#include "lauxlib.h"
#include "version.h"

typedef struct { float x, y, z; } Vec;
static Arena *A;
static Block *V;
enum { PROJECTION, GUI_DRAW, GUI_MATRIX, MIRROR, SCENE, GIVE_BACK, INPUT, DARK, FIRE, MUZZLE, N_TAKEN };
static HookSlot *taken[N_TAKEN];
static volatile bool on;

static uint32_t u32(const void *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t u64(const void *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static float f32(const void *p) { float v; memcpy(&v, p, 4); return v; }
static void set32(void *p, uint32_t v) { memcpy(p, &v, 4); }

/* ---- cameras */
static struct { uint64_t camera; float x, y, dx, dy; } eye[2];
static int eye_of(uint64_t camera) { /* 0 left, 1 right, -1 not one of ours */
    return !on ? -1 : camera == eye[0].camera ? 0 : camera == eye[1].camera ? 1 : -1;
}
static void see_as(float *m, const void *camera, float side) { /* row vectors, looking along -z */
    const int i = eye_of((uintptr_t)camera);
    if (i < 0)
        return;
    m[0] = eye[i].x;
    m[5] = eye[i].y;
    m[8] = eye[i].dx * side;
    m[9] = eye[i].dy;
}
static float *projection(float *m, const void *camera) {
    m = ((float *(*)(float *, const void *))(uintptr_t)taken[PROJECTION]->tramp)(m, camera);
    see_as(m, camera, 1);
    return m;
}
static uint64_t mirror(const void *self, const void *camera, float *out) { /* out: its view, turned left to right, and its projection */
    const uint64_t r = ((uint64_t(*)(const void *, const void *, float *))(uintptr_t)taken[MIRROR]->tramp)(self, camera, out);
    see_as(out + 16, camera, -1);
    return r;
}
/* For the game, the centre of a projection is only the small shift that it gives to each frame, so it goes without it
 * for whatever has to do with more than one: for where things were in the frame before, and in the copies of the
 * matrices with which it blends a frame with the ones before, draws the interfaces and some of what is transparent.
 * For an eye it is a third of what it sees. */
static struct { uint32_t w, h, half, times; } drawn[2];
/* Without the program that makes the picture big again, the game leaves that step out and says nothing. */
static volatile int programs = -1; /* not known yet; then 1 if there is the sharp one and 2 if there is the plain one */
static const uint8_t *at(const void *p) { return (const uint8_t *)(uintptr_t)u64(p); }
static uint64_t program(const uint8_t *end, uint32_t name) {
    const uint8_t *n = at(end + NODE_FIRST), *found = end;
    for (int k = 0; k < 64 && !n[NODE_NONE]; k++) {
        const bool more = u32(n + NODE_NAME) < name;
        if (!more)
            found = n;
        n = at(n + (more ? NODE_MORE : NODE_LESS));
    }
    return found != end && u32(found + NODE_NAME) == name ? u64(found + NODE_PROGRAM) : 0;
}
uint64_t scene_program(const uint8_t *layer, uint32_t name) {
    const uint8_t *const file = at(layer + SCENE_PROGRAMS);
    return file && file[FILE_READY] ? program(at(file + FILE_PROGRAMS), name) : 0;
}
static void scene(uint8_t *layer) {
    void (*const real)(uint8_t *) = (void (*)(uint8_t *))(uintptr_t)taken[SCENE]->tramp;
    static const uint32_t centred[] = SCENE_CENTRED;
    const int i = eye_of(u64(layer + SCENE_CAMERA));
    if (i < 0) {
        real(layer);
        return;
    }
    const bool mirrored = u64(layer + SCENE_MIRROR) != 0, half = layer[SCENE_HALF];
    const float dx = mirrored ? -eye[i].dx : eye[i].dx, dy = eye[i].dy;
    float kept[16], was[16];
    if (!half) { /* the view of the frame before, leaning: with a projection without centre it gives the same */
        memcpy(kept, layer + SCENE_NOW + INFO_VIEW, 64);
        for (int r = 0; r < 16; r += 4) {
            was[r] = kept[r] + kept[r + 2] * dx / eye[i].x;
            was[r + 1] = kept[r + 1] + kept[r + 2] * dy / eye[i].y;
            was[r + 2] = kept[r + 2];
            was[r + 3] = kept[r + 3];
        }
        memcpy(layer + SCENE_NOW + INFO_VIEW, was, 64);
    }
    real(layer);
    if (!half && !memcmp(layer + SCENE_NOW + INFO_VIEW, was, 64)) { /* it did nothing: the layer is not in use */
        memcpy(layer + SCENE_NOW + INFO_VIEW, kept, 64);
        return;
    }
    for (size_t k = 0; k < sizeof centred / sizeof *centred; k++) {
        uint8_t *const info = layer + centred[k];
        float v[16], p[16], both[16];
        memcpy(v, info + INFO_VIEW, 64);
        memcpy(p, info + INFO_PROJECTION, 64);
        p[8] = dx;
        p[9] = dy;
        for (int r = 0; r < 16; r += 4)
            for (int c = 0; c < 4; c++)
                both[r + c] = v[r] * p[c] + v[r + 1] * p[4 + c] + v[r + 2] * p[8 + c] + v[r + 3] * p[12 + c];
        memcpy(info + INFO_PROJECTION, p, 64);
        memcpy(info, both, 64);
    }
    if (!mirrored) {
        const uint8_t *const e = layer + SCENE_EDGES;
        drawn[i].w = (uint32_t)(f32(e + 8) - f32(e));
        drawn[i].h = (uint32_t)(f32(e + 12) - f32(e + 4));
        drawn[i].half = half;
        drawn[i].times++;
        const uint8_t *const file = at(layer + SCENE_PROGRAMS);
        if (file && file[FILE_READY])
            programs = (scene_program(layer, PROGRAM_SHARP) != 0) | (scene_program(layer, PROGRAM_PLAIN) != 0) << 1;
    }
}

/* ---- video memory: with the pictures changing size, the game can give the same block back twice. The second time it is not in
 * the heap's table, and the game goes on with a block that does not exist. */
enum { N_CALLERS = 10 };
static struct { uint32_t times; uint64_t block, from[N_CALLERS]; } twice;
static bool in_table(const uint8_t *heap, uint64_t block) {
    const uint8_t *const keys = at(heap + HEAP_TABLE) + TABLE_KEYS;
    uint32_t h = HASH_START;
    for (int i = 0; i < 56; i += 8)
        h = (h ^ (uint8_t)(block >> i)) * HASH_TIMES;
    h = (h & (TABLE_PLACES - 1)) ^ (uint32_t)(block >> 56);
    for (uint32_t n = 0; n < TABLE_PLACES; n++, h = (h + 1) & (TABLE_PLACES - 1))
        if (u64(keys + 8ull * h) == block)
            return true;
    return false;
}
static void give_back(uint8_t *heap, uint64_t block) {
    if (in_table(heap, block)) {
        ((void (*)(uint8_t *, uint64_t))(uintptr_t)taken[GIVE_BACK]->tramp)(heap, block);
        return;
    }
    const uint64_t *frame = __builtin_frame_address(0); /* the game keeps these: the caller's one, and where it goes on */
    uint64_t from[N_CALLERS] = {0};
    for (int i = 0; i < N_CALLERS && frame; i++) {
        const uint64_t next = frame[0];
        from[i] = frame[1];
        if (next <= (uintptr_t)frame || next - (uintptr_t)frame > 0x10000 || next & 7)
            break;
        frame = (const uint64_t *)(uintptr_t)next;
    }
    twice.block = block;
    memcpy(twice.from, from, sizeof from);
    __atomic_fetch_add(&twice.times, 1, __ATOMIC_RELEASE);
}

/* ---- the controller */
enum { QUIET = 120 }; /* readings: if the scripts stop with the menu open, the game gets its controller back */
static volatile int quiet;
static void input(void *context, const uint8_t *unit) {
    static const uint32_t buttons[] = {PAD_HELD, PAD_PRESSED, PAD_RELEASED, PAD_REPEATED};
    const int left = quiet;
    uint8_t *const pad = left > 0 ? (uint8_t *)(uintptr_t)u64(unit + UNIT_PAD) : NULL;
    if (left > 0)
        quiet = left - 1;
    if (pad) { /* the engine writes it again in the next frame */
        for (size_t i = 0; i < sizeof buttons / sizeof *buttons; i++)
            set32(pad + buttons[i], 0);
        memset(pad + PAD_STICKS, 0, PAD_END - PAD_STICKS);
    }
    ((void (*)(void *, const uint8_t *))(uintptr_t)taken[INPUT]->tramp)(context, unit);
}

/* ---- the flashlight: the game takes it out where it is dark, and puts it away where it is not */
#define FORGET_US 500000u /* the scripts say what the player wants in every frame: without them, the game decides again */
static struct { volatile uint64_t who, at; volatile int want, own; } lamp = {.want = -1, .own = -1}; /* own: what the game says of that character */
static uint64_t dark(void *context, const void *who) {
    const uint64_t r = ((uint64_t(*)(void *, const void *))(uintptr_t)taken[DARK]->tramp)(context, who);
    if ((uintptr_t)who != lamp.who)
        return r;
    const int want = lamp.want;
    lamp.own = r & 1;
    return want < 0 || V->f.sceKernelGetProcessTime() - lamp.at > FORGET_US ? r : (uint64_t)want;
}

/* ---- the gun. The game takes a shot long before it puts the gun in the hand of that frame, and until then the gun can be where the
 * character has it, not where the player does: the shot leaves from where the gun was last seen. */
static struct Aim { uint64_t gun, at; float m[16]; } aims[2]; /* the scripts write one while the game can be reading the other */
static volatile uint32_t n_aims;                              /* how many times they have: the last one is n_aims & 1 */
static struct { volatile uint32_t times; uint32_t kind, ours; float was[16], is[16]; } fired; /* the last shot: as the game had it, and as it went */
static bool by_the_hand(float *m, const uint8_t *gun) {
    const struct Aim *const a = &aims[__atomic_load_n(&n_aims, __ATOMIC_ACQUIRE) & 1];
    if ((uintptr_t)gun != a->gun || V->f.sceKernelGetProcessTime() - a->at > FORGET_US)
        return false;
    memcpy(m, a->m, 64);
    return true;
}
static bool for_the_bullet(uint64_t from) { /* it is the first thing that a shot asks */
    static volatile uint64_t first = UINT64_MAX;
    if (from - (A->base + A->its.fire_from) >= A->its.fire_room || from > first)
        return false;
    first = from;
    return true;
}
static float *fire(float *m, void *context, const uint8_t *gun, uint32_t kind) {
    const bool told = for_the_bullet((uintptr_t)__builtin_return_address(0));
    m = ((float *(*)(float *, void *, const uint8_t *, uint32_t))(uintptr_t)taken[FIRE]->tramp)(m, context, gun, kind);
    if (told)
        memcpy(fired.was, m, 64);
    const bool ours = by_the_hand(m, gun);
    if (told) {
        memcpy(fired.is, m, 64);
        fired.kind = kind;
        fired.ours = ours;
        __atomic_fetch_add(&fired.times, 1, __ATOMIC_RELEASE);
    }
    return m;
}
static float *muzzle(float *m, void *context, const uint8_t *gun) {
    m = ((float *(*)(float *, void *, const uint8_t *))(uintptr_t)taken[MUZZLE]->tramp)(m, context, gun);
    by_the_hand(m, gun);
    return m;
}

/* ---- interfaces */
enum { GUI_LEAVE, GUI_HIDE, GUI_PANEL, GUI_THING, GUI_AIM, GUI_MENU, GUI_GAZE, N_HOW }; /* from the third one on they are on a panel: in front of the player, over what the game's camera sees, where the gun points, the menu's, and where the player looks */
enum { N_GUIS = 512, N_NEW = 64 };
static struct Gui { uint64_t gui, object, view; uint32_t how; float far, size, scale; Vec point; } guis[N_GUIS]; /* changed by scripts, before the drawing. scale: around that point of the world */
static volatile uint64_t news[N_NEW]; /* the ones nobody has classified */
static volatile uint32_t n_news, n_told;
static struct Panel { Vec at, right, up, front; float half_w, half_h; } panels[N_HOW - GUI_PANEL]; /* half_*: tangents */

static struct Gui *slot_of(uint64_t gui, bool empty) {
    uint32_t k = (uint32_t)((gui >> 4) * 0x9E3779B97F4A7C15ull >> 55);
    for (int i = 0; i < N_GUIS; i++, k = (k + 1) % N_GUIS)
        if (guis[k].gui == gui || !guis[k].gui)
            return guis[k].gui || empty ? &guis[k] : NULL;
    return NULL;
}
static const struct Gui *known(const uint8_t *gui) {
    const struct Gui *g = slot_of((uintptr_t)gui, false);
    return g && g->object == u64(gui + GUI_OBJECT) && g->view == u64(gui + GUI_VIEW) ? g : NULL;
}
static void draw_gui(uint8_t *gui, void *list) {
    void (*const real)(uint8_t *, void *) = (void (*)(uint8_t *, void *))(uintptr_t)taken[GUI_DRAW]->tramp;
    uint8_t *view = on ? (uint8_t *)(uintptr_t)u64(gui + GUI_VIEW) : NULL;
    if (!view || u64(gui + GUI_TARGET)) { /* the ones drawn on a texture are part of the scene */
        real(gui, list);
        return;
    }
    const uint32_t outputs = u32(gui + GUI_OUTPUTS);
    if (u32(view + VIEW_TYPE)) { /* already in the world: for both eyes */
        set32(gui + GUI_OUTPUTS, 31);
        real(gui, list);
        set32(gui + GUI_OUTPUTS, outputs);
        return;
    }
    const struct Gui *g = known(gui);
    if (!g) {
        const uint32_t i = __atomic_fetch_add(&n_news, 1, __ATOMIC_RELAXED);
        news[i % N_NEW] = (uintptr_t)gui;
        return;
    }
    if (g->how == GUI_HIDE)
        return;
    if (g->how == GUI_LEAVE) {
        real(gui, list);
        return;
    }
    const uint8_t overlay = view[VIEW_OVERLAY], depth = view[VIEW_DEPTH_TEST], tone = view[VIEW_DETONEMAP];
    set32(gui + GUI_OUTPUTS, 31);
    set32(view + VIEW_TYPE, 1);
    view[VIEW_OVERLAY] = 1; /* over everything, with its own colours */
    view[VIEW_DEPTH_TEST] = 0;
    view[VIEW_DETONEMAP] = 1;
    real(gui, list);
    view[VIEW_OVERLAY] = overlay;
    view[VIEW_DEPTH_TEST] = depth;
    view[VIEW_DETONEMAP] = tone;
    set32(view + VIEW_TYPE, 0);
    set32(gui + GUI_OUTPUTS, outputs);
}
static float *gui_matrix(float *m, const uint8_t *gui) {
    m = ((float *(*)(float *, const uint8_t *))(uintptr_t)taken[GUI_MATRIX]->tramp)(m, gui);
    const uint8_t *view = on ? (const uint8_t *)(uintptr_t)u64(gui + GUI_VIEW) : NULL;
    if (!view || u32(view + VIEW_TYPE) != 1)
        return m;
    const struct Gui *g = known(gui);
    const float w = f32(view + VIEW_SIZE), h = f32(view + VIEW_SIZE + 4);
    if (!g || g->how < GUI_PANEL || !(w > 0) || !(h > 0))
        return m;
    /* pixel (0, 0) is the top left corner; the panel covers the same angles at any distance */
    const struct Panel *const panel = &panels[g->how - GUI_PANEL];
    const float reach = g->far * g->size, half_w = panel->half_w * reach, half_h = panel->half_h * reach, sx = 2 * half_w / w, sy = 2 * half_h / h, scale = g->scale;
    const float *const at = &panel->at.x, *const r = &panel->right.x, *const u = &panel->up.x, *const f = &panel->front.x, *const p = &g->point.x;
    for (int k = 0; k < 3; k++) {
        m[k] = r[k] * sx * scale;
        m[4 + k] = -u[k] * sy * scale;
        m[8 + k] = f[k] * sx * scale;
        m[12 + k] = p[k] + (at[k] + f[k] * g->far - r[k] * half_w + u[k] * half_h - p[k]) * scale;
    }
    m[3] = m[7] = m[11] = 0;
    m[15] = 1;
    return m;
}
void eyes_done(void) { on = false; }

/* ---- for the scripts */
static const float *vec(lua_State *L, int i) {
    const float *v = recore_to_vec(L, i);
    if (!v)
        luaL_argerror(L, i, "a vector or a quaternion");
    return v;
}
static int l_attach(lua_State *L) { /* takes the functions over; true once all of them are, and whether the one of the scenes is */
    const Where *const w = &A->its;
    const uint64_t at[N_TAKEN] = {[PROJECTION] = w->projection, [GUI_DRAW] = w->gui_draw, [GUI_MATRIX] = w->gui_matrix, [MIRROR] = w->mirror, [SCENE] = w->scene, [GIVE_BACK] = w->give_back, [INPUT] = w->input, [DARK] = w->dark, [FIRE] = w->fire, [MUZZLE] = w->muzzle};
    void *const mine[N_TAKEN] = {[PROJECTION] = (void *)projection, [GUI_DRAW] = (void *)draw_gui, [GUI_MATRIX] = (void *)gui_matrix, [MIRROR] = (void *)mirror, [SCENE] = (void *)scene, [GIVE_BACK] = (void *)give_back, [INPUT] = (void *)input, [DARK] = (void *)dark, [FIRE] = (void *)fire, [MUZZLE] = (void *)muzzle};
    bool ok = true;
    for (int i = 0; i < N_TAKEN; i++) {
        if (!taken[i] && at[i])
            taken[i] = hooks_own(at[i], mine[i]);
        const uint32_t state = taken[i] ? taken[i]->state : H_REJECTED;
        if (state == H_REJECTED && i >= MIRROR) /* it can go without these */
            continue;
        ok = ok && state == H_ACTIVE;
        if (state == H_REJECTED)
            return luaL_error(L, "a function of the game could not be taken over");
    }
    lua_pushboolean(L, ok);
    lua_pushboolean(L, taken[SCENE] && taken[SCENE]->state == H_ACTIVE);
    return 2;
}
/* inside, centre, on, change, the time, how often it wants a picture and what the GPU needs for one, in microseconds, and which of the
 * Sense controllers are connected: 1 left, 2 right */
static int l_asks(lua_State *L) {
    const Link *k = &V->link;
    lua_pushboolean(L, (int)k->inside);
    lua_pushinteger(L, k->centre);
    lua_pushboolean(L, k->on && k->poses);
    lua_pushinteger(L, k->change);
    lua_pushinteger(L, (lua_Integer)V->f.sceKernelGetProcessTime());
    lua_pushinteger(L, k->every ? k->every : 11111);
    lua_pushinteger(L, k->gpu);
    lua_pushinteger(L, k->hands);
    return 8;
}
static int l_lamp(lua_State *L) { /* lamp(address of who has it, whether the player wants it on, nil if the game decides) -> what the game would do, nil if it has not said */
    const uint64_t who = (uint64_t)luaL_checkinteger(L, 1);
    if (who != lamp.who) {
        lamp.want = lamp.own = -1;
        lamp.who = who;
    }
    lamp.at = V->f.sceKernelGetProcessTime();
    lamp.want = lua_isnoneornil(L, 2) ? -1 : lua_toboolean(L, 2);
    if (lamp.own < 0)
        return 0;
    lua_pushboolean(L, lamp.own);
    return 1;
}
/* pad(quiet) -> how many times both sticks were tapped, the buttons, the left stick to the right and up, what the menu kept another
 * time, how many times the player asked for the flashlight, and the right stick to the right. quiet: the game does not hear the controller. From the first call on, that tap is for the scripts */
static int l_pad(lua_State *L) {
    static uint32_t alive, still; /* what reads it runs on its own thread: if that one stops, nobody would see a button let go */
    Link *k = &V->link;
    const uint32_t s = k->pad[1], moves = V->alive;
    still = moves == alive ? still + 1 : 0;
    alive = moves;
    quiet = lua_toboolean(L, 1) && still < QUIET ? QUIET : 0;
    k->listen = 1;
    lua_pushinteger(L, k->taps);
    lua_pushinteger(L, k->pad[0]);
    lua_pushnumber(L, s ? ((int)(s & 255) - 128) / 127.0 : 0);
    lua_pushnumber(L, s ? (128 - (int)(s >> 8 & 255)) / 127.0 : 0);
    lua_pushinteger(L, (lua_Integer)k->kept);
    lua_pushinteger(L, k->lamp);
    lua_pushnumber(L, s ? ((int)(s >> 16 & 255) - 128) / 127.0 : 0);
    return 7;
}
static int l_inside(lua_State *L) { /* inside(false): on the big screen */
    V->link.inside = lua_toboolean(L, 1) ? 1 : 0;
    return 0;
}
static int l_recentre(lua_State *L) {
    (void)L;
    V->link.recentre++;
    return 0;
}
static int l_slow(lua_State *L) { /* slow(true): the game cannot make a picture for each refresh */
    V->link.slow = lua_toboolean(L, 1) ? 1 : 0;
    return 0;
}
static int l_twice(lua_State *L) { /* how many blocks of video memory were given back twice, and who did it the last time */
    char s[N_CALLERS * 20 + 40];
    const uint32_t n = __atomic_load_n(&twice.times, __ATOMIC_ACQUIRE);
    lua_pushinteger(L, n);
    if (!n)
        return 1;
    size_t k = (size_t)snprintf(s, sizeof s, "0x%llx, from", (unsigned long long)twice.block);
    for (int i = 0; i < N_CALLERS && twice.from[i]; i++)
        k += (size_t)snprintf(s + k, sizeof s - k, " %llx", (unsigned long long)(twice.from[i] - A->base));
    lua_pushstring(L, s);
    return 2;
}
/* of each eye: width and height in pixels, only half of its columns, how many frames. Then the programs that make it big again:
 * whether there is a sharp one and a plain one, and whether the game would use the sharp one by itself. Nil until it is known */
static int l_drawn(lua_State *L) {
    for (int i = 0; i < 2; i++) {
        lua_pushinteger(L, drawn[i].w);
        lua_pushinteger(L, drawn[i].h);
        lua_pushboolean(L, (int)drawn[i].half);
        lua_pushinteger(L, drawn[i].times);
    }
    const int have = programs;
    if (have < 0)
        return 8;
    lua_pushboolean(L, have & 1);
    lua_pushboolean(L, have >> 1);
    const uint8_t *const renderer = at((const uint8_t *)(uintptr_t)(A->base + A->its.renderer));
    lua_pushboolean(L, renderer && renderer[RENDERER_SHARP]);
    return 11;
}
static int l_lens(lua_State *L) { /* outer, inner, top, bottom, distance between the eyes */
    const Link *k = &V->link;
    for (int i = 0; i < 4; i++)
        lua_pushnumber(L, k->fov[i]);
    lua_pushnumber(L, k->gap);
    return 5;
}
static int l_pose(lua_State *L) { /* place and turn of the head, the left hand and the right one, all of the same moment. A hand that is not seen has neither */
    const Link *k = &V->link;
    float v[7];
    Place hand[2];
    for (int t = 0; t < 1000; t++) {
        const uint32_t a = __atomic_load_n(&k->lock, __ATOMIC_ACQUIRE);
        if (a & 1) {
            __builtin_ia32_pause();
            continue;
        }
        memcpy(v, (const void *)k->pos, 12);
        memcpy(v + 3, (const void *)k->turn, 16);
        memcpy(hand, (const void *)k->hand, sizeof hand);
        const uint32_t seen = k->seen;
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        if (k->lock != a)
            continue;
        recore_push_vec(L, 3, v);
        recore_push_vec(L, 5, v + 3);
        for (int i = 0; i < 2; i++) {
            if (seen >> i & 1) {
                recore_push_vec(L, 3, hand[i].pos);
                recore_push_vec(L, 5, hand[i].turn);
            } else {
                lua_pushnil(L);
                lua_pushnil(L);
            }
        }
        return 6;
    }
    return 0;
}
static int l_doing(lua_State *L) { /* doing(DO_*, sine and cosine of how much the head is turned to the left): in every frame. The last two, only if the player walks to where they look */
    Link *k = &V->link;
    const bool walk = !lua_isnoneornil(L, 2);
    if (walk) {
        k->walk[0] = (float)luaL_checknumber(L, 2);
        k->walk[1] = (float)luaL_checknumber(L, 3);
    }
    k->doing = (uint32_t)luaL_checkinteger(L, 1) | (walk ? DO_WALK : 0);
    k->did = V->f.sceKernelGetProcessTime();
    return 0;
}
static int l_shake(lua_State *L) { /* shake(1 left or 2 right, strength up to 255, milliseconds) */
    static uint32_t times;
    const lua_Integer i = luaL_checkinteger(L, 1) - 1, strength = luaL_checkinteger(L, 2), ms = luaL_checkinteger(L, 3);
    luaL_argcheck(L, i == LEFT || i == RIGHT, 1, "not a hand");
    V->link.shake[i] = ++times << 24 | (uint32_t)(ms & 0xffff) << 8 | (uint32_t)(strength & 255);
    return 0;
}
/* shot(how it is shown, head's place, head's turn, outer, inner, top, bottom): the frame about to be built */
static int l_shot(lua_State *L) {
    const uint32_t n = u32((const void *)(uintptr_t)(V->output + O_NEXT));
    Shot *s = &V->link.shot[n % N_SHOTS];
    const uint32_t show = (uint32_t)luaL_checkinteger(L, 1);
    __atomic_store_n(&s->frame, 0, __ATOMIC_SEQ_CST);
    s->show = show;
    s->built = V->f.sceKernelGetProcessTime();
    if (show == SHOW_INSIDE) {
        memcpy(s->pos, vec(L, 2), 12);
        memcpy(s->turn, vec(L, 3), 16);
        for (int i = 0; i < 4; i++)
            s->edges[0][i] = s->edges[1][i < 2 ? 1 - i : i] = (float)luaL_checknumber(L, 4 + i);
    }
    __atomic_store_n(&s->frame, n, __ATOMIC_RELEASE);
    lua_pushinteger(L, n);
    return 1;
}
/* eyes(left camera, right camera, outer, inner, top, bottom): until the frame is built */
static int l_eyes(lua_State *L) {
    const float o = (float)luaL_checknumber(L, 3), i = (float)luaL_checknumber(L, 4), t = (float)luaL_checknumber(L, 5), b = (float)luaL_checknumber(L, 6);
    for (int k = 0; k < 2; k++) {
        const float l = k ? i : o, r = k ? o : i;
        eye[k].camera = recore_to_addr(L, k + 1);
        eye[k].x = 2 / (l + r);
        eye[k].y = 2 / (t + b);
        eye[k].dx = (r - l) / (l + r);
        eye[k].dy = (t - b) / (t + b);
    }
    on = true;
    gaze_frame(eye[0].camera, eye[1].camera, o, i, t, b);
    return 0;
}
static Vec turned(const float *q, Vec v) {
    const Vec t = {2 * (q[1] * v.z - q[2] * v.y), 2 * (q[2] * v.x - q[0] * v.z), 2 * (q[0] * v.y - q[1] * v.x)};
    return (Vec){v.x + q[3] * t.x + q[1] * t.z - q[2] * t.y, v.y + q[3] * t.y + q[2] * t.x - q[0] * t.z, v.z + q[3] * t.z + q[0] * t.y - q[1] * t.x};
}
static int l_muzzle(lua_State *L) { /* muzzle(address of the gun, place, turn) of where its shots come out, which go along its third axis, in every frame. Without them, as the game says */
    const uint32_t n = n_aims + 1;
    struct Aim *const a = &aims[n & 1];
    if (lua_isnoneornil(L, 1)) {
        a->gun = 0;
    } else {
        const float *p = vec(L, 2), *q = vec(L, 3);
        const Vec axes[] = {turned(q, (Vec){1, 0, 0}), turned(q, (Vec){0, 1, 0}), turned(q, (Vec){0, 0, 1})};
        for (int i = 0; i < 3; i++) {
            memcpy(a->m + 4 * i, &axes[i], 12);
            a->m[4 * i + 3] = 0;
        }
        memcpy(a->m + 12, p, 12);
        a->m[15] = 1;
        a->at = V->f.sceKernelGetProcessTime();
        a->gun = (uint64_t)luaL_checkinteger(L, 1);
    }
    __atomic_store_n(&n_aims, n, __ATOMIC_RELEASE);
    return 0;
}
/* shots() -> how many, and of the last one: its kind, whether it went by the hand, its place and its front as the game had them, and as they were */
static int l_shots(lua_State *L) {
    lua_pushinteger(L, __atomic_load_n(&fired.times, __ATOMIC_ACQUIRE));
    lua_pushinteger(L, fired.kind);
    lua_pushboolean(L, (int)fired.ours);
    recore_push_vec(L, 3, fired.was + 12);
    recore_push_vec(L, 3, fired.was + 8);
    recore_push_vec(L, 3, fired.is + 12);
    recore_push_vec(L, 3, fired.is + 8);
    return 7;
}
/* panel(which, place, turn, half width, half height): from where it is seen, and the tangents of all that it covers */
static int l_panel(lua_State *L) {
    const lua_Integer which = luaL_checkinteger(L, 1) - GUI_PANEL;
    const float *p = vec(L, 2), *q = vec(L, 3);
    luaL_argcheck(L, which >= 0 && which < N_HOW - GUI_PANEL, 1, "not a panel");
    panels[which] = (struct Panel){{p[0], p[1], p[2]}, turned(q, (Vec){1, 0, 0}), turned(q, (Vec){0, 1, 0}), turned(q, (Vec){0, 0, -1}), (float)luaL_checknumber(L, 4), (float)luaL_checknumber(L, 5)};
    return 0;
}
static int l_new_gui(lua_State *L) { /* the address of the next via.gui.GUI to classify */
    const uint32_t n = n_news;
    if (n - n_told > N_NEW)
        n_told = n - N_NEW;
    while (n_told != n) {
        const uint64_t g = news[n_told++ % N_NEW];
        if (g && !known((const uint8_t *)(uintptr_t)g)) {
            lua_pushinteger(L, (lua_Integer)g);
            return 1;
        }
    }
    return 0;
}
static int l_gui(lua_State *L) { /* gui(address, how, distance, size: 1 covers all that the game's camera sees) */
    const uint64_t a = (uint64_t)luaL_checkinteger(L, 1);
    struct Gui *g = slot_of(a, true);
    if (g) {
        g->object = u64((const void *)(uintptr_t)(a + GUI_OBJECT));
        g->view = u64((const void *)(uintptr_t)(a + GUI_VIEW));
        g->how = (uint32_t)luaL_checkinteger(L, 2);
        g->far = (float)luaL_optnumber(L, 3, 1);
        g->size = (float)luaL_optnumber(L, 4, 1);
        g->scale = 1;
        g->point = (Vec){0, 0, 0};
        g->gui = a;
    }
    lua_pushboolean(L, g != NULL);
    return 1;
}
static int l_far(lua_State *L) { /* far(address, distance, scale, around which point of the world): of one that is already known */
    struct Gui *g = slot_of((uint64_t)luaL_checkinteger(L, 1), false);
    if (g) {
        const float *p = lua_isnoneornil(L, 3) ? NULL : vec(L, 4);
        g->far = (float)luaL_checknumber(L, 2);
        g->scale = p ? (float)luaL_checknumber(L, 3) : 1;
        if (p)
            g->point = (Vec){p[0], p[1], p[2]};
    }
    return 0;
}
static int l_forget(lua_State *L) { /* the interfaces of another scene can reuse the addresses */
    (void)L;
    memset(guis, 0, sizeof guis);
    n_told = n_news;
    return 0;
}
static int l_frames(lua_State *L) { /* being built, finished */
    const uint8_t *o = (const uint8_t *)(uintptr_t)V->output;
    lua_pushinteger(L, u32(o + O_NEXT));
    lua_pushinteger(L, u32((const void *)(uintptr_t)u64(o + O_DONE)));
    return 2;
}
/* In a build of the game that was not analysed, its own functions are found by their names. */
static uint64_t named(const Tdb *t, const char *type, const char *method) {
    const uint32_t ty = tdb_find_type(t, type), m = ty ? tdb_find_method(t, ty, method) : 0;
    const uint64_t fn = m ? (uintptr_t)tdb_method_function(t, m) : 0;
    return fn > A->base ? fn - A->base : 0;
}
static void find_named(const Tdb *t) {
    static const char unit[] = "app.ropeway.InputUnit", gun[] = "app.ropeway.implement.Gun";
    Where *const w = &A->its;
    if (!w->input) {
        const uint32_t ty = tdb_find_type(t, unit), f = ty ? tdb_find_field(t, ty, "<Device>k__BackingField") : 0;
        w->input = f && tdb_field_offset(t, f) == UNIT_DEVICE ? named(t, unit, "update()") : 0;
    }
    if (!w->dark)
        w->dark = named(t, "app.ropeway.survivor.SurvivorCondition", "get_InLightArea()");
    if (!w->fire)
        w->fire = named(t, gun, "getFireMatrix(app.ropeway.weapon.shell.ShellDefine.FireBulletType)");
    if (!w->muzzle)
        w->muzzle = named(t, gun, "get_MuzzleJointWorldMatrix()");
    if (!w->fire_from) {
        w->fire_from = named(t, gun, "executeFire(System.Int32)");
        w->fire_room = w->fire_from ? FIRE_ROOM : 0;
    }
}
void eyes_open(Arena *a, const Tdb *t, lua_State *L) {
    static const luaL_Reg f[] = {{"attach", l_attach}, {"asks", l_asks}, {"lens", l_lens}, {"pose", l_pose}, {"shot", l_shot}, {"eyes", l_eyes}, {"panel", l_panel},
                                 {"new_gui", l_new_gui}, {"gui", l_gui}, {"far", l_far}, {"forget", l_forget}, {"frames", l_frames}, {"drawn", l_drawn}, {"slow", l_slow}, {"twice", l_twice}, {"pad", l_pad}, {"recentre", l_recentre}, {"inside", l_inside}, {"doing", l_doing}, {"shake", l_shake}, {"lamp", l_lamp}, {"muzzle", l_muzzle}, {"shots", l_shots}, {NULL, NULL}};
    static const struct { const char *name; int v; } names[] = {{"SCREEN", SHOW_SCREEN}, {"INSIDE", SHOW_INSIDE}, {"NOTHING", SHOW_NOTHING}, {"LEAVE", GUI_LEAVE}, {"HIDE", GUI_HIDE}, {"PANEL", GUI_PANEL}, {"THING", GUI_THING}, {"AIM", GUI_AIM}, {"MENU", GUI_MENU}, {"GAZE", GUI_GAZE},
        {"DO_PLAY", DO_PLAY}, {"DO_HANDS", DO_HANDS}, {"DO_HOLD", DO_HOLD}, {"DO_GUN", DO_GUN}, {"DO_AIM", DO_AIM}, {"DO_READY", DO_READY}, {"DO_SHUT", DO_SHUT}, {"DO_SNAP", DO_SNAP}, {"DO_LOAD", DO_LOAD}, {"DO_HOLSTER", DO_HOLSTER}};
    A = a;
    V = (Block *)(void *)((uint8_t *)A + A_VR);
    find_named(t);
    luaL_newlib(L, f);
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        lua_pushinteger(L, names[i].v);
        lua_setfield(L, -2, names[i].name);
    }
    lua_pushboolean(L, V->link.spanish != 0);
    lua_setfield(L, -2, "SPANISH");
    lua_pushstring(L, VERSION_AND_BUILD);
    lua_setfield(L, -2, "VERSION");
    lua_setglobal(L, "vr");
    bones_open(L);
    glass_open(L, A);
    gaze_open(L, A);
}
