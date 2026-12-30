// SPDX-License-Identifier: GPL-3.0-or-later
/* Places the module (a shared ELF with no imports) at the address it will have in the game. */
#ifndef IMAGE_H
#define IMAGE_H
#include <elf.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

static uint64_t image_dyn(const uint8_t *so, int64_t tag) {
    const Elf64_Ehdr *e = (const Elf64_Ehdr *)so;
    const Elf64_Phdr *p = (const Elf64_Phdr *)(so + e->e_phoff);
    for (int i = 0; i < e->e_phnum; i++)
        if (p[i].p_type == PT_DYNAMIC)
            for (const Elf64_Dyn *d = (const Elf64_Dyn *)(so + p[i].p_offset); d->d_tag; d++)
                if (d->d_tag == tag)
                    return d->d_un.d_val;
    return 0;
}
static const uint8_t *image_va(const uint8_t *so, uint64_t va) {
    const Elf64_Ehdr *e = (const Elf64_Ehdr *)so;
    const Elf64_Phdr *p = (const Elf64_Phdr *)(so + e->e_phoff);
    for (int i = 0; i < e->e_phnum; i++)
        if (p[i].p_type == PT_LOAD && va >= p[i].p_vaddr && va < p[i].p_vaddr + p[i].p_filesz)
            return so + p[i].p_offset + (va - p[i].p_vaddr);
    return NULL;
}
/* NULL when it can be placed, or why not. */
static const char *image_check(const uint8_t *so, size_t n, size_t room) {
    const Elf64_Ehdr *e = (const Elf64_Ehdr *)so;
    const Elf64_Phdr *p = (const Elf64_Phdr *)(so + e->e_phoff);
    if (n < sizeof *e || memcmp(so, ELFMAG, SELFMAG))
        return "the module is not valid";
    for (int i = 0; i < e->e_phnum; i++)
        if (p[i].p_type == PT_LOAD && (p[i].p_offset + p[i].p_filesz > n || p[i].p_vaddr + p[i].p_memsz > room))
            return "the module does not fit";
    const Elf64_Rela *r = (const Elf64_Rela *)image_va(so, image_dyn(so, DT_RELA));
    if (image_dyn(so, DT_JMPREL))
        return "the module has imports";
    for (size_t i = 0; r && i < image_dyn(so, DT_RELASZ) / sizeof *r; i++)
        if (ELF64_R_TYPE(r[i].r_info) != R_X86_64_RELATIVE)
            return "the module has an unexpected relocation";
    return NULL;
}
/* Copies it to dst, which will be `to` in the game. Returns the entry's address there. */
static uint64_t image_place(const uint8_t *so, uint8_t *dst, uint64_t to) {
    const Elf64_Ehdr *e = (const Elf64_Ehdr *)so;
    const Elf64_Phdr *p = (const Elf64_Phdr *)(so + e->e_phoff);
    for (int i = 0; i < e->e_phnum; i++)
        if (p[i].p_type == PT_LOAD)
            memcpy(dst + p[i].p_vaddr, so + p[i].p_offset, p[i].p_filesz);
    const Elf64_Rela *r = (const Elf64_Rela *)image_va(so, image_dyn(so, DT_RELA));
    for (size_t i = 0; r && i < image_dyn(so, DT_RELASZ) / sizeof *r; i++) {
        const uint64_t v = to + (uint64_t)r[i].r_addend;
        memcpy(dst + r[i].r_offset, &v, 8);
    }
    return to + e->e_entry;
}
#endif
