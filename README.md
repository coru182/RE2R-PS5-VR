# RE2R-PS5-VR

Resident Evil 2 (2019) in the PlayStation VR2 on a jailbroken PS5: single player, stereo 3D, first or third person, your
head and your hands.

> **Early work.** RE2 has been played from inside in the headset on a console, in 3D, in first and in third person, at 90
> frames per second, one for each refresh. The view goes wherever the head does: it turns, leans and crouches with you.
> With the PS VR2 Sense controllers, the character's arms, the gun and the flashlight go with your hands, and it shoots where the gun
> points. That is version 10, on a console. Version 11 has guns that are upright from the first moment, reloading by hand and a knife that
> cuts when you swing it, and has not run on one yet.

## Plan

| Stage | Goal | Status |
|---|---|---|
| 1 | A test picture in the headset from inside the game | works on a console (firmware 14.23) |
| 2 | The game's own picture on a large virtual screen | works on a console |
| 3 | One view per eye, and the head moving the camera | works on a console, at 90 frames per second |
| 4 | First person and a menu | works on a console |
| 5 | PS VR2 Sense controllers: hands, aiming, walking around the room | works on a console |
| 6 | Reloading by hand, knife swings, comfort options | the first two in version 11, not on a console yet |

The reasoning and the open questions are in [docs/DESIGN.md](docs/DESIGN.md).

## Use

While you play, `re2vr.elf` puts you inside RE2, behind the eyes of the character: each eye has its own camera and your head
moves both. When something grabs the character, you see it from outside until it gets free. In third person you are behind
the character, where the game has its camera. Menus, maps, films and loading go on a screen about four metres wide, three
metres away, that hangs in the room, where you are looking when it comes.
The TV shows both eyes side by side meanwhile. Only the build `PPSA04288` with 80165 types is accepted. Turn HDR off and
set the console to 60 Hz first.

1. With RE2 **closed**, send the payload.
2. When the notification asks for it, turn the headset on and open RE2.
3. The headset starts by itself some seconds after the game's first pictures. Put it on, and load a game. If it was off, the
   mod waits for it and the game goes on on the TV.

| L3 and R3 together | |
|---|---|
| pressed | the menu while you play; anywhere else, centre the view |
| held for a second and a half | out to the big screen, or back in |
| held with R1 | if the picture swims when the head turns: which frame's head goes with each picture (three choices) |
| held with L1 | if the picture looks broken: another way of reading it |
| held with Square | inside the game: the next of four ways of drawing |

### With the Sense controllers

RE2 asks for a DualSense when it starts. Once you are playing, turn both Sense controllers on with their PS buttons and leave the
other one aside. In first person:

- The arms go where your hands are. The shots leave from the gun that you see and go where it points, and the reticle is on what it
  is going to hit.
- The gun is always ready: pull the trigger and the character aims and shoots. Raised to your eyes, it aims by itself, with the
  reticle on; that can be turned off in the menu.
- Bring your left hand to the gun and it takes hold of it. The first time with each gun, the character aims for a moment to do so. A
  long gun then points from one hand to the other. To let go, take the hand away; with the left grip pressed, it stays on.
- To reload by hand, take your left hand to your belt, close it with its grip, and bring it to the gun: the ammunition goes in, and the
  gun loads by itself in your hand, faster than in the game. The controller tells you when there is ammunition at the belt, when you
  have it and when it goes in. Circle always reloads as in the game, and in the menu you can leave it as the only way.
- For the knife, keep the left grip pressed and swing your right hand: whatever the blade touches on its way gets cut, and each swing is
  one cut. With your left hand at the belt and a gun that is not full, that grip is for ammunition: raise the hand for the knife. The
  right trigger gives the blow of the game, with its own arms.
- The flashlight goes on by itself where it is dark, as in the game, and a tap of the left trigger turns it on or off. On, it
  stays so until you tap again; off, until you get to another dark place. The
  character holds it as in REFramework, with the light on the side of the little finger: raise your hand to the height of the
  shoulder with that finger forwards, and it lights ahead. In the menu you can have it along your hand instead: it lights where
  the controller points.
  When it is not in the hand, the light goes where you look.
- Take a step in your room, and the character walks after you, up to the walls. The left stick walks to where you look.
- Throws, grabs and whatever the game does with its arms in a scene are still the game's. While it reloads with the button, the left
  hand is the game's too.
- When the headset loses sight of a hand, the game moves that arm until it is back.

The buttons follow the ones of [REFramework](https://github.com/praydog/REFramework), the VR mod of the PC. The menu lists
them too:

| Sense | |
|---|---|
| right trigger | shoot |
| right grip | aim |
| Circle | reload; by hand too, from the belt |
| right stick, pressed and let go | another kind of ammunition |
| left trigger, a tap | the flashlight |
| left trigger held, and the left stick | the directional buttons: weapons |
| left grip | L1, the knife, that cuts as you swing it, or a grenade, that the right trigger throws. At the belt, ammunition. Next to the gun, it holds it |
| Cross, Triangle | action, inventory |
| left stick, pressed | run |
| Options, pressed; held | pause; the map |
| both sticks together | the menu, as L3 and R3 |

In third person and in the game's menus, each button does what the game says of the one with the same name on a DualSense; the
right grip aims, and the right stick, pressed and pushed, is the directional buttons.

### The menu

In the menu, up and down move, left and right change, the cross chooses and the circle closes. What you choose stays for the
next time, in `/data/re2vr/menu.txt`.

| Menu | |
|---|---|
| Camera | first or third person |
| Eye height, Eyes forward | where the eyes of the character are, for the first person |
| Hands | yours, or the game's |
| Gun angle | how much higher or lower than your hand the gun points, if it does not feel right |
| Aim | by raising the gun to your eyes, or only with the button |
| Flashlight | as the character holds it, or along your hand |
| Reload | by hand and with Circle, or only with Circle |
| Walk towards | where you look, or the front |
| Smoothing | how much of the frames before stays in each one: normal, little or none. Less of it leaves less of a trail, and rougher edges |
| Picture | inside the game, or on the big screen |
| Centre the view | what you are looking at becomes the front |
| Fill the item box | guns, ammunition, knives, grenades and medicine to try, in the item box of the game, which all of its boxes share |
| Sense buttons | what each one does |

Filling the item box does not take anything out of it, and does not add again what is there or what you carry. If you save the
game afterwards, those things stay in it, except for the guns that the game gives as a prize for finishing it: if you have not
won them, it takes them away the next time that it loads.

### Ways of drawing

The four ways of drawing are there to be compared with the headset on. The picture goes away for a moment after each
change, and then blinks as many times as the number of the way:

| Way | |
|---|---|
| 1 | 90 frames per second, the whole picture at 90% of its size; the one it starts with |
| 2 | like 1, but frames are not blended with each other: rougher edges |
| 3 | 90 frames per second, drawn as the game does: half of the columns in each frame, the others from the frame before |
| 4 | 60 frames per second at 80%, each one seen twice; the headset turns off for a moment on the way in and out |

The ones that do not fit in the video memory are left out. If the graphics chip cannot keep the pace, the picture gets
smaller, down to 50%; if it has time left, it gets bigger the next time that the game comes back from a menu, up to 90%. If
something else keeps the game under 75 frames per second, it goes to way 4 by itself.

It turns ray tracing off, because the game does not stand it with two cameras, and some effects that do not go with two
eyes (motion blur, depth of field, film grain, lens distortion, volumetric light, reflections of what is on the screen).
It works until the game closes;
nothing stays on the console, except that the game may save ray tracing as off. The report is `/data/re2vr/re2vr.txt`.

## Build

    make PS5_PAYLOAD_SDK=/path/to/ps5-payload-sdk     # SPANISH=1 for Spanish messages
    make PS5_PAYLOAD_SDK=/path/to/ps5-payload-sdk test

Firmware 14.23 needs ps5-payload-sdk at commit `dfcd88c` or later. The test runs the same loader and module on a PC
against a simulated game and headset. Two more tests need files of your own copy of the game, which are not included:
`TDB=file make scene-test` checks the scene script against a copy of the game's type database, and
`GAME=directory make real-test` takes over the game's own functions (see `tests/real.h`).

`re2vrprobe.elf` only reads: which modules the running game has loaded, what the PS VR2 libraries export and how the
system classified the game. The report goes to `/data/re2vr/vr_<title id>.txt`, and `tools/exports.py` names the
exports in it.

## Credits and license

GPL-3.0-or-later. What is included from others is listed in [THIRD_PARTY.md](THIRD_PARTY.md). The PS VR2 groundwork this
project studies is
[AstroBotVR2](https://github.com/theghostonline1/AstroBotVR2) by theghostonline,
[VIVR](https://github.com/thenayr/vivr) by thenayr and
[botw-bettervr-ps5](https://github.com/Papyszoo/botw-bettervr-ps5) by Papyszoo. The PC reference for RE Engine in VR is
[REFramework](https://github.com/praydog/REFramework) by praydog.

Unofficial, not affiliated with Capcom or Sony. No game files are included; you need your own copy.
