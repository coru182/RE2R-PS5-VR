// SPDX-License-Identifier: GPL-3.0-or-later
/* HOOKS (build/sim-hooks, with tests/hooks.lua as its scene): the ten functions of core/eyes.c, and the four that core/hands.lua takes over by their names, are taken over for real
 * and called from several threads while the loader writes the jumps, while the scripts use them and while it all goes back.
 * GAME=directory: with the executable's segments (seg<address>.bin, from a copy that is already decrypted) and
 * tdb_viva.bin, a copy of its type database taken on a console, the script core starts in the simulator with the
 * real types: scene script, frame stages, functions taken over. There are no objects, so it never goes inside. */
#include <dirent.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "game.h"

static uint8_t *G;
static volatile long real_bad, real_stages, real_refs;
static uint64_t real_ctx[64], real_frame[16];
static uint16_t real_heap[16];
static uint8_t *real_entries;

static uint64_t addr(const void *p) { return (uint64_t)(uintptr_t)p; }
static void put64(uint64_t at, uint64_t v) { memcpy(G + at, &v, 8); }
static uint64_t get64(uint64_t at) { uint64_t v; memcpy(&v, G + at, 8); return v; }
static void jump_to(uint64_t at, void *to) { uint8_t c[12] = {0x48, 0xB8, [10] = 0xFF, [11] = 0xE0}; memcpy(c + 2, &to, 8); memcpy(G + at, c, 12); }
/* what the core uses of the engine */
static void e_ref(uint64_t o) { (void)o; real_refs++; }
static void e_release(uint64_t o) { (void)o; real_refs--; }
static void *e_context(uint64_t vm, int k) { if (vm != 0x51D || k != -1) real_bad++; return real_ctx; }
static int within;
static void e_begin(void *c) { (void)c; if (within++) real_bad++; }
static void e_end(void *c) { (void)c; if (--within) real_bad++; }
static void e_locals(void *c) { (void)c; if (within != 1) real_bad++; }

/* ---- HOOKS */
#define CAMERA 0x123400000000ull
#define WRONG(c) do { if (!(c)) { if (real_bad++ < 10) printf("WRONG real.h:%d: %s\n", __LINE__, #c); } } while (0)
enum { N_REAL = 17, F_SHOOT_AT = 0x19a2580, F_BLOW_AT = 0x10b6d30, F_HIT_AT = 0x82cd90, F_WEAPONS_AT = 0x1419ee0, F_TORCH_AT = 0x178e4a0 };
static const uint64_t real_at[N_REAL] = {F_PROJECTION_AT, F_GUI_DRAW_AT, F_GUI_MATRIX_AT, F_MIRROR_AT, F_SCENE_AT, F_GIVE_BACK_AT, F_INPUT_AT, F_DARK_AT, F_FIRE_AT, F_MUZZLE_AT, F_SHARPEN_AT, F_DISPATCH_AT, F_SHOOT_AT, F_BLOW_AT, F_HIT_AT, F_WEAPONS_AT, F_TORCH_AT};
static uint8_t real_head[N_REAL][8];
static uint64_t real_gui[3]; /* a panel, a hidden one and one on a texture */
static volatile long real_drawn[3], real_calls;
static volatile unsigned real_drawing; /* odd from before the scripts say how until after it is over */
static bool said_now(void); /* the scripts have said how this picture is drawn */
static bool near(float a, double b) { return fabs(a - b) < 1e-5; }
static void e_draw(uint8_t *gui, void *list) { /* the game's own drawing: asks for the place */
    uint8_t *view; uint32_t outputs, type; float m[16];
    memcpy(&view, gui + GUI_VIEW, 8); memcpy(&outputs, gui + GUI_OUTPUTS, 4); memcpy(&type, view + VIEW_TYPE, 4);
    WRONG(list == (void *)77);
    for (int i = 0; i < 3; i++) if (addr(gui) == real_gui[i]) real_drawn[i]++;
    if (addr(gui) != real_gui[0] || type != 1) return;
    WRONG(outputs == 31 && view[VIEW_OVERLAY] == 1 && !view[VIEW_DEPTH_TEST]);
    WRONG(((float *(*)(float *, uint8_t *))(uintptr_t)(addr(G) + F_GUI_MATRIX_AT))(m, gui) == m);
    WRONG(near(m[0], 1.6 / 1920) && near(m[5], -0.9 / 1080) && near(m[12], 9.2) && near(m[13], 2.45) && near(m[14], 3) && m[15] == 1);
}
/* The matrices of a scene: the view, the projection, both together and the ones of the frame before, with the centre of each eye
 * wherever the game leaves it out. The game's own function does the rest, and all of it for a camera that is not ours. */
static uint64_t real_type[8], real_node[2][0x60], real_kind[4];
static void *e_kind(void *o) { (void)o; return real_type; }
static void *e_nothing(void) { return NULL; }
static uint64_t *real_other;
static void *e_other_kind(void *o) { (void)o; return real_other; }
static bool product(const uint8_t *both, const float *v, const float *p) {
    for (int k = 0; k < 16; k++) {
        const int r = k / 4 * 4, c = k % 4; float is; double s = 0;
        memcpy(&is, both + 4 * k, 4);
        for (int j = 0; j < 4; j++) s += (double)v[r + j] * p[4 * j + c];
        if (fabs(is - s) > 2e-4 * (1 + fabs(s))) return false;
    }
    return true;
}
static void real_scene(int i, bool half, bool mirrored, bool in_use, bool eyes) {
    static __thread uint8_t layer[0x1900] __attribute__((aligned(32))), was[0x1900];
    static __thread unsigned turn;
    static const uint32_t copies[] = SCENE_CENTRED;
    const uint64_t cam = CAMERA + (uint64_t)i * 0x1000, node = addr(real_node[in_use]), glass = mirrored ? addr(G + 0x100) : 0;
    const float edges[] = {0, 0, 1920, 2160, 0, 0, 1920, 2160, 0, 0, 1920, 2160}, a = 0.1f * (float)(++turn % 7);
    const float view_was[16] = {cosf(a), 0, sinf(a), 0, 0, 1, 0, 0, -sinf(a), 0, cosf(a), 0, 1 + a, 2, 3, 1};
    float now[36], view[16], p[16], asked[16];
    const unsigned before = real_drawing;
    if (!get64(RENDERER_AT)) return; /* the game has not got that far */
    if (mirrored) ((void (*)(const void *, const void *, float *))(uintptr_t)(addr(G) + F_MIRROR_AT))(G + 0x100, (void *)(uintptr_t)cam, now);
    else {
        ((void (*)(float *, const void *))(uintptr_t)(addr(G) + 0x1ea1820))(now, (void *)(uintptr_t)cam);
        ((void (*)(float *, const void *))(uintptr_t)(addr(G) + F_PROJECTION_AT))(now + 16, (void *)(uintptr_t)cam);
    }
    memcpy(asked, now + 16, 64); memcpy(p, asked, 64); p[8] = 0.123f; p[9] = 0.456f;
    memcpy(layer + 0x40, &node, 8); memcpy(layer + SCENE_CAMERA, &cam, 8); memcpy(layer + SCENE_MIRROR, &glass, 8);
    memcpy(layer + SCENE_EDGES, edges, sizeof edges); layer[SCENE_HALF] = half;
    memcpy(layer + SCENE_NOW + INFO_VIEW, view_was, 64); memcpy(layer + SCENE_NOW + INFO_PROJECTION, p, 64);
    memcpy(was, layer, sizeof was);
    ((void (*)(uint8_t *))(uintptr_t)(addr(G) + F_SCENE_AT))(layer);
    if (!eyes && (before & 1 || before != real_drawing)) return; /* it can be either */
    if (!in_use) { WRONG(eyes && i < 2 && half ? true : !memcmp(was, layer, sizeof was)); return; }
    memcpy(view, layer + SCENE_NOW + INFO_VIEW, 64); memcpy(p, layer + SCENE_NOW + INFO_PROJECTION, 64);
    WRONG(!memcmp(view, now, 64) && product(layer + SCENE_NOW, view, p));
    WRONG(fabs(p[8] - asked[8]) <= (half ? 1.001 / 1920 : 0) && p[9] == asked[9] && p[0] == asked[0] && p[5] == asked[5]);
    float then[16]; memcpy(then, asked, 64); then[8] = p[8]; then[9] = p[9]; /* of the frame before, with the centre of this one */
    WRONG(product(layer + SCENE_NOW + 0x180, view_was, then));
    for (int k = 0; k < 3; k++) {
        const uint8_t *info = layer + copies[k]; float centred[16];
        memcpy(centred, info + INFO_PROJECTION, 64);
        WRONG(centred[8] == asked[8] && centred[9] == asked[9] && centred[0] == asked[0] && !memcmp(info + INFO_VIEW, view, 64) && product(info, view, centred));
        WRONG(!memcmp(info + 0x180, layer + SCENE_NOW + 0x180, 64));
    }
    WRONG(!(eyes && i < 2) || (asked[8] != 0 && asked[9] != 0));
}
static void real_names(void) { /* of the programs that make the picture big again */
    static const struct { const char *name; uint32_t is; } p[] = {{"CASScaling", PROGRAM_SHARP}, {"CopyImageWithDepth", PROGRAM_PLAIN}};
    for (int i = 0; i < 2; i++) {
        const int n = (int)strlen(p[i].name);
        WRONG(((uint32_t(*)(const char *, int, uint32_t, int, uint32_t, uint32_t))(uintptr_t)(addr(G) + F_HASH_AT))(p[i].name, n, ~0u, n / 4, 0xcc9e2d51u, 0x1b873593u) == p[i].is);
    }
}
/* Video memory: a heap with one block. The game looks for it from the place that core/eyes.c works out: it takes the one that is there,
 * and not a copy that comes just before. Given back again, the game's function would crash, and has to be left out. */
static uint8_t real_memory_heap[0x200], *real_table;
static long real_again;
static void real_memory(bool ours) {
    const uint64_t block = 0x23f0000000ull + (uint64_t)(real_calls & 0xfffff) * 0x10000 + ((uint64_t)(real_calls & 0xff) << 56);
    uint32_t h = HASH_START;
    for (int i = 0; i < 7; i++) h = (h ^ (uint32_t)(block >> 8 * i & 0xff)) * HASH_TIMES;
    h = (h % TABLE_PLACES) ^ (uint32_t)(block >> 56);
    uint64_t *const keys = (uint64_t *)(void *)(real_table + TABLE_KEYS), *const blocks = keys + TABLE_PLACES, *const k = &keys[h], *const copy = &keys[(h - 1) % TABLE_PLACES];
    static uint32_t is[16]; uint32_t used = 5000;
    memset(is, 0, sizeof is); is[1] = 3000; is[2] = 0xC0000000;
    memcpy(real_memory_heap, &used, 4);
    *k = *copy = block; blocks[h] = addr(is); blocks[(h - 1) % TABLE_PLACES] = addr(is);
    void (*const give)(uint8_t *, uint64_t) = (void (*)(uint8_t *, uint64_t))(uintptr_t)(addr(G) + F_GIVE_BACK_AT);
    give(real_memory_heap, block);
    memcpy(&used, real_memory_heap, 4);
    WRONG(*k == 0xffffffff && !blocks[h] && *copy == block && used == 2000 && !(is[2] >> 30));
    *copy = 0xffffffff;
    if (!ours) return;
    give(real_memory_heap, block);
    memcpy(&used, real_memory_heap, 4);
    WRONG(used == 2000);
    real_again++;
}
/* The controller: while the scripts say so, the game reads nothing in it, and only for as long as they go on saying it. */
static uint8_t real_unit[0x100], real_pad[0x200];
static long real_quiet[2]; /* times that they said it and that they did not */
static bool real_heard;
static void e_input(void *context, const uint8_t *unit) {
    static const uint16_t fields[][2] = {{0xd0, 4}, {0xd8, 4}, {0xdc, 4}, {0xe0, 4}, {0x1a0, 0x48}};
    int ours = 0, others = 0;
    WRONG(context == (void *)88 && unit == real_unit);
    for (int i = 0; i < (int)sizeof real_pad; i++) {
        bool field = false;
        for (int k = 0; k < 5; k++) field = field || (i >= fields[k][0] && i < fields[k][0] + fields[k][1]);
        if (field) ours += real_pad[i] == 0xAB; else others += real_pad[i] == 0xAB;
    }
    WRONG(others == (int)sizeof real_pad - 0x58 && (ours == 0 || ours == 0x58));
    real_heard = ours != 0;
}
static void real_controller(void) {
    int heard = 0;
    for (int i = 0; i < 130; i++) {
        memset(real_pad, 0xAB, sizeof real_pad);
        ((void (*)(void *, const uint8_t *))(uintptr_t)(addr(G) + F_INPUT_AT))((void *)88, real_unit);
        heard += real_heard;
        WRONG(!heard || real_heard);
    }
    WRONG(heard == 130 || heard == 10);
    real_quiet[heard == 130]++;
}
/* The flashlight: what the game would do with the one of a character is no, as this one is not of the player's kind. While the scripts say
 * what the player wants, it is that. */
#define SOMEBODY (CAMERA + 0x3000)
static long real_lit[2];
static uint32_t e_not_the_player(void *context, void *o) { WRONG(context == real_ctx && (addr(o) == SOMEBODY || addr(o) == SOMEBODY + 0x800)); return 0; }
static void real_flashlight(bool ours) {
    uint64_t (*const dark)(void *, const void *) = (uint64_t (*)(void *, const void *))(uintptr_t)(addr(G) + F_DARK_AT);
    const bool on = dark(real_ctx, (void *)(uintptr_t)SOMEBODY) & 1;
    WRONG(!(dark(real_ctx, (void *)(uintptr_t)(SOMEBODY + 0x800)) & 1) && (ours || !on));
    if (ours) real_lit[on]++;
}
/* The gun: its shot, asked for by the game's own call for the ones that hit something, and where it comes out. The gun that the scripts
 * speak of goes by the hand, and any other one as the game says. */
#define GUN (CAMERA + 0x3200)
#define FLASH_FROM 0x19a2b49 /* the same, for the light of the shot: it does not count as another one */
#define NO_MUZZLE_AT (0x8cf5df0 + 0x40) /* what the game gives for a gun without a muzzle, as these are */
static const float real_muzzle[16] = {0, 0, -1, 0, 0, 1, 0, 0, 1, 0, 0, 0, 7, 8, 9, 1};
static long real_shots[2];
static void real_shot(bool ours) {
    typedef float *(*Fire)(float *, void *, void *, uint32_t);
    const Fire shot = (Fire)(uintptr_t)(addr(G) + FIRE_FROM + 5), flash = (Fire)(uintptr_t)(addr(G) + FLASH_FROM + 5), fire = (Fire)(uintptr_t)(addr(G) + F_FIRE_AT);
    float *(*const muzzle)(float *, void *, void *) = (float *(*)(float *, void *, void *))(uintptr_t)(addr(G) + F_MUZZLE_AT);
    for (int i = 0; i < 6; i++) {
        void *const gun = (void *)(uintptr_t)(GUN + (i & 1 ? 0x200 : 0));
        float m[16];
        WRONG((i > 3 ? muzzle(m, real_ctx, gun) : i > 1 || !ours ? fire(m, real_ctx, gun, 4) : shot(m, real_ctx, gun, 4)) == m);
        const bool hand = near(m[12], 1) && near(m[13], 2) && near(m[14], 3) && near(m[8], 0.96) && near(m[9], 0) && near(m[10], 0.28) && near(m[0], 0.28) && near(m[2], -0.96) && near(m[5], 1) && m[3] == 0 && m[15] == 1;
        WRONG(hand ? !(i & 1) : !memcmp(m, real_muzzle, 64));
        for (int k = 0; ours && i < 2 && k < 3; k++) WRONG(flash(m, real_ctx, gun, 9) == m);
        if (ours && !(i & 1)) real_shots[hand]++;
    }
}
/* What the scripts take over by its name: a shot, a blow with a knife, what it hits, the four directions that change the gun and what is seen of the flashlight. Something of theirs runs before the game's own, which
 * for somebody without a weapon does nothing, and after it: the blow of the one that they speak of is what they say, and any other what the game does. */
static uint64_t real_trouble[64], real_failed[16]; /* where something has failed already: there the game does nothing more */
static long real_blows[2];
static void real_named(bool ours) {
    typedef uint32_t (*Call)(void *, void *, uint64_t);
    void *const who = (void *)(uintptr_t)SOMEBODY, *const other = (void *)(uintptr_t)(SOMEBODY + 0x800), *const gun = (void *)(uintptr_t)GUN;
    const Call shoot = (Call)(uintptr_t)(addr(G) + F_SHOOT_AT), blow = (Call)(uintptr_t)(addr(G) + F_BLOW_AT), hit = (Call)(uintptr_t)(addr(G) + F_HIT_AT);
    const uint32_t is = blow(real_ctx, who, 46);
    WRONG((is == 3 || is == ~0u) && blow(real_ctx, other, 46) == ~0u);
    if (ours) real_blows[is == 3]++;
    real_failed[3] = 1; real_trouble[0x50 / 8] = addr(real_failed);
    shoot(real_ctx, gun, 7);
    hit(real_trouble, gun, SOMEBODY);
    ((void (*)(void *, void *))(uintptr_t)(addr(G) + F_WEAPONS_AT))(real_trouble, who);
    ((void (*)(void *, void *))(uintptr_t)(addr(G) + F_TORCH_AT))(real_trouble, who);
}
/* What makes the picture big again, in a list of the game: its own functions write down what has to run, and its own code goes through it
 * and tells the GPU. The function that is taken over keeps its beginning and its end; in between, only what it writes at the end. The
 * system is made up: it says that everything begins at the first square. tests/sharp.h has the rest of the cases. */
enum { DISPATCH_WAY_AT = 0x2b749c0, DISPATCH_OUT_AT = 0x2b74f28, NEW_ROOM_AT = 0x2be0940, NEW_PIECE_AT = 0x2be0980, SET_SLOT_AT = 0x6790ad0, DISPATCH_SLOT_AT = 0x6790ad8 };
static bool real_big_ready;
static volatile long real_sharper, real_as_game;
static uint8_t real_file[0x400], real_programs[2][0x100];
static uint64_t e_new(void *heap, uint32_t n) { (void)heap; (void)n; WRONG(!"the list wants more room"); return 0; }
static uint64_t e_piece(void *heap, uint32_t n) { static uint64_t piece[256][LIST_PIECE]; static uint32_t k; (void)heap; WRONG(n == LIST_PIECE); return addr(piece[__atomic_fetch_add(&k, 1, __ATOMIC_RELAXED) % 256]); }
static uint32_t *e_order(uint64_t *orders, uint32_t n) { uint32_t *const o = (uint32_t *)(uintptr_t)orders[2]; orders[2] += 4 * n; WRONG(orders[2] <= orders[1]); return o; }
static void e_registers(uint64_t *orders, uint32_t first, const uint32_t *v, uint32_t n) { uint32_t *const o = e_order(orders, n + 2); o[0] = 0xc0007600u | n << 16; o[1] = first; memcpy(o + 2, v, 4 * n); }
static uint32_t *e_dispatch(uint64_t *orders, uint32_t x, uint32_t y, uint32_t z, uint32_t how) {
    uint32_t *const o = e_order(orders, 5); const uint32_t is[5] = {0xc0031500u, x, y, z, how | 5};
    memcpy(o, is, 20); return o;
}
__attribute__((used)) static uint64_t e_big(uint8_t *layer, uint8_t *list, uint32_t a, uint32_t b) {
    uint8_t *const block = layer + 0x1900;
    WRONG(a == 0 && b == 5);
    float *const to = ((float *(*)(uint8_t *, void *, uint32_t))(uintptr_t)(addr(G) + F_NUMBERS_AT))(list, block, 0);
    const float c[5] = {0.9f, 0.9f, -0.05f, -0.05f, -0.1665557f}; const uint32_t rest[3] = {0xb000u + 340, 0x40e66666, 0};
    const uint64_t numbers = addr(block);
    if (!to) return 0;
    memcpy(to, c, 20); memcpy(to + 5, rest, 12); memcpy(layer + SCENE_NUMBERS, &numbers, 8);
    ((void (*)(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t))(uintptr_t)(addr(G) + F_RUN_AT))(list, 120, 135, 1, 0);
    return 1;
}
__attribute__((naked)) static void e_big_and_out(void) { __asm__("call e_big\n leaq -0x28(%rbp), %rsp\n popq %rbx\n popq %r12\n popq %r13\n popq %r14\n popq %r15\n popq %rbp\n ret"); }
/* into the middle of the game's code that goes through a list, as it is there: the orders, the thing in r13, and what says how */
__attribute__((naked)) static void real_way(__attribute__((unused)) uint64_t *orders, __attribute__((unused)) const uint8_t *thing, __attribute__((unused)) const void *how, __attribute__((unused)) uint64_t at) {
    __asm__("pushq %rbp\n pushq %rbx\n pushq %r12\n pushq %r13\n pushq %r14\n pushq %r15\n subq $0x508, %rsp\n movq %rdi, 0x170(%rsp)\n movq %rsi, %r13\n movq %rdx, 0x4f0(%rsp)\n jmpq *%rcx");
}
__attribute__((naked)) static void e_way_out(void) { __asm__("addq $0x508, %rsp\n popq %r15\n popq %r14\n popq %r13\n popq %r12\n popq %rbx\n popq %rbp\n ret"); }
static void real_big_start(void) {
    void (*const set)(uint64_t *, uint32_t, const uint32_t *, uint32_t) = e_registers; uint32_t *(*const run)(uint64_t *, uint32_t, uint32_t, uint32_t, uint32_t) = e_dispatch;
    put64(SET_SLOT_AT, (uint64_t)(uintptr_t)set); put64(DISPATCH_SLOT_AT, (uint64_t)(uintptr_t)run);
    jump_to(F_SHARPEN_AT + 0x11, (void *)e_big_and_out); jump_to(DISPATCH_OUT_AT, (void *)e_way_out); jump_to(NEW_ROOM_AT, (void *)e_new); jump_to(NEW_PIECE_AT, (void *)e_piece);
    const uint64_t end = addr(real_programs[0]), node = addr(real_programs[1]); const uint32_t name = PROGRAM_SHARP;
    real_programs[0][NODE_NONE] = 1; memcpy(real_programs[0] + NODE_FIRST, &node, 8);
    memcpy(real_programs[1] + NODE_LESS, &end, 8); memcpy(real_programs[1] + NODE_MORE, &end, 8); memcpy(real_programs[1] + NODE_NAME, &name, 4); memcpy(real_programs[1] + NODE_PROGRAM, &node, 8);
    real_file[FILE_READY] = 1; memcpy(real_file + FILE_PROGRAMS, &end, 8);
    __atomic_store_n(&real_big_ready, true, __ATOMIC_RELEASE);
}
static void real_big(int i, uint32_t before) {
    static __thread uint8_t layer[0x1a00], list[0x4300], room[0x4000]; static __thread uint32_t orders[256];
    const uint64_t camera = CAMERA + (uint64_t)i * 0x1000, file = addr(real_file), at = addr(room), sharp = addr(real_programs[1]), bound = addr(real_node), first = e_piece(NULL, LIST_PIECE);
    const float edges[4] = {0, 0, 1920, 2160}; const uint32_t size = 0x20, much = sizeof room, piece = LIST_PIECE, one = 1;
    memset(list, 0, sizeof list); memset(layer, 0, sizeof layer);
    memcpy(layer + SCENE_CAMERA, &camera, 8); memcpy(layer + SCENE_PROGRAMS, &file, 8); memcpy(layer + SCENE_BIG, edges, 16); memcpy(layer + 0x1910, &size, 4); memcpy(layer + 0x191c, &one, 4);
    memcpy(list + 0x48, &at, 8); memcpy(list + 0x50, &much, 4); memcpy(list + LIST_THINGS, &first, 8); memcpy(list + 0x60, &piece, 4); memcpy(list + LIST_PIECES, &first, 8); memcpy(list + LIST_N, &one, 4);
    memcpy(list + LIST_PROGRAM, &sharp, 8); memcpy(list + 0xa0, &bound, 8); memcpy(list + 0xa8, &bound, 8);
    for (uint32_t k = 0; k < before; k++) ((void (*)(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t))(uintptr_t)(addr(G) + F_RUN_AT))(list, 1, 1, 1, 0);
    WRONG(((uint64_t(*)(uint8_t *, uint8_t *, uint32_t, uint32_t))(uintptr_t)(addr(G) + F_SHARPEN_AT))(layer, list, 0, 5) == 1);
    uint64_t *const queue = (uint64_t[4]){addr(orders), addr(orders + 256), addr(orders), addr(orders + 256)};
    static uint64_t how[8], b[8], c[4]; c[2] = 0x8040; b[5] = addr(c); how[2] = addr(b); const uint64_t way[8] = {[7] = addr(how)};
    uint32_t start[3] = {0, 0, 0}, here, n, parts = 0; float last = 0, numbers[8] = {0};
    memcpy(&here, list + LIST_COUNT, 4); memcpy(&n, list + LIST_N, 4);
    for (uint32_t k = 0; k < (n - 1) * LIST_PIECE + here; k++) {
        uint64_t things; memcpy(&things, list + LIST_PIECES + 8 * (k / LIST_PIECE), 8);
        const uint8_t *const thing = (const uint8_t *)(uintptr_t)((const uint64_t *)(uintptr_t)things)[k % LIST_PIECE];
        if (*thing == 0xc) { memcpy(numbers, thing + THING_NUMBERS, 32); continue; }
        WRONG(*thing == 0xa);
        real_way(queue, thing, way, addr(G) + DISPATCH_WAY_AT);
        int runs = 0; uint32_t x0 = 0, y0 = 0, x1 = 0, y1 = 0;
        for (const uint32_t *o = orders; o < (const uint32_t *)(uintptr_t)queue[2]; o += (o[0] >> 16 & 0x3fff) + 2) {
            if (o[0] >> 8 == 0xc00376) memcpy(start, o + 2, 12);
            else { runs++; WRONG(o[0] == 0xc0031500u && o[3] == 1 && (o[4] & ~4u) == 0x8041); x0 = o[4] & 4 ? 0 : start[0]; y0 = o[4] & 4 ? 0 : start[1]; x1 = o[1]; y1 = o[2]; }
        }
        WRONG(runs == 1 && !start[0] && !start[1] && !start[2]);
        queue[2] = queue[0];
        if (k < before) { WRONG(x0 == 0 && y0 == 0 && x1 == 1 && y1 == 1); continue; }
        if (!parts++) { WRONG(x0 == 0 && y0 == 0 && x1 == 120 && y1 == 135); continue; }
        WRONG(x0 > 5 && y0 > 5 && x0 + 12 < x1 && y0 + 12 < y1 && x1 < 115 && y1 < 130 && -numbers[4] > last && near(numbers[0], 0.9f)); /* a part, sharper than the one before */
        last = -numbers[4];
    }
    WRONG(parts == 1 || (parts == 5 && near(last, 0.2f) && i < 2));
    if (parts == 5) real_sharper++; else real_as_game++;
}
static void real_call(bool eyes) {
    static __thread unsigned times;
    real_shot(false);
    if (++times % 8 == 1) real_named(false); /* they run a script, and only one can at a time: not so often that the others have to wait */
    if (__atomic_load_n(&real_big_ready, __ATOMIC_ACQUIRE)) real_big((int)(times % 3), (times * 7) % 40);
    for (int k = 0; k < 24; k++) real_scene(k % 3, k / 3 & 1, k / 6 & 1, k < 12, eyes);
    float m[16], out[36];
    for (int i = 0; i < 3; i++) { /* the third camera is nobody's */
        const void *cam = (void *)(uintptr_t)(CAMERA + (uint64_t)i * 0x1000);
        const double y = 1 / tan(25 * M_PI / 180), x = y / 1.5, dx = i ? 0.895 / 2.789 : -0.895 / 2.789;
        const bool eye = eyes && i < 2;
        const unsigned before = real_drawing;
        WRONG(((float *(*)(float *, const void *))(uintptr_t)(addr(G) + F_PROJECTION_AT))(m, cam) == m);
        ((void (*)(const void *, const void *, float *))(uintptr_t)(addr(G) + F_MIRROR_AT))(G + 0x100, cam, out);
        real_calls++;
        if (!eyes && (before & 1 || before != real_drawing)) continue; /* it can be either */
        WRONG(m[11] == -1 && m[1] == 0 && out[16 + 11] == -1);
        WRONG(eye ? near(m[0], 2 / 2.789) && near(m[5], 2 / 2.6) && near(m[8], dx) && near(m[9], 0.2 / 2.6) : near(m[0], x) && near(m[5], y) && m[8] == 0 && m[9] == 0);
        WRONG(eye ? near(out[16], 2 / 2.789) && near(out[21], 2 / 2.6) && near(out[24], -dx) && near(out[25], 0.2 / 2.6) : near(out[16], x) && near(out[21], y) && out[24] == 0 && out[25] == 0);
    }
}
static void *real_other_thread(void *x) { (void)x; for (;;) { real_call(false); usleep(100); } return NULL; }
static void *real_drawer(void *x) { (void)x; for (int i = 0; i < 20; i++) real_call(true); return NULL; }
static void real_drawing_time(void) { /* between the scripts' BeginRendering and EndRendering */
    static int since;
    if (G[F_SCENE_AT] != 0xE9) { since = 0; return; }
    if (++since < 10 || !said_now()) return;
    if (!real_big_ready && G[F_SHARPEN_AT] == 0xE9) real_big_start();
    real_memory(true);
    real_controller();
    real_flashlight(true);
    real_shot(true);
    real_named(true);
    pthread_t t[3];
    for (int i = 0; i < 3; i++) pthread_create(&t[i], NULL, real_drawer, NULL);
    for (int i = 0; i < 3; i++) ((void (*)(uint64_t, void *))(uintptr_t)(addr(G) + F_GUI_DRAW_AT))(real_gui[i], (void *)77);
    for (int i = 0; i < 3; i++) pthread_join(t[i], NULL);
}
static void as_matrix(uint64_t at, uint64_t m) { /* a function that gives always the same one */
    uint8_t c[] = {0x48, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0xC5, 0xFC, 0x10, 0x00, 0xC5, 0xFC, 0x11, 0x07, 0xC5, 0xFC, 0x10, 0x40, 0x20, 0xC5, 0xFC, 0x11, 0x47, 0x20, 0x48, 0x89, 0xF8, 0xC3};
    memcpy(c + 2, &m, 8); memcpy(G + at, c, sizeof c);
}
static void real_functions(void) {
    static uint64_t guard = 0x1122334455667788ull; static float one[16] = {[0] = 1, [5] = 1, [10] = 1, [15] = 1};
    static float there[16] = {0.8f, 0, -0.6f, 0, 0, 1, 0, 0, 0.6f, 0, 0.8f, 0, 4, 5, 6, 1};
    put64(0x678ec60, addr(&guard)); /* imports that they use: the stack's guard, tanf and memcpy */
    float (*const tangent)(float) = tanf; put64(0x678f490, (uint64_t)(uintptr_t)tangent);
    void *(*const copy)(void *, const void *, size_t) = memcpy; put64(0x678f478, (uint64_t)(uintptr_t)copy);
    as_matrix(0x1f39480, addr(one)); as_matrix(0x1ef7df0, addr(there)); /* the places of transforms and joints */
    jump_to(0x1ef7140, (void *)e_nothing); /* the cameras have no other components */
    real_kind[3] = (uint64_t)(uintptr_t)e_kind; put64(0xad6bef8, addr(real_type));
    real_node[1][0] = addr(real_kind); /* what the layer of a scene hangs from. The other one is of no known kind, so the layer is not in use */
    static uint64_t no_kind[4], none[8]; none[1] = 1ull << 47; no_kind[3] = (uint64_t)(uintptr_t)e_other_kind; real_node[0][0] = addr(no_kind); real_other = none;
    for (int i = 0; i < N_REAL; i++) memcpy(real_head[i], G + real_at[i], 8);
    static const uint64_t locks[] = {0x5a153a0, 0x5a15370, 0x5a15400, 0x5a15410};
    for (int i = 0; i < 4; i++) jump_to(locks[i], (void *)e_nothing);
    real_table = mmap(NULL, TABLE_KEYS + 16 * TABLE_PLACES, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memcpy(real_memory_heap + HEAP_TABLE, &real_table, 8);
    for (int i = 0; i < TABLE_PLACES; i++) ((uint64_t *)(void *)(real_table + TABLE_KEYS))[i] = 0xffffffff;
    for (int i = 0; i < 300; i++) { real_calls++; real_memory(false); }
    /* a joint for each camera */
    uint8_t *c = mmap((void *)CAMERA, 0x4000, 3, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    uint64_t *object = calloc(64, 8), *transform = calloc(64, 8), *joints = calloc(16, 8), v = addr(object);
    object[3] = addr(transform); transform[0xd0 / 8] = addr(joints); joints[3] = 1ull << 32; joints[4] = addr(joints + 8);
    memcpy(G + 0x110, &v, 8); /* the mirror: only its object is used */
    static const float lens[] = {0.05f, 900, 50, 1.5f};
    static uint64_t somebody[8], what_it_does[0x20]; /* its kind, and what those can do: the function that says which one it is */
    what_it_does[0xd0 / 8] = (uint64_t)(uintptr_t)e_not_the_player; somebody[2] = addr(what_it_does);
    for (int i = 0; i < 2; i++) { const uint64_t kind = addr(somebody + 4); memcpy(c + 0x3000 + i * 0x800, &kind, 8); }
    real_flashlight(false);
    /* a way into the game's call for a shot, and out after it: sub rsp, 8; jmp to it; add rsp, 8; ret */
    static const uint8_t out_and_in[] = {0x48, 0x83, 0xC4, 8, 0xC3, 0x48, 0x83, 0xEC, 8, 0xEB, (uint8_t)-16};
    memcpy(G + FIRE_FROM, out_and_in, sizeof out_and_in); memcpy(G + FLASH_FROM, out_and_in, sizeof out_and_in); memcpy(G + NO_MUZZLE_AT, real_muzzle, 64);
    for (int i = 0; i < 3; i++) { uint8_t *k = c + i * 0x1000; memcpy(k + 0x10, &v, 8); memcpy(k + 0x30, lens, 8); memcpy(k + 0x38, lens + 2, 4); k[0x40] = 1; memcpy(k + 0x44, lens + 3, 4); }
    /* the drawing keeps its first eight bytes; then it is ours */
    static const uint8_t undo[5] = {0x41, 0x5E, 0x41, 0x5F, 0x5D}; void *draw = (void *)e_draw;
    uint8_t rest[17]; memcpy(rest, undo, 5); rest[5] = 0x48; rest[6] = 0xB8; memcpy(rest + 7, &draw, 8); rest[15] = 0xFF; rest[16] = 0xE0;
    memcpy(G + F_GUI_DRAW_AT + 8, rest, sizeof rest);
    draw = (void *)e_input; memcpy(rest + 7, &draw, 8); /* the same for the controller */
    memcpy(G + F_INPUT_AT + 8, rest, sizeof rest);
    const uint64_t pad = addr(real_pad); memcpy(real_unit + UNIT_PAD, &pad, 8);
    for (int i = 0; i < 3; i++) {
        uint8_t *gui = calloc(1, 0x400), *view = calloc(1, 0x400); const uint32_t outputs = 1; const float size[2] = {1920, 1080}; const uint64_t p = addr(view), texture = i == 2;
        memcpy(gui + GUI_OBJECT, &v, 8); memcpy(gui + GUI_VIEW, &p, 8); memcpy(gui + GUI_OUTPUTS, &outputs, 4); memcpy(gui + GUI_TARGET, &texture, 8);
        view[VIEW_DEPTH_TEST] = 1; memcpy(view + VIEW_SIZE, size, 8);
        real_gui[i] = addr(gui);
    }
    pthread_t t; pthread_create(&t, NULL, real_other_thread, NULL);
}
static bool real_restored(void) { for (int i = 0; G && real_gui[0] && i < N_REAL; i++) if (memcmp(real_head[i], G + real_at[i], 8)) return false; return true; }

static void e_stage(void *e) { /* the game's own part of each stage */
    const long k = ((uint8_t *)e - real_entries) / 0xD0;
    real_stages++;
    if (!real_gui[0]) return;
    if (k == 40 + 6 * 7) real_drawing_time();
}

static size_t file_into(const char *name, void *to, size_t from, size_t most) {
    FILE *f = fopen(name, "rb");
    if (!f) return 0;
    fseek(f, (long)from, SEEK_SET);
    const size_t n = fread(to, 1, most, f);
    fclose(f);
    return n;
}
static void real_game(uint8_t *g, size_t room, const char *dir) {
    char name[600]; const struct dirent *e; unsigned long at; int segments = 0;
    G = g;
    DIR *d = opendir(dir);
    while (d && (e = readdir(d)))
        if (sscanf(e->d_name, "seg%lx.bin", &at) == 1 && at < room) { snprintf(name, sizeof name, "%s/%s", dir, e->d_name); segments += file_into(name, g + at, 0, room - at) > 0; }
    if (d) closedir(d);
    uint64_t rela = 0, bytes = 0, dyn = 0xc289eb0;
    for (; get64(dyn); dyn += 16) { if (get64(dyn) == 7) rela = get64(dyn + 8); if (get64(dyn) == 8) bytes = get64(dyn + 8); }
    for (uint64_t r = rela; r < rela + bytes; r += 24) if (get64(r + 8) == 8) put64(get64(r), addr(g) + get64(r + 16));
    /* the types, as they are in memory: pointers to themselves and to the game's functions */
    uint64_t head[8] = {0};
    snprintf(name, sizeof name, "%s/tdb_viva.bin", dir);
    if (segments < 4 || file_into(name, head, 0, 64) != 64 || memcmp(head, "RE2VIVA1", 8) || file_into(name, g + TDB_AT, 64, head[3]) != head[3]) { puts("GAME: files missing"); _exit(97); }
    for (unsigned o = 0x58; o <= 0xE0; o += 8) { const uint64_t v = get64(TDB_AT + o); if (v >= head[2] && v < head[2] + head[3]) put64(TDB_AT + o, v - head[2] + TDB_AT + addr(g)); }
    const uint64_t methods = get64(TDB_AT + 0x70) - addr(g), types = get64(TDB_AT + 0x60) - addr(g);
    for (uint32_t i = 0; i < N_METHODS; i++) { const uint64_t p = methods + i * 16ull + 8, v = get64(p); if (v) put64(p, v - head[1] + addr(g)); }
    for (uint32_t i = 0; i < N_TYPES; i++) put64(types + i * 0x50ull + 0x48, 0);
    put64(SLOT_AT, 0);
    /* the engine */
    jump_to(F_ADDREF_AT, (void *)e_ref); jump_to(F_RELEASE_AT, (void *)e_release); jump_to(F_CONTEXT_AT, (void *)e_context);
    jump_to(F_FRAME_AT, (void *)e_begin); jump_to(F_FRAME_END_AT, (void *)e_end); jump_to(F_LOCALS_AT, (void *)e_locals); jump_to(UPDATE_AT + 0x40, (void *)e_stage);
    real_ctx[0x50 / 8] = addr(real_frame); real_ctx[0x60 / 8] = addr(real_heap);
    uint8_t *app = calloc(1, 0x40000);
    real_entries = app + 0x6F8;
    put64(G_APP_AT, addr(app)); put64(G_VM_AT, 0x51D);
    static const char *const stage[] = {"UpdateBehavior", "UpdateMotion", "UpdateConstraintsBegin", "LateUpdateBehavior", "UpdateJointExpression", "BeginRendering", "EndRendering"};
    for (int i = 0; i < 7; i++) {
        uint8_t *to = real_entries + (40 + i * 7) * 0xD0; const size_t n = strlen(stage[i]) + 1; uint64_t v = addr(g) + UPDATE_AT + 0x40, s = 0;
        for (uint8_t *p = g + NAMES_AT; p < g + NAMES_END && !s; p++) if (!p[-1] && !memcmp(p, stage[i], n)) s = addr(p);
        if (!s) real_bad++;
        memcpy(to + 8, &v, 8); memcpy(to + 0x18, &s, 8);
    }
    real_names();
}
static void real_stages_run(void) {
    for (int i = 0; i < 7; i++) {
        uint8_t *e = real_entries + (40 + i * 7) * 0xD0; void (*f)(void *);
        memcpy(&f, e + 8, 8);
        if (i == 5) real_drawing++;
        f(e);
    }
    real_drawing++;
}
