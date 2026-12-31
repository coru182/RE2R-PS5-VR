#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes src/engine.h: what the functions of the engine that the mod needs are like, to find them in other builds of the game.
It needs a copy of the code of the build with 80165 types (seg0.bin, see tests/real.h), and capstone. engine.py seg0.bin > src/engine.h

Nothing of the game goes into that file. For each function there are numbers: one that says something of every 256 bytes, without the
addresses that are in them, and where those addresses are."""
import re, sys
from capstone import Cs, CS_ARCH_X86, CS_MODE_64, CS_GRP_CALL, CS_GRP_JUMP
from capstone.x86 import X86_OP_IMM, X86_OP_MEM, X86_REG_RIP

CHUNK = 256
# name, start, end, whether the mod cannot do without it, and what it is. The ones up to PRESENT are needed before the game's renderer starts.
PIECES = [
    ("RENDERER", 0x2b6d140, 0x2b6d5f0, 1, "the renderer's start"),
    ("ANSWER_HDR", 0x2b6c3d0, 0x2b6c420, 0, "whether the TV has HDR"),
    ("ANSWER_120", 0x2b6c430, 0x2b6c460, 0, "whether the TV takes 120 Hz"),
    ("NEW_HDR", 0x2b6fb40, 0x2b6fc60, 0, "HDR, asked again"),
    ("PRESENT", 0x2b6f830, 0x2b6fb40, 0, "a picture for the TV"),
    ("WAIT", 0x1e96d30, 0x1e97190, 1, "the end of a frame"),
    ("PROJECTION", 0x1ea19f0, 0x1ea1be0, 1, "the projection of a camera"),
    ("GUI_DRAW", 0x22d8800, 0x22d90a0, 1, "the drawing of an interface"),
    ("GUI_MATRIX", 0x22d90a0, 0x22d9300, 1, "the place of an interface"),
    ("SCENE", 0x29516e0, 0x2954e10, 1, "the matrices of a scene"),
    ("MIRROR", 0x28f15a0, 0x28f1f00, 0, "the camera of a mirror"),
    ("GIVE_BACK", 0x2b87140, 0x2b872c0, 0, "video memory that comes back"),
    ("VERTICES", 0x2b645e0, 0x2b64a20, 0, "the vertices of a model"),
    ("INDICES", 0x2b64110, 0x2b64540, 0, "the triangles of a model"),
    ("SHARPEN", 0x295a990, 0x295c990, 0, "the picture made big again"),
    ("NUMBERS", 0x2bd7380, 0x2bd7490, 0, "numbers for a program"),
    ("RUN", 0x2bd7b90, 0x2bd7cc0, 0, "a program that runs"),
    ("LISTS", 0x2b748bf, 0x2b74a1f, 0, "what goes through the lists"),
    ("TABLES", 0x2b7cfa0, 0x2b7d0a0, 0, "what a program gets"),
]
# The fields of Where that come from them, and the name in src/game.h of each place in the build with 80165 types. An address that is in
# more than one piece has to be the same in all.
FIELDS = {
    "ask": "ASK_AT", "projection": "F_PROJECTION_AT", "mirror": "F_MIRROR_AT", "gui_draw": "F_GUI_DRAW_AT", "gui_matrix": "F_GUI_MATRIX_AT", "scene": "F_SCENE_AT", "give_back": "F_GIVE_BACK_AT",
    "ask_fn": "ASK_FN", "app": "G_APP_AT", "vm": "G_VM_AT", "renderer": "RENDERER_AT", "guard": "GUARD_AT", "vertices_kind": "VERTICES_KIND", "indices_kind": "INDICES_KIND",
    "sharpen": "F_SHARPEN_AT", "numbers": "F_NUMBERS_AT", "run": "F_RUN_AT", "dispatch": "F_DISPATCH_AT", "dispatch_from": "DISPATCH_FROM_AT", "registers": "F_REGISTERS_AT",
    "context": "F_CONTEXT_AT", "addref": "F_ADDREF_AT", "release": "F_RELEASE_AT", "frame": "F_FRAME_AT", "frame_end": "F_FRAME_END_AT", "locals": "F_LOCALS_AT",
}

def main():
    code = open(sys.argv[1], "rb").read()
    text = open(__file__.rsplit("/", 1)[0] + "/../src/game.h" if "/" in __file__ else "../src/game.h").read()
    named = {m[1]: int(m[2], 16) for m in re.finditer(r"#define (\w+) (0x[0-9a-f]+)u?l?l?", text)}
    known = {field: named[name] for field, name in FIELDS.items()}
    known.update(("tv[%d]" % i, int(x, 16)) for i, x in enumerate(re.findall(r"0x[0-9a-f]+", re.search(r"#define TV_QUESTIONS \{(.*?)\}", text)[1])))
    decoder = Cs(CS_ARCH_X86, CS_MODE_64)
    decoder.detail = True
    out, places, addresses = [], [], []
    for name, start, end, must, what in PIECES:
        while code[end - 1] == 0xCC and (end - 1 - start) % CHUNK > 15:  # tests/other.h needs room to choose in the last one
            end -= 1
        spots, at = {}, start
        for x in decoder.disasm(code[start:end], start):
            assert x.address == at
            at += x.size
            for o in x.operands:
                if o.type == X86_OP_MEM and o.mem.base == X86_REG_RIP:
                    spots[x.address + x.disp_offset - start] = (x.address + x.size + o.mem.disp, x.size - x.disp_offset)
                elif o.type == X86_OP_IMM and (x.group(CS_GRP_CALL) or x.group(CS_GRP_JUMP)) and not start <= o.imm < end:
                    assert x.imm_size == 4, "a short jump out of %s" % name
                    spots[x.address + x.imm_offset - start] = (o.imm, x.size - x.imm_offset)
        assert at == end, "%s: %x is not the end of an instruction" % (name, end)
        body = bytearray(code[start:end])
        for s in spots:
            body[s:s + 4] = bytes(4)
        like = []
        for i in range(0, len(body), CHUNK):
            h = 0x811c9dc5
            for b in body[i:i + CHUNK]:
                h = (h ^ b) * 0x1000193 & 0xffffffff
            like.append(h)
        order = sorted(spots)
        out.append((name, start, end - start, must, what, [s - p for s, p in zip(order, [0] + [s + 4 for s in order])], like))
        for field, to in known.items():
            if start <= to < end:
                places.append((field, name, to - start))
            uses = [s for s in order if spots[s][0] == to]
            if uses:
                addresses.append((field, name, uses[0], spots[uses[0]][1]))
    missing = {f for f in known if f not in {p[0] for p in places + addresses}} - {"context", "addref", "release", "frame", "frame_end", "locals", "vm"}
    assert not missing, "nothing says where these are: %s" % missing
    print("// SPDX-License-Identifier: GPL-3.0-or-later")
    print("/* What the functions of the engine that the mod needs are like, to find them in other builds of the game: src/look.h.")
    print(" * Made by tests/engine.py, from the build with 80165 types. For each one: how many bytes there are before each of the addresses in it, and")
    print(" * a number for every %d bytes without those. */" % CHUNK)
    print("enum { LIKE_BYTES = %d };" % CHUNK)
    def table(kind, name, values, form):
        print("static const %s %s[] = {" % (kind, name))
        line = "   "
        for v in values:
            t = " " + form % v + ","
            if len(line) + len(t) > 150:
                print(line)
                line = "   "
            line += t
        print(line + "\n};")
    line = "enum { " + ", ".join("P_" + n for n, *_ in PIECES) + ", N_PIECES };"
    print(line)
    for name, start, size, must, what, skip, like in out:
        table("uint16_t", "SKIP_" + name, skip or [0], "%d")
        table("uint32_t", "LIKE_" + name, like, "0x%08x")
    print("static const Piece PIECES[N_PIECES] = { /* what it is, where it is there, how long, whether the mod cannot do without it */")
    for name, start, size, must, what, skip, like in out:
        print('    [P_%s] = {"%s", 0x%x, %d, %d, %d, SKIP_%s, LIKE_%s},' % (name, what, start, size, must, len(skip), name, name))
    print("};\n/* What they give: a place in one of them, */")
    print("static const struct { uint32_t to, piece, from; } PLACES[] = {")
    for field, piece, at in places:
        print("    {offsetof(Where, %s), P_%s, %d}," % (field, piece, at))
    print("};\n/* or an address that is in it, in the four bytes at `from`, counted from `after` bytes later. */")
    print("static const struct { uint32_t to, piece, from, after; } ADDRESSES[] = {")
    for field, piece, s, after in addresses:
        print("    {offsetof(Where, %s), P_%s, %d, %d}," % (field, piece, s, after))
    print("};")

main()
