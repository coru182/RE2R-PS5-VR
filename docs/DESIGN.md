# Design

## Target

PS5 Pro, firmware 14.23, RE2 `PPSA04288`, in the build with 80165 types: every address here is of that one, and [another build](#another-build-of-the-game)
has them somewhere else. RE2 is a native PS5 title, so the PS VR2 libraries can run in its process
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
  RE2 passes without that patch: see stage 1.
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

Each eye gets its own camera and half of the picture, at 90 frames per second, one for each refresh of the headset. The
split-screen co-op port of this same build already draws two cameras at 59.9 to 60 fps on a PS5 Pro. Half of a 4K
picture is 1920 x 2160 per eye, about what the headset's panels have. Alternate eyes, or one view plus depth, are the
fallbacks.

## Stage 1: test picture (works)

The loader waits for RE2 to open, sets the attribute in the kernel's record of the process (gone when the game closes,
nothing on disk changes) and starts a module in the game that brings the headset up. Seen on a PS5 Pro with 14.23:

- Setting the attribute at the game's start is enough (`0x40044` to `0x40444`, record at `proc+0x460`). `EnableVrMode` at
  120 Hz answers 0 **without patching the output service**, with HDR off and the TV at 60 Hz.
- **HDR and 120 Hz can stay on in the console.** In later runs the console's log shows HDR on, before and while the headset
  was (`RGB2100_PQ` at 59.94 Hz, with VRR), and `EnableVrMode` answered 0 at the first try; the game drew without HDR. What
  is left is a game that changes the output itself: with 120 Hz on, RE2 can ask for it
  (`sceVideoOutConfigureOutput(handle, 0xf)`), as the title in VIVR's notes did, and with HDR on it can draw HDR, which the
  headset would show with wrong colours: its compositor works in sRGB. So RE2 does not get to know that the TV has them. It
  asks in six places, `sceVideoOutGetOutputStatus` for HDR and `sceVideoOutIsOutputSupported` for 120 Hz: at the renderer's
  start (`exe+0x2b6d349`, `exe+0x2b6d383`), for its options (`exe+0x2b6c3d0`, `exe+0x2b6c430`) and in the frame in which one
  of them changes (`exe+0x2b6fb88`, `exe+0x2b6fa7b`). It compares each answer with a number, one byte of its code, which the
  loader changes for one that is never answered, before the renderer starts. The game then does what it does with a TV that
  has neither. If the headset is refused in spite of it, the module sets the TV's output to the usual mode, as the game does
  when 120 Hz is turned off, and tries again. The bytes go back if the mod ends before the game. 120 Hz: not yet seen on a console.
- RE2 leaves **0 MB** of direct memory: its renderer asks how much is free when it starts (`exe+0x2b6d2d2`) and takes
  everything. The loader changes that call before the renderer starts, so that the game sees 256 MB less, and puts it
  back later. The game runs as usual. The headset needs 129 MB, 32 of them for the tracker.
- The output is asked for once the headset says it is ready (status 0). With the headset off, the system would cover the game
  with a screen of its own that asks for it.
- `libSceHmd2` looks for the headset only when it is loaded (seen by VIVR). While `sceHmd2Open` answers `0x8a720007`, both
  libraries are unloaded and loaded again.
- Nothing waits for the main menu: when the game has drawn 60 frames, all that is needed from it is in place.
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
- **Out to the big screen** in menus, maps, films, fades and loading, and back in by itself. Each time, the screen comes where the
  player is looking, up or down only as far as the head goes beyond 15 degrees, and stays there. A few hidden pictures cover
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
  million for both eyes at full size against 4.15. At 70% across and down they are 4.1.
- **Smaller pictures.** The game makes them big again at the end of the scene, with one of two programs of its shader
  file (`CASScaling`, `CopyImageWithDepth`). Without the program it would leave that step out and say nothing, so the scripts
  look for both and leave out the ways that need them if there is none. The game itself draws at 97% on a PS5 with
  its high frame rate option.
- **Blending.** It is on with `AntiAliasing` TAA or FXAA+TAA; FXAA turns it off. How much of it: see below.

This was version 5, with five ways of drawing to compare. On the console all of them looked double in the same way: also the
ones that take nothing from the frame before, and one that was drawn for a head that does not move. So the cause that is
left is not in what the game draws.

## Seen twice

With the headset at 120 Hz and the game at 60, each picture is seen in two refreshes. The system turns it to where the head
is before each of them, but it does not know what is in it: whatever moves across the view, or comes closer, stays where
it was for the second one, while the eye goes on following it. It looks double, at any quality.

- **One picture for each refresh.** The headset goes at 90 Hz (`EnableVrMode` `0x2000C`), at full rate
  (`sceHmd2ReprojectionSetRenderConfig(0, 0, 0)`), and the game makes 90. If the game cannot, it is 60 at 120 Hz, as before.
- **The game's pace.** The game's loop (`exe+0x1e96d30`) ends each frame by waiting until its frame rate limit allows the next one
  (`+0x264` of the application, `exe+0x8cf34a0`), and the picture for the TV waits for the TV's refresh if `+0x355` of the output
  says so. Both are put out of the way while the headset shows the game, and come back afterwards. Instead, the
  hook that runs once per frame waits until the frame's turn (`src/pace.c`). The TV can show a torn picture meanwhile.
- **When a picture has to arrive.** From the console's reports: a picture is seen 3.2 ms after a refresh, and one that is handed
  over later than 8.35 ms before a refresh is for the next one. With version 5 the pictures arrived right at that limit, so
  they went now to one refresh and now to the other. Now they arrive 38% of a refresh after it, 7 ms after a
  refresh at 90 Hz, which is also when VIVR measured the best results: the system's own work finds the graphics chip with less to do.
  A slow control moves the start of the game's frames, by 0.3 ms at most each time.
- **The game's clock.** It moves things by what its last frame took (`+0x24c` in sixtieths of a second, `+0x254` in seconds),
  which is never quite the same. What is seen always lasts the same, so the game gets that; the differences are added up and given
  back, so its clock does not drift.
- **The head.** Its pose is asked for the refresh in which the picture is going to be seen, and not for a moment near it.
- **Keeping the pace.** The time that the graphics chip needs for each picture is measured from the moment it gets it
  (`+0x178` of the output is written right before). Above 90% of the time there is, or with frames missing, the
  picture gets smaller. The report has all of it: `times:`, `pace:` and `way N`.

Seen on a PS5 Pro with 14.23 (version 6): 90 pictures per second, 900 of every 900 at their refresh and none twice, with the
graphics chip busy for 5.6 of the 11.1 ms at 70%. Things no longer look double. What was left was slight, on some edges, and
looked like shadows or lights.

## What was left of the trail

- **The blending.** `TemporalAA` of the game's camera is 4 (`Strong`): each picture is 97 parts of the ones before and 3 of the
  new one. Whatever the game cannot follow from one frame to the next, such as the edge of a shadow or a light that moves,
  takes some thirty frames to go away. In the newer games of the engine that do have a VR mode it is 90 and 10. The scripts ask
  for that (`Manual`, `AntiAliasingBlendRate` 10, `Sharpness` 0.333), and the menu has one with less, 75 and 25 (rate 4),
  and one without any. What the game had comes back in menus and films.
- **Reflections of what is on the screen** (`SSRSetting`) are off: each eye has another screen, and they need many frames to
  settle.
- **The first size** is 90% and not 70%, since there was time left. It goes down as before if the chip cannot keep the pace.

## Stage 4: first person and a menu

- **Where the eyes are.** 7 cm above and in front of the character's joint `head`, which is where the neck ends. The joint goes up
  and down and to the sides with each step, and that makes people sick, so its place in the body is smoothed (0.4 s); the place
  of the body is not. The direction is still the one of the game's camera, so the stick turns and aims as always. Only what is
  drawn changes: the game goes on with its own camera behind the character.
- **The head.** The meshes of the face, of the hair and of what is worn on the head are not drawn (`DrawDefault`), but their
  shadow is. The lamp with which the game lights what its camera looks at is off, because from there it would be on the forehead.
- **From outside.** While the camera is of the type `ACTION`, when something grabs the character, it is seen in third person, and it
  comes back by itself. On the way from one camera to another (`INTERPOLATION`) the view does not turn. The change is covered by a
  few hidden pictures. The game's own VR modes do the same.
- **Interfaces.** The ammunition and the texts go in front of the eyes, level. What the game draws over something (the
  reticle, the icon of a door) is where it was worked out for the game's camera, so it is made smaller or bigger around the point
  of the world that it is over, and looks as big as the game wants from the eyes. The place of an icon is the one of its object.
- **The menu** (`core/menu.lua`) is made with the game's own rectangles and texts in an interface of ours, which borrows the file
  of one of the game's. It floats where the player was looking when it opened. While it is open, and until the button that
  closes it is let go, the game's own reading of the controller (`exe+0xad7280`) finds nothing in it; if the scripts stop, the
  game hears the controller again after 120 readings. If the menu cannot be made, L3 and R3 change the camera, and a
  notification says so.
- **What the player chooses** goes to the loader as a line of the log with a number, and the loader writes it down. Two of its bits are for the
  loader itself: the language of the notifications, and whether it only gives the ones of what fails (*Debug messages*). What is not shown is in the report.

Seen on a PS5 Pro with 14.23 (version 7): both first and third person work.

## Stage 5: the player's hands

- **The controllers** (`src/hands.c`). `scePadOpen` with type 3 is the left Sense and 4 the right one. The tracker follows them
  (`sceVrTracker2RegisterDevice`, 2 and 1) and answers for the same moment as for the head. Their front is some 15 degrees above
  where the hand points.
- **Their buttons.** The game reads its controller through two addresses in its table of imports, `scePadReadState` and
  `scePadGetControllerInformation`. Once there is a Sense controller, both go through the module, which adds what the Sense ones
  say. So everything in the game that listens to a DualSense listens to them too, and it goes on when that one falls asleep. The
  scripts say in every frame what the player is doing (`DO_*` in `src/shared.h`); if they stop, it is forgotten after half a second.
- **To shoot.** The order to shoot asks for more than the button: the right trigger of the DualSense has to have gone through the
  resistance that the game gives it (`hikako.AdaptiveTriggerManager.IsRightAnalogAttacked`). Nobody pulls that one, so version 8
  aimed and never shot. A third address, `scePadGetTriggerEffectState`, answers now that it has, while the trigger of
  the Sense is pulled. The pull also aims first, and if it is let go before the gun is up, the shot waits for it, up to 0.7 s.
- **When the arms move** (`core/hands.lua`). The game puts the gun and the flashlight in the hands in `LateUpdateBehavior`, or as
  the last thing of its joints (`UpdateJointExpression`). So the arms go to the player's hands before both, and everything that
  hangs from them follows. After `EndRendering` the joints go back to what they were: the game never sees its character moved.
- **An arm** (`core/bones.c`) is two lengths and an elbow. Where the elbow points comes from the turn of the hand and from the chest,
  what it bends around from how the character is made, or from how its animations bend it, and the forearm takes half of the
  turn of the hand. Which way the fingers and the thumb point is measured in the skeleton, so nothing depends on the axes of
  one character. It is measured in the knuckles: the fingers are made bent, and version 8, which looked at their tips, turned
  the hand on its side. The side of the thumb goes from the knuckle of the last finger that there is to the one of the index finger. The joints are called
  `thumb_`, `index_`, `middle_`, `ring_` and `little_`; up to build 13 the scripts asked for a `pinky` that no character has, and
  used a guess that was 61 degrees off, in both hands: the gun has its own way of being held, so it only showed in everything else.
- **The body** hangs from the joint `COG`. It goes under the player's head, up to 80 cm to the sides, 20 up and 40 down, and its
  chest goes after the head when it turns more than 40 degrees, or slowly.
- **The gun.** The game has five ways of deciding where a bullet goes (`FireBulletParam.FireBulletType`): from the camera, which is
  the usual one, or along the muzzle (3), which is the one while the gun is in the player's hand. The muzzle is set to the joint of the
  flash, `vfx_muzzle1`, whose z is the barrel and whose y is the top of every gun seen so far. The hand is
  turned so that the barrel, and not the fingers, goes where the controller points. The reticle is at the distance of what the game says
  that the gun points at (`LaserSightTipPosition`).
- **Upright from the first moment.** How each gun sits in the hand was measured where the game had it at the end of the frame before, and up to
  version 10 its top was the side closest to the thumb until the character aimed: for a second, guns came out on their side. The game knows it
  as soon as the gun is in the hand: `Implement.get_AttachJoint` gives the joint that it hangs from, and how it is moved and turned there. That is
  exact in every frame, so while the character takes the gun out the hand follows it, and from then on it is smoothed and kept, for each kind of
  gun. The top is +y unless the game aims for a while with another side up. It is not measured while the character reloads or gives a
  blow. The gun is put in the player's hand before `LateUpdateBehavior`, so its shells and its laser leave from there. The rocket launcher hangs
  0.68 m from the wrist and points 88 degrees away from the fingers: version 10 took it for a gun that was not in the hand, and left
  its shots to the game.
- **The shot.** That was not enough: with version 9 the bullets went anywhere. The game takes the shot (`Gun.executeFire`) before it
  puts the gun in the hand of that frame, when the gun is still where the character has it. What says where the shot leaves from and
  where it goes is one function, `Gun.getFireMatrix` (`exe+0x19a2e00`), and for flames and sparks `get_MuzzleJointWorldMatrix`
  (`exe+0x40f0b0`). Both are taken over: for the gun in the player's hand, they give its muzzle as it was last seen. The scripts say it
  in every frame, and it is forgotten after half a second. The report says, for each of the first 40 shots, how far that was from what
  the game had.
- **The flash** and the smoke are made in the same `Gun.executeFire`, where the gun is at that moment: away from the barrel that is seen. The scripts
  hook that function (`sdk.hook`): before it, the gun goes where it was last seen, and after it, back to where the game had it.
- **Two hands.** Where the left hand goes on each gun, and how its fingers are, is learnt from the game when it aims. If the
  player brings that hand to a gun that has not been aimed yet, the character aims for that. From then on the hand takes the gun
  within 18 cm of that place, aiming or not, and lets go at 27, or at 60 with its grip pressed. Without the grip it has to rest there for
  0.2 s, slower than 0.3 m/s: a pistol is held a few centimetres from its magazine, and a hand that went for that one got hold of
  the gun. While the gun waits to be loaded, only the grip does it. Guns whose grip for the left hand is more than 20 cm ahead go
  from one hand to the other.
- **Aiming.** With the gun less than 28 cm under the eyes and along the look, the character aims, as if the button was pressed.
- **Ammunition by hand.** REFramework does not have it for RE2, so this is our own. The left grip, closed between 46 and 85 cm under the
  eyes and up to 35 cm away from them, takes ammunition if there is room in the gun (`Gun.getReloadableBulletNumber`, which counts what the
  player has left); less than 20 cm from the gun, it goes in. The gun is asked to load as the character does it (`Equipment.requestReload`),
  which sets a variable of the gun's own state machine that is forgotten unless it is there right before the machine looks: it is asked for at more
  than one stage of the frame, until it begins. The gun then moves, sounds and takes the ammunition by itself, with the arms of the character out
  of it, three times as fast until the ammunition is in and one and a half after. If it takes one at a time, it is asked again until it is full or
  the player shoots. If it does nothing, `Gun.executeReload` puts the ammunition in. While the hand takes it, the magazine of the gun, if it
  has a joint for it, is in that hand.
- **The knife.** While the left grip is held the game has the knife in the right hand, and now that arm is the player's too. In each frame the
  game asks whether the character is in the middle of a blow, and of which one (`Equipment.checkActiveMeleeAttack`), and if so looks at what
  the blade touches. While the tip moves at more than 2 m/s with respect to the player, the answer is the first of its blows: the idea is
  REFramework's. When it turns back, there is a moment without a blow, so that the way back is another cut. The game counts the damage, the wear
  of the knife and the blood.
- **The flashlight.** Out of which side of its model the light comes is found once: the one away from the hand. It is the side of the
  little finger, and the hand is left as it is, as REFramework does. Version 9 turned the hand for the light to go ahead, and nobody
  holds one like that. For those who want it to go where the controller points, the flashlight can lie on the fist instead, and
  the hand stays the same. The light itself is an object
  of its own that the game points at the centre of its camera, so it is put back on the flashlight at the end. The game turns it with
  `via.Transform.lookAt`, which leaves the −z of an object towards the place, so the light always comes out of the back of the lamp. RE2 has no button for it: it
  takes it out where a function says that it is dark (`SurvivorCondition.get_InLightArea`, `exe+0x17e94f0`). What the player asks for goes in
  there. The character then takes a second to take the flashlight out, with the arm of the game, and coming back from a pause or from the
  inventory the game asks that function again, when the scripts were not saying anything: it went away by itself. Now
  `SurvivorCondition.resetLightParam`, which the game calls after loading, sets it at once, with the click of the game, and what the player wants goes on
  in menus. On, it stays; off, it stays until the character gets from light to dark. The trigger has to go most of the way and come
  back within half a second, and not with the grip: a hand that closes or opens is not a tap. What it does without being asked is in stage 7.
- **The item box** (`core/box.lua`). All of the game's boxes show the same list of 400 places, the one that is saved
  (`ItemLockerManager`, `gameSaveData`). The menu can put things in its empty places with the game's own functions: how full a gun
  is and what it takes also come from the game. The guns that are a prize go in as the game itself would put them, and when it loads
  it takes out the ones that the player has not won.
- **Around the room.** When the head is more than 15 cm away from the character, the character takes steps of up to 2 cm in each frame
  after it. The walls of the game stop it as always. What it has walked is no longer the head's, so the view does not notice.
- **When the arms are the game's:** its own blows, throws, grabs, films, a hand that is not seen for half a second, and the left one while the
  character reloads with the button. Each change takes eight frames.
- **If it fails** five times, the arms stay the game's, a notification says so and the rest goes on.

Seen on a PS5 Pro with 14.23. Version 8: the system lends the Sense controllers to the game next to its DualSense, the tracker follows
them, and the arms end where the hands are. Version 9: the gun is upright and shoots, the left hand takes it by itself, and the
flashlight has its button. The shots did not go where the gun pointed, and menus came where the front of the room was. Version 10: the shots
go where the gun points with seven of its guns, and menus come where the player looks. The rocket launcher shot anywhere, guns came out on their
side for a second, the flash of some was away from the barrel, and the flashlight went away by itself.

Version 11: guns come out upright, the flash is at the barrel, ammunition from the belt goes in, the knife cuts by swinging it and the
flashlight stays. The rocket launcher went on shooting at one place, the left hand spun around while a shotgun was pumped, and the
knife went away in some positions.

## Stage 6: guns by their parts, and a version for everybody

- **What a gun is made of.** Every gun of the game names its joints the same way: `_01` is the slide, the bolt or the pump, `_02` the
  hammer or the handle of the bolt, `_03` the trigger, `_04` the magazine or the shell. `core/reload.lua` has a table of kinds: with a
  magazine, with shells and a pump, and those that open.
- **What moves, and where to**, is in the animations of the gun itself, the ones that play when the character reloads. The first time that a
  gun is in the hand they are looked at without playing them (`Motion.getMotionInfoByIndex`, `MotionInfo.getAnimationTransform`), a dozen
  samples each, six joints in each frame: the one in which a part leaves the gun is the one of loading. From it come the
  way out of the magazine, how far the slide goes, how far a cylinder or a barrel opens, and when each sound of the game is heard. What they do
  not say comes from the table. It is done once for each gun, and written down before it starts: if the game goes away in the middle of it
  twice, it is not done again.
- **The steps** are states of the gun: whether the magazine is in, whether it is open, whether there is something in the chamber. While a step
  is missing the trigger does nothing and a message says which one, twice at most. The bullets go in with `Gun.executeReload`,
  when the new magazine is in, so the count is the game's and nothing is lost by taking a magazine out. The parts move after
  the game has put them where it wants, and go back there before it looks again.
- **The pump.** The game pumps a shotgun by itself after each shot, with an animation of both arms: that is what made the left hand spin, because its hold
  was let go and learnt again in the middle of it. That request (`Equipment.requestPumpAction`) now waits for the hand of the player, and
  goes by itself after a second without one.
- **What is in the hand.** Version 10 looked at how far a gun is from the wrist and which way it points to know if it is held. The rocket
  launcher rests on the shoulder, so it was taken as put away. The game says it: a thing that is put away hangs from a joint of the body
  (`Implement.get_AttachJoint`), and one in the hand hangs from the arm or from below it.
- **How the left hand has something.** One hand is the other one in a mirror. The game says how the right one has the butt of a gun: where that
  is in its wrist, and how each finger is bent. Seen in a mirror (x of each turn as it is, y and z the other way around; the signs are looked for in
  the skeleton, not assumed) that is a left hand with something as thick in the fist. The middle of a magazine goes where the origin of the
  gun is in the right hand, turned as the gun. Its fingers, and those around a tank, are the ones of the hand that holds the gun, more
  open. Build 13 put all of it over the bones of the palm, with the wrong side of the thumb and the hand open.
- **A mirror for the joints, not for their axes.** The knuckles of one hand are where the mirror puts those of the other, to the millimetre. The
  axes of each joint are not turned as in the mirror: they were drawn another way. So how much each joint of the fingers is turned from what
  the mirror shows, and the one that it hangs from too, is taken once from the hands as they were made, and goes before and after each turn that is copied.
  Build 14 wanted the axes to be alike, found that they were not, and gave up: the left hand stayed open, with the shell at the end of the thumb.
- **A shell, as the character has it.** The loading animation of the gun says where the shell is in the gun; the one of the character, where
  both hands are. Together, where the shell is in the left hand. The movements of the character (`SurvivorCondition.get_Motion`) are looked
  at as those of the gun, without playing them, for the ones that take as long as the gun's, and both arms are followed from the chest to the wrist.
  The longest while in which the shell is out of the gun and stays at one place of the hand, within 16 cm of the palm, is how it is held, with
  the fingers of that moment. If there is none, it goes in the middle of the fist, its front out of the side of the thumb. Magazines do
  not need it. The report says which movements there were, and what came of them.
- **What there is left.** The gun says how many bullets go into it, and that is the smallest of its room and what the character carries: with a
  full gun it says nothing about the bag. The bag does (`survivor.Inventory.getNumber`, with the ammunition that the slot of the gun has chosen). With
  none, there is no magazine at the belt; the one that has just come out can go back if it had something in it.
- **Two magazines at once.** To take the new one before the old one is out, both have to be seen, and the gun has one. There is another object with
  the mesh and the materials of the gun, all of it 50 metres under the floor except for the joint of the magazine. It is made once for each gun, is
  not drawn while nobody needs it, and goes away with the gun. What it takes to be ready is waited for, and it is looked at once before it is used:
  if the magazine does not end where it is told to, there is only one, as before, for the hand first and for the floor after that.
- **What is asked only twice.** Looking at animations that nobody plays, those of the character too, and making that second object are
  things that the game does not do by itself. Before each one starts, that is written down with what the player has chosen; if the game goes away in the middle of it twice,
  it is not done again.
- **The slide** is wide: a hand can take it anywhere from its middle to its back end (where the hammer is, if there is one), at the height of the
  barrel, which goes through the middle of it. It takes it where it is along that line, so nothing jumps, and the palm goes on top, leaning up to 35 degrees to
  how the player has it. The bones of a palm are 2.8 cm from what it closes around.
- **The parts can be made again.** Coming back from the item box the game gives the same gun other joints, and the ones of before say
  nothing or raise an exception. Each frame asks whether they are still there (`via.Joint.get_Valid`), and looks for them again by their name.
- **Only by hand.** The scripts say so (`DO_LOAD`), and Circle is not Square any more: it is read by them, and takes the magazine out, or
  opens and closes what opens. With a gun that they do not load by its parts it is the game's. With a new magazine in the left hand it is theirs in
  the other way of loading too, until it is let go of: the old one falls, and 0.12 seconds later the new one can go in.
- **Where the guns are put away** (`core/holster.lua`): two boxes in the axes of the chest, from the eyes: at the right hip, opposite
  the belt of the left hand, and over the right shoulder. The headset does not see a hand behind the head, so there the last
  place where it was seen counts, for two seconds and with some margin. While the hand is in one, its grip does not aim (`DO_HOLSTER`), and once pressed
  there it goes on being for that until it is let go. The change is the game's: `survivor.Inventory.unequipSlot` and `equipSlot`, what
  the directional buttons end up calling, only when it lets the player change (`PlayerCondition.get_EnabledUpdateShortcut`). What is taken
  out is the last one of that kind that the hand had, found again by its type if it is in another place of the inventory; then one of the four directions; then any.
- **The weapons of the four directions** (`GUI_Shortcut`) are at the right of the picture, up, which in a headset is outside of what is seen
  without turning the eyes. That interface has its own panel: the middle of the four (`ShortcutBehavior`, `PanelMain`, in pixels of the layout) goes to the
  middle of where the player looks, and follows the head from 10 degrees behind.
- **Stutters.** With the pace of version 11, 900 of 900 pictures were in time in every ten seconds of quiet play. The ones that were lost came with a
  long frame of the game itself: a menu that opens, a change of camera, an explosion. After each of them the clock of the pace started again
  from that moment, out of step with the headset, took up to half a second to get back, and the game's own clock jumped by a quarter of a frame meanwhile.
  Now a long frame costs whole refreshes and nothing else: the pace stays where it was, and the difference goes to the game's clock a little
  at a time. The report says of each stutter what took long, the game's thread or the graphics chip.
- **Sharper.** The pictures are drawn at 90% of the size that the headset takes. The renderer has two programs to enlarge them: a plain one,
  and AMD's contrast adaptive sharpening (`CASScaling`), chosen by `RenderConfig.set_SharpnessType`. The second one is now the default, and an option.
- **What this game cannot do.** PSSR and foveated rendering are built into a game by its makers, with parts of the engine that this version
  does not have: there is no reference to either in its executable or in its types. What a modern VR game gains with
  them, this one gets by drawing less when it has to.
- **Turning at once**, 30 or 45 degrees with each push of the stick, because smooth turning is what makes most people dizzy. The
  character does not turn: the front of the view does.
- **The menu** has groups and pages now, and is in the language of the player: the one of the game, until another one is chosen.
- **A report that can be shared.** Of the console's own log, only lines about the headset and its output go in, and among them none that mentions a
  user, a number of a device or the TV (`fit_to_share` in `src/loader.c`). The player can mark a moment, and the report of the run before is
  kept.
- **The loader never waits for whoever sent it.** Its output goes to the program that sent the payload. If that one stays connected without
  reading, writing to it stops the loader, and with it the report and the messages: seen once, for almost seven minutes.

Seen on a PS5 Pro with 14.23, with build 13: magazines go out and in with a pistol, the magnum and a submachine gun, shells go in one by one and the shotgun
is pumped by hand and shoots after it, the rocket launcher shoots where it points, and the headset starts with HDR on in the console. The
left hand had things turned and out of the fist, took hold of the gun when it went to load it, and the weapons to choose from were
hard to see. The animations of the guns have no sounds: parts click.

With build 14: loading only by hand, with Circle to let the magazine out. A shell was still at the end of the thumb and was good for four, and there
were magazines at the belt with no bullets left.

With build 15: a shell is held as the character has it and is good for one, a new magazine goes in while the old one falls, nothing is at the belt
without ammunition, and guns are put away at the hip and over the shoulder. A long gun came out crooked, the flashlight lit the hand that had it, and
when it went on by itself the gun moved in the hand.

Not seen on a console yet: guns that open.

## Stage 7: what the character does by themselves

Three movements of the character were still seen in the player's hands. The game has a way of getting to the end of each one without it.

- **From one gun to another.** The character puts one away and takes the other one out, which takes them about a second. A gun hangs from a joint of
  the hand, `r_weapon`, that those movements turn: with the arm where the player has it, a long gun came with the turn that it has on the way from the
  back, and got straight when the character was done. When the inventory is closed the game changes the gun at once
  (`survivor.Equipment.updateEquip`), so that is asked for as soon as it waits for a change (`get_WaitChangeWeapon`): right after it has read the four
  directions (`PlayerActionOrderer.updateShortcut`, `exe+0x1419ee0`) and before the character gets the order, or when a holster asks for it. If the game
  has to make that gun first, it is waited for. The knife and what is thrown are left to the character, and so is everything while they are at something else.
- **How a gun hangs from the hand.** There are two ways, in `Implement.setupJointConstraint` (`exe+0x14ce310`). If who has it has a joint with the name that
  is asked for, as `r_weapon` in the hand, the gun is made a child of that joint, and `get_AttachJoint` says nothing. If not, as with the places where guns are
  put away, it copies the place of a joint of the body in each frame, and `get_AttachJoint` says which. Build 16 only knew of the second one, so what follows never
  worked there: guns came out right with the flashlight off, because the game changes them at once, and crooked with it on.
- **And held as always.** The character holds a gun in one way when they aim with it, and in others when they do not. With the flashlight on they carry a
  long one at their side: the W-870 is 15 cm from the wrist and 47 degrees from the fingers then, and 10 cm and 22 degrees when they aim. The player's hand is always about to
  aim, so the joint and the fingers are always as then, and only go with the animation while the character loads, pumps or is busy.
  How that is, is learnt from the character: after 10 frames that nothing moves while they aim, or 3 if it already looks like it. Until then a gun goes as the last one
  of its size, or as the hand was made, if with that its front is no more than 40 degrees from the fingers. The rocket launcher goes in its own way.
- **If the joint is not enough.** A gun that for 5 frames is not where its joint should have it (2 cm, 4 degrees) is put there by itself from then on, and goes
  back to its place after the frame. The report says so.
- **The flashlight by itself.** When a place is dark the character takes it out with their whole body, the right hand too, and the gun turned with it.
  For the game there are three things (`SurvivorCondition`): that it is asked for, which is how the character stands and holds
  the gun (`IsLight`), that it is in the hand (`TakeFlashLight`), and that there is light (`OnFlashLight`). The function that says that a place is dark
  now tells the scripts what the game would do, and the game what is already so. After 30 dark frames in a row they turn it on, and after 90 with light off, with
  `resetLightParam`: the three at once, without the movement. The edge of a dark place says one thing and the other in turns, so it takes that long.
- **No room for it in that hand.** With the left hand at the gun, at its slide or with something to load, there is only light: the character stands
  as without a flashlight, none is drawn, and the lamp goes under the muzzle, along the barrel. It takes 2 frames to go there and 25 to come back.
  Up to build 15 it stayed in a hand that was also holding a gun.
- **Light without a flashlight.** For that, only `IsLight` is off. Build 16 turned off `TakeFlashLight` too, and there was no light: a flashlight that is put
  away is not drawn, and its light hangs from it. What is seen of it is a separate thing. The movements of the character say in each frame what can be seen of what they
  carry (`Equipment.DisplayControlTarget`: 8 is the flashlight, 0x10 its light), and `FlashLight.updateDrawLight` (`exe+0x178e4a0`) reads it. While it does,
  it is told that the light can always be seen, and the flashlight whenever it is in the player's hand. Aiming with a long gun hides it in the game.
- **And the flashlight in one way too.** With a long gun up, that hand opens and the flashlight slips in it. It goes as when they are at rest, or with a pistol up. If
  the first thing that somebody does is to hold a long gun up, they stop aiming for about a second, once, to show it.
- **Backwards.** Builds 13 to 15 found out which side of the lamp has the light by looking at where the game had pointed it: the
  direction of one frame with the lamp of another. It came out backwards, and the light left from the other end of the flashlight, over the hand. The code of
  `lookAt` says which side it is, and it is always the same.

### A sight to look through

The LE 5 has one with a tube and two panes, and in the game they have a brown tint and little can be seen through them: nobody was meant to look from there. They
are in the same mesh as the rest of the gun. There are two ways of taking them out, and both are used.

- **Out of the model** (`core/glass.c`). Which vertices each triangle has is in memory that the processor and the graphics share
  (`via.render.MeshResource`), where the game left it when it read the file, and a triangle that has the same vertex three times is not drawn. Over the barrel,
  the flat parts that look to the front or to the back are put together by the vertices that they share. A pane is one that is round (it fills 80% of
  its circle, and a ring does not), of 7 to 35 mm, in line with the barrel. The panes at both ends give the tube. What is inside of it goes, except for its
  own wall, and 21 lines of sight are tried until nothing is in the way of any. It takes one level of detail in each frame: on a PC, 5 ms with
  13,600 triangles over the barrel, and half of one with 430.
- **What it is painted with** (`via.render.Mesh.setMaterialsEnable`). A material of the model is not drawn if its name says that it is glass, a lens or a reticle, or if
  at least 90% of the triangles that have it are in the way of those lines. If the glass shares its material with the gun, this does nothing.
- **Checked before.** That it is the file of a model and is all there, the sizes, that each vertex is inside of the box that the file gives, that the memory of the graphics
  is the one that is read, and that no more than 900 triangles go. If something is not as expected, the model stays as it is and the report says what was
  there. As with the animations, it is written down before, and not done again if the game goes away in the middle of it twice. The triangles are back
  when the mod goes away.
- **The mark.** The crosshair of the game is over what the gun points at. When one of the eyes sees that place through both ends of the tube, it is
  drawn at 35% of its size and in red, also for who has the crosshair off. The shot is the same: it leaves from the barrel, 7 cm under the
  sight, so with something closer than 1.2 m the mark is under the tube and not in it.

Build 16 took a number at the start of the file, which is its version, for its kind. It was another one, so no glass was ever taken out: what was seen on the console was
the glass of the game.

Seen on a console, of stage 7: a gun that changes at once, and a flashlight that lights ahead. Not yet: a gun and a flashlight that are always held in the same way, the light along the
barrel, and the sight without its glass. What the panes are like was worked out from pictures of the gun: the report has the flat parts that there are, and what the model is painted with.

## Stage 8: sharper where the player looks

The idea is from VIVR, for another game and another engine: the game draws everything as before, and the picture is made sharper around where the
player looks. It is not foveated rendering: nothing is drawn with more detail, and nothing gets faster.

- **Where they look.** The headset's library has three functions for it, which the system's own programs use: one that starts, one that stops and one that says
  where both eyes look, from the head. They are looked for by their names, and the mod goes without them. It can start and never see the
  eyes (VIVR found out), so after three seconds without them it starts again, and each time it waits longer. It asks once in each picture, and
  only while the option is on. With the eyes shut the place stays for 0.3 seconds, and then it is the middle.
- **What makes the picture sharper** is the game's own program, AMD's CAS, which already makes it bigger. It runs on squares of 16 by 16 pixels and takes eight
  numbers, one of which is how sharp: from -1/8 to -1/5, and the game has -1/6. After the game's own run there are four more, each on a
  smaller part around the place and each sharper, so that no edge is seen: 20, 16, 13 and 10 degrees to each side, up to -1/5, or to -1/4.7 with
  *Yes, more*. From -1/4.4 on it brings out the noise of the picture, tried on a PC with a picture of the game. It is some 25% more squares of a pass that is short.
- **Two functions are taken over**, once the player wants it. The one that writes down what makes the picture big: after it, the same is written
  again with other numbers, by the game's own functions. And the one that tells the GPU to run a program: it always begins at the
  first square, so for those runs, and for no other, the registers with the first square (`COMPUTE_START_X` to `Z`) are set before and
  put back to 0 after. The system can say in its order that everything begins at 0, whatever they have: what it writes is looked at, and put right.
- **Nothing waits between one run and the next**, as they read the same picture and only write. Each part begins far from where the one before ends,
  so the last word is of the sharper one; if not, a square is a little less sharp in one picture.
- **All of it is checked in every picture**: that the last things of the game's list are those numbers and that program, that the numbers are what CAS takes, that
  its size is the one of the picture. With anything else, it stays as the game makes it. If the parts never begin where they should, it is off for good.
- **With a lens**: one more part, whose numbers take a smaller piece of the picture and make it bigger. What is under the point where the player
  looks stays in its place, and everything around it grows. It is how to know if the place is right without anything else in the picture.
- **Written down before**, as with the rest of what the game does not do by itself: if it is the last thing that happens twice, it is not tried
  again until the player chooses it.

The test with the game's own code runs its functions for the list, and the piece of code that goes through it, from several threads. The simulator
plays the GPU, in the three ways that the system can write its order, and says how sharp each square ends up. **Not yet tried on a console.**

## A block of video memory, given back twice

Leaving the way of drawing with all the columns at full size crashed the game once, on the way to the big screen. The function that
gives a block of video memory back (`exe+0x2b87140`) looks for its address in a table, and goes on with a block at
address 0 when it is not there: something had already given it back. That way of drawing is no longer there, and the
function is taken over: a block that is not in the table is left out, and the report says who asked.

Exit codes: 10 it was shown; 8 the game crashed; 11 the libraries do not see a PS VR2 title; 12 output refused; 13 headset not opened;
14 another step failed; 15 no memory; 16 the game's picture is not as analysed (nothing touched).

## Another build of the game

Version 01.000.003 has 80240 types, and there was no copy of it to analyse. The addresses that a script core needs were contributed to
[RE2R-PS5-COOP](https://github.com/coru182/re2r-ps5-coop/issues/1) and work there. The VR needs some 25 more, nearly all of them of the engine.

- **The engine is the same one, somewhere else.** Each function of it that is known in both builds is `0x648d0` bytes further on, and the end
  of the code `0x65710`. So every other one has to be between those two distances, or close.
- **What is looked for.** `src/look.h` looks there for nineteen functions, and `src/engine.h` says what they are like in the build that was
  analysed: a number for every 256 bytes, without the addresses that are in the code. A function has to give all of its numbers, from its start to its end,
  and in one place only. In the build that was analysed no other place of the code gives even the first number of any of them.
- **What they say.** Their addresses tell where data is: the renderer, the table with the functions of the system, both kinds of buffer. When
  several of them name the same place they have to agree, with each other and with what was known already.
- **The game's own functions**, the ones of the controller, the flashlight and the shots, are found by their names in the type database once
  the scripts start.
- **Without the start of the renderer, the end of a frame, the projection, the interfaces or the scene the mod does not start.** The game goes on
  as it was, and the report says which one is not there, what is most like it and up to where. The others are for one thing each, which then
  stays as the game has it: HDR and 120 Hz, the mirrors, the block that is given back twice, the glass of a sight, the picture sharper where the
  player looks.
- **The space after the code** where the mod writes has to be empty.
- **What is read of the code** is what is around those places, in the way that the loader already reads the start of each function that it takes over.

With 80165 types nothing is looked for: the addresses are the ones of always. The test with the game's own code also runs with nothing
known beforehand, and all of it is found where it was known to be. The simulator plays a build whose engine is made up, with bytes that give the
same numbers, moved, with parts that are missing, changed or that do not agree. **Not yet tried on a console.**

## Open questions, in order

1. **Whether each gun loads by its parts** as it should: which joints a revolver or a grenade launcher opens, and how each kind of magazine looks in
   the hand. The report says how each gun moves and what was done with it. And where the sounds of a reload are: not in the animations of the gun.
   Which other guns have a sight like the one of the LE 5: the report says what there is over the barrel of the Lightning Hawk.
   And whether the headset says where the player looks on firmware 14.23, how far from the truth, and how the system writes its order: the
   report has the three.
2. **Whether a standard PS5 keeps the pace**, and how small the picture gets there.
3. **Other firmware.** The record of the process is found by its contents and the libraries by their names, so nothing else is known to depend on it.
4. **What happens when the gun goes through a wall**: the shot would leave from behind it.
5. **Whether the character walks** when only its place changes a little in each frame, and what the enemies make of it.
6. **What is left of the trail** with less blending, and whether the edges are good enough with it.
7. **Whether the eyes are at the right place** for every character and with every costume, and which other cameras need
   the view from outside.
8. **What the game does with its own camera**: throws and things to pick up still go by it, and not by the head.
9. **Who gives a block back twice**, if it happens again.
10. **Memory** over a whole session with 256 MB less. A quarter of an hour is no trouble.

## Safety rules

- Copying the code of an encrypted game from memory has hung a console on this firmware. Probes read data and kernel
  records only, never code, and the loader reads no more of it than it needs to know what it is about to change.
- Check the original bytes before every write, and stop when they differ.
- Back up the system's app database before any change to it.
- VIVR saw consoles go down after restoring the output service's code as the game closed. A patched service stays
  patched until the next reboot.
