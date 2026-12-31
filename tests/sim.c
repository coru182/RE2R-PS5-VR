// SPDX-License-Identifier: GPL-3.0-or-later
/* A pretend game and a pretend headset, to run the real loader and module on a PC.
 * MODE: ok | stop | wedge | refused | notvr | nohmd | nomem | missing | stuck | frozen | closes | late | only120 | slow | off |
 *       unplugged | remade | dirty | build | open | picture | inside | hands | asks | newer | changed | differs |
 *       disagrees | used
 * The headset side only accepts the order and the parameters described by the reference projects;
 * anything else is counted as a mistake. It says nothing about what a real console answers.
 * It also plays the viewer: the screen has to be where it was when the head moves, seen by both eyes at
 * the same place, and every picture has to be finished when it is shown and until the next one. There has to be
 * a new one for each refresh, or for each two at 120 Hz, handed over when it suits the headset best, and the
 * game's clock has to keep the time.
 * inside: the game also says how it draws each picture, as the scripts do, and each eye has to get its
 * half with the head that it was drawn for.
 * The TV has HDR and 120 Hz, and the game wants both: at 120 Hz it does not get the headset.
 * asks: one of the places where the game asks about the TV is not as analysed.
 * newer: the game is a build whose engine was not analysed, and everything of it is somewhere else (tests/other.h); of the functions
 * that the mod can do without, two are others, and one can be in two places. changed: so is the first of the ones that it needs. differs: so is one of the others.
 * disagrees: two of them say different things of a third one. used: there is something where the mod writes its own.
 * hands: the player has two Sense controllers. The scripts have to get where they are, with the head of the same moment,
 * and the game their buttons, through its own controller. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include "game.h"
#include "other.h"
#include "plat.h"
#include "real.h"
#include "shared.h"

#define IS(m) (!strcmp(mode, m))
static uint8_t *g;
static Where its; /* where things are in it */
static const char *mode = "ok";
#define NEWER (IS("newer") || IS("changed") || IS("differs") || IS("disagrees") || IS("used"))
#define HANDS (IS("hands") || IS("newer"))
static volatile int mistakes, opened, closed_game;
static uint64_t first_frame, first_seen; /* when the game drew the first one, and when there was one in the headset */
static volatile unsigned long calls;
#define CHECK(c) do { if (!(c)) { if (mistakes++ < 20) printf("MISTAKE sim.c:%d: %s\n", __LINE__, #c); } } while (0)

/* ---- system */
static int64_t given;          /* direct memory in use by the module */
static uint64_t pool = 9ull << 30, taken; /* what the console has for the game, and what the game took */
static uint64_t f_time(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000 + (uint64_t)t.tv_nsec / 1000; }
static int f_sleep(unsigned us) { usleep(us); return 0; }
static void *f_mmap(void *a, size_t n, int p, int f, int fd, long o) {
    CHECK(!a && f == 0x1002 && fd == -1 && p == 3 && !o);
    uint8_t *r = mmap(NULL, n + 0x4000, p, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    return (void *)(((uintptr_t)r + 0x3fff) & ~0x3fffull);
}
static int f_avail(int64_t a, int64_t b, uint64_t al, int64_t *at, uint64_t *n) { (void)a; (void)b; (void)al; *at = 0; *n = pool - taken; return 0; }
static int f_alloc(int64_t a, int64_t b, uint64_t n, uint64_t al, int type, int64_t *at) {
    CHECK(!a && b > 0 && !(n & 0xffff) && al >= 0x10000 && type == 12);
    if ((IS("nomem") && n > 50u << 20) || n > pool - taken - (uint64_t)given) return (int)0x80020023;
    *at = 0x10000000 + given; given += (int64_t)n; return 0;
}
static int f_map(void **va, uint64_t n, int prot, int flags, int64_t at, uint64_t al) {
    (void)flags; (void)at; CHECK(prot == 0x33 && al >= 0x10000);
    uint8_t *r = mmap(NULL, n + al, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    *va = (void *)(((uintptr_t)r + al - 1) & ~(al - 1)); return 0;
}
static int f_release(int64_t at, uint64_t n) { (void)at; given -= (int64_t)n; return 0; }
static int f_munmap(void *a, uint64_t n) { return munmap(a, n); }
static int f_attr_init(void **a) { *a = calloc(1, sizeof(pthread_attr_t)); return pthread_attr_init(*a); }
static int f_attr_stack(void **a, uint64_t n) { return pthread_attr_setstacksize(*a, n); }
static int f_attr_end(void **a) { pthread_attr_destroy(*a); free(*a); *a = NULL; return 0; }
static int f_thread(void **t, void **a, void *(*run)(void *), void *arg, const char *name) { CHECK(name[0]); return pthread_create((pthread_t *)t, *a, run, arg); }

/* ---- the game's clock, and its own limits: 60 frames per second and the TV's refresh */
static uint8_t *app;
static float number(unsigned at) { float v; memcpy(&v, app + at, 4); return v; }
static void put_number(unsigned at, float v) { memcpy(app + at, &v, 4); }
static float own_fps = 60;
static double game_time, real_time;
static int same_steps, other_steps; /* whether the game moved by the time that a picture lasts */
static int jumps; /* steps that whoever is running would be seen to make */
static void clock_starts(uint64_t t) {
    static uint64_t last;
    const double took = last ? (double)(t - last) / 1e6 : 1.0 / 60;
    last = t;
    put_number(APP_DELTA, (float)(took * 60)); put_number(APP_SECONDS, (float)took);
    real_time += took;
}

/* ---- the game's pictures: three, each with its frame's number in the corners, or 0 while it is drawn */
#define PW 3840u
#define PH 2160u
#define PICTURE_BYTES 0x1fe0000u
static uint8_t *output, *pictures[3], *meta[3];
static volatile uint64_t *label;
static volatile uint32_t *corner(int i, int k) { return (volatile uint32_t *)(void *)(pictures[i] + (k ? PICTURE_BYTES - 4 : 0)); }
static uint8_t *aligned(uint64_t n, uint64_t al) {
    uint8_t *r = mmap(NULL, n + al, 3, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    return (uint8_t *)(((uintptr_t)r + al - 1) & ~(al - 1));
}
static void put32(unsigned at, uint32_t v) { memcpy(output + at, &v, 4); }
static void make_pictures(void) {
    for (int i = 0; i < 3; i++) {
        pictures[i] = aligned(PICTURE_BYTES, 0x10000); meta[i] = aligned(META_BYTES + 0x4300, 0x10000) + 0x4300;
        memset(meta[i], 0x15, META_BYTES);
        memcpy(output + O_COLOR + i * 8, &pictures[i], 8); memcpy(output + O_META + i * 8, &meta[i], 8);
    }
}
/* The TV: what the game finds out about it at its start and in each frame, by the numbers of its own code. */
enum { TV = 0x4e710200, TV_USUAL = 1, TV_120HZ = 15 };
static const uint32_t tv_compares[N_TV_QUESTIONS] = TV_COMPARES;
static bool tv_hdr, tv_quiet; static volatile int tv_now = TV_USUAL;
static bool tv_yes(int i, uint8_t answer) { return g[its.tv[i] + 2] == answer; }
static uint8_t ask_is[5]; /* the call with which it asks how much memory there is */
static bool tv_restored(void) { /* the game asks as before */
    for (int i = 0; i < N_TV_QUESTIONS; i++) if (memcmp(g + its.tv[i], &tv_compares[i], 3) && !(IS("asks") && i == 4)) return false;
    return true;
}
static int v_status(int h, void *s) { const uint32_t is[4] = {2, 2, tv_now == TV_USUAL ? 3 : 13}; CHECK(h == TV); memset(s, 0, 48); memcpy(s, is, sizeof is); return 0; }
static void make_output(void) {
    uint8_t *renderer = calloc(1, 0x2800), *views = calloc(1, 64), *config = calloc(1, 0x100);
    memcpy(renderer + 0x2448, &config, 8);
    output = calloc(1, O_BYTES);
    label = calloc(1, 8);
    memcpy(g + its.renderer, &renderer, 8); memcpy(renderer + 8, &views, 8); memcpy(views + 0x28, &output, 8);
    put32(O_WIDTH, PW); put32(O_HEIGHT, PH); put32(O_VIDEO, TV); memcpy(output + O_DONE, &label, 8); output[O_SYNC] = 1; output[O_HDR] = tv_hdr;
    /* what the game's own code writes for its picture */
    static const uint32_t value[16] = {0, 0, 0x10008824, 0, 0x00080208, [14] = 0x03bfc86f, [15] = 0x4506c000};
    for (unsigned i = 0; i < 16; i++) { put32(O_TARGET + i * 8, 0x318 + i); put32(O_TARGET + i * 8 + 4, value[i] ^ (IS("picture") && i == 14 ? 0x80 : 0)); }
    make_pictures();
}
/* ---- the scripts' side of the link (core/eyes.c): the cameras go to the head, one half of the picture for each eye */
static Shot drawn[N_SHOTS]; /* what was said of each picture */
static volatile int hidden_left = 12;
static Link *link_now(void) {
    uint64_t m; memcpy(&m, g + its.tdb + SLOT_IN_TDB, 8);
    return m > 16 && m & 1 ? &((Block *)(uintptr_t)((m & ~0x3fffull) + A_VR))->link : NULL;
}
static bool said_now(void) { const Link *k = link_now(); uint32_t n; memcpy(&n, output + O_NEXT, 4); return k && k->shot[n % N_SHOTS].frame == n; }
static void say_shot(uint32_t n) {
    static bool in;
    Link *k = link_now();
    if (!k) return;
    const bool want = k->on && k->inside && k->poses;
    if (want != in) { in = want; hidden_left = in ? 12 : 5; }
    Shot s = {.frame = n, .show = hidden_left > 0 ? SHOW_NOTHING : in ? SHOW_INSIDE : SHOW_SCREEN, .built = f_time()};
    if (hidden_left > 0) hidden_left--;
    uint32_t a;
    do { while ((a = __atomic_load_n(&k->lock, __ATOMIC_ACQUIRE)) & 1) ; memcpy(s.pos, k->pos, 12); memcpy(s.turn, k->turn, 16); __atomic_thread_fence(__ATOMIC_ACQUIRE); } while (k->lock != a);
    const float wide[4] = {k->fov[0] * 1.05f, k->fov[1] * 1.05f, k->fov[2] * 1.05f, k->fov[3] * 1.05f};
    for (int i = 0; i < 4; i++) { s.edges[0][i] = wide[i]; s.edges[1][i] = wide[i < 2 ? 1 - i : i]; }
    drawn[n % N_SHOTS] = s;
    Shot *to = &k->shot[n % N_SHOTS];
    __atomic_store_n(&to->frame, 0, __ATOMIC_SEQ_CST);
    memcpy((char *)to + 4, (char *)&s + 4, sizeof s - 4);
    __atomic_store_n(&to->frame, n, __ATOMIC_RELEASE);
}
static bool plain_now(void) { uint32_t v; memcpy(&v, output + O_TARGET + 2 * 8 + 4, 4); return !(v & 1u << 28); }
static volatile bool written_plain[3];
/* One frame: the CPU hands it over, the GPU draws it and says so. */
static void draw_frame(void) {
    static uint32_t n;
    put32(O_NEXT, ++n);
    if (IS("inside")) say_shot(n);
    const int i = (int)(n % 3);
    const bool plain = plain_now();
    put32(O_SENT, n);
    *corner(i, 0) = 0; *corner(i, 1) = 0;
    usleep(5000);
    written_plain[i] = plain;
    *corner(i, 1) = n; *corner(i, 0) = n;
    __atomic_store_n(label, n, __ATOMIC_SEQ_CST);
}

/* ---- the viewer's head: looks around; at some point the system changes its idea of where the room is */
typedef struct { double x, y, z; } V3;
typedef struct { double x, y, z, w; } Q4;
static V3 rot(Q4 q, V3 v) {
    const V3 t = {2 * (q.y * v.z - q.z * v.y), 2 * (q.z * v.x - q.x * v.z), 2 * (q.x * v.y - q.y * v.x)};
    return (V3){v.x + q.w * t.x + q.y * t.z - q.z * t.y, v.y + q.w * t.y + q.z * t.x - q.x * t.z, v.z + q.w * t.z + q.x * t.y - q.y * t.x};
}
static Q4 mul(Q4 a, Q4 b) {
    return (Q4){a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
                a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}
static volatile int room, worn = 1; /* room: how many times it changed */
static void head_at(uint64_t us, V3 *p, Q4 *q) {
    const double t = (double)us / 1e6, yaw = 0.5 * sin(t * 1.3) + room * 1.9, pitch = (IS("inside") ? 0.5 : 0.25) * sin(t * 0.9), roll = 0.1 * sin(t * 0.7);
    *q = mul(mul((Q4){0, sin(yaw / 2), 0, cos(yaw / 2)}, (Q4){sin(pitch / 2), 0, 0, cos(pitch / 2)}), (Q4){0, 0, sin(roll / 2), cos(roll / 2)});
    *p = (V3){0.1 + 0.2 * sin(t * 0.8), 1.05 - room, 0.02 + 0.2 * cos(t * 0.6)};
}

/* ---- headset. A picture that is handed over DEADLINE before a refresh is seen SEEN after it; a later one, after the next. */
#define DEADLINE 8350
#define SEEN 3200
#define HZ90 0x2000cu
#define HZ120 0x2000fu
static struct { int hmd2, hmd, tracker, device, reproj, vr, port, buffers, libs; uint32_t mode; uint64_t began, opened, last_ended; int submitted, since, starts; } H;
static double refresh(void) { return H.mode == HZ90 ? 11111.1 : 8333.3; }
static uint64_t refresh_at(uint64_t k) { return H.began + (uint64_t)((double)k * refresh()); }
static uint64_t refreshes(uint64_t t) { return (uint64_t)((double)(t - H.began) / refresh()); }
static struct { void *layers; uint32_t count, pad; } *shown[6];
static uint64_t loaded_at; /* the library of the headset looks for it only then */
static int h_sysmodule(unsigned id) { CHECK(id == (H.libs ? 0x12b : 0x12a)); if (!H.libs++) loaded_at = f_time(); return 0; }
static int h_unload(unsigned id) { CHECK(id == (H.libs == 2 ? 0x12b : 0x12a) && !H.hmd2 && !H.tracker); H.libs--; return 0; }
static int h_user(int *u) { *u = 0x1234; return 0; }
static int h_init(const void *p) { CHECK(p && !H.hmd2 && H.libs == 2); if (IS("notvr")) return (int)0x8a72001f; H.hmd2 = 1; return 0; }
static int h_term(void) { CHECK(H.hmd2 && !H.hmd && !H.reproj); H.hmd2 = 0; return 0; }
static int h_open(int u, int t, int i, const void *p) { CHECK(H.hmd2 && u == 0x1234 && !t && !i && !p); if (IS("nohmd")) return (int)0x809b0001; if (IS("unplugged") && loaded_at < first_frame + 5000000) return (int)0x8a720007; H.hmd = 1; H.opened = f_time(); return 0x77; }
/* the eyes of the player: they are not looked at if nobody asks. The first time nothing is seen until it starts again, and then they blink */
static struct { bool on; int starts, stops, reads; } E;
static int h_eyes_on(void) { CHECK(H.hmd && !E.on && (IS("eyes") || G)); E.on = true; E.starts++; return 0; }
static int h_eyes_off(void) { CHECK(H.hmd && E.on); E.on = false; E.stops++; return 0; }
static int h_eyes(const void *p, void *r) {
    static const float dir[3] = {0.3f, -0.1f, -0.9486833f};
    const struct { uint32_t size; int32_t h; uint64_t zero; } *const q = p;
    struct { uint32_t size, status; uint64_t time; uint32_t both; float dir[3]; uint32_t rest[6]; } *const o = r;
    CHECK(E.on && q->size == 0x10 && q->h == 0x77 && !q->zero && o->size == 0x38);
    E.reads++;
    const bool sees = E.starts > 1 || G;
    o->status = sees ? 0 : 3;
    o->time = f_time();
    o->both = sees && E.reads % 8 != 0;
    memcpy(o->dir, dir, sizeof dir);
    if (!o->both) o->dir[0] = 0.1f; /* anything */
    return E.reads % 50 == 0 ? (int)0x8a720001 : 0;
}
static int h_close(int h) { CHECK(!E.on && h == 0x77 && H.hmd && !H.device); H.hmd = 0; return 0; }
static uint8_t h_state(void) { return IS("off") && f_time() - H.opened < 3000000 ? 2 : IS("only120"); } /* off, or something that is not known */
static int h_info(void *p) { uint8_t *b = p; memset(b, 0, 48); b[0] = h_state(); b[20] = (uint8_t)worn; b[21] = 59; return 0; }
static int h_fov(void *p) { float f[4] = {1.842f, 0.947f, 1.329f, 1.329f}; memcpy(p, f, 16); return 0; }
static SizeAlign h_work(void) { return (SizeAlign){0x100828, 0x10000}; }
static SizeAlign h_display(void) { return (SizeAlign){96u << 20, 0x10000}; }
static int h_rinit(const void *p, const void *r) {
    uint64_t m[2]; memcpy(m, p, 16); const uint32_t *u = p;
    CHECK(H.hmd && H.device && !H.reproj && !r && m[0] && m[1] && m[0] != m[1] && u[4] == 256 && u[5] == 0x1f00 && u[6] == 1 && !u[7] && u[12] == 7000 && !u[13]);
    H.reproj = 1; return 0;
}
static int h_rterm(void) { CHECK(H.reproj && !H.vr && !H.port); H.reproj = 0; return 0; }
static int h_enable(uint64_t m) {
    CHECK(H.reproj && !H.vr && (m == HZ120 || m == HZ90) && !H.port && h_state() != 2);
    if (tv_now != TV_USUAL) return (int)0x80290019;
    if (IS("only120") && m == HZ90) return (int)0x80290019;
    if (IS("stuck")) for (;;) sleep(100);
    if (IS("refused")) return (int)0x80290019;
    if (IS("wedge") && H.starts == 1) { H.starts++; return (int)0x80290019; } /* once more after the restart */
    if (IS("slow")) CHECK(m == (H.starts ? HZ120 : HZ90));
    H.vr = 1; H.mode = (uint32_t)m; H.since = 0; H.began = f_time(); H.starts++; return 0;
}
static int h_disable(void) { CHECK(H.vr); H.vr = 0; return 0; }
static int h_config(uint64_t a, uint64_t b, uint64_t c) { CHECK(a == (H.mode == HZ120) && !b && !c && H.vr); return 0; }
static uint64_t open_frame;
static int h_begin(uint64_t f) {
    CHECK(H.vr && H.buffers && f_time() - H.began > 1900000);
    static int full; if (f == 40 && full++ < 3) return (int)0x8A72001A; /* a full queue now and then */
    if (IS("wedge") && f == 200 && H.starts == 1) return (int)0x8A72001A; /* and one that stays full */
    if (IS("frozen") && f == 200) for (;;) sleep(100);
    CHECK(f == H.last_ended + 1); open_frame = f; return 0;
}
static uint64_t predicted;
static int h_predict(uint64_t f, uint64_t *t) { CHECK(f == open_frame); *t = predicted = refresh_at(refreshes(f_time() + DEADLINE) + 1) + SEEN; return 0; }

/* Where both eyes see a corner of the picture: the closest point of the two rays, and how far apart they pass. */
static V3 seen_at(const float *e, V3 pos, Q4 turn, V3 head, Q4 look, int right, int top, double *miss) {
    V3 o[2], d[2];
    for (int i = 0; i < 2; i++) {
        const V3 side = rot(look, (V3){(i ? 0.5 : -0.5) * 0.059, 0, 0});
        o[i] = (V3){head.x + side.x, head.y + side.y, head.z + side.z};
        d[i] = rot(turn, (V3){right ? e[4 * i + 1] : -e[4 * i], top ? e[4 * i + 2] : -e[4 * i + 3], -1});
    }
    (void)pos;
    const V3 w = {o[0].x - o[1].x, o[0].y - o[1].y, o[0].z - o[1].z};
#define DOT(a, b) ((a).x * (b).x + (a).y * (b).y + (a).z * (b).z)
    const double a = DOT(d[0], d[0]), b = DOT(d[0], d[1]), c = DOT(d[1], d[1]), dd = DOT(d[0], w), ee = DOT(d[1], w), den = a * c - b * b;
    const double s = (b * ee - c * dd) / den, t = (a * ee - b * dd) / den;
    const V3 p = {o[0].x + s * d[0].x, o[0].y + s * d[0].y, o[0].z + s * d[0].z}, q = {o[1].x + t * d[1].x, o[1].y + t * d[1].y, o[1].z + t * d[1].z};
    *miss = sqrt((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y) + (p.z - q.z) * (p.z - q.z));
    return p;
}
static double apart(V3 a, V3 b) { return sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z)); }
static int placed, insides, to_the_eyes; /* how many times the screen moved, and how many it came after the inside of the game */
static void look_at_screen(const uint8_t *layer) {
    static V3 before[2]; static int seen_room, first = 1, last_seen, insides_then;
    const bool returned = IS("inside") && H.submitted != last_seen + 1; /* not seen for a while: it can have been placed long ago */
    const bool back = insides != insides_then;                          /* from inside: now it is where the player looks */
    last_seen = H.submitted; insides_then = insides;
    float e[8], pf[3], qf[4]; memcpy(e, layer + 0x48, 32); memcpy(pf, layer + 0x68, 12); memcpy(qf, layer + 0x74, 16);
    V3 head; Q4 look; head_at(predicted, &head, &look);
    const Q4 turn = {qf[0], qf[1], qf[2], qf[3]};
    CHECK(fabs(turn.x * turn.x + turn.y * turn.y + turn.z * turn.z + turn.w * turn.w - 1) < 1e-3);
    CHECK(fabs(pf[0] - head.x) < 1e-3 && fabs(pf[1] - head.y) < 1e-3 && fabs(pf[2] - head.z) < 1e-3);
    double miss[2];
    const V3 a = seen_at(e, head, turn, head, look, 0, 1, &miss[0]), b = seen_at(e, head, turn, head, look, 1, 0, &miss[1]);
    CHECK(miss[0] < 1e-3 && miss[1] < 1e-3);
    CHECK(fabs(apart(a, b) - 4.2 * sqrt(1 + 81.0 / 256)) < 0.06); /* its diagonal */
    const V3 mid = {(a.x + b.x) / 2 - head.x, 0, (a.z + b.z) / 2 - head.z}, f = rot(look, (V3){0, 0, -1});
    const bool ahead = (mid.x * f.x + mid.z * f.z) / (sqrt(DOT(mid, mid)) * sqrt(f.x * f.x + f.z * f.z)) > 0.999;
    if (back) { /* up or down only as far as the player looks more than 15 degrees that way */
        const double up = atan2((a.y + b.y) / 2 - head.y, sqrt(DOT(mid, mid))), eyes = atan2(f.y, sqrt(f.x * f.x + f.z * f.z)), most = 15 * M_PI / 180;
        CHECK(ahead && fabs(up - (eyes > most ? eyes - most : eyes < -most ? eyes + most : 0)) < 0.01);
        to_the_eyes++;
    }
    if (first || back || apart(a, before[0]) > 0.06 || apart(b, before[1]) > 0.06) { /* it moved: then it is in front of the head */
        CHECK(returned || ahead);
        placed++; before[0] = a; before[1] = b;
    } else
        CHECK(returned || seen_room == room);
    seen_room = room; first = 0;
}

/* The picture that is about to be shown, from inside the game: its halves, its projection and its head. */
static int hiddens; static volatile int behind; static double error_sum, error_max;
static bool same_head(const Shot *s, const uint8_t *layer) { return !memcmp(layer + 0x68, s->pos, 12) && !memcmp(layer + 0x74, s->turn, 16) && !memcmp(layer + 0x48, s->edges, 32); }
static bool look_inside(uint32_t b, const uint8_t *layer) {
    static int settled;
    const uint32_t *u = (const void *)layer, n = *corner((int)b % 3, 0);
    const Shot *s = &drawn[(n - (uint32_t)behind) % N_SHOTS], *other = &drawn[(n - (uint32_t)!behind) % N_SHOTS];
    if (s->frame != n - (uint32_t)behind) return false; /* the first ones, from before the mod */
    if (settled < 30 && other->show != s->show) return true; /* while the player changes that, either is good */
    if (s->show == SHOW_NOTHING) {
        for (int i = 0; i < 8; i++) { float e; memcpy(&e, layer + 0x48 + i * 4, 4); CHECK(e > 0 && e < 0.001f); }
        hiddens++; return true;
    }
    if (s->show != SHOW_INSIDE) return false;
    CHECK(u[10] == PW / 2 && u[11] == PH && !u[12] && !u[13] && u[14] == PW / 2 && u[15] == PH && u[16] == PW / 2 && !u[17] && u[40] == PW / 2 && u[41] == PH && u[42] == PW / 2 && u[43] == PH);
    const bool good = same_head(s, layer);
    CHECK(good || same_head(other, layer));
    settled = good ? settled + 1 : 0;
    static int wrong; if (!good) CHECK(++wrong < 5); /* only while the sticks are being held */
    V3 head; Q4 look; head_at(predicted, &head, &look);
    const Shot *mine = &drawn[n % N_SHOTS]; /* how well the pose was foreseen */
    const double same = fabs(look.x * mine->turn[0] + look.y * mine->turn[1] + look.z * mine->turn[2] + look.w * mine->turn[3]), off = 2 * acos(same > 1 ? 1 : same) * 180 / M_PI;
    if (++insides > 60 && off < 20) { error_sum += off; if (off > error_max) error_max = off; }
    return true;
}

static int h_param(uint32_t b, uint64_t f, const void *p, const void *t) {
    const struct { uint8_t *layer; int n, pad; void *ext; } *q = p; uint64_t w[2]; uint32_t *u = (void *)q->layer;
    CHECK(b < 6 && f == open_frame && !t && q->n == 1 && !q->ext && u[0] == 0x10 && u[2] == PW && u[3] == PH && u[4] == PW && u[5] == PH && u[6] == 0x92 && u[38] == 100);
    memcpy(w, q->layer + 0x88, 16); CHECK(w[0] == predicted && w[1] == f);
    if (IS("inside") && look_inside(b, q->layer)) return 0;
    CHECK(u[10] == PW && u[11] == PH && !u[12] && !u[13] && u[14] == PW && u[15] == PH && !u[16] && !u[17] && u[40] == PW && u[41] == PH && u[42] == PW && u[43] == PH);
    look_at_screen(q->layer); return 0;
}
static int v_open(int u, int bus, int i, const void *p) { CHECK(u == 0xff && bus == 32 && !i && !p && H.vr); H.port = 1; return 0x99; }
static uint8_t *held[3]; /* the pictures that the headset knows */
static int stale;        /* times that one of them was shown after the game had made others */
static int on_show = -1;
static int v_close(int h) { CHECK(h == 0x99 && H.port); H.port = 0; H.buffers = 0; on_show = -1; return 0; }
static void v_attr(void *a, uint64_t f, uint32_t t, uint32_t w, uint32_t h, uint64_t o, uint32_t d, uint64_t c) { CHECK(a && f == 0x8000000000000000ull && !t && w == PW && h == PH && !o && !d && !c); }
static int v_register(int h, int s, int from, void *b, int n, void *a, int cat, void *o) {
    CHECK(h == 0x99 && !s && !from && n == 6 && a && cat == 0x10 && !o);
    for (int i = 0; i < n; i++) {
        shown[i] = ((void **)b)[i * 4];
        const uint8_t *l = shown[i]->layers; uint32_t d[8]; memcpy(d, l + 4, 32);
        const uint64_t c = (uint64_t)(uintptr_t)pictures[i % 3], m = (uint64_t)(uintptr_t)meta[i % 3];
        /* the words the game's library makes for this picture */
        const uint32_t want[8] = {(uint32_t)(c >> 8), 0xc3200000u | (uint32_t)(c >> 40), 0x021bc3bf, 0x91b00f2e, 0, 0x00700000, i < 3 ? 0x00690000u | (uint32_t)(m >> 8 & 0xff) << 24 : 0, i < 3 ? (uint32_t)(m >> 16) : 0};
        CHECK(shown[i]->count == 1 && l[0] == 0x10 && !memcmp(l + 4, l + 0x24, 32) && !memcmp(d, want, 32));
    }
    memcpy(held, pictures, sizeof held);
    H.buffers = 1; return 0;
}
static int v_unregister(int h, int s) { static int busy; CHECK(h == 0x99 && !s && H.buffers); if (IS("wedge") || busy++ < 2) return (int)0x80290009; H.buffers = 0; return 0; }
static uint32_t its_number; static int switched, repeats;
/* How a new picture comes: when it is seen after the one before, and how far it is from the best moment to hand it over. */
static int on_time, not_on_time; static double off_sum, off_most;
static int since_long = -1; static double long_most; /* the pictures after a frame that took too long, and how far from the best moment the worst of them was */
static void time_new(void) {
    static uint64_t before; static int its_start;
    const double r = refresh(), gap = (double)predicted - (double)before, want = H.mode == HZ90 ? r : 2 * r, best = r * 1.38 - DEADLINE;
    double off = fmod((double)(f_time() - H.began), r) - best;
    if (off > r / 2) off -= r;
    if (off < -r / 2) off += r;
    if (H.since > 250 && its_start == H.starts) { /* the control takes a moment */
        if (fabs(gap - want) < 500) on_time++; else not_on_time++;
        off_sum += off;
        if (fabs(off) > off_most) off_most = fabs(off);
        if (since_long >= 0 && ++since_long > 3 && since_long < 40) { static double few[3]; few[since_long % 3] = fabs(off); /* of each three, the best: this computer is late too */
            const double best3 = fmin(few[0], fmin(few[1], few[2])); if (since_long > 5 && best3 > long_most) long_most = best3; }
    }
    before = predicted; its_start = H.starts;
}
static int v_flip(int h, int i, int m, int64_t a) {
    CHECK(h == 0x99 && i >= 0 && i < 6 && m == 2 && (uint64_t)a == open_frame);
    if (held[i % 3] != pictures[i % 3]) { /* the mod finds out at its next turn */
        CHECK(++stale < 3);
        on_show = -1; H.last_ended = open_frame; return 0;
    }
    if (on_show >= 0) CHECK(*corner(on_show % 3, 0) == its_number && *corner(on_show % 3, 1) == its_number); /* untouched while it was on show */
    if (on_show >= 0 && on_show / 3 != i / 3) { switched++; if (i >= 3) for (int k = 0; k < 3; k++) CHECK(meta[k][0] == 0xff && meta[k][META_BYTES - 1] == 0xff && meta[k][META_BYTES] == 0); }
    const uint32_t n = *corner(i % 3, 0);
    CHECK(n && n == *corner(i % 3, 1) && n + 2 > *label && n >= its_number);
    if (i >= 3) CHECK(written_plain[i % 3]);
    repeats += n == its_number;
    if (n != its_number) time_new();
    if (!first_seen) first_seen = f_time();
    on_show = i; its_number = n;
    H.last_ended = open_frame; H.submitted++; H.since++; return 0;
}
static int v_output(int h, uint64_t m, const void *o, const void *r, uint64_t z) {
    CHECK((h == TV ? m == TV_USUAL && !H.vr && (IS("asks") || IS("refused")) : h == 0x99 && m == H.mode) && !o && !r && !z);
    if (h == TV) { tv_now = TV_USUAL; tv_quiet = true; }
    return 0;
}
static int v_blank(int h, uint64_t *s) { CHECK(h == 0x99); s[0] = refreshes(f_time()); s[1] = refresh_at(s[0]); return 0; }
static int t_query(const void *p, void *o) { uint32_t *r = o; CHECK(*(const uint32_t *)p == 0x20); r[1] = 32u << 20; r[2] = 0x10000; return 0; }
static int t_init(const void *p) { const uint32_t *u = p; uint64_t m; memcpy(&m, u + 8, 8); CHECK(u[0] == 0x48 && u[2] == 700 && u[3] == 700 && u[4] == 0x1f00 && u[6] == 0x1f00 && m && u[10] == 32u << 20 && u[11] == 0x10000); H.tracker = 1; return 0; }
static int t_end(void) { CHECK(H.tracker && !H.device); H.tracker = 0; return 0; }
/* The Sense controllers: how they are connected, and where. */
enum { LEFT_PAD = 0x63, RIGHT_PAD = 0x64 };
static struct { int open, asked, registered, connected, unseen, gone; uint8_t shaking; int shakes; } sense[2] = {{.connected = 1}, {.connected = 1}};
static int side_of(int h) { CHECK(h == LEFT_PAD || h == RIGHT_PAD); return h == RIGHT_PAD; }
static int t_register(int t, int h) {
    CHECK(H.tracker);
    if (t) { const int i = side_of(h); CHECK(t == (i ? 1 : 2) && H.device && sense[i].open && !sense[i].registered); if (i && !sense[i].asked++) return (int)0x8a740009; sense[i].registered = 1; return 0; }
    CHECK(h == 0x77); H.device = 1; return 0;
}
static int t_unregister(int h) {
    if (h != 0x77) { const int i = side_of(h); CHECK(sense[i].registered); sense[i].registered = 0; return 0; }
    CHECK(H.device && !sense[0].registered && !sense[1].registered); H.device = 0; return 0;
}
static int t_result(const void *p, void *r) {
    const uint32_t *u = p; uint64_t t; memcpy(&t, u + 4, 8); const int64_t ahead = (int64_t)(t - f_time());
    CHECK(u[0] == 0x20 && (t == predicted || (ahead > 15000 && ahead < 95000))); /* for this picture, or for the one to come */
    if (IS("inside")) { static int refused; if (t != predicted && ahead > 40000 && refused++ < 100) return (int)0x8a740001; } /* a tracker that does not go that far */
    V3 v; Q4 q; head_at(t, &v, &q);
    if (u[1] != 0x77) { /* it is in front of the head, to its side; its turn is not quite as long as it should be */
        const int i = side_of((int)u[1]); const V3 d = rot(q, (V3){i ? 0.2 : -0.2, -0.3, -0.4});
        CHECK(sense[i].registered);
        if (sense[i].unseen) return 0;
        v = (V3){v.x + d.x, v.y + d.y, v.z + d.z}; q = (Q4){0.9 * q.x, 0.9 * q.y, 0.9 * q.z, 0.9 * q.w};
    }
    const float f[7] = {(float)v.x, (float)v.y, (float)v.z, (float)q.x, (float)q.y, (float)q.z, (float)q.w};
    ((uint32_t *)r)[1] = 1; memcpy((uint8_t *)r + 0x60, f, 12); memcpy((uint8_t *)r + 0x70, f + 3, 16); return 0;
}

/* ---- controller: both sticks for a moment, later held with L1 and R1, and then held alone.
 * inside: for a moment, held (out), held (in), held with the square (another way of drawing), held with R1 (the head of one picture before) */
static uint32_t inside_buttons(uint64_t t) {
    static const struct { uint32_t b; int ms; } plan[] = {{0, 1500}, {6, 150}, {0, 800}, {6, 1700}, {0, 900}, {6, 1700}, {0, 900}, {6 | 0x8000, 1700}, {0, 500}, {6 | 0x800, 1700}};
    static uint64_t from; static size_t k;
    if (!H.submitted) return 0;
    if (!from) from = t;
    while (k < sizeof plan / sizeof *plan && t - from > (uint64_t)plan[k].ms * 1000) { from += (uint64_t)plan[k].ms * 1000; k++; }
    if (k == 8) CHECK(link_now()->change == 1);
    if (k == 9 && t - from > 1500000) behind = 1;
    if (k == 10) { const uint64_t d = t - from; worn = d < 700000 || d > 5500000; if (d > 7500000) closed_game = 1; }
    return k < sizeof plan / sizeof *plan ? plan[k].b : 0;
}
static int p_handle(int u, int t, int i) {
    static int early;
    if (HANDS && t == 3) { CHECK(u == 0x1234 && !i); sense[0].open = 1; return LEFT_PAD; }
    CHECK(u == 0x1234 && !t && !i); return early++ ? 0x55 : -1;
}
static int p_open(int u, int t, int i, const void *p) {
    CHECK(u == 0x1234 && (t == 3 || t == 4) && !i && !p && !sense[t - 3].open);
    if (!HANDS) return (int)0x80920007;
    if (t == 3) return (int)0x80920004; /* something else had it open */
    sense[1].open = 1; return RIGHT_PAD;
}
/* What the player does with them, for how long, what the scripts say meanwhile, and what the game has to see: at the end of each step,
 * or, for the buttons that are only tapped, at any moment of it. */
#define DS_L1 0x400u
#define DS_R1 0x800u
#define DS_L2 0x100u
#define DS_R2 0x200u
#define DS_CROSS 0x4000u
#define DS_CIRCLE 0x2000u
#define DS_SQUARE 0x8000u
#define DS_TRIANGLE 0x1000u
#define DS_PAD 0x100000u
struct Side { uint32_t b; uint8_t x, y, trigger; };
#define STILL_ {0, 128, 128, 0}
static const struct Step {
    const char *what; int ms, tap; /* tap: 100 ms of that, and then nothing; 2: then the same without the triggers; 3: that after 250 ms; 4: a hand that lets go of it for 100 ms in the middle */ struct Side s[2]; uint32_t doing; int yaw; uint32_t want; uint8_t stick[4], trigger[2]; int own; /* of its own controller: 1 it is asleep, 2 it is in use too */
    int late, lamps; /* late: after how many ms the character has the gun up. lamps: times that the flashlight is asked for */
} steps[] = {
    {"nothing", 500, 0, {STILL_, STILL_}, 0, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"a menu", 300, 0, {{DS_L1 | DS_SQUARE | DS_L2, 200, 90, 200}, {DS_R1 | DS_CROSS | 8 | DS_R2, 30, 128, 100}}, 0, 0, DS_L1 | DS_SQUARE | DS_L2 | DS_R1 | DS_CROSS | 8, {200, 90, 30, 128}, {200, 100}, 0, 0, 0},
    {"nothing", 200, 0, {STILL_, STILL_}, 0, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"aims", 300, 0, {STILL_, {DS_R1, 128, 128, 0}}, DO_PLAY, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"shoots", 300, 0, {STILL_, {DS_R1, 128, 200, 255}}, DO_PLAY, 0, DS_L2 | DS_R2, {128, 128, 128, 200}, {255, 255}, 0, 0, 0},
    {"another weapon", 300, 0, {STILL_, {4, 100, 10, 0}}, DO_PLAY, 0, 0x10, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it lets go", 300, 1, {STILL_, STILL_}, DO_PLAY, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"R1", 400, 1, {STILL_, {4, 128, 128, 0}}, DO_PLAY, 0, DS_R1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"pause", 400, 1, {STILL_, {8, 128, 128, 0}}, DO_PLAY, 0, 8, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the map", 700, 0, {STILL_, {8, 128, 128, 0}}, DO_PLAY, 0, DS_PAD, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the map is open", 300, 0, {STILL_, {8, 128, 128, 0}}, 0, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"walks where it looks", 300, 0, {{DS_L1, 128, 0, 0}, {0, 255, 0, 0}}, DO_PLAY | DO_HANDS | DO_HOLD | DO_WALK, 90, 0, {0, 128, 255, 128}, {0, 0}, 0, 0, 0},
    {"and at half, with the hand away from the gun", 300, 0, {{DS_L1, 128, 64, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_WALK, -90, 0, {192, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it lets go of the grip", 200, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_WALK, -90, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"something to throw", 300, 0, {{DS_L1, 128, 64, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_WALK, -90, DS_L1, {192, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"both kinds", 300, 0, {{0, 128, 0, 0}, {DS_CROSS, 128, 128, 0}}, DO_PLAY, 0, DS_CROSS | DS_TRIANGLE, {128, 0, 255, 128}, {90, 0}, 2, 0, 0},
    {"with its hands", 300, 0, {STILL_, {DS_R1, 128, 0, 0}}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"it lets go of it", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the right hand, where a gun is put away", 200, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLSTER, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"its grip, there", 200, 0, {STILL_, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLSTER, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"and with the other gun, already out of there", 200, 0, {STILL_, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0}, /* it goes on being for that */
    {"it lets go of that", 200, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the grip again, to aim", 200, 0, {STILL_, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"it aims with the gun at the shoulder", 200, 0, {STILL_, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLSTER, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"it does not aim any more", 200, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLSTER, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it reloads only by hand", 200, 0, {STILL_, {DS_CIRCLE, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN | DO_LOAD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0}, /* the scripts do it */
    {"and lets go of the button", 200, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_LOAD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it holds it as if it aimed", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_AIM, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"reloads", 300, 0, {STILL_, {DS_CIRCLE, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_SQUARE, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the flashlight", 400, 1, {{0, 128, 128, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 1},
    {"the weapon of the left", 300, 0, {{0, 20, 100, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0x80, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it did not ask for light", 300, 0, {{0, 128, 60, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 60, 128, 128}, {0, 0}, 0, 0, 0},
    {"the left trigger for long", 900, 0, {{0, 128, 60, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"nor then", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the left trigger, not all of it", 400, 1, {{0, 128, 128, 160}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the whole hand closes", 400, 3, {{DS_L1, 128, 128, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it holds the gun", 400, 0, {{DS_L1, 128, 128, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"and opens, the trigger with it", 400, 1, {{DS_L1, 128, 128, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it holds the gun again", 400, 0, {{DS_L1, 128, 128, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the flashlight, while it holds it", 400, 2, {{DS_L1, 128, 128, 250}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_HOLD, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 1},
    {"it lets go of the gun", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"half of the trigger", 300, 0, {STILL_, {0, 128, 128, 60}}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L2, {128, 128, 128, 128}, {255, 60}, 0, 0, 0},
    {"it goes on aiming", 1700, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"and no longer", 700, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"a quick shot", 700, 1, {STILL_, {0, 128, 128, 255}}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L2 | DS_R2, {128, 128, 128, 128}, {255, 0}, 0, 350, 0},
    {"another, with the gun up", 400, 1, {STILL_, {0, 128, 128, 255}}, DO_PLAY | DO_HANDS | DO_GUN | DO_READY, 0, DS_L2 | DS_R2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"something to throw, with the gun up", 300, 0, {{DS_L1, 128, 128, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_AIM | DO_READY, 0, DS_L1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it throws it", 300, 0, {{DS_L1, 128, 128, 0}, {0, 128, 128, 255}}, DO_PLAY | DO_HANDS | DO_GUN | DO_AIM | DO_READY, 0, DS_L1 | DS_R2, {128, 128, 128, 128}, {0, 255}, 0, 0, 0},
    {"the knife", 300, 0, {STILL_, {0, 128, 128, 255}}, DO_PLAY | DO_HANDS, 0, DS_R2, {128, 128, 128, 128}, {0, 255}, 0, 0, 0},
    {"nothing in between", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the knife comes out, with both hands closed", 400, 0, {{DS_L1, 128, 128, 0}, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_GUN | DO_AIM, 0, DS_L1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the knife, next to where the gun is held", 400, 0, {{DS_L1, 128, 128, 0}, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS | DO_HOLD, 0, DS_L1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the knife, and a grip that slips", 600, 4, {{DS_L1, 128, 128, 0}, {DS_R1, 128, 128, 0}}, DO_PLAY | DO_HANDS, 0, DS_L1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"it puts the knife away", 400, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"a grip that turns out to be for the gun", 500, 5, {{DS_L1, 128, 128, 0}, STILL_}, DO_PLAY | DO_HANDS | DO_GUN, 0, DS_L1, {128, 128, 128, 128}, {0, 0}, 0, 0, 0}, /* it was closed on the way to it */
    {"a gun that is not loaded", 400, 0, {STILL_, {0, 128, 128, 255}}, DO_PLAY | DO_HANDS | DO_GUN | DO_READY | DO_SHUT, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"the finger off it", 400, 0, {STILL_, STILL_}, DO_PLAY | DO_HANDS | DO_GUN | DO_READY, 0, DS_L2, {128, 128, 128, 128}, {255, 0}, 0, 0, 0},
    {"it turns little by little", 300, 0, {STILL_, {0, 250, 128, 0}}, DO_PLAY | DO_HANDS, 0, 0, {128, 128, 250, 128}, {0, 0}, 0, 0, 0},
    {"it turns at once", 300, 0, {STILL_, {0, 250, 128, 0}}, DO_PLAY | DO_HANDS | DO_SNAP, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"and with the other controller", 300, 0, {STILL_, STILL_}, DO_PLAY | DO_SNAP, 0, DS_TRIANGLE, {150, 100, 128, 128}, {90, 0}, 2, 0, 0},
    {"its own is asleep", 500, 0, {STILL_, {DS_CROSS, 128, 128, 0}}, DO_PLAY, 0, DS_CROSS, {128, 128, 128, 128}, {0, 0}, 1, 0, 0},
    {"and with the head turned", 300, 0, {{0, 0, 128, 0}, STILL_}, DO_PLAY | DO_WALK, 180, 0, {255, 128, 128, 128}, {0, 0}, 1, 0, 0},
    {"both sticks", 400, 1, {{2, 128, 128, 0}, {4, 128, 128, 0}}, DO_PLAY, 0, 2, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"the scripts are gone", 900, 0, {STILL_, {DS_R1, 128, 128, 0}}, ~0u, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0}, /* it was held to aim: not for what comes after */
    {"only with the other controller", 900, 0, {{0x80000000u, 128, 128, 0}, {0x80000000u, 128, 128, 0}}, DO_PLAY, 0, DS_TRIANGLE, {150, 100, 255, 128}, {90, 0}, 2, 0, 0},
    {"it turns at once, only with that one", 300, 0, {{0x80000000u, 128, 128, 0}, {0x80000000u, 128, 128, 0}}, DO_PLAY | DO_SNAP, 0, DS_TRIANGLE, {150, 100, 128, 128}, {90, 0}, 2, 0, 0},
    {"and the others again", 400, 0, {STILL_, STILL_}, DO_PLAY, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
    {"with the system", 300, 0, {STILL_, {DS_CROSS | 0x80000000u, 0, 0, 255}}, 0, 0, 0, {128, 128, 128, 128}, {0, 0}, 0, 0, 0},
};
enum { N_STEPS = sizeof steps / sizeof *steps };
static volatile int step_now; static volatile uint64_t step_at;
static int s_read(int h, void *d) { /* the library's own read of a Sense controller */
    const int i = side_of(h); const struct Step *s = &steps[step_now < N_STEPS ? step_now : 0]; uint8_t *to = d;
    CHECK(sense[i].open);
    if (sense[i].gone) { sense[i].gone = sense[i].open = 0; return (int)0x80920003; }
    struct Side is_ = s->s[i], *is = &is_; const uint64_t in = f_time() - step_at;
    if (s->tap == 5) ;
    else if (s->tap == 4) { if (in > 350000 && in < 450000) is_ = (struct Side)STILL_; }
    else if (s->tap && f_time() - step_at > (s->tap == 3 ? 250000 : 100000)) { const struct Side still = STILL_; const uint32_t b = is_.b; is_ = still; if (s->tap > 1) is_.b = b; }
    memset(to, 0, 0x68); memcpy(to, &is->b, 4); to[4] = is->x; to[5] = is->y; to[8 + i] = is->trigger; to[0x40] = (uint8_t)sense[i].connected; return 0;
}
static int s_mode(int h, int m) { CHECK(sense[side_of(h)].open && m == 2); return 0; }
static int s_shake(int h, uint8_t v) { const int i = side_of(h); CHECK(sense[i].open); sense[i].shaking = v; sense[i].shakes++; return 0; }
static int p_info(int h, void *d) {
    uint8_t *i = d; CHECK(h == 0x55);
    memset(i, 0, 0x1c); i[4] = 0x80; i[5] = 7; i[0xc] = steps[step_now < N_STEPS ? step_now : 0].own != 1; return 0;
}
static int p_read(int h, void *d) {
    static uint64_t from; static int step;
    CHECK(h == 0x55);
    const uint64_t t = f_time(); uint32_t b = 0;
    memset(d, 0, 0x78); memset((uint8_t *)d + 4, 128, 4); ((uint8_t *)d)[0x4c] = 1;
    if (HANDS) {
        const int own = steps[step_now < N_STEPS ? step_now : 0].own;
        if (own == 1) memset(d, 0, 0x78);
        if (own == 2) { static const uint8_t v[10] = {0, 0x10, 0, 0, 150, 100, 255, 128, 90, 0}; memcpy(d, v, 10); }
        return 0;
    }
    if (IS("inside")) { b = inside_buttons(t); memcpy(d, &b, 4); return 0; }
    if (step == 0 && H.submitted > 90) { step = 1; from = t; }
    if (step == 1) { if (t - from < 150000) b = 6; else step = 2; }
    if (step == 2 && H.submitted > 150) { step = 3; from = t; }
    if (step == 3) { if (t - from < 1700000) b = 6 | 0x4000 | 0xc00; else { step = 4; from = t; } }
    if (step == 4 && t - from > 300000) { if (t - from < 2000000) b = 6; else step = 5; }
    memcpy(d, &b, 4); return 0;
}
static int p_effect(int h, uint32_t *s) { CHECK(h == 0x55); s[0] = 1; s[1] = 3; return 0; } /* nobody touches it: both wait */
/* The game reads its controller, once per frame, the way its own code does. */
static void hands_frame(void) {
    static uint32_t ever; static int said, lost; static uint32_t taps, lamps;
    uint8_t info[0x1c], d[0x78]; int (*info_of)(int, void *), (*read)(int, void *), (*effect)(int, uint32_t *); uint32_t real[2];
    memcpy(&read, g + its.pad[0], 8); memcpy(&info_of, g + its.pad[1], 8); memcpy(&effect, g + its.pad[2], 8);
    Link *k = link_now(); const uint64_t t = f_time();
    memset(info, 0xee, sizeof info); memset(d, 0xee, sizeof d);
    info_of(0x55, info); if (info[0xc]) { CHECK(!read(0x55, d)); CHECK(d[0x4c] && info[5] == 7); }
    if (!k || !H.submitted || step_now > N_STEPS) return;
    if (!step_at) { if (read != p_read && sense[1].registered && k->seen == 3) { step_at = t; taps = k->taps; } return; } /* the second one takes two tries */
    CHECK(info[0xc]);
    const struct Step *s = &steps[step_now];
    uint32_t b, a; float head[3], hand[2][3], turn[7]; uint32_t seen; memcpy(&b, d, 4);
    const uint64_t in = t - step_at;
    if (s->doing != ~0u) { k->doing = s->doing | (s->late && in > (uint64_t)s->late * 1000 ? DO_READY : 0) | (s->tap == 5 && in > 150000 ? DO_HOLD : 0); k->walk[0] = (float)sin(s->yaw * M_PI / 180); k->walk[1] = (float)cos(s->yaw * M_PI / 180); k->did = t; }
    k->listen = 1;
    ever |= b;
    CHECK(!effect(0x55, real)); CHECK(real[0] == 1 && real[1] == (b & DS_R2 ? 5 : 3)); /* the game does not shoot before that one gives way */
    if (s->late && in > 60000 && in < (uint64_t)s->late * 1000) CHECK(b == s->want); /* the finger is not there any more, and the shot still has to leave */
    if (s->late && in > (uint64_t)s->late * 1000 + 150000) CHECK(b == DS_L2);
    /* where they are: in front of the head, both of the same moment */
    do { while ((a = __atomic_load_n(&k->lock, __ATOMIC_ACQUIRE)) & 1) ; memcpy(head, k->pos, 12); memcpy(turn, k->turn, 16); for (int i = 0; i < 2; i++) memcpy(hand[i], k->hand[i].pos, 12); seen = k->seen; memcpy(turn + 4, k->hand[0].turn + 1, 12); __atomic_thread_fence(__ATOMIC_ACQUIRE); } while (k->lock != a);
    for (int i = 0; i < 2; i++) if (seen >> i & 1) {
        const V3 v = rot((Q4){turn[0], turn[1], turn[2], turn[3]}, (V3){i ? 0.2 : -0.2, -0.3, -0.4});
        CHECK(fabs(head[0] + v.x - hand[i][0]) < 1e-3 && fabs(head[1] + v.y - hand[i][1]) < 1e-3 && fabs(head[2] + v.z - hand[i][2]) < 1e-3);
    }
    if (seen & 1) CHECK(!memcmp(turn + 1, turn + 4, 12) || (fabs(turn[1] - turn[4]) < 1e-3 && fabs(turn[2] - turn[5]) < 1e-3 && fabs(turn[3] - turn[6]) < 1e-3)); /* as long as it should be */
    lost += seen == 2;
    if (step_now == 1) sense[0].unseen = 1;
    if (step_now == 2) sense[0].unseen = 0;
    if (step_now == 3 && !k->shake[1]) k->shake[1] = 1u << 24 | 60u << 8 | 200;
    if (s->tap == 4 && in > 60000) CHECK(b == s->want);
    if (s->tap == 5 && in > 60000 && (in < 140000 || in > 250000)) CHECK(b == (in < 140000 ? DS_L1 : 0));
    const bool good = s->tap ? ever == s->want : b == s->want && !memcmp(d + 4, s->stick, 4) && !memcmp(d + 8, s->trigger, 2);
    if (!good && in > (uint64_t)s->ms * 1000 - (s->tap ? 0 : 100000)) {
        CHECK(!"what the game sees of the controllers");
        if (said++ < 20) printf("  %s: buttons %x, all of them %x, want %x; sticks %d %d %d %d, triggers %d %d\n", s->what, b, ever, s->want, d[4], d[5], d[6], d[7], d[8], d[9]);
    }
    if (in <= (uint64_t)s->ms * 1000) return;
    if (!strcmp(s->what, "both sticks")) CHECK(k->taps == taps + 1);
    if (k->lamp != lamps + (uint32_t)s->lamps) { CHECK(!"the flashlight"); printf("  %s: asked for %d times\n", s->what, (int)(k->lamp - lamps)); }
    lamps = k->lamp;
    if (step_now == 2) sense[1].gone = 1; /* the system closes it: it has to be found again */
    if (step_now == 2) { step_at = 0; }
    else step_at = t;
    ever = 0; step_now++;
    if (step_now == N_STEPS) {
        CHECK(lost > 5 && lost < 60 && sense[1].shakes == 2 && !sense[1].shaking && k->hands == 1);
        printf("SIM the Sense controllers did all their steps\n");
        uint64_t m; memcpy(&m, g + its.tdb + SLOT_IN_TDB, 8); ((Block *)(uintptr_t)((m & ~0x3fffull) + A_VR))->stop = 1;
        if (NEWER) { /* what the core has been told */
            Where told = ((const Arena *)(uintptr_t)(m & ~0x3fffull))->its, is = its;
            is.mirror = is.give_back = is.indices_kind = 0;
            for (int i = 0; i < N_PAD; i++) is.pad[i] -= 0x40; /* that is found when the controllers come */
            CHECK(!memcmp(&told, &is, sizeof is));
        }
        step_now++;
    }
}
static int f_protection(void *at, void **from, void **to, int *prot) { *from = (void *)((uintptr_t)at & ~0x3fffull); *to = (uint8_t *)*from + 0x100000; *prot = 0x33; return 0; }
static const struct { const char *name; void *f; } table[] = {
    {"mmap", f_mmap}, {"sceKernelUsleep", f_sleep}, {"sceKernelGetProcessTime", f_time}, {"sceKernelAvailableDirectMemorySize", f_avail}, {"sceKernelAllocateDirectMemory", f_alloc},
    {"sceKernelMapDirectMemory", f_map}, {"sceKernelReleaseDirectMemory", f_release}, {"sceKernelMunmap", f_munmap}, {"scePthreadAttrInit", f_attr_init}, {"scePthreadAttrSetstacksize", f_attr_stack},
    {"scePthreadAttrDestroy", f_attr_end}, {"scePthreadCreate", f_thread}, {"sceSysmoduleLoadModule", h_sysmodule}, {"sceSysmoduleUnloadModule", h_unload}, {"sceUserServiceGetInitialUser", h_user}, {"sceVideoOutOpen", v_open},
    {"sceVideoOutClose", v_close}, {"sceVideoOutSetBufferAttribute2", v_attr}, {"sceVideoOutRegisterBuffers2", v_register}, {"sceVideoOutUnregisterBuffers", v_unregister}, {"sceVideoOutSubmitFlip", v_flip},
    {"sceVideoOutConfigureOutput", v_output}, {"sceVideoOutGetOutputStatus", v_status}, {"sceVideoOutGetVblankStatus", v_blank}, {"sceHmd2InternalGazeStart", h_eyes_on}, {"sceHmd2InternalGazeStop", h_eyes_off}, {"sceHmd2GazeGetResult", h_eyes}, {"sceHmd2Initialize", h_init}, {"sceHmd2Terminate", h_term}, {"sceHmd2Open", h_open}, {"sceHmd2Close", h_close},
    {"sceHmd2GetDeviceInformation", h_info}, {"sceHmd2GetFieldOfViewWithoutHandle", h_fov}, {"sceHmd2ReprojectionQueryBufferSizeAlign", h_work}, {"sceHmd2ReprojectionQueryDisplayBufferSizeAlign", h_display},
    {"sceHmd2ReprojectionInitialize", h_rinit}, {"sceHmd2ReprojectionEnableVrMode", h_enable}, {"sceHmd2ReprojectionDisableVrMode", h_disable}, {"sceHmd2ReprojectionBeginFrame", h_begin},
    {"sceHmd2ReprojectionGetPredictedDisplayTime", h_predict}, {"sceHmd2ReprojectionSetParam", h_param}, {"sceHmd2ReprojectionSetRenderConfig", h_config}, {"sceHmd2ReprojectionTerminate", h_rterm},
    {"sceVrTracker2QueryMemory", t_query}, {"sceVrTracker2Initialize", t_init}, {"sceVrTracker2Finalize", t_end}, {"sceVrTracker2RegisterDevice", t_register}, {"sceVrTracker2UnregisterDevice", t_unregister},
    {"sceVrTracker2GetResult", t_result}, {"scePadGetHandle", p_handle}, {"scePadGetTriggerEffectState", p_effect}, {"scePadReadState", p_read}, {"sceKernelQueryMemoryProtection", f_protection},
    {"scePadGetControllerInformation", p_info}, {"scePadOpen", p_open}, {"scePadVrControllerReadState", s_read}, {"scePadVrControllerSetVibrationMode", s_mode}, {"scePadVrControllerSetVibration", s_shake},
};
/* ---- game */
static double body(long a, long b, long c, long d, long e, long f, double x, double y) { return (double)(a + b + c + d + e + f) + x + y; }
/* The end of a frame: the TV's refresh, and then its own limit. */
static void limits(uint64_t start) {
    if (output[O_SYNC]) usleep((unsigned)(16667 - f_time() % 16667));
    while ((double)(f_time() - start) < 1e6 / (double)number(APP_MAX_FPS)) usleep(50);
}
static void *loop(void *x) {
    (void)x;
    /* the renderer's start: asks how much is free, through the real call, and takes it */
    int64_t at; uint64_t n = 0; int32_t to;
    if (!IS("late")) usleep(300000);
    memcpy(&to, g + its.ask + 1, 4);
    ((int (*)(int64_t, int64_t, uint64_t, int64_t *, uint64_t *))(void *)(g + its.ask + 5 + to))(0, 1ll << 40, 0, &at, &n);
    taken = n;
    tv_hdr = tv_yes(0, 2) || tv_yes(1, 2) || tv_yes(2, 2);
    usleep(IS("late") ? 0 : 500000);
#ifdef HOOKS
    real_functions(); /* the loader has already seen the ones of the game */
#else
    (void)real_functions;
#endif
    make_output(); /* some time later */
    first_frame = f_time();
    double (*f)(long, long, long, long, long, long, double, double) = (void *)(g + its.update);
    const long c = G ? (long)(uintptr_t)real_ctx : 1;
    for (long i = 1;; i++) {
        const uint64_t start = f_time();
        clock_starts(start);
        CHECK(f(c, 2, 3, 4, 5, 6, 1.5, (double)i) == (double)(c + 20) + 1.5 + (double)i);
        game_time += (double)number(APP_SECONDS);
        CHECK(fabs(game_time - real_time) < 0.012 && fabs((double)(number(APP_DELTA) / number(APP_SECONDS)) - 60) < 0.01);
        if (H.since > 250) { if (fabs((double)number(APP_SECONDS) * 1e6 - (H.mode == HZ90 ? 1 : 2) * refresh()) < 1) same_steps++; else other_steps++;
            const double turns = (double)number(APP_SECONDS) * 1e6 / ((H.mode == HZ90 ? 1 : 2) * refresh()); jumps += fabs(turns - (int)(turns + 0.5)) > 0.03; }
        if (G) real_stages_run();
        CHECK(!real_bad);
        calls++;
        if (HANDS) hands_frame();
        if (!tv_quiet && (tv_yes(3, 1) || tv_yes(4, 1) || tv_yes(5, 1)) && !H.vr && H.starts == 0) tv_now = TV_120HZ;
        if (H.submitted > 250 && !room) room = 1; /* the system finds itself elsewhere */
        if (IS("closes") && H.vr) closed_game = 1;
        if (IS("ok") && H.submitted > 900) closed_game = 1;
        if ((IS("wedge") || IS("only120") || IS("off") || IS("unplugged") || IS("asks")) && H.submitted > 700) closed_game = 1;
        if (IS("stop") && H.submitted > 200 && own_fps > 50) put_number(APP_MAX_FPS, own_fps = 30); /* the game changes its own limit */
        if (IS("stop") && H.submitted > 700) { uint64_t m; memcpy(&m, g + its.tdb + SLOT_IN_TDB, 8); ((Block *)(uintptr_t)((m & ~0x3fffull) + A_VR))->stop = 1; }
        if (IS("remade") && H.submitted > 200 && H.starts == 1 && pictures[0] == held[0]) make_pictures();
        if (IS("remade") && H.since > 600 && H.starts == 2) closed_game = 1;
        if (IS("only120") && H.submitted > 200) { link_now()->follow = f_time(); CHECK(link_now()->eyes != EYES_ON && (H.submitted < 400 || link_now()->eyes == EYES_NONE)); }
        if (IS("eyes") && H.submitted > 100) { /* until they have been seen for a while, and then no more */
            static int seen; Link *const k = link_now(); const uint64_t last = __atomic_load_n(&k->gazed, __ATOMIC_ACQUIRE); float at[2]; const uint64_t both = k->gaze;
            memcpy(at, &both, 8);
            if (seen < 700) k->follow = f_time();
            if (seen < 700 && last && f_time() - last < 100000) { seen++; CHECK(k->eyes == EYES_ON && fabs((double)at[0] - 0.316228) < 1e-4 && fabs((double)at[1] + 0.105409) < 1e-4); }
            if (seen >= 700 && !E.on) { static int more; CHECK(k->eyes == EYES_OFF && E.starts == 2 && E.stops == 2); if (++more > 60) closed_game = 1; }
        }
        if (IS("slow") && H.submitted > 200) link_now()->slow = 1; /* the scripts have seen that it is not enough */
        if (IS("slow") && H.since > 600 && H.starts == 2) closed_game = 1;
        usleep(H.submitted > 60 && H.submitted < 64 ? 90000 : IS("slow") ? 9000 : 3000); /* a slow moment */
        static uint32_t longs[] = {400, 500, 600, 700}; static const unsigned extra[] = {13000, 15500, 18000, 32000}; /* frames that take too long: of the four, none is a whole number of turns */
        for (int k = 0; k < 4; k++) if (IS("ok") && longs[k] && H.submitted >= (int)longs[k]) { longs[k] = 0; usleep(extra[k]); since_long = 0; }
        if (IS("inside")) { static int once; if (insides > 150 && !once) { once = 1; usleep(45000); } } /* once the player is used to being inside, a frame that is felt */
        draw_frame();
        limits(start);
    }
    return NULL;
}
static void start_game(void) {
    g = mmap(NULL, 0xC400000, 7, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (getenv("GAME")) real_game(g, 0xC400000, getenv("GAME"));
    its = BUILDS[NEWER];
    if (NEWER) CHECK(other_engine(g, &its, IS("newer") ? 1u << P_INDICES | 1u << P_MIRROR : IS("changed") ? 1u << P_RENDERER : IS("differs") ? 1u << P_SCENE | 1u << P_NEW_HDR : 0, IS("newer") ? 1u << P_GIVE_BACK : 0, IS("disagrees")));
    if (IS("used")) g[its.rooms[0][1] - 1] = 1;
    uint32_t h[5] = {0x424454, 70, 0, its.types + IS("build"), its.methods};
    uint64_t tab = 0x100, f = (uint64_t)(uintptr_t)(g + its.update), go = (uint64_t)(uintptr_t)body;
    if (!G) { memcpy(g + its.tdb, h, sizeof h); memcpy(g + its.tdb + 0x70, &tab, 8); memcpy(g + its.tdb + tab + 140325 * 16 + 8, &f, 8); }
    uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
    memcpy(code + 10, &go, 8); memcpy(g + its.update, code, sizeof code);
    static const uint8_t ask[] = {0xE8, 0x29, 0x89, 0xEA, 0x02};
    if (!NEWER) memcpy(g + its.ask, ask, sizeof ask);
    memcpy(ask_is, g + its.ask, 5);
    for (int i = 0; !G && i < N_TV_QUESTIONS; i++) memcpy(g + its.tv[i], &tv_compares[i], 3);
    if (IS("asks")) g[its.tv[4]] ^= 1;
    uint8_t import[12] = {0x48, 0xB8, [10] = 0xFF, [11] = 0xE0}; void *to = f_avail;
    memcpy(import + 2, &to, 8); memcpy(g + its.ask_fn, import, 12);
    void *const pad[N_PAD] = {(void *)p_read, (void *)p_info, (void *)p_effect};
    for (int i = 0; i < N_PAD; i++) memcpy(g + its.pad[i], &pad[i], 8);
    if (IS("dirty")) g[its.tdb + SLOT_IN_TDB] = 9;
    if (G) memcpy(&app, g + its.app, 8);
    else { app = calloc(1, 0x1000); memcpy(g + its.app, &app, 8); }
    put_number(APP_SPEED, 1); put_number(APP_BASE_FPS, 60); put_number(APP_MAX_FPS, own_fps);
    pthread_t p; pthread_create(&p, NULL, loop, NULL);
}
int plat_find(const char *t) {
    static int asked; CHECK(!strcmp(t, "PPSA04288"));
    if (getenv("MODE")) mode = getenv("MODE");
    if (asked++ < 3 && !IS("open")) return 0;
    if (!opened) { opened = 1; start_game(); if (IS("late")) usleep(100000); }
    return closed_game ? 0 : 5;
}
uint64_t plat_base(int pid) { (void)pid; return (uint64_t)(uintptr_t)g; }
bool plat_read(int pid, uint64_t at, void *to, size_t n) { (void)pid; memcpy(to, (void *)(uintptr_t)at, n); return true; }
bool plat_peek(int pid, uint64_t at, void *to, size_t n) {
    static int asked;
    if (NEWER && (asked++ < 3 || (asked > 30 && asked < 36))) return false; /* not in memory yet */
    return plat_read(pid, at, to, n);
}
bool plat_write(int pid, uint64_t at, const void *from, size_t n) { (void)pid; if (n == 8 && !(at & 7)) __atomic_store_n((uint64_t *)(uintptr_t)at, *(const uint64_t *)from, __ATOMIC_SEQ_CST); else memcpy((void *)(uintptr_t)at, from, n); return true; }
bool plat_exec(int pid, uint64_t at, size_t n) { (void)pid; return !mprotect((void *)(uintptr_t)at, n, 7); }
uint64_t plat_sym(int pid, const char *lib, const char *name) {
    (void)pid;
    if (!strncmp(lib, "libSceHmd2", 10) || !strncmp(lib, "libSceVrT", 9)) CHECK(H.libs == 2);
    if (IS("only120") && strstr(name, "Gaze")) return 0;
    if (IS("missing") && !strcmp(name, "sceHmd2ReprojectionSetParam")) return 0;
    for (size_t i = 0; i < sizeof table / sizeof *table; i++) if (!strcmp(name, table[i].name)) return (uint64_t)(uintptr_t)table[i].f;
    if (!strcmp(lib, "libSceLibcInternal.sprx")) return (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, name); /* the same C functions */
    return 0;
}
int plat_mark_vr2(int pid) { (void)pid; return 1; }
void plat_print(const char *line) { puts(line); fflush(stdout); }
void plat_system_log(void) { /* what goes into a report that people share */
    static const struct { const char *line; bool fit; } lines[] = {
        {"<118>[AvControl] layout:USB -> HDMI_USB", true}, {"[dce-layout:2637 Info]<53>layout_set=3, set_name=5:2HEADS, swap=no", true}, {"<118>@ hmd2ProximityOn:L4779", true}, {"<118>[SceVrTracker2][HmdManager] STATUS READY", true},
        {"<118>[AvControl] video: port:USBC 2040P_8991 RGB444", true}, {"<118>[AvControl] edid: somebody's TV", false}, {"<118>[AvControl] Monitor Name: somebody's TV", false}, {"<118>[AvControl] Ksv 0102030405", false},
        {"<118>[LoginMgr] hmd2 userName: somebody", false}, {"<118>[AvControl] new Session(id=1234)", false}, {"hmd2: serialNumber 1234", false}, {"<118>[SceShellUI] welcome, somebody", false}, {"<118>[SceShellCore] FMEM 0.0 SceSysAvControl.elf", false}};
    static bool once;
    for (size_t i = 0; !once && i < sizeof lines / sizeof *lines; i++) CHECK(fit_to_share(lines[i].line) == lines[i].fit);
    once = true;
}
void plat_sleep(unsigned ms) { usleep(ms * 1000); }
void plat_notify(const char *t) { printf("[notice] %s\n", t); }
uint32_t plat_firmware(void) { return 0x14230000; }
const char *plat_dir(void) { return getenv("OUT") ? getenv("OUT") : "build/out"; }
__attribute__((destructor)) static void summary(void) {
    static const uint8_t head[8] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56};
    void *const pad[2] = {(void *)p_read, (void *)p_info};
    for (int i = 0; i < 40 && !calls; i++) usleep(50000);
    usleep(400000); const unsigned long c = calls; usleep(50000);
    printf("SIM shown %d, screen placed %d, read the other way %d, same picture again %d, output started %d\n", H.submitted, placed, switched, repeats, H.starts);
    if (first_seen) printf("SIM the first picture after %.1f seconds of the game's own\n", (double)(first_seen - first_frame) / 1e6);
    const int all = on_time + not_on_time, steps = same_steps + other_steps;
    if (all > 100) printf("SIM pictures seen one after another: %d of %d, %s; handed over %.0f us from the best moment on average, %.0f at most; steps of the same length: %d of %d\n", on_time, all,
                          on_time > all * 0.9 && fabs(off_sum / all) < 1500 && same_steps > steps * 0.9 ? "good" : "BAD", off_sum / all, off_most, same_steps, steps);
    if (IS("ok")) { printf("SIM after frames that take too long: %.0f us from the best moment at most, %d jumps\n", long_most, jumps); CHECK(since_long > 0 && long_most < 1200 && jumps < 3); }
    if (app) printf("SIM the game's limits: %s\n", number(APP_MAX_FPS) == own_fps && output && output[O_SYNC] ? "its own" : "the mod's");
    if (insides) { const Link *k = link_now(); printf("SIM inside %d, hidden %d, centred %u times, the screen to the eyes %d times, head foreseen within %.2f degrees, %.2f at most\n", insides, hiddens, k ? k->centre : 0, to_the_eyes, error_sum / (insides > 60 ? insides - 60 : 1), error_max); }
    if (real_calls) printf("SIM functions called %ld times, interfaces drawn %ld %ld %ld, blocks given back twice %ld, the controller quiet %ld times and not %ld, the flashlight on %ld times and not %ld, shots by the hand %ld, and not %ld\nSIM blows of the scripts %ld, and not %ld\n", real_calls, real_drawn[0], real_drawn[1], real_drawn[2], real_again, real_quiet[0], real_quiet[1], real_lit[1], real_lit[0], real_shots[1], real_shots[0], real_blows[1], real_blows[0]);
    printf("SIM mistakes %d, game alive %d, code restored %d, direct memory left %lld, headset off %d\n", mistakes, calls > c, g && !memcmp(g + its.update, head, 8) && !memcmp(g + its.pad[0], pad, 16) && real_restored() && tv_restored() && !memcmp(g + its.ask, ask_is, 5) && other_restored(g), (long long)given,
           !(H.hmd2 | H.hmd | H.tracker | H.device | H.reproj | H.vr | H.port | H.buffers));
}
