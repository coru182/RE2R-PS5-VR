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
  (`sceAgcDcbSetFlip`), not `sceVideoOutSubmitFlip`. Stage 2 below has the details.

## Decision: two cameras in one frame

Each eye gets its own camera and half of the picture, at 60 frames per second, which the headset shows at 120 Hz. The
split-screen co-op port of this same build already draws two cameras at 59.9 to 60 fps on a PS5 Pro. Half of a 4K
picture is 1920 x 2160 per eye, about what the headset's panels have. Alternate eyes, or one view plus depth, are the
fallbacks.

## Stage 1: test picture (works)

The loader waits for RE2 to open, sets the attribute in the kernel's record of the process (gone when the game closes,
nothing on disk changes) and starts a module in the game that brings the headset up. Seen on a PS5 Pro with 14.23:

- Setting the attribute at the game's start is enough (`0x40044` to `0x40444`, record at `proc+0x460`). `EnableVrMode` at
  120 Hz answers 0 **without patching the output service**, with HDR off and the TV at 60 Hz.
- RE2 leaves **0 MB** of direct memory: its renderer asks how much is free when it starts (`exe+0x2b6d2d2`) and takes
  everything. The loader changes that call before the renderer starts, so that the game sees 256 MB less, and puts it
  back later. The game runs as usual. The headset needs 129 MB, 32 of them for the tracker.
- 1822 pictures in 30 seconds, all with the head tracked, none refused. The game stayed at 60 frames per second.
- The field of view is 1.842 outer, 0.947 inner and 1.329 up and down, as tangents.
- When the system finds the room again, the head's position jumps (more than a metre): anything placed in the room has
  to be placed again.
- After `DisableVrMode` the pictures can't be unregistered (`0x80290009`, busy) and the headset's memory stays in use
  until the game closes.

## Stage 2: the game's picture on a screen

Nothing is copied. The game draws each finished frame into one of three 3840x2160 pictures and the headset's
compositor reads that same memory.

- **Where.** `*(*(*(exe+0x8cf36e0)+8)+0x28)` is the object of the TV's output. It holds the three pictures (`+0x298`),
  their compression data (`+0x2b0`), the registers of the colour target (`+0x218`, sixteen pairs) and a pointer (`+0x320`)
  to the number of the last frame the GPU finished, which it writes itself at the end of each frame. Frame `n` goes to
  picture `n % 3`, and is not drawn over until frame `n + 3`.
- **Format.** 10 bits per channel, red and blue swapped, tiled (64KB_R_X), with compression in independent 64-byte
  blocks. The descriptor in `picture.c` is built from the registers; for the values of this build it is word for word
  the one that the game's own graphics library makes, which was checked by running that library's code on a PC.
- **Compressed.** The headset's compositor reads the compressed pictures as they are. In case another firmware does not:
  clearing bit 28 of the colour target's `INFO` value makes the game write plainly. The compression data then has to be
  filled with `0xff`, or the TV goes on reading it as compressed. L3, R3 and L1 held switch between the two.
- **The screen** hangs in the room. Each eye gets the whole picture with the edges where that eye sees them (off-axis
  tangents from the eye's position), and the pose handed to the system is the screen's own direction. The system
  corrects only turns, so the edges are computed again for every picture. Beyond 90 degrees away the back of the picture
  would come into view, so the screen follows a head that turns more than 80.
- **Trouble.** If the headset takes no picture for two seconds, its output is turned off and on again.

## Stage 3: inside the game

Two parts run in the game and share a small table (`Link` in `src/shared.h`): the headset's module says where the head is
going to be, and the scripts say how each picture was drawn.

- **Scripts.** `core/` is Lua with access to the game's own types, called around the game's frame stages.
  `core/scene.lua` decides when the player is playing, makes the second camera and moves both. `core/eyes.c` has the
  functions that have to be native.
- **When.** The renderer reads the cameras between `BeginRendering` and `EndRendering`. Just before the first, both
  cameras go to the eyes and `+0x344` of the TV's output is the number of the picture that is going to be drawn; after
  the second, the game's camera goes back where it was, so the game never sees it moved. The headset gets each picture
  with the head it was drawn for, and the system corrects the rest of the turn.
- **Where.** The game's camera gives the place and the direction; the horizon stays level, and looking up and down is for
  the head. The head's movements since the view was centred are added on top.
- **Two halves.** The game's camera draws on output 1 with the left half as its region, ours on output 2 with the right
  one. Each eye sees more towards its own side, which a camera cannot describe: the function that builds the projection
  (`exe+0x1ea19f0`) is taken over, and for those two cameras four numbers of the matrix change. The renderer adds its
  anti-aliasing shift to them afterwards. The reflection in a mirror (`exe+0x28f15a0`) has its own projection, with left
  and right the other way round. The numbers of the cameras themselves are set to cover all that an eye sees, for the
  code that only looks at those, such as the sun's shadows.
- **Interfaces.** What the game draws on the screen (reticle, icons, ammunition, texts) goes on a panel in the world that
  covers what the game's own camera sees, so that each thing stays on what it points at. The function that draws an
  interface (`exe+0x22d8800`) and the one that places it (`exe+0x22d90a0`) are taken over. The reticle goes as far as
  what it points at. The ones that cover the whole screen are hidden.
- **Out to the big screen** in menus, maps, films, fades and loading, and back in by itself. A few hidden pictures cover
  each change.
- **Turned off:** ray tracing (two cameras and the game crashes), volumetric light (wrong with these projections),
  motion blur, depth of field, film grain, lens distortion, chromatic aberration, lens flares and dark corners.

If the scripts fail, the big screen stays. If the game crashes, a handler gives the loader time to write down where.

Seen on a PS5 Pro with 14.23 (version 4): the game and the headset hold 59.9 to 60 pictures per second with the two
cameras, none is lost, and 256 MB less of memory are no trouble. Each picture is seen 53 ms after its scene starts to be
drawn, and the head was foreseen within 0.6 degrees. Things left a slight trail.

## The trail

RE2 draws half of the columns of each frame and takes the others from the frame before, moved to where they should be now
(`RenderingMethod` 2, `RenderOutput.Interleave`). Then it blends the result with the frames before it, to smooth the edges.
Both need the matrices of the scene, which one function makes for each camera and frame (`exe+0x29516e0`).

- **A centre that is not a shift.** For the game, the centre of a projection (`m[8]`, `m[9]`) is only the small shift of
  the anti-aliasing. So that function takes it out: of three copies of the matrices (`+0xf20`, `+0x11a0`, `+0x1420` of
  the scene), which are what the blending, the interfaces and some transparent things use, and of the ones of the frame
  before, unless it draws half of the columns. For an eye that centre is a third of what it sees, some 310 pixels. While
  the head turned, everything was looked for several pixels away from where it was.
- **The remedy.** The function is taken over. The three copies get the eye's centre back and their products are made
  again. For the frame before, the view is made to lean before the game's own code runs, which gives the same as the
  centre. With the game's real function on a PC, all the matrices then agree, and without this they do not.
- **Ways of drawing.** With all of its columns, a frame needs nothing from the one before. That is twice the pixels: 8.3
  million for both eyes at full size against 4.15. At 80% across and down they are 5.3. The player goes through five
  ways, and the scripts lower the size of one that does not hold 60 frames per second.
- **Smaller pictures.** The game makes them big again at the end of the scene, with one of two programs of its shader
  file (`CASScaling`, `CopyImageWithDepth`). Without the program it would leave that step out and say nothing, so the scripts
  look for both and leave out the ways that need them if there is none. The game itself draws at 97% on a PS5 with
  its high frame rate option.
- **Blending.** It is on with `AntiAliasing` TAA or FXAA+TAA; FXAA turns it off.
- **The headset's part.** The system turns each picture again for every refresh of the headset. If that were late, the
  picture would look double when the head turns, with any way of drawing. The report has a line of times (refreshes missed,
  how long before being seen each picture is ready), and way 4 leaves everything to the system: if it looks double there,
  the cause is not in what the game draws.

Exit codes: 10 it was shown; 8 the game crashed; 11 the libraries do not see a PS VR2 title; 12 output refused; 13 headset not opened;
14 another step failed; 15 no memory; 16 the game's picture is not as analysed (nothing touched).

## Open questions, in order

1. **Whether the trail is gone**, which of the five ways looks best, and what each one leaves of the 60 frames per second.
2. **Whether the headset's own correction is in time.** See the end of the section before.
3. **Whether each picture goes with the right head.** Static analysis says so; the player can try the two before.
4. **Memory** over a whole session with 256 MB less. Some minutes are no trouble.

## Safety rules

- Copying the code of an encrypted game from memory has hung a console on this firmware. Probes read data and kernel
  records only, never code.
- Check the original bytes before every write, and stop when they differ.
- Back up the system's app database before any change to it.
- VIVR saw consoles go down after restoring the output service's code as the game closed. A patched service stays
  patched until the next reboot.
