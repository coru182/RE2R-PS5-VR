// SPDX-License-Identifier: GPL-3.0-or-later
/* re2vrprobe: read-only survey of the PS VR2 side of a running game.
 *
 * It answers what has to be known before anything is loaded into the game:
 *   - whether the game has the PS VR2 libraries loaded, where, and what they export;
 *   - how the system classified the running game (its app attributes);
 *   - what the installed param.json of that game declares.
 *
 * Library symbols come from the kernel's own copy of each module's dynamic section, so no library
 * or game code is ever read. Nothing is written outside /data/re2vr. */
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <sys/user.h>
#include <unistd.h>

#include <ps5/kernel.h>

#include "text.h"

#define OUT_DIR "/data/re2vr"
#define VERSION "1"
#define PROC_DYNLIB 0x3e8 /* struct proc: list of loaded modules (ps5-payload-sdk, crt/kernel.c) */
#define MAX_MODULES 512
#define MAX_TABLE (8u << 20)
#define APPINFO_TITLE 0x10
#define APPINFO_ATTR3 0x4c
#define ATTR3_VR2 0x400u

/* Kernel structures, as in ps5-payload-sdk (crt/kernel.h). */
typedef struct {
    uint64_t next, path, unknown0[2];
    uint32_t refcount;
    uint64_t handle, mapbase, mapsize, textsize, database, datasize;
    uint64_t unknown1, unknown1size, entry, unknown2, vaddrbase;
    uint32_t tlsindex;
    uint64_t tlsinit, tlsinitsize, tlssize, tlsoffset, tlsalign, pltgot, unknown3[6];
    uint64_t init, fini, eh_frame_hdr, eh_frame_hdr_size, eh_frame, eh_frame_size;
    int32_t status, flags;
    uint64_t unknown4[5], dynsec;
} Module;
typedef struct {
    uint64_t next, prev, sysvec;
    uint32_t refcount;
    uint64_t size, symtab, symtabsize, strtab, strtabsize;
} DynSec;
typedef struct {
    uint32_t name;
    uint8_t info, other;
    uint16_t shndx;
    uint64_t value, size;
} Sym;
_Static_assert(sizeof(Sym) == 24, "Elf64_Sym");

typedef struct { char head[45]; char message[3075]; } Note;
int sceKernelSendNotificationRequest(int, Note *, size_t, int);
int sceKernelGetAppInfo(pid_t, void *);

static const char *const vr_libs[] = {"libSceHmd2.", "libSceVrTracker2.", "libSceVrHand.", "libScePad.", "libSceVideoOut."};
#define NLIBS (sizeof vr_libs / sizeof *vr_libs)

static FILE *report;

static void say(const char *f, ...) {
    char s[1024];
    va_list a;
    va_start(a, f);
    vsnprintf(s, sizeof s, f, a);
    va_end(a);
    puts(s);
    if (report) {
        fprintf(report, "%s\n", s);
        fflush(report);
    }
}

static void notify(const char *f, ...) {
    static Note n;
    va_list a;
    memset(&n, 0, sizeof n);
    va_start(a, f);
    vsnprintf(n.message, sizeof n.message, f, a);
    va_end(a);
    sceKernelSendNotificationRequest(0, &n, sizeof n, 0);
}

static int kread(uint64_t at, void *to, size_t n) {
    return at >> 47 != 0x1ffff ? -1 : kernel_copyout((intptr_t)at, to, n); /* kernel addresses only */
}

static void symbols(const Module *m) {
    DynSec d;
    if (kread(m->dynsec, &d, sizeof d)) {
        say("    symbols: not readable");
        return;
    }
    if (!d.symtabsize || !d.strtabsize || d.symtabsize > MAX_TABLE || d.strtabsize > MAX_TABLE) {
        say("    symbols: unexpected sizes %llu / %llu", (unsigned long long)d.symtabsize, (unsigned long long)d.strtabsize);
        return;
    }
    Sym *s = malloc(d.symtabsize);
    char *t = malloc(d.strtabsize + 1);
    if (!s || !t || kread(d.symtab, s, d.symtabsize) || kread(d.strtab, t, d.strtabsize)) {
        say("    symbols: tables not readable");
    } else {
        unsigned out = 0;
        t[d.strtabsize] = 0;
        for (size_t i = 0; i < d.symtabsize / sizeof *s; i++) {
            if (!s[i].value || s[i].name >= d.strtabsize)
                continue;
            say("    %.11s +0x%llx %llu", t + s[i].name, (unsigned long long)s[i].value, (unsigned long long)s[i].size);
            out++;
        }
        say("    symbols: %u exported", out);
    }
    free(s);
    free(t);
}

/* Lists a process's modules, with the symbols of the VR libraries.
 * Returns a bit for each entry of vr_libs found, or -1 when the list can't be read. */
static int modules(pid_t pid) {
    const uint64_t proc = (uint64_t)kernel_get_proc(pid);
    uint64_t at = 0;
    int found = 0;
    if (!proc || kread(proc + PROC_DYNLIB, &at, sizeof at) || !at || kread(at, &at, sizeof at))
        return -1;
    for (int i = 0; at && i < MAX_MODULES; i++) {
        Module m;
        char path[256] = "";
        if (kread(at, &m, sizeof m))
            return found ? found : -1;
        if (kread(m.path, path, sizeof path - 1))
            path[0] = 0;
        const char *name = strrchr(path, '/');
        name = name ? name + 1 : path;
        int lib = -1;
        for (size_t k = 0; k < NLIBS; k++)
            if (!strncmp(name, vr_libs[k], strlen(vr_libs[k])))
                lib = (int)k;
        if (lib >= 0)
            found |= 1 << lib;
        say("  %3llx base 0x%llx size 0x%llx text 0x%llx  %s", (unsigned long long)m.handle, (unsigned long long)m.mapbase,
            (unsigned long long)m.mapsize, (unsigned long long)m.textsize, name);
        if (lib >= 0)
            symbols(&m);
        at = m.next;
    }
    return found;
}

static void param_json(const char *title) {
    static const char *const where[] = {"/mnt/sandbox/pfsmnt/%s-app0/sce_sys/param.json", "/user/appmeta/%s/param.json",
                                        "/system_data/priv/appmeta/%s/param.json"};
    for (size_t i = 0; i < sizeof where / sizeof *where; i++) {
        char path[160], line[512];
        snprintf(path, sizeof path, where[i], title);
        FILE *f = fopen(path, "r");
        if (!f) {
            say("param.json: %s: not there (errno %d)", path, errno);
            continue;
        }
        say("param.json: %s", path);
        while (fgets(line, sizeof line, f))
            if (strstr(line, "ttribute") || strstr(line, "ersion") || strstr(line, "applicationDrmType")) {
                line[strcspn(line, "\r\n")] = 0;
                say("  %s", line);
            }
        fclose(f);
    }
}

static void app_info(pid_t pid, const uint8_t *info) {
    uint32_t attr3;
    memcpy(&attr3, info + APPINFO_ATTR3, 4);
    say("app info of pid %d:", pid);
    for (int o = 0; o < 0x80; o += 16) {
        char s[64] = "";
        for (int i = 0; i < 16; i++)
            snprintf(s + i * 3, sizeof s - (size_t)i * 3, "%02x ", info[o + i]);
        say("  %02x: %s", o, s);
    }
    say("  attribute3 0x%x: %s", attr3, attr3 & ATTR3_VR2 ? "PS VR2 supported" : "no PS VR2");
}

static struct kinfo_proc *processes(size_t *size) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PROC, 0};
    for (int t = 0; t < 4; t++) {
        size_t n = 0;
        if (sysctl(mib, 4, NULL, &n, NULL, 0))
            return NULL;
        n += n / 4 + 65536; /* the list can grow between the two calls */
        void *b = malloc(n);
        if (b && !sysctl(mib, 4, b, &n, NULL, 0)) {
            *size = n;
            return b;
        }
        free(b);
    }
    return NULL;
}

int main(void) {
    static uint8_t info[0x400];
    size_t size = 0;
    pid_t game = -1;
    char title[10] = "", path[128];

    notify(T_START, VERSION);
    if (mkdir(OUT_DIR, 0777) && errno != EEXIST)
        printf("mkdir %s: errno %d\n", OUT_DIR, errno);
    char *list = (char *)processes(&size);
    if (!list) {
        notify(T_FAILED);
        return 1;
    }
    for (char *p = list; p + sizeof(int) < list + size;) {
        const struct kinfo_proc *k = (const struct kinfo_proc *)p;
        if (k->ki_structsize <= 0)
            break;
        p += k->ki_structsize;
        memset(info, 0, sizeof info);
        if (sceKernelGetAppInfo(k->ki_pid, info))
            continue;
        const char *id = (const char *)info + APPINFO_TITLE;
        if (strncmp(id, "PPSA", 4) || strcasestr(k->ki_comm, "eboot") == NULL)
            continue;
        game = k->ki_pid;
        memcpy(title, id, 9);
        break;
    }
    for (char *c = title; *c; c++)
        if (!((*c >= 'A' && *c <= 'Z') || (*c >= '0' && *c <= '9')))
            *c = '_';
    snprintf(path, sizeof path, OUT_DIR "/vr_%s.txt", game > 0 ? title : "no_game");
    report = fopen(path, "w");
    say("re2vrprobe " VERSION " (read only), firmware 0x%08x", kernel_get_fw_version());
    if (game < 0) {
        say("no PS5 game is running");
        notify(T_NO_GAME);
        free(list);
        if (report)
            fclose(report);
        return 1;
    }
    say("game %s, pid %d", title, game);
    memset(info, 0, sizeof info);
    if (sceKernelGetAppInfo(game, info) == 0)
        app_info(game, info);
    param_json(title);
    say("modules of the game:");
    const int libs = modules(game);
    if (libs < 0)
        say("  the module list is not readable");

    say("RESULT: %s", libs < 0 ? "incomplete" : libs & 1 ? "OK, the headset library is loaded" : "OK, the headset library is not loaded");
    const int bad = report == NULL || ferror(report);
    if (report)
        fclose(report);
    free(list);
    if (bad)
        notify(T_NOT_SAVED);
    else
        notify(libs < 0 ? T_PARTIAL : libs & 1 ? T_DONE_VR : T_DONE_FLAT, title, path);
    return bad || libs < 0;
}
