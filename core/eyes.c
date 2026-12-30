// SPDX-License-Identifier: GPL-3.0-or-later
/* Four functions of the game are taken over, and do nothing new until a script asks for it:
 *   the projection of a camera      each eye sees more towards its own side, which a camera cannot do
 *   the reflection in a mirror      the same, for what the camera sees in it
 *   the drawing of an interface     what goes on the screen (bullets, icons, texts) is placed in the world
 *   the place of an interface       where: on a panel that covers what the game's own camera sees
 * Between the start of BeginRendering and the end of EndRendering only: outside of that the game finds
 * everything as it left it. The ones of the interfaces are called from several threads. */
#include "eyes.h"

#include <string.h>

#include "game.h"
#include "hook.h"
#include "lauxlib.h"

typedef struct { float x, y, z; } Vec;
static Arena *A;
static Block *V;
enum { PROJECTION, GUI_DRAW, GUI_MATRIX, MIRROR, N_TAKEN };
static HookSlot *taken[N_TAKEN];
static volatile bool on;

static uint32_t u32(const void *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t u64(const void *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static float f32(const void *p) { float v; memcpy(&v, p, 4); return v; }
static void set32(void *p, uint32_t v) { memcpy(p, &v, 4); }

/* ---- cameras */
static struct { uint64_t camera; float x, y, dx, dy; } eye[2];
static void see_as(float *m, const void *camera, float side) { /* row vectors, looking along -z */
    if (on)
        for (int i = 0; i < 2; i++)
            if ((uintptr_t)camera == eye[i].camera) {
                m[0] = eye[i].x;
                m[5] = eye[i].y;
                m[8] = eye[i].dx * side;
                m[9] = eye[i].dy;
            }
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

/* ---- interfaces */
enum { GUI_LEAVE, GUI_HIDE, GUI_PANEL };
enum { N_GUIS = 512, N_NEW = 64 };
static struct Gui { uint64_t gui, object, view; uint32_t how; float far, size; } guis[N_GUIS]; /* changed by scripts, before the drawing */
static volatile uint64_t news[N_NEW]; /* the ones nobody has classified */
static volatile uint32_t n_news, n_told;
static struct { Vec at, right, up, front; float half_w, half_h; } panel; /* half_*: tangents */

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
    if (!g || g->how != GUI_PANEL || !(w > 0) || !(h > 0))
        return m;
    /* pixel (0, 0) is the top left corner; the panel covers the same angles at any distance */
    const float reach = g->far * g->size, half_w = panel.half_w * reach, half_h = panel.half_h * reach, sx = 2 * half_w / w, sy = 2 * half_h / h;
    const float *const at = &panel.at.x, *const r = &panel.right.x, *const u = &panel.up.x, *const f = &panel.front.x;
    for (int k = 0; k < 3; k++) {
        m[k] = r[k] * sx;
        m[4 + k] = -u[k] * sy;
        m[8 + k] = f[k] * sx;
        m[12 + k] = at[k] + f[k] * g->far - r[k] * half_w + u[k] * half_h;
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
static int l_attach(lua_State *L) { /* takes the functions over; true once all of them are */
    static const uint64_t at[N_TAKEN] = {[PROJECTION] = F_PROJECTION_AT, [GUI_DRAW] = F_GUI_DRAW_AT, [GUI_MATRIX] = F_GUI_MATRIX_AT, [MIRROR] = F_MIRROR_AT};
    void *const mine[N_TAKEN] = {[PROJECTION] = (void *)projection, [GUI_DRAW] = (void *)draw_gui, [GUI_MATRIX] = (void *)gui_matrix, [MIRROR] = (void *)mirror};
    bool ok = true;
    for (int i = 0; i < N_TAKEN; i++) {
        if (!taken[i])
            taken[i] = hooks_own(at[i], mine[i]);
        const uint32_t state = taken[i] ? taken[i]->state : H_REJECTED;
        if (state == H_REJECTED && i == MIRROR) /* without it only the mirrors look wrong */
            continue;
        ok = ok && state == H_ACTIVE;
        if (state == H_REJECTED)
            return luaL_error(L, "a function of the game could not be taken over");
    }
    lua_pushboolean(L, ok);
    return 1;
}
static int l_asks(lua_State *L) { /* inside, centre, on */
    const Link *k = &V->link;
    lua_pushboolean(L, (int)k->inside);
    lua_pushinteger(L, k->centre);
    lua_pushboolean(L, k->on && k->poses);
    return 3;
}
static int l_lens(lua_State *L) { /* outer, inner, top, bottom, distance between the eyes */
    const Link *k = &V->link;
    for (int i = 0; i < 4; i++)
        lua_pushnumber(L, k->fov[i]);
    lua_pushnumber(L, k->gap);
    return 5;
}
static int l_pose(lua_State *L) {
    const Link *k = &V->link;
    float v[7];
    for (int t = 0; t < 1000; t++) {
        const uint32_t a = __atomic_load_n(&k->lock, __ATOMIC_ACQUIRE);
        if (a & 1) {
            __builtin_ia32_pause();
            continue;
        }
        memcpy(v, (const void *)k->pos, 12);
        memcpy(v + 3, (const void *)k->turn, 16);
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        if (k->lock != a)
            continue;
        recore_push_vec(L, 3, v);
        recore_push_vec(L, 5, v + 3);
        return 2;
    }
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
    return 0;
}
static Vec turned(const float *q, Vec v) {
    const Vec t = {2 * (q[1] * v.z - q[2] * v.y), 2 * (q[2] * v.x - q[0] * v.z), 2 * (q[0] * v.y - q[1] * v.x)};
    return (Vec){v.x + q[3] * t.x + q[1] * t.z - q[2] * t.y, v.y + q[3] * t.y + q[2] * t.x - q[0] * t.z, v.z + q[3] * t.z + q[0] * t.y - q[1] * t.x};
}
/* panel(place, turn, half width, half height): the game's camera and the tangents of what it sees */
static int l_panel(lua_State *L) {
    const float *p = vec(L, 1), *q = vec(L, 2);
    panel.at = (Vec){p[0], p[1], p[2]};
    panel.right = turned(q, (Vec){1, 0, 0});
    panel.up = turned(q, (Vec){0, 1, 0});
    panel.front = turned(q, (Vec){0, 0, -1});
    panel.half_w = (float)luaL_checknumber(L, 3);
    panel.half_h = (float)luaL_checknumber(L, 4);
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
        g->gui = a;
    }
    lua_pushboolean(L, g != NULL);
    return 1;
}
static int l_far(lua_State *L) { /* far(address, distance): of one that is already known */
    struct Gui *g = slot_of((uint64_t)luaL_checkinteger(L, 1), false);
    if (g)
        g->far = (float)luaL_checknumber(L, 2);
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
void eyes_open(Arena *a, lua_State *L) {
    static const luaL_Reg f[] = {{"attach", l_attach}, {"asks", l_asks}, {"lens", l_lens}, {"pose", l_pose}, {"shot", l_shot}, {"eyes", l_eyes}, {"panel", l_panel},
                                 {"new_gui", l_new_gui}, {"gui", l_gui}, {"far", l_far}, {"forget", l_forget}, {"frames", l_frames}, {NULL, NULL}};
    static const struct { const char *name; int v; } names[] = {{"SCREEN", SHOW_SCREEN}, {"INSIDE", SHOW_INSIDE}, {"NOTHING", SHOW_NOTHING}, {"LEAVE", GUI_LEAVE}, {"HIDE", GUI_HIDE}, {"PANEL", GUI_PANEL}};
    A = a;
    V = (Block *)(void *)((uint8_t *)A + A_VR);
    luaL_newlib(L, f);
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        lua_pushinteger(L, names[i].v);
        lua_setfield(L, -2, names[i].name);
    }
    lua_setglobal(L, "vr");
}
