// SPDX-License-Identifier: GPL-3.0-or-later
/* re2vr: RE2 on the PS VR2, from inside the game.
 *
 *  1. Waits for RE2 to be opened and marks it as a PS VR2 title in the kernel's record of the
 *     process. It lasts until the game closes; nothing on disk changes.
 *     At the same moment it makes the game leave memory for the headset: the renderer takes all the
 *     direct memory that is free when it starts, and it is told that there is a little less. It is also
 *     told that the TV has neither HDR nor 120 Hz, so that nobody has to turn them off in the console.
 *  2. As soon as the game draws, checks that it is the build that was analysed, by its data, and finds its
 *     picture for the TV.
 *  3. Hooks one per-frame function, which asks for memory and calls the two parts of the mod: the
 *     headset's module (vr.c) and the script core (core/), which moves the game's cameras.
 *  4. Stays with the game until it closes: finds the headset libraries' functions, writes the jumps
 *     of the functions that the core takes over, and writes down what both say. */
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

#include "bridge.h"
#include "builds.h"
#include "image.h"
#include "look.h"
#include "plat.h"
#include "relocate.h"
#include "shared.h"
#include "text.h"
#include "version.h"

#define NAME "re2vr"
#define FIRST_FRAMES 60 /* once the game has drawn these, all that is needed from it is in place */
#ifndef QUIET_S
#define QUIET_S 60
#endif

#define RESERVE (256u << 20)
static const uint8_t UPDATE_HEAD[8] = {0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56};

_Static_assert(BRIDGE_PAGES * 4096 == A_HEAP, "bridge.h");
extern const uint8_t bridge[], bridge_end[], bridge_size[], bridge_back[], vr_so[], vr_so_end[], core_so[], core_so_end[], scene[], scene_end[];

static FILE *report;
static char path[200];
static int pid;
static bool quiet; /* the player does not want to be told how it goes, see chosen() */
static uint64_t base, slot;
static Where its; /* where things are in the build that is running */

void say(const char *f, ...) {
    char s[600];
    va_list a;
    va_start(a, f);
    vsnprintf(s, sizeof s, f, a);
    va_end(a);
    if (report) {
        fprintf(report, "%s\n", s);
        fflush(report);
    }
    plat_print(s);
}
/* People share reports. From the system's log only what the headset and the picture say goes in, and nothing that tells who
 * the player is or what they own: names, accounts, serial numbers, the TV. */
bool fit_to_share(const char *line) {
    static const char *const about[] = {"[avcontrol]", "dce-layout", "hmd2", "vrtracker2", "[xfd]", "videooutstatus"};
    static const char *const personal[] = {"user", "account", "login", "session", " name", "\"name", "nickname", "displayname", "mail", "token", "device", "serial", "vendor", "product", "model", "monitor", "edid", "ksv", "salt", "telemetry",
                                           "address", "lensseparation"};
    char low[300];
    size_t n = 0;
    for (; line[n] && n < sizeof low - 1; n++)
        low[n] = (char)(line[n] >= 'A' && line[n] <= 'Z' ? line[n] + 32 : line[n]);
    low[n] = 0;
    bool fit = false;
    for (size_t i = 0; i < sizeof about / sizeof *about && !fit; i++)
        fit = strstr(low, about[i]) != NULL;
    for (size_t i = 0; i < sizeof personal / sizeof *personal && fit; i++)
        fit = !strstr(low, personal[i]);
    return fit;
}
static void tell(const char *text) { /* the player */
    char s[600];
    snprintf(s, sizeof s, NAME " " VERSION_AND_BUILD ": %s", text);
    plat_notify(s);
}
static void inform(const char *text) { /* the same, with what they can do without */
    if (quiet)
        say("not shown, as the player chose: %s", text);
    else
        tell(text);
}
static int end(int r, const char *text, const char *detail) {
    char s[400];
    say("RESULT %d: %s", r, detail);
    snprintf(s, sizeof s, "%s %s", text, report ? path : "");
    if (r == 10) /* all went well */
        inform(s);
    else
        tell(s);
    if (report)
        fclose(report);
    return r;
}

/* Which build it is, by its type database: 1 if it is known, 0 if it is another one, -1 if it is not in memory yet. */
static int recognise(void) {
    for (int i = 0; i < N_BUILDS; i++) {
        uint32_t h[5];
        if (!plat_read(pid, base + BUILDS[i].tdb, h, sizeof h) || memcmp(h, "TDB", 4))
            continue;
        if (its.types != BUILDS[i].types) /* what has been found of it stays */
            its = BUILDS[i];
        return h[1] == 70 && h[3] == its.types && h[4] == its.methods;
    }
    return -1;
}
static bool same_game(void) {
    uint64_t table, fn;
    if (recognise() != 1 || !plat_read(pid, base + its.tdb + 0x70, &table, 8))
        return false;
    if (table < base)
        table += base + its.tdb;
    return plat_read(pid, table + UPDATE_ID * 16ull + 8, &fn, 8) && fn == base + its.update;
}

static void rel32(uint8_t *at, uint64_t next, uint64_t to) {
    const int32_t d = (int32_t)(to - next);
    memcpy(at, &d, 4);
}
/* The headset has no HDR: what the game draws for it would be seen with other colours. And at 120 Hz the TV's output is not the usual
 * one: then the console may not give the headset to a game that was not made for it. The console can have both turned on all the
 * same: what counts is what this game does with them, and it does nothing when its questions about the TV are compared with an
 * answer that never comes. They go back as they were when the mod ends before the game. */
static void plain_tv(bool plain) {
    static const uint32_t was[N_TV_QUESTIONS] = TV_COMPARES;
    static bool changed;
    bool ok = true;
    if (plain == changed)
        return;
    for (int i = 0; plain && i < N_TV_QUESTIONS; i++) {
        uint32_t is = 0;
        if (!its.tv[i]) {
            say("the TV: question %d of the game about it was not found, left alone: HDR and 120 Hz stay as the console has them", i);
            return;
        }
        if (!plat_peek(pid, base + its.tv[i], &is, 3) || is != was[i]) {
            say("the TV: question %d of the game about it is 0x%x, not 0x%x, left alone: HDR and 120 Hz stay as the console has them", i, is, was[i]);
            return;
        }
    }
    for (int i = 0; i < N_TV_QUESTIONS; i++) {
        const uint8_t answer = plain ? TV_NO_ANSWER : (uint8_t)(was[i] >> 16);
        ok = plat_write(pid, base + its.tv[i] + 2, &answer, 1) && ok;
    }
    changed = plain;
    say("the TV: %s%s", plain ? "for the game it has neither HDR nor 120 Hz" : "the game can use its HDR and its 120 Hz again", ok ? "" : ", but NOT all of it could be written");
}
/* Whether nothing has been written there. */
static bool blank(uint64_t from, uint64_t to) {
    uint8_t b[256];
    for (; from < to; from += sizeof b) {
        const size_t n = to - from < sizeof b ? to - from : sizeof b;
        if (!plat_peek(pid, base + from, b, n))
            return false;
        for (size_t i = 0; i < n; i++)
            if (b[i])
                return false;
    }
    return true;
}
/* Has to happen between the game's start and its renderer's: a race of a few seconds. */
static uint8_t ask_was[4];
static bool reserve_memory(void) {
    uint8_t code[5] = {0};
    uint8_t stub[] = {0x41, 0x50,                   /* push r8 (where the size goes) */
                      0xE8, 0, 0, 0, 0,             /* the original call */
                      0x41, 0x58,                   /* pop r8 */
                      0x49, 0x81, 0x28, 0, 0, 0, 0, /* sub qword [r8], RESERVE */
                      0xC3};
    const uint32_t less = RESERVE;
    int t = 0, known = -1;
    for (; t < 4000; t++, plat_sleep(5)) { /* wait for the executable to be in memory */
        base = plat_base(pid);
        known = base ? recognise() : -1;
        if (known == 1 && its.moved_most)
            known = look(pid, base, &its, P_PRESENT);
        if (!known || (known == 1 && plat_peek(pid, base + its.ask, code, 5)))
            break;
        if (t % 200 == 199 && plat_find(TITLE) != pid)
            return false;
    }
    if (known < 0)
        say("the game's types, or its code, are not where any of the known builds has them");
    memcpy(ask_was, code + 1, 4);
    rel32(stub + 3, base + its.ask + 5, base + its.ask_fn); /* what the call should say */
    if (known != 1 || t == 4000 || code[0] != 0xE8 || memcmp(ask_was, stub + 3, 4) || (its.moved_most && !blank(its.ask_stub, its.ask_stub + sizeof stub))) {
        say("memory: the place to change is not as expected, left alone");
        return false;
    }
    plain_tv(true); /* it asks right after the memory */
    rel32(stub + 3, base + its.ask_stub + 7, base + its.ask_fn);
    memcpy(stub + 12, &less, 4);
    rel32(code + 1, base + its.ask + 5, base + its.ask_stub);
    if (!plat_write(pid, base + its.ask_stub, stub, sizeof stub) || !plat_write(pid, base + its.ask + 1, code + 1, 4))
        return false;
    say("memory: the game will leave %u MB free (ready after %d ms)", RESERVE >> 20, t * 5);
    return true;
}
/* The mod ends without having started, and the game goes on as it was. */
static int leave(int r, const char *text, const char *detail) {
    plain_tv(false);
    return end(r, text, detail);
}
/* The renderer asks once, at its start; afterwards the call goes back as it was. */
static void restore_memory_call(void) {
    say("memory: the call is %s", plat_write(pid, base + its.ask + 1, ask_was, 4) ? "back as it was" : "NOT back");
}
static void wait_ms(unsigned ms) {
    for (unsigned i = 0; i <= ms; i += 100) {
        plat_system_log();
        plat_sleep(100);
    }
}

/* The rest of what the mod needs of the engine, in a build that was not analysed. */
static bool look_further(void) {
    int known = 1;
    for (int t = 0; its.moved_most && t < 600; t++, wait_ms(0)) {
        known = look(pid, base, &its, N_PIECES - 1);
        if (known >= 0 || (t % 10 == 9 && plat_find(TITLE) != pid))
            break;
    }
    return known == 1;
}

static bool set(uint64_t v) { return plat_write(pid, slot, &v, 8); }
static bool answer(uint64_t from, uint64_t *v) { /* the game can be loading: up to two minutes */
    for (int i = 0; i < 12000; i++) {
        if (!plat_read(pid, slot, v, 8))
            return false;
        if (*v != from)
            return true;
        plat_sleep(10);
    }
    return false;
}

/* ---- the functions the core takes over: it lists them, their code is changed from here.
 * Each needs a far jump and the start of the original, moved. They go one after another: there is little room. */
enum { FAR_JUMP = 13, HOOK_ROOM = FAR_JUMP + 32 };
static struct { uint64_t fn; uint8_t old[8]; } taken[MAX_HOOKS];
static uint32_t n_taken, n_seen, room_now, room_used;
static bool take(uint64_t mem, uint32_t i, const HookSlot *h) {
    const uint32_t(*const rooms)[2] = its.rooms, n_rooms = sizeof its.rooms / sizeof *its.rooms;
    uint8_t code[32], in[8], c[HOOK_ROOM] = {0x49, 0xBB, 0, 0, 0, 0, 0, 0, 0, 0, 0x41, 0xFF, 0x23}; /* r11 = slot; jmp [r11] */
    while (room_now < n_rooms && rooms[room_now][0] + room_used + HOOK_ROOM > rooms[room_now][1]) {
        room_now++;
        room_used = 0;
    }
    if (room_now == n_rooms || h->fn < base || h->fn >= base + its.code_end || h->fn & 7 || h->fn == base + its.update)
        return false;
    const uint64_t cave = base + rooms[room_now][0] + room_used, original = cave + FAR_JUMP, at = mem + A_HOOKS + i * sizeof *h;
    const int n = plat_peek(pid, h->fn, code, sizeof code) ? steal(code, h->fn, original, c + FAR_JUMP, 32) : 0;
    if (!n)
        return false;
    memcpy(c + 2, &at, 8);
    memcpy(in, code, 8);
    in[0] = 0xE9;
    if (!put32(in + 1, h->fn + 5, cave) || !plat_write(pid, cave, c, (size_t)(FAR_JUMP + n)) || !plat_write(pid, at + offsetof(HookSlot, tramp), &original, 8))
        return false;
    room_used += (uint32_t)(FAR_JUMP + n);
    taken[n_taken].fn = h->fn;
    memcpy(taken[n_taken].old, code, 8);
    if (!plat_write(pid, h->fn, in, 8)) {
        plat_write(pid, h->fn, code, 8);
        return false;
    }
    n_taken++;
    return true;
}
static void serve_hooks(uint64_t mem, uint32_t count) {
    for (; n_seen < count && n_seen < MAX_HOOKS; n_seen++) {
        HookSlot h;
        const uint64_t at = mem + A_HOOKS + n_seen * sizeof h;
        if (!plat_read(pid, at, &h, sizeof h) || h.state == H_NEW)
            return; /* the core has not finished with it */
        uint32_t state = h.state;
        if (state == H_ASKED) {
            state = take(mem, n_seen, &h) ? H_ACTIVE : H_REJECTED;
            plat_write(pid, at + offsetof(HookSlot, state), &state, 4);
        }
        say("  function %u at 0x%llx, used by %u: %s", n_seen, (unsigned long long)(h.fn - base), h.shared, state == H_ACTIVE ? "taken over" : "NOT taken over");
    }
}

/* What the game reads of its controller goes through the module, once the player has a Sense controller. The game calls these
 * functions through a table with their addresses: only those change. */
static uint64_t pad_was[N_PAD];
static bool pad_told;
static void look_for_pad(int i, uint64_t fn) { /* in a build that was not analysed the table can be another one */
    enum { AROUND = 256 };
    uint64_t t[2 * AROUND], is = 0;
    if (!fn || !plat_read(pid, base + its.pad[i] - AROUND * 8, t, sizeof t) || t[AROUND] == fn)
        return;
    for (int k = 0; k < 2 * AROUND; k++)
        if (t[k] == fn) {
            if (is) /* which one? */
                return;
            is = its.pad[i] + (uint64_t)(k - AROUND) * 8;
        }
    if (!is)
        return;
    say("the game's controller: place %d is 0x%llx, not 0x%llx", i, (unsigned long long)is, (unsigned long long)its.pad[i]);
    its.pad[i] = is;
}
static void lend_pad(const volatile uint64_t *give, const Funcs *f) {
    const uint64_t is[N_PAD] = {(uintptr_t)f->scePadReadState, (uintptr_t)f->scePadGetControllerInformation, (uintptr_t)f->scePadGetTriggerEffectState};
    uint64_t v[N_PAD] = {0};
    if (pad_told)
        return;
    pad_told = true;
    for (int i = 0; its.moved_most && i < N_PAD; i++)
        look_for_pad(i, is[i]);
    for (int i = 0; i < N_PAD; i++)
        if (!plat_read(pid, base + its.pad[i], &v[i], 8) || !v[i] || v[i] != is[i]) {
            say("the game's controller: place %d to change has 0x%llx, not 0x%llx, left alone: %s", i, (unsigned long long)v[i], (unsigned long long)is[i],
                i < 2 ? "the buttons of the Sense controllers will do nothing" : "the game can refuse to shoot with them");
            if (i < 2)
                return;
            v[i] = 0;
        }
    for (int i = 0; i < N_PAD; i++) {
        const uint64_t ours = give[i];
        if (v[i] && ours && plat_write(pid, base + its.pad[i], &ours, 8))
            pad_was[i] = v[i];
    }
    say("the buttons of the Sense controllers %s%s", pad_was[0] && pad_was[1] ? "go to the game" : "could NOT be added", pad_was[2] ? ", and how far their triggers are" : "");
}

/* Everything goes back: first the functions the core took over, then the bridge idles so that nobody is
 * inside, and then its function. */
static bool unhook(uint64_t mem) {
    bool ok = true;
    plain_tv(false);
    for (int i = 0; i < N_PAD; i++)
        if (pad_was[i])
            ok = plat_write(pid, base + its.pad[i], &pad_was[i], 8) && ok;
    for (uint32_t i = 0; i < n_taken; i++)
        ok = plat_write(pid, taken[i].fn, taken[i].old, 8) && ok;
    if (n_taken || pad_was[0])
        plat_sleep(200);
    ok = (!mem || set(mem | 8)) && ok;
    plat_sleep(200);
    ok = plat_write(pid, base + its.update, UPDATE_HEAD, 8) && ok;
    plat_sleep(200);
    say("the game's function is %s", ok ? "back as it was" : "NOT back: close the game");
    return ok;
}

static uint64_t find(int lib, const char *name) {
    static const char *const libs[][3] = {
        [LIB_KERNEL] = {"libkernel.sprx", "libkernel_sys.sprx", "libkernel_web.sprx"},
        [LIB_SYSMODULE] = {"libSceSysmodule.sprx"},
        [LIB_USER] = {"libSceUserService.sprx"},
        [LIB_PAD] = {"libScePad.sprx"},
        [LIB_VIDEO] = {"libSceVideoOut.sprx"},
        [LIB_HMD2] = {"libSceHmd2.sprx"},
        [LIB_TRACKER] = {"libSceVrTracker2.sprx"},
    };
    for (int i = 0; i < 3 && libs[lib][i]; i++) {
        const uint64_t a = plat_sym(pid, libs[lib][i], name);
        if (a)
            return a;
    }
    say("  missing: %s in %s", name, libs[lib][0]);
    return 0;
}
static uint64_t find_c(const char *name) { /* for the core */
    static const char *const libs[] = {"libSceLibcInternal.sprx", "libc.prx", "libc.sprx", "libkernel.sprx", "libkernel_sys.sprx", "libkernel_web.sprx"};
    uint64_t a = 0;
    for (size_t i = 0; i < sizeof libs / sizeof *libs && !a; i++)
        a = plat_sym(pid, libs[i], name);
    return a;
}
static const struct { int lib; const char *name; } funcs[] = {
#define X(ret, lib, name, args) {LIB_##lib, #name},
    SYSTEM_FUNCS(X) EXTRA_FUNCS(X) VR_FUNCS(X) GAZE_FUNCS(X)
#undef X
};
/* Fills part of Block.f. Returns how many are missing. */
static int resolve(uint64_t *to, int from, int n) {
    int missing = 0;
    for (int i = 0; i < n; i++)
        missing += !(to[i] = find(funcs[from + i].lib, funcs[from + i].name));
    return missing;
}

/* The object that holds the game's pictures for the TV. The game makes it while it starts: up to two minutes. */
static bool heap(uint64_t p) { return p > 0x10000 && !(p & 7) && p < 1ull << 47; }
static uint64_t find_output(void) {
    static uint8_t o[O_BYTES];
    uint64_t p = 0, color[3], meta[3], label, before = 0, after = 0;
    uint32_t w = 0, h = 0, video = 0, target[32];
    for (int t = 0;; t++) {
        if (t == 1200 || (t % 10 == 9 && plat_find(TITLE) != pid))
            return 0;
        if (t)
            wait_ms(0);
        const uint64_t at[3] = {base + its.renderer, 8, 0x28};
        bool ok = true;
        p = 0;
        for (int i = 0; i < 3 && ok; i++)
            ok = plat_read(pid, p + at[i], &p, 8) && heap(p);
        if (!ok || !plat_read(pid, p, o, sizeof o))
            continue;
        memcpy(&w, o + O_WIDTH, 4);
        memcpy(&h, o + O_HEIGHT, 4);
        memcpy(&video, o + O_VIDEO, 4);
        memcpy(target, o + O_TARGET, sizeof target);
        memcpy(color, o + O_COLOR, sizeof color);
        memcpy(meta, o + O_META, sizeof meta);
        memcpy(&label, o + O_DONE, 8);
        if (heap(label) && color[0] && color[1] && color[2] && plat_read(pid, label, &before, 8) && before >= FIRST_FRAMES && same_game()) {
            say("the game draws, %d ms later", t * 100);
            break;
        }
    }
    wait_ms(500);
    plat_read(pid, label, &after, 8);
    say("the TV's output: %u x %u, handle 0x%x, frame %llu, and %llu half a second later", w, h, video, (unsigned long long)before, (unsigned long long)after);
    for (int i = 0; i < 3; i++)
        say("  picture %d at 0x%llx, compression data at 0x%llx", i, (unsigned long long)color[i], (unsigned long long)meta[i]);
    for (int i = 0; i < 32; i += 8)
        say("  registers %x=%08x %x=%08x %x=%08x %x=%08x", target[i], target[i + 1], target[i + 2], target[i + 3], target[i + 4], target[i + 5], target[i + 6], target[i + 7]);
    const uint32_t info = target[T_INFO * 2 + 1], size = target[T_SIZE * 2 + 1];
    const uint32_t pw = (size >> 14 & 0x3fff) + 1, ph = (size & 0x3fff) + 1;
    bool ok = pw >= 1280 && pw <= 3840 && pw * 9 == ph * 16 && ((info >> 2 & 31) == 9 || (info >> 2 & 31) == 10) && after > before && after - before < 200;
    for (int i = 0; i < 3; i++)
        ok = ok && !(color[i] & 0xffff) && !(meta[i] & 0xff) && (meta[i] || !(info & INFO_COMPRESSED));
    return ok ? p : 0;
}

/* ---- what the player chose in the menu, for the next time: a number that only the scripts understand, except for the language.
 * A file from before the language was in it is of a version that only had Spanish. What the scripts keep that nobody chose is in the bits from
 * CHOICES up, and apart in the file, and so is what came later, from LATER up: each version reads the numbers that it knows, and what it does
 * not know does not take the rest away. */
enum { CHOICES = 40, LATER = 44 };
static void chosen(uint64_t kept) { /* see remember() in core/scene.lua */
    if (kept & 1) {
        spanish = (kept >> 36 & 3) != 1;
        quiet = kept >> 39 & 1;
    }
}
static FILE *kept_file(const char *how) {
    char s[200];
    snprintf(s, sizeof s, "%s/menu.txt", plat_dir());
    return fopen(s, how);
}
static uint64_t kept_before(void) {
    FILE *f = kept_file("r");
    unsigned long long v = 0, more = 0, later = 0;
    if (f) {
        const int n = fscanf(f, "%llu %llu %llu", &v, &more, &later);
        if (n < 1)
            v = 0;
        if (n < 2 || v >> CHOICES || more >> (LATER - CHOICES))
            more = later = 0;
        if (n < 3 || later >> (64 - LATER))
            later = 0;
        fclose(f);
    }
    return v | (uint64_t)more << CHOICES | (uint64_t)later << LATER;
}
static void keep(const char *number) {
    const uint64_t v = strtoull(number, NULL, 10), more = v >> CHOICES & ((1u << (LATER - CHOICES)) - 1), later = v >> LATER;
    FILE *f = kept_file("w");
    if (f) {
        fprintf(f, "%llu", (unsigned long long)(v & ((1ull << CHOICES) - 1)));
        if (more || later)
            fprintf(f, " %llu", (unsigned long long)more);
        if (later)
            fprintf(f, " %llu", (unsigned long long)later);
        fputc('\n', f);
        fclose(f);
    }
    chosen(v);
}

/* ---- what the two parts say: rings that only grow */
typedef struct {
    uint64_t at;
    uint32_t size, seen;
    const char *who;
    size_t len;
    char line[500];
} Log;
static void drain(Log *l, uint32_t to) {
    static char b[4096];
    if (to - l->seen > l->size)
        l->seen = to - l->size; /* too late: the oldest is lost */
    while (l->seen != to) {
        const uint32_t at = l->seen % l->size;
        uint32_t n = to - l->seen;
        if (n > sizeof b)
            n = sizeof b;
        if (n > l->size - at)
            n = l->size - at;
        if (!plat_read(pid, l->at + at, b, n))
            return;
        for (uint32_t i = 0; i < n; i++) {
            if (b[i] != '\n' && l->len < sizeof l->line - 1) {
                l->line[l->len++] = b[i];
                continue;
            }
            l->line[l->len] = 0;
            l->len = 0;
            say("  %s| %s", l->who, l->line);
            if (!strncmp(l->line, "@keep ", 6))
                keep(l->line + 6);
            else if (l->line[0] == '@') { /* for the player */
                const struct { const char *what, *text; } known[] = {{"rays", T_RAYS}, {"screen", T_ONLY_SCREEN}, {"headset", T_TURN_ON}, {"slow", T_SLOW}, {"first", T_FIRST}, {"third", T_THIRD}, {"hands", T_HANDS}, {"box", T_BOX}, {"nobox", T_NO_BOX}, {"marked", T_NOTED}, {"eyes", T_EYES}, {"noeyes", T_NO_EYES}};
                const struct { const char *what, *text; } hints[] = {{"eject", T_EJECT}, {"release", T_RELEASE}, {"magazine", T_MAGAZINE}, {"slide", T_SLIDE}, {"pump", T_PUMP}, {"shells", T_SHELLS}, {"open", T_OPEN}, {"close", T_CLOSE}, {"unlock", T_UNLOCK}, {"full", T_FULL}, {"empty", T_EMPTY}}; /* what a gun needs */
                bool hint = false;
                const char *const ways[] = {T_WAYS};
                const char *text = l->line + 1;
                const unsigned way = strncmp(text, "way ", 4) ? 0 : (unsigned)text[4] - '0';
                if (way - 1 < sizeof ways / sizeof *ways)
                    text = ways[way - 1];
                for (size_t k = 0; k < sizeof known / sizeof *known; k++)
                    if (!strcmp(text, known[k].what))
                        text = known[k].text;
                for (size_t k = 0; k < sizeof hints / sizeof *hints && !hint; k++)
                    if (!strcmp(text, hints[k].what)) {
                        text = hints[k].text;
                        hint = true;
                    }
                if (hint)
                    inform(text);
                else
                    tell(text);
            }
        }
        l->seen += n;
    }
}

/* ---- if the game crashes, the core stops there for a moment and this writes down where */
static void where(uint64_t mem, uint64_t v, const char *name) {
    if (v >= base && v < base + its.names)
        say("  %s 0x%llx: executable + 0x%llx", name, (unsigned long long)v, (unsigned long long)(v - base));
    else if (v >= mem + A_CORE && v < mem + A_HOOKS)
        say("  %s 0x%llx: core + 0x%llx", name, (unsigned long long)v, (unsigned long long)(v - mem - A_CORE));
    else if (v >= mem + A_VR && v < mem + A_HEAP)
        say("  %s 0x%llx: headset's module + 0x%llx", name, (unsigned long long)v, (unsigned long long)(v - mem - A_VR - B_IMAGE));
    else
        say("  %s 0x%llx", name, (unsigned long long)v);
}
static void crash_report(uint64_t mem, const Arena *a) {
    static const char *const names[] = {"rdi", "rsi", "rdx", "rcx", "r8", "r9", "rax", "rbx", "rbp", "r10", "r11", "r12", "r13", "r14", "r15"};
    const uint32_t one = 1;
    say("THE GAME CRASHED: signal %u, address 0x%llx", a->fault, (unsigned long long)a->fault_addr);
    say("  last call %u, last function %u, last stage %u, frames %u, state %u", a->last_call, a->last_hook, a->last_event, a->frames, a->state);
    int k = 2;
    while (k + 4 < 48 && (a->fault_ctx[k + 1] != 0x43 || a->fault_ctx[k + 4] != 0x3b))
        k++;
    if (k + 4 < 48) {
        where(mem, a->fault_ctx[k], "rip");
        where(mem, a->fault_ctx[k + 3], "rsp");
        for (int i = 0; i < 15 && k >= 19; i++)
            where(mem, a->fault_ctx[k - 19 + i], names[i]);
        for (int i = 0; i < 48; i++) {
            const uint64_t v = a->fault_stack[i];
            char name[16];
            snprintf(name, sizeof name, "stack + %x", i * 8);
            if ((v >= base && v < base + its.names) || (v >= mem && v < mem + A_HEAP))
                where(mem, v, name);
        }
    } else
        for (int i = 0; i < 48; i += 4)
            say("  %016llx %016llx %016llx %016llx", (unsigned long long)a->fault_ctx[i], (unsigned long long)a->fault_ctx[i + 1], (unsigned long long)a->fault_ctx[i + 2], (unsigned long long)a->fault_ctx[i + 3]);
    plat_write(pid, mem + offsetof(Arena, fault_ack), &one, 4);
}

static uint64_t clock_rate(void) {
    struct timespec a, b;
    clock_gettime(CLOCK_MONOTONIC, &a);
    const uint64_t t = __builtin_ia32_rdtsc();
    plat_sleep(400);
    const uint64_t u = __builtin_ia32_rdtsc();
    clock_gettime(CLOCK_MONOTONIC, &b);
    return (uint64_t)((double)(u - t) / ((double)(b.tv_sec - a.tv_sec) + (double)(b.tv_nsec - a.tv_nsec) / 1e9));
}

static int wait_for_game(void) {
    tell(T_OPEN_NOW);
    plat_system_log();
    for (int i = 0; i < 9000 && !(pid = plat_find(TITLE)); i++)
        plat_sleep(20);
    if (!pid)
        return end(1, T_TIMEOUT, "the game was not opened");
    say("game found, pid %d", pid);
    int marked = -1;
    for (int i = 0; i < 20 && marked < 0 && plat_find(TITLE) == pid; i++) {
        marked = plat_mark_vr2(pid);
        if (marked < 0)
            plat_sleep(50);
    }
    if (marked < 0)
        return end(1, T_FAILED, "the game could not be marked as a PS VR2 title. Nothing was changed.");
    if (!reserve_memory()) {
        if (plat_find(TITLE) != pid)
            return end(1, T_GAME_CLOSED, "the game closed as soon as it was opened");
        return end(1, its.moved_most ? T_NOT_ALIKE : T_OTHER_BUILD, "the game's start is not as analysed");
    }
    inform(T_MARKED);
    return 0;
}

/* Both parts work until the game closes; what they say goes into the report. */
static int follow(uint64_t mem) {
    const uint64_t vr = mem + A_VR;
    static Arena a;
    static Block h;
    Log vr_log = {.at = vr + B_LOG, .size = B_LOG_SIZE, .who = ""}, core_log = {.at = mem + A_LOG, .size = A_LOG_SIZE, .who = "game "};
    uint32_t last_log = 0, last_alive = 0, last_game = 0, shown = 0;
    int quiet = 0;
    bool told = false;
    for (int turn = 0;; turn++) {
        plat_sleep(100);
        if (!plat_read(pid, mem, &a, sizeof a) || a.magic != A_MAGIC || !plat_read(pid, vr, &h, sizeof h) || h.magic != B_MAGIC || (turn % 20 == 0 && plat_find(TITLE) != pid)) {
            say("headset frames %u; core: state %u, frames %u, errors %u, calls %u, exceptions %u", shown, a.state, a.frames, a.errors, a.calls, a.exceptions);
            return shown > 60 ? end(10, T_OK, "the game closed") : end(4, T_GAME_CLOSED, "the game closed before its picture was in the headset");
        }
        if (h.log_len != last_log || h.alive != last_alive)
            quiet = 0;
        else if (h.game_frames != last_game) /* with the game paused by the system, both stop */
            quiet++;
        last_log = h.log_len;
        last_alive = h.alive;
        last_game = h.game_frames;
        serve_hooks(mem, a.hooks);
        if (h.give[0])
            lend_pad(h.give, &h.f);
        drain(&vr_log, h.log_len);
        drain(&core_log, a.log_len);
        plat_system_log();
        if (a.fault) {
            crash_report(mem, &a);
            return end(8, T_CRASHED, "the game crashed");
        }
        if (a.state == C_FAIL && !told) {
            told = true;
            say("the scripts stopped: only the big screen from now on");
            tell(T_ONLY_SCREEN);
        }
        if (shown < 60 && h.vr_frames >= 60)
            inform(T_SHOWING);
        shown = h.vr_frames;
        if (h.state == S_WANT_VR_SYMBOLS) {
            uint64_t f[N_VR + N_GAZE];
            const int missing = resolve(f, FIRST_VR, N_VR), blind = resolve(f + N_VR, FIRST_VR + N_VR, N_GAZE);
            say("headset functions found: %d of %d, and %d of %d for where the player looks", N_VR - missing, (int)N_VR, N_GAZE - blind, (int)N_GAZE);
            uint32_t next = S_VR_SYMBOLS_READY;
            if (missing) { /* the module then stops by itself */
                next = 1;
                plat_write(pid, vr + offsetof(Block, stop), &next, 4);
            } else if (!plat_write(pid, vr + offsetof(Block, f) + FIRST_VR * 8, f, sizeof f) ||
                       !plat_write(pid, vr + offsetof(Block, state), &next, 4))
                return end(4, T_FAILED, "could not hand over the headset functions");
        }
        if (h.state == S_DONE)
            break;
        if (quiet > QUIET_S * 10) { /* a call never came back */
            say("no news from the module for %d seconds, with the game running", QUIET_S);
            break;
        }
    }
    /* without a headset there is nothing to do: the scene as it was, and then the game's code */
    if (a.state <= C_RUN) {
        const uint32_t one = 1;
        plat_write(pid, mem + offsetof(Arena, stop), &one, 4);
        for (int i = 0; i < 300 && !a.stopped && a.state != C_FAIL; i++) {
            plat_sleep(10);
            serve_hooks(mem, a.hooks);
            if (!plat_read(pid, mem, &a, sizeof a))
                break;
        }
        say("the scripts %s", a.stopped ? "left the scene as it was" : "did NOT answer");
    }
    drain(&vr_log, h.log_len);
    drain(&core_log, a.log_len);
    const bool back = unhook(mem);
    if (h.state != S_DONE)
        return end(5, T_STUCK, "the last line of the headset's module above is the last step that finished");
    say("result %u, code 0x%x, game frames %u, headset frames %u", h.result, h.code, h.game_frames, h.vr_frames);
    if (!back)
        return end(6, T_STUCK, "the hook could not be removed");
    switch (h.result) {
    case R_SHOWN: return end(10, T_OK, "the headset showed the game");
    case R_NOT_VR_APP: return end(11, T_REFUSED, "the libraries do not see the game as a PS VR2 title");
    case R_OUTPUT_REFUSED: return end(12, T_REFUSED, "the system refused the headset's output");
    case R_MEMORY: return end(15, T_MEMORY, "no memory for the headset");
    case R_NO_HEADSET: return end(13, T_HEADSET, "the headset could not be opened");
    default: return end(14, T_STOPPED, "a step failed, see above");
    }
}

/* The mod as it will be at `mem`. NULL, or what is wrong. Called first with 0, to know before touching the game. */
static const char *build(uint8_t *m, uint64_t mem, uint32_t size, uint64_t output, uint64_t hz) {
    static Funcs funcs_found;
    static bool searched;
    Arena *a = (Arena *)(void *)m;
    Block *b = (Block *)(void *)(m + A_VR);
    const size_t script = (size_t)(scene_end - scene);
    memset(m, 0, A_HEAP);
    if (!searched) {
        if (resolve((uint64_t *)&funcs_found, 0, N_SYSTEM))
            return "a system function is missing";
        resolve((uint64_t *)&funcs_found + N_SYSTEM, N_SYSTEM, N_EXTRA);
        searched = true;
    }
    if (script >= A_SCRIPT_SIZE)
        return "the script does not fit";
    const char *bad = image_place(vr_so, (size_t)(vr_so_end - vr_so), m + A_VR + B_IMAGE, B_LOG - B_IMAGE, mem + A_VR + B_IMAGE, NULL, &a->vr_entry);
    if (!bad)
        bad = image_place(core_so, (size_t)(core_so_end - core_so), m + A_CORE, A_HOOKS - A_CORE, mem + A_CORE, find_c, &a->entry);
    if (bad)
        return bad;
    b->magic = B_MAGIC;
    b->app = base + its.app;
    b->output = output;
    b->f = funcs_found;
    b->link.inside = 1;
    b->link.kept = kept_before();
    b->link.spanish = spanish;
    a->magic = A_MAGIC;
    a->stack_top = mem + A_STACK_END - 64;
    a->size = size;
    a->base = base;
    a->tsc_hz = hz;
    a->f_sigaction = find_c("sigaction");
    a->f_usleep = find_c("usleep");
    if (!a->f_usleep)
        a->f_usleep = (uintptr_t)funcs_found.sceKernelUsleep;
#ifdef NO_BLACK_BOX
    a->f_sigaction = 0;
#endif
    a->script_len = (uint32_t)script;
    a->its = its;
    memcpy(m + A_SCRIPT, scene, script);
    return NULL;
}
static bool copy_in(uint64_t mem, const uint8_t *m, uint8_t *check) {
    static const uint8_t blank[4096]; /* the pages are new: these are already so */
    for (size_t o = 0; o < A_HEAP; o += 4096)
        if (memcmp(m + o, blank, 4096) && !plat_write(pid, mem + o, m + o, 4096))
            return false;
    for (size_t o = 0; o < A_HEAP; o += 65536)
        if (!plat_read(pid, mem + o, check + o, 65536))
            return false;
    return !memcmp(m, check, A_HEAP) && plat_exec(pid, mem, A_HEAP);
}

int main(void) {
    chosen(kept_before());
    if (plat_find(TITLE)) /* the report, if there is one, can be of the mod that is in there: it is left alone */
        return end(1, T_CLOSE_FIRST, "the game was already open");
    mkdir(plat_dir(), 0777);
    snprintf(path, sizeof path, "%s/" NAME ".txt", plat_dir());
    char before[sizeof path];
    snprintf(before, sizeof before, "%s/" NAME "_prev.txt", plat_dir());
    rename(path, before); /* the one of the last time: whoever starts again after a crash still has it */
    report = fopen(path, "w");
    say(NAME " " VERSION_AND_BUILD ", firmware 0x%08x", plat_firmware());
    int r = wait_for_game();
    if (r)
        return r;

    /* checks: up to here only the mark and that call were written */
    uint64_t v = 0;
    uint8_t head[8];
    say("base 0x%llx, the build with %u types", (unsigned long long)base, its.types);
    if (!look_further()) {
        if (plat_find(TITLE) != pid)
            return end(1, T_GAME_CLOSED, "the game closed before the start");
        restore_memory_call();
        return leave(2, T_NOT_ALIKE, "a part of the game's engine is not as in the build that was analysed. The game was not touched.");
    }
    const uint64_t output = find_output();
    if (plat_find(TITLE) != pid)
        return end(1, T_GAME_CLOSED, "the game closed before the start");
    restore_memory_call();
    if (!same_game())
        return leave(2, T_OTHER_BUILD, "not the analysed build");
    if (!output)
        return leave(16, T_PICTURE, "the game's picture is not as analysed. The game was not touched.");
    slot = base + its.tdb + SLOT_IN_TDB;
    const uint64_t fn = base + its.update, cave = base + its.cave;
    if (!plat_read(pid, slot, &v, 8) || v || !plat_peek(pid, fn, head, 8) || memcmp(head, UPDATE_HEAD, 8) ||
        (its.moved_most && !(blank(its.cave, its.cave + CAVE_ROOM) && blank(its.rooms[0][0], its.rooms[0][1]))))
        return leave(2, T_DIRTY, "the hook's place is already in use");

    /* prepare everything on this side */
    static const uint32_t sizes[] = {32u << 20, 24u << 20};
    const size_t bl = (size_t)(bridge_end - bridge);
    uint8_t br[1024], in[8] = {0xE9, 0, 0, 0, 0, 0x90, 0x90, 0x90};
    uint8_t *m = malloc(A_HEAP), *check = malloc(A_HEAP);
    const uint64_t f_mmap = find(LIB_KERNEL, "mmap"), hz = clock_rate();
    const char *bad = m && check && f_mmap && bl <= CAVE_ROOM ? build(m, 0, 0, output, hz) : "no memory, or mmap is missing";
    if (bad) {
        say("not possible: %s", bad);
        return leave(2, T_FAILED, "a part is missing. The game was not touched.");
    }
    memcpy(br, bridge, bl);
    const int32_t back = (int32_t)(fn + 8 - (cave + bl)), jump = (int32_t)(cave - (fn + 5));
    memcpy(br + (bridge_back - bridge), &back, 4);
    memcpy(br + (bridge_size - bridge), &sizes[0], 4);
    memcpy(in + 1, &jump, 4);
    int marks = 0;
    for (size_t i = 0; i + 8 <= bl; i++) {
        uint64_t q;
        memcpy(&q, br + i, 8);
        if (q == 0x1111111111111111ull)
            memcpy(br + i, &slot, 8), marks++, i += 7;
        else if (q == 0x2222222222222222ull)
            memcpy(br + i, &f_mmap, 8), marks += 10, i += 7;
    }
    if (marks != 12)
        return leave(2, T_FAILED, "the bridge is not as expected");

    say("hooking the game; clock %.0f MHz", (double)hz / 1e6);
    if (!plat_write(pid, cave, br, bl))
        return leave(3, T_FAILED, "the bridge could not be written");
    if (!plat_write(pid, fn, in, 8)) {
        unhook(0);
        return end(3, T_FAILED, "the hook could not be written");
    }
    uint64_t mem = 0;
    uint32_t size = 0;
    for (size_t i = 0; i < sizeof sizes / sizeof *sizes && !mem; i++) {
        if (i && (!plat_write(pid, cave + (uint64_t)(bridge_size - bridge), &sizes[i], 4) || !set(0)))
            break;
        if (!answer(0, &v)) {
            unhook(0);
            return end(3, T_FAILED, "the game did not answer");
        }
        size = sizes[i];
        mem = v == 2 ? 0 : v;
        say("memory for the mod, %u MB: %s", size >> 20, mem ? "yes" : "no");
    }
    if (!mem) {
        unhook(0);
        return end(3, T_FAILED, "the game had no memory to give");
    }
    if (!set(mem | 4) || !answer(mem | 4, &v) || v != (mem | 8)) {
        unhook(mem);
        return end(3, T_FAILED, "the memory could not be prepared");
    }
    bad = build(m, mem, size, output, hz);
    if (bad || !copy_in(mem, m, check)) {
        unhook(mem);
        return end(3, T_FAILED, "the mod could not be copied. It never ran.");
    }
    free(m);
    free(check);
    say("mod at 0x%llx", (unsigned long long)mem);
    inform(T_STARTING);
    if (!set(mem | 1)) {
        unhook(mem);
        return end(3, T_FAILED, "the mod could not be started");
    }
    return follow(mem);
}
