// SPDX-License-Identifier: GPL-3.0-or-later
/* The game in a build that was not analysed, for tests/sim.c: its engine is made up. Of the real one it has what src/engine.h says, the
 * number of every LIKE_BYTES, and where the addresses are. All the rest is anything, in other places. */
#include "look.h"

static struct { uint32_t at; uint8_t is[0x4000]; } made[N_PIECES];
static bool other_restored(const uint8_t *g) { /* all of it is as it was made */
    for (int i = 0; i < N_PIECES; i++)
        if (made[i].at && memcmp(g + made[i].at, made[i].is, PIECES[i].size))
            return false;
    (void)look;
    return true;
}
static uint32_t step(uint32_t h, uint8_t b) { return (h ^ b) * 0x1000193u; }
static uint32_t back(uint32_t h, uint8_t b) { return h * 0x359c449bu ^ b; } /* as it was before that byte */
/* Bytes that give those numbers. They are anything but the last five of each that can be chosen: some are tried from one end, the others
 * from the other one, until both meet. */
static bool make_alike(const Piece *p, uint8_t *b, const bool *fixed) {
    static uint32_t state[65536], first[65536], next[65536];
    for (uint32_t from = 0; from < p->size; from += LIKE_BYTES) {
        const uint32_t to = from + LIKE_BYTES < p->size ? from + LIKE_BYTES : p->size;
        uint32_t s[5], n = 5, h = 0x811c9dc5, e = p->like[from / LIKE_BYTES];
        for (uint32_t i = to; n; i--) {
            if (i == from)
                return false;
            if (!fixed[i - 1])
                s[--n] = i - 1;
        }
        for (uint32_t i = from; i < s[0]; i++)
            h = step(h, b[i]);
        for (uint32_t i = to; i > s[4] + 1; i--)
            e = back(e, b[i - 1]);
        memset(first, 0xff, sizeof first);
        for (uint32_t k = 0; k < 65536; k++) {
            b[s[0]] = (uint8_t)k;
            b[s[1]] = (uint8_t)(k >> 8);
            state[k] = h;
            for (uint32_t i = s[0]; i < s[2]; i++)
                state[k] = step(state[k], b[i]);
            next[k] = first[state[k] & 65535];
            first[state[k] & 65535] = k;
        }
        bool met = false;
        for (uint32_t k = 0; k < 1u << 24 && !met; k++) {
            for (int i = 0; i < 3; i++)
                b[s[2 + i]] = (uint8_t)(k >> 8 * i);
            uint32_t t = e;
            for (uint32_t i = s[4] + 1; i > s[2]; i--)
                t = back(t, b[i - 1]);
            for (uint32_t q = first[t & 65535]; q != UINT32_MAX && !met; q = next[q])
                if (state[q] == t) {
                    b[s[0]] = (uint8_t)q;
                    b[s[1]] = (uint8_t)(q >> 8);
                    met = true;
                }
        }
        if (!met)
            return false;
    }
    return true;
}
/* Puts it in the game, and says where everything went. others: a bit for each of the functions that are not as they should be, by one byte.
 * twins: for each of those that are there twice. lie: one of them says of another one that it is somewhere else. */
static bool other_engine(uint8_t *g, Where *w, uint32_t others, uint32_t twins, bool lie) {
    static bool fixed[sizeof made->is];
    static const uint32_t compares[N_TV_QUESTIONS] = TV_COMPARES;
    static const uint64_t pad[N_PAD] = PAD_IMPORTS;
    uint32_t any = 1;
    w->ask_fn = ASK_FN + 0x65710;
    w->renderer = RENDERER_AT + 0x70550;
    w->guard = GUARD_AT + 0x69118;
    w->vertices_kind = VERTICES_KIND + 0x6b2a0;
    w->indices_kind = INDICES_KIND + 0x6b2a0;
    for (int i = 0; i < N_PAD; i++) /* the table is not just as it was, either */
        w->pad[i] = pad[i] - GUARD_AT + w->guard + 0x40;
    for (int i = 0; i < N_PIECES; i++) /* the ones that are further on are moved more */
        made[i].at = (uint32_t)(PIECES[i].at + w->moved + (uint64_t)(PIECES[i].at - 0x1e00000) * (w->moved_most - w->moved) / 0xe00000 / 16 * 16);
    made[P_WAIT].at -= 0x3000; /* one that went its own way */
    for (size_t i = 0; i < sizeof PLACES / sizeof *PLACES; i++)
        *field(w, PLACES[i].to) = made[PLACES[i].piece].at + PLACES[i].from;
    for (uint32_t i = 0; i < N_PIECES; i++) {
        const Piece *const p = &PIECES[i];
        const uint32_t at = made[i].at;
        uint8_t *const b = made[i].is;
        memset(fixed, 0, sizeof fixed);
        for (uint32_t k = 0; k < p->size; k++)
            b[k] = (uint8_t)((any = any * 1103515245 + 12345) >> 16);
        for (uint32_t k = 0, s = 0; k < p->n; k++, s += 4) {
            s += p->skip[k];
            memset(b + s, 0, 4);
            memset(fixed + s, 1, 4);
        }
        for (int k = 0; k < N_TV_QUESTIONS; k++)
            if (w->tv[k] >= at && w->tv[k] < at + p->size) {
                memcpy(b + w->tv[k] - at, &compares[k], 3);
                memset(fixed + w->tv[k] - at, 1, 3);
            }
        if (i == P_RENDERER) {
            b[w->ask - at] = 0xE8;
            fixed[w->ask - at] = true;
        }
        if (!make_alike(p, b, fixed))
            return false;
        for (uint32_t k = 0, s = 0; k < p->n; k++, s += 4) {
            s += p->skip[k];
            const uint32_t d = any = any * 1103515245 + 12345;
            memcpy(b + s, &d, 4);
        }
        for (size_t k = 0; k < sizeof ADDRESSES / sizeof *ADDRESSES; k++) {
            if (ADDRESSES[k].piece != i)
                continue;
            const int32_t d = (int32_t)(*field(w, ADDRESSES[k].to) - at - ADDRESSES[k].from - ADDRESSES[k].after) + (lie && i == P_SCENE && ADDRESSES[k].to == offsetof(Where, mirror) ? 16 : 0);
            memcpy(b + ADDRESSES[k].from, &d, 4);
        }
        for (uint32_t k = p->size * 2 / 3; others >> i & 1; k++)
            if (!fixed[k]) {
                b[k] ^= 1;
                break;
            }
        memcpy(g + at, b, p->size);
        if (twins >> i & 1)
            memcpy(g + at - 0x400, b, p->size);
        memcpy(g + at + 0x4000, b, LIKE_BYTES); /* something that starts in the same way is not it */
    }
    return true;
}
