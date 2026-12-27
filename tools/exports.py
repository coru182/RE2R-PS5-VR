#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Names the PS VR2 exports in a re2vrprobe report.

usage: exports.py vr_PPSAxxxxx.txt"""
import base64, hashlib, re, sys

SALT = bytes.fromhex("518D64A635DED8C1E6B039B1C3E55230")
NAMES = {
    "libSceHmd2": """sceHmd2Initialize sceHmd2Terminate sceHmd2Open sceHmd2Close sceHmd2GetDeviceInformation
        sceHmd2SetVibration sceHmd2GetFieldOfViewWithoutHandle sceHmd2ReprojectionQueryBufferSizeAlign
        sceHmd2ReprojectionQueryDisplayBufferSizeAlign sceHmd2ReprojectionInitialize sceHmd2ReprojectionTerminate
        sceHmd2ReprojectionEnableVrMode sceHmd2ReprojectionDisableVrMode sceHmd2ReprojectionBeginFrame
        sceHmd2ReprojectionGetPredictedDisplayTime sceHmd2ReprojectionSetParam sceHmd2ReprojectionSetRenderConfig
        sceHmd2ReprojectionEnableMirroring sceHmd2ReprojectionDisableMirroring sceHmd2GazeGetResult""",
    "libSceVrTracker2": """sceVrTracker2QueryMemory sceVrTracker2Initialize sceVrTracker2Finalize
        sceVrTracker2RegisterDevice sceVrTracker2UnregisterDevice sceVrTracker2GetResult""",
}


def nid(name):
    digest = hashlib.sha1(name.encode() + SALT).digest()[:8][::-1]
    return base64.b64encode(digest, b"+-").decode()[:11]


def read(path):
    libs, now = {}, None
    for line in open(path, encoding="utf-8", errors="replace"):
        if m := re.match(r"\s+[0-9a-f]+ base (0x[0-9a-f]+) .*  (\S+)$", line):
            now = libs.setdefault(m[2].split(".")[0], {})
        elif (m := re.match(r"    (\S{11}) \+(0x[0-9a-f]+) \d+$", line)) and now is not None:
            now[m[1]] = int(m[2], 16)
    return libs


def main():
    libs, missing = read(sys.argv[1]), 0
    for lib, names in NAMES.items():
        table = libs.get(lib)
        print(f"{lib}: " + ("not loaded" if table is None else f"{len(table)} exports"))
        for name in names.split() if table is not None else ():
            at = table.get(nid(name))
            missing += at is None
            print(f"  {name:52} {'MISSING' if at is None else hex(at)}")
    return missing > 0


if __name__ == "__main__":
    sys.exit(main())
