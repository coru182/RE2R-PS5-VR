// SPDX-License-Identifier: GPL-3.0-or-later
/* The module that runs inside the game, by files:
 *   vr.c       its thread, the buttons and the loop that sends the game's picture to the headset
 *   headset.c  the PS VR2: libraries, tracking, output
 *   picture.c  the game's finished pictures
 *   screen.c   the virtual screen they are shown on
 *   base.c     log, memory. There is no C library here. */
#ifndef MODULE_H
#define MODULE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "game.h"
#include "shared.h"

/* ---- base.c */
extern Block *B;
extern Funcs *F;
void *memset(void *d, int c, size_t n);
void *memcpy(void *restrict d, const void *restrict s, size_t n);
void say(const char *f, ...); /* %s, %x (32 bits), %X (64 bits), %d, %f (three decimals) */
typedef struct { void *va; uint64_t size; int64_t at; } Mem;
bool alloc(Mem *m, uint64_t size, uint64_t align, const char *what); /* seen by the GPU; does nothing if it is there */
void release(Mem *m);
static inline uint64_t now(void) { return F->sceKernelGetProcessTime(); } /* microseconds */

/* ---- vectors: x right, y up, z towards the viewer; quaternions are x, y, z, w */
typedef struct { float x, y, z; } Vec;
typedef struct { float x, y, z, w; } Quat;
typedef struct { Vec pos; Quat turn; } Pose;
static inline float absf(float v) { return v < 0 ? -v : v; }
static inline float root(float v) {
    __asm__("sqrtss %0, %0" : "+x"(v));
    return v;
}
static inline void sin_cos(float a, float *s, float *c) {
    double ds, dc;
    __asm__("fsincos" : "=t"(dc), "=u"(ds) : "0"((double)a));
    *s = (float)ds;
    *c = (float)dc;
}
static inline float angle(float y, float x) { /* atan2 */
    double r;
    __asm__("fpatan" : "=t"(r) : "0"((double)x), "u"((double)y) : "st(1)");
    return (float)r;
}
static inline Vec add(Vec a, Vec b) { return (Vec){a.x + b.x, a.y + b.y, a.z + b.z}; }
static inline Vec sub(Vec a, Vec b) { return (Vec){a.x - b.x, a.y - b.y, a.z - b.z}; }
static inline Vec scale(Vec a, float k) { return (Vec){a.x * k, a.y * k, a.z * k}; }
static inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline Vec cross(Vec a, Vec b) { return (Vec){a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static inline Vec turned(Quat q, Vec v) {
    const Vec u = {q.x, q.y, q.z}, t = scale(cross(u, v), 2);
    return add(add(v, scale(t, q.w)), cross(u, t));
}
static inline Quat inverse(Quat q) { return (Quat){-q.x, -q.y, -q.z, q.w}; }
static inline Quat facing(float yaw, float pitch) { /* yaw about y, then pitch about x */
    float sy, cy, sp, cp;
    sin_cos(yaw / 2, &sy, &cy);
    sin_cos(pitch / 2, &sp, &cp);
    return (Quat){cy * sp, sy * cp, -sy * sp, cy * cp};
}

/* ---- headset.c */
enum { LAYER_BYTES = 0x130 };
typedef struct { /* what each eye gets to see. Left eye first */
    uint32_t tex_w, tex_h;
    uint32_t x[2], w;    /* its part of the picture; all of the height */
    float edges[2][4];   /* tangents of its left, right, top and bottom edges, all positive outwards */
    Quat turn;           /* where the picture faces */
    Vec pos;
} View;
extern float fov[4];     /* tangents of the left eye: outer, inner, top, bottom */
extern float eye_gap;    /* metres */
extern float refresh_us; /* time between two pictures from us */
bool headset_open(void);
/* textures: two descriptors, left and right eye, for each of the n pictures */
bool headset_start(const uint32_t (*textures)[2][8], int n, uint32_t w, uint32_t h);
void headset_stop(void); /* the output only: headset_start brings it back */
void headset_close(void);
bool headset_worn(void);
int headset_begin(uint64_t frame, uint64_t *display); /* 0, or what the system answered */
bool headset_pose(uint64_t time, Pose *p);
int headset_show(int picture, uint64_t frame, uint64_t display, const View *v);
bool headset_refreshed(uint64_t *at);                 /* when its last refresh was */
bool headset_took(uint64_t *frame, uint64_t *at);     /* the last picture it took, and when */

/* ---- picture.c */
extern uint32_t picture_w, picture_h;
bool picture_open(void);
void picture_texture(uint32_t out[8], int i, bool compressed);
uint32_t picture_done(void); /* number of the last frame that is finished */
uint32_t picture_next(void); /* the one the game is building */
uint32_t picture_sent(void); /* the last one it gave to the GPU */
int picture_of(uint32_t frame);
void picture_ask(bool plain); /* the game writes its pictures without compression from now on, or as always */
bool picture_plain(void);     /* whether all of them are plain by now. To be asked once per picture */

/* ---- screen.c */
void screen_place(const Pose *head, bool with_pitch); /* in front of the head */
bool screen_lost(const Pose *head);                  /* whether it has to be placed again */
void screen_view(View *v, const Pose *head);
#endif
