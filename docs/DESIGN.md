# Design

## Target

PS5 Pro, firmware 14.23, RE2 `PPSA04288`. RE2 is a native PS5 title, so the PS VR2 libraries can run in its process
without the PS4 compatibility layer AstroBotVR2 needs.

## What other projects established (firmware 13.60 and earlier)

- The headset is driven through `libSceHmd2` (output, reprojection) and `libSceVrTracker2` (poses), loaded into the
  game's process. The picture goes to VideoOut bus 32 as a pair of eye images.
- `sceHmd2Initialize` refuses a process whose app attribute3 lacks bit `0x400`. VIVR sets it in the system's app
  database, with a backup.
- For a title launched as a flat game, VIVR also patches the video output service (`SceSysAvControl`) in memory. The
  addresses are per firmware.
- Published tables stop at 13.60. None of the three projects has a 14.23 profile.

## Open questions, in order

1. **Exports on 14.23.** The probe takes them from the kernel's copy of the module's symbol table, so no decrypted
   library is needed. Internal, non-exported functions are not covered.
2. **The output gate.** Does 14.23 refuse a flat title as 13.60 does, and can the game be classified as a VR title at
   launch instead of patching the service?
3. **Memory.** VIVR measured about 153 MB for the headset's buffers. RE2's free direct memory is unknown.
4. **Stereo.** Candidates:
   - the engine draws two cameras in one frame, one per half of the picture;
   - alternate eyes on successive frames, as REFramework offers on PC;
   - one view plus depth, as VIVR does.

   The first two give each eye its own real view. The choice depends on measured frame rate.

## Safety rules

- Copying the code of an encrypted game from memory has hung a console on this firmware. Probes read data and kernel
  records only, never code.
- Check the original bytes before every write, and stop when they differ.
- Back up the system's app database before any change to it.
- VIVR saw consoles go down after restoring the output service's code as the game closed. A patched service stays
  patched until the next reboot.
