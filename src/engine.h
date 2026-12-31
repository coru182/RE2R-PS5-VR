// SPDX-License-Identifier: GPL-3.0-or-later
/* What the functions of the engine that the mod needs are like, to find them in other builds of the game: src/look.h.
 * Made by tests/engine.py, from the build with 80165 types. For each one: how many bytes there are before each of the addresses in it, and
 * a number for every 256 bytes without those. */
enum { LIKE_BYTES = 256 };
enum { P_RENDERER, P_ANSWER_HDR, P_ANSWER_120, P_NEW_HDR, P_PRESENT, P_WAIT, P_PROJECTION, P_GUI_DRAW, P_GUI_MATRIX, P_SCENE, P_MIRROR, P_GIVE_BACK, P_VERTICES, P_INDICES, N_PIECES };
static const uint16_t SKIP_RENDERER[] = {
    27, 3, 178, 11, 11, 9, 9, 14, 4, 43, 9, 19, 18, 32, 62, 13, 54, 48, 80, 38, 3, 3, 4, 18, 17, 14, 10, 3, 7, 20, 7, 3, 5, 17, 4, 3, 3, 7, 9, 9, 3,
    167,
};
static const uint32_t LIKE_RENDERER[] = {
    0x1deacf2d, 0xbdb1a977, 0x40f1b075, 0x158738cd, 0xb386ee11,
};
static const uint16_t SKIP_ANSWER_HDR[] = {
    12, 19, 28,
};
static const uint32_t LIKE_ANSWER_HDR[] = {
    0x8d4e5fc6,
};
static const uint16_t SKIP_ANSWER_120[] = {
    24,
};
static const uint32_t LIKE_ANSWER_120[] = {
    0xfd4589c2,
};
static const uint16_t SKIP_NEW_HDR[] = {
    18, 34, 13, 101, 15, 66,
};
static const uint32_t LIKE_NEW_HDR[] = {
    0x0931ac08, 0x20eec9d8,
};
static const uint16_t SKIP_PRESENT[] = {
    71, 31, 34, 22, 52, 28, 61, 23, 41, 84, 27, 23, 43, 28, 72, 78,
};
static const uint32_t LIKE_PRESENT[] = {
    0x744e231f, 0x060501af, 0xdf6f2bae, 0x85f4f097,
};
static const uint16_t SKIP_WAIT[] = {
    21, 13, 45, 33, 15, 71, 1, 100, 154, 37, 65, 48, 33, 8, 1, 86, 22, 84, 9, 8, 65,
};
static const uint32_t LIKE_WAIT[] = {
    0x3f1ed12f, 0x1171f69b, 0x69a2984a, 0xe6ba8836, 0xd5b8ed4b,
};
static const uint16_t SKIP_PROJECTION[] = {
    82, 1, 4, 21, 75, 11, 9, 102, 25,
};
static const uint32_t LIKE_PROJECTION[] = {
    0xa8061c92, 0x08c3afab,
};
static const uint16_t SKIP_GUI_DRAW[] = {
    23, 48, 120, 67, 71, 58, 25, 127, 17, 107, 194, 86, 11, 91, 432, 15, 136, 92, 15, 8, 144, 4, 16, 5, 154, 4, 28,
};
static const uint32_t LIKE_GUI_DRAW[] = {
    0x2b57afd3, 0x751c726a, 0xd5da4075, 0x2fd9c07f, 0x93095aa5, 0xc8bb1b17, 0x9d52e9be, 0x8b6d099c, 0x2394cf69,
};
static const uint16_t SKIP_GUI_MATRIX[] = {
    17, 52, 5, 3, 3, 56, 17, 50, 52, 17, 4, 8, 19, 234,
};
static const uint32_t LIKE_GUI_MATRIX[] = {
    0x37060d9c, 0xaecbdb25, 0xd0f18cf4,
};
static const uint16_t SKIP_SCENE[] = {
    23, 24, 167, 171, 37, 151, 78, 90, 51, 50, 66, 104, 78, 270, 35, 8, 165, 13, 16, 10, 4, 184, 85, 211, 207, 242, 205, 72, 174, 268, 426, 205, 129,
    431, 205, 129, 220, 26, 74, 29, 40, 29, 27, 29, 10, 27, 23, 4, 28, 118, 54, 4, 82, 18, 129, 64, 254, 124, 10, 8, 154, 103, 72, 209, 274, 157, 93,
    262, 462, 205, 129, 427, 205, 129, 206, 3, 4, 95, 108, 217, 274, 157, 93, 262, 462, 205, 129, 427, 205, 129, 658, 61, 667, 61, 63, 154,
};
static const uint32_t LIKE_SCENE[] = {
    0xad1fb146, 0x28cbb550, 0xb4ffbd8f, 0xca6ff0c0, 0x38e6f138, 0x603ff132, 0xd11ee7c9, 0xb512a1df, 0x9709556f, 0xd5dba6a6, 0xd76f0259, 0xdb68fa16,
    0xf6d4a10c, 0xfbd25048, 0xfea63ace, 0x76fd9c82, 0x44e33199, 0x87b261c9, 0x7a5b1223, 0x2ece3461, 0xddb90823, 0x76837566, 0x3a3634d2, 0xd00dd38b,
    0xef34e379, 0xbbbf670d, 0x85a1a068, 0xd4a9ce2b, 0xc4db69c0, 0x716148d3, 0xd255f865, 0xc274baa8, 0x2bc22145, 0x361b60fd, 0xe9a0ddc4, 0xa1a05a93,
    0xed3a9dcc, 0xa225d24b, 0xded26191, 0x3cc7ea3e, 0x5c92013d, 0x462d2485, 0x125d1824, 0xef26d3a6, 0x87c5516f, 0xb4cba675, 0x60aea8c6, 0xb3afe694,
    0x091796f8, 0x0f8627bd, 0x313e8eb8, 0xa80d1dd7, 0x95d01fc0, 0x7a431c05, 0x3e9f2c04, 0xa81385b4,
};
static const uint16_t SKIP_MIRROR[] = {
    19, 35, 3, 81, 32, 168, 28, 144, 41, 138, 198, 37, 52, 42, 4, 164, 41, 94, 228, 37, 398, 91, 5, 4, 36, 58, 104,
};
static const uint32_t LIKE_MIRROR[] = {
    0x8fb3b1a9, 0x675e7acf, 0x61720609, 0x14275be0, 0x4b4e495a, 0x499f56b8, 0x40b5ea22, 0x85e9a2d5, 0xeb7399b2, 0x5c66ad53,
};
static const uint16_t SKIP_GIVE_BACK[] = {
    32, 19, 195, 18, 67, 19,
};
static const uint32_t LIKE_GIVE_BACK[] = {
    0x8ffde59f, 0x924f634b,
};
static const uint16_t SKIP_VERTICES[] = {
    20, 30, 11, 21, 11, 324, 24, 430, 8, 11, 44, 46, 29,
};
static const uint32_t LIKE_VERTICES[] = {
    0x59045481, 0x53d09847, 0xf5ad8f79, 0xd61ba555, 0x88437cd8,
};
static const uint16_t SKIP_INDICES[] = {
    20, 29, 11, 21, 11, 311, 21, 423, 8, 11, 40, 46, 29,
};
static const uint32_t LIKE_INDICES[] = {
    0x1e6129a6, 0x63c95bce, 0xe920bded, 0xaf8136d5, 0x6f3292b7,
};
static const Piece PIECES[N_PIECES] = { /* what it is, where it is there, how long, whether the mod cannot do without it */
    [P_RENDERER] = {"the renderer's start", 0x2b6d140, 1188, 1, 42, SKIP_RENDERER, LIKE_RENDERER},
    [P_ANSWER_HDR] = {"whether the TV has HDR", 0x2b6c3d0, 73, 0, 3, SKIP_ANSWER_HDR, LIKE_ANSWER_HDR},
    [P_ANSWER_120] = {"whether the TV takes 120 Hz", 0x2b6c430, 36, 0, 1, SKIP_ANSWER_120, LIKE_ANSWER_120},
    [P_NEW_HDR] = {"HDR, asked again", 0x2b6fb40, 273, 0, 6, SKIP_NEW_HDR, LIKE_NEW_HDR},
    [P_PRESENT] = {"a picture for the TV", 0x2b6f830, 782, 0, 16, SKIP_PRESENT, LIKE_PRESENT},
    [P_WAIT] = {"the end of a frame", 0x1e96d30, 1113, 1, 21, SKIP_WAIT, LIKE_WAIT},
    [P_PROJECTION] = {"the projection of a camera", 0x1ea19f0, 482, 1, 9, SKIP_PROJECTION, LIKE_PROJECTION},
    [P_GUI_DRAW] = {"the drawing of an interface", 0x22d8800, 2208, 1, 27, SKIP_GUI_DRAW, LIKE_GUI_DRAW},
    [P_GUI_MATRIX] = {"the place of an interface", 0x22d90a0, 595, 1, 14, SKIP_GUI_MATRIX, LIKE_GUI_MATRIX},
    [P_SCENE] = {"the matrices of a scene", 0x29516e0, 14122, 1, 96, SKIP_SCENE, LIKE_SCENE},
    [P_MIRROR] = {"the camera of a mirror", 0x28f15a0, 2392, 0, 27, SKIP_MIRROR, LIKE_MIRROR},
    [P_GIVE_BACK] = {"video memory that comes back", 0x2b87140, 374, 0, 6, SKIP_GIVE_BACK, LIKE_GIVE_BACK},
    [P_VERTICES] = {"the vertices of a model", 0x2b645e0, 1085, 0, 13, SKIP_VERTICES, LIKE_VERTICES},
    [P_INDICES] = {"the triangles of a model", 0x2b64110, 1057, 0, 13, SKIP_INDICES, LIKE_INDICES},
};
/* What they give: a place in one of them, */
static const struct { uint32_t to, piece, from; } PLACES[] = {
    {offsetof(Where, ask), P_RENDERER, 402},
    {offsetof(Where, tv[0]), P_RENDERER, 535},
    {offsetof(Where, tv[3]), P_RENDERER, 584},
    {offsetof(Where, tv[1]), P_ANSWER_HDR, 42},
    {offsetof(Where, tv[4]), P_ANSWER_120, 28},
    {offsetof(Where, tv[2]), P_NEW_HDR, 86},
    {offsetof(Where, tv[5]), P_PRESENT, 592},
    {offsetof(Where, projection), P_PROJECTION, 0},
    {offsetof(Where, gui_draw), P_GUI_DRAW, 0},
    {offsetof(Where, gui_matrix), P_GUI_MATRIX, 0},
    {offsetof(Where, scene), P_SCENE, 0},
    {offsetof(Where, mirror), P_MIRROR, 0},
    {offsetof(Where, give_back), P_GIVE_BACK, 0},
};
/* or an address that is in it, in the four bytes at `from`, counted from `after` bytes later. */
static const struct { uint32_t to, piece, from, after; } ADDRESSES[] = {
    {offsetof(Where, ask_fn), P_RENDERER, 403, 4},
    {offsetof(Where, app), P_RENDERER, 772, 4},
    {offsetof(Where, guard), P_RENDERER, 27, 4},
    {offsetof(Where, guard), P_ANSWER_HDR, 12, 4},
    {offsetof(Where, guard), P_NEW_HDR, 18, 4},
    {offsetof(Where, gui_matrix), P_GUI_DRAW, 897, 4},
    {offsetof(Where, guard), P_GUI_DRAW, 23, 4},
    {offsetof(Where, guard), P_GUI_MATRIX, 17, 4},
    {offsetof(Where, projection), P_SCENE, 438, 4},
    {offsetof(Where, mirror), P_SCENE, 593, 4},
    {offsetof(Where, renderer), P_SCENE, 5333, 4},
    {offsetof(Where, guard), P_SCENE, 23, 4},
    {offsetof(Where, guard), P_MIRROR, 19, 4},
    {offsetof(Where, guard), P_VERTICES, 20, 4},
    {offsetof(Where, vertices_kind), P_VERTICES, 974, 4},
    {offsetof(Where, guard), P_INDICES, 20, 4},
    {offsetof(Where, indices_kind), P_INDICES, 946, 4},
};
