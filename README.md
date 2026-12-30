# RE2R-PS5-VR

Resident Evil 2 (2019) in the PlayStation VR2 on a jailbroken PS5: single player, stereo 3D, head tracking.

> **Early work.** RE2 has been played from inside in the headset on a console, in 3D, with the head moving the view and at
> 90 frames per second, one for each refresh. Things no longer look double, except for a slight trail behind some edges,
> shadows and lights. Version 7 goes after that trail and adds the first person and a menu; it passes the simulator, but has
> not run on a console yet.

## Plan

| Stage | Goal | Status |
|---|---|---|
| 1 | A test picture in the headset from inside the game | works on a console (firmware 14.23) |
| 2 | The game's own picture on a large virtual screen | works on a console |
| 3 | One view per eye, and the head moving the camera | works on a console, at 90 frames per second |
| 4 | First person, a menu, comfort options | in version 7, not on a console yet |
| 5 | PS VR2 Sense controllers and motion aiming | |

The reasoning and the open questions are in [docs/DESIGN.md](docs/DESIGN.md).

## Use

While you play, `re2vr.elf` puts you inside RE2, behind the eyes of the character: each eye has its own camera and your head
moves both. When something grabs the character, you see it from outside until it gets free. In third person you are behind
the character, where the game has its camera. Menus, maps, films and loading go on a screen about four metres wide, three
metres away, that hangs in the room.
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

In the menu, up and down move, left and right change, the cross chooses and the circle closes. What you choose stays for the
next time, in `/data/re2vr/menu.txt`.

| Menu | |
|---|---|
| Camera | first or third person |
| Eye height, Eyes forward | where the eyes of the character are, for the first person |
| Smoothing | how much of the frames before stays in each one: normal, little or none. Less of it leaves less of a trail, and rougher edges |
| Picture | inside the game, or on the big screen |
| Centre the view | what you are looking at becomes the front |

The four ways of drawing are there to be compared with the headset on. The picture goes away for a moment after each
change, and then
blinks as many times as the number of the way:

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
