// SPDX-License-Identifier: GPL-3.0-or-later
/* The glass of a sight that is part of a gun's model. The game draws it as solid as the rest of the gun, so nobody can look through it. Which
 * vertices each triangle has is in memory that the processor and the graphics share, where the game left it when it read the file, and a
 * triangle with the same vertex three times is not drawn. This finds the round panes of a tube over the barrel and leaves them like that,
 * one level of detail in each call. Everything is checked before: a model that is not as expected stays as it is. For core/sight.lua. */
#include <math.h>
#include <smmintrin.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "eyes.h"
#include "game.h"
#include "lauxlib.h"

enum {
    MOST = 16000,        /* triangles over the barrel */
    KEYS = 65536,        /* a power of two, more than three for each of those */
    MOST_OUT = 900,      /* the ones that can be taken out */
    MOST_INDICES = 3 << 18,
    LINES = 21,          /* lines of sight that are tried */
    TOLD = 8,            /* of the flat parts, how many are told */
    MATERIALS = 32,      /* the ones after these count as the last one */
};
#define FLAT 0.9f        /* how straight something looks to the front or to the back, to be a pane: up to 26 degrees */
#define SMALLEST 0.007f  /* metres: its radius */
#define BIGGEST 0.035f
#define FULL 0.8f        /* how much of its circle it fills: a hexagon does 0.83, and a ring much less */
#define BESIDE 0.012f    /* how far from over the barrel it can be */
#define ONLY_GLASS 0.9f  /* how much of what has a material has to be in the way, for that material to be the one of the glass */

typedef struct { float x, y, z; } Vec;
typedef struct {
    uint32_t at, v[3];   /* its first index in the buffer, and its vertices */
    Vec p[3], n;
    float area;          /* as seen from the back */
    int32_t root;        /* of the flat part that it is in, -1 if in none */
    uint8_t of;          /* its material */
    bool out, near;      /* near: a line of sight could cross it */
} Tri;
typedef struct { float x, y, r, fill, low, high; uint32_t n; int32_t root; uint8_t of; bool front; } Pane;
typedef struct {
    const uint8_t *file, *main;
    uint8_t *vertices, *indices;
    uint64_t size;
    uint32_t n_vertices, n_indices, wide; /* wide: the bytes of an index */
} Model;
typedef struct { uint64_t key; int32_t tri; } Slot;
typedef struct { uint32_t at, v[3]; } Was;
typedef struct { Tri *t; Slot *slots; Pane *panes; uint32_t n, all, odd, has[MATERIALS]; } Work; /* odd: parts of another kind. has: the triangles of each material */
typedef struct {
    uint64_t res, indices;
    uint32_t wide, n;
    Was was[];
} Kept;                  /* what was taken out, to put it back */
#define T_KEPT "vr.glass"
typedef struct { lua_State *L; int lines; } Said;

static uint64_t u64(const void *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static uint32_t u16(const void *p) { uint16_t v; memcpy(&v, p, 2); return v; }
static uint32_t u32(const void *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static float away(float x, float y) { return sqrtf(x * x + y * y); }
static bool good(uint64_t p) { return p > 0x10000 && !(p & 7) && p < 1ull << 47; }
static const void *at(uint64_t p) { return (const void *)(uintptr_t)p; }
static void say(Said *s, const char *line) {
    lua_pushstring(s->L, line);
    lua_rawseti(s->L, s->lines, (lua_Integer)lua_rawlen(s->L, s->lines) + 1);
}

/* ---- the model */
static uint64_t base; /* of the game's code */
static const Where *its;
static const uint8_t *inside(const Model *m, const uint8_t *p, size_t n) { /* the n bytes to where the file says there */
    const uint64_t to = u64(p), from = (uintptr_t)m->file;
    return to >= from && n <= m->size && to - from <= m->size - n ? at(to) : NULL;
}
static const uint8_t *buffer(const uint8_t *res, uint32_t which, uint64_t kind, uint32_t *size) {
    const uint64_t b = u64(res + which);
    if (!good(b) || u64(at(b)) != base + kind)
        return NULL;
    const uint8_t *const o = at(b);
    const uint64_t to = u64(o + BUFFER_AT);
    *size = u32(o + BUFFER_SIZE);
    return good(to) && *size && (u64(o + BUFFER_SEEN) & ((1ull << 48) - 1)) == to ? at(to) : NULL;
}
static const char *open_model(uint64_t mesh, Model *m) { /* why not, or NULL */
    uint32_t vertices, indices;
    const uint64_t res = good(mesh) ? u64(at(mesh + MESH_MODEL)) : 0;
    if (!good(res) || u64(at(res)) - base > its->code_end + (64u << 20))
        return "it has no model";
    const uint8_t *const r = at(res);
    if (!good(u64(r + MODEL_FILE)))
        return "its model has not come yet";
    m->file = at(u64(r + MODEL_FILE));
    if (u32(m->file) != FILE_MESH)
        return "its file is not that of a model";
    if (m->file[FILE_OPEN] != 1)
        return "the file of its model is still being read";
    m->size = u64(m->file + FILE_END);
    if (m->size < 0x100 || m->size > 64u << 20 || !(m->main = inside(m, m->file + FILE_MAIN, 0x40)))
        return "the file of its model is not as expected";
    m->vertices = (uint8_t *)(uintptr_t)buffer(r, MODEL_VERTICES, its->vertices_kind, &vertices);
    m->indices = (uint8_t *)(uintptr_t)buffer(r, MODEL_INDICES, its->indices_kind, &indices);
    if (!m->vertices || !m->indices)
        return "its triangles are not where they should be";
    m->wide = m->main[MAIN_WIDE] ? 4 : 2;
    m->n_vertices = vertices / sizeof(Vec);
    m->n_indices = indices / m->wide;
    return NULL;
}
static const char *material(const Model *m, uint32_t i) { /* its name */
    const uint32_t many = u16(m->file + FILE_NAMED);
    const uint8_t *const which = inside(m, m->file + FILE_WHICH, 2 * (size_t)m->main[1]), *const names = inside(m, m->file + FILE_NAMES, 8 * (size_t)many);
    if (i >= m->main[1] || !which || !names || u16(which + 2 * i) >= many)
        return "?";
    const uint8_t *const name = inside(m, names + 8 * (size_t)u16(which + 2 * i), 1);
    return name && memchr(name, 0, m->size - (size_t)(name - m->file)) ? (const char *)name : "?";
}
static void pull(void *to, const uint8_t *from, size_t n) { /* that memory can be very slow to read, except in this way */
    uint8_t *d = to;
    while (n) {
        const size_t off = (uintptr_t)from & 15, k = n < 16 - off ? n : 16 - off;
        const __m128i b = _mm_stream_load_si128((__m128i *)(uintptr_t)(from - off));
        if (k == 16)
            _mm_storeu_si128((__m128i *)(void *)d, b);
        else
            memcpy(d, (const uint8_t *)&b + off, k);
        d += k, from += k, n -= k;
    }
}

/* ---- the triangles of one level of detail that are whole over the barrel */
static bool in_box(const Vec *v, const float *box) { /* of the model, with some room: if it is not, those are not its vertices */
    const float room = 0.005f;
    return v->x >= box[0] - room && v->y >= box[1] - room && v->z >= box[2] - room && v->x <= box[4] + room && v->y <= box[5] + room && v->z <= box[6] + room;
}
static bool measure(Tri *t) { /* false if it is only a line */
    const Vec *const p = t->p, a = {p[1].x - p[0].x, p[1].y - p[0].y, p[1].z - p[0].z}, b = {p[2].x - p[0].x, p[2].y - p[0].y, p[2].z - p[0].z};
    const Vec n = {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
    const float l = sqrtf(n.x * n.x + n.y * n.y + n.z * n.z);
    if (!(l > 1e-11f))
        return false;
    t->n = (Vec){n.x / l, n.y / l, n.z / l};
    t->area = fabsf(n.z) / 2;
    t->root = -1;
    t->out = t->near = false;
    return true;
}
static const char *part(const Model *m, const uint8_t *e, float above, Work *w) {
    const uint32_t count = u32(e + 4), first = u32(e + 8), from = u32(e + 12), of = u16(e) < MATERIALS ? u16(e) : MATERIALS - 1;
    const char *wrong = NULL;
    float box[8];
    memcpy(box, m->main + MAIN_BOX, sizeof box);
    if (u16(e + 2)) { /* it stays as it is */
        w->odd++;
        return NULL;
    }
    if (!count || count % 3 || count > MOST_INDICES || first > m->n_indices || count > m->n_indices - first)
        return "the numbers of its triangles are not as expected";
    uint32_t *const index = malloc(count * sizeof *index), top = 0;
    if (!index)
        return "there is no room for its triangles";
    pull(index, m->indices + (size_t)first * m->wide, (size_t)count * m->wide);
    if (m->wide == 2)
        for (uint32_t i = count; i-- > 0;) { /* from the end: each one goes over what has been read already */
            uint16_t v;
            memcpy(&v, (const uint8_t *)index + 2 * (size_t)i, 2);
            index[i] = v;
        }
    for (uint32_t i = 0; i < count; i++)
        top = index[i] > top ? index[i] : top;
    Vec *const p = from <= m->n_vertices && top < m->n_vertices - from ? malloc(((size_t)top + 1) * sizeof *p) : NULL;
    if (!p)
        wrong = "its vertices are not as expected";
    else
        pull(p, m->vertices + (size_t)from * sizeof *p, ((size_t)top + 1) * sizeof *p);
    for (uint32_t i = 0; !wrong && i < count; i += 3) {
        Tri *const x = &w->t[w->n];
        bool over = true;
        for (int k = 0; k < 3; k++) {
            if (w->n < MOST)
                x->v[k] = from + index[i + k], x->p[k] = p[index[i + k]];
            if (!in_box(&p[index[i + k]], box))
                wrong = "its vertices are not where its size says";
            over = over && p[index[i + k]].y > above;
        }
        if (!over || wrong)
            continue;
        if (w->n == MOST)
            wrong = "there is too much over its barrel";
        else {
            x->at = first + i, x->of = (uint8_t)of;
            w->n += measure(x);
        }
    }
    w->all += count / 3, w->has[of] += count / 3;
    free(p);
    free(index);
    return wrong;
}
static const char *gather(const Model *m, const uint8_t *level, float above, Work *w) {
    const uint32_t groups = level[0];
    const uint8_t *const list = inside(m, level + 8, 8 * (size_t)groups);
    const char *wrong = groups && list ? NULL : "its groups are not as expected";
    for (uint32_t g = 0; !wrong && g < groups; g++) {
        const uint8_t *const group = inside(m, list + 8 * g, 0x10);
        if (!group || (size_t)(group - m->file) + 0x10 + 0x18 * (size_t)group[1] > m->size)
            return "its groups are not as expected";
        for (uint32_t k = 0; !wrong && k < group[1]; k++)
            wrong = part(m, group + 0x10 + 0x18 * k, above, w);
    }
    return wrong;
}

/* ---- the flat parts, that look to the back or to the front */
static int32_t root(Tri *t, int32_t i) {
    while (t[i].root != i)
        i = t[i].root = t[t[i].root].root;
    return i;
}
static uint64_t place(const Vec *v) { /* in steps of a twentieth of a millimetre */
    const uint64_t x = (uint64_t)(int64_t)(v->x * 20000 + (1 << 20) + 0.5f), y = (uint64_t)(int64_t)(v->y * 20000 + (1 << 20) + 0.5f), z = (uint64_t)(int64_t)(v->z * 20000 + (1 << 20) + 0.5f);
    return (x & 0x1fffff) << 42 | (y & 0x1fffff) << 21 | (z & 0x1fffff);
}
static void measure_all(Work *w);
static void join(Work *w, bool touching) { /* the triangles that share a vertex. touching: or only have one in the same place */
    Tri *const t = w->t;
    Slot *const slots = w->slots;
    const uint32_t n = w->n;
    memset(slots, 0, KEYS * sizeof *slots);
    for (uint32_t i = 0; i < n; i++)
        t[i].root = fabsf(t[i].n.z) >= FLAT ? (int32_t)i : -1;
    for (uint32_t i = 0; i < n; i++)
        for (int k = 0; t[i].root >= 0 && k < 3; k++) {
            const uint64_t key = ((touching ? place(&t[i].p[k]) : t[i].v[k]) << 1 | (t[i].n.z > 0)) + 1; /* what looks to the other side is another part */
            uint32_t s = (uint32_t)(key * 0x9E3779B97F4A7C15ull >> 48);
            while (slots[s].key && slots[s].key != key)
                s = (s + 1) % KEYS;
            if (slots[s].key)
                t[root(t, (int32_t)i)].root = root(t, slots[s].tri);
            slots[s] = (Slot){key, (int32_t)i};
        }
    for (uint32_t i = 0; i < n; i++)
        if (t[i].root >= 0)
            t[i].root = root(t, (int32_t)i);
    measure_all(w);
}
static void measure_all(Work *w) { /* what each part is like, in the place of the triangle that is its root */
    const Tri *const t = w->t;
    Pane *const all = w->panes;
    for (uint32_t i = 0; i < w->n; i++)
        all[i] = (Pane){.root = (int32_t)i, .of = t[i].of, .front = t[i].n.z > 0, .low = 1e9f, .high = -1e9f};
    for (uint32_t i = 0; i < w->n; i++)
        if (t[i].root >= 0) {
            Pane *const p = &all[t[i].root];
            const float a = t[i].area;
            p->fill += a;
            p->x += a * (t[i].p[0].x + t[i].p[1].x + t[i].p[2].x) / 3;
            p->y += a * (t[i].p[0].y + t[i].p[1].y + t[i].p[2].y) / 3;
            p->n++;
        }
    for (uint32_t i = 0; i < w->n; i++)
        if (all[i].n)
            all[i].x /= all[i].fill, all[i].y /= all[i].fill;
    for (uint32_t i = 0; i < w->n; i++)
        for (int k = 0; t[i].root >= 0 && k < 3; k++) {
            Pane *const p = &all[t[i].root];
            const Vec *const v = &t[i].p[k];
            p->r = fmaxf(p->r, away(v->x - p->x, v->y - p->y));
            p->low = fminf(p->low, v->z);
            p->high = fmaxf(p->high, v->z);
        }
    for (uint32_t i = 0; i < w->n; i++)
        if (all[i].n)
            all[i].fill /= 3.14159265f * all[i].r * all[i].r;
}
static bool is_round(const Pane *p, float beside) {
    return p->r >= SMALLEST && p->r <= BIGGEST && p->fill >= FULL && p->high - p->low <= 0.35f * p->r + 0.002f && fabsf(p->x - beside) <= BESIDE;
}
static void tell(Said *s, const Pane *p) {
    char b[160];
    snprintf(b, sizeof b, "  %s: %d triangles of material %d, at %.2f %.2f cm, from %.2f to %.2f, radius %.2f, %d%% full", p->front ? "to the front" : "to the back", (int)p->n, p->of, 100.0 * p->x, 100.0 * p->y, 100.0 * p->low, 100.0 * p->high, 100.0 * p->r,
             (int)(100 * p->fill));
    say(s, b);
}

/* ---- the tube */
typedef struct { float x, y, back, front, r[2]; } Tube; /* its middle; from where to where, and how wide it is at each end */
static bool on_it(const Tube *g, const Pane *p) { return away(p->x - g->x, p->y - g->y) <= 0.2f * fmaxf(g->r[0], p->r) && p->r >= 0.5f * g->r[0]; }
static bool find(Work *w, float beside, Tube *g, Said *s) {
    Pane best = {0}, told[TOLD] = {{0}};
    float touching = 0;
    for (int way = 1; way >= 0; way--) { /* with the parts that only touch each other, and with the ones that are of one piece: these, if they are not much less */
        Pane own = {0};
        join(w, way);
        for (uint32_t i = 0; i < w->n; i++) {
            const Pane *const p = &w->panes[i];
            if (!p->n)
                continue;
            if (is_round(p, beside) && p->r > own.r)
                own = *p;
            for (int k = 0; way && k < TOLD; k++) /* the biggest ones, for whoever reads the report */
                if (p->r * p->r * p->fill > told[k].r * told[k].r * told[k].fill) {
                    memmove(&told[k + 1], &told[k], (size_t)(TOLD - 1 - k) * sizeof *told);
                    told[k] = *p;
                    break;
                }
        }
        if (way)
            best = own, touching = own.r;
        else if (own.r >= 0.6f * touching && own.r > 0)
            best = own;
    }
    for (int k = 0; k < TOLD && told[k].n; k++)
        tell(s, &told[k]);
    if (!best.n)
        return false;
    *g = (Tube){best.x, best.y, best.low, best.high, {best.r, best.r}};
    float low = best.low, high = best.high, r[2] = {best.r, best.r};
    for (int way = 1; way >= 0; way--) { /* the panes at the ends of it. The last ones that are joined are of one piece */
        join(w, way);
        for (uint32_t i = 0; i < w->n; i++) {
            const Pane *const p = &w->panes[i];
            if (!p->n || !is_round(p, beside) || !on_it(g, p))
                continue;
            if (p->low < low - 0.001f || (!way && p->low < low + 0.001f && p->r >= 0.6f * r[0])) /* without the rim that it touches */
                low = fminf(low, p->low), r[0] = p->r;
            if (p->high > high + 0.001f || (!way && p->high > high - 0.001f && p->r >= 0.6f * r[1]))
                high = fmaxf(high, p->high), r[1] = p->r;
        }
    }
    *g = (Tube){best.x, best.y, low, high, {r[0], r[1]}};
    return true;
}
static float wide_at(const Tube *g, float z) { return z < g->back + 0.005f ? g->r[0] : z > g->front - 0.005f ? g->r[1] : fminf(g->r[0], g->r[1]); }
static bool crosses(const Tri *t, float x, float y, float *z) { /* a line along the barrel goes through it. z: where */
    const Vec *const p = t->p;
    float w[3], all = 0;
    for (int k = 0; k < 3; k++) {
        const Vec *const a = &p[(k + 1) % 3], *const b = &p[(k + 2) % 3];
        w[k] = (a->x - x) * (b->y - y) - (a->y - y) * (b->x - x);
        all += w[k];
    }
    if (!(fabsf(all) > 1e-12f) || w[0] / all < 0 || w[1] / all < 0 || w[2] / all < 0)
        return false;
    *z = (w[0] * p[0].z + w[1] * p[1].z + w[2] * p[2].z) / all;
    return true;
}
static float sight_of(const Tube *g) { return 0.7f * fminf(g->r[0], g->r[1]); } /* how far from the middle the lines of sight are */
static int in_the_way(const Work *w, const Tube *g, int line, float *z) { /* the first triangle on that line of sight, inside of the tube. -1: it is free */
    const float r = sight_of(g) * sqrtf((float)line / (LINES - 1));
    float c = 1, d = 0, it;
    int first = -1;
    for (int i = 0; i < line; i++) { /* like the seeds of a sunflower: each one 137.5 degrees from the one before */
        const float was = c;
        c = was * -0.737369f - d * 0.675490f;
        d = was * 0.675490f + d * -0.737369f;
    }
    const float x = g->x + r * c, y = g->y + r * d;
    for (uint32_t i = 0; i < w->n; i++)
        if (w->t[i].near && !w->t[i].out && crosses(&w->t[i], x, y, &it) && it > g->back - 0.003f && it < g->front + 0.003f && (first < 0 || it < *z))
            first = (int)i, *z = it;
    return first;
}
static uint32_t choose(Work *w, const Tube *g, float room, int *free_lines) { /* what has to go for the player to see through it */
    const float s = sight_of(g);
    uint32_t out = 0;
    float z = 0;
    for (uint32_t i = 0; i < w->n; i++) {
        Tri *const t = &w->t[i];
        const Vec *const p = t->p;
        float far = 0;
        bool there = true;
        for (int k = 0; k < 3; k++) {
            const float d = away(p[k].x - g->x, p[k].y - g->y);
            there = there && p[k].z > g->back - 0.004f - room && p[k].z < g->front + 0.004f + room && d <= wide_at(g, p[k].z) * 1.01f + 0.0002f + room;
            far += d / 3;
        }
        t->near = fminf(fminf(p[0].x, p[1].x), p[2].x) < g->x + s && fmaxf(fmaxf(p[0].x, p[1].x), p[2].x) > g->x - s && fminf(fminf(p[0].y, p[1].y), p[2].y) < g->y + s && fmaxf(fmaxf(p[0].y, p[1].y), p[2].y) > g->y - s;
        t->out = there && (fabsf(t->n.z) >= 0.5f || far < 0.8f * wide_at(g, p[0].z)); /* the inner side of the tube stays */
        out += t->out;
    }
    join(w, true);
    for (int again = 0; again < 8; again++) { /* and what is wider than the glass, inside of it */
        int first = -1;
        *free_lines = 0;
        for (int l = 0; l < LINES; l++) {
            const int i = in_the_way(w, g, l, &z), r = i < 0 ? -1 : w->t[i].root;
            *free_lines += i < 0;
            if (r >= 0 && first < 0 && z > g->back + 0.001f && z < g->front - 0.001f && w->panes[r].r < 2 * fmaxf(g->r[0], g->r[1]))
                first = r;
        }
        if (first < 0)
            break;
        for (uint32_t i = 0; i < w->n; i++)
            if (w->t[i].root == first && !w->t[i].out)
                w->t[i].out = true, out++;
    }
    return out;
}

/* ---- in the game's memory */
static uint32_t index_at(uint64_t indices, uint32_t wide, uint32_t i) { return wide == 4 ? u32(at(indices + 4ull * i)) : *(const volatile uint16_t *)(uintptr_t)(indices + 2ull * i); }
static void set_index(uint64_t indices, uint32_t wide, uint32_t i, uint32_t v) {
    if (wide == 4)
        *(volatile uint32_t *)(uintptr_t)(indices + 4ull * i) = v;
    else
        *(volatile uint16_t *)(uintptr_t)(indices + 2ull * i) = (uint16_t)v;
}
static bool same_model(uint64_t mesh, const Kept *k) {
    Model m = {0};
    return !open_model(mesh, &m) && u64(at(mesh + MESH_MODEL)) == k->res && (uintptr_t)m.indices == k->indices && m.wide == k->wide;
}
static bool still_out(const Kept *k, uint32_t i) {
    const uint32_t a = index_at(k->indices, k->wide, k->was[i].at);
    return a == k->was[i].v[0] && a == index_at(k->indices, k->wide, k->was[i].at + 1) && a == index_at(k->indices, k->wide, k->was[i].at + 2);
}

static float field(lua_State *L, int table, const char *name) {
    lua_getfield(L, table, name);
    const float v = (float)luaL_checknumber(L, -1);
    lua_pop(L, 1);
    return v;
}
static void set_field(lua_State *L, const char *name, float v) {
    lua_pushnumber(L, (lua_Number)v);
    lua_setfield(L, -2, name);
}
static void tell_materials(const Model *m, const Work *w, Said *s) { /* which ones there are, and how much of each one is in the way. Leaves a table with the ones that are only glass, by their numbers */
    uint32_t gone[MATERIALS] = {0};
    char b[200];
    for (uint32_t i = 0; i < w->n; i++)
        gone[w->t[i].of] += w->t[i].out;
    lua_newtable(s->L);
    for (uint32_t i = 0; i < MATERIALS; i++) {
        if (!w->has[i])
            continue;
        const bool glass = (float)gone[i] >= ONLY_GLASS * (float)w->has[i];
        snprintf(b, sizeof b, "  material %d, %.80s: %d triangles, %d of them in the way%s", (int)i, material(m, i), (int)w->has[i], (int)gone[i], glass ? ": it is the glass" : "");
        say(s, b);
        if (glass) {
            lua_pushstring(s->L, material(m, i));
            lua_rawseti(s->L, -2, (lua_Integer)i);
        }
    }
}
/* glass(the via.render.Mesh; in the axes of the model, the x of its barrel and from what height on its sight is; the level of detail, from 0;
 * the tube of its sight, as level 0 gives it; whether it is only to look). The glass that has been taken out, nil if none; lines for the
 * report; and with level 0, that tube: its middle, from where to where, how wide it is at both ends, and how many levels there are; and the
 * names of the materials that only the glass has, by their numbers. */
static int l_glass(lua_State *L) {
    const uint64_t mesh = (uint64_t)luaL_checkinteger(L, 1);
    const float beside = (float)luaL_checknumber(L, 2), above = (float)luaL_checknumber(L, 3);
    const lua_Integer level = luaL_checkinteger(L, 4);
    const bool only_look = lua_toboolean(L, 6);
    Model m = {0};
    Tube g = {0};
    char b[240];
    int through = 0, only_glass = 0;
    uint32_t out = 0;
    if (level > 0)
        g = (Tube){field(L, 5, "x"), field(L, 5, "y"), field(L, 5, "back"), field(L, 5, "front"), {field(L, 5, "at_back"), field(L, 5, "at_front")}};
    lua_newtable(L);
    Said said = {L, lua_gettop(L)};
    const char *wrong = open_model(mesh, &m);
    const uint8_t *const list = wrong ? NULL : inside(&m, m.main + MAIN_LEVELS, 8 * (size_t)m.main[0]), *it = NULL;
    if (!wrong && !(level >= 0 && level < m.main[0] && list && (it = inside(&m, list + 8 * level, 0x10))))
        wrong = "its levels of detail are not as expected";
    for (lua_Integer k = 0; !wrong && k < level; k++)
        if (u64(list + 8 * k) == u64(list + 8 * level))
            wrong = "that level is the same as another one";
    Work w = {0};
    if (!wrong) {
        w = (Work){.t = malloc((MOST + 1) * sizeof *w.t), .slots = malloc(KEYS * sizeof *w.slots)};
        wrong = w.t && w.slots ? gather(&m, it, above, &w) : "there is no memory for it";
    }
    if (!wrong && !(w.panes = malloc((w.n + 1) * sizeof *w.panes)))
        wrong = "there is no memory for it";
    if (!wrong && !level) {
        snprintf(b, sizeof b, "%d levels of detail, %d triangles, %d of them over the barrel, %d materials, %d parts of another kind, version %u. The flat parts there:", m.main[0], (int)w.all, (int)w.n, m.main[1], (int)w.odd, (unsigned)u32(m.file + FILE_VERSION));
        say(&said, b);
        if (find(&w, beside, &g, &said)) {
            snprintf(b, sizeof b, "the tube of its sight is at %.2f %.2f cm, from %.2f to %.2f, with a radius of %.2f and %.2f", 100.0 * g.x, 100.0 * g.y, 100.0 * g.back, 100.0 * g.front, 100.0 * g.r[0], 100.0 * g.r[1]);
            say(&said, b);
        } else
            wrong = "nothing there is a round glass";
    }
    if (!wrong) {
        out = choose(&w, &g, level ? 0.0015f : 0, &through);
        wrong = out > MOST_OUT ? "too much of it would go" : !out ? "nothing of it is in the way" : NULL;
        if (!level) {
            tell_materials(&m, &w, &said);
            only_glass = lua_gettop(L);
        }
    }
    if (wrong)
        say(&said, wrong);
    else {
        snprintf(b, sizeof b, "level %d: %d triangles of glass, and without them %d of %d lines of sight go through", (int)level, (int)out, through, LINES);
        say(&said, b);
    }
    if (!wrong && !only_look) {
        Kept *const k = lua_newuserdatauv(L, sizeof *k + out * sizeof *k->was, 0);
        *k = (Kept){.res = u64(at(mesh + MESH_MODEL)), .indices = (uintptr_t)m.indices, .wide = m.wide};
        luaL_setmetatable(L, T_KEPT);
        for (uint32_t i = 0; i < w.n; i++)
            if (w.t[i].out) {
                Was *const x = &k->was[k->n++];
                x->at = w.t[i].at;
                for (uint32_t c = 0; c < 3; c++)
                    x->v[c] = index_at(k->indices, k->wide, x->at + c);
            }
        for (uint32_t i = 0; i < k->n; i++)
            for (uint32_t c = 1; c < 3; c++)
                set_index(k->indices, k->wide, k->was[i].at + c, k->was[i].v[0]);
        _mm_mfence();
    } else
        lua_pushnil(L);
    free(w.panes);
    free(w.slots);
    free(w.t);
    lua_pushvalue(L, said.lines);
    if (wrong || level)
        return 2;
    lua_newtable(L);
    set_field(L, "x", g.x), set_field(L, "y", g.y), set_field(L, "back", g.back), set_field(L, "front", g.front), set_field(L, "at_back", g.r[0]), set_field(L, "at_front", g.r[1]);
    lua_pushinteger(L, m.main[0]);
    lua_setfield(L, -2, "levels");
    lua_pushvalue(L, only_glass);
    return 4;
}
static int l_no_glass(lua_State *L) { /* (what was taken out, the via.render.Mesh): whether it is still so. The game can have read the model again */
    const Kept *const k = luaL_checkudata(L, 1, T_KEPT);
    const uint64_t mesh = (uint64_t)luaL_checkinteger(L, 2);
    lua_pushboolean(L, k->n && same_model(mesh, k) && still_out(k, 0) && still_out(k, k->n - 1));
    return 1;
}
static int l_glass_back(lua_State *L) { /* (what was taken out, the via.render.Mesh): how many triangles are as they were again */
    const Kept *const k = luaL_checkudata(L, 1, T_KEPT);
    const uint64_t mesh = (uint64_t)luaL_checkinteger(L, 2);
    lua_Integer n = 0;
    if (same_model(mesh, k))
        for (uint32_t i = 0; i < k->n; i++)
            if (still_out(k, i)) {
                for (uint32_t c = 1; c < 3; c++)
                    set_index(k->indices, k->wide, k->was[i].at + c, k->was[i].v[c]);
                n++;
            }
    lua_pushinteger(L, n);
    return 1;
}
void glass_open(lua_State *L, const Arena *a) {
    base = a->base;
    its = &a->its;
    luaL_newmetatable(L, T_KEPT);
    lua_pop(L, 1);
    static const luaL_Reg f[] = {{"glass", l_glass}, {"no_glass", l_no_glass}, {"glass_back", l_glass_back}, {NULL, NULL}};
    lua_getglobal(L, "vr");
    luaL_setfuncs(L, f, 0);
    lua_pop(L, 1);
}
