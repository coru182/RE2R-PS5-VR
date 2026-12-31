// SPDX-License-Identifier: GPL-3.0-or-later
/* What makes the picture of an eye big again, for tests/scene.c: the game's lists, what goes through them, the system's orders for the GPU and
 * the GPU. core/gaze.c adds things to the lists; here is what each square of the picture ends up with. tests/real.h does it with the game's own
 * functions. */
enum { S_THINGS = 4096, S_LIST = 0x4300, S_SIDE = 160 };
static struct {
    uint8_t list[S_LIST], layer[2][0x1800], room[S_THINGS][0x40], block[2][0x40]; /* block: the numbers of each eye */
    uint64_t pieces[LIST_KEPT][LIST_PIECE];
    uint32_t used, n;             /* things ever written, and in this list */
    uint32_t orders[4096];
    uint64_t where[7];            /* the orders' own */
    struct { float is[8]; int times; } square[2][S_SIDE][S_SIDE];
    uint32_t start[3], w, h, runs, most, extra, from_0;
    int eye, system, before, broken;
    bool plain, refuse, elsewhere;
} sharp __attribute__((aligned(64)));
static HookSlot sharp_slots[2]; /* the one that tells the GPU, and the one that makes it big */
static int n_sharp;
static uint64_t sharp_program(uint32_t name) { return scene_program(sharp.layer[0], name); }
static uint8_t *sharp_thing(uint8_t *list, uint32_t what, uint32_t size) { /* as the game writes them: the room is used again, with what it had */
    uint32_t n = 0, k = 0;
    memcpy(&n, list + LIST_COUNT, 4);
    memcpy(&k, list + LIST_N, 4);
    if (sharp.refuse && sharp.n > 20)
        return NULL;
    if (n == LIST_PIECE || !k) {
        const uint64_t *const piece = sharp.pieces[k % LIST_KEPT];
        memcpy(list + LIST_THINGS, &piece, 8);
        memcpy(list + LIST_PIECES + 8 * (k % LIST_KEPT), &piece, 8);
        k++;
        memcpy(list + LIST_N, &k, 4);
        n = 0;
    }
    uint8_t *const t = sharp.room[sharp.used++ % 256];
    const uint32_t head = size / 16 << 8 | what;
    const uint64_t is = (uintptr_t)t;
    memcpy(t, &head, 4);
    memcpy(&sharp.pieces[(k - 1) % LIST_KEPT][n++], &is, 8);
    memcpy(list + LIST_COUNT, &n, 4);
    sharp.n++;
    return t;
}
static void *game_numbers(uint8_t *list, void *block, uint32_t zero) {
    uint8_t *const t = sharp_thing(list, 0xc, 0x40);
    const uint64_t is = (uintptr_t)block;
    problems += zero != 0;
    if (!t)
        return NULL;
    memcpy(t + THING_WHAT, &is, 8);
    return t + THING_NUMBERS;
}
static void game_run(uint8_t *list, uint32_t x, uint32_t y, uint32_t z, uint32_t flag) {
    uint8_t *const t = sharp_thing(list, 0xa, 0x30);
    if (!t)
        return;
    const uint64_t rows = (uint64_t)flag << 42 | (uint64_t)z << 21 | y;
    memcpy(t + THING_WHAT, list + LIST_PROGRAM, 8);
    memcpy(t + THING_COLUMNS, &x, 4);
    memcpy(t + THING_COLUMNS + 4, &rows, 6);
}
static uint64_t game_make_big(uint8_t *layer, uint8_t *list, uint32_t a, uint32_t b) {
    float e[4];
    memcpy(e, layer + SCENE_BIG, 16);
    const float w = e[2] - e[0], h = e[3] - e[1], in_w = 0.9f * w, in_h = 0.9f * h, is = -1 / (8 - 3 * 0.666f);
    const uint64_t program = sharp_program(sharp.plain ? PROGRAM_PLAIN : PROGRAM_SHARP), block = (uintptr_t)sharp.block[sharp.eye];
    problems += a != 0 || b != (uint32_t)sharp.eye;
    for (int i = 0; i < sharp.before; i++) /* something else that goes before in the same list */
        game_run(list, 7, 7, 1, 1);
    memcpy(list + LIST_PROGRAM, &program, 8);
    memcpy(layer + SCENE_NUMBERS, &block, 8);
    if (!sharp.plain) {
        const float c[5] = {in_w / w, in_h / h, 0.5f * in_w / w - 0.5f, 0.5f * in_h / h - 0.5f, sharp.broken == 1 ? -0.3f : is};
        const uint32_t half = 0x8000u | 12 << 10 | (uint32_t)((-is * 8 - 1) * 1024), rest[3] = {sharp.broken == 2 ? half + 40 : half, 0x40e66666, 0};
        uint8_t *const to = game_numbers(list, sharp.block[sharp.eye], 0);
        memcpy(to, c, 20);
        memcpy(to + 20, rest, 12);
        if (sharp.broken == 3)
            game_run(list, 1, 1, 1, 0);
    }
    game_run(list, ((uint32_t)w + 15) >> 4, ((uint32_t)h + 15) >> 4, 1, 0);
    return 1;
}
/* the system: puts an order in the list of the GPU */
static uint32_t *order(uint64_t *where, uint32_t n) {
    uint32_t *const at = (uint32_t *)(uintptr_t)where[2];
    where[2] += 4 * n;
    problems += where[2] > where[1];
    return at;
}
static void game_registers(uint64_t *where, uint32_t first, const uint32_t *v, uint32_t n) {
    uint32_t *const o = order(where, n + 2);
    o[0] = 0xc0007600u | n << 16;
    o[1] = first;
    memcpy(o + 2, v, 4 * n);
}
static uint32_t *game_dispatch(uint64_t *where, uint32_t x, uint32_t y, uint32_t z, uint32_t how) {
    static const uint32_t none[3] = {0, 0, 0};
    if (sharp.system == 2) /* it says where to begin by itself */
        game_registers(where, START_REGISTER, none, 3);
    uint32_t *const o = order(where, 5);
    o[0] = 0xc0031500u;
    o[1] = x;
    o[2] = y;
    o[3] = z;
    o[4] = how | 1 | (sharp.system == 1 ? 4u : 0);
    return o;
}
/* the thread that goes through the lists, with each thing in r13 */
__attribute__((naked, noinline)) static void *tell_gpu(void *f, uint64_t *where, uint32_t x, uint32_t y, uint32_t z, uint32_t how, const uint8_t *t) {
    __asm__("pushq %r13\n movq 16(%rsp), %r13\n movq %rdi, %rax\n movq %rsi, %rdi\n movl %edx, %esi\n movl %ecx, %edx\n movl %r8d, %ecx\n movl %r9d, %r8d\n callq *%rax\n"
            ".globl told_gpu\n told_gpu: popq %r13\n ret");
}
__attribute__((naked, noinline)) static void *tell_other(void *f, uint64_t *where, uint32_t x, uint32_t y, uint32_t z, uint32_t how) { /* another place that does it: r13 is anything */
    __asm__("pushq %r13\n movq $24, %r13\n movq %rdi, %rax\n movq %rsi, %rdi\n movl %edx, %esi\n movl %ecx, %edx\n movl %r8d, %ecx\n movl %r9d, %r8d\n callq *%rax\n popq %r13\n ret");
}
extern uint8_t told_gpu[];
static void gpu(const float *numbers, uint64_t program) {
    const uint32_t *o = sharp.orders, *const end = (const uint32_t *)(uintptr_t)sharp.where[2];
    for (; o < end; o += (o[0] >> 16 & 0x3fff) + 2) {
        if ((o[0] >> 8 & 0xff) == 0x76 && o[1] == START_REGISTER)
            memcpy(sharp.start, o + 2, 12);
        if ((o[0] >> 8 & 0xff) != 0x15)
            continue;
        const bool from_0 = o[4] & 4;
        const uint32_t x0 = from_0 ? 0 : sharp.start[0], y0 = from_0 ? 0 : sharp.start[1];
        problems += !from_0 && sharp.start[2];
        if (program != sharp_program(PROGRAM_SHARP)) { /* any other program has to begin at the first square */
            problems += x0 || y0;
            continue;
        }
        problems += o[1] <= x0 || o[2] <= y0 || o[1] > (sharp.w + 15) / 16 || o[2] > (sharp.h + 15) / 16 || o[3] != 1;
        sharp.runs++;
        for (uint32_t y = y0; y < o[2] && y < S_SIDE; y++)
            for (uint32_t x = x0; x < o[1] && x < S_SIDE; x++) {
                memcpy(sharp.square[sharp.eye][y][x].is, numbers, 32);
                sharp.square[sharp.eye][y][x].times++;
                sharp.extra++;
            }
    }
    sharp.where[2] = (uintptr_t)sharp.orders;
}
/* big(eye, camera, width, height, {before, plain, system, broken, refuse, elsewhere, mirror}) -> how many times the program ran, how many squares, and whether the next one begins at the first square */
static int l_big(lua_State *L) {
    const int eye = (int)luaL_checkinteger(L, 1) - 1;
    const uint64_t camera = (uint64_t)luaL_checkinteger(L, 2);
    const uint8_t *const file = program_file;
    uint8_t *const layer = sharp.layer[eye];
    uint32_t k = 0, count;
    float edges[4] = {0, 0, (float)luaL_checknumber(L, 3), (float)luaL_checknumber(L, 4)};
    const char *const names[] = {"before", "plain", "system", "broken", "refuse", "elsewhere", "mirror"};
    int v[7];
    for (int i = 0; i < 7; i++) {
        lua_getfield(L, 5, names[i]);
        v[i] = (int)lua_tointeger(L, -1);
        lua_pop(L, 1);
    }
    const uint64_t mirror = (uint64_t)v[6];
    sharp.eye = eye; sharp.before = v[0]; sharp.plain = v[1]; sharp.system = v[2]; sharp.broken = v[3]; sharp.refuse = v[4]; sharp.elsewhere = v[5];
    sharp.w = (uint32_t)edges[2]; sharp.h = (uint32_t)edges[3];
    sharp.runs = sharp.extra = sharp.n = 0;
    memset(sharp.square[eye], 0, sizeof sharp.square[eye]);
    memcpy(layer + SCENE_CAMERA, &camera, 8);
    memcpy(layer + SCENE_MIRROR, &mirror, 8);
    memcpy(sharp.layer[0] + SCENE_PROGRAMS, &file, 8);
    memcpy(layer + SCENE_PROGRAMS, &file, 8);
    memcpy(layer + SCENE_BIG, edges, 16);
    memset(sharp.list, 0, sizeof sharp.list);
    sharp.where[0] = sharp.where[2] = (uintptr_t)sharp.orders;
    sharp.where[1] = sharp.where[3] = (uintptr_t)(sharp.orders + 4096);
    uint64_t (*const make)(uint8_t *, uint8_t *, uint32_t, uint32_t) = sharp_slots[1].state == H_ACTIVE ? (uint64_t(*)(uint8_t *, uint8_t *, uint32_t, uint32_t))(uintptr_t)sharp_slots[1].entry : game_make_big;
    problems += make(layer, sharp.list, 0, (uint32_t)eye) != 1;
    const float *numbers = NULL;
    memcpy(&count, sharp.list + LIST_N, 4);
    void *const f = sharp_slots[0].state == H_ACTIVE ? (void *)(uintptr_t)sharp_slots[0].entry : (void *)game_dispatch;
    for (k = 0; k < sharp.n; k++) {
        const uint8_t *const t = (const uint8_t *)(uintptr_t)sharp.pieces[k / LIST_PIECE % LIST_KEPT][k % LIST_PIECE];
        uint64_t what, rows;
        uint32_t x;
        memcpy(&what, t + THING_WHAT, 8);
        memcpy(&x, t + THING_COLUMNS, 4);
        rows = 0;
        memcpy(&rows, t + THING_COLUMNS + 4, 6);
        if (t[0] == 0xc) {
            numbers = (const float *)(const void *)(t + THING_NUMBERS);
            continue;
        }
        const uint32_t columns = x & 0x1fffff, down = rows & 0x1fffff, deep = rows >> 21 & 0x1fffff;
        if (k % 3 == 0) { /* the game tells it other things in between */
            tell_other(f, sharp.where, 3, 3, 1, 0x40);
            gpu(NULL, 0);
        }
        uint32_t *const o = sharp.elsewhere ? tell_other(f, sharp.where, columns, down, deep, 0x8040) : tell_gpu(f, sharp.where, columns, down, deep, 0x8040, t);
        problems += o < sharp.orders || o >= (uint32_t *)(uintptr_t)sharp.where[2];
        gpu(numbers, what);
    }
    (void)count;
    lua_pushinteger(L, sharp.runs);
    lua_pushinteger(L, sharp.extra);
    lua_pushboolean(L, !sharp.start[0] && !sharp.start[1]);
    return 3;
}
static int l_square(lua_State *L) { /* square(eye, x, y), in pixels -> how sharp it is, from where in the smaller picture it comes, how many times it was made and whether both ways of saying how sharp it is are the same */
    const int eye = (int)luaL_checkinteger(L, 1) - 1;
    const double x = luaL_checknumber(L, 2), y = luaL_checknumber(L, 3);
    const int i = (int)x / 16, j = (int)y / 16;
    if (x < 0 || y < 0 || i >= S_SIDE || j >= S_SIDE)
        return 0;
    const float *const is = sharp.square[eye][j][i].is;
    uint32_t half;
    memcpy(&half, is + 5, 4);
    lua_pushnumber(L, (double)-is[4]);
    lua_pushnumber(L, x * (double)is[0] + (double)is[2]);
    lua_pushnumber(L, y * (double)is[1] + (double)is[3]);
    lua_pushinteger(L, sharp.square[eye][j][i].times);
    lua_pushboolean(L, half >> 15 == 1 && fabs((1 + (half & 1023) / 1024.0) / 8 + (double)is[4]) < 0.0002);
    return 5;
}
static int l_sharp_hooks(lua_State *L) { /* sharp_hooks(state) of those that were asked for and nobody has answered; how many there are */
    for (int i = 0; i < n_sharp; i++)
        if (sharp_slots[i].state == H_ASKED)
            sharp_slots[i].state = (uint32_t)luaL_checkinteger(L, 1);
    lua_pushinteger(L, n_sharp);
    return 1;
}
static int l_look(lua_State *L) { /* look(right, up): where the headset sees that the player looks, as tangents. Nothing: it does not see the eyes. false: it cannot */
    V->link.eyes = lua_isboolean(L, 1) ? EYES_NONE : EYES_ON;
    if (lua_isnumber(L, 1)) {
        const float at[2] = {(float)lua_tonumber(L, 1), (float)lua_tonumber(L, 2)};
        memcpy((void *)&V->link.gaze, at, 8);
        V->link.gazed = clock_us();
    }
    lua_pushboolean(L, V->link.follow && clock_us() - V->link.follow < 200000);
    return 1;
}
static void sharp_open(void) { /* where the game has them: anywhere */
    A->its.numbers = (uintptr_t)game_numbers - A->base;
    A->its.run = (uintptr_t)game_run - A->base;
    A->its.registers = (uintptr_t)game_registers - A->base;
    A->its.dispatch_from = (uintptr_t)told_gpu - A->base;
}
static HookSlot *sharp_own(uint64_t fn, void *entry) {
    if (fn != (n_sharp ? F_SHARPEN_AT : F_DISPATCH_AT) || n_sharp == 2)
        problems++;
    HookSlot *const s = &sharp_slots[n_sharp];
    s->entry = (uintptr_t)entry;
    s->tramp = n_sharp++ ? (uintptr_t)game_make_big : (uintptr_t)game_dispatch;
    s->state = H_ASKED;
    return s;
}
