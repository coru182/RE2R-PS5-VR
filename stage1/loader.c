// SPDX-License-Identifier: GPL-3.0-or-later
/* re2vr1: shows a test picture on the PS VR2 from inside RE2, then removes itself.
 *
 *  1. Waits for RE2 to be opened and marks it as a PS VR2 title in the kernel's record of the
 *     process. It lasts until the game closes; nothing on disk changes.
 *     At the same moment it makes the game leave memory for the headset: the renderer takes all the
 *     direct memory that is free when it starts, and it is told that there is a little less.
 *  2. Checks that it is the build that was analysed, by its data.
 *  3. Hooks one per-frame function, which asks for memory and starts the module (vr.c).
 *  4. Finds the headset libraries' functions for the module and writes down what it reports.
 *  5. Puts the hooked function back. */
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "bridge.h"
#include "image.h"
#include "plat.h"
#include "shared.h"
#include "text.h"

#define VERSION "2"
#ifndef MENU_WAIT_S
#define MENU_WAIT_S 60
#endif
#ifndef QUIET_S
#define QUIET_S 60
#endif
#ifndef SHOW_S
#define SHOW_S 30
#endif

/* RE2 PPSA04288, 80165 types. Offsets from the executable's base. */
#define TITLE "PPSA04288"
#define TDB_AT 0x6f75be0ull
#define N_TYPES 80165u
#define N_METHODS 536133u
#define SLOT_AT (TDB_AT + 0xE8) /* eight unused bytes */
#define CAVE_AT 0x5a18400ull    /* free space after the code */
#define UPDATE_AT 0x9cab80ull   /* InputSystem:update, once per frame */
#define UPDATE_ID 140325u
/* The renderer's start asks how much direct memory is free and takes it all. */
#define ASK_AT 0x2b6d2d2ull  /* its call to sceKernelAvailableDirectMemorySize */
#define ASK_FN 0x5a15c00ull  /* that import */
#define ASK_STUB 0x5a18380ull /* free space after the code */
#define RESERVE (256u << 20)
static const uint8_t ASK_CODE[5] = {0xE8, 0x29, 0x89, 0xEA, 0x02};
static const uint8_t UPDATE_HEAD[8] = {0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56};

_Static_assert(BRIDGE_SIZE == B_SIZE && BRIDGE_PAGES * 4096 == B_USED, "bridge.h");
extern const uint8_t bridge[], bridge_end[], bridge_back[], vr_so[], vr_so_end[];

static FILE *report;
static char path[200];
static int pid;
static uint64_t base, slot;

void say(const char *f, ...) {
    char s[600];
    va_list a;
    va_start(a, f);
    vsnprintf(s, sizeof s, f, a);
    va_end(a);
    puts(s);
    fflush(stdout);
    if (report) {
        fprintf(report, "%s\n", s);
        fflush(report);
    }
}
static int end(int r, const char *text, const char *detail) {
    char s[400];
    say("RESULT %d: %s", r, detail);
    snprintf(s, sizeof s, "re2vr1 v" VERSION ": %s %s", text, r ? path : "");
    plat_notify(s);
    if (report)
        fclose(report);
    return r;
}

static bool same_game(void) {
    uint32_t h[5];
    uint64_t table, fn;
    if (!plat_read(pid, base + TDB_AT, h, sizeof h) || memcmp(h, "TDB", 4) || h[1] != 70 || h[3] != N_TYPES || h[4] != N_METHODS)
        return false;
    if (!plat_read(pid, base + TDB_AT + 0x70, &table, 8))
        return false;
    if (table < base)
        table += base + TDB_AT;
    return plat_read(pid, table + UPDATE_ID * 16ull + 8, &fn, 8) && fn == base + UPDATE_AT;
}

static void rel32(uint8_t *at, uint64_t next, uint64_t to) {
    const int32_t d = (int32_t)(to - next);
    memcpy(at, &d, 4);
}
/* Has to happen between the game's start and its renderer's: a race of a few seconds. */
static bool reserve_memory(void) {
    uint8_t code[5], stub[] = {0x41, 0x50,                   /* push r8 (where the size goes) */
                               0xE8, 0, 0, 0, 0,             /* the original call */
                               0x41, 0x58,                   /* pop r8 */
                               0x49, 0x81, 0x28, 0, 0, 0, 0, /* sub qword [r8], RESERVE */
                               0xC3};
    const uint32_t less = RESERVE;
    uint32_t h[5];
    int t = 0;
    for (; t < 4000; t++, plat_sleep(5)) { /* wait for the executable to be in memory */
        base = plat_base(pid);
        if (base && plat_read(pid, base + TDB_AT, h, sizeof h) && !memcmp(h, "TDB", 4) && plat_peek(pid, base + ASK_AT, code, 5))
            break;
        if (t % 200 == 199 && plat_find(TITLE) != pid)
            return false;
    }
    if (t == 4000 || h[1] != 70 || h[3] != N_TYPES || h[4] != N_METHODS || memcmp(code, ASK_CODE, 5)) {
        say("memory: the place to change is not as expected, left alone");
        return false;
    }
    rel32(stub + 3, base + ASK_STUB + 7, base + ASK_FN);
    memcpy(stub + 12, &less, 4);
    rel32(code + 1, base + ASK_AT + 5, base + ASK_STUB);
    if (!plat_write(pid, base + ASK_STUB, stub, sizeof stub) || !plat_write(pid, base + ASK_AT + 1, code + 1, 4))
        return false;
    say("memory: the game will leave %u MB free (ready after %d ms)", RESERVE >> 20, t * 5);
    return true;
}
/* The renderer asks once, at its start; afterwards the call goes back as it was. */
static void restore_memory_call(void) {
    say("memory: the call is %s", plat_write(pid, base + ASK_AT + 1, ASK_CODE + 1, 4) ? "back as it was" : "NOT back");
}
static void wait_ms(unsigned ms) {
    for (unsigned i = 0; i <= ms; i += 100) {
        plat_system_log();
        plat_sleep(100);
    }
}

static bool set(uint64_t v) { return plat_write(pid, slot, &v, 8); }
static bool answer(uint64_t from, uint64_t *v) { /* the game can be loading: up to a minute */
    for (int i = 0; i < 6000; i++) {
        if (!plat_read(pid, slot, v, 8))
            return false;
        if (*v != from)
            return true;
        plat_sleep(10);
    }
    return false;
}
/* Idle first, so nobody is inside the module when the function goes back. */
static bool unhook(uint64_t mem) {
    bool ok = !mem || set(mem | 8);
    plat_sleep(200);
    ok = plat_write(pid, base + UPDATE_AT, UPDATE_HEAD, 8) && ok;
    plat_sleep(200);
    say("the game's function is %s", ok ? "back as it was" : "NOT back: close the game");
    return ok;
}

static uint64_t find(int lib, const char *name) {
    static const char *const libs[][3] = {
        [LIB_KERNEL] = {"libkernel.sprx", "libkernel_sys.sprx", "libkernel_web.sprx"},
        [LIB_SYSMODULE] = {"libSceSysmodule.sprx"},
        [LIB_USER] = {"libSceUserService.sprx"},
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
static const struct { int lib; const char *name; } funcs[] = {
#define X(ret, lib, name, args) {LIB_##lib, #name},
    SYSTEM_FUNCS(X) VR_FUNCS(X)
#undef X
};
/* Fills part of Block.f. Returns how many are missing. */
static int resolve(uint64_t *to, int from, int n) {
    int missing = 0;
    for (int i = 0; i < n; i++)
        missing += !(to[i] = find(funcs[from + i].lib, funcs[from + i].name));
    return missing;
}

static uint32_t drain(uint64_t mem, uint32_t from, uint32_t to) {
    static char b[B_LOG_SIZE], line[400];
    static size_t len;
    if (to == from || !plat_read(pid, mem + B_LOG, b, sizeof b))
        return from;
    if (to - from > B_LOG_SIZE)
        from = to - B_LOG_SIZE;
    for (; from != to; from++) {
        const char c = b[from % B_LOG_SIZE];
        if (c != '\n' && len < sizeof line - 1) {
            line[len++] = c;
            continue;
        }
        line[len] = 0;
        len = 0;
        say("  | %s", line);
    }
    return from;
}

static int wait_for_game(void) {
    if (plat_find(TITLE))
        return end(1, T_CLOSE_FIRST, "the game was already open");
    plat_notify("re2vr1 v" VERSION ": " T_OPEN_NOW);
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
    if (!reserve_memory())
        return end(1, T_OTHER_BUILD, "the game's start is not as analysed");
    plat_notify("re2vr1 v" VERSION ": " T_MARKED);
    wait_ms(MENU_WAIT_S * 1000);
    if (plat_find(TITLE) != pid)
        return end(1, T_GAME_CLOSED, "the game closed before the test");
    restore_memory_call();
    return 0;
}

static int follow(uint64_t mem) {
    Block h;
    uint32_t seen = 0, last_log = 0, last_game = 0;
    int quiet = 0, idle = 0;
    for (;;) {
        plat_sleep(100);
        if (!plat_read(pid, mem, &h, sizeof h) || h.magic != B_MAGIC || (idle % 20 == 0 && plat_find(TITLE) != pid))
            return end(4, T_GAME_CLOSED, "the game closed during the test");
        idle++;
        quiet = h.log_len == last_log ? quiet + 1 : 0;
        last_log = h.log_len;
        seen = drain(mem, seen, h.log_len);
        plat_system_log();
        if (h.state == S_WANT_VR_SYMBOLS) {
            uint64_t f[N_VR];
            const int missing = resolve(f, N_SYSTEM, N_VR);
            say("headset functions found: %d of %d", N_VR - missing, (int)N_VR);
            uint32_t next = S_VR_SYMBOLS_READY;
            if (missing) { /* the module then stops by itself */
                next = 1;
                plat_write(pid, mem + offsetof(Block, stop), &next, 4);
            } else if (!plat_write(pid, mem + offsetof(Block, f) + N_SYSTEM * 8, f, sizeof f) ||
                       !plat_write(pid, mem + offsetof(Block, state), &next, 4))
                return end(4, T_FAILED, "could not hand over the headset functions");
            quiet = 0;
        }
        if (h.state == S_DONE)
            break;
        if (quiet > QUIET_S * 10) { /* a call never came back */
            say("no news from the module for %d seconds. Game frames in the last tenth of a second: %u", QUIET_S, h.game_frames - last_game);
            unhook(mem);
            return end(5, T_STUCK, "the last line above is the last step that finished");
        }
        last_game = h.game_frames;
    }
    drain(mem, seen, h.log_len);
    const bool back = unhook(mem);
    say("result %u, code 0x%x, game frames %u, headset frames %u", h.result, h.code, h.game_frames, h.vr_frames);
    if (!back)
        return end(6, T_STUCK, "the hook could not be removed");
    switch (h.result) {
    case R_SHOWN: return end(10, T_OK, "the headset showed the picture");
    case R_NOT_VR_APP: return end(11, T_REFUSED, "the libraries do not see the game as a PS VR2 title");
    case R_OUTPUT_REFUSED: return end(12, T_REFUSED, "the system refused the headset's output");
    case R_MEMORY: return end(15, T_MEMORY, "no memory for the headset");
    case R_NO_HEADSET: return end(13, T_HEADSET, "the headset could not be opened");
    default: return end(14, T_STOPPED, "a step failed, see above");
    }
}

int main(void) {
    mkdir(plat_dir(), 0777);
    snprintf(path, sizeof path, "%s/re2vr1.txt", plat_dir());
    report = fopen(path, "w");
    say("re2vr1 " VERSION ", firmware 0x%08x", plat_firmware());
    int r = wait_for_game();
    if (r)
        return r;

    /* checks: up to here only the mark was written */
    uint64_t v = 0;
    uint8_t head[8];
    base = plat_base(pid);
    if (!base || !same_game())
        return end(2, T_OTHER_BUILD, "not the analysed build");
    say("base 0x%llx", (unsigned long long)base);
    slot = base + SLOT_AT;
    const uint64_t fn = base + UPDATE_AT, cave = base + CAVE_AT;
    if (!plat_read(pid, slot, &v, 8) || v || !plat_peek(pid, fn, head, 8) || memcmp(head, UPDATE_HEAD, 8))
        return end(2, T_DIRTY, "the hook's place is already in use");

    /* prepare everything on this side */
    const size_t bl = (size_t)(bridge_end - bridge);
    uint8_t br[1024], in[8] = {0xE9, 0, 0, 0, 0, 0x90, 0x90, 0x90};
    uint8_t *m = calloc(1, B_USED), *check = malloc(B_USED);
    Block *b = (Block *)m;
    const uint64_t f_mmap = find(LIB_KERNEL, "mmap");
    if (!m || !check || bl > sizeof br || !f_mmap || resolve((uint64_t *)&b->f, 0, N_SYSTEM))
        return end(2, T_FAILED, "a system function is missing. The game was not touched.");
    memcpy(br, bridge, bl);
    const int32_t back = (int32_t)(fn + 8 - (cave + bl)), jump = (int32_t)(cave - (fn + 5));
    memcpy(br + (bridge_back - bridge), &back, 4);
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
    const char *bad = image_check(vr_so, (size_t)(vr_so_end - vr_so), B_LOG - B_IMAGE);
    if (marks != 12 || bad)
        return end(2, T_FAILED, bad ? bad : "the bridge is not as expected");

    say("hooking the game");
    if (!plat_write(pid, cave, br, bl))
        return end(3, T_FAILED, "the bridge could not be written");
    if (!plat_write(pid, fn, in, 8)) {
        unhook(0);
        return end(3, T_FAILED, "the hook could not be written");
    }
    if (!answer(0, &v) || v == 2) {
        unhook(0);
        return end(3, T_FAILED, v == 2 ? "the game had no memory to give" : "the game did not answer");
    }
    const uint64_t mem = v;
    if (!set(mem | 4) || !answer(mem | 4, &v) || v != (mem | 8)) {
        unhook(mem);
        return end(3, T_FAILED, "the memory could not be prepared");
    }
    b->magic = B_MAGIC;
    b->entry = image_place(vr_so, m + B_IMAGE, mem + B_IMAGE);
    b->stack_top = mem + B_STACK_END - 64;
    b->seconds = SHOW_S;
    if (!plat_write(pid, mem, m, B_USED) || !plat_read(pid, mem, check, B_USED) || memcmp(m, check, B_USED) || !plat_exec(pid, mem, B_USED)) {
        unhook(mem);
        return end(3, T_FAILED, "the module could not be copied. It never ran.");
    }
    say("module at 0x%llx", (unsigned long long)mem);
    plat_notify("re2vr1 v" VERSION ": " T_STARTING);
    if (!set(mem | 1)) {
        unhook(mem);
        return end(3, T_FAILED, "the module could not be started");
    }
    return follow(mem);
}
