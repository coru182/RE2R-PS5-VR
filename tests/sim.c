// SPDX-License-Identifier: GPL-3.0-or-later
/* A pretend game and a pretend headset, to run the real loader and module on a PC.
 * MODE: ok | refused | notvr | nohmd | nomem | missing | stuck | closes | late | only90 | dirty | build | open
 * The headset side only accepts the order and the parameters described by the reference projects;
 * anything else is counted as a mistake. It says nothing about what a real console answers. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include "plat.h"
#include "shared.h"

#define TDB_AT 0x6f75be0ull
#define UPDATE_AT 0x9cab80ull
#define IS(m) (!strcmp(mode, m))
static uint8_t *g;
static const char *mode = "ok";
static volatile int mistakes, opened, closed_game;
static volatile unsigned long calls;
#define CHECK(c) do { if (!(c)) { mistakes++; printf("MISTAKE sim.c:%d: %s\n", __LINE__, #c); } } while (0)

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

/* ---- headset */
static struct { int hmd2, hmd, tracker, device, reproj, vr, port, buffers, libs; uint64_t began, last_ended; int submitted; } H;
static struct { void *layers; uint32_t count, pad; } *shown[3];
static int h_sysmodule(unsigned id) { CHECK(id == 0x12a || id == 0x12b); H.libs++; return 0; }
static int h_user(int *u) { *u = 0x1234; return 0; }
static int h_init(const void *p) { CHECK(p && !H.hmd2 && H.libs == 2); if (IS("notvr")) return (int)0x8a72001f; H.hmd2 = 1; return 0; }
static int h_term(void) { CHECK(H.hmd2 && !H.hmd && !H.reproj); H.hmd2 = 0; return 0; }
static int h_open(int u, int t, int i, const void *p) { CHECK(H.hmd2 && u == 0x1234 && !t && !i && !p); if (IS("nohmd")) return (int)0x809b0001; H.hmd = 1; return 0x77; }
static int h_close(int h) { CHECK(h == 0x77 && H.hmd && !H.device); H.hmd = 0; return 0; }
static int h_info(void *p) { uint8_t *b = p; memset(b, 0, 48); b[0] = 1; b[20] = 1; b[21] = 63; return 0; }
static int h_fov(void *p) { float f[4] = {1.42815f, 1.19175f, 1.31576f, 1.31576f}; memcpy(p, f, 16); return 0; }
static SizeAlign h_work(void) { return (SizeAlign){1u << 20, 0x10000}; }
static SizeAlign h_display(void) { return (SizeAlign){96u << 20, 0x10000}; }
static int h_rinit(const void *p, const void *r) { uint64_t m[2]; memcpy(m, p, 16); CHECK(H.hmd && H.device && !r && m[0] && m[1] && m[0] != m[1] && ((uint32_t *)p)[4] == 256 && ((uint32_t *)p)[5] == 0x1f00 && ((uint32_t *)p)[6] == 1); H.reproj = 1; return 0; }
static int h_rterm(void) { CHECK(H.reproj && !H.vr && !H.port); H.reproj = 0; return 0; }
static int h_enable(uint64_t m) { CHECK(H.reproj && (m == 0x2000f || m == 0x2000c) && !H.port); if (IS("only90") && m == 0x2000f) return (int)0x80290019; if (IS("stuck")) for (;;) sleep(100); if (IS("refused")) return (int)0x80290019; H.vr = 1; H.began = f_time(); return 0; }
static int h_disable(void) { CHECK(H.vr); H.vr = 0; return 0; }
static int h_config(uint64_t a, uint64_t b, uint64_t c) { CHECK(a == !IS("only90") && !b && !c && H.vr); return 0; }
static uint64_t open_frame;
static int h_begin(uint64_t f) {
    CHECK(H.vr && H.buffers && f_time() - H.began > 1900000);
    static int full; if (f == 40 && full++ < 3) return (int)0x8A72001A; /* a full queue now and then */
    CHECK(f == H.last_ended + 1); open_frame = f; return 0;
}
static int h_predict(uint64_t f, uint64_t *t) { CHECK(f == open_frame); *t = f_time() + 25000; return 0; }
static int h_param(uint32_t b, uint64_t f, const void *p, const void *t) {
    const struct { uint8_t *layer; int n, pad; void *ext; } *q = p; float v[8]; uint64_t w[2]; uint32_t *u = (void *)q->layer;
    CHECK(b < 3 && f == open_frame && !t && q->n == 1 && !q->ext && u[0] == 0x10 && u[2] == 2048 && u[3] == 1024 && u[10] == 1024 && u[16] == 1024 && u[40] == 1024);
    memcpy(v, q->layer + 0x48, 32); CHECK(v[0] == v[5] && v[1] == v[4] && v[0] > v[1]);
    memcpy(v, q->layer + 0x68, 28); CHECK(v[6] > 0.5f && v[6] <= 1.f);
    memcpy(w, q->layer + 0x88, 16); CHECK(w[0] > f_time() - 100000 && w[1] == f); return 0;
}
static int v_open(int u, int bus, int i, const void *p) { CHECK(u == 0xff && bus == 32 && !i && !p && H.vr); H.port = 1; return 0x99; }
static int v_close(int h) { CHECK(h == 0x99 && H.port && !H.buffers); H.port = 0; return 0; }
static void v_attr(void *a, uint64_t f, uint32_t t, uint32_t w, uint32_t h, uint64_t o, uint32_t d, uint64_t c) { CHECK(a && f == 0x8000000000000000ull && !t && w == 2048 && h == 1024 && !o && !d && !c); }
static int v_register(int h, int s, int from, void *b, int n, void *a, int cat, void *o) {
    CHECK(h == 0x99 && !s && !from && n == 3 && a && cat == 0x10 && !o);
    for (int i = 0; i < n; i++) shown[i] = ((void **)b)[i * 4];
    H.buffers = 1; return 0;
}
static int v_unregister(int h, int s) { static int busy; CHECK(h == 0x99 && !s && H.buffers); if (busy++ < 2) return (int)0x80290009; H.buffers = 0; return 0; }
static int v_flip(int h, int i, int m, int64_t a) { CHECK(h == 0x99 && i >= 0 && i < 3 && m == 2 && (uint64_t)a == open_frame); H.last_ended = open_frame; H.submitted++; return 0; }
static int v_output(int h, uint64_t m, const void *o, const void *r, uint64_t z) { CHECK(h == 0x99 && m == (IS("only90") ? 0x2000cu : 0x2000fu) && !o && !r && !z); return 0; }
static int v_blank(int h, void *s) { CHECK(h == 0x99); *(uint64_t *)s = f_time() / 8333; return 0; }
static int t_query(const void *p, void *o) { uint32_t *r = o; CHECK(*(const uint32_t *)p == 0x20); r[1] = 32u << 20; r[2] = 0x10000; return 0; }
static int t_init(const void *p) { const uint32_t *u = p; uint64_t m; memcpy(&m, u + 8, 8); CHECK(u[0] == 0x48 && u[2] == 700 && u[3] == 700 && u[4] == 0x1f00 && u[6] == 0x1f00 && m && u[10] == 32u << 20 && u[11] == 0x10000); H.tracker = 1; return 0; }
static int t_end(void) { CHECK(H.tracker && !H.device); H.tracker = 0; return 0; }
static int t_register(int t, int h) { CHECK(!t && h == 0x77 && H.tracker); H.device = 1; return 0; }
static int t_unregister(int h) { CHECK(h == 0x77 && H.device); H.device = 0; return 0; }
static int t_result(const void *p, void *r) {
    const uint32_t *u = p; uint64_t t; memcpy(&t, u + 4, 8); CHECK(u[0] == 0x20 && u[1] == 0x77 && t > f_time() - 100000);
    float pos[3] = {0.1f, -1.25f, 0.02f}, q[4] = {0, 0.0998334f, 0, 0.9950042f}; ((uint32_t *)r)[1] = 1; memcpy((uint8_t *)r + 0x60, pos, 12); memcpy((uint8_t *)r + 0x70, q, 16); return 0;
}
static const struct { const char *name; void *f; } table[] = {
    {"mmap", f_mmap}, {"sceKernelUsleep", f_sleep}, {"sceKernelGetProcessTime", f_time}, {"sceKernelAvailableDirectMemorySize", f_avail}, {"sceKernelAllocateDirectMemory", f_alloc},
    {"sceKernelMapDirectMemory", f_map}, {"sceKernelReleaseDirectMemory", f_release}, {"sceKernelMunmap", f_munmap}, {"scePthreadAttrInit", f_attr_init}, {"scePthreadAttrSetstacksize", f_attr_stack},
    {"scePthreadAttrDestroy", f_attr_end}, {"scePthreadCreate", f_thread}, {"sceSysmoduleLoadModule", h_sysmodule}, {"sceUserServiceGetInitialUser", h_user}, {"sceVideoOutOpen", v_open},
    {"sceVideoOutClose", v_close}, {"sceVideoOutSetBufferAttribute2", v_attr}, {"sceVideoOutRegisterBuffers2", v_register}, {"sceVideoOutUnregisterBuffers", v_unregister}, {"sceVideoOutSubmitFlip", v_flip},
    {"sceVideoOutConfigureOutput", v_output}, {"sceVideoOutGetVblankStatus", v_blank}, {"sceHmd2Initialize", h_init}, {"sceHmd2Terminate", h_term}, {"sceHmd2Open", h_open}, {"sceHmd2Close", h_close},
    {"sceHmd2GetDeviceInformation", h_info}, {"sceHmd2GetFieldOfViewWithoutHandle", h_fov}, {"sceHmd2ReprojectionQueryBufferSizeAlign", h_work}, {"sceHmd2ReprojectionQueryDisplayBufferSizeAlign", h_display},
    {"sceHmd2ReprojectionInitialize", h_rinit}, {"sceHmd2ReprojectionEnableVrMode", h_enable}, {"sceHmd2ReprojectionDisableVrMode", h_disable}, {"sceHmd2ReprojectionBeginFrame", h_begin},
    {"sceHmd2ReprojectionGetPredictedDisplayTime", h_predict}, {"sceHmd2ReprojectionSetParam", h_param}, {"sceHmd2ReprojectionSetRenderConfig", h_config}, {"sceHmd2ReprojectionTerminate", h_rterm},
    {"sceVrTracker2QueryMemory", t_query}, {"sceVrTracker2Initialize", t_init}, {"sceVrTracker2Finalize", t_end}, {"sceVrTracker2RegisterDevice", t_register}, {"sceVrTracker2UnregisterDevice", t_unregister},
    {"sceVrTracker2GetResult", t_result},
};
static void save_picture(void) { /* the texture is found through its descriptor, as the console would */
    const char *to = getenv("PICTURE");
    if (!to || !shown[0]) return;
    uint32_t t[8]; memcpy(t, (uint8_t *)shown[0]->layers + 4, 32);
    const uint8_t *px = (void *)(((uint64_t)(t[1] & 0xff) << 32 | t[0]) << 8);
    const unsigned w = ((t[1] >> 30) | (t[2] & 0xfff) << 2) + 1, h = (t[2] >> 14) + 1;
    CHECK(w == 2048 && h == 1024 && !memcmp((uint8_t *)shown[0]->layers + 4, (uint8_t *)shown[0]->layers + 0x24, 32));
    FILE *f = fopen(to, "wb"); fprintf(f, "P6 %u %u 255\n", w, h);
    for (unsigned i = 0; i < w * h; i++) fwrite(px + i * 4, 1, 3, f);
    fclose(f);
}

/* ---- game */
static double body(long a, long b, long c, long d, long e, long f, double x, double y) { return (double)(a + b + c + d + e + f) + x + y; }
static void *loop(void *x) {
    (void)x;
    /* the renderer's start: asks how much is free, through the real call, and takes it */
    int64_t at; uint64_t n = 0;
    if (!IS("late")) usleep(300000);
    ((int (*)(int64_t, int64_t, uint64_t, int64_t *, uint64_t *))(void *)(g + 0x2b6d2d1))(0, 1ll << 40, 0, &at, &n);
    taken = n;
    double (*f)(long, long, long, long, long, long, double, double) = (void *)(g + UPDATE_AT);
    for (long i = 1;; i++) {
        CHECK(f(1, 2, 3, 4, 5, 6, 1.5, (double)i) == 22.5 + (double)i);
        calls++;
        if (H.submitted == 30) save_picture();
        if (IS("closes") && H.submitted > 20) closed_game = 1;
        usleep(4000);
    }
    return NULL;
}
static void start_game(void) {
    g = mmap(NULL, 0xC400000, 7, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    uint32_t h[5] = {0x424454, 70, 0, 80165u + IS("build"), 536133};
    uint64_t tab = 0x100, f = (uint64_t)(uintptr_t)(g + UPDATE_AT), go = (uint64_t)(uintptr_t)body;
    memcpy(g + TDB_AT, h, sizeof h); memcpy(g + TDB_AT + 0x70, &tab, 8); memcpy(g + TDB_AT + tab + 140325 * 16 + 8, &f, 8);
    uint8_t code[] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56, 0x48,0xB8,0,0,0,0,0,0,0,0, 0xFF,0xD0, 0x41,0x5E,0x41,0x5F,0x5D,0xC3};
    memcpy(code + 10, &go, 8); memcpy(g + UPDATE_AT, code, sizeof code);
    static const uint8_t ask[] = {0x50, 0xE8, 0x29, 0x89, 0xEA, 0x02, 0x59, 0xC3};
    memcpy(g + 0x2b6d2d1, ask, sizeof ask);
    uint8_t import[12] = {0x48, 0xB8, [10] = 0xFF, [11] = 0xE0}; void *to = f_avail;
    memcpy(import + 2, &to, 8); memcpy(g + 0x5a15c00, import, 12);
    if (IS("dirty")) g[TDB_AT + 0xE8] = 9;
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
bool plat_peek(int pid, uint64_t at, void *to, size_t n) { return plat_read(pid, at, to, n); }
bool plat_write(int pid, uint64_t at, const void *from, size_t n) { (void)pid; if (n == 8 && !(at & 7)) __atomic_store_n((uint64_t *)(uintptr_t)at, *(const uint64_t *)from, __ATOMIC_SEQ_CST); else memcpy((void *)(uintptr_t)at, from, n); return true; }
bool plat_exec(int pid, uint64_t at, size_t n) { (void)pid; return !mprotect((void *)(uintptr_t)at, n, 7); }
uint64_t plat_sym(int pid, const char *lib, const char *name) {
    (void)pid;
    if (!strncmp(lib, "libSceHmd2", 10) || !strncmp(lib, "libSceVrT", 9)) CHECK(H.libs == 2);
    if (IS("missing") && !strcmp(name, "sceHmd2ReprojectionSetParam")) return 0;
    for (size_t i = 0; i < sizeof table / sizeof *table; i++) if (!strcmp(name, table[i].name)) return (uint64_t)(uintptr_t)table[i].f;
    return 0;
}
int plat_mark_vr2(int pid) { (void)pid; return 1; }
void plat_system_log(void) {}
void plat_sleep(unsigned ms) { usleep(ms * 1000); }
void plat_notify(const char *t) { printf("[notice] %s\n", t); }
uint32_t plat_firmware(void) { return 0x14230000; }
const char *plat_dir(void) { return getenv("OUT") ? getenv("OUT") : "build/out"; }
__attribute__((destructor)) static void summary(void) {
    static const uint8_t head[8] = {0x55,0x48,0x89,0xE5,0x41,0x57,0x41,0x56};
    usleep(400000); const unsigned long c = calls; usleep(50000);
    printf("SIM mistakes %d, game alive %d, code restored %d, direct memory left %lld, headset off %d\n", mistakes, calls > c, g && !memcmp(g + UPDATE_AT, head, 8) && g[0x2b6d2d3] == 0x29 && g[0x2b6d2d5] == 0xEA, (long long)given,
           !(H.hmd2 | H.hmd | H.tracker | H.device | H.reproj | H.vr | H.port | H.buffers));
}
