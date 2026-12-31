// SPDX-License-Identifier: GPL-3.0-or-later
/* The script core: Lua with access to the game's own types, called by the game once per frame and
 * around its frame stages. Its start is spread across several frames. */
#include <setjmp.h>
#include <stdio.h>
#include <string.h>

#include "calls.h"
#include "eyes.h"
#include "game.h"
#include "hook.h"
#include "lauxlib.h"
#include "lualib.h"
#include "recore.h"
#include "shared.h"

void rt_init(Arena *a);
jmp_buf *rt_out;
static Arena *A;
static Tdb tdb;
static ReCore *core;

/* log_len only grows; the loader reads what is new every tenth of a second. */
static void put(const char *s) {
    size_t n = strlen(s);
    const uint32_t at = A->log_len;
    char *l = (char *)A + A_LOG;
    if (n > 60000)
        n = 60000;
    for (size_t i = 0; i <= n; i++)
        l[(at + i) % A_LOG_SIZE] = i < n ? s[i] : '\n';
    __atomic_store_n(&A->log_len, at + (uint32_t)n + 1, __ATOMIC_RELEASE);
}
void rt_fatal(const char *m) {
    put("FATAL ERROR");
    put(m);
    longjmp(*rt_out, 1);
}
static void on_log(void *ctx, const char *level, const char *m) {
    char s[1024];
    (void)ctx;
    if (!strcmp(level, "report") || strlen(m ? m : "") > 900) {
        put(m ? m : "?");
        return;
    }
    snprintf(s, sizeof s, "%s%s%s", strcmp(level, "info") ? level : "", strcmp(level, "info") ? ": " : "", m ? m : "(nil)");
    put(s);
}

/* Errors, strings, numbers and the collector: if any of this fails, stop here. */
static bool lua_works(void) {
    static const char src[] =
        "local ok, e = pcall(error, 'x') assert(not ok and e == 'x')\n"
        "assert(string.format('%.3f %d %s', 2^0.5, 7, 'ab') == '1.414 7 ab' and tonumber('2.5e1') == 25.0)\n"
        "local t = {} for i = 1, 5000 do t[i] = {i, tostring(i)} end t = nil collectgarbage()\n"
        "assert(math.abs(math.sin(1) - 0.8414709848) < 1e-9) return 42";
    static const luaL_Reg libs[] = {{"_G", luaopen_base}, {"string", luaopen_string}, {"math", luaopen_math}, {"table", luaopen_table}};
    lua_State *L = luaL_newstate();
    if (!L)
        rt_fatal("out of memory for Lua");
    for (int i = 0; i < 4; i++) {
        luaL_requiref(L, libs[i].name, libs[i].func, 1);
        lua_pop(L, 1);
    }
    bool ok = !luaL_loadstring(L, src) && !lua_pcall(L, 0, 1, 0) && lua_tointeger(L, -1) == 42;
    if (!ok)
        put(lua_tostring(L, -1));
    lua_close(L);
    return ok;
}

/* If the game crashes: write down where, and give the loader time to copy it. */
typedef struct { void (*fn)(int, void *, void *); int flags; uint32_t mask[4]; } Act; /* the console's struct sigaction */
_Static_assert(sizeof(Act) == 32, "Act");
static int (*sys_action)(int, const Act *, Act *);
static void (*sys_sleep)(unsigned);
static Act before[32];
static void on_fault(int sig, void *info, void *uc) {
    static int once;
    if (!__atomic_exchange_n(&once, 1, __ATOMIC_SEQ_CST)) {
        memcpy(A->fault_ctx, uc, sizeof A->fault_ctx);
        memcpy(&A->fault_addr, (uint8_t *)info + 24, 8);
        for (int k = 2; k + 4 < 48; k++) { /* saved registers: rip, cs = 0x43, rflags, rsp, ss = 0x3b */
            const uint64_t *c = A->fault_ctx + k;
            if (c[1] != 0x43 || c[4] != 0x3b)
                continue;
            const uint64_t sp = c[3];
            if (sp > 0x10000 && sp < 1ull << 47 && !(sp & 7))
                memcpy(A->fault_stack, (void *)(uintptr_t)sp, sizeof A->fault_stack);
            break;
        }
        __atomic_store_n(&A->fault, (uint32_t)sig, __ATOMIC_SEQ_CST);
    }
    for (int i = 0; i < 300 && !A->fault_ack; i++)
        sys_sleep(10000);
    sys_action(sig, &before[sig], NULL); /* let it take its normal course */
}
static void catch_faults(void) {
    static const int s[] = {4, 5, 8, 10, 11}; /* ILL TRAP FPE BUS SEGV */
    char m[64];
    int ok = 0;
    sys_action = (int (*)(int, const Act *, Act *))(uintptr_t)A->f_sigaction;
    sys_sleep = (void (*)(unsigned))(uintptr_t)A->f_usleep;
    for (int i = 0; i < 5; i++) {
        const Act a = {on_fault, 0x40, {0}};
        ok += !sys_action(s[i], &a, &before[s[i]]);
    }
    snprintf(m, sizeof m, "black box: %d of 5", ok);
    put(m);
}

static int l_clock(lua_State *L) { /* wall-clock time, in seconds */
    static uint64_t t0;
    const uint64_t t = __builtin_ia32_rdtsc();
    if (!t0)
        t0 = t;
    lua_pushnumber(L, (double)(t - t0) / (double)A->tsc_hz);
    return 1;
}
static int l_report(lua_State *L) {
    (void)L;
    recore_report(core);
    return 0;
}
static int l_cost(lua_State *L) { /* milliseconds per frame since the last call: average and largest */
    const double ms = 1000.0 / (double)A->tsc_hz;
    lua_pushnumber(L, A->cyc_n ? (double)A->cyc_sum / (double)A->cyc_n * ms : 0);
    lua_pushnumber(L, (double)A->cyc_max * ms);
    lua_pushinteger(L, (lua_Integer)(A->heap_used >> 10));
    A->cyc_sum = A->cyc_n = A->cyc_max = 0;
    return 3;
}
static void counters(void) {
    A->errors = (uint32_t)recore_errors(core);
    A->calls = game_calls;
    A->exceptions = game_exceptions;
}
static void frame_end(void) {
    const uint64_t d = A->frame_cyc;
    A->frame_cyc = 0;
    A->cyc_sum += d;
    A->cyc_n++;
    if (d > A->cyc_max)
        A->cyc_max = d;
    counters();
}

static void step(void) {
    static bool tried;
    char s[256];
    switch (A->state) {
    case C_NEW: /* Lua alone */
        rt_init(A);
        if (!lua_works())
            rt_fatal("Lua did not give the expected result");
        put("Lua is running inside the game");
        if (A->f_sigaction && A->f_usleep)
            catch_faults();
        A->state = C_LUA;
        break;
    case C_LUA: { /* the game's types */
        if (A->size - A_HEAP < TDB_HEAP)
            rt_fatal("the game granted too little memory for its type database");
        const char *e = tdb_open(&tdb, (const void *)(uintptr_t)(A->base + A->its.tdb), A->its.tdb_end - A->its.tdb);
        if (e)
            rt_fatal(e);
        A->types = tdb.ntypes;
        snprintf(s, sizeof s, "game types read: %u", tdb.ntypes);
        put(s);
        ReBackend b = {.log = on_log};
        game_backend(&b, &tdb, A);
        hooks_init(A, &b, &tdb);
        if (!(core = recore_new(&tdb, &b, ".")))
            rt_fatal("could not create the core");
        hooks_core(core);
        lua_State *L = recore_lua(core);
        lua_getglobal(L, "os");
        lua_pushcfunction(L, l_clock);
        lua_setfield(L, -2, "clock");
        lua_pop(L, 1);
        lua_register(L, "__report", l_report);
        lua_register(L, "__cost", l_cost);
        eyes_open(A, &tdb, L);
        A->state = C_LOAD;
        break;
    }
    case C_LOAD: {
        const bool ok = recore_load(core, (const char *)A + A_SCRIPT, A->script_len, "scene.lua");
        snprintf(s, sizeof s, "scene script %s, memory used %u KB", ok ? "loaded" : "FAILED", (unsigned)(A->heap_used >> 10));
        put(s);
        if (!ok)
            rt_fatal("without it there is only the big screen");
        A->state = C_RUN;
        break;
    }
    default:
        if (A->stop) {
            recore_fire(core, "reset");
            if (A->entries)
                entries_remove();
            A->entries = 0;
            A->stopped = 1;
            A->state = C_PAUSE;
            return;
        }
        if (!A->entries && !tried) {
            tried = true;
            void *mine = game_thread_context(), *given = game_context(NULL); /* they must match, or neither is trusted */
            game_context(given);
            A->entries = mine == given && entries_install(frame_end);
            put(A->entries ? "frame stages: attached" : mine == given ? "frame stages: NOT found" : "thread context: MISMATCH");
        }
        hooks_commit();
        counters();
    }
}

/* From the bridge. ctx: the game's context for this thread. */
__attribute__((visibility("default"))) void core_frame(Arena *a, void *ctx) {
    ((void (*)(void *))(uintptr_t)a->vr_entry)((uint8_t *)a + A_VR);
    if (a->state == C_FAIL || a->state == C_PAUSE)
        return;
    A = a;
    const bool locked = a->state == C_RUN;
    if (locked && !lua_enter()) /* another thread is using Lua: skip this frame */
        return;
    void *old = game_context(ctx);
    jmp_buf here, *prev = rt_out;
    rt_out = &here;
    a->frames++;
    if (!setjmp(here))
        step();
    else
        a->state = C_FAIL;
    rt_out = prev;
    game_context(old);
    if (locked)
        lua_leave();
}
