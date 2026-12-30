// SPDX-License-Identifier: GPL-3.0-or-later
#include <stdarg.h>

#include "module.h"

#define DIRECT_END (16ll << 30)

Block *B;
Funcs *F;

void *memset(void *d, int c, size_t n) {
    void *r = d;
    __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory");
    return r;
}
void *memcpy(void *restrict d, const void *restrict s, size_t n) {
    void *r = d;
    __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) : : "memory");
    return r;
}

/* ---- log: a ring the loader drains. Only the module's thread writes */
static void put_char(char c) {
    ((char *)B)[B_LOG + B->log_len % B_LOG_SIZE] = c;
    __atomic_store_n(&B->log_len, B->log_len + 1, __ATOMIC_RELEASE);
}
static void put_num(uint64_t v, unsigned radix, int digits) {
    char s[24];
    int n = 0;
    do
        s[n++] = "0123456789abcdef"[v % radix];
    while ((v /= radix) || n < digits);
    while (n)
        put_char(s[--n]);
}
void say(const char *f, ...) {
    va_list a;
    va_start(a, f);
    for (; *f; f++) {
        if (*f != '%') {
            put_char(*f);
            continue;
        }
        switch (*++f) {
        case 's':
            for (const char *s = va_arg(a, const char *); *s; s++)
                put_char(*s);
            break;
        case 'x': put_num(va_arg(a, unsigned), 16, 1); break;
        case 'X': put_num(va_arg(a, uint64_t), 16, 1); break;
        case 'd': {
            const int v = va_arg(a, int);
            if (v < 0)
                put_char('-');
            put_num(v < 0 ? 0u - (unsigned)v : (unsigned)v, 10, 1);
            break;
        }
        case 'f': {
            double v = va_arg(a, double);
            if (!(v > -1e6 && v < 1e6)) { /* also NaN */
                put_char('?');
                break;
            }
            if (v < 0) {
                put_char('-');
                v = -v;
            }
            const uint64_t m = (uint64_t)(v * 1000 + 0.5);
            put_num(m / 1000, 10, 1);
            put_char('.');
            put_num(m % 1000, 10, 3);
            break;
        }
        default: put_char(*f);
        }
    }
    va_end(a);
    put_char('\n');
}

/* ---- direct memory */
bool alloc(Mem *m, uint64_t size, uint64_t align, const char *what) {
    if (m->va)
        return true;
    size = (size + 0xffff) & ~0xffffull;
    if (align < 0x10000)
        align = 0x10000;
    m->at = -1;
    m->size = size;
    int rc = F->sceKernelAllocateDirectMemory(0, DIRECT_END, size, align, 12 /* write-back, shared with the GPU */, &m->at);
    const bool got = rc == 0;
    if (got)
        rc = F->sceKernelMapDirectMemory(&m->va, size, 0x33 /* CPU and GPU, read and write */, 0, m->at, align);
    say("memory for %s: 0x%X bytes -> 0x%x", what, size, (unsigned)rc);
    if (rc || !m->va) {
        if (got)
            F->sceKernelReleaseDirectMemory(m->at, size);
        m->va = NULL;
        B->code = (uint32_t)rc;
        B->result = R_MEMORY;
        return false;
    }
    memset(m->va, 0, size);
    return true;
}
void release(Mem *m) {
    if (!m->va)
        return;
    F->sceKernelMunmap(m->va, m->size);
    F->sceKernelReleaseDirectMemory(m->at, m->size);
    m->va = NULL;
}
