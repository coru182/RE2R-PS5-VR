// SPDX-License-Identifier: GPL-3.0-or-later
/* Where things are in RE2 PPSA04288, the build with 80165 types. Offsets from the executable's base,
 * found by static analysis; docs/DESIGN.md says how each one is used. */
#ifndef GAME_H
#define GAME_H

#define TITLE "PPSA04288"
#define TDB_AT 0x6f75be0ull
#define N_TYPES 80165u
#define N_METHODS 536133u
#define SLOT_AT (TDB_AT + 0xE8) /* eight unused bytes */
#define CAVE_AT 0x5a18400ull    /* free space after the code */
#define UPDATE_AT 0x9cab80ull   /* InputSystem:update, once per frame */
#define UPDATE_ID 140325u

/* The renderer's start asks how much direct memory is free and takes it all. */
#define ASK_AT 0x2b6d2d2ull   /* its call to sceKernelAvailableDirectMemorySize */
#define ASK_FN 0x5a15c00ull   /* that import */
#define ASK_STUB 0x5a18380ull /* free space after the code */

/* The TV output: *(*(*(exe + RENDERER_AT) + 8) + 0x28) is an object with these fields. */
#define RENDERER_AT 0x8cf36e0ull
enum {
    O_WIDTH = 0x008,
    O_HEIGHT = 0x00c,
    O_VIDEO = 0x010,  /* VideoOut handle */
    O_SENT = 0x174,   /* the last frame given to the GPU */
    O_TARGET = 0x218, /* its colour target: sixteen pairs of register and value */
    O_COLOR = 0x298,  /* three pictures; frame n goes to number n % 3 */
    O_META = 0x2b0,   /* the compression data of each */
    O_DONE = 0x320,   /* -> the last frame the GPU finished */
    O_NEXT = 0x344,   /* the frame being built */
    O_TWO = 0x356,    /* set: only two pictures in use, number n % 2 */
    O_HDR = 0x5b4,
    O_BYTES = 0x5b8,
};
/* Pairs of the colour target that describe the picture. */
enum { T_BASE = 0, T_INFO = 2, T_COMPRESSION = 4, T_META = 9, T_SIZE = 14, T_LAYOUT = 15 };
#define INFO_COMPRESSED (1u << 28)
#define META_BYTES 0x28000u /* compression data of one picture */
#endif
