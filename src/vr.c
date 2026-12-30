// SPDX-License-Identifier: GPL-3.0-or-later
/* Runs inside the game: brings the PS VR2 up on its own thread and shows the game's pictures in it until
 * the game closes. How each one was drawn is in its Shot: with nothing special (menus, films) it goes on
 * a big screen; with one half for each eye, it is what the player sees around. */
#include "module.h"

#define QUEUE_FULL 0x8A72001Au
#define AGAIN_US 25000u     /* with no new picture for this long, the last one again: the head keeps moving */
#define FULL_US 30000u      /* how long to insist when the headset's queue is full */
#define TROUBLE_US 2000000u /* the headset refuses pictures for this long: turn its output off and on */
#define HOLD_US 1500000u
#define OFF_US 4000000u     /* taken off for this long, the TV gets its whole picture back */
#define TELL_US 4000u       /* the scripts get the head's pose this often */
#define NEAR_US 20000u      /* how far ahead it is asked for, if the tracker does not go as far as it should */
#define L3 0x2u
#define R3 0x4u
#define L1 0x400u
#define R1 0x800u
#define SQUARE 0x8000u
#define PAD_TAKEN 0x80000000u /* the system is using it */

/* Both sticks pressed: let go soon, or held, alone or with one of these. */
enum { TAPPED = 1, HELD, HELD_L1, HELD_R1, HELD_SQUARE };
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
        return tap ? TAPPED : 0;
    }
    if (!since) {
        since = t;
        used = false;
    } else if (!used && t - since > HOLD_US) {
        used = true;
        return b & L1 ? HELD_L1 : b & R1 ? HELD_R1 : b & SQUARE ? HELD_SQUARE : HELD;
    }
    return 0;
}

static bool jumped(const Pose *a, const Pose *b) { /* the system found itself in the room again */
    const Vec d = sub(a->pos, b->pos);
    const float same = a->turn.x * b->turn.x + a->turn.y * b->turn.y + a->turn.z * b->turn.z + a->turn.w * b->turn.w;
    return dot(d, d) > 0.3f * 0.3f || absf(same) < 0.96f; /* 30 cm, 32 degrees */
}

/* ---- between the scripts and this side */
static float ahead_us = 45000; /* from the moment a picture starts to be built until it is seen: measured */
static void tell_pose(uint64_t t, bool at_once) {
    static uint64_t last;
    Link *k = &B->link;
    Pose p;
    if (t - last < TELL_US && !at_once)
        return;
    last = t;
    if (!headset_pose(t + (uint64_t)ahead_us, &p) && !headset_pose(t + NEAR_US, &p))
        return;
    __atomic_store_n(&k->lock, k->lock + 1, __ATOMIC_SEQ_CST);
    memcpy(k->pos, &p.pos, 12);
    memcpy(k->turn, &p.turn, 16);
    __atomic_store_n(&k->lock, k->lock + 1, __ATOMIC_SEQ_CST);
    k->poses++;
}
static bool shot_of(uint32_t frame, Shot *to) {
    const Shot *s = &B->link.shot[frame % N_SHOTS];
    if (__atomic_load_n(&s->frame, __ATOMIC_ACQUIRE) != frame)
        return false;
    memcpy(to, (const void *)s, sizeof *to);
    __atomic_thread_fence(__ATOMIC_ACQUIRE);
    return s->frame == frame;
}
static float turned_from(const Quat *a, const float *b) { /* degrees between both, if there are few */
    const float same = a->x * b[0] + a->y * b[1] + a->z * b[2] + a->w * b[3], rest = 1 - same * same;
    return rest > 0 ? 114.6f * root(rest) : 0;
}
static void inside_view(View *v, const Shot *s) {
    v->tex_w = picture_w;
    v->tex_h = picture_h;
    v->x[0] = 0;
    v->x[1] = v->w = picture_w / 2;
    memcpy(v->edges, s->edges, sizeof v->edges);
    memcpy(&v->pos, s->pos, 12);
    memcpy(&v->turn, s->turn, 16);
}

/* ---- times. Just before each refresh the system turns the last picture to where the head is by then. If it has no time for
 * that, because the picture came late or because the GPU is busy with the game, the view looks double when the head turns. */
static struct {
    uint32_t n, missed, soon, late, phase[4], taken, gpu_n;
    float spare, least, delay, longest, gpu;
} times;
static void times_new(void) {
    memset(&times, 0, sizeof times);
    times.least = 1e6f;
}
static void time_gpu(void) { /* as often as possible: from when it gets a picture, or finishes the one before, until it is ready */
    static uint32_t sent, done;
    static uint64_t sent_at[8], done_at;
    const uint32_t s = picture_sent(), d = picture_done();
    const uint64_t t = now();
    if (s != sent) {
        sent = s;
        sent_at[s % 8] = t;
    }
    if (d == done)
        return;
    if (d == done + 1) {
        const uint64_t from = sent_at[d % 8] > done_at ? sent_at[d % 8] : done_at;
        if (t - from < 100000) {
            times.gpu += (float)(t - from);
            times.gpu_n++;
        }
    }
    done = d;
    done_at = t;
}
static void time_picture(uint64_t frame, uint64_t display) { /* right after it is handed over */
    static uint64_t before, seen_at[16], last;
    const float gap = (float)(int64_t)(display - before), refresh = refresh_us > 12000 ? refresh_us / 2 : refresh_us;
    const uint64_t t = now();
    const float spare = (float)(int64_t)(display - t);
    uint64_t at, which;
    before = display;
    seen_at[frame % 16] = display;
    times.n++;
    times.spare += spare;
    if (spare < times.least)
        times.least = spare;
    if (gap < refresh / 2) /* the same moment as the one before: the system missed a refresh */
        times.missed++;
    else if (gap < refresh_us - refresh / 2)
        times.soon++;
    else if (gap > refresh_us + refresh / 2)
        times.late++;
    if (headset_refreshed(&at) && t >= at)
        times.phase[(uint32_t)((float)((t - at) % (uint32_t)refresh) * 4 / refresh) & 3]++;
    if (headset_took(&which, &at) && which != last && which <= frame && frame - which < 16) {
        const float delay = (float)(int64_t)(at - seen_at[which % 16]);
        last = which;
        times.taken++;
        times.delay += delay;
        if (delay > times.longest || times.taken == 1)
            times.longest = delay;
    }
}
static void times_say(void) {
    const float n = times.n ? (float)times.n : 1;
    say("  times: %d refreshes missed by the system, %d pictures too close and %d too far apart; handed over %d us before they are seen, %d at least; at each quarter of a refresh %d %d %d %d; taken %d us from the moment that was said, %d at most; the GPU needs about %d us",
        (int)times.missed, (int)times.soon, (int)times.late, (int)(times.spare / n), (int)times.least, (int)times.phase[0], (int)times.phase[1], (int)times.phase[2], (int)times.phase[3],
        (int)(times.delay / (float)(times.taken ? times.taken : 1)), (int)times.longest, (int)(times.gpu / (float)(times.gpu_n ? times.gpu_n : 1)));
    times_new();
}

/* Shows pictures until something is wrong with the output (false) or it is time to stop (true). */
static uint64_t vr_frame_number;
static int behind; /* in case the game draws a picture with the cameras of an earlier frame: the player can try 1 and 2 */
static bool plain; /* the pictures are read plain, and the game writes them so. If not, compressed, as always */
static bool show(void) {
    const uint64_t start = now();
    uint64_t good = start, told = start, looked = 0, place_at = 0, seen_on = 0;
    uint32_t last = picture_done(), begun_at = last, shown = 0, again = 0, full = 0, failed = 0, tracked = 0, places = 0, inside = 0, before = SHOW_SCREEN;
    Pose head = {{0, 0, 0}, {0, 0, 0, 1}};
    bool have_pose = false, worn = false;
    float off_sum = 0, off_most = 0; /* between the head that a picture was drawn for and the one that sees it */
    int samples = 0;
    times_new();
    say("showing the game's picture, %s", plain ? "plain" : "as it is");
    while (!B->stop) {
        B->alive++;
        /* the next finished picture */
        uint64_t t = now();
        const uint64_t from = t;
        uint32_t done;
        while (time_gpu(), (done = picture_done()) == last && (t = now()) - from < AGAIN_US) {
            tell_pose(t, false);
            F->sceKernelUsleep(300);
        }
        if (done != last && t - start > 20000000 && samples < 8) { /* how long a frame takes from the CPU to here */
            samples++;
            say("  picture %d after %d us, frame being built %d, game updates %d", (int)done, (int)(t - from), (int)picture_next(), (int)B->game_frames);
        }
        again += done == last;
        last = done;

        switch (sticks()) {
        case TAPPED:
            if (have_pose) {
                screen_place(&head, true);
                B->link.centre++;
                say("centred with the sticks");
            }
            break;
        case HELD:
            B->link.inside = !B->link.inside;
            say("the player asks for %s", B->link.inside ? "the inside of the game" : "the big screen");
            break;
        case HELD_L1:
            plain = !plain;
            say("the picture is read %s", plain ? "plain" : "as it is");
            picture_ask(plain);
            break;
        case HELD_R1:
            behind = behind == 2 ? 0 : behind + 1;
            say("each picture goes with the head of %d frames before", behind);
            break;
        case HELD_SQUARE:
            B->link.change++;
            say("the player asks for the next way of drawing");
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
            if (on)
                seen_on = t;
            B->link.on = t - seen_on < OFF_US;
        }
        Pose p;
        if (headset_pose(display, &p)) {
            tracked++;
            const bool anew = !have_pose || (place_at && t > place_at) || jumped(&p, &head);
            if (anew || screen_lost(&p)) {
                screen_place(&p, false);
                places++;
                place_at = 0;
                if (anew) {
                    tell_pose(t, true); /* the scripts centre with the new one */
                    B->link.centre++;
                }
            }
            head = p;
            have_pose = true;
        }
        View v;
        Shot shot;
        last = picture_done();
        const uint32_t how = shot_of(last - (uint32_t)behind, &shot) ? shot.show : SHOW_SCREEN;
        if (how == SHOW_INSIDE) {
            inside_view(&v, &shot);
            inside++;
            const float off = turned_from(&head.turn, shot.turn);
            off_sum += off;
            if (off > off_most)
                off_most = off;
            if (display > shot.built && display - shot.built < 200000)
                ahead_us += ((float)(display - shot.built) - ahead_us) * 0.05f;
        } else
            screen_view(&v, &head);
        if (how == SHOW_NOTHING)
            for (int i = 0; i < 8; i++)
                v.edges[i / 4][i % 4] = 0.0001f;
        if (how != before)
            say("picture %d: %s", (int)last, how == SHOW_INSIDE ? "inside the game" : how == SHOW_SCREEN ? "on the big screen" : "hidden");
        before = how;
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
        time_picture(vr_frame_number, display);
        if (t - told > (t - start < 120000000 ? 10000000u : 60000000u)) {
            const float s = (float)(t - told) / 1e6f;
            say("%d s: game %f and headset %f pictures per second, %d again, %d waits, %d failed, %d inside, seen %d us after they start, head foreseen within %f degrees, %f at most, screen placed %d times; head %f %f %f, turn %f %f %f %f, tracked %d of %d",
                (int)((t - start) / 1000000), (double)((float)(last - begun_at) / s), (double)((float)shown / s), (int)again, (int)full, (int)failed, (int)inside, (int)ahead_us, (double)(off_sum / (float)(inside ? inside : 1)), (double)off_most, (int)places,
                (double)head.pos.x, (double)head.pos.y, (double)head.pos.z, (double)head.turn.x, (double)head.turn.y, (double)head.turn.z, (double)head.turn.w, (int)tracked, (int)shown);
            times_say();
            told = t;
            begun_at = last;
            shown = again = full = failed = tracked = places = inside = 0;
            off_sum = off_most = 0;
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
    int64_t at = 0;
    uint64_t left = 0;
    const int rc = F->sceKernelAvailableDirectMemorySize(0, 16ll << 30, 0x10000, &at, &left);
    say("with the headset on, the largest free block of direct memory -> 0x%x: %d MB", (unsigned)rc, (int)(left >> 20));
    memcpy(B->link.fov, fov, sizeof fov);
    B->link.gap = eye_gap;
    for (unsigned wait = 2;;) {
        const uint32_t before = B->vr_frames;
        B->result = R_SHOWN;
        B->link.on = 1;
        const bool over = show();
        B->link.on = 0;
        if (over)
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
