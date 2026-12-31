// SPDX-License-Identifier: GPL-3.0-or-later
/* core/scene.lua, core/menu.lua, core/eyes.c and the script core on a PC, against a game written in Lua (tests/scene.lua).
 * Every name comes from a copy of the game's own type database, so a method that does not exist, or that is
 * called with the wrong arguments, fails here and not on the console. That copy is not in this repository:
 *   TDB=file make scene-test */
#include <sys/mman.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "eyes.h"
#include "game.h"
#include "hook.h"
#include "lauxlib.h"
#include "lualib.h"
#include "recore.h"
#include "shared.h"

static Tdb T;
static ReCore *core;
static lua_State *L0;
static Arena *A;
static Block *V;
static uint8_t output[0x600];
static uint32_t done;
static int problems;
static bool quiet = true;

static void on_log(void *c, const char *lv, const char *m) {
    (void)c;
    lua_getglobal(L0, "heard");
    if (lua_isfunction(L0, -1)) {
        lua_pushstring(L0, lv);
        lua_pushstring(L0, m);
        lua_call(L0, 2, 0);
    } else
        lua_pop(L0, 1);
    if (!quiet || strcmp(lv, "info"))
        printf("  [%s] %s\n", lv, m);
}

/* ---- objects: memory of their own, with a number that says what they are */
typedef struct { uint64_t vt; int32_t refs, pad; uint64_t f[94]; uint32_t type, magic; } Thing;
static Thing *thing(uint64_t a) {
    Thing *t = (Thing *)(uintptr_t)a;
    return a && a > 0x10000 && !(a & 7) && t->magic == 0x7E57 ? t : NULL;
}
static int l_make(lua_State *L) { /* make(type) -> address */
    Thing *t = calloc(1, sizeof *t);
    const char *n = luaL_checkstring(L, 1);
    t->type = tdb_find_type(&T, n);
    if (!t->type)
        return luaL_error(L, "%s is not a type of the game", n);
    t->magic = 0x7E57;
    t->refs = 1;
    lua_pushinteger(L, (lua_Integer)(uintptr_t)t);
    return 1;
}
static int l_refs(lua_State *L) {
    lua_pushinteger(L, thing((uint64_t)luaL_checkinteger(L, 1))->refs);
    return 1;
}
static int l_poke(lua_State *L) { /* poke(address, offset, value): 8 bytes */
    const uint64_t v = (uint64_t)luaL_checkinteger(L, 3);
    memcpy((uint8_t *)(uintptr_t)luaL_checkinteger(L, 1) + luaL_checkinteger(L, 2), &v, 8);
    return 0;
}
static int l_poke4(lua_State *L) {
    const uint32_t v = (uint32_t)luaL_checkinteger(L, 3);
    memcpy((uint8_t *)(uintptr_t)luaL_checkinteger(L, 1) + luaL_checkinteger(L, 2), &v, 4);
    return 0;
}
static int l_pokef(lua_State *L) {
    const float v = (float)luaL_checknumber(L, 3);
    memcpy((uint8_t *)(uintptr_t)luaL_checkinteger(L, 1) + luaL_checkinteger(L, 2), &v, 4);
    return 0;
}
static int l_peek4(lua_State *L) {
    uint32_t v;
    memcpy(&v, (uint8_t *)(uintptr_t)luaL_checkinteger(L, 1) + luaL_checkinteger(L, 2), 4);
    lua_pushinteger(L, v);
    return 1;
}

#include "model.h"

/* ---- the core's side of the game */
static const char *full(uint32_t t) { return T.full[t]; }
static bool is_enum(uint32_t t) { return !strcmp(full(tdb_type_parent(&T, t)), "System.Enum"); }
static bool an_integer(uint32_t t) {
    static const char *const n[] = {"System.SByte", "System.Byte", "System.Int16", "System.UInt16", "System.Int32", "System.UInt32", "System.Int64", "System.UInt64"};
    for (size_t i = 0; i < sizeof n / sizeof *n; i++)
        if (!strcmp(full(t), n[i]))
            return true;
    return is_enum(t);
}
static int width(const char *n) { return !strcmp(n, "via.vec2") ? 2 : !strcmp(n, "via.vec3") ? 3 : !strcmp(n, "via.vec4") ? 4 : !strcmp(n, "via.Quaternion") ? 5 : 0; }
static uint32_t object_type(void *c, uint64_t a) {
    (void)c;
    return thing(a) ? thing(a)->type : 0;
}
static bool fits(lua_State *L, uint32_t t, int i) { /* what the real core takes for each type */
    const char *n = full(t);
    size_t z;
    if (!strcmp(n, "System.Boolean"))
        return lua_isboolean(L, i);
    if (!strcmp(n, "System.Single") || !strcmp(n, "System.Double"))
        return lua_type(L, i) == LUA_TNUMBER;
    if (an_integer(t))
        return lua_isinteger(L, i);
    if (!strcmp(n, "System.String"))
        return lua_type(L, i) == LUA_TSTRING;
    if (width(n))
        return luaL_testudata(L, i, width(n) == 2 ? "Vector2f" : width(n) == 3 ? "Vector3f" : width(n) == 4 ? "Vector4f" : "Quaternion") != NULL;
    if (tdb_type_objkind(&T, t) == 5)
        return recore_to_value(L, i, t, &z) != NULL;
    return lua_isnil(L, i) || (thing(recore_to_addr(L, i)) && tdb_is_a(&T, thing(recore_to_addr(L, i))->type, t));
}
static bool invoke(void *c, lua_State *L, uint32_t m, uint64_t obj, int first, int nargs) {
    (void)c;
    const uint32_t np = tdb_method_nparams(&T, m), rt = tdb_method_return(&T, m), decl = tdb_method_declaring(&T, m);
    const bool stat = tdb_method_flags(&T, m) & 0x10;
    const char *name = tdb_method_name(&T, m);
    if (!stat && !thing(obj))
        return luaL_error(L, "%s: the object does not exist", name);
    if (!stat && !tdb_is_a(&T, thing(obj)->type, decl))
        return luaL_error(L, "%s.%s on a %s", full(decl), name, full(thing(obj)->type));
    if ((uint32_t)(nargs < 0 ? 0 : nargs) < np)
        return luaL_error(L, "%s: missing arguments", name);
    for (uint32_t i = 0; i < np; i++)
        if (!fits(L, tdb_method_param_type(&T, m, i), first + (int)i)) {
            problems++;
            return luaL_error(L, "%s.%s: argument %d is not a %s", full(decl), name, i + 1, full(tdb_method_param_type(&T, m, i)));
        }
    if (!tdb_method_function(&T, m)) {
        problems++;
        return luaL_error(L, "%s.%s has no code", full(decl), name);
    }
    lua_getglobal(L, "called"); /* called(type, method, address, arguments...) */
    lua_pushstring(L, full(decl));
    lua_pushstring(L, name);
    lua_pushinteger(L, (lua_Integer)obj);
    lua_pushstring(L, full(rt));
    for (uint32_t i = 0; i < np; i++)
        lua_pushvalue(L, first + (int)i);
    lua_call(L, 4 + (int)np, 1);
    if (lua_isinteger(L, -1) && !an_integer(rt)) { /* an object */
        const uint64_t a = (uint64_t)lua_tointeger(L, -1);
        lua_pop(L, 1);
        if (!thing(a))
            return luaL_error(L, "the simulated %s returned something else", name);
        recore_push_object(L, a, thing(a)->type);
    }
    return true;
}
static bool get_field(void *c, lua_State *L, uint32_t f, uint64_t obj) {
    (void)c;
    if (thing(obj)) { /* field(address, name) -> the address of another object, or a number or some of them and true */
        lua_getglobal(L, "field");
        lua_pushinteger(L, (lua_Integer)obj);
        lua_pushstring(L, tdb_field_name(&T, f));
        lua_call(L, 2, 2);
        const bool number = lua_toboolean(L, -1);
        lua_pop(L, 1);
        if (number)
            return true;
        const bool has = lua_isinteger(L, -1);
        const uint64_t a = (uint64_t)lua_tointeger(L, -1);
        lua_pop(L, 1);
        if (has && a)
            recore_push_object(L, a, thing(a)->type);
        else if (has)
            lua_pushnil(L);
        return has;
    }
    const void *d = (tdb_field_flags(&T, f) & 0x50) == 0x50 ? tdb_field_literal(&T, f) : NULL;
    int32_t v;
    if (!d || !an_integer(tdb_field_type(&T, f)))
        return false;
    memcpy(&v, d, 4);
    lua_pushinteger(L, v);
    return true;
}
static bool set_field(void *c, lua_State *L, uint32_t f, uint64_t obj, int i) { /* objects: set_field(address, name, address of the other one); and numbers: set_number(address, name, number) */
    (void)c;
    if (lua_type(L, i) == LUA_TNUMBER && thing(obj)) {
        lua_getglobal(L, "set_number");
        lua_pushinteger(L, (lua_Integer)obj);
        lua_pushstring(L, tdb_field_name(&T, f));
        lua_pushvalue(L, i);
        lua_call(L, 3, 0);
        return true;
    }
    const uint64_t a = recore_to_addr(L, i);
    if (!thing(obj) || (a && (!thing(a) || !tdb_is_a(&T, thing(a)->type, tdb_field_type(&T, f)))))
        return false;
    lua_getglobal(L, "set_field");
    lua_pushinteger(L, (lua_Integer)obj);
    lua_pushstring(L, tdb_field_name(&T, f));
    lua_pushinteger(L, (lua_Integer)a);
    lua_call(L, 3, 0);
    return true;
}
static bool get_raw(void *c, lua_State *L, uint32_t t, const void *p) {
    (void)c;
    if (!width(full(t)))
        return false;
    recore_push_vec(L, width(full(t)), p);
    return true;
}
static bool set_raw(void *c, lua_State *L, uint32_t t, void *p, int i) {
    (void)c;
    const float *v = recore_to_vec(L, i);
    if (!v || !width(full(t)))
        return false;
    memcpy(p, v, 4 * (size_t)(width(full(t)) > 4 ? 4 : width(full(t))));
    return true;
}
static uint64_t ask(const char *fn, const char *a, bool b) { /* fn(a, b) -> address */
    lua_getglobal(L0, fn);
    lua_pushstring(L0, a);
    lua_pushboolean(L0, b);
    lua_call(L0, 2, 1);
    const uint64_t r = (uint64_t)lua_tointeger(L0, -1);
    lua_pop(L0, 1);
    return r;
}
static uint64_t singleton(void *c, const char *t, bool native) { (void)c; return ask("singleton", t, native); }
static uint64_t runtime_type(void *c, uint32_t t) { (void)c; return ask("type_object", full(t), false); }
static uint64_t new_instance(void *c, uint32_t t) { (void)c; return ask("new_piece", full(t), false); }
static uint64_t new_string(void *c, const char *s, size_t n) { (void)c; (void)n; return ask("new_text", s, false); }
static bool array(void *c, lua_State *L, uint64_t a, int64_t i) {
    (void)c;
    lua_getglobal(L, "array");
    lua_pushinteger(L, (lua_Integer)a);
    lua_pushinteger(L, i);
    lua_call(L, 2, 1);
    if (i < 0)
        return lua_isinteger(L, -1) || (lua_pop(L, 1), false);
    const uint64_t e = (uint64_t)lua_tointeger(L, -1);
    lua_pop(L, 1);
    if (!thing(e))
        return false;
    recore_push_object(L, e, thing(e)->type);
    return true;
}
static bool retain(void *c, uint64_t o, bool force) {
    (void)c;
    if (!thing(o) || (!force && thing(o)->refs <= 0))
        return false;
    thing(o)->refs++;
    return true;
}
static void release(void *c, uint64_t o) {
    (void)c;
    if (thing(o) && --thing(o)->refs < 0) {
        problems++;
        printf("  released too many times: %s\n", full(thing(o)->type));
    }
}
static bool readable(void *c, uint64_t a, size_t n) { (void)c; (void)n; return a > 0x10000; }

/* ---- the functions that core/eyes.c takes over: the game's own ones, and calls to them */
enum { N_TAKEN = 10 };
static HookSlot slots[N_TAKEN];
static int n_slots;
static struct { uint32_t outputs, type; uint8_t overlay, depth, tone; int times; } drawn;
static float *game_projection(float *m, const void *cam) {
    (void)cam;
    for (int i = 0; i < 16; i++)
        m[i] = (float)(100 + i);
    return m;
}
static void game_draw(uint8_t *g, void *list) {
    (void)list;
    const uint8_t *v = *(uint8_t **)(void *)(g + GUI_VIEW);
    memcpy(&drawn.outputs, g + GUI_OUTPUTS, 4);
    memcpy(&drawn.type, v + VIEW_TYPE, 4);
    drawn.overlay = v[VIEW_OVERLAY];
    drawn.depth = v[VIEW_DEPTH_TEST];
    drawn.tone = v[VIEW_DETONEMAP];
    drawn.times++;
}
static float *game_matrix(float *m, const uint8_t *g) {
    (void)g;
    for (int i = 0; i < 16; i++)
        m[i] = (float)(200 + i);
    return m;
}
static uint64_t game_mirror(const void *self, const void *cam, float *out) {
    (void)self;
    (void)cam;
    for (int i = 0; i < 36; i++)
        out[i] = (float)(300 + i);
    return 77;
}
static int scenes;
static void game_scene(uint8_t *layer) { /* tests/real.h runs the real one: this only makes another view */
    float view[16];
    for (int i = 0; i < 16; i++)
        view[i] = (float)(i + scenes);
    memcpy(layer + SCENE_NOW + INFO_VIEW, view, sizeof view);
    scenes++;
}
static uint8_t *heap; /* of video memory: only its table */
static int given_back;
static void game_give_back(uint8_t *h, uint64_t block) { /* as the real one, whose places are checked in tests/real.h */
    uint64_t *const keys = (uint64_t *)(void *)(*(uint8_t **)(void *)(h + HEAP_TABLE) + TABLE_KEYS);
    for (int i = 0; i < TABLE_PLACES; i++)
        if (keys[i] == block) {
            keys[i] = 0xffffffff;
            given_back++;
            return;
        }
    problems++; /* a crash */
}
static struct { int times; uint32_t held, pressed, released, repeated; float stick, trigger; } heard;
static void game_input(void *context, const uint8_t *unit) { /* what the game hears of the controller */
    const uint8_t *p;
    memcpy(&p, unit + UNIT_PAD, 8);
    heard.times += context == (void *)&heard;
    if (!p)
        return;
    memcpy(&heard.held, p + PAD_HELD, 4);
    memcpy(&heard.pressed, p + PAD_PRESSED, 4);
    memcpy(&heard.released, p + PAD_RELEASED, 4);
    memcpy(&heard.repeated, p + PAD_REPEATED, 4);
    memcpy(&heard.stick, p + PAD_STICKS, 4);
    memcpy(&heard.trigger, p + PAD_END - 4, 4);
}
static int l_input(lua_State *L) { /* input() -> whether the game hears everything, whether it hears nothing */
    static uint8_t unit[0x100] __attribute__((aligned(8))), pad[0x200] __attribute__((aligned(8)));
    uint8_t *p = pad;
    memset(pad, 0x3f, sizeof pad);
    memcpy(unit + UNIT_PAD, &p, 8);
    memset(&heard, 0, sizeof heard);
    ((void (*)(void *, const uint8_t *))(uintptr_t)slots[6].entry)(&heard, unit);
    const uint32_t all = 0x3f3f3f3f;
    lua_pushboolean(L, heard.times == 1 && heard.held == all && heard.pressed == all && heard.released == all && heard.repeated == all && heard.stick != 0 && heard.trigger != 0);
    lua_pushboolean(L, heard.times == 1 && !heard.held && !heard.pressed && !heard.released && !heard.repeated && heard.stick == 0 && heard.trigger == 0 && pad[PAD_HELD - 1] == 0x3f && pad[PAD_STICKS - 1] == 0x3f && pad[PAD_END] == 0x3f);
    memset(unit, 0, sizeof unit); /* a unit without a controller */
    ((void (*)(void *, const uint8_t *))(uintptr_t)slots[6].entry)(&heard, unit);
    return 2;
}
static uint64_t is_dark = 1;
static uint64_t game_dark(void *context, const void *who) { /* what the game would do with the flashlight of that character */
    problems += context != (void *)&is_dark || !who;
    return is_dark;
}
static int l_dark(lua_State *L) { /* dark(address of the character, what the game would do) -> what it does */
    is_dark = (uint64_t)lua_toboolean(L, 2);
    lua_pushboolean(L, ((uint64_t(*)(void *, const void *))(uintptr_t)slots[7].entry)(&is_dark, (void *)(uintptr_t)luaL_checkinteger(L, 1)) & 1);
    return 1;
}
/* From where a gun shoots and to where, as the game has it: the same for both functions. */
static float game_aim[16];
static uint32_t game_kind;
static float *game_fire(float *m, void *context, const uint8_t *gun, uint32_t kind) {
    problems += context != (void *)game_aim || !gun;
    game_kind = kind;
    memcpy(m, game_aim, 64);
    return m;
}
static float *game_muzzle(float *m, void *context, const uint8_t *gun) {
    problems += context != (void *)game_aim || !gun;
    memcpy(m, game_aim, 64);
    return m;
}
/* What fires the gun asks from one place of the game's code: here, from the end of this. */
float *execute_fire(uint64_t entry, float *m, void *context, const uint8_t *gun, uint32_t kind);
extern const char fire_back[];
__asm__(".text\n.globl execute_fire, fire_back\nexecute_fire:\n push %rbp\n mov %rdi, %rax\n mov %rsi, %rdi\n mov %rdx, %rsi\n mov %rcx, %rdx\n mov %r8d, %ecx\n call *%rax\nfire_back:\n pop %rbp\n ret\n");
static int l_aim(lua_State *L) { /* aim(address of the gun, place and turn as the game has it, for what: "shot", "look" or "stream", kind) -> place, and where its x, y and z go */
    const float *p = recore_to_vec(L, 2), *q = recore_to_vec(L, 3);
    const float x = q[0], y = q[1], z = q[2], w = q[3];
    const float m[16] = {1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y), 0, 2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x), 0,
                         2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y), 0, p[0], p[1], p[2], 1};
    const char *const what = luaL_checkstring(L, 4);
    const uint8_t *const gun = (const uint8_t *)(uintptr_t)luaL_checkinteger(L, 1);
    const uint32_t kind = (uint32_t)luaL_optinteger(L, 5, 3);
    float out[16] = {0};
    memcpy(game_aim, m, 64);
    game_kind = kind;
    float *const r = *what == 's' && what[1] == 'h' ? execute_fire(slots[8].entry, out, game_aim, gun, kind)
                   : *what == 'l' ? ((float *(*)(float *, void *, const uint8_t *, uint32_t))(uintptr_t)slots[8].entry)(out, game_aim, gun, kind)
                                  : ((float *(*)(float *, void *, const uint8_t *))(uintptr_t)slots[9].entry)(out, game_aim, gun);
    problems += r != out || game_kind != kind || out[3] != 0 || out[7] != 0 || out[11] != 0 || out[15] != 1;
    recore_push_vec(L, 3, out + 12);
    for (int i = 0; i < 12; i += 4)
        recore_push_vec(L, 3, out + i);
    return 4;
}
static HookSlot *sharp_own(uint64_t fn, void *entry); /* tests/sharp.h */
HookSlot *hooks_own(uint64_t fn, void *entry) {
    if (fn == F_DISPATCH_AT || fn == F_SHARPEN_AT)
        return sharp_own(fn, entry);
    void *const real[N_TAKEN] = {(void *)game_projection, (void *)game_draw, (void *)game_matrix, (void *)game_mirror, (void *)game_scene, (void *)game_give_back, (void *)game_input, (void *)game_dark, (void *)game_fire, (void *)game_muzzle};
    static const uint64_t at[N_TAKEN] = {F_PROJECTION_AT, F_GUI_DRAW_AT, F_GUI_MATRIX_AT, F_MIRROR_AT, F_SCENE_AT, F_GIVE_BACK_AT, F_INPUT_AT, F_DARK_AT, F_FIRE_AT, F_MUZZLE_AT};
    HookSlot *s = &slots[n_slots];
    if (n_slots == N_TAKEN || fn != at[n_slots])
        problems++;
    s->entry = (uintptr_t)entry;
    s->tramp = (uintptr_t)real[n_slots++];
    s->state = H_ASKED;
    return s;
}
static int l_hooks(lua_State *L) { /* hooks(true): the loader has written the jumps. With another true, not the one of the scenes */
    for (int i = 0; i < n_slots; i++)
        slots[i].state = lua_toboolean(L, 1) && !(i == 4 && lua_toboolean(L, 2)) ? H_ACTIVE : H_REJECTED;
    lua_pushinteger(L, n_slots);
    return 1;
}
static int push_matrix(lua_State *L, const float *m) {
    lua_createtable(L, 16, 0);
    for (int i = 0; i < 16; i++) {
        lua_pushnumber(L, m[i]);
        lua_rawseti(L, -2, i + 1);
    }
    return 1;
}
static int l_give_back(lua_State *L) { /* give_back(block, place): with a place, the game had it there. Whether the game's own ran */
    const uint64_t block = (uint64_t)luaL_checkinteger(L, 1);
    if (!heap) {
        uint8_t *const table = calloc(1, TABLE_KEYS + 8 * TABLE_PLACES);
        heap = calloc(1, 0x200);
        memcpy(heap + HEAP_TABLE, &table, 8);
        for (int i = 0; i < TABLE_PLACES; i++)
            ((uint64_t *)(void *)(table + TABLE_KEYS))[i] = 0xffffffff;
    }
    if (!lua_isnoneornil(L, 2))
        memcpy(*(uint8_t **)(void *)(heap + HEAP_TABLE) + TABLE_KEYS + 8 * luaL_checkinteger(L, 2), &block, 8);
    const int before = given_back;
    ((void (*)(uint8_t *, uint64_t))(uintptr_t)slots[5].entry)(heap, block);
    lua_pushboolean(L, given_back > before);
    return 1;
}
static int l_projection(lua_State *L) {
    float m[16];
    ((float *(*)(float *, const void *))(uintptr_t)slots[0].entry)(m, (const void *)(uintptr_t)luaL_checkinteger(L, 1));
    return push_matrix(L, m);
}
static int l_mirror(lua_State *L) { /* mirror(camera) -> the projection of what it sees in a mirror */
    float m[36];
    if (((uint64_t(*)(const void *, const void *, float *))(uintptr_t)slots[3].entry)(NULL, (const void *)(uintptr_t)luaL_checkinteger(L, 1), m) != 77 || m[0] != 300 || m[15] != 315 || m[32] != 332)
        problems++;
    return push_matrix(L, m + 16);
}
static uint8_t program_file[0x60] __attribute__((aligned(8))), program_node[4][0x30] __attribute__((aligned(8)));
static int l_programs(lua_State *L) { /* programs(sharp, plain): the ones of the game's file. With nothing, the game has not needed it */
    static const uint32_t names[3] = {0x8d428243u, PROGRAM_SHARP, PROGRAM_PLAIN};
    const uint8_t *const end = program_node[0];
    int last = 0;
    memset(program_node, 0, sizeof program_node);
    program_node[0][NODE_NONE] = 1;
    memcpy(program_node[0] + NODE_FIRST, &end, 8);
    for (int i = 0; i < 3; i++) { /* the first one, one that is more than it and then the one that is less, which is where they go in the real tree */
        const uint8_t *const node = program_node[i + 1];
        uint8_t *n = program_node[i + 1];
        if (i && !lua_toboolean(L, i))
            continue;
        memcpy(n + NODE_LESS, &end, 8);
        memcpy(n + NODE_MORE, &end, 8);
        memcpy(n + NODE_NAME, &names[i], 4);
        memcpy(n + NODE_PROGRAM, &node, 8);
        memcpy(!last ? program_node[0] + NODE_FIRST : program_node[1] + (names[i] > names[0] ? NODE_MORE : NODE_LESS), &node, 8);
        last = 1;
    }
    program_file[FILE_READY] = lua_gettop(L) > 0;
    memcpy(program_file + FILE_PROGRAMS, &end, 8);
    return 0;
}
static int l_scene(lua_State *L) { /* scene(camera, width, height, half): the matrices of what it draws. How many times the game's own ran */
    static uint8_t layer[0x1800] __attribute__((aligned(16)));
    const uint64_t camera = (uint64_t)luaL_checkinteger(L, 1);
    const float edges[4] = {0, 0, (float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3)};
    memcpy(layer + SCENE_CAMERA, &camera, 8);
    memcpy(layer + SCENE_EDGES, edges, sizeof edges);
    layer[SCENE_HALF] = (uint8_t)lua_toboolean(L, 4);
    const uint8_t *const file = program_file;
    memcpy(layer + SCENE_PROGRAMS, &file, 8);
    scenes = 0;
    ((void (*)(uint8_t *))(uintptr_t)slots[4].entry)(layer);
    lua_pushinteger(L, scenes);
    return 1;
}
static int l_draw(lua_State *L) { /* draw(gui) -> times, outputs, type, overlay, depth test, own colours; its matrix while it is drawn */
    static uint8_t *now_drawing;
    float m[16] = {0};
    now_drawing = (uint8_t *)(uintptr_t)luaL_checkinteger(L, 1);
    memset(&drawn, 0, sizeof drawn);
    ((void (*)(uint8_t *, void *))(uintptr_t)slots[1].entry)(now_drawing, NULL);
    if (drawn.type == 1) { /* the game asks for the place while it draws: the same call, with the type of that moment */
        uint8_t *v = *(uint8_t **)(void *)(now_drawing + GUI_VIEW);
        uint32_t was, one = 1;
        memcpy(&was, v + VIEW_TYPE, 4);
        memcpy(v + VIEW_TYPE, &one, 4);
        ((float *(*)(float *, const uint8_t *))(uintptr_t)slots[2].entry)(m, now_drawing);
        memcpy(v + VIEW_TYPE, &was, 4);
    }
    lua_pushinteger(L, drawn.times);
    lua_pushinteger(L, drawn.outputs);
    lua_pushinteger(L, drawn.type);
    lua_pushinteger(L, drawn.overlay);
    lua_pushinteger(L, drawn.depth);
    lua_pushinteger(L, drawn.tone);
    push_matrix(L, m);
    return 7;
}

/* ---- the headset's side */
static uint64_t time_now = 1000000, frame_us = 11122;
static uint64_t clock_us(void) { return ++time_now; }
static int l_pace(lua_State *L) { /* pace(what each frame takes, what the GPU needs, how often the headset wants one): microseconds */
    frame_us = (uint64_t)luaL_checkinteger(L, 1);
    V->link.gpu = (uint32_t)luaL_checkinteger(L, 2);
    V->link.every = (uint32_t)luaL_checkinteger(L, 3);
    return 0;
}
static int l_slow(lua_State *L) { lua_pushboolean(L, (int)V->link.slow); return 1; }
static int l_headset(lua_State *L) { /* headset(position, turn, inside, centre, on, change) */
    Link *k = &V->link;
    memcpy(k->pos, recore_to_vec(L, 1), 12);
    memcpy(k->turn, recore_to_vec(L, 2), 16);
    k->inside = (uint32_t)lua_toboolean(L, 3);
    k->centre = (uint32_t)luaL_checkinteger(L, 4);
    k->on = (uint32_t)lua_toboolean(L, 5);
    k->change = (uint32_t)luaL_checkinteger(L, 6);
    k->poses++;
    return 0;
}
static int l_hands(lua_State *L) { /* hands(position and turn of the left one, and of the right one): nil if it is not seen */
    Link *k = &V->link;
    k->seen = 0;
    for (int i = 0; i < 2; i++) {
        const float *p = lua_isnoneornil(L, 2 * i + 1) ? NULL : recore_to_vec(L, 2 * i + 1);
        if (!p)
            continue;
        memcpy(k->hand[i].pos, p, 12);
        memcpy(k->hand[i].turn, recore_to_vec(L, 2 * i + 2), 16);
        k->seen |= 1u << i;
    }
    k->hands = k->seen;
    return 0;
}
static int l_doing(lua_State *L) { /* what the scripts say that the player is doing, sine and cosine, and what each controller has been told to shake with */
    const Link *k = &V->link;
    lua_pushinteger(L, k->doing);
    lua_pushnumber(L, k->walk[0]);
    lua_pushnumber(L, k->walk[1]);
    lua_pushinteger(L, k->shake[0]);
    lua_pushinteger(L, k->shake[1]);
    return 5;
}
/* In a build of the game that was not analysed, five of its functions are found by their names. Here that has to give the places that are known. */
static void find_by_name(uint64_t exe) {
    Arena *const a = calloc(1, A_HEAP);
    lua_State *const L = luaL_newstate();
    a->base = exe;
    a->its = BUILDS[0];
    a->its.input = a->its.dark = a->its.fire = a->its.muzzle = a->its.fire_from = a->its.fire_room = 0;
    eyes_open(a, &T, L);
    const Where *const w = &a->its;
    if (w->input != F_INPUT_AT || w->dark != F_DARK_AT || w->fire != F_FIRE_AT || w->muzzle != F_MUZZLE_AT || FIRE_FROM - w->fire_from >= w->fire_room || w->fire_from + w->fire_room != F_FIRE_AT)
        printf("WRONG scene: by their names: %llx %llx %llx %llx %llx %llx\n", (unsigned long long)w->input, (unsigned long long)w->dark, (unsigned long long)w->fire, (unsigned long long)w->muzzle, (unsigned long long)w->fire_from, (unsigned long long)w->fire_room), problems++;
    lua_close(L);
    free(a);
}
static int l_pad(lua_State *L) { /* pad(buttons, stick to the right, up, tapped, flashlight, right stick to the right) -> how many times it was asked to centre, inside, whether the scripts listen */
    Link *k = &V->link;
    k->pad[0] = (uint32_t)luaL_optinteger(L, 1, 0);
    k->pad[1] = (uint32_t)(128 + (int)(luaL_optnumber(L, 2, 0) * 127)) | (uint32_t)(128 - (int)(luaL_optnumber(L, 3, 0) * 127)) << 8 | (uint32_t)(128 + (int)(luaL_optnumber(L, 6, 0) * 127)) << 16 | 0x80000000u;
    if (lua_toboolean(L, 4))
        k->taps++;
    if (lua_toboolean(L, 5))
        k->lamp++;
    lua_pushinteger(L, k->recentre);
    lua_pushboolean(L, k->inside != 0);
    lua_pushboolean(L, k->listen != 0);
    k->listen = 0;
    return 3;
}
static int l_kept(lua_State *L) { /* kept(number, spanish): what the loader says before the scripts start */
    V->link.kept = (uint64_t)luaL_checkinteger(L, 1);
    V->link.spanish = (uint32_t)lua_toboolean(L, 2);
    eyes_open(A, &T, L);
    return 0;
}
static int l_shot_of(lua_State *L) { /* shot(frame) -> how, position, turn, edges; nothing if nobody said */
    const uint32_t n = (uint32_t)luaL_checkinteger(L, 1);
    const Shot *s = &V->link.shot[n % N_SHOTS];
    if (s->frame != n)
        return 0;
    lua_pushinteger(L, s->show);
    recore_push_vec(L, 3, (const float *)s->pos);
    recore_push_vec(L, 5, (const float *)s->turn);
    lua_createtable(L, 8, 0);
    for (int i = 0; i < 8; i++) {
        lua_pushnumber(L, s->edges[i / 4][i % 4]);
        lua_rawseti(L, -2, i + 1);
    }
    return 4;
}
static bool stopped; /* the headset's thread */
static int l_stopped(lua_State *L) { stopped = lua_toboolean(L, 1); return 0; }
static int l_next(lua_State *L) { /* the next frame, and its number */
    uint32_t n;
    if (!stopped)
        V->alive++;
    memcpy(&n, output + O_NEXT, 4);
    done = n++;
    time_now += frame_us;
    memcpy(output + O_NEXT, &n, 4);
    lua_pushinteger(L, n);
    return 1;
}
static int l_wait(lua_State *L) { /* wait(microseconds), with nothing going on */
    time_now += (uint64_t)luaL_checkinteger(L, 1);
    return 0;
}
static int l_fire(lua_State *L) {
    lua_pushinteger(L, recore_fire(core, luaL_checkstring(L, 1)));
    return 1;
}
static int l_done(lua_State *L) { (void)L; eyes_done(); return 0; }
static int l_loud(lua_State *L) { quiet = !lua_toboolean(L, 1); return 0; }
static int l_cost(lua_State *L) { lua_pushnumber(L, 0.1); lua_pushnumber(L, 0.2); lua_pushinteger(L, 3); return 3; }
static char *whole_file(const char *name, size_t *n);
static int l_part_of(lua_State *L) { /* part_of(file): another file of the test, already run */
    const char *const path = luaL_checkstring(L, 1), *const name = lua_pushfstring(L, "@%s", path);
    size_t n;
    char *const text = whole_file(path, &n);
    if (!text)
        return luaL_error(L, "cannot read %s", path);
    const int rc = luaL_loadbuffer(L, text, n, name);
    free(text);
    if (rc)
        return lua_error(L);
    lua_call(L, 0, 1);
    return 1;
}
#include "sharp.h"
static int l_load(lua_State *L) {
    size_t n;
    const char *s = luaL_checklstring(L, 1, &n);
    lua_pushboolean(L, recore_load(core, s, n, luaL_checkstring(L, 2)));
    return 1;
}
static int l_stats(lua_State *L) { lua_getfield(L, LUA_REGISTRYINDEX, "recore.stats"); return 1; }
static int l_time(lua_State *L) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); lua_pushnumber(L, (double)t.tv_sec * 1e3 + (double)t.tv_nsec / 1e6); return 1; }

static int l_trace(lua_State *L) { luaL_traceback(L, L, lua_tostring(L, 1), 1); return 1; }

static char *whole_file(const char *name, size_t *n) {
    FILE *f = fopen(name, "rb");
    if (!f) {
        fprintf(stderr, "cannot open %s\n", name);
        exit(2);
    }
    fseek(f, 0, SEEK_END);
    *n = (size_t)ftell(f);
    rewind(f);
    char *b = malloc(*n + 1);
    if (fread(b, 1, *n, f) != *n)
        exit(2);
    fclose(f);
    b[*n] = 0;
    return b;
}
int main(int c, char **v) {
    size_t n;
    if (c != 4 && c != 5) {
        fprintf(stderr, "scene TDB scripts.lua test.lua [person | hands | reload]\n");
        return 2;
    }
    const uint8_t *d = (uint8_t *)whole_file(v[1], &n);
    uint64_t live = 0, head = 0;
    if (!memcmp(d, "RE2VIVA1", 8)) { /* a copy taken on the console: where it was, and then the data */
        memcpy(&live, d + 16, 8);
        head = 0x40;
    }
    const char *e = live ? tdb_open_at(&T, d + head, n - head, live) : tdb_open(&T, d, n);
    if (e) {
        fprintf(stderr, "%s: %s\n", v[1], e);
        return 2;
    }
    if (live)
        find_by_name(live - TDB_AT);
    A = calloc(1, A_HEAP);
    A->its = BUILDS[0];
    V = (Block *)(void *)((uint8_t *)A + A_VR);
    V->output = (uintptr_t)output;
    V->f.sceKernelGetProcessTime = clock_us;
    A->base = (uintptr_t)fire_back - FIRE_FROM;
    sharp_open();
    static uint8_t renderer[RENDERER_SHARP + 1];
    const uint8_t *const its = renderer;
    uint8_t *const page = (uint8_t *)((A->base + RENDERER_AT) & ~4095ull);
    if (mmap(page, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0) != page) return printf("no room for the renderer\n"), 1;
    memcpy((void *)(uintptr_t)(A->base + RENDERER_AT), &its, 8);
    static const float fov[4] = {1.842f, 0.947f, 1.329f, 1.329f};
    memcpy(V->link.fov, fov, sizeof fov);
    V->link.gap = 0.06f;
    const uint64_t at = (uintptr_t)&done;
    const uint32_t first = 1000;
    memcpy(output + O_DONE, &at, 8);
    memcpy(output + O_NEXT, &first, 4);

    ReBackend b = {.log = on_log, .invoke = invoke, .get_field = get_field, .set_field = set_field, .get_raw = get_raw, .set_raw = set_raw, .singleton = singleton, .readable = readable, .object_type = object_type,
                   .runtime_type = runtime_type, .array = array, .retain = retain, .release = release, .new_instance = new_instance, .new_string = new_string};
    core = recore_new(&T, &b, ".");
    if (!core)
        return 2;
    L0 = recore_lua(core);
    static const luaL_Reg f[] = {{"make", l_make}, {"refs", l_refs}, {"poke", l_poke}, {"model", l_model}, {"model_state", l_model_state}, {"poke4", l_poke4}, {"pokef", l_pokef}, {"peek4", l_peek4}, {"hooks", l_hooks}, {"projection", l_projection}, {"mirror", l_mirror},
                                 {"draw", l_draw}, {"headset", l_headset}, {"shot", l_shot_of}, {"next_frame", l_next}, {"fire", l_fire}, {"eyes_done", l_done}, {"loud", l_loud}, {"load_script", l_load},
                                 {"stats", l_stats}, {"now_ms", l_time}, {"pace", l_pace}, {"slow", l_slow}, {"give_back", l_give_back}, {"scene", l_scene}, {"programs", l_programs}, {"big", l_big}, {"square", l_square}, {"sharp_hooks", l_sharp_hooks}, {"look", l_look}, {"dark", l_dark}, {"input", l_input}, {"aim", l_aim}, {"wait", l_wait}, {"pad", l_pad}, {"kept", l_kept}, {"stopped", l_stopped}, {"hands", l_hands}, {"doing", l_doing}, {NULL, NULL}};
    luaL_newlib(L0, f);
    lua_pushinteger(L0, H_ACTIVE);
    lua_setfield(L0, -2, "ACTIVE");
    lua_pushinteger(L0, H_REJECTED);
    lua_setfield(L0, -2, "REJECTED");
    lua_setglobal(L0, "sim");
    lua_register(L0, "__cost", l_cost);
    eyes_open(A, &T, L0);
    lua_pushstring(L0, whole_file(v[2], &n));
    lua_setglobal(L0, "SCENE");
    lua_pushstring(L0, v[4]);
    lua_setglobal(L0, "PART");
    lua_register(L0, "part_of", l_part_of);
    const char *test = whole_file(v[3], &n);
    lua_pushcfunction(L0, l_trace);
    if (luaL_loadbuffer(L0, test, n, "@test") || lua_pcall(L0, 0, 1, -2)) {
        printf("WRONG scene: %s\n", lua_tostring(L0, -1));
        return 1;
    }
    problems += (int)lua_tointeger(L0, -1);
    printf(problems ? "WRONG scene %s(%d)\n" : "ok    scene %s\n", v[4] ? v[4] : "", problems);
    return problems != 0;
}
