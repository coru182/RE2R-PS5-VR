// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef HOOKENG_H
#define HOOKENG_H
#include "recore.h"
#include "shared.h"
void hooks_init(Arena *a, ReBackend *b, const Tdb *t);
void hooks_core(ReCore *c);
HookSlot *hooks_own(uint64_t fn, void *entry);         /* fn: from the executable's base. NULL = no room */
void hooks_commit(void);                         /* publishes hooks requested since the last call */
bool entries_install(void (*on_frame_end)(void));   /* attaches to the frame stages */
void entries_remove(void);
/* Only one game thread may use Lua at a time. Returns false if it was busy for too long. */
bool lua_enter(void);
void lua_leave(void);
#endif
