// SPDX-License-Identifier: GPL-3.0-or-later
/* Memory block shared by the loader and the module that runs inside the game. */
#ifndef SHARED_H
#define SHARED_H
#include <stdint.h>

enum {
    B_STACK_END = 0x50000,
    B_IMAGE = 0x60000,
    B_LOG = 0xA0000,
    B_LOG_SIZE = 0x10000,
    B_USED = 0xB0000, /* touched and verified by the loader */
    B_SIZE = 0x200000,
};
#define B_MAGIC 0x3356523245520001ull

/* Handshake, in order. */
enum { S_NEW, S_WANT_VR_SYMBOLS, S_VR_SYMBOLS_READY, S_DONE };
/* How it is going, and what ended the run. */
enum { R_NONE, R_SHOWN, R_THREAD, R_LIBRARIES, R_NOT_VR_APP, R_NO_HEADSET, R_MEMORY, R_TRACKER, R_REPROJECTION, R_OUTPUT_REFUSED, R_OUTPUT, R_PICTURE };

typedef struct { uint64_t size, align; } SizeAlign;

/* Functions of the game's process: return type, library, name, arguments. */
#define SYSTEM_FUNCS(X)                                                                                         \
    X(int, KERNEL, sceKernelUsleep, (unsigned us))                                                              \
    X(uint64_t, KERNEL, sceKernelGetProcessTime, (void))                                                        \
    X(int, KERNEL, sceKernelAvailableDirectMemorySize, (int64_t from, int64_t to, uint64_t align, int64_t *at, uint64_t *size)) \
    X(int, KERNEL, sceKernelAllocateDirectMemory, (int64_t from, int64_t to, uint64_t size, uint64_t align, int type, int64_t *at)) \
    X(int, KERNEL, sceKernelMapDirectMemory, (void **va, uint64_t size, int prot, int flags, int64_t at, uint64_t align)) \
    X(int, KERNEL, sceKernelReleaseDirectMemory, (int64_t at, uint64_t size))                                   \
    X(int, KERNEL, sceKernelMunmap, (void *va, uint64_t size))                                                  \
    X(int, KERNEL, scePthreadAttrInit, (void **attr))                                                           \
    X(int, KERNEL, scePthreadAttrSetstacksize, (void **attr, uint64_t size))                                    \
    X(int, KERNEL, scePthreadAttrDestroy, (void **attr))                                                        \
    X(int, KERNEL, scePthreadCreate, (void **thread, void **attr, void *(*run)(void *), void *arg, const char *name)) \
    X(int, SYSMODULE, sceSysmoduleLoadModule, (unsigned id))                                                    \
    X(int, USER, sceUserServiceGetInitialUser, (int *user))                                                     \
    X(int, VIDEO, sceVideoOutOpen, (int user, int bus, int index, const void *param))                           \
    X(int, VIDEO, sceVideoOutClose, (int handle))                                                               \
    X(void, VIDEO, sceVideoOutSetBufferAttribute2, (void *attr, uint64_t format, uint32_t tiling, uint32_t w, uint32_t h, uint64_t option, uint32_t dcc, uint64_t clear)) \
    X(int, VIDEO, sceVideoOutRegisterBuffers2, (int handle, int set, int start, void *buffers, int n, void *attr, int category, void *option)) \
    X(int, VIDEO, sceVideoOutUnregisterBuffers, (int handle, int set))                                          \
    X(int, VIDEO, sceVideoOutSubmitFlip, (int handle, int index, int mode, int64_t arg))                        \
    X(int, VIDEO, sceVideoOutConfigureOutput, (int handle, uint64_t mode, const void *option, const void *r0, uint64_t r1)) \
    X(int, VIDEO, sceVideoOutGetVblankStatus, (int handle, void *status))

/* The module does without these if they are not there. */
#define EXTRA_FUNCS(X)                                                                                          \
    X(int, PAD, scePadGetHandle, (int user, int type, int index))                                               \
    X(int, PAD, scePadReadState, (int handle, void *data))                                                      \
    X(int, KERNEL, sceKernelQueryMemoryProtection, (void *at, void **from, void **to, int *prot))

/* The same for the two headset libraries, which the module loads first. */
#define VR_FUNCS(X)                                                                                             \
    X(int, HMD2, sceHmd2Initialize, (const void *param))                                                        \
    X(int, HMD2, sceHmd2Terminate, (void))                                                                      \
    X(int, HMD2, sceHmd2Open, (int user, int type, int index, const void *param))                               \
    X(int, HMD2, sceHmd2Close, (int handle))                                                                    \
    X(int, HMD2, sceHmd2GetDeviceInformation, (void *info))                                                     \
    X(int, HMD2, sceHmd2GetFieldOfViewWithoutHandle, (void *fov))                                               \
    X(SizeAlign, HMD2, sceHmd2ReprojectionQueryBufferSizeAlign, (void))                                         \
    X(SizeAlign, HMD2, sceHmd2ReprojectionQueryDisplayBufferSizeAlign, (void))                                  \
    X(int, HMD2, sceHmd2ReprojectionInitialize, (const void *param, const void *reserved))                      \
    X(int, HMD2, sceHmd2ReprojectionEnableVrMode, (uint64_t mode))                                              \
    X(int, HMD2, sceHmd2ReprojectionDisableVrMode, (void))                                                      \
    X(int, HMD2, sceHmd2ReprojectionBeginFrame, (uint64_t frame))                                               \
    X(int, HMD2, sceHmd2ReprojectionGetPredictedDisplayTime, (uint64_t frame, uint64_t *time))                  \
    X(int, HMD2, sceHmd2ReprojectionSetParam, (uint32_t buffer, uint64_t frame, const void *param, const void *trace)) \
    X(int, HMD2, sceHmd2ReprojectionSetRenderConfig, (uint64_t half_rate, uint64_t r0, uint64_t r1))            \
    X(int, HMD2, sceHmd2ReprojectionTerminate, (void))                                                          \
    X(int, TRACKER, sceVrTracker2QueryMemory, (const void *param, void *out))                                   \
    X(int, TRACKER, sceVrTracker2Initialize, (const void *param))                                               \
    X(int, TRACKER, sceVrTracker2Finalize, (void))                                                              \
    X(int, TRACKER, sceVrTracker2RegisterDevice, (int type, int handle))                                        \
    X(int, TRACKER, sceVrTracker2UnregisterDevice, (int handle))                                                \
    X(int, TRACKER, sceVrTracker2GetResult, (const void *param, void *result))

enum { LIB_KERNEL, LIB_SYSMODULE, LIB_USER, LIB_PAD, LIB_VIDEO, LIB_HMD2, LIB_TRACKER };
typedef struct {
#define X(ret, lib, name, args) ret(*name) args;
    SYSTEM_FUNCS(X)
    EXTRA_FUNCS(X)
    VR_FUNCS(X)
#undef X
} Funcs;
#define X(ret, lib, name, args) +1
enum { N_SYSTEM = 0 SYSTEM_FUNCS(X), N_EXTRA = 0 EXTRA_FUNCS(X), N_VR = 0 VR_FUNCS(X), FIRST_VR = N_SYSTEM + N_EXTRA };
#undef X
_Static_assert(sizeof(Funcs) == 8 * (FIRST_VR + N_VR), "Funcs");

typedef struct {
    uint64_t magic, entry, stack_top; /* read by the bridge: keep in place */
    volatile uint32_t state, result, code, log_len, game_frames, vr_frames;
    volatile uint32_t alive; /* moves while the module's thread does */
    volatile uint32_t stop;
    uint64_t exe, output;    /* the executable's base and its TV output object, checked by the loader */
    Funcs f;
} Block;
#endif
