// SPDX-License-Identifier: GPL-3.0-or-later
/* Runs inside the game: brings the PS VR2 up on its own thread, shows a test picture and shuts it
 * down again. The game is not touched. Every step logs what the system answered.
 *
 * The parameter layouts of libSceHmd2, libSceVrTracker2 and the headset's VideoOut port are the ones
 * documented by PS5VR, HLA-PSVR2, AstroBotVR2, VIVR and botw-bettervr-ps5 (all GPL-3.0). */
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "shared.h"

#define EYE_W 1024u
#define EYE_H 1024u
#define TEX_W (2 * EYE_W)
#define TEX_BYTES (TEX_W * EYE_H * 4ull)
#define NBUF 3
#define QUEUE_FULL 0x8A72001Au
#define NOT_VR_APP 0x8A72001Fu
#define VIDEO_BUSY 0x80290009u
#define MODE_120HZ 0x2000Full
#define MODE_90HZ 0x2000Cull
#define DIRECT_END (16ll << 30)
#define SETTLE_US 2000000u /* the headset's link retrains after VR mode starts; earlier flips wedge its queue */

static Block *B;
static Funcs *F;

void *memset(void *d, int c, size_t n) {
    void *r = d;
    __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory");
    return r;
}
void *memcpy(void *restrict d, const void *restrict s, size_t n) {
    void *r = d;
    __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) : : "memory");
    return r;
}

/* ---- log: a ring the loader drains. %s, %x (32 bits), %X (64 bits), %d, %f (three decimals) */
static void put_char(char c) {
    ((char *)B)[B_LOG + B->log_len % B_LOG_SIZE] = c;
    __atomic_store_n(&B->log_len, B->log_len + 1, __ATOMIC_RELEASE);
}
static void put_num(uint64_t v, unsigned radix, int digits) {
    char s[24];
    int n = 0;
    do
        s[n++] = "0123456789abcdef"[v % radix];
    while ((v /= radix) || n < digits);
    while (n)
        put_char(s[--n]);
}
static void say(const char *f, ...) {
    va_list a;
    va_start(a, f);
    for (; *f; f++) {
        if (*f != '%') {
            put_char(*f);
            continue;
        }
        switch (*++f) {
        case 's':
            for (const char *s = va_arg(a, const char *); *s; s++)
                put_char(*s);
            break;
        case 'x': put_num(va_arg(a, unsigned), 16, 1); break;
        case 'X': put_num(va_arg(a, uint64_t), 16, 1); break;
        case 'd': {
            const int v = va_arg(a, int);
            if (v < 0)
                put_char('-');
            put_num(v < 0 ? 0u - (unsigned)v : (unsigned)v, 10, 1);
            break;
        }
        case 'f': {
            double v = va_arg(a, double);
            if (!(v > -1e6 && v < 1e6)) { /* also NaN */
                put_char('?');
                break;
            }
            if (v < 0) {
                put_char('-');
                v = -v;
            }
            const uint64_t m = (uint64_t)(v * 1000 + 0.5);
            put_num(m / 1000, 10, 1);
            put_char('.');
            put_num(m % 1000, 10, 3);
            break;
        }
        default: put_char(*f);
        }
    }
    va_end(a);
    put_char('\n');
}

/* ---- direct memory */
typedef struct { void *va; uint64_t size; int64_t at; } Mem;
static bool alloc(Mem *m, uint64_t size, uint64_t align, const char *what) {
    size = (size + 0xffff) & ~0xffffull;
    if (align < 0x10000)
        align = 0x10000;
    m->at = -1;
    m->va = NULL;
    m->size = size;
    int rc = F->sceKernelAllocateDirectMemory(0, DIRECT_END, size, align, 12 /* write-back, shared with the GPU */, &m->at);
    const bool got = rc == 0;
    if (got)
        rc = F->sceKernelMapDirectMemory(&m->va, size, 0x33 /* CPU and GPU, read and write */, 0, m->at, align);
    say("memory for %s: 0x%X bytes -> 0x%x", what, size, (unsigned)rc);
    if (rc || !m->va) {
        if (got)
            F->sceKernelReleaseDirectMemory(m->at, size);
        m->va = NULL;
        B->code = (uint32_t)rc;
        return false;
    }
    memset(m->va, 0, size);
    return true;
}
static void release(Mem *m) {
    if (!m->va)
        return;
    F->sceKernelMunmap(m->va, m->size);
    F->sceKernelReleaseDirectMemory(m->at, m->size);
    m->va = NULL;
}
static void to_gpu(const void *p, uint64_t n) {
    for (uintptr_t a = (uintptr_t)p & ~63ull, e = (uintptr_t)p + n; a < e; a += 64)
        __asm__ volatile("clflush (%0)" : : "r"(a) : "memory");
    __asm__ volatile("mfence" : : : "memory");
}

/* ---- test picture: a grid by viewing angle, a disc 1.5 m away, and one colour per eye */
static float fov[4]; /* tangents of the left eye: outer, inner, top, bottom */
static float absf(float v) { return v < 0 ? -v : v; }
static uint32_t rgb(unsigned r, unsigned g, unsigned b) { return r | g << 8 | b << 16 | 0xff000000u; }
static uint32_t shade(bool right, float x, float y) {
    const float disc = (right ? -1.f : 1.f) * 0.0315f / 1.5f; /* half of 63 mm, seen from 1.5 m */
    const float dx = x - disc, r2 = dx * dx + y * y;
    if (r2 < 0.12f * 0.12f)
        return r2 < 0.02f * 0.02f ? rgb(0, 0, 0) : rgb(255, 210, 60);
    /* upper left: red for the left eye; upper right: blue for the right eye */
    if (absf(y - 0.35f) < 0.07f && absf(x - (right ? 0.35f : -0.35f)) < 0.07f)
        return right ? rgb(40, 90, 255) : rgb(255, 40, 40);
    /* red, green, blue and white patches: channel order */
    if (absf(y + 0.35f) < 0.05f && absf(x) < 0.4f) {
        static const uint8_t c[4][3] = {{255, 0, 0}, {0, 255, 0}, {0, 0, 255}, {255, 255, 255}};
        const unsigned i = (unsigned)((x + 0.4f) * 5.f) & 3u;
        return rgb(c[i][0], c[i][1], c[i][2]);
    }
    const float gx = x * 5.f + 100.5f, gy = y * 5.f + 100.5f; /* a line every 0.2 */
    const float ex = absf(gx - (float)(int)gx - 0.5f), ey = absf(gy - (float)(int)gy - 0.5f);
    if (ex < 0.02f || ey < 0.02f)
        return rgb(150, 160, 170);
    return y > 0 ? rgb(24, 32, 56) : rgb(40, 34, 28);
}
static void draw(uint32_t *px) {
    for (unsigned eye = 0; eye < 2; eye++) {
        const float left = eye ? fov[1] : fov[0], width = fov[0] + fov[1], height = fov[2] + fov[3];
        for (unsigned y = 0; y < EYE_H; y++) {
            const float ty = fov[2] - ((float)y + 0.5f) / (float)EYE_H * height;
            uint32_t *row = px + y * TEX_W + eye * EYE_W;
            for (unsigned x = 0; x < EYE_W; x++)
                row[x] = shade(eye != 0, ((float)x + 0.5f) / (float)EYE_W * width - left, ty);
        }
    }
}
/* A white mark that runs along the bottom of both eyes once a second: shows skipped frames. */
static void draw_mark(uint32_t *px, uint32_t frame) {
    const unsigned y0 = EYE_H * 3 / 4, half = EYE_W / 8, at = frame % 60 * (2 * half) / 60;
    for (unsigned eye = 0; eye < 2; eye++) { /* centred straight ahead of each eye, or it would be seen double */
        const unsigned x0 = eye * EYE_W + (unsigned)((eye ? fov[1] : fov[0]) / (fov[0] + fov[1]) * (float)EYE_W) - half;
        for (unsigned y = y0; y < y0 + 12; y++)
            for (unsigned x = 0; x < 2 * half; x++)
                px[y * TEX_W + x0 + x] = x >= at && x < at + 12 ? rgb(255, 255, 255) : rgb(0, 0, 0);
    }
    to_gpu(px + y0 * TEX_W, 12ull * TEX_W * 4);
}

/* ---- headset */
typedef struct { float pos[3], quat[4]; } Pose;
typedef struct { void *data, *metadata, *r0, *r1; } VideoBuffer;
typedef struct { void *layers; uint32_t count, pad; } LayerSet;

static Mem m_tracker, m_work, m_display, m_eyes;
static int hmd = -1, port = -1;
static bool at_90hz;
static bool up_hmd2, up_tracker, up_device, up_reproj, up_vr, up_buffers;
static uint8_t layers[NBUF][0x130] __attribute__((aligned(16)));
static LayerSet sets[NBUF];

static void texture(uint32_t out[8], uint64_t at, uint32_t w, uint32_t h) { /* linear RGBA8 */
    memset(out, 0, 32);
    out[0] = (uint32_t)(at >> 8);
    out[1] = (uint32_t)(at >> 40) | 56u << 20 | ((w - 1) & 3u) << 30;
    out[2] = (((w - 1) >> 2) & 0xfffu) | (h - 1) << 14;
    out[3] = 4u | 5u << 3 | 6u << 6 | 7u << 9 | 9u << 28;
}

static bool bring_up_devices(void) {
    uint8_t init[16] = {0}, info[64] = {0};
    float f[16] = {0};
    int user = -1, rc = F->sceHmd2Initialize(init);
    say("sceHmd2Initialize -> 0x%x", (unsigned)rc);
    if (rc) {
        B->code = (uint32_t)rc;
        B->result = (uint32_t)rc == NOT_VR_APP ? R_NOT_VR_APP : R_LIBRARIES;
        return false;
    }
    up_hmd2 = true;
    rc = F->sceHmd2GetFieldOfViewWithoutHandle(f);
    memcpy(fov, f, sizeof fov);
    say("field of view -> 0x%x: outer %f inner %f top %f bottom %f", (unsigned)rc, (double)f[0], (double)f[1], (double)f[2], (double)f[3]);
    for (int i = 0; i < 4; i++)
        if (rc || !(fov[i] > 0.5f && fov[i] < 3.f)) {
            B->code = (uint32_t)rc;
            B->result = R_LIBRARIES;
            return false;
        }
    if (F->sceUserServiceGetInitialUser(&user) || user < 0)
        user = 0xff;
    hmd = F->sceHmd2Open(user, 0, 0, NULL);
    rc = F->sceHmd2GetDeviceInformation(info);
    uint32_t status;
    memcpy(&status, info, 4);
    say("sceHmd2Open -> 0x%x, information -> 0x%x: status %d, worn %d, lenses %d mm", (unsigned)hmd, (unsigned)rc, (int)status, info[20], info[21]);
    if (hmd < 0) {
        B->code = (uint32_t)hmd;
        B->result = R_NO_HEADSET;
        return false;
    }

    uint32_t query[8] = {0x20}, need[8] = {0};
    rc = F->sceVrTracker2QueryMemory(query, need);
    say("tracker memory -> 0x%x: 0x%x bytes, align 0x%x", (unsigned)rc, need[1], need[2]);
    if (rc || !need[1]) {
        B->code = (uint32_t)rc;
        B->result = R_TRACKER;
        return false;
    }
    if (!alloc(&m_tracker, need[1], need[2], "tracker")) {
        B->result = R_MEMORY;
        return false;
    }
    struct { uint32_t size, r0; int32_t prio[2]; uint64_t cpu[2]; void *mem; uint32_t bytes, align; uint8_t rest[0x18]; } tp = {
        .size = 0x48, .prio = {700, 700}, .cpu = {0x1f00, 0x1f00}, .mem = m_tracker.va, .bytes = need[1], .align = need[2]};
    _Static_assert(sizeof tp == 0x48, "tracker parameters");
    rc = F->sceVrTracker2Initialize(&tp);
    say("sceVrTracker2Initialize -> 0x%x", (unsigned)rc);
    if (!rc) {
        up_tracker = true;
        rc = F->sceVrTracker2RegisterDevice(0, hmd);
        say("tracker: register the headset -> 0x%x", (unsigned)rc);
        up_device = !rc;
    }
    if (rc) {
        B->code = (uint32_t)rc;
        B->result = R_TRACKER;
        return false;
    }
    return true;
}

static bool bring_up_output(void) {
    const SizeAlign work = F->sceHmd2ReprojectionQueryBufferSizeAlign(), display = F->sceHmd2ReprojectionQueryDisplayBufferSizeAlign();
    say("reprojection wants 0x%X and 0x%X bytes", work.size, display.size);
    B->result = R_MEMORY;
    if (!work.size || !display.size || work.size > 1ull << 30 || display.size > 1ull << 30)
        return false;
    if (!alloc(&m_work, work.size, 0, "reprojection") || !alloc(&m_display, display.size, 0, "headset display") ||
        !alloc(&m_eyes, TEX_BYTES * NBUF, 0, "test picture"))
        return false;
    for (int i = 0; i < NBUF; i++) {
        uint32_t *px = (uint32_t *)((uint8_t *)m_eyes.va + TEX_BYTES * (unsigned)i);
        if (i)
            memcpy(px, m_eyes.va, TEX_BYTES);
        else
            draw(px);
        uint32_t t[8];
        texture(t, (uint64_t)(uintptr_t)px, TEX_W, EYE_H);
        layers[i][0] = 0x10; /* both eyes in one texture, side by side */
        memcpy(layers[i] + 0x04, t, sizeof t);
        memcpy(layers[i] + 0x24, t, sizeof t);
        sets[i] = (LayerSet){layers[i], 1, 0};
    }
    to_gpu(m_eyes.va, m_eyes.size);

    struct { void *work, *display; uint32_t r0; int32_t cpu; uint32_t r1; uint8_t rest[44]; } rp = {
        .work = m_work.va, .display = m_display.va, .r0 = 256, .cpu = 0x1f00, .r1 = 1};
    _Static_assert(sizeof rp == 72, "reprojection parameters");
    int rc = F->sceHmd2ReprojectionInitialize(&rp, NULL);
    say("sceHmd2ReprojectionInitialize -> 0x%x", (unsigned)rc);
    if (rc) {
        B->code = (uint32_t)rc;
        B->result = R_REPROJECTION;
        return false;
    }
    up_reproj = true;

    for (int i = 0; i < 6; i++) { /* the system can still be moving the headset out of its own screen */
        at_90hz = i % 3 == 2;
        rc = F->sceHmd2ReprojectionEnableVrMode(at_90hz ? MODE_90HZ : MODE_120HZ);
        say("EnableVrMode(%d Hz) -> 0x%x", at_90hz ? 90 : 120, (unsigned)rc);
        if (!rc)
            break;
        F->sceKernelUsleep(2000000);
    }
    if (rc) {
        B->code = (uint32_t)rc;
        B->result = R_OUTPUT_REFUSED;
        return false;
    }
    up_vr = true;
    const uint64_t began = F->sceKernelGetProcessTime();
    B->result = R_OUTPUT;
    port = F->sceVideoOutOpen(0xff, 32, 0, NULL);
    say("headset port -> 0x%x", (unsigned)port);
    if (port < 0) {
        B->code = (uint32_t)port;
        return false;
    }
    VideoBuffer vb[NBUF];
    uint8_t attr[80];
    memset(vb, 0, sizeof vb);
    memset(attr, 0, sizeof attr);
    for (int i = 0; i < NBUF; i++)
        vb[i].data = &sets[i];
    F->sceVideoOutSetBufferAttribute2(attr, 0x8000000000000000ull, 0, TEX_W, EYE_H, 0, 0, 0);
    rc = F->sceVideoOutRegisterBuffers2(port, 0, 0, vb, NBUF, attr, 0x10, NULL);
    say("register the picture -> 0x%x", (unsigned)rc);
    if (rc) {
        B->code = (uint32_t)rc;
        return false;
    }
    up_buffers = true;
    rc = F->sceVideoOutConfigureOutput(port, at_90hz ? MODE_90HZ : MODE_120HZ, NULL, NULL, 0);
    const int half = F->sceHmd2ReprojectionSetRenderConfig(!at_90hz, 0, 0);
    say("output -> 0x%x, %s -> 0x%x", (unsigned)rc, at_90hz ? "one picture every refresh" : "one picture every two refreshes", (unsigned)half);

    uint64_t v[32], first = 0, now = 0;
    bool any = false;
    while (F->sceKernelGetProcessTime() - began < 6000000) {
        memset(v, 0, sizeof v);
        if (!F->sceVideoOutGetVblankStatus(port, v)) {
            now = v[0];
            if (!any)
                first = now;
            any = true;
            if (now >= first + 3 && F->sceKernelGetProcessTime() - began >= SETTLE_US)
                break;
        }
        F->sceKernelUsleep(5000);
    }
    say("headset refreshes seen: %d", (int)(now - first));
    return true;
}

static bool head(uint64_t time, Pose *p) {
    struct { uint32_t size; int32_t handle; uint64_t r0, time, r1; } q = {.size = 0x20, .handle = hmd, .time = time};
    static uint8_t r[0x400];
    uint32_t valid;
    memset(r, 0, sizeof r);
    if (F->sceVrTracker2GetResult(&q, r))
        return false;
    memcpy(&valid, r + 4, 4);
    if (!valid)
        return false;
    memcpy(p->pos, r + 0x60, 12);
    memcpy(p->quat, r + 0x70, 16);
    return true;
}

static void layer_for(uint8_t out[0x148], const Pose *p, uint64_t time, uint64_t frame) {
    const float right[4] = {fov[1], fov[0], fov[2], fov[3]};
    uint32_t *u = (uint32_t *)(void *)out;
    memset(out, 0, 0x148);
    u[0x00 / 4] = 0x10;
    u[0x08 / 4] = u[0x10 / 4] = TEX_W;
    u[0x0c / 4] = u[0x14 / 4] = EYE_H;
    u[0x18 / 4] = 0x92; /* sampler: clamp, bilinear */
    u[0x1c / 4] = 0x00fff000;
    u[0x20 / 4] = 0x05500000;
    u[0x28 / 4] = u[0x38 / 4] = u[0x40 / 4] = EYE_W; /* left half; right half and its offset */
    u[0x2c / 4] = u[0x3c / 4] = EYE_H;
    memcpy(out + 0x48, fov, 16);
    memcpy(out + 0x58, right, 16);
    memcpy(out + 0x68, p->pos, 12);
    memcpy(out + 0x74, p->quat, 16);
    memcpy(out + 0x88, &time, 8);
    memcpy(out + 0x90, &frame, 8);
    u[0x98 / 4] = 100;
    u[0xa0 / 4] = u[0xa8 / 4] = EYE_W;
    u[0xa4 / 4] = u[0xac / 4] = EYE_H;
}

/* The first third follows the head; then the picture stays where it was, so the head can move over it. */
static void show(void) {
    static uint8_t layer[0x148] __attribute__((aligned(16)));
    const uint64_t start = F->sceKernelGetProcessTime(), length = B->seconds * 1000000ull, period = at_90hz ? 11111 : 16667;
    Pose pose = {{0, 0, 0}, {0, 0, 0, 1}};
    uint64_t last = 0, now, reported = start;
    int tracked = 0, full = 0, failed = 0;
    bool fixed = false, told = false;
    B->result = R_FRAMES;
    for (uint64_t frame = 1; (now = F->sceKernelGetProcessTime()) - start < length && !B->stop; frame++) {
        if (last && last + period - 300 > now)
            F->sceKernelUsleep((unsigned)(last + period - 300 - now));
        last = F->sceKernelGetProcessTime();
        int rc = F->sceHmd2ReprojectionBeginFrame(frame);
        for (int t = 0; (uint32_t)rc == QUEUE_FULL && t < 60; t++) {
            full++;
            F->sceKernelUsleep(1000);
            rc = F->sceHmd2ReprojectionBeginFrame(frame);
        }
        if (rc) {
            B->code = (uint32_t)rc;
            if (failed++ < 5)
                say("BeginFrame %d -> 0x%x", (int)frame, (unsigned)rc);
            if (failed == 60)
                break;
            frame--;
            continue;
        }
        uint64_t display = 0;
        F->sceHmd2ReprojectionGetPredictedDisplayTime(frame, &display);
        if (!display)
            display = F->sceKernelGetProcessTime() + 20000;
        if (now - start > length / 3 && !fixed && tracked) {
            fixed = true;
            say("the picture stays in place from frame %d", (int)frame);
        }
        Pose p;
        if (head(display, &p)) {
            tracked++;
            if (!fixed)
                pose = p;
            if (!told || now - reported > 5000000) {
                told = true;
                reported = now;
                say("head at frame %d: %f %f %f, turn %f %f %f %f", (int)frame, (double)p.pos[0], (double)p.pos[1], (double)p.pos[2],
                    (double)p.quat[0], (double)p.quat[1], (double)p.quat[2], (double)p.quat[3]);
            }
        }
        const unsigned b = (unsigned)(frame % NBUF);
        draw_mark((uint32_t *)((uint8_t *)m_eyes.va + TEX_BYTES * b), (uint32_t)frame);
        layer_for(layer, &pose, display, frame);
        struct { void *layers; int32_t count, pad; void *ext; } param = {layer, 1, 0, NULL};
        const int r1 = F->sceHmd2ReprojectionSetParam(b, frame, &param, NULL);
        const int r2 = F->sceVideoOutSubmitFlip(port, (int)b, 2, (int64_t)frame);
        if (r1 || r2) {
            B->code = (uint32_t)(r1 ? r1 : r2);
            if (failed++ < 5)
                say("frame %d: SetParam 0x%x, SubmitFlip 0x%x", (int)frame, (unsigned)r1, (unsigned)r2);
            if (failed == 60)
                break;
        } else
            B->vr_frames++;
    }
    const double s = (double)(F->sceKernelGetProcessTime() - start) / 1e6;
    say("frames shown %d in %f s (%f per second), with the head tracked %d, queue full %d, failed %d", (int)B->vr_frames, s,
        s > 0 ? (double)B->vr_frames / s : 0.0, tracked, full, failed);
    if (B->vr_frames > 60 && failed < 60)
        B->result = R_SHOWN;
}

static void shut_down(void) {
    bool sampling = false; /* the headset may still read our memory: then leave it to the end of the process */
    if (up_vr) {
        const int rc = F->sceHmd2ReprojectionDisableVrMode();
        say("DisableVrMode -> 0x%x", (unsigned)rc);
        sampling |= rc != 0;
    }
    if (up_buffers) {
        int rc = 0;
        for (int i = 0; i < 50; i++) {
            rc = F->sceVideoOutUnregisterBuffers(port, 0);
            if ((uint32_t)rc != VIDEO_BUSY)
                break;
            F->sceKernelUsleep(10000);
        }
        say("unregister the picture -> 0x%x", (unsigned)rc);
        sampling |= rc != 0;
    }
    if (port >= 0)
        say("close the headset port -> 0x%x", (unsigned)F->sceVideoOutClose(port));
    if (up_device)
        F->sceVrTracker2UnregisterDevice(hmd);
    if (up_tracker) {
        const int rc = F->sceVrTracker2Finalize();
        say("tracker finalized -> 0x%x", (unsigned)rc);
        if (rc)
            m_tracker.va = NULL;
    }
    if (up_reproj) {
        const int rc = F->sceHmd2ReprojectionTerminate();
        say("reprojection terminated -> 0x%x", (unsigned)rc);
        sampling |= rc != 0;
    }
    if (hmd >= 0)
        F->sceHmd2Close(hmd);
    if (up_hmd2)
        say("sceHmd2Terminate -> 0x%x", (unsigned)F->sceHmd2Terminate());
    if (sampling)
        say("the headset's memory stays allocated until the game closes");
    else {
        release(&m_eyes);
        release(&m_display);
        release(&m_work);
    }
    release(&m_tracker);
}

static void *run(void *arg) {
    (void)arg;
    int64_t at = 0;
    uint64_t size = 0;
    int rc = F->sceKernelAvailableDirectMemorySize(0, DIRECT_END, 0x10000, &at, &size);
    say("largest free block of direct memory -> 0x%x: %d MB", (unsigned)rc, (int)(size >> 20));
    const int a = F->sceSysmoduleLoadModule(0x12a), b = F->sceSysmoduleLoadModule(0x12b);
    say("load libSceHmd2 -> 0x%x, libSceVrTracker2 -> 0x%x", (unsigned)a, (unsigned)b);
    if (a || b) {
        B->code = (uint32_t)(a ? a : b);
        B->result = R_LIBRARIES;
    } else {
        __atomic_store_n(&B->state, S_WANT_VR_SYMBOLS, __ATOMIC_RELEASE);
        while (__atomic_load_n(&B->state, __ATOMIC_ACQUIRE) == S_WANT_VR_SYMBOLS && !B->stop)
            F->sceKernelUsleep(10000);
        if (B->state == S_VR_SYMBOLS_READY) {
            if (bring_up_devices() && bring_up_output())
                show();
            shut_down();
        } else
            B->result = R_LIBRARIES;
    }
    say("end of the test");
    __atomic_store_n(&B->state, S_DONE, __ATOMIC_RELEASE);
    return NULL;
}

/* Called by the game once per frame. */
__attribute__((visibility("default"))) void vr_frame(Block *b) {
    static bool started;
    b->game_frames++;
    if (started)
        return;
    started = true;
    B = b;
    F = &b->f;
    void *attr = NULL, *thread = NULL;
    int rc = F->scePthreadAttrInit(&attr);
    if (!rc)
        rc = F->scePthreadAttrSetstacksize(&attr, 512 * 1024);
    if (!rc)
        rc = F->scePthreadCreate(&thread, &attr, run, NULL, "RE2R-PS5-VR");
    if (attr)
        F->scePthreadAttrDestroy(&attr);
    say("own thread -> 0x%x", (unsigned)rc);
    if (rc) {
        B->code = (uint32_t)rc;
        B->result = R_THREAD;
        __atomic_store_n(&B->state, S_DONE, __ATOMIC_RELEASE);
    }
}
