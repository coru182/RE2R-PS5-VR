// SPDX-License-Identifier: GPL-3.0-or-later
/* Where things are in each build of RE2 (PPSA04288) that the mod knows. Offsets from the executable's base. A build is known by its
 * type database: how many types and methods it has. What is the same in all of them is in game.h. */
#ifndef BUILDS_H
#define BUILDS_H
#include <stdint.h>
#include "game.h"

typedef struct {
    uint32_t types, methods;
    uint32_t moved, moved_most; /* the engine: how much further on it is than in the build with 80165 types, at least and at most. src/look.h looks for it. No most: all of it is known */
    uint64_t tdb, tdb_end;      /* the type database, and the end of the data in the file */
    uint64_t code_end;          /* no function starts after this */
    uint64_t names, names_end;  /* read-only data */
    /* free space after the code */
    uint64_t cave, ask_stub;
    uint32_t rooms[2][2];       /* for the functions that the core takes over */
    uint64_t update;            /* InputSystem:update, once per frame */
    /* the renderer, and what it asks the console: see game.h */
    uint64_t ask, ask_fn, tv[N_TV_QUESTIONS], renderer;
    /* the engine, for the scripts */
    uint64_t context, addref, release, frame, locals, frame_end, app, vm, wrappers;
    uint32_t n_wrappers;
    /* what the two eyes need, and the models */
    uint64_t projection, mirror, gui_draw, gui_matrix, scene, give_back, vertices_kind, indices_kind;
    /* the picture sharper on a part of it. Without one of these, that is not offered */
    uint64_t sharpen, numbers, run, dispatch, dispatch_from, registers;
    /* where the game keeps the addresses of functions of the system: the one of the stack's guard, and those of libScePad */
    uint64_t guard, pad[N_PAD];
    /* the game's own, which are in its type database too. 0: they are found there by their names (core/eyes.c) */
    uint64_t input, dark, fire, muzzle, fire_from, fire_room; /* the last two: where the bullet's call to `fire` returns to, the first place and how many there are */
} Where;

static const Where BUILDS[] = {
    /* the one that was analysed */
    {.types = N_TYPES, .methods = N_METHODS, .tdb = TDB_AT, .tdb_end = TDB_AT + TDB_BYTES, .code_end = CODE_END, .names = NAMES_AT, .names_end = NAMES_END,
     .cave = CAVE_AT, .ask_stub = ASK_STUB, .rooms = HOOK_ROOMS, .update = UPDATE_AT,
     .context = F_CONTEXT_AT, .addref = F_ADDREF_AT, .release = F_RELEASE_AT, .frame = F_FRAME_AT, .locals = F_LOCALS_AT, .frame_end = F_FRAME_END_AT,
     .app = G_APP_AT, .vm = G_VM_AT, .wrappers = G_WRAPPERS_AT, .n_wrappers = N_WRAPPERS,
#ifdef LOOK_ANYWAY /* make real-test: what is found in it has to be what is known */
     .moved_most = 0x2000},
#else
     .ask = ASK_AT, .ask_fn = ASK_FN, .tv = TV_QUESTIONS, .renderer = RENDERER_AT,
     .projection = F_PROJECTION_AT, .mirror = F_MIRROR_AT, .gui_draw = F_GUI_DRAW_AT, .gui_matrix = F_GUI_MATRIX_AT, .scene = F_SCENE_AT,
     .give_back = F_GIVE_BACK_AT, .vertices_kind = VERTICES_KIND, .indices_kind = INDICES_KIND,
     .sharpen = F_SHARPEN_AT, .numbers = F_NUMBERS_AT, .run = F_RUN_AT, .dispatch = F_DISPATCH_AT, .dispatch_from = DISPATCH_FROM_AT, .registers = F_REGISTERS_AT, .guard = GUARD_AT, .pad = PAD_IMPORTS,
     .input = F_INPUT_AT, .dark = F_DARK_AT, .fire = F_FIRE_AT, .muzzle = F_MUZZLE_AT, .fire_from = FIRE_FROM, .fire_room = 1},
#endif
    /* Version 01.000.003. What the scripts need of the engine was contributed to RE2R-PS5-COOP, in its issue 1, and works there. The
     * rest is looked for each time: the engine is the same, somewhere else. */
    {.types = 80240, .methods = 536633, .moved = 0x648d0, .moved_most = 0x65710, .tdb = 0x6fdf170, .tdb_end = 0x8cc5ad8, .code_end = 0x5a7d000, .names = 0x5a80000, .names_end = 0x6704000,
     .cave = 0x5a7d780, .ask_stub = 0x5a7d880, .rooms = {{0x5a7d8c0, 0x5a80000}}, .update = 0xcef210,
     .context = 0x1f3af40, .addref = 0x1f38910, .release = 0x1f38d60, .frame = 0x1f514d0, .locals = 0x1f52060, .frame_end = 0x1f51530,
     .app = 0x8d639f0, .vm = 0x8d63a00, .wrappers = 0x6848010, .n_wrappers = 5525},
};
enum { N_BUILDS = sizeof BUILDS / sizeof *BUILDS };
#endif
