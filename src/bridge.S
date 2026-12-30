/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Goes into free space at the end of the game's code. That area can't be read as data, so every
 * constant is inside an instruction and the loader fills it in.
 * slot: 0 = ask for memory | 2 = there was none | address = given | address|4 = touch the pages
 *       address|8 = touched, idle | address|1 = run */
#include "bridge.h"
    .section .rodata
    .globl bridge, bridge_size, bridge_end, bridge_back
bridge:
    pushq %rax; pushq %rcx; pushq %rdx; pushq %rsi; pushq %rdi
    pushq %r8;  pushq %r9;  pushq %r10; pushq %r11; pushq %rbx; pushq %r12
    movq %rsp, %rbx
    subq $528, %rsp
    andq $-64, %rsp
    movq %rsp, %r12
    fxsave (%rsp)
    cld
    movabsq $0x1111111111111111, %rax        /* slot */
    movq (%rax), %rdx
    testq %rdx, %rdx
    jz 1f
    testb $1, %dl
    jnz 3f
    testb $4, %dl
    jnz 2f
    jmp 9f
1:  xorl %edi, %edi                          /* mmap(0, size, read and write, private anonymous, -1, 0) */
    .byte 0xBE                               /* movl $size, %esi: the loader asks for less each time */
bridge_size:
    .long 0
    movl $3, %edx
    movl $0x1002, %ecx
    movq $-1, %r8
    xorl %r9d, %r9d
    movabsq $0x2222222222222222, %rax        /* the game's mmap */
    callq *%rax
    testl $0x3fff, %eax
    jnz 4f
    testq %rax, %rax
    jg 5f
4:  movl $2, %eax
5:  movabsq $0x1111111111111111, %rdx
    movq %rax, (%rdx)
    jmp 9f
2:  andq $-16384, %rdx                       /* the pages have to exist before the loader writes */
    movq %rdx, %rsi
    movl $BRIDGE_PAGES, %ecx
6:  movb $0, (%rdx)
    addq $4096, %rdx
    decl %ecx
    jnz 6b
    orq $8, %rsi
    movq %rsi, (%rax)
    jmp 9f
3:  andq $-16384, %rdx
    movq %rdx, %rdi
    movq 48(%rbx), %rsi                      /* the first argument of the game's function: its context */
    movq 16(%rdx), %rsp                      /* its own stack */
    callq *8(%rdx)
9:  movq %r12, %rsp
    fxrstor (%rsp)
    movq %rbx, %rsp
    popq %r12; popq %rbx; popq %r11; popq %r10; popq %r9; popq %r8
    popq %rdi; popq %rsi; popq %rdx; popq %rcx; popq %rax
    pushq %rbp                               /* what the hook replaced */
    movq %rsp, %rbp
    pushq %r15
    pushq %r14
    .byte 0xE9
bridge_back:
    .long 0
bridge_end:

    .globl vr_so, vr_so_end, core_so, core_so_end, scene, scene_end
    .balign 16
vr_so: .incbin VR_SO
vr_so_end:
    .balign 16
core_so: .incbin CORE_SO
core_so_end:
scene: .incbin SCENE
scene_end:
    .section .note.GNU-stack,"",@progbits
