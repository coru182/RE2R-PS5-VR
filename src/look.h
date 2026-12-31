// SPDX-License-Identifier: GPL-3.0-or-later
/* Where the functions of the engine are in a build of the game that was not analysed. The engine is the same one, moved: each function
 * has to be in one place, about as far as the others went, and be there from its start to its end as in the build with 80165 types, all
 * but the addresses in it. Those tell where other things are. What several of them tell has to be the same. The game is only read. */
#ifndef LOOK_H
#define LOOK_H
#include <stddef.h>
#include <string.h>
#include "builds.h"
#include "plat.h"

typedef struct {
    const char *name;
    uint32_t at, size;    /* in the build with 80165 types */
    uint32_t must, n;     /* whether the mod cannot do without it, and how many addresses it has in it */
    const uint16_t *skip; /* how many bytes there are before each one */
    const uint32_t *like; /* a number for every LIKE_BYTES, which says what they are */
} Piece;
#include "engine.h"

/* How many bytes from its start are as they should be. */
static uint32_t alike(const Piece *p, const uint8_t *code) {
    uint32_t ok = 0, spot = p->n ? p->skip[0] : p->size, k = 0, h = 0x811c9dc5;
    for (uint32_t i = 0; i < p->size; i++) {
        if (i == spot + 4)
            spot = ++k < p->n ? i + p->skip[k] : p->size;
        const bool address = i >= spot && i < spot + 4;
        h = (h ^ (address ? 0 : code[i])) * 0x1000193u;
        if (i % LIKE_BYTES == LIKE_BYTES - 1 || i == p->size - 1) {
            if (h != p->like[i / LIKE_BYTES])
                return ok;
            ok = i + 1;
            h = 0x811c9dc5;
        }
    }
    return ok;
}
/* 1: it is in one place and no more. 0: it is not. -1: that part of the game is not in memory yet. */
static int look_for(int pid, uint64_t base, const Where *w, const Piece *p, uint32_t *at) {
    enum { STEP = 16, AROUND = 0x10000 };
    static uint8_t code[2 * AROUND + 0x8000];
    uint32_t places = 0, most = 0, most_at = 0;
    for (uint32_t around = 0; around <= AROUND && !places; around += AROUND) {
        const uint32_t from = p->at + w->moved - around, to = p->at + w->moved_most + around;
        if (to - from + p->size > sizeof code || !plat_peek(pid, base + from, code, to - from + p->size))
            return -1;
        for (uint32_t i = from; i <= to; i += STEP) {
            const uint32_t n = alike(p, code + (i - from));
            if (n == p->size) {
                *at = i;
                places++;
            }
            if (n > most) {
                most = n;
                most_at = i;
            }
        }
    }
    if (places == 1)
        say("  %s: 0x%x, 0x%x further", p->name, *at, *at - p->at);
    else if (places)
        say("  %s: it can be in %u places, the last one is 0x%x", p->name, places, *at);
    else
        say("  %s: NOT found. The most like it is at 0x%x: %u bytes of %u", p->name, most_at, most, p->size);
    return places == 1;
}
static uint64_t *field(Where *w, uint32_t to) { return (uint64_t *)(void *)((uint8_t *)w + to); }
static bool agree(Where *w, uint32_t to, uint64_t v, const Piece *p) { /* with what is known of that place */
    uint64_t *const is = field(w, to);
    if (*is && *is != v) {
        say("  %s: it has 0x%llx where 0x%llx was expected", p->name, (unsigned long long)v, (unsigned long long)*is);
        return false;
    }
    *is = v;
    return true;
}
/* Goes on from where it was, up to the piece `last`. 1: what the mod needs of them is known. 0: one that it cannot do without is not
 * there, or they do not agree. -1: not all of it is in memory yet. */
static int look(int pid, uint64_t base, Where *w, uint32_t last) {
    static uint32_t next;
    static const uint64_t pad[N_PAD] = PAD_IMPORTS;
    for (; next <= last; next++) {
        const Piece *const p = &PIECES[next];
        uint32_t at = 0;
        const int found = look_for(pid, base, w, p, &at);
        if (found < 0 || (!found && p->must))
            return found;
        for (size_t i = 0; i < sizeof PLACES / sizeof *PLACES; i++) {
            if (PLACES[i].piece != next)
                continue;
            if (!found) /* it can be known from another one, but not whether it does the same */
                *field(w, PLACES[i].to) = 0;
            else if (!agree(w, PLACES[i].to, at + PLACES[i].from, p))
                return 0;
        }
        for (size_t i = 0; found && i < sizeof ADDRESSES / sizeof *ADDRESSES; i++) {
            if (ADDRESSES[i].piece != next)
                continue;
            int32_t d;
            if (!plat_peek(pid, base + at + ADDRESSES[i].from, &d, 4))
                return -1;
            if (!agree(w, ADDRESSES[i].to, (uint64_t)((int64_t)at + ADDRESSES[i].from + ADDRESSES[i].after + d), p))
                return 0;
        }
    }
    if (last == N_PIECES - 1) {
        for (int i = 0; i < N_PAD; i++) /* they are in the same table as that one */
            w->pad[i] = w->guard + pad[i] - GUARD_AT;
        say("  they say: memory 0x%llx, renderer 0x%llx, guard 0x%llx, vertices 0x%llx, triangles 0x%llx", (unsigned long long)w->ask_fn, (unsigned long long)w->renderer, (unsigned long long)w->guard,
            (unsigned long long)w->vertices_kind, (unsigned long long)w->indices_kind);
    }
    return 1;
}
#endif
