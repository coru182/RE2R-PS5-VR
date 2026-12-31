// SPDX-License-Identifier: GPL-3.0-or-later
/* A gun with a tube on top, for core/glass.c: made up, in memory as the game leaves its own ones. model(o) gives the address of the model.
 * o: sides, of what is round; levels, of detail; wide, its triangles are in 32 bits; glass, how the panes are:
 *   "sunk"    each one a bit inside of the tube, with its own vertices
 *   "one"     with the vertices of the tube
 *   "flush"   at the very end of it, touching the rim
 *   "halves"  each one in two pieces that only touch each other
 *   "dome"    not flat
 *   "rings"   a round one with another one around
 *   "inner"   and there is a wall inside of the tube that is wider than they are
 *   "back"    only the one at the back
 *   "big"     as wide as the glass of nothing that goes on a gun
 *   "none"
 * apart: the panes are painted with something else than the rest, and are a part of their own.
 * model_state(address) says how many triangles of glass it has, how many of them are not drawn any more, how many of the others are not, and
 * in the first level how many lines of sight, of 100, get to the other side. */
enum { V_MOST = 20000, T_MOST = 30000, LEVELS = 4 };
typedef struct { float p[3]; } Spot;
static struct Fake {
    uint8_t res[0x200], both[2][0x80], *file;
    Spot *v;
    uint32_t n_v, n_t, wide, first[LEVELS + 1];
    uint32_t t[T_MOST][3], from[T_MOST]; /* the vertices of each triangle, and the first one of its part */
    bool glass[T_MOST];
    void *indices;
} *fake;
static uint32_t dot(float x, float y, float z) {
    fake->v[fake->n_v] = (Spot){{x, y, z}};
    return fake->n_v++;
}
static void face(uint32_t a, uint32_t b, uint32_t c, bool glass) {
    fake->t[fake->n_t][0] = a, fake->t[fake->n_t][1] = b, fake->t[fake->n_t][2] = c;
    fake->glass[fake->n_t++] = glass;
}
#define SIGHT_Y 0.19f
static uint32_t circle(int sides, float x, float y, float r, float z, int from, int to) { /* some of its vertices */
    const uint32_t first = fake->n_v;
    for (int i = from; i <= to; i++)
        dot(x + r * cosf(6.2831853f * (float)i / (float)sides), y + r * sinf(6.2831853f * (float)i / (float)sides), z);
    return first;
}
static void band(uint32_t a, uint32_t b, int sides, bool turned, bool glass) { /* between two circles */
    for (uint32_t i = 0; i < (uint32_t)sides; i++) {
        const uint32_t j = (i + 1) % (uint32_t)sides;
        face(a + i, turned ? b + i : a + j, turned ? a + j : b + i, glass);
        face(a + j, turned ? b + i : b + j, turned ? b + j : b + i, glass);
    }
}
static void fill(uint32_t a, int corners, bool front, bool glass) { /* from side to side, without a vertex in the middle */
    for (int lo = 0, hi = corners - 1; hi - lo > 1;) {
        const uint32_t p = a + (uint32_t)lo, q = a + (uint32_t)hi, r = (lo + hi) & 1 ? a + (uint32_t)++lo : a + (uint32_t)--hi;
        const Spot *const v = fake->v;
        const float up = (v[q].p[0] - v[p].p[0]) * (v[r].p[1] - v[p].p[1]) - (v[q].p[1] - v[p].p[1]) * (v[r].p[0] - v[p].p[0]);
        face(p, (up > 0) == front ? q : r, (up > 0) == front ? r : q, glass);
    }
}
static void pane_at(const char *how, int sides, float z, float r, bool front, uint32_t rim) { /* rim: the end of the tube's inner side */
    const float out = front ? 1 : -1;
    if (!strcmp(how, "one"))
        fill(rim, sides, front, true);
    else if (!strcmp(how, "halves"))
        for (int k = 0; k < 2; k++)
            fill(circle(sides, 0, SIGHT_Y, r, z, k * sides / 2, (k + 1) * sides / 2), sides / 2 + 1, front, true);
    else if (!strcmp(how, "dome")) {
        const uint32_t a = circle(sides, 0, SIGHT_Y, r, z, 0, sides - 1), b = circle(sides, 0, SIGHT_Y, r * 0.5f, z + out * 0.0015f, 0, sides - 1), c = dot(0, SIGHT_Y, z + out * 0.002f);
        band(a, b, sides, !front, true);
        for (uint32_t i = 0; i < (uint32_t)sides; i++)
            face(c, b + (front ? i : (i + 1) % (uint32_t)sides), b + (front ? (i + 1) % (uint32_t)sides : i), true);
    } else if (!strcmp(how, "rings")) {
        fill(circle(sides, 0, SIGHT_Y, r * 0.55f, z, 0, sides - 1), sides, front, true);
        band(circle(sides, 0, SIGHT_Y, r, z, 0, sides - 1), circle(sides, 0, SIGHT_Y, r * 0.55f, z, 0, sides - 1), sides, !front, true);
    } else
        fill(circle(sides, 0, SIGHT_Y, r, z, 0, sides - 1), sides, front, true);
}
static void tube(const char *how, int sides, int level) { /* from afar it is not exactly the same */
    const float by = 0.0007f * (float)level, wide = strcmp(how, "big") ? 1 : 3;
    const float outer = 0.021f * wide, inner = 0.016f * wide + by, back = 0.02f - by, front = 0.11f + by, deep = strcmp(how, "flush") ? 0.005f : 0;
    band(circle(sides, 0, SIGHT_Y, outer, back, 0, sides - 1), circle(sides, 0, SIGHT_Y, outer, front, 0, sides - 1), sides, false, false);
    for (int k = 0; k < 2; k++) {
        const float z = k ? front : back, in = k ? front - deep : back + deep;
        const uint32_t rim = circle(sides, 0, SIGHT_Y, inner, z, 0, sides - 1), end = circle(sides, 0, SIGHT_Y, inner, in, 0, sides - 1);
        band(circle(sides, 0, SIGHT_Y, outer, z, 0, sides - 1), rim, sides, !k, false);
        if (deep > 0)
            band(rim, end, sides, !k, false);
        if (strcmp(how, "none") && !(k && !strcmp(how, "back")))
            pane_at(how, sides, in, inner, k, end);
    }
    if (!strcmp(how, "inner"))
        for (int k = 0; k < 2; k++)
            fill(circle(sides, 0, SIGHT_Y, outer * 0.95f, 0.06f, 0, sides - 1), sides, k, true);
}
static void box_of(float x, float y, float z, float w, float h, float l) { /* its middle and its halves */
    uint32_t c[8];
    static const uint8_t f[12][3] = {{0, 2, 1}, {1, 2, 3}, {4, 5, 6}, {5, 7, 6}, {0, 1, 4}, {1, 5, 4}, {2, 6, 3}, {3, 6, 7}, {0, 4, 2}, {2, 4, 6}, {1, 3, 5}, {3, 7, 5}};
    for (int i = 0; i < 8; i++)
        c[i] = dot(x + (i & 1 ? w : -w), y + (i & 2 ? h : -h), z + (i & 4 ? l : -l));
    for (int i = 0; i < 12; i++)
        face(c[f[i][0]], c[f[i][1]], c[f[i][2]], false);
}
static void rest(int sides) { /* of the gun: what is under the barrel, and what is over it and is not a glass */
    box_of(0, 0.08f, 0.15f, 0.02f, 0.045f, 0.29f);
    box_of(0, 0.155f, 0.06f, 0.006f, 0.02f, 0.03f);                                             /* holds the sight */
    fill(circle(sides, 0, 0.10f, 0.03f, -0.15f, 0, sides - 1), sides, false, false);            /* the end of the stock: a round one, but low */
    for (int k = 0; k < 2; k++) {
        fill(circle(6, 0.017f, 0.165f, 0.003f, 0.04f + 0.01f * (float)k, 0, 5), 6, k, false);   /* a screw */
        fill(circle(6, 0.008f, 0.16f, 0.003f, 0.04f + 0.01f * (float)k, 0, 5), 6, k, false);    /* and one that is over the barrel */
        fill(circle(sides, 0.03f, SIGHT_Y, 0.008f, 0.06f + 0.01f * (float)k, 0, sides - 1), sides, k, false); /* a knob: round, and to a side */
    }
    band(circle(sides, 0, 0.165f, 0.012f, 0.4f, 0, sides - 1), circle(sides, 0, 0.165f, 0.009f, 0.4f, 0, sides - 1), sides, true, false); /* the front sight: a ring */
}
static void glass_last(uint32_t from) { /* of the triangles from that one on */
    for (uint32_t i = from, to = from; i < fake->n_t; i++)
        if (!fake->glass[i]) {
            const uint32_t t[3] = {fake->t[i][0], fake->t[i][1], fake->t[i][2]};
            for (uint32_t k = i; k > to; k--)
                memcpy(fake->t[k], fake->t[k - 1], sizeof t), fake->glass[k] = fake->glass[k - 1];
            memcpy(fake->t[to], t, sizeof t), fake->glass[to++] = false;
        }
}
static void put8(uint8_t *at, uint64_t v) { memcpy(at, &v, 8); }
static void put4(uint8_t *at, uint64_t v) { memcpy(at, &v, 4); }
static void put2(uint8_t *at, uint64_t v) { memcpy(at, &v, 2); }
static int l_model(lua_State *L) {
    static const char *const names[] = {"sides", "levels"};
    int number[2] = {16, 3};
    for (int i = 0; i < 2; i++, lua_pop(L, 1))
        if (lua_getfield(L, 1, names[i]) == LUA_TNUMBER)
            number[i] = (int)lua_tointeger(L, -1);
    lua_getfield(L, 1, "apart");
    const bool apart = lua_toboolean(L, -1);
    lua_getfield(L, 1, "wide");
    lua_getfield(L, 1, "glass");
    const char *const how = luaL_optstring(L, -1, "sunk");
    fake = calloc(1, sizeof *fake);
    fake->v = aligned_alloc(16, V_MOST * sizeof(Spot));
    fake->wide = lua_toboolean(L, -2) ? 4 : 2;
    const int levels = number[1];
    fake->file = aligned_alloc(16, 0x1000);
    memset(fake->file, 0, 0x1000);
    uint32_t parts[LEVELS][3], from[LEVELS][3];
    for (int l = 0; l < levels; l++) {
        const int sides = number[0] - 4 * l;
        from[l][0] = fake->n_v, parts[l][0] = fake->n_t;
        rest(sides);
        from[l][1] = fake->n_v, parts[l][1] = fake->n_t;
        tube(how, sides, l);
        fake->first[l + 1] = parts[l][2] = fake->n_t, from[l][2] = from[l][1];
        if (apart) {
            glass_last(parts[l][1]);
            for (parts[l][2] = parts[l][1]; parts[l][2] < fake->n_t && !fake->glass[parts[l][2]]; parts[l][2]++)
                ;
        }
        for (uint32_t i = parts[l][0]; i < fake->n_t; i++)
            fake->from[i] = from[l][i >= parts[l][1]];
    }
    /* the triangles, each one with the vertices of its part */
    fake->indices = aligned_alloc(16, (T_MOST + 1) * 12);
    for (uint32_t i = 0; i < fake->n_t; i++)
        for (uint32_t k = 0; k < 3; k++) {
            const uint32_t v = fake->t[i][k] - fake->from[i];
            memcpy((uint8_t *)fake->indices + (3 * i + k) * fake->wide, &v, fake->wide);
        }
    uint8_t *const f = fake->file;
    const uint64_t F = (uintptr_t)f, table = A->base + VERTICES_KIND, other = A->base + INDICES_KIND;
    put4(f, FILE_MESH), put4(f + FILE_VERSION, 21061800), put8(f + FILE_END, 0x1000), put8(f + FILE_MAIN, F + 0x80);
    f[FILE_OPEN] = 1;
    put2(f + FILE_NAMED, 3), put8(f + FILE_WHICH, F + 0x800), put8(f + FILE_NAMES, F + 0x820); /* the names of two materials, among others */
    static const char *const called[] = {"wp_pane_mat", "root", "wp_body_mat"};
    for (int i = 0; i < 3; i++)
        put8(f + 0x820 + 8 * i, F + 0x840 + 0x10 * (uint64_t)i), strcpy((char *)f + 0x840 + 0x10 * i, called[i]);
    put2(f + 0x800, 2), put2(f + 0x802, 0);
    uint8_t *const m = f + 0x80;
    m[0] = (uint8_t)levels, m[1] = 2, m[MAIN_WIDE] = fake->wide == 4;
    float box[8] = {1e9f, 1e9f, 1e9f, 0, -1e9f, -1e9f, -1e9f, 0};
    for (uint32_t i = 0; i < fake->n_v; i++)
        for (int k = 0; k < 3; k++)
            box[k] = fminf(box[k], fake->v[i].p[k]), box[4 + k] = fmaxf(box[4 + k], fake->v[i].p[k]);
    memcpy(m + MAIN_BOX, box, sizeof box);
    put8(m + MAIN_LEVELS, F + 0x100);
    for (int l = 0; l < levels; l++) { /* in each one, a group with two parts, or three, and an empty one */
        uint8_t *const level = f + 0x200 + 0x100 * l, *const group = level + 0x40;
        put8(f + 0x100 + 8 * l, (uintptr_t)level);
        level[0] = 2;
        put8(level + 8, (uintptr_t)level + 0x20), put8(level + 0x20, (uintptr_t)group), put8(level + 0x28, (uintptr_t)level + 0xc0);
        group[1] = apart ? 3 : 2;
        for (int k = 0; k < group[1]; k++) {
            const uint32_t to = k + 1 < group[1] ? parts[l][k + 1] : fake->first[l + 1];
            group[0x10 + 0x18 * k] = k == 2;
            put4(group + 0x10 + 0x18 * k + 4, 3 * (to - parts[l][k])), put4(group + 0x10 + 0x18 * k + 8, 3 * parts[l][k]), put4(group + 0x10 + 0x18 * k + 12, from[l][k]);
        }
    }
    const struct { uint32_t which; uint64_t kind, at; uint32_t size; } b[2] = {{MODEL_VERTICES, table, (uintptr_t)fake->v, fake->n_v * 40}, {MODEL_INDICES, other, (uintptr_t)fake->indices, 3 * fake->n_t * fake->wide}};
    for (int i = 0; i < 2; i++) {
        put8(fake->both[i], b[i].kind), put8(fake->both[i] + BUFFER_AT, b[i].at), put8(fake->both[i] + BUFFER_SEEN, b[i].at | 0x20ull << 48), put4(fake->both[i] + BUFFER_SIZE, b[i].size);
        put8(fake->res + b[i].which, (uintptr_t)fake->both[i]);
    }
    put8(fake->res, A->base + 0x66e8000), put8(fake->res + MODEL_FILE, F);
    lua_pushinteger(L, (lua_Integer)(uintptr_t)fake);
    lua_pushinteger(L, (lua_Integer)(uintptr_t)f);
    lua_pushinteger(L, (lua_Integer)(uintptr_t)fake->both[0]);
    lua_pushinteger(L, (lua_Integer)(uintptr_t)fake->both[1]);
    return 4;
}
static int l_model_state(lua_State *L) {
    fake = (struct Fake *)(uintptr_t)luaL_checkinteger(L, 1);
    int glass = 0, gone = 0, others = 0, through = 0, odd = 0;
    static bool out[T_MOST];
    for (uint32_t i = 0; i < fake->n_t; i++) {
        uint32_t v[3] = {0};
        for (uint32_t k = 0; k < 3; k++)
            memcpy(&v[k], (uint8_t *)fake->indices + (3 * i + k) * fake->wide, fake->wide), v[k] += fake->from[i];
        out[i] = v[0] == v[1] || v[1] == v[2] || v[0] == v[2];
        glass += fake->glass[i];
        gone += fake->glass[i] && out[i];
        others += !fake->glass[i] && out[i];
        odd += !out[i] && memcmp(v, fake->t[i], 12);
    }
    for (int a = 0; a < 10; a++)
        for (int b = 0; b < 10; b++) {
            const float x = 0.0215f / 10 * ((float)a - 4.5f), y = SIGHT_Y + 0.0215f / 10 * ((float)b - 4.5f);
            bool is_free = true;
            for (uint32_t i = 0; i < fake->first[1] && is_free; i++) {
                const float *const p[3] = {fake->v[fake->t[i][0]].p, fake->v[fake->t[i][1]].p, fake->v[fake->t[i][2]].p};
                float s[3];
                for (int k = 0; k < 3; k++)
                    s[k] = (p[(k + 1) % 3][0] - x) * (p[(k + 2) % 3][1] - y) - (p[(k + 1) % 3][1] - y) * (p[(k + 2) % 3][0] - x);
                is_free = out[i] || !((s[0] > 0 && s[1] > 0 && s[2] > 0) || (s[0] < 0 && s[1] < 0 && s[2] < 0)) || p[0][2] > 0.2f;
            }
            through += is_free;
        }
    lua_pushinteger(L, glass);
    lua_pushinteger(L, gone);
    lua_pushinteger(L, others);
    lua_pushinteger(L, through);
    lua_pushinteger(L, odd);
    return 5;
}
