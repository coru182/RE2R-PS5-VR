// SPDX-License-Identifier: GPL-3.0-or-later
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <sys/user.h>
#include <fcntl.h>
#include <unistd.h>

#include <ps5/kernel.h>
#include <ps5/mdbg.h>

#include "plat.h"

#define PROC_DYNLIB 0x3e8 /* struct proc: loaded modules (ps5-payload-sdk, crt/kernel.c) */
#define INFO_TITLE 0x10
#define INFO_ATTR3 0x4c
#define ATTR3_VR2 0x400u

int sceKernelGetAppInfo(pid_t, void *);
typedef struct { char head[45]; char message[3075]; } Note;
int sceKernelSendNotificationRequest(int, Note *, size_t, int);
/* In the SDK's library, not in its public header. */
extern unsigned long KERNEL_ADDRESS_DMAP_BASE;
int kernel_proc_getpaddr(int pid, unsigned long vaddr, unsigned long *paddr, unsigned long *plen);

int plat_find(const char *title) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PROC, 0}, pid = 0;
    size_t n = 0;
    if (sysctl(mib, 4, NULL, &n, NULL, 0))
        return 0;
    n += n / 4 + 65536; /* the list can grow between the two calls */
    char *b = malloc(n);
    if (b && !sysctl(mib, 4, b, &n, NULL, 0))
        for (char *p = b; p + sizeof(int) < b + n && !pid;) {
            const struct kinfo_proc *k = (const struct kinfo_proc *)p;
            if (k->ki_structsize <= 0)
                break;
            p += k->ki_structsize;
            uint8_t info[0x400] = {0};
            if (strcasestr(k->ki_comm, "eboot") && !sceKernelGetAppInfo(k->ki_pid, info) && !strncmp((char *)info + INFO_TITLE, title, 9))
                pid = k->ki_pid;
        }
    free(b);
    return pid;
}

uint64_t plat_base(int pid) {
    /* The SDK follows the module list without looking: a process that is still starting has none, and
     * following a null pointer in the kernel would bring the console down. */
    uint64_t list = 0;
    const intptr_t kproc = kernel_get_proc(pid);
    if (!kproc || kernel_copyout(kproc + PROC_DYNLIB, &list, sizeof list) || list >> 47 != 0x1ffff)
        return 0;
    return (uint64_t)kernel_dynlib_mapbase_addr(pid, 0);
}

bool plat_peek(int pid, uint64_t at, void *to, size_t n) {
    for (size_t i = 0; i < n;) {
        unsigned long pa, len;
        size_t k = 4096 - ((at + i) & 4095);
        if (kernel_proc_getpaddr(pid, at + i, &pa, &len))
            return false;
        if (k > n - i)
            k = n - i;
        if (k > len)
            k = len;
        if (!k || kernel_copyout((intptr_t)(KERNEL_ADDRESS_DMAP_BASE + pa), (uint8_t *)to + i, k))
            return false;
        i += k;
    }
    return true;
}
/* mdbg can report success without having read: mark the end and check that it changed. */
static bool by_mdbg(int pid, uint64_t at, uint8_t *b, size_t n) {
    const size_t k = n < 16 ? n : 16;
    for (int t = 0; t < 2; t++) {
        const uint8_t mark = t ? 0x5A : 0xA5;
        memset(b + n - k, mark, k);
        if (mdbg_copyout(pid, (intptr_t)at, b, n))
            return false;
        for (size_t i = n - k; i < n; i++)
            if (b[i] != mark)
                return true;
    }
    return false;
}
bool plat_read(int pid, uint64_t at, void *to, size_t n) {
    static bool mdbg_works, kernel_works;
    if (!kernel_works && by_mdbg(pid, at, to, n))
        return mdbg_works = true;
    if (mdbg_works) /* it works here: this address is not valid */
        return false;
    return plat_peek(pid, at, to, n) && (kernel_works = true);
}

bool plat_write(int pid, uint64_t at, const void *from, size_t n) {
    for (size_t i = 0; i < n;) {
        unsigned long pa, len;
        size_t k = 4096 - ((at + i) & 4095);
        if (k > n - i)
            k = n - i;
        if (kernel_proc_getpaddr(pid, at + i, &pa, &len) || len < k ||
            kernel_copyin((const uint8_t *)from + i, (intptr_t)(KERNEL_ADDRESS_DMAP_BASE + pa), k))
            return false;
        i += k;
    }
    return true;
}

bool plat_exec(int pid, uint64_t at, size_t n) {
    return !kernel_set_vmem_protection(pid, (intptr_t)at, n, 7) && kernel_get_vmem_protection(pid, (intptr_t)at, 1) == 7 &&
           kernel_get_vmem_protection(pid, (intptr_t)(at + n - 1), 1) == 7;
}

uint64_t plat_sym(int pid, const char *lib, const char *name) {
    uint32_t handle;
    return kernel_dynlib_handle(pid, lib, &handle) ? 0 : (uint64_t)kernel_dynlib_dlsym(pid, handle, name);
}

int plat_mark_vr2(int pid) {
    uint8_t info[0x400] = {0}, proc[0x1000];
    int at = 0, hits = 0;
    uint32_t attr3;
    if (sceKernelGetAppInfo(pid, info))
        return -1;
    memcpy(&attr3, info + INFO_ATTR3, 4);
    say("attribute3 of the game: 0x%x", attr3);
    if (attr3 & ATTR3_VR2)
        return 0;
    const intptr_t kproc = kernel_get_proc(pid);
    if (!kproc || kernel_copyout(kproc, proc, sizeof proc))
        return -1;
    /* the record is found by its contents, attributes included, exactly once */
    for (int o = 0; o + 0x50 <= (int)sizeof proc; o += 4)
        if (!memcmp(proc + o + 0x20, info + 0x20, 0x30)) {
            at = o;
            hits++;
        }
    say("its record in the kernel: %d found, at +0x%x", hits, at);
    if (hits != 1)
        return -1;
    attr3 |= ATTR3_VR2;
    if (kernel_copyin(&attr3, kproc + at + INFO_ATTR3, 4))
        return -1;
    memset(info, 0, sizeof info);
    if (sceKernelGetAppInfo(pid, info))
        return -1;
    memcpy(&attr3, info + INFO_ATTR3, 4);
    say("attribute3 now: 0x%x", attr3);
    return attr3 & ATTR3_VR2 ? 1 : -1;
}

void plat_system_log(void) {
    static const char *const words[] = {"VR", "vr", "Hmd", "hmd", "HMD", "ayout", "AvControl", "HEAD", "inematic", "2port"};
    static const char *const personal[] = {"serId", "eviceId", "essionId", "Ksv", "ccount", "salt"}; /* people share reports */
    static int fd = -2, lines;
    static char line[300];
    static size_t len;
    char b[4096];
    if (fd == -2)
        say("system log: %s", (fd = open("/dev/klog", O_RDONLY | O_NONBLOCK)) < 0 ? "not available" : "open");
    if (fd < 0)
        return;
    for (int t = 0; t < 32; t++) {
        const ssize_t n = read(fd, b, sizeof b);
        if (n <= 0)
            return;
        for (ssize_t i = 0; i < n; i++) {
            if (b[i] != '\n') {
                if (len < sizeof line - 1 && b[i] >= ' ' && b[i] < 127)
                    line[len++] = b[i];
                continue;
            }
            line[len] = 0;
            len = 0;
            bool keep = false;
            for (size_t w = 0; w < sizeof words / sizeof *words && !keep; w++)
                keep = strstr(line, words[w]) != NULL;
            for (size_t w = 0; w < sizeof personal / sizeof *personal && keep; w++)
                keep = !strstr(line, personal[w]);
            if (keep && lines < 600) {
                lines++;
                say("  sys| %s", line);
            }
        }
    }
}
void plat_sleep(unsigned ms) { usleep(ms * 1000); }
void plat_notify(const char *text) {
    static Note n;
    memset(&n, 0, sizeof n);
    snprintf(n.message, sizeof n.message, "%s", text);
    sceKernelSendNotificationRequest(0, &n, sizeof n, 0);
}
uint32_t plat_firmware(void) { return kernel_get_fw_version(); }
const char *plat_dir(void) { return "/data/re2vr"; }
