// SPDX-License-Identifier: GPL-3.0-or-later
/* Runs inside the game: brings the PS VR2 up on its own thread and shows the game's picture in it, on a
 * big screen, until the game closes. */
#include "module.h"

#define QUEUE_FULL 0x8A72001Au
#define AGAIN_US 25000u     /* with no new picture for this long, the last one again: the head keeps moving */
#define FULL_US 30000u      /* how long to insist when the headset's queue is full */
#define TROUBLE_US 2000000u /* the headset refuses pictures for this long: turn its output off and on */
#define HOLD_US 1500000u
#define L3 0x2u
#define R3 0x4u
#define PAD_TAKEN 0x80000000u /* the system is using it */

/* Both sticks pressed: 1 when they are let go soon, 2 when they are held. */
static int sticks(void) {
    static uint8_t data[1024];
    static uint64_t since, asked;
    static int handle = -1;
    static bool used;
    const uint64_t t = now();
    uint32_t b = 0;
    if (!F->scePadGetHandle || !F->scePadReadState)
        return 0;
    if (handle < 0) {
        int user = -1;
        if (t - asked < 1000000)
            return 0;
        asked = t;
        F->sceUserServiceGetInitialUser(&user);
        handle = F->scePadGetHandle(user, 0, 0);
        if (handle >= 0)
            say("controller: 0x%x", (unsigned)handle);
        return 0;
    }
    if (!F->scePadReadState(handle, data))
        memcpy(&b, data, 4);
    if ((b & (L3 | R3 | PAD_TAKEN)) != (L3 | R3)) {
        const bool tap = since && !used;
        since = 0;
        return tap;
    }
    if (!since) {
        since = t;
        used = false;
    } else if (!used && t - since > HOLD_US) {
        used = true;
        return 2;
    }
    return 0;
}

static bool jumped(const Pose *a, const Pose *b) { /* the system found itself in the room again */
    const Vec d = sub(a->pos, b->pos);
    const float same = a->turn.x * b->turn.x + a->turn.y * b->turn.y + a->turn.z * b->turn.z + a->turn.w * b->turn.w;
    return dot(d, d) > 0.3f * 0.3f || absf(same) < 0.96f; /* 30 cm, 32 degrees */
}

/* Shows pictures until something is wrong with the output (false) or it is time to stop (true). */
static uint64_t vr_frame_number;
static bool plain; /* the pictures are read plain, and the game writes them so. If not, compressed, as always */
static bool show(void) {
    const uint64_t start = now();
    uint64_t good = start, told = start, looked = 0, place_at = 0;
    uint32_t last = picture_done(), begun_at = last, shown = 0, again = 0, full = 0, failed = 0, tracked = 0, places = 0;
    Pose head = {{0, 0, 0}, {0, 0, 0, 1}};
    bool have_pose = false, worn = false;
    int samples = 0;
    say("showing the game's picture, %s", plain ? "plain" : "as it is");
    while (!B->stop) {
        B->alive++;
        /* the next finished picture */
        uint64_t t = now();
        const uint64_t from = t;
        uint32_t done;
        while ((done = picture_done()) == last && (t = now()) - from < AGAIN_US)
            F->sceKernelUsleep(300);
        if (done != last && t - start > 20000000 && samples < 8) { /* how long a frame takes from the CPU to here */
            samples++;
            say("  picture %d after %d us, frame being built %d, game updates %d", (int)done, (int)(t - from), (int)picture_next(), (int)B->game_frames);
        }
        again += done == last;
        last = done;

        switch (sticks()) {
        case 1:
            if (have_pose) {
                screen_place(&head, true);
                say("screen placed with the sticks");
            }
            break;
        case 2:
            plain = !plain;
            say("the picture is read %s", plain ? "plain" : "as it is");
            picture_ask(plain);
            break;
        }

        uint64_t display = 0;
        int rc;
        while ((uint32_t)(rc = headset_begin(vr_frame_number + 1, &display)) == QUEUE_FULL && now() - t < FULL_US) {
            full++;
            F->sceKernelUsleep(1000);
        }
        t = now();
        if (rc) {
            if ((uint32_t)rc != QUEUE_FULL && failed++ < 5)
                say("BeginFrame %d -> 0x%x", (int)vr_frame_number + 1, (unsigned)rc);
            if (t - good > TROUBLE_US) {
                say("no picture taken for %d ms: 0x%x", (int)((t - good) / 1000), (unsigned)rc);
                break;
            }
            F->sceKernelUsleep(1000);
            continue;
        }
        vr_frame_number++;

        if (t - looked > 500000) {
            const bool on = headset_worn();
            looked = t;
            if (on != worn)
                say("headset %s", on ? "put on" : "taken off");
            if (on && !worn)
                place_at = t + 1000000;
            worn = on;
        }
        Pose p;
        if (headset_pose(display, &p)) {
            tracked++;
            if (!have_pose || (place_at && t > place_at) || jumped(&p, &head) || screen_lost(&p)) {
                screen_place(&p, false);
                places++;
                place_at = 0;
            }
            head = p;
            have_pose = true;
        }
        View v;
        screen_view(&v, &head);
        last = picture_done();
        const int bad = headset_show(picture_of(last) + (picture_plain() ? 3 : 0), vr_frame_number, display, &v);
        if (bad) {
            if (failed++ < 5)
                say("frame %d -> 0x%x", (int)vr_frame_number, (unsigned)bad);
            if (t - good > TROUBLE_US)
                break;
            continue;
        }
        good = t;
        shown++;
        B->vr_frames++;
        if (t - told > (t - start < 120000000 ? 10000000u : 60000000u)) {
            const float s = (float)(t - told) / 1e6f;
            say("%d s: game %f and headset %f pictures per second, %d again, %d waits, %d failed, screen placed %d times; head %f %f %f, turn %f %f %f %f, tracked %d of %d",
                (int)((t - start) / 1000000), (double)((float)(last - begun_at) / s), (double)((float)shown / s), (int)again, (int)full, (int)failed, (int)places,
                (double)head.pos.x, (double)head.pos.y, (double)head.pos.z, (double)head.turn.x, (double)head.turn.y, (double)head.turn.z, (double)head.turn.w, (int)tracked, (int)shown);
            told = t;
            begun_at = last;
            shown = again = full = failed = tracked = places = 0;
        }
    }
    return B->stop;
}

static void play(void) {
    static uint32_t textures[6][2][8];
    if (!picture_open()) {
        B->result = R_PICTURE;
        return;
    }
    for (int i = 0; i < 6; i++) {
        picture_texture(textures[i][0], i % 3, i < 3);
        memcpy(textures[i][1], textures[i][0], 32);
    }
    const uint32_t *const w = textures[0][0];
    say("picture 0 is read with %x %x %x %x %x %x %x %x", w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7]);
    if (!headset_open() || !headset_start(textures, 6, picture_w, picture_h))
        return;
    for (unsigned wait = 2;;) {
        const uint32_t before = B->vr_frames;
        B->result = R_SHOWN;
        if (show())
            break;
        if (B->vr_frames - before > 1800)
            wait = 2;
        do { /* the headset can be off, or the system can be using it */
            headset_stop();
            say("the headset's output starts again in %d seconds", (int)wait);
            for (unsigned i = 0; i < wait * 10 && !B->stop; i++) {
                B->alive++;
                F->sceKernelUsleep(100000);
            }
            wait = wait < 30 ? wait * 2 : wait;
        } while (!B->stop && !headset_start(textures, 6, picture_w, picture_h));
    }
    picture_ask(false);
}

static volatile bool ready; /* the game's thread has finished with the log */
static void *run(void *arg) {
    (void)arg;
    int64_t at = 0;
    uint64_t size = 0;
    while (!ready)
        F->sceKernelUsleep(1000);
    int rc = F->sceKernelAvailableDirectMemorySize(0, 16ll << 30, 0x10000, &at, &size);
    say("largest free block of direct memory -> 0x%x: %d MB", (unsigned)rc, (int)(size >> 20));
    const int a = F->sceSysmoduleLoadModule(0x12a), b = F->sceSysmoduleLoadModule(0x12b);
    say("load libSceHmd2 -> 0x%x, libSceVrTracker2 -> 0x%x", (unsigned)a, (unsigned)b);
    B->result = R_LIBRARIES;
    if (a || b)
        B->code = (uint32_t)(a ? a : b);
    else {
        __atomic_store_n(&B->state, S_WANT_VR_SYMBOLS, __ATOMIC_RELEASE);
        while (__atomic_load_n(&B->state, __ATOMIC_ACQUIRE) == S_WANT_VR_SYMBOLS && !B->stop)
            F->sceKernelUsleep(10000);
        if (B->state == S_VR_SYMBOLS_READY) {
            play();
            headset_close();
        }
    }
    say("end");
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
    __atomic_store_n(&ready, true, __ATOMIC_RELEASE);
}
