# RE2R-PS5-VR

Resident Evil 2 (2019) in the PlayStation VR2 on a jailbroken PS5: single player, stereo 3D, head tracking.

> **Early work.** A test picture has been seen in the headset on a console, sent from inside RE2. The game's own
> picture, on a virtual screen and from inside with one camera per eye, is written and passes the simulator, but has
> not run on a console yet.

## Plan

| Stage | Goal | Status |
|---|---|---|
| 1 | A test picture in the headset from inside the game | works on a console (firmware 14.23) |
| 2 | The game's own picture on a large virtual screen | version 4, not run on a console yet |
| 3 | One view per eye, and the head moving the camera | version 4, not run on a console yet |
| 4 | First person, menus and HUD, comfort options | |
| 5 | PS VR2 Sense controllers and motion aiming | |

The reasoning and the open questions are in [docs/DESIGN.md](docs/DESIGN.md).

## Use

While you play, `re2vr.elf` puts you inside RE2, behind the character: each eye has its own camera and your head moves
both. Menus, maps, films and loading go on a screen about four metres wide, three metres away, that hangs in the room.
The TV shows both eyes side by side meanwhile. Only the build `PPSA04288` with 80165 types is accepted. Turn HDR off and
set the console to 60 Hz first.

1. With RE2 **closed**, send the payload.
2. Open RE2 when the notification asks for it, turn the headset on and stay in the main menu.
3. After a minute a notification says that the headset is starting. Put it on, and load a game.

| L3 and R3 together | |
|---|---|
| pressed | centre the view |
| held for a second and a half | out to the big screen, or back in |
| held with R1 | if the picture swims when the head turns: which frame's head goes with each picture (three choices) |
| held with L1 | if the picture looks broken: another way of reading it |

It turns ray tracing off, because the game does not stand it with two cameras, and some effects that do not go with two
eyes (motion blur, depth of field, film grain, lens distortion, volumetric light). It works until the game closes;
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

GPL-3.0-or-later. What is included from others is listed in [THIRD_PARTY.md](THIRD_PARTY.md). The PS VR2 groundwork this project studies is
[AstroBotVR2](https://github.com/theghostonline1/AstroBotVR2) by theghostonline,
[VIVR](https://github.com/thenayr/vivr) by thenayr and
[botw-bettervr-ps5](https://github.com/Papyszoo/botw-bettervr-ps5) by Papyszoo. The PC reference for RE Engine in VR is
[REFramework](https://github.com/praydog/REFramework) by praydog.

Unofficial, not affiliated with Capcom or Sony. No game files are included; you need your own copy.
