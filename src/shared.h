// SPDX-License-Identifier: GPL-3.0-or-later
/* Memory shared by the loader and the two parts that run inside the game: the headset's module (vr.c)
 * and the script core (core/). The game gives it in one piece:
 *   0         Arena: the script core's side
 *   A_CORE    the core. A_HOOKS, A_LOG and A_SCRIPT are its tables
 *   A_VR      Block: the headset's side, with its own code and log
 *   A_HEAP    the scripts' memory, to the end */
#ifndef SHARED_H
#define SHARED_H
#include <stddef.h>
#include <stdint.h>
#include "builds.h"

enum {
    A_STACK_END = 0x50000,
    A_CORE = 0x60000,
    A_HOOKS = 0x170000,
    A_LOG = 0x180000,
    A_LOG_SIZE = 0x40000,
    A_SCRIPT = 0x1C0000,
    A_SCRIPT_SIZE = 0x80000, /* the Makefile checks it */
    A_VR = 0x240000,
    A_HEAP = 0x2A0000, /* touched and verified by the loader up to here */
    B_IMAGE = 0x10000, /* from A_VR */
    B_LOG = 0x50000,
    B_LOG_SIZE = 0x10000,
    B_SIZE = 0x60000,
};
_Static_assert(A_SCRIPT + A_SCRIPT_SIZE == A_VR && A_VR + B_SIZE == A_HEAP, "layout");
#define A_MAGIC 0x3356523245520002ull
#define B_MAGIC 0x3356523245520001ull
#define TDB_HEAP (13u << 20) /* what the type database needs to be open: 10 MB, measured, and some more */

/* A function of the game that has been taken over. The loader writes the jump: r11 = the slot. */
enum { MAX_HOOKS = 512, HOOK_IDS = 8, H_FREE = 0, H_ASKED, H_ACTIVE, H_REJECTED, H_NEW };
typedef struct {
    uint64_t entry, tramp;                               /* used by the jump: keep in place */
    uint64_t fn, calls;
    volatile uint32_t state;
    uint32_t shared, n, ids[HOOK_IDS], method[HOOK_IDS]; /* shared: how many methods use the same code. n = 0: not from a script */
    uint8_t pad[20];
} HookSlot;
_Static_assert(sizeof(HookSlot) == 128, "HookSlot");

enum { C_NEW, C_LUA, C_LOAD, C_RUN, C_FAIL, C_PAUSE };
typedef struct {
    uint64_t magic, entry, stack_top; /* read by the bridge: keep in place */
    uint64_t vr_entry;                /* the headset's module, called first */
    uint64_t size, base, tsc_hz, f_sigaction, f_usleep;
    uint32_t script_len;
    volatile uint32_t state, frames, errors, log_len, types, calls, exceptions, hooks, missed, stop, stopped, entries;
    volatile uint32_t last_call, last_hook, last_event;    /* what was running, in case the game crashes */
    volatile uint32_t fault, fault_ack;
    uint64_t fault_ctx[48], fault_stack[48], fault_addr;
    volatile uint64_t heap_used, heap_peak;
    volatile uint64_t cyc_sum, cyc_max, cyc_n;             /* what the scripts take per frame */
    volatile uint64_t frame_cyc;
    Where its;                                             /* in the build that is running */
} Arena;

/* ---- between the script core and the headset's module */
enum { SHOW_SCREEN, SHOW_INSIDE, SHOW_NOTHING };
/* How one of the game's pictures was drawn. */
typedef struct {
    volatile uint32_t frame; /* its number: cleared before the rest changes, written last */
    uint32_t show;
    float pos[3], turn[4];   /* the head in the room */
    float edges[2][4];       /* the left half is the left eye's: tangents of its left, right, top and bottom edges */
    uint64_t built;          /* when, in microseconds */
} Shot;
enum { N_SHOTS = 16 };
enum { EYES_OFF, EYES_ON, EYES_NONE }; /* none: it cannot be known here */
enum { LEFT, RIGHT };
typedef struct { float pos[3], turn[4]; } Place; /* in the room: x right, y up, z backwards; the turn is x, y, z, w */
/* What the player is doing: the buttons of the Sense controllers depend on it. */
enum {
    DO_PLAY = 1,   /* it plays */
    DO_HANDS = 2,  /* the character's hands are the player's */
    DO_HOLD = 4,   /* the left one is on the gun, or so near that its grip is for that */
    DO_WALK = 8,   /* the left stick goes with the head */
    DO_GUN = 16,   /* there is a gun in the right one: its trigger aims too */
    DO_AIM = 32,   /* the way it holds the gun is aiming */
    DO_READY = 64, /* the character has the gun up: a shot leaves at once */
    DO_SHUT = 128, /* the gun is not loaded the way the player has it: its trigger does nothing */
    DO_SNAP = 256, /* the scripts turn the player: the right stick is theirs, to the sides */
    DO_LOAD = 512, /* the gun is loaded only by hand: the button for that is of the scripts */
    DO_HOLSTER = 1024, /* the right hand is where a gun is put away: its grip is for that */
};
typedef struct {
    /* from the headset */
    volatile uint32_t lock;   /* odd while the poses change */
    float pos[3], turn[4];    /* where the head is going to be when the next picture is seen */
    Place hand[2];            /* and each Sense controller, */
    uint32_t seen;            /* if the headset sees it: a bit for each */
    volatile uint32_t poses;  /* how many there have been */
    volatile uint32_t on;     /* its output works and fov and gap are valid */
    volatile uint32_t inside; /* the player asks to be inside the game */
    volatile uint32_t centre; /* moves every time the player asks for the view to be centred */
    volatile uint32_t change; /* and for the next way of drawing */
    volatile uint32_t taps;   /* both sticks pressed and let go: moves each time, once the scripts listen */
    volatile uint32_t lamp;   /* the same for the trigger of the left Sense controller, while the hands are the player's */
    volatile uint32_t pad[2]; /* all the controllers as the system gives them: their buttons; the sticks, a byte for each way */
    volatile uint32_t hands;  /* which of the Sense controllers are connected: a bit for each */
    uint32_t spanish;         /* the language of the player, as far as the loader knows */
    uint64_t kept;            /* what the player chose in the menu another time, 0 if nothing: from the loader */
    float fov[4], gap;
    volatile uint32_t every;  /* microseconds between two of the pictures that it asks the game for */
    volatile uint32_t gpu;    /* microseconds that the GPU needs for one */
    volatile uint32_t eyes;   /* EYES_*: whether it says where the player looks */
    volatile uint64_t gaze;   /* and where: two floats, how far to the right and up of straight ahead of the head, as tangents */
    volatile uint64_t gazed;  /* when both eyes were last seen, in microseconds */
    /* from the scripts */
    volatile uint64_t follow; /* the last time they wanted to know that. The eyes are not looked at if nobody asks */
    volatile uint32_t slow;   /* the game cannot make one for each refresh: one for each two, at 120 Hz */
    volatile uint32_t listen; /* set in every frame: that tap is for them, to open their menu */
    volatile uint32_t recentre; /* moves every time the view has to be centred */
    volatile uint32_t doing;  /* DO_*, in every frame */
    volatile uint64_t did;    /* when that was, in microseconds */
    volatile float walk[2];   /* sine and cosine of how much the head is turned: for the left stick */
    volatile uint32_t shake[2]; /* each Sense controller: something that moves, milliseconds and strength. 8, 16 and 8 bits */
    Shot shot[N_SHOTS];
} Link;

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
    X(int, SYSMODULE, sceSysmoduleUnloadModule, (unsigned id))                                                  \
    X(int, VIDEO, sceVideoOutGetOutputStatus, (int handle, void *status))                                       \
    X(int, PAD, scePadGetHandle, (int user, int type, int index))                                               \
    X(int, PAD, scePadReadState, (int handle, void *data))                                                      \
    X(int, PAD, scePadGetControllerInformation, (int handle, void *info))                                       \
    X(int, PAD, scePadGetTriggerEffectState, (int handle, uint32_t state[2]))                                   \
    X(int, PAD, scePadOpen, (int user, int type, int index, const void *param))                                 \
    X(int, PAD, scePadVrControllerReadState, (int handle, void *data))                                          \
    X(int, PAD, scePadVrControllerSetVibrationMode, (int handle, int mode))                                     \
    X(int, PAD, scePadVrControllerSetVibration, (int handle, uint8_t strength))                                 \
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

/* And where the player looks, which it can go without. Their names and what they take: VIVR and botw-bettervr-ps5. */
#define GAZE_FUNCS(X)                                                                                           \
    X(int, HMD2, sceHmd2InternalGazeStart, (void))                                                              \
    X(int, HMD2, sceHmd2InternalGazeStop, (void))                                                               \
    X(int, HMD2, sceHmd2GazeGetResult, (const void *param, void *result))

enum { LIB_KERNEL, LIB_SYSMODULE, LIB_USER, LIB_PAD, LIB_VIDEO, LIB_HMD2, LIB_TRACKER };
typedef struct {
#define X(ret, lib, name, args) ret(*name) args;
    SYSTEM_FUNCS(X)
    EXTRA_FUNCS(X)
    VR_FUNCS(X)
    GAZE_FUNCS(X)
#undef X
} Funcs;
#define X(ret, lib, name, args) +1
enum { N_SYSTEM = 0 SYSTEM_FUNCS(X), N_EXTRA = 0 EXTRA_FUNCS(X), N_VR = 0 VR_FUNCS(X), N_GAZE = 0 GAZE_FUNCS(X), FIRST_VR = N_SYSTEM + N_EXTRA };
#undef X
_Static_assert(sizeof(Funcs) == 8 * (FIRST_VR + N_VR + N_GAZE), "Funcs");

typedef struct {
    uint64_t magic;
    volatile uint32_t state, result, code, log_len, game_frames, vr_frames;
    volatile uint32_t alive; /* moves while the module's thread does */
    volatile uint32_t stop;
    uint64_t app, output;    /* where the game keeps its application, and its TV output object, checked by the loader */
    /* Once there is a Sense controller, three functions of the module: from then on the game calls them instead of the system's
     * scePadReadState, scePadGetControllerInformation and scePadGetTriggerEffectState. The last one can be missing. */
    volatile uint64_t give[3];
    Link link;
    Funcs f;
} Block;
_Static_assert(sizeof(Block) <= B_IMAGE && sizeof(Arena) <= 0x10000, "headers");
#endif
