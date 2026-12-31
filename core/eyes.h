// SPDX-License-Identifier: GPL-3.0-or-later
/* What the picture of each eye needs and a script cannot do by itself: core/scene.lua decides, this does it. */
#ifndef EYES_H
#define EYES_H
#include "lua.h"
#include "shared.h"
void eyes_open(Arena *a, lua_State *L); /* adds the table "vr" to the scripts */
void eyes_done(void);                   /* the frame is built: everything is the game's again */
void bones_open(lua_State *L);          /* and sums for the arms (core/bones.c) */
void glass_open(lua_State *L, uint64_t code); /* and the glass of a gun's sight (core/glass.c). code: where the game's is */
#endif
