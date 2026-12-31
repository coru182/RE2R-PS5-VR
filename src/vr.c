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
#define TELL_US 2000u       /* the scripts get the head's pose this often */
#define NEAR_US 20000u      /* how far ahead it is asked for, if the tracker does not go as far as it should */
#define GLANCE 0.26f        /* radians up or down that the player can look when the big screen comes, before it goes there too */

/* Both sticks pressed: let go soon, or held, alone or with one of these. */
enum { TAPPED = 1, HELD, HELD_L1, HELD_R1, HELD_SQUARE };
static int sticks(void) {
    static uint8_t data[1024];
    static uint64_t since;
    static bool used;
    const uint64_t t = now();
    const int handle = pad_own(t);
    uint32_t b = 0;
    uint8_t stick[4] = {STILL, STILL, STILL, STILL};
    if (handle < 0 || !F->scePadReadState)
        return 0;
    if (!F->scePadReadState(handle, data) && data[0x4c]) {
        memcpy(&b, data, 4);
        memcpy(stick, data + 4, 4);
    }
    if (b & PAD_TAKEN) {
        b = 0;
        memset(stick, STILL, 4);
    }
    b |= hands_add(stick);
    memcpy((void *)&B->link.pad[1], stick, 4);
    B->link.pad[0] = b;
    if ((b & (L3 | R3)) != (L3 | R3)) {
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

static void wait_ms(unsigned ms) {
    for (unsigned i = 0; i < ms && !B->stop; i += 100) {
        B->alive++;
        F->sceKernelUsleep(100000);
    }
}
static bool jumped(const Pose *a, const Pose *b) { /* the system found itself in the room again */
    const Vec d = sub(a->pos, b->pos);
    const float same = a->turn.x * b->turn.x + a->turn.y * b->turn.y + a->turn.z * b->turn.z + a->turn.w * b->turn.w;
    return dot(d, d) > 0.3f * 0.3f || absf(same) < 0.96f; /* 30 cm, 32 degrees */
}

/* ---- between the scripts and this side */
static float ahead_us = 40000; /* from the moment a picture starts to be built until it is seen: measured */
static uint64_t seen_us;       /* when one is seen. The others are whole refreshes away */
static void tell_pose(uint64_t t, bool at_once) {
    static uint64_t last;
    Link *k = &B->link;
    Pose p, hand[2] = {{{0, 0, 0}, {0, 0, 0, 1}}, {{0, 0, 0}, {0, 0, 0, 1}}};
    uint32_t seen = 0;
    if (t - last < TELL_US && !at_once)
        return;
    last = t;
    hands_read(t);
    uint64_t when = t + (uint64_t)ahead_us;
    const float far = (float)(int64_t)(when - seen_us) / refresh_us;
    if (absf(far) < 1000) /* the refresh that is closest to that moment: the head has to move from one picture to the next as evenly as they are seen */
        when = seen_us + (uint64_t)(int64_t)((float)(int)(far + (far < 0 ? -0.5f : 0.5f)) * refresh_us);
    if (!headset_pose(when, &p) && !headset_pose(when = t + NEAR_US, &p))
        return;
    for (int i = 0; i < 2; i++)
        seen |= hands_pose(i, when, &hand[i]) ? 1u << i : 0;
    __atomic_store_n(&k->lock, k->lock + 1, __ATOMIC_SEQ_CST);
    memcpy(k->pos, &p.pos, 12);
    memcpy(k->turn, &p.turn, 16);
    memcpy(k->hand, hand, sizeof hand);
    k->seen = seen;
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
    uint32_t n, missed, soon, late, phase[4], gpu_n;
    float spare, least, gpu, gpu_most;
    uint32_t game, chip, changed, other; /* stutters while the player is inside: with which of the two busy, or after a change */
} times;
static float last_gpu[8]; /* microseconds that the GPU needed for each of the last pictures */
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
        const float took = (float)(t - from);
        if (t - from < 100000) {
            static float usual;
            times.gpu += took;
            times.gpu_n++;
            last_gpu[d % 8] = took;
            if (took > times.gpu_most)
                times.gpu_most = took;
            usual += (took - usual) * 0.05f;
            B->link.gpu = (uint32_t)usual;
        }
    }
    done = d;
    done_at = t;
}
static bool time_picture(uint64_t t, uint64_t display) { /* a new one, handed over at t. False if the one before was seen too long, or not at all */
    static uint64_t before;
    const float gap = (float)(int64_t)(display - before), spare = (float)(int64_t)(display - t);
    uint64_t at;
    before = display;
    times.n++;
    times.spare += spare;
    if (spare < times.least)
        times.least = spare;
    if (gap < refresh_us / 2) /* the same moment as the one before: only one of them is seen */
        times.missed++;
    else if (gap < picture_us - refresh_us / 2)
        times.soon++;
    else if (gap > picture_us + refresh_us / 2) /* the one before is seen again */
        times.late++;
    if (headset_refreshed(&at) && t >= at)
        times.phase[(uint32_t)((float)((t - at) % (uint32_t)refresh_us) * 4 / refresh_us) & 3]++;
    return !(gap < refresh_us / 2 || gap > picture_us + refresh_us / 2);
}
/* What the player may have felt, and why: the game's thread or the GPU took too long, or what is drawn had just changed. */
static void stutter(uint64_t t, uint32_t picture, uint32_t since) {
    static uint64_t before;
    static int told;
    float chip = 0;
    const float game = pace_longest();
    const bool same = t - before < 60000; /* the same one makes several pictures come at the wrong time */
    before = t;
    if (same)
        return;
    for (int i = 0; i < 8; i++)
        chip = last_gpu[i] > chip ? last_gpu[i] : chip;
    if (since < 90)
        times.changed++;
    else if (game > picture_us * 1.3f)
        times.game++;
    else if (chip > picture_us * 0.95f)
        times.chip++;
    else
        times.other++;
    if (since >= 90 && told++ < 150)
        say("  a stutter at picture %d, %d after the last change: the game's thread took %d us, the GPU %d us", (int)picture, (int)since, (int)game, (int)chip);
}
static void times_say(void) {
    const float n = times.n ? (float)times.n : 1;
    say("  times: of %d pictures, %d never seen, %d seen again, %d too close; handed over %d us before they are seen, %d at least; at each quarter of a refresh %d %d %d %d; the GPU needs %d us for each, %d at most",
        (int)times.n, (int)times.missed, (int)times.late, (int)times.soon, (int)(times.spare / n), (int)times.least, (int)times.phase[0], (int)times.phase[1], (int)times.phase[2], (int)times.phase[3],
        (int)(times.gpu / (float)(times.gpu_n ? times.gpu_n : 1)), (int)times.gpu_most);
    say("  stutters inside the game: %d with its thread busy, %d with the GPU busy, %d right after a change, %d of another kind", (int)times.game, (int)times.chip, (int)times.changed, (int)times.other);
    pace_say();
    times_new();
}

/* Shows pictures until it is time to stop, something is wrong with the output, the game has other pictures or it needs another pace. */
enum { OVER, TROUBLE, OTHERS, OTHER_PACE };
static uint64_t vr_frame_number;
static void centre(const Pose *head) {
    screen_place(head, 0);
    B->link.centre++;
}
static int behind; /* in case the game draws a picture with the cameras of an earlier frame: the player can try 1 and 2 */
static bool plain; /* the pictures are read plain, and the game writes them so. If not, compressed, as always */
static int show(bool slow) {
    const uint64_t start = now();
    uint64_t good = start, told = start, looked = 0, place_at = 0, seen_on = 0;
    uint32_t last = picture_done(), handed = last, begun_at = last, shown = 0, again = 0, full = 0, failed = 0, tracked = 0, places = 0, inside = 0, before = SHOW_SCREEN, since = 0;
    Pose head = {{0, 0, 0}, {0, 0, 0, 1}};
    bool have_pose = false, worn = false;
    static uint32_t recentred;
    static bool was_inside; /* since the big screen was last seen */
    float off_sum = 0, off_most = 0; /* between the head that a picture was drawn for and the one that sees it */
    int samples = 0;
    int why = OVER;
    times_new();
    say("showing the game's picture, %s", plain ? "plain" : "as it is");
    while (!B->stop) {
        B->alive++;
        pace_go(B->link.on);
        if (picture_moved() || (B->link.slow != 0) != slow) {
            why = picture_moved() ? OTHERS : OTHER_PACE;
            break;
        }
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
            if (B->link.listen) { /* they say it in every frame */
                B->link.listen = 0;
                B->link.taps++;
            } else if (have_pose) {
                centre(&head);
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

        if (B->link.recentre != recentred && have_pose) {
            recentred = B->link.recentre;
            centre(&head);
            say("centred from the menu");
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
                why = TROUBLE;
                break;
            }
            F->sceKernelUsleep(1000);
            continue;
        }
        vr_frame_number++;
        seen_us = display;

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
                screen_place(&p, LEVEL);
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
        headset_gaze(t);
        View v;
        Shot shot;
        last = picture_done();
        const uint32_t how = shot_of(last - (uint32_t)behind, &shot) ? shot.show : SHOW_SCREEN;
        if (how == SHOW_INSIDE) {
            inside_view(&v, &shot);
            inside++;
            was_inside = true;
            const float off = turned_from(&head.turn, shot.turn);
            off_sum += off;
            if (off > off_most)
                off_most = off;
            if (display > shot.built && display - shot.built < 200000)
                ahead_us += ((float)(display - shot.built) - ahead_us) * 0.05f;
        } else {
            if (how == SHOW_SCREEN && was_inside) { /* a menu, the map or a film: where the player is looking. What is the front in the game stays */
                screen_place(&head, GLANCE);
                places++;
                was_inside = false;
            }
            screen_view(&v, &head);
        }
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
            if (t - good > TROUBLE_US) {
                why = TROUBLE;
                break;
            }
            continue;
        }
        good = t;
        shown++;
        B->vr_frames++;
        if (last != handed) {
            const uint64_t at = now();
            pace_seen(at);
            since = how == SHOW_INSIDE ? since + 1 : 0;
            if (!time_picture(at, display) && worn && how == SHOW_INSIDE)
                stutter(at, last, since);
            handed = last;
        }
        if (t - told > (t - start < 120000000 ? 10000000u : 60000000u)) {
            const float s = (float)(t - told) / 1e6f;
            say("%d s: game %f and headset %f pictures per second, %d again, %d waits, %d failed, %d inside, seen %d us after they start, head foreseen within %f degrees, %f at most, screen placed %d times; head %f %f %f, turn %f %f %f %f, tracked %d of %d",
                (int)((t - start) / 1000000), (double)((float)(last - begun_at) / s), (double)((float)shown / s), (int)again, (int)full, (int)failed, (int)inside, (int)ahead_us, (double)(off_sum / (float)(inside ? inside : 1)), (double)off_most, (int)places,
                (double)head.pos.x, (double)head.pos.y, (double)head.pos.z, (double)head.turn.x, (double)head.turn.y, (double)head.turn.z, (double)head.turn.w, (int)tracked, (int)shown);
            times_say();
            hands_say();
            headset_gaze_say();
            told = t;
            begun_at = last;
            shown = again = full = failed = tracked = places = inside = 0;
            off_sum = off_most = 0;
        }
    }
    return why;
}

static uint32_t textures[6][2][8];
static bool pictures(void) {
    if (!picture_open()) {
        B->result = R_PICTURE;
        return false;
    }
    for (int i = 0; i < 6; i++) {
        picture_texture(textures[i][0], i % 3, i < 3);
        memcpy(textures[i][1], textures[i][0], 32);
    }
    const uint32_t *const w = textures[0][0];
    say("picture 0 is read with %x %x %x %x %x %x %x %x", w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7]);
    return true;
}
static void play(void) {
    unsigned wait = 0;
    if (!pictures() || !headset_open())
        return;
    memcpy(B->link.fov, fov, sizeof fov);
    B->link.gap = eye_gap;
    while (!B->stop) {
        const uint32_t before = B->vr_frames;
        const bool slow = B->link.slow;
        int why = TROUBLE;
        if (headset_start(textures, 6, picture_w, picture_h, slow)) {
            int64_t at = 0;
            uint64_t left = 0;
            const int rc = F->sceKernelAvailableDirectMemorySize(0, 16ll << 30, 0x10000, &at, &left);
            say("with the headset on, the largest free block of direct memory -> 0x%x: %d MB", (unsigned)rc, (int)(left >> 20));
            B->result = R_SHOWN;
            B->link.every = (uint32_t)picture_us;
            B->link.on = 1;
            pace_set(picture_us, refresh_us);
            why = show(slow);
            pace_go(false);
            B->link.on = 0;
        } else if (!before)
            return;
        if (why == OVER)
            break;
        if (why == OTHERS) {
            say("the game has made other pictures");
            wait_ms(300);
            if (!pictures())
                return;
        }
        headset_stop(why == TROUBLE);
        if (why != TROUBLE)
            continue;
        /* the headset can be off, or the system can be using it */
        wait = !wait || B->vr_frames - before > 1800 ? 2 : wait < 30 ? wait * 2 : wait;
        say("the headset's output starts again in %d seconds", (int)wait);
        wait_ms(wait * 1000);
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
    play();
    hands_close();
    headset_close();
    say("end");
    __atomic_store_n(&B->state, S_DONE, __ATOMIC_RELEASE);
    return NULL;
}

/* Called by the game once per frame. */
__attribute__((visibility("default"))) void vr_frame(Block *b) {
    static bool started;
    b->game_frames++;
    if (started) {
        pace_wait();
        return;
    }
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
