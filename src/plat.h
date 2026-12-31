// SPDX-License-Identifier: GPL-3.0-or-later
/* What the loader needs from the console. tests/sim.c provides the same on a PC. */
#ifndef PLAT_H
#define PLAT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

void say(const char *f, ...) __attribute__((format(printf, 1, 2)));
bool fit_to_share(const char *line);                               /* a line of the system's log: whether it can go into the report */
void plat_print(const char *line);                                 /* to whoever started this, if they still listen */
int plat_find(const char *title);                                  /* pid of the running title, 0 if none */
uint64_t plat_base(int pid);                                       /* where its executable is, 0 if not known */
bool plat_read(int pid, uint64_t at, void *to, size_t n);          /* data only: not for code */
bool plat_peek(int pid, uint64_t at, void *to, size_t n);          /* by physical page: a few bytes of code */
bool plat_write(int pid, uint64_t at, const void *from, size_t n); /* any length */
bool plat_exec(int pid, uint64_t at, size_t n);                    /* makes memory executable */
uint64_t plat_sym(int pid, const char *lib, const char *name);
/* Sets the PS VR2 bit in the kernel's record of the title. 1 = set, 0 = it was there, -1 = not done */
int plat_mark_vr2(int pid);
/* Adds to the report what the system has logged about the headset and the output since the last call, if it is fit to share. */
void plat_system_log(void);
void plat_sleep(unsigned ms);
void plat_notify(const char *text);
uint32_t plat_firmware(void);
const char *plat_dir(void);
#endif
