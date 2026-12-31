// SPDX-License-Identifier: GPL-3.0-or-later
/* The two Sense controllers. The module's thread opens them, asks the tracker where they are and reads their buttons.
 * The game does not know that they exist: what they say is added to what it reads of its own controller, as if all came from
 * there. It has to be on when the game starts; after that it can go to sleep.
 *
 * How the system gives them is documented by VIVR and botw-bettervr-ps5 (both GPL-3.0). */
#include "module.h"

#define NO_HANDLE 0x80920003u    /* it was opened, but not any more */
#define ALREADY_OPEN 0x80920004u
#define LOOK_US 2000000u         /* how often to look for the ones that are not there */
#define OLD_US 300000u           /* what was read this long ago does not count: the headset is off, or the module's thread busy */
#define SILENT_US 500000u        /* the same for what the scripts say */
#define LONG_US 350000u          /* a button held */
#define TAP_US 60000u            /* how long the game gets to see a button that was pressed and let go */
#define UP 0x10u
#define RIGHT_ 0x20u
#define DOWN 0x40u
#define LEFT_ 0x80u
#define OPTIONS 0x8u
#define L2 0x100u
#define R2 0x200u
#define CIRCLE 0x2000u
#define TOUCHPAD 0x100000u
#define SENSE_BUTTONS (0xf000u | L1 | R1 | L3 | R3 | OPTIONS)
enum { PULLED = 140, LET_GO = 102, TOUCHED = 38, DEEP = 180, FAR = 64, FARTHER = 88 }; /* a trigger, of 255; and a stick, of 128: the right one and the left one */
#define TAPPED_US 500000u        /* the longest pull of the left trigger that is for the flashlight */
#define SQUEEZE_US 150000u       /* the grip and the trigger this close: the whole hand closes, or opens. That is not for the flashlight */
#define AIMS_US 2000000u         /* how long the character goes on aiming after the last shot, if nothing else asks for it */
#define WAITS_US 700000u         /* how long a shot waits for the character to have the gun up */
#define CHANGES_US 250000u       /* how soon after the left grip is pressed it can turn out to be for the gun, and not for the knife */
#define LASTS_US 180000u         /* and how long the game goes on with it, once let go: a hand that moves fast does not hold it so well */
enum { PAST = 5 };               /* of the resistance of a trigger: it has given way */
enum { STATE_BYTES = 0x68, STATE_TRIGGER = 8, STATE_ON = 0x40, PAD_BYTES = 0x50, PAD_ON = 0x4c, INFO_BYTES = 0x1c, INFO_ON = 0xc };

static struct {
    int pad;
    bool followed, on;       /* by the tracker; connected, and not with the system */
    uint32_t buttons, told;  /* told: as the system gives them, the last time they were written down */
    uint8_t x, y, trigger;
    uint32_t shaken;
    uint64_t still_at;       /* when to stop moving. 0: it does not */
} side[2] = {{.pad = -1}, {.pad = -1}};
static const char *const name[2] = {"left", "right"};
static bool pulls[2];        /* their triggers */

/* What the game gets: written by the module's thread, read by the game's. */
static volatile struct { uint64_t at; uint32_t buttons; uint8_t stick[4], trigger[2]; } out;

static int own = -1, player = -1;
int pad_own(uint64_t t) {
    static uint64_t asked;
    if (own >= 0 || !F->scePadGetHandle || t - asked < 1000000)
        return own;
    asked = t;
    F->sceUserServiceGetInitialUser(&player);
    own = F->scePadGetHandle(player, 0, 0);
    if (own >= 0)
        say("controller: 0x%x", (unsigned)own);
    return own;
}

/* ---- in the game's threads: what it reads of its controller */
static bool fresh(uint64_t t) { return out.at && t - out.at < OLD_US; }
static int state(int handle, uint8_t *d) {
    const int rc = F->scePadReadState(handle, d);
    const uint64_t t = now();
    const uint32_t doing = t - B->link.did < SILENT_US ? B->link.doing : 0;
    if (handle != own || !fresh(t) || (!rc && d[3] & 0x80)) {
        if (handle == own && !rc && doing & DO_SNAP)
            d[6] = STILL;
        return rc;
    }
    if (rc || !d[PAD_ON]) { /* asleep: all still */
        memset(d, 0, PAD_BYTES);
        memset(d + 4, STILL, 4);
    }
    uint32_t b;
    memcpy(&b, d, 4);
    b |= out.buttons;
    memcpy(d, &b, 4);
    for (int i = 0; i < 4; i += 2) {
        const int x = out.stick[i] - STILL, y = out.stick[i + 1] - STILL, dx = d[4 + i] - STILL, dy = d[5 + i] - STILL;
        if (x * x + y * y > dx * dx + dy * dy) {
            d[4 + i] = out.stick[i];
            d[5 + i] = out.stick[i + 1];
        }
    }
    for (int i = 0; i < 2; i++)
        if (out.trigger[i] > d[8 + i])
            d[8 + i] = out.trigger[i];
    if (doing & DO_SNAP)
        d[6] = STILL;
    if (doing & DO_WALK) { /* forward is where the player looks, not where the game's camera does */
        const float s = B->link.walk[0], c = B->link.walk[1], x = (float)(d[4] - STILL), y = (float)(STILL - d[5]);
        const float to[2] = {x * c - y * s, -(x * s + y * c)};
        for (int i = 0; i < 2; i++) {
            const int v = STILL + (int)(to[i] + (to[i] < 0 ? -0.5f : 0.5f));
            d[4 + i] = (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v);
        }
    }
    d[PAD_ON] = 1;
    return 0;
}
/* RE2 shoots only once the right trigger of the DualSense has gone through the resistance that the game gives it. With the Sense
 * controllers nobody pulls that one: here it goes with the shot. */
static volatile uint32_t resisted[2]; /* the last one that was changed, plus one, and how many: for the report */
static int resistance(int handle, uint32_t *s) {
    const int rc = F->scePadGetTriggerEffectState(handle, s);
    if (handle == own && !rc && fresh(now()) && s[1] && s[1] != PAST && out.buttons & R2) {
        resisted[0] = s[1] + 1;
        resisted[1]++;
        s[1] = PAST;
    }
    return rc;
}
static int information(int handle, uint8_t *info) { /* with its controller asleep, the game would stop reading: it goes on with what it was told the last time */
    static uint8_t kept[INFO_BYTES];
    static volatile bool good;
    const int rc = F->scePadGetControllerInformation(handle, info);
    if (handle != own)
        return rc;
    if (!rc && info[INFO_ON]) {
        memcpy(kept, info, INFO_BYTES);
        good = true;
    } else if (good && fresh(now())) {
        memcpy(info, kept, INFO_BYTES);
        return 0;
    }
    return rc;
}

/* ---- what each button does. In a menu, what its name says; but these controllers have no cross of directions and no touchpad:
 *   the right stick, pressed and pushed   the four directions
 * While the player plays, the right hand has the gun:
 *   the right grip                        aims, as the left trigger of the other controller does
 *   the right stick, pressed and let go   R1: another kind of bullets
 *   Options, held                         the touchpad: the map
 *   the left grip                         L1, unless that hand is on the gun or going for it. With it, the right one is only a fist: it does not aim
 *   the right grip, at the hip or over the shoulder   nothing for the game: the scripts put the gun away, or take one out
 * And with the hands of the player, as in REFramework, the VR mod of the PC:
 *   the right trigger                     shoots; if the character was not aiming, it does first
 *   Circle                                reloads, as Square does, unless the player does that only by hand: then the scripts take the magazine out
 *   the left trigger, held                the left stick is the four directions: the weapons
 *   the left trigger, pressed and let go  the flashlight */
static uint32_t direction(int x, int y, int far) {
    const int ax = x < 0 ? -x : x, ay = y < 0 ? -y : y;
    return (ax > ay ? ax : ay) < far ? 0 : ax > ay ? (x < 0 ? LEFT_ : RIGHT_) : y < 0 ? UP : DOWN;
}
static bool shot_waits(uint64_t t, bool pull, uint32_t doing) { /* the trigger was let go, but the gun is not up yet, or the game has not seen it */
    static uint64_t since, ready;
    static bool was;
    if (pull && !was) {
        since = t;
        ready = 0;
    }
    was = pull;
    if (!since)
        return false;
    if (doing & DO_READY && !ready)
        ready = t;
    if (t - since > WAITS_US || (ready && t - ready > TAP_US) || !(doing & DO_GUN))
        since = 0;
    return since != 0;
}
static bool left_grip(uint64_t t, bool on, uint32_t doing) { /* whether it is for the game: the knife, or something to throw */
    static bool ours, gives; /* ours: pressed for the gun, it goes on being for that until it is let go */
    static uint64_t since, last;
    static int told;
    if (!(doing & DO_PLAY)) {
        ours = gives = false;
        return on;
    }
    const bool young = !gives || t - since < CHANGES_US;
    ours = on && (ours || (doing & DO_HOLD && young));
    if (on && !ours) {
        if (!gives)
            since = t;
        else if (t - last > CHANGES_US / 10 && told++ < 20)
            say("  the left grip was let go for %d ms: the game does not know", (int)((t - last) / 1000));
        gives = true;
        last = t;
    } else if (ours || young || t - last > LASTS_US) {
        gives = false;
    }
    return gives;
}
static void give(uint64_t t) {
    static bool playing;
    static uint32_t old, tapped; /* held since before the game went from a menu to playing, or back: it was for the other one */
    static uint64_t stick_at, options_at, tapped_at, lamp_at, shot_at, grip_at;
    static uint8_t deepest;
    static bool stick_used, lamp_used, grips, pulled[2], squeezes, puts_away; /* the right grip: pressed; and pressed where a gun is put away, it goes on being for that until it is let go */
    const uint32_t doing = t - B->link.did < SILENT_US ? B->link.doing : 0;
    uint32_t raw = side[LEFT].buttons | side[RIGHT].buttons, b;
    uint8_t lx = side[LEFT].x, ly = side[LEFT].y, rx = side[RIGHT].x, ry = side[RIGHT].y, trigger[2] = {side[LEFT].trigger, side[RIGHT].trigger};
    bool waits = false;
    if (playing != ((doing & DO_PLAY) != 0)) {
        playing = !playing;
        old = raw & ~(playing ? L1 | R1 : 0);
        stick_at = options_at = tapped_at = lamp_at = shot_at = 0;
    }
    old &= raw;
    raw &= ~old;
    b = raw;
    if (raw & R3) {
        const uint32_t way = direction(rx - STILL, ry - STILL, FAR);
        if (!stick_at) {
            stick_at = t;
            stick_used = false;
        }
        stick_used = stick_used || way || raw & L3;
        b = (stick_used ? b & ~R3 : b) | way;
        rx = ry = STILL;
    } else if (stick_at) {
        if (playing && !stick_used && t - stick_at < 2 * LONG_US) {
            tapped = R1;
            tapped_at = t;
        }
        stick_at = 0;
    }
    for (int i = 0; i < 2; i++) /* the bits that the controllers have for these are on as soon as a finger touches them */
        pulls[i] = trigger[i] > (pulls[i] ? LET_GO : PULLED);
    if (grips != ((raw & L1) != 0)) {
        grips = !grips;
        grip_at = t;
    }
    const bool other = left_grip(t, raw & L1, doing);
    puts_away = playing && raw & R1 && (puts_away || (doing & DO_HOLSTER && !squeezes));
    squeezes = raw & R1;
    if (playing) {
        b = (b & ~(R1 | R3 | OPTIONS | L1)) | (other ? L1 : 0);
        const uint32_t gun = other ? 0 : doing & (DO_GUN | DO_AIM | DO_READY); /* with a knife or something to throw in the hand, the trigger is for that */
        const bool shut = gun && doing & DO_SHUT;
        bool aims = (raw & R1 && !other && !puts_away) || gun & DO_AIM;
        if (raw & OPTIONS) {
            if (!options_at)
                options_at = t;
            if (t - options_at >= LONG_US)
                b |= TOUCHPAD;
        } else if (options_at) {
            if (t - options_at < LONG_US) {
                tapped = OPTIONS;
                tapped_at = t;
            }
            options_at = 0;
        }
        if (tapped_at && t - tapped_at < TAP_US)
            b |= tapped;
        if (doing & DO_HANDS) {
            ry = STILL; /* the head looks up and down */
            if (raw & CIRCLE)
                b = (b & ~CIRCLE) | (doing & DO_LOAD ? 0 : SQUARE);
            if (pulls[LEFT]) {
                const uint32_t way = direction(lx - STILL, ly - STILL, FARTHER);
                if (!lamp_at) {
                    lamp_at = t;
                    lamp_used = false;
                    deepest = 0;
                }
                lamp_used = lamp_used || way || (grip_at && t - grip_at < SQUEEZE_US);
                deepest = trigger[LEFT] > deepest ? trigger[LEFT] : deepest;
                b |= way;
                lx = ly = STILL;
            } else if (lamp_at) {
                if (!lamp_used && deepest >= DEEP && t - lamp_at < TAPPED_US && !(grip_at && t - grip_at < SQUEEZE_US))
                    B->link.lamp++;
                lamp_at = 0;
            }
            trigger[LEFT] = 0;
            waits = shot_waits(t, pulls[RIGHT] && !shut, gun);
            if (gun & DO_GUN && (trigger[RIGHT] > TOUCHED || waits))
                shot_at = t;
            if (shut)
                trigger[RIGHT] = 0;
            aims = aims || (shot_at && gun & DO_GUN && t - shot_at < AIMS_US);
            if (waits)
                trigger[RIGHT] = 255;
        }
        if (aims)
            trigger[LEFT] = 255;
    }
    for (int i = 0; i < 2; i++) {
        pulled[i] = trigger[i] > (pulled[i] ? LET_GO : PULLED);
        b |= pulled[i] ? (i ? R2 : L2) : 0;
    }
    out.buttons = b;
    out.stick[0] = lx;
    out.stick[1] = ly;
    out.stick[2] = rx;
    out.stick[3] = ry;
    out.trigger[0] = trigger[0];
    out.trigger[1] = trigger[1];
    __atomic_store_n(&out.at, side[LEFT].on || side[RIGHT].on ? t : 0, __ATOMIC_RELEASE);
}

/* ---- in the module's thread */
static void find(int i) {
    static int told[2];
    const uint64_t t = now();
    if (side[i].pad < 0) {
        int h = F->scePadOpen(player, i == LEFT ? 3 : 4, 0, NULL);
        const int first = h;
        if ((uint32_t)h == ALREADY_OPEN)
            h = F->scePadGetHandle(player, i == LEFT ? 3 : 4, 0);
        if (h >= 0 || told[i]++ < 2)
            say("%s Sense controller: open -> 0x%x, 0x%x, in %d us", name[i], (unsigned)first, (unsigned)h, (int)(now() - t));
        if (h < 0)
            return;
        side[i].pad = h;
        side[i].followed = false;
        if (F->scePadVrControllerSetVibrationMode)
            say("  its vibration -> 0x%x", (unsigned)F->scePadVrControllerSetVibrationMode(h, 2));
    }
    if (!side[i].followed) {
        const int rc = F->sceVrTracker2RegisterDevice(i == LEFT ? 2 : 1, side[i].pad);
        side[i].followed = !rc;
        if (!rc || told[i]++ < 6)
            say("  tracker: register the %s one -> 0x%x", name[i], (unsigned)rc);
    }
}
static void forget(int i) {
    if (side[i].followed)
        F->sceVrTracker2UnregisterDevice(side[i].pad);
    side[i].pad = -1;
    side[i].followed = side[i].on = false;
}
static void shake(int i, uint64_t t) {
    const uint32_t asked = B->link.shake[i];
    if (!F->scePadVrControllerSetVibration)
        return;
    if (asked != side[i].shaken) {
        side[i].shaken = asked;
        side[i].still_at = t + (asked >> 8 & 0xffff) * 1000;
        F->scePadVrControllerSetVibration(side[i].pad, (uint8_t)asked);
    } else if (side[i].still_at && t > side[i].still_at) {
        side[i].still_at = 0;
        F->scePadVrControllerSetVibration(side[i].pad, 0);
    }
}
void hands_read(uint64_t t) {
    static uint64_t looked;
    static int changes;
    uint32_t on = 0;
    if (!F->scePadOpen || !F->scePadVrControllerReadState || own < 0)
        return;
    for (int i = 0; i < 2; i++) {
        uint8_t d[STATE_BYTES] __attribute__((aligned(16))) = {0};
        uint32_t b = 0;
        if (side[i].pad < 0)
            continue;
        const int rc = F->scePadVrControllerReadState(side[i].pad, d);
        if ((uint32_t)rc == NO_HANDLE)
            forget(i);
        memcpy(&b, d, 4);
        const bool here = !rc && d[STATE_ON] & 1 && !(b & PAD_TAKEN);
        if (here != side[i].on)
            say("%s Sense controller: %s (0x%x)", name[i], here ? "on" : b & PAD_TAKEN ? "with the system" : "off", (unsigned)rc);
        if (here && b != side[i].told && changes < 60) {
            changes++;
            side[i].told = b;
            say("  %s Sense: buttons %x, stick %d %d, trigger %d %d", name[i], b, d[4], d[5], d[STATE_TRIGGER], d[STATE_TRIGGER + 1]);
        }
        side[i].on = here;
        side[i].buttons = here ? b & SENSE_BUTTONS : 0;
        side[i].x = here ? d[4] : STILL;
        side[i].y = here ? d[5] : STILL;
        side[i].trigger = !here ? 0 : d[STATE_TRIGGER] > d[STATE_TRIGGER + 1] ? d[STATE_TRIGGER] : d[STATE_TRIGGER + 1];
        if (here) {
            on |= 1u << i;
            shake(i, t);
        }
    }
    B->link.hands = on;
    give(t);
    static uint32_t gave, last;
    static int told;
    if (out.buttons != gave && told < 100) {
        told++;
        say("  to the game: buttons %x, triggers %d %d, as it is doing %x", (unsigned)out.buttons, out.trigger[0], out.trigger[1], (unsigned)B->link.doing);
    }
    gave = out.buttons;
    if (resisted[1] != last) {
        if (!last)
            say("  the game waits for the real trigger to give way: it was at %d", (int)resisted[0] - 1);
        last = resisted[1];
    }
    if (on && !B->give[0]) { /* the loader takes it from here */
        B->give[1] = (uintptr_t)information;
        B->give[2] = F->scePadGetTriggerEffectState ? (uintptr_t)resistance : 0;
        __atomic_store_n(&B->give[0], (uintptr_t)state, __ATOMIC_RELEASE);
    }
    if (t - looked > LOOK_US) {
        looked = t;
        for (int i = 0; i < 2; i++)
            if (!side[i].followed)
                find(i);
    }
}
static struct { uint32_t asked, seen; bool was; int told; Pose last; } followed[2];
bool hands_pose(int i, uint64_t time, Pose *p) {
    if (!side[i].followed || !side[i].on)
        return false;
    const int rc = tracker_pose(side[i].pad, time, p);
    const float size = rc ? 0 : p->turn.x * p->turn.x + p->turn.y * p->turn.y + p->turn.z * p->turn.z + p->turn.w * p->turn.w;
    const bool seen = size > 0.25f && size < 4;
    if ((seen != followed[i].was || !followed[i].asked) && followed[i].told++ < 12)
        say("the headset %s the %s Sense controller: 0x%x", seen ? "sees" : "does not see", name[i], (unsigned)rc);
    followed[i].was = seen;
    followed[i].asked++;
    if (!seen)
        return false;
    const float k = 1 / root(size);
    p->turn = (Quat){p->turn.x * k, p->turn.y * k, p->turn.z * k, p->turn.w * k};
    followed[i].seen++;
    followed[i].last = *p;
    return true;
}
void hands_say(void) {
    for (int i = 0; i < 2; i++) {
        const Pose *const p = &followed[i].last;
        if (followed[i].asked > 1)
            say("  %s Sense: seen %d times of %d; at %f %f %f, turn %f %f %f %f", name[i], (int)followed[i].seen, (int)followed[i].asked, (double)p->pos.x, (double)p->pos.y, (double)p->pos.z,
                (double)p->turn.x, (double)p->turn.y, (double)p->turn.z, (double)p->turn.w);
        followed[i].asked = followed[i].asked != 0;
        followed[i].seen = 0;
    }
    if (resisted[1])
        say("  the real trigger was in the way %d times", (int)resisted[1]);
}
uint32_t hands_add(uint8_t sticks[4]) { /* what they say, to what the other controller does. The triggers are the pulled ones */
    for (int i = 0; i < 2; i++) {
        const int x = side[i].x - STILL, y = side[i].y - STILL, dx = sticks[2 * i] - STILL, dy = sticks[2 * i + 1] - STILL;
        if (side[i].on && x * x + y * y > dx * dx + dy * dy) {
            sticks[2 * i] = side[i].x;
            sticks[2 * i + 1] = side[i].y;
        }
    }
    return side[LEFT].buttons | side[RIGHT].buttons | (side[LEFT].on && pulls[LEFT] ? L2 : 0) | (side[RIGHT].on && pulls[RIGHT] ? R2 : 0);
}
void hands_close(void) {
    out.at = 0;
    for (int i = 0; i < 2; i++) {
        if (side[i].still_at)
            F->scePadVrControllerSetVibration(side[i].pad, 0);
        side[i].still_at = 0;
        if (side[i].pad >= 0)
            forget(i);
    }
}
