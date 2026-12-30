// SPDX-License-Identifier: GPL-3.0-or-later
/* The game's pace. At each refresh the headset turns the last picture to where the head is by then, but it cannot move what
 * is in it: a picture that is seen twice looks double as soon as anything moves or comes closer. So the game makes one for
 * each refresh, or for each two if it cannot make so many. Its own limits are put aside, its frames start one period after
 * another, and all of them a little sooner or later until the pictures arrive when they should. */
#include "module.h"

#define FREE_FPS 119.0f   /* the game's own limit, out of the way: a number that the game does not use, to know it again */
#define DEADLINE_US 8350  /* a picture handed over later than this before a refresh is for the one after. Measured on the console */
#define EARLY 0.38f       /* of a refresh: how long after a deadline the pictures arrive. The rest is left for the ones that take longer */
#define GONE_US 1000000   /* with no news from the headset's loop for this long, the game goes at its own pace */
#define MOST_US 300.0f    /* sooner or later, per frame */

static volatile float every, refresh, shift; /* microseconds */
static volatile uint64_t news;
static struct { uint32_t frames, late; float work, longest, waited, uneven; } did;

static uint8_t *address(uint64_t a) { return (uint8_t *)(uintptr_t)a; }
static float get(const uint8_t *p) { float v; memcpy(&v, p, 4); return v; }
static void put(uint8_t *p, float v) { memcpy(p, &v, 4); }
static float limited(float v, float most) { return v > most ? most : v < -most ? -most : v; }

void pace_set(float picture, float between) {
    shift = 0;
    refresh = between;
    every = picture;
}
void pace_go(bool on) { news = on ? now() : 0; }

/* The best moment is well after the deadline of a refresh, for the one after: the system's own work for the headset, which starts
 * around it, finds the graphics chip with less to do. */
void pace_seen(uint64_t t) {
    static float off;
    const float r = refresh;
    uint64_t at;
    if (!(r > 0) || !headset_refreshed(&at) || t < at || t - at > 100000)
        return;
    float e = (float)(t - at) - (r * (1 + EARLY) - DEADLINE_US);
    while (e > r * (1 - EARLY))
        e -= r;
    while (e < -r * EARLY)
        e += r;
    off += (e - off) * 0.2f;
    shift = limited(off * -0.05f, MOST_US);
}

/* The game moves things by the time that its last frame took, which is never quite the same; what is seen in the headset always
 * lasts the same. The small differences are added up, so the game's clock does not drift. */
static void even(uint8_t *app, float us, bool in_time) {
    static float owed; /* in frames of BASE_FPS */
    const float speed = get(app + APP_SPEED), raw = speed > 0 ? get(app + APP_DELTA) / speed : 0, one = us * get(app + APP_BASE_FPS) / 1e6f;
    if (!in_time || !(raw > one * 0.6f && raw < one * 1.6f)) {
        owed = 0;
        return;
    }
    did.uneven += absf(raw - one) / one * us;
    float given = one;
    owed += raw - one;
    if (absf(owed) > one * 0.25f) {
        given += owed;
        owed = 0;
    }
    put(app + APP_DELTA, get(app + APP_DELTA) * given / raw);
    put(app + APP_SECONDS, get(app + APP_SECONDS) * given / raw);
}

void pace_wait(void) {
    static bool held;
    static float fps; /* the game's own limits */
    static uint8_t sync;
    static uint64_t began;
    static double due;
    uint64_t where;
    memcpy(&where, address(B->exe + G_APP_AT), 8);
    uint8_t *const app = address(where), *const tv = address(B->output);
    const float us = every;
    const uint64_t t = now(), last = news;
    if (!app)
        return;
    if (!(us > 0) || !last || (int64_t)(t - last) > GONE_US) {
        if (held) {
            put(app + APP_MAX_FPS, fps);
            tv[O_SYNC] = sync;
        }
        held = false;
        due = 0;
        return;
    }
    const float f = get(app + APP_MAX_FPS);
    if (!held || f != FREE_FPS) /* the game changes them too */
        fps = f;
    if (!held || tv[O_SYNC])
        sync = tv[O_SYNC];
    held = true;
    put(app + APP_MAX_FPS, FREE_FPS);
    tv[O_SYNC] = 0;

    const bool first = due == 0, late = !first && (double)t > due + (double)us / 2;
    if (first || late)
        due = (double)t;
    for (double left; (left = due - (double)now()) > 0;) {
        if (left > 400)
            F->sceKernelUsleep((unsigned)left - 300);
        else
            __builtin_ia32_pause();
    }
    if (!first) {
        const float work = (float)(t - began);
        did.frames++;
        did.late += late;
        did.work += work;
        did.waited += (float)(now() - t);
        if (work > did.longest)
            did.longest = work;
    }
    even(app, us, !first && !late);
    began = now();
    due += (double)(us + shift);
}

void pace_say(void) {
    const float n = did.frames ? (float)did.frames : 1;
    say("  pace: the game's thread needs %d us per frame, %d at most, and waits %d; %d of %d frames started late; its clock was uneven by %d us; now %d us %s", (int)(did.work / n), (int)did.longest,
        (int)(did.waited / n), (int)did.late, (int)did.frames, (int)(did.uneven / n), (int)absf(shift), shift < 0 ? "sooner each time" : "later each time");
    memset(&did, 0, sizeof did);
}
