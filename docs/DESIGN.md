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

- VIVR on a flat PS5 title: `EnableVrMode` answered `0x80290019` with the attribute set, until the output service was
  patched. One of its checks concerns a TV output that is not in the default format; that title ran at 120 Hz with HDR.
  Whether RE2 at 60 Hz without HDR passes is not known.
- `libSceVideoOut` keeps its own copy of the attribute, so it is better set before the game opens its output.

## What RE2 itself offers (static analysis of the analysed build)

- The engine's VR classes are there (`via.vr.*`, `via.hid.hmd.Morpheus`), but the device side is stubbed and the renderer
  never refers to them. There is no built-in VR mode to switch on. The executable does not import the headset libraries.
- **Camera.** One function builds the projection matrix, `exe+0x1ea19f0` (output matrix, `via.Camera`), and one the view
  matrix, `exe+0x1ea1820`. Both the game and the renderer call them, some forty places in all.
- **Picture.** Three TV buffers are registered at `exe+0x2b6ebc4`, tiled, with colour compression metadata. The format is
  `0x8100000000000000` in SDR and `0x8100070400000000` in what looks like the HDR path. Flips go through the GPU command buffer
  (`sceAgcDcbSetFlip`), not `sceVideoOutSubmitFlip`. The compression means the headset can't be assumed to read these
  buffers as they are: the frame may have to be copied or decompressed first.

## Decision: two cameras in one frame

Each eye gets its own camera and half of the picture, at 60 frames per second, which the headset shows at 120 Hz. The
split-screen co-op port of this same build already draws two cameras at 59.9 to 60 fps on a PS5 Pro. The resolution per
eye that this leaves in VR still has to be measured. Alternate eyes, or one view plus depth, are the fallbacks.

## Stage 1: test picture

`re2vr1.elf` waits for RE2 to open, sets the attribute in the kernel's record of the process (gone when the game
closes, nothing on disk changes), and starts a module in the game that brings the headset up, shows a picture for 30
seconds and shuts down. The output service is not patched. It answers, by exit code:

| Result | Meaning | Next |
|---|---|---|
| 10 | picture shown | stage 2: put the game's frame there |
| 11 | libraries do not see a PS VR2 title | set the attribute before launch, in the app database |
| 12 | output refused | find how the output service decides on 14.23 |
| 13 | headset not opened | turn it on and repeat |
| 14 | another step failed | see the report: tracker, reprojection or output |
| 15 | no memory for the headset | the change to the renderer's start came too late |

The picture has a grid by viewing angle, a yellow disc meant to appear 1.5 m away, a red square only for the left eye, a
blue one only for the right, red/green/blue/white patches and a white mark that runs once a second. It follows the head
for 10 seconds and then stays in place.

`make test` runs the same loader and module on a PC against a simulated game and headset. That checks order, parameters,
clean-up and the removal of the hook; it can't tell what a real console answers.

### Seen on a console (PS5 Pro, 14.23)

First run: setting the attribute works (`0x40044` to `0x40444`, record at `proc+0x460`), both libraries load, all 22
functions resolve, `sceHmd2Initialize` answers 0 and the headset opens. Then the tracker's 32 MB fail: RE2 leaves
**0 MB** of direct memory. Its renderer asks how much is free when it starts (`exe+0x2b6d2d2`) and takes everything.

Version 2 changes that call before the renderer starts, so that the game sees 256 MB less, and puts it back a minute
later. It also tries 90 Hz when 120 Hz is refused, and copies the system log's lines about the headset to the report.
If the change ever comes too late, the engine's own allocator is the alternative (`exe+0x2b85d10`, then `0x2b5f600`).

## Open questions, in order

1. **The output gate** on 14.23, for a title launched as flat. Stage 1 answers it.
2. **Memory.** The headset needs about 150 MB. Whether RE2 runs a whole session with 256 MB less is not known.
3. **Reading the game's frame**: compression, and which buffer is current.
4. **Resolution per eye** that keeps 60 fps with two cameras.

## Safety rules

- Copying the code of an encrypted game from memory has hung a console on this firmware. Probes read data and kernel
  records only, never code.
- Check the original bytes before every write, and stop when they differ.
- Back up the system's app database before any change to it.
- VIVR saw consoles go down after restoring the output service's code as the game closed. A patched service stays
  patched until the next reboot.
