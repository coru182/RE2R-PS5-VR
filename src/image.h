// SPDX-License-Identifier: GPL-3.0-or-later
/* Places a shared ELF at the address it will have in the game. */
#ifndef IMAGE_H
#define IMAGE_H
#include <elf.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

/* Where a function of the game's process is, 0 if it is not there. */
typedef uint64_t (*ImageFind)(const char *name);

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
/* Copies it to dst, which has `room` bytes and will be `to` in the game, and leaves its entry's address
 * there in *entry. NULL when all went well, or what is wrong. */
static const char *image_place(const uint8_t *so, size_t n, uint8_t *dst, size_t room, uint64_t to, ImageFind find, uint64_t *entry) {
    const Elf64_Ehdr *e = (const Elf64_Ehdr *)so;
    const Elf64_Phdr *p = (const Elf64_Phdr *)(so + e->e_phoff);
    if (n < sizeof *e || memcmp(so, ELFMAG, SELFMAG) || image_dyn(so, DT_JMPREL))
        return "a part of the mod is not valid";
    for (int i = 0; i < e->e_phnum; i++) {
        if (p[i].p_type != PT_LOAD)
            continue;
        if (p[i].p_offset + p[i].p_filesz > n || p[i].p_vaddr + p[i].p_memsz > room)
            return "a part of the mod does not fit";
        memcpy(dst + p[i].p_vaddr, so + p[i].p_offset, p[i].p_filesz);
    }
    const Elf64_Rela *r = (const Elf64_Rela *)image_va(so, image_dyn(so, DT_RELA));
    const Elf64_Sym *s = (const Elf64_Sym *)image_va(so, image_dyn(so, DT_SYMTAB));
    const char *names = (const char *)image_va(so, image_dyn(so, DT_STRTAB));
    for (size_t i = 0; r && i < image_dyn(so, DT_RELASZ) / sizeof *r; i++) {
        uint64_t v = to + (uint64_t)r[i].r_addend;
        const uint32_t type = (uint32_t)ELF64_R_TYPE(r[i].r_info);
        if (type == R_X86_64_GLOB_DAT || type == R_X86_64_64) {
            const Elf64_Sym *y = s + ELF64_R_SYM(r[i].r_info);
            const uint64_t a = y->st_shndx ? to + y->st_value : find ? find(names + y->st_name) : 0;
            if (!a)
                return names + y->st_name;
            v = a + (uint64_t)r[i].r_addend;
        } else if (type != R_X86_64_RELATIVE)
            return "a part of the mod has an unexpected relocation";
        memcpy(dst + r[i].r_offset, &v, 8);
    }
    *entry = to + e->e_entry;
    return NULL;
}
#endif
