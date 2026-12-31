// SPDX-License-Identifier: GPL-3.0-or-later
/* Where things are in RE2 PPSA04288, the build with 80165 types, and what they are like. Offsets from the executable's base,
 * found by static analysis; docs/DESIGN.md says how each one is used. The mod goes by src/builds.h, which has the other builds too:
 * only that file and the tests use the names of places that are here. */
#ifndef GAME_H
#define GAME_H

#define TITLE "PPSA04288"
#define TDB_AT 0x6f75be0ull
#define N_TYPES 80165u
#define N_METHODS 536133u
#define SLOT_IN_TDB 0xE8        /* eight unused bytes */
#define SLOT_AT (TDB_AT + SLOT_IN_TDB)
#define CAVE_AT 0x5a18400ull    /* free space after the code */
#define CAVE_ROOM 0x100
#define UPDATE_AT 0x9cab80ull   /* InputSystem:update, once per frame */
#define UPDATE_ID 140325u
#define TDB_BYTES (0x8c557c8ull - TDB_AT) /* to the end of the data in the file */
#define CODE_END 0x5a18000ull             /* no function starts after this */
#define NAMES_AT 0x5a1c000ull             /* read-only data: names */
#define NAMES_END 0x6698000ull
/* More of that free space, for the functions the core takes over. ASK_STUB and CAVE_AT are in the middle. */
#define HOOK_ROOMS {{0x5a18500, 0x5a1c000}, {0x5a18060, 0x5a18380}}

/* The renderer's start asks how much direct memory is free and takes it all. */
#define ASK_AT 0x2b6d2d2ull   /* its call to sceKernelAvailableDirectMemorySize */
#define ASK_FN 0x5a15c00ull   /* that import */
#define ASK_STUB 0x5a18380ull /* free space after the code */

/* What the game asks the console about the TV: whether it shows HDR, which is so if the answer is 2, and whether it takes 120 Hz, which
 * is 1. Each comparison with the answer, by its last three bytes: the last one of them is that number. */
#define TV_QUESTIONS {0x2b6d357ull, 0x2b6c3faull, 0x2b6fb96ull, 0x2b6d388ull, 0x2b6c44cull, 0x2b6fa80ull}
#define TV_COMPARES {0x02f183, 0x02f183, 0x028c7d, 0x01f883, 0x01f883, 0x01f883}
enum { N_TV_QUESTIONS = 6, TV_NO_ANSWER = 0x7f }; /* and one that the console never gives */

/* The TV output: *(*(*(exe + RENDERER_AT) + 8) + 0x28) is an object with these fields. */
#define RENDERER_AT 0x8cf36e0ull
#define RENDERER_SHARP 0x214c         /* of the renderer, a byte: whether it makes the picture big again with the sharp program when the setting does not say */
enum {
    O_WIDTH = 0x008,
    O_HEIGHT = 0x00c,
    O_VIDEO = 0x010,  /* VideoOut handle */
    O_SENT = 0x178,   /* the last frame given to the GPU: written right before */
    O_TARGET = 0x218, /* its colour target: sixteen pairs of register and value */
    O_COLOR = 0x298,  /* three pictures; frame n goes to number n % 3 */
    O_META = 0x2b0,   /* the compression data of each */
    O_DONE = 0x320,   /* -> the last frame the GPU finished */
    O_NEXT = 0x344,   /* the frame being built */
    O_SYNC = 0x355,   /* set: each picture waits for the TV's refresh */
    O_TWO = 0x356,    /* set: only two pictures in use, number n % 2 */
    O_HDR = 0x5b4,
    O_BYTES = 0x5b8,
};
/* The engine's own functions and data, for its scripts (core/). */
#define F_CONTEXT_AT 0x1ed6670ull    /* the calling thread's context */
#define F_ADDREF_AT 0x1ed4040ull
#define F_RELEASE_AT 0x1ed4490ull
#define F_FRAME_AT 0x1eecc00ull      /* around every script step: begin, clean the locals, end */
#define F_LOCALS_AT 0x1eed790ull
#define F_FRAME_END_AT 0x1eecc60ull
#define G_APP_AT 0x8cf34a0ull        /* the application: its table of frame stages, and its clock */
enum { /* floats. What the game moves things by is counted in frames of BASE_FPS */
    APP_SPEED = 0x248,
    APP_DELTA = 0x24c,    /* what the last frame took, times the speed */
    APP_SECONDS = 0x254,  /* the same, in seconds */
    APP_BASE_FPS = 0x260,
    APP_MAX_FPS = 0x264,  /* no more frames than this */
};
#define G_VM_AT 0x8cf34b0ull
#define G_WRAPPERS_AT 0x67e0010ull   /* functions that know how to call each kind of method */
#define N_WRAPPERS 5510u

/* What the two eyes need (core/eyes.c). */
#define F_PROJECTION_AT 0x1ea19f0ull /* (matrix, via.Camera): called for each camera while a frame is built */
#define F_MIRROR_AT 0x28f15a0ull     /* (via.render.Mirror, via.Camera, view and projection): the camera on the other side */
#define F_GUI_DRAW_AT 0x22d8800ull   /* (via.gui.GUI, list): draws one interface, from several threads */
#define F_GUI_MATRIX_AT 0x22d90a0ull /* (matrix, via.gui.GUI): from its pixels to the world */
#define F_SCENE_AT 0x29516e0ull      /* (via.render.layer.Scene): the matrices of all that a camera draws in a frame */
enum {
    SCENE_CAMERA = 0x68,   /* of that layer */
    SCENE_MIRROR = 0x70,   /* the mirror it is seen in, if any */
    SCENE_NOW = 0x520,     /* its matrices: the ones of the frame before, until the function makes them again */
    SCENE_HALF = 0x16c1,   /* each frame draws one column of every two */
    SCENE_EDGES = 0x16f8,  /* of what is drawn, in pixels: left, top, right, bottom */
    INFO_VIEW = 0x40,      /* in a set of matrices. The first one is view times projection */
    INFO_PROJECTION = 0xc0,
};
#define SCENE_CENTRED {0xf20, 0x11a0, 0x1420} /* copies of its matrices, without the centre of the projection */
/* What is drawn at less than the full size is made big again by one of two programs of systems/shader/system.sdf. */
enum {
    SCENE_PROGRAMS = 0x1760, /* that file, once the scene has needed it */
    FILE_READY = 0x39,
    FILE_PROGRAMS = 0x58,    /* a std::map from the hash of each name: its end, which knows the first node */
    NODE_LESS = 0,
    NODE_FIRST = 8,
    NODE_MORE = 0x10,
    NODE_NONE = 0x19,
    NODE_NAME = 0x20,
    NODE_PROGRAM = 0x28,
};
#define PROGRAM_SHARP 0xe898c4c5u /* "CASScaling" */
#define PROGRAM_PLAIN 0x35f4fd55u /* "CopyImageWithDepth" */
/* The sharp one again, only on a part of the picture (core/gaze.c). The game writes down what the GPU has to do in lists, one for each thing
 * that it draws, and one of its threads goes through them later. */
#define F_SHARPEN_AT 0x295a990ull   /* (via.render.layer.Scene, list, two numbers): makes the picture of a camera big again. With the sharp one, the last two things in the list are its numbers and its program */
#define F_NUMBERS_AT 0x2bd7380ull   /* (list, a block of numbers for the programs, 0): gives where to write them, for what comes after in the list */
#define F_RUN_AT 0x2bd7b90ull       /* (list, columns, rows, 1, 0): the program again, on so many squares of the picture */
#define F_DISPATCH_AT 0x5960640ull  /* (the GPU's own orders, columns, rows, 1, how): sceAgcCbDispatch, from the thread that goes through the lists */
#define DISPATCH_FROM_AT 0x2b74a1aull /* where it returns to when it is for something of a list, which is in r13 then */
#define F_REGISTERS_AT 0x5960690ull /* (the GPU's own orders, the first register, values, how many): sceAgcCbSetShRegisterRangeDirect */
enum {
    SCENE_BIG = 0x1718,    /* of the picture once it is big, in pixels: left, top, right, bottom */
    SCENE_NUMBERS = 0x17b8, /* the block of numbers of the sharp program */
    LIST_THINGS = 0x58,    /* where each thing is, */
    LIST_COUNT = 0x64,     /* how many there are here, */
    LIST_PROGRAM = 0x88,
    LIST_PIECES = 0x40d0,  /* and where the pieces of LIST_PIECE things before these are: the last LIST_KEPT of them */
    LIST_N = 0x42d0,
    LIST_PIECE = 32,
    LIST_KEPT = 64,
    THING_WHAT = 0x10,     /* of each one: the block of numbers, or the program */
    THING_NUMBERS = 0x20,
    THING_COLUMNS = 0x24,  /* 21 bits. In the next four bytes, the rows */
    IS_NUMBERS = 0x40c,    /* the first four bytes: how long it is, in 16 bytes, and what it is */
    IS_RUN = 0x30a,
    SQUARE = 16,           /* pixels: what each step of the program does, across and down */
    ORDERS_FROM = 0,       /* the GPU's own orders: where they begin and end, and where the next one goes */
    ORDERS_TO = 8,
    ORDERS_NEXT = 0x10,
    START_REGISTER = 0x204, /* COMPUTE_START_X, Y and Z: the first square. With it, the rows and columns are where it ends */
};
#define F_HASH_AT 0x2015d20ull    /* (name, length, -1, length / 4, 0xcc9e2d51, 0x1b873593) */
/* Video memory: (heap, address) gives a block back. The heap knows its blocks by their addresses, in a table that is open to
 * all places from the hash of each; for one that is not there it crashes. */
#define F_GIVE_BACK_AT 0x2b87140ull
enum {
    HEAP_TABLE = 0x160,
    TABLE_KEYS = 0x1200018,
    TABLE_PLACES = 0x80000,
};
#define HASH_START 0x50c5d1fu
#define HASH_TIMES 0x1000193u
/* What the game takes from the controller, once per frame: app.ropeway.InputUnit.update (context, unit). */
#define F_INPUT_AT 0xad7280ull
enum {
    UNIT_PAD = 0x88,      /* its via.hid.GamePadDevice */
    UNIT_DEVICE = 0x38,   /* the same, as the type database counts it: "<Device>k__BackingField". In it, bits of buttons: */
    PAD_HELD = 0xd0,
    PAD_PRESSED = 0xd8,
    PAD_RELEASED = 0xdc,
    PAD_REPEATED = 0xe0,
    PAD_STICKS = 0x1a0,   /* both sticks, as they are and corrected, and both triggers: floats */
    PAD_END = 0x1e8,
};
/* Where the game keeps the addresses of three functions of libScePad: scePadReadState, scePadGetControllerInformation and
 * scePadGetTriggerEffectState. The one of the stack's guard is in the same table, and most functions use it. */
#define GUARD_AT 0x678ec60ull
#define PAD_IMPORTS {0x6790110ull, 0x6790118ull, 0x6790158ull}
enum { N_PAD = 3 };
/* Whether it is so dark where a character is that it wants its flashlight: SurvivorCondition.get_InLightArea (context, condition). */
#define F_DARK_AT 0x17e94f0ull
/* From where a gun shoots, and to where: Gun.getFireMatrix (result, context, gun, FireBulletParam's kind of shot), and what it and what
 * comes out in a stream go by: Gun.get_MuzzleJointWorldMatrix (result, context, gun). Both give a via.mat4: its axes, with the shot along
 * the third one, and its place. */
#define F_FIRE_AT 0x19a2e00ull
#define F_MUZZLE_AT 0x40f0b0ull
#define FIRE_FROM 0x19a292full /* where the first one returns to when it is for the bullet itself, in Gun.executeFire */
#define FIRE_ROOM 0x880           /* and how long that one is. Further on it asks again, for the flash */
enum {
    GUI_OBJECT = 0x10,    /* via.gui.GUI: its GameObject */
    GUI_TARGET = 0x40,    /* the texture it is drawn on, if any */
    GUI_OUTPUTS = 0x50,   /* bits of the outputs that draw it */
    GUI_VIEW = 0x78,
    VIEW_OVERLAY = 0x1c9, /* via.gui.View */
    VIEW_DEPTH_TEST = 0x1ca,
    VIEW_DETONEMAP = 0x1cf,
    VIEW_TYPE = 0x1d8,    /* 0 on the screen, 1 in the world */
    VIEW_SIZE = 0x1e0,    /* width and height in pixels */
};

/* Pairs of the colour target that describe the picture. */
enum { T_BASE = 0, T_INFO = 2, T_COMPRESSION = 4, T_META = 9, T_SIZE = 14, T_LAYOUT = 15 };
#define INFO_COMPRESSED (1u << 28)
#define META_BYTES 0x28000u /* compression data of one picture */
/* The model that something is drawn with, for core/glass.c: via.render.Mesh, its via.render.MeshResource, and the file that this one read, whose
 * offsets are addresses by then. What it draws is apart, in two buffers that are filled in place: the vertices, first where they are, three
 * floats each, and then the rest; and which ones each triangle has. */
enum {
    MESH_MODEL = 0x290,
    MODEL_VERTICES = 0x50,
    MODEL_INDICES = 0x58,
    MODEL_FILE = 0xf0,
    BUFFER_SIZE = 0x10,
    BUFFER_AT = 0x48,
    BUFFER_SEEN = 0x58,   /* the same address, as the graphics are told: 48 bits */
    FILE_VERSION = 4,     /* not the number that its name ends with. The game does not look at it */
    FILE_OPEN = 0x11,     /* a byte: its offsets are addresses */
    FILE_NAMED = 0x12,    /* 16 bits: how many names there are */
    FILE_MAIN = 0x18,     /* what is drawn, and not the shadows */
    FILE_END = 0x50,
    FILE_WHICH = 0x60,    /* which one of the names each material has, 16 bits each */
    FILE_NAMES = 0x78,    /* and where each name is */
    MAIN_WIDE = 6,        /* a byte: its triangles are in 32 bits. The first one says how many levels of detail there are, and the second one how many materials */
    MAIN_BOX = 0x18,      /* its least x, y and z, and its most */
    MAIN_LEVELS = 0x38,
};
#define FILE_MESH 0x4853454du     /* "MESH" */
#define VERTICES_KIND 0x66e96d0ull /* the tables of functions of both kinds of buffer */
#define INDICES_KIND 0x66e9658ull
#endif
