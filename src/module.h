// SPDX-License-Identifier: GPL-3.0-or-later
/* The module that runs inside the game, by files:
 *   vr.c       its thread, the buttons and the loop that sends the game's picture to the headset
 *   headset.c  the PS VR2: libraries, tracking, output
 *   hands.c    its Sense controllers: where they are, and their buttons for the game
 *   pace.c     when the game starts each frame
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
extern float refresh_us; /* between two refreshes */
extern float picture_us; /* between two pictures from us: the same, or two of them */
bool headset_open(void); /* waits for it, if it is off */
/* textures: two descriptors, left and right eye, for each of the n pictures. slow: one picture for each two refreshes */
bool headset_start(const uint32_t (*textures)[2][8], int n, uint32_t w, uint32_t h, bool slow);
void headset_stop(bool all); /* the output only: headset_start brings it back. all: also what does not depend on its refresh */
void headset_close(void);
bool headset_worn(void);
int headset_begin(uint64_t frame, uint64_t *display); /* 0, or what the system answered */
bool headset_pose(uint64_t time, Pose *p);
int tracker_pose(int handle, uint64_t time, Pose *p); /* of anything the tracker follows: 0, what it answered, or -1 if it does not see it */
void headset_gaze(uint64_t t);                        /* once for each picture: where the player looks, if the scripts ask */
void headset_gaze_say(void);
int headset_show(int picture, uint64_t frame, uint64_t display, const View *v);
bool headset_refreshed(uint64_t *at);                 /* when its last refresh was */

/* ---- hands.c */
#define L3 0x2u /* buttons, as the system gives them */
#define R3 0x4u
#define L1 0x400u
#define R1 0x800u
#define SQUARE 0x8000u
#define PAD_TAKEN 0x80000000u /* the system is using it */
enum { STILL = 128 }; /* a stick in its middle */
int pad_own(uint64_t t);       /* the player's DualSense, that the game opened. -1: not yet */
void hands_read(uint64_t t);   /* all the time: finds them, and reads their buttons */
bool hands_pose(int hand, uint64_t time, Pose *p);
uint32_t hands_add(uint8_t sticks[4]); /* their buttons as they are. A stick that is pushed further than what is there takes its place */
void hands_say(void);          /* how it went, for the report */
void hands_close(void);        /* before the headset */

/* ---- pace.c */
void pace_set(float picture, float refresh); /* microseconds between pictures and between refreshes. 0: the game's own pace */
void pace_go(bool on);         /* to be called all the time: whether the headset shows the game */
void pace_seen(uint64_t t);    /* a new picture was handed over at this moment */
void pace_wait(void);          /* the game's thread, once per frame */
void pace_say(void);
float pace_longest(void);      /* microseconds: what the game's thread needed for the slowest of its last frames */

/* ---- picture.c */
extern uint32_t picture_w, picture_h;
bool picture_open(void);
void picture_texture(uint32_t out[8], int i, bool compressed);
int picture_output(void);    /* the game's handle of the TV */
uint32_t picture_done(void); /* number of the last frame that is finished */
uint32_t picture_next(void); /* the one the game is building */
uint32_t picture_sent(void); /* the last one it gave to the GPU */
int picture_of(uint32_t frame);
void picture_ask(bool plain); /* the game writes its pictures without compression from now on, or as always */
bool picture_plain(void);     /* whether all of them are plain by now. To be asked once per picture */
bool picture_moved(void);     /* the game has made others: picture_open again */

/* ---- screen.c */
/* in front of the head, to whichever side it looks. slack: how far up or down it can look, in radians, before the screen goes there too */
#define LEVEL 2.0f
void screen_place(const Pose *head, float slack);
bool screen_lost(const Pose *head); /* whether it has to be placed again */
void screen_view(View *v, const Pose *head);
#endif
