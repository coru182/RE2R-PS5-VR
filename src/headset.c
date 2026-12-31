// SPDX-License-Identifier: GPL-3.0-or-later
/* The PS VR2: libraries, tracking and output. Every step logs what the system answered.
 *
 * The parameter layouts of libSceHmd2, libSceVrTracker2 and the headset's VideoOut port are the ones
 * documented by PS5VR, HLA-PSVR2, AstroBotVR2, VIVR and botw-bettervr-ps5 (all GPL-3.0). */
#include "module.h"

#define NOT_VR_APP 0x8A72001Fu
#define NOT_CONNECTED 0x8A720007u
#define VIDEO_BUSY 0x80290009u
#define LIB_HEADSET 0x12au
#define LIB_HEAD 0x12bu
#define MODE_120HZ 0x2000Full
#define MODE_90HZ 0x2000Cull
#define MODE_USUAL 1ull    /* what the TV gets from a game that asks for nothing in particular */
#define SETTLE_US 2000000u /* the headset's link retrains after VR mode starts; earlier flips wedge its queue */
#define LEAD_US 7000u      /* how early the system starts its last correction before each refresh: its maximum */
#define MOST 8             /* pictures */
#define TURNED_OFF 2u      /* what the headset says of itself; 0 is ready */

typedef struct { void *data, *metadata, *r0, *r1; } VideoBuffer;
typedef struct { void *layers; uint32_t count, pad; } LayerSet;

float fov[4], eye_gap = 0.063f, refresh_us = 11111, picture_us = 11111;
static Mem m_tracker, m_work, m_display;
static int hmd = -1, port = -1;
static bool up_hmd2, up_tracker, up_device, up_reproj, up_vr, up_buffers, in_use, gazing;
static uint8_t layers[MOST][LAYER_BYTES] __attribute__((aligned(16)));
static LayerSet sets[MOST];

static bool fail(int result, int rc) {
    B->code = (uint32_t)rc;
    B->result = (uint32_t)result;
    return false;
}

/* Its output is asked for once it is on: before, the system would cover the game with a screen of its own. The game goes on. */
static bool wait_ready(void) {
    static bool all_the_same; /* it says something else, and it was not worth waiting */
    for (int i = 0; !B->stop; i++) {
        uint8_t info[64] = {0};
        uint32_t status;
        const int rc = F->sceHmd2GetDeviceInformation(info);
        memcpy(&status, info, 4);
        if (!rc && !status) {
            if (i)
                say("the headset is ready, %d seconds later", i / 2);
            return true;
        }
        if (status != TURNED_OFF && all_the_same)
            return true;
        if (i == 2) {
            say("the headset is not ready -> 0x%x, status %d: waiting for it", (unsigned)rc, (int)status);
            say("@headset");
        }
        if (status != TURNED_OFF && i >= 40) {
            say("still not ready -> 0x%x, status %d: asking for its output all the same", (unsigned)rc, (int)status);
            return all_the_same = true;
        }
        B->alive++;
        F->sceKernelUsleep(500000);
    }
    return false;
}

/* Loads both libraries. The loader finds their functions. */
static bool load(void) {
    const int a = F->sceSysmoduleLoadModule(LIB_HEADSET), b = F->sceSysmoduleLoadModule(LIB_HEAD);
    if (a || b) {
        say("load libSceHmd2 -> 0x%x, libSceVrTracker2 -> 0x%x", (unsigned)a, (unsigned)b);
        return fail(R_LIBRARIES, a ? a : b);
    }
    B->result = R_LIBRARIES;
    __atomic_store_n(&B->state, S_WANT_VR_SYMBOLS, __ATOMIC_RELEASE);
    while (__atomic_load_n(&B->state, __ATOMIC_ACQUIRE) == S_WANT_VR_SYMBOLS && !B->stop)
        F->sceKernelUsleep(10000);
    return B->state == S_VR_SYMBOLS_READY;
}
static bool start_library(void) {
    uint8_t init[16] = {0};
    float f[16] = {0};
    int user = -1, rc = F->sceHmd2Initialize(init);
    if (rc) {
        say("sceHmd2Initialize -> 0x%x", (unsigned)rc);
        return fail((uint32_t)rc == NOT_VR_APP ? R_NOT_VR_APP : R_LIBRARIES, rc);
    }
    up_hmd2 = true;
    rc = F->sceHmd2GetFieldOfViewWithoutHandle(f);
    memcpy(fov, f, sizeof fov);
    for (int i = 0; i < 4; i++)
        if (rc || !(fov[i] > 0.5f && fov[i] < 3.f)) {
            say("field of view -> 0x%x: outer %f inner %f top %f bottom %f", (unsigned)rc, (double)f[0], (double)f[1], (double)f[2], (double)f[3]);
            return fail(R_LIBRARIES, rc);
        }
    if (F->sceUserServiceGetInitialUser(&user) || user < 0)
        user = 0xff;
    hmd = F->sceHmd2Open(user, 0, 0, NULL);
    return true;
}

bool headset_open(void) {
    uint8_t info[64] = {0};
    int rc = 0;
    if (!load() || !start_library())
        return false;
    for (int i = 0; (uint32_t)hmd == NOT_CONNECTED && F->sceSysmoduleUnloadModule && !B->stop; i++) {
        if (!i) {
            say("sceHmd2Open -> 0x%x: waiting for the headset", (unsigned)hmd);
            say("@headset");
        }
        /* its library looks for it only once, when it is loaded (VIVR) */
        F->sceHmd2Terminate();
        up_hmd2 = false;
        for (int k = 0; k < (i < 10 ? 20 : 50) && !B->stop; k++) {
            B->alive++;
            F->sceKernelUsleep(100000);
        }
        const int a = F->sceSysmoduleUnloadModule(LIB_HEAD), b = F->sceSysmoduleUnloadModule(LIB_HEADSET);
        if (!i || a || b)
            say("unload libSceVrTracker2 -> 0x%x, libSceHmd2 -> 0x%x", (unsigned)a, (unsigned)b);
        if (a || b || !load() || !start_library())
            break;
    }
    if (hmd < 0)
        say("sceHmd2Open -> 0x%x", (unsigned)hmd);
    if (hmd < 0 || !wait_ready())
        return up_hmd2 ? fail(R_NO_HEADSET, hmd) : false;
    say("field of view: outer %f inner %f top %f bottom %f", (double)fov[0], (double)fov[1], (double)fov[2], (double)fov[3]);
    rc = F->sceHmd2GetDeviceInformation(info);
    uint32_t status;
    memcpy(&status, info, 4);
    say("sceHmd2Open -> 0x%x, information -> 0x%x: status %d, worn %d, lenses %d mm", (unsigned)hmd, (unsigned)rc, (int)status, info[20], info[21]);
    if (!rc && info[21] >= 50 && info[21] <= 80)
        eye_gap = (float)info[21] / 1000.f;

    uint32_t query[8] = {0x20}, need[8] = {0};
    rc = F->sceVrTracker2QueryMemory(query, need);
    say("tracker memory -> 0x%x: 0x%x bytes, align 0x%x", (unsigned)rc, need[1], need[2]);
    if (rc || !need[1])
        return fail(R_TRACKER, rc);
    if (!alloc(&m_tracker, need[1], need[2], "tracker"))
        return false;
    struct { uint32_t size, r0; int32_t prio[2]; uint64_t cpu[2]; void *mem; uint32_t bytes, align; uint8_t rest[0x18]; } tp = {
        .size = 0x48, .prio = {700, 700}, .cpu = {0x1f00, 0x1f00}, .mem = m_tracker.va, .bytes = need[1], .align = need[2]};
    _Static_assert(sizeof tp == 0x48, "tracker parameters");
    rc = F->sceVrTracker2Initialize(&tp);
    say("sceVrTracker2Initialize -> 0x%x", (unsigned)rc);
    if (rc)
        return fail(R_TRACKER, rc);
    up_tracker = true;
    rc = F->sceVrTracker2RegisterDevice(0, hmd);
    say("tracker: register the headset -> 0x%x", (unsigned)rc);
    if (rc)
        return fail(R_TRACKER, rc);
    up_device = true;
    return true;
}

/* What the console sends to the TV: it goes into the report, because the headset can depend on it. */
static void tell_of_tv(void) {
    struct { uint32_t size, range; uint64_t hz, flags, r[6]; } s;
    memset(&s, 0, sizeof s);
    if (!F->sceVideoOutGetOutputStatus)
        return;
    const int rc = F->sceVideoOutGetOutputStatus(picture_output(), &s);
    say("the TV -> 0x%x: %s, picture of kind %d, refreshes of kind 0x%X, flags 0x%X", (unsigned)rc, s.range == 2 ? "with HDR" : s.range == 1 ? "without HDR" : "HDR not known",
        (int)s.size, s.hz, s.flags);
}

bool headset_start(const uint32_t (*textures)[2][8], int n, uint32_t w, uint32_t h, bool slow) {
    const SizeAlign work = F->sceHmd2ReprojectionQueryBufferSizeAlign(), display = F->sceHmd2ReprojectionQueryDisplayBufferSizeAlign();
    if (!work.size || !display.size || work.size > 1ull << 30 || display.size > 1ull << 30 || n > MOST)
        return fail(R_REPROJECTION, 0);
    if (!alloc(&m_work, work.size, 0, "reprojection") || !alloc(&m_display, display.size, 0, "headset display"))
        return false;

    struct { void *work, *display; uint32_t prio; int32_t cpu; uint32_t pipe, queue; uint8_t r0[16]; uint32_t lead, r1[5]; } rp = {
        .work = m_work.va, .display = m_display.va, .prio = 256, .cpu = 0x1f00, .pipe = 1, .lead = LEAD_US};
    _Static_assert(sizeof rp == 72 && offsetof(__typeof__(rp), lead) == 0x30, "reprojection parameters");
    int rc = 0;
    if (!up_reproj) {
        rc = F->sceHmd2ReprojectionInitialize(&rp, NULL);
        say("sceHmd2ReprojectionInitialize -> 0x%x", (unsigned)rc);
    }
    if (rc) { /* the lead is the only thing in there that not every firmware may take */
        rp.lead = 0;
        rc = F->sceHmd2ReprojectionInitialize(&rp, NULL);
        say("with the system's own lead -> 0x%x", (unsigned)rc);
    }
    if (rc)
        return fail(R_REPROJECTION, rc);
    up_reproj = true;

    bool at_90hz = false;
    rc = -1;
    tell_of_tv();
    for (int i = 0; i < 9 && rc && wait_ready() && !B->stop; i++) { /* the system can still be moving the headset out of its own screen */
        if (i) {
            B->alive++;
            F->sceKernelUsleep(2000000);
        }
        if (i == 3) { /* neither way: it can be for what the game has asked for the TV */
            say("the TV's output, as usual -> 0x%x", (unsigned)F->sceVideoOutConfigureOutput(picture_output(), MODE_USUAL, NULL, NULL, 0));
            tell_of_tv();
        }
        at_90hz = slow == (i % 3 == 2);
        rc = F->sceHmd2ReprojectionEnableVrMode(at_90hz ? MODE_90HZ : MODE_120HZ);
        say("EnableVrMode(%d Hz) -> 0x%x", at_90hz ? 90 : 120, (unsigned)rc);
    }
    if (rc)
        return fail(R_OUTPUT_REFUSED, rc);
    up_vr = in_use = true;
    refresh_us = at_90hz ? 11111 : 8333;
    const uint64_t began = now();
    port = F->sceVideoOutOpen(0xff, 32, 0, NULL);
    say("headset port -> 0x%x", (unsigned)port);
    if (port < 0)
        return fail(R_OUTPUT, port);
    VideoBuffer vb[MOST];
    uint8_t attr[80];
    memset(vb, 0, sizeof vb);
    memset(attr, 0, sizeof attr);
    memset(layers, 0, sizeof layers);
    for (int i = 0; i < n; i++) {
        layers[i][0] = 0x10;
        memcpy(layers[i] + 0x04, textures[i][0], 32);
        memcpy(layers[i] + 0x24, textures[i][1], 32);
        sets[i] = (LayerSet){layers[i], 1, 0};
        vb[i].data = &sets[i];
    }
    F->sceVideoOutSetBufferAttribute2(attr, 0x8000000000000000ull, 0, w, h, 0, 0, 0);
    rc = F->sceVideoOutRegisterBuffers2(port, 0, 0, vb, n, attr, 0x10, NULL);
    say("register %d pictures of %d x %d -> 0x%x", n, (int)w, (int)h, (unsigned)rc);
    if (rc)
        return fail(R_OUTPUT, rc);
    up_buffers = true;
    rc = F->sceVideoOutConfigureOutput(port, at_90hz ? MODE_90HZ : MODE_120HZ, NULL, NULL, 0);
    const int half = F->sceHmd2ReprojectionSetRenderConfig(!at_90hz, 0, 0);
    say("output -> 0x%x, %s -> 0x%x", (unsigned)rc, at_90hz ? "one picture every refresh" : "one picture every two refreshes", (unsigned)half);

    uint64_t v[32], first = 0, seen = 0, half_way[2] = {0};
    bool any = false;
    while (now() - began < 6000000) {
        memset(v, 0, sizeof v);
        if (!F->sceVideoOutGetVblankStatus(port, v)) {
            seen = v[0];
            if (!any)
                first = seen;
            any = true;
            if (now() - began < SETTLE_US / 2 || !half_way[1])
                memcpy(half_way, v, sizeof half_way);
            if (seen >= first + 3 && now() - began >= SETTLE_US)
                break;
        }
        B->alive++;
        F->sceKernelUsleep(5000);
    }
    /* the real time between refreshes, by its own count */
    const float real = seen > half_way[0] ? (float)(v[1] - half_way[1]) / (float)(seen - half_way[0]) : 0;
    if (absf(real / refresh_us - 1) < 0.03f)
        refresh_us = real;
    picture_us = at_90hz ? refresh_us : 2 * refresh_us;
    say("headset refreshes seen: %d, one every %f us; a picture every %f us", (int)(seen - first), (double)real, (double)picture_us);
    return true;
}

void headset_stop(bool all) {
    if (up_vr) {
        const int rc = F->sceHmd2ReprojectionDisableVrMode();
        say("DisableVrMode -> 0x%x", (unsigned)rc);
        up_vr = false;
    }
    if (up_buffers) {
        int rc = 0;
        for (int i = 0; i < 50; i++) {
            rc = F->sceVideoOutUnregisterBuffers(port, 0);
            if ((uint32_t)rc != VIDEO_BUSY)
                break;
            F->sceKernelUsleep(10000);
        }
        say("unregister the pictures -> 0x%x", (unsigned)rc);
        up_buffers = false;
    }
    if (port >= 0)
        say("close the headset port -> 0x%x", (unsigned)F->sceVideoOutClose(port));
    port = -1;
    if (up_reproj && all)
        say("reprojection terminated -> 0x%x", (unsigned)F->sceHmd2ReprojectionTerminate());
    up_reproj = up_reproj && !all;
}

void headset_close(void) {
    headset_stop(true);
    if (up_device)
        F->sceVrTracker2UnregisterDevice(hmd);
    if (up_tracker) {
        const int rc = F->sceVrTracker2Finalize();
        say("tracker finalized -> 0x%x", (unsigned)rc);
        if (!rc)
            release(&m_tracker);
    }
    if (gazing)
        F->sceHmd2InternalGazeStop();
    gazing = false;
    if (hmd >= 0)
        F->sceHmd2Close(hmd);
    if (up_hmd2)
        say("sceHmd2Terminate -> 0x%x", (unsigned)F->sceHmd2Terminate());
    up_device = up_tracker = up_hmd2 = false;
    hmd = -1;
    if (!in_use) { /* once it has been on, the system can still be reading them: they stay until the game closes */
        release(&m_display);
        release(&m_work);
    }
}

bool headset_worn(void) {
    uint8_t info[64] = {0};
    return F->sceHmd2GetDeviceInformation(info) || info[20]; /* if it cannot be known, yes */
}

int headset_begin(uint64_t frame, uint64_t *display) {
    const int rc = F->sceHmd2ReprojectionBeginFrame(frame);
    if (rc)
        return rc;
    *display = 0;
    F->sceHmd2ReprojectionGetPredictedDisplayTime(frame, display);
    if (!*display)
        *display = now() + 20000;
    return 0;
}

int tracker_pose(int handle, uint64_t time, Pose *p) {
    struct { uint32_t size; int32_t handle; uint64_t r0, time, r1; } q = {.size = 0x20, .handle = handle, .time = time};
    static uint8_t r[0x400];
    uint32_t valid;
    memset(r, 0, sizeof r);
    const int rc = up_tracker ? F->sceVrTracker2GetResult(&q, r) : -1;
    memcpy(&valid, r + 4, 4);
    if (rc || !valid)
        return rc ? rc : -1;
    memcpy(&p->pos, r + 0x60, 12);
    memcpy(&p->turn, r + 0x70, 16);
    return 0;
}
bool headset_pose(uint64_t time, Pose *p) {
    static int told;
    const int rc = tracker_pose(hmd, time, p);
    if (rc && told++ < 5)
        say("no head from the tracker, %d us ahead: 0x%x", (int)(time - now()), (unsigned)rc);
    return !rc;
}

/* Where the player looks. It starts when the scripts ask for it, and stops a while after they no longer do. */
#define ASKED_US 1000000u   /* they ask in every frame */
#define BLIND_US 3000000u   /* with no eyes seen for this long it starts again: it can begin without them and stay like that (VIVR) */
#define MOST_BLIND_US 30000000u

static struct { uint32_t reads, seen, fresh, refused, again; int last; uint32_t status; float right, up; } gaze;
void headset_gaze(uint64_t t) {
    static uint64_t since, before, wait;
    Link *const k = &B->link;
    const uint64_t asked = k->follow;
    if (!asked || t > asked + ASKED_US) {
        if (gazing)
            say("the eyes of the player are no longer looked at -> 0x%x", (unsigned)F->sceHmd2InternalGazeStop());
        gazing = false;
        if (k->eyes == EYES_ON)
            k->eyes = EYES_OFF;
        return;
    }
    if (k->eyes == EYES_NONE)
        return;
    if (!F->sceHmd2InternalGazeStart || !F->sceHmd2InternalGazeStop || !F->sceHmd2GazeGetResult) {
        say("where the player looks cannot be known: the headset's library has no function for it");
        k->eyes = EYES_NONE;
        return;
    }
    if (!gazing) {
        const int rc = F->sceHmd2InternalGazeStart();
        say("the eyes of the player are looked at from now on -> 0x%x", (unsigned)rc);
        gazing = true;
        since = t;
        wait = BLIND_US;
        k->eyes = EYES_ON;
    }
    const struct { uint32_t size; int32_t handle; uint64_t r; } q = {.size = 0x10, .handle = hmd};
    struct { uint32_t size, status; uint64_t time; uint32_t both; float dir[3]; uint32_t rest[6]; } r;
    _Static_assert(sizeof q == 0x10 && sizeof r == 0x38, "gaze");
    memset(&r, 0, sizeof r);
    r.size = sizeof r;
    const int rc = F->sceHmd2GazeGetResult(&q, &r);
    gaze.reads++;
    gaze.refused += rc != 0;
    gaze.last = rc;
    gaze.status = r.status;
    if (!rc && !r.status && r.both && r.dir[2] < -0.3f && absf(r.dir[0]) <= 1 && absf(r.dir[1]) <= 1) {
        const float at[2] = {r.dir[0] / -r.dir[2], r.dir[1] / -r.dir[2]};
        uint64_t both;
        memcpy(&both, at, 8);
        k->gaze = both;
        __atomic_store_n(&k->gazed, t, __ATOMIC_RELEASE);
        gaze.seen++;
        gaze.fresh += r.time != before;
        gaze.right = at[0];
        gaze.up = at[1];
        before = r.time;
        since = t;
        wait = BLIND_US;
    } else if (t - since > wait) {
        F->sceHmd2InternalGazeStop();
        const int start = F->sceHmd2InternalGazeStart();
        if (gaze.again++ < 10)
            say("no eyes seen for %d seconds, status %d: it starts again -> 0x%x", (int)(wait / 1000000), (int)r.status, (unsigned)start);
        since = t;
        wait = wait * 2 < MOST_BLIND_US ? wait * 2 : MOST_BLIND_US;
    }
}
void headset_gaze_say(void) {
    if (!gaze.reads)
        return;
    say("  the eyes: both seen in %d of %d readings, %d of them new; %d refused, the last answer 0x%x with status %d; started again %d times; the last time they looked %f degrees to the right and %f up", (int)gaze.seen,
        (int)gaze.reads, (int)gaze.fresh, (int)gaze.refused, (unsigned)gaze.last, (int)gaze.status, (int)gaze.again, (double)(57.29578f * angle(gaze.right, 1)), (double)(57.29578f * angle(gaze.up, 1)));
    gaze.reads = gaze.seen = gaze.fresh = gaze.refused = 0;
}

int headset_show(int picture, uint64_t frame, uint64_t display, const View *v) {
    static uint8_t l[0x148] __attribute__((aligned(16)));
    uint32_t *u = (uint32_t *)(void *)l;
    memset(l, 0, sizeof l);
    u[0x00 / 4] = 0x10;
    u[0x08 / 4] = u[0x10 / 4] = v->tex_w;
    u[0x0c / 4] = u[0x14 / 4] = v->tex_h;
    u[0x18 / 4] = 0x92; /* sampler: clamp, bilinear */
    u[0x1c / 4] = 0x00fff000;
    u[0x20 / 4] = 0x05500000;
    for (int eye = 0; eye < 2; eye++) {
        uint32_t *rect = u + (0x28 + 0x10 * eye) / 4;
        rect[0] = v->w;
        rect[1] = v->tex_h;
        rect[2] = v->x[eye];
        memcpy(l + 0x48 + 0x10 * eye, v->edges[eye], 16);
    }
    memcpy(l + 0x68, &v->pos, 12);
    memcpy(l + 0x74, &v->turn, 16);
    memcpy(l + 0x88, &display, 8);
    memcpy(l + 0x90, &frame, 8);
    u[0x98 / 4] = 100;
    u[0xa0 / 4] = u[0xa8 / 4] = v->w;
    u[0xa4 / 4] = u[0xac / 4] = v->tex_h;
    struct { void *layers; int32_t count, pad; void *ext; } param = {l, 1, 0, NULL};
    const int rc = F->sceHmd2ReprojectionSetParam((uint32_t)picture, frame, &param, NULL);
    const int flip = F->sceVideoOutSubmitFlip(port, picture, 2, (int64_t)frame);
    return rc ? rc : flip;
}

bool headset_refreshed(uint64_t *at) {
    uint64_t v[32] = {0};
    if (F->sceVideoOutGetVblankStatus(port, v))
        return false;
    *at = v[1];
    return true;
}
