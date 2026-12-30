# RE2R-PS5-VR

Resident Evil 2 (2019) in the PlayStation VR2 on a jailbroken PS5: single player, stereo 3D, head tracking.

> **Early work.** A test picture has been seen in the headset on a console, sent from inside RE2. The game's own
> picture on a virtual screen is written and passes the simulator, but has not run on a console yet.

## Plan

| Stage | Goal | Status |
|---|---|---|
| 1 | A test picture in the headset from inside the game | works on a console (firmware 14.23) |
| 2 | The game's own picture on a large virtual screen | version 3, not run on a console yet |
| 3 | One view per eye, and the head moving the camera | |
| 4 | First person, menus and HUD, comfort options | |
| 5 | PS VR2 Sense controllers and motion aiming | |

The reasoning and the open questions are in [docs/DESIGN.md](docs/DESIGN.md).

## Use

`re2vr.elf` puts RE2 on a screen about four metres wide, three metres away, that hangs in the room. Only the build
`PPSA04288` with 80165 types is accepted. Turn HDR off and set the console to 60 Hz first.

1. With RE2 **closed**, send the payload.
2. Open RE2 when the notification asks for it, turn the headset on and stay in the main menu.
3. After a minute a notification says that the headset is starting. Put it on.

L3 and R3 pressed together bring the screen in front of you. Held for a second and a half, they change how the
headset reads the game's picture, in case it looks broken. It works until the game closes; nothing stays on the
console. The report is `/data/re2vr/re2vr.txt`.

## Build

    make PS5_PAYLOAD_SDK=/path/to/ps5-payload-sdk     # SPANISH=1 for Spanish messages
    make PS5_PAYLOAD_SDK=/path/to/ps5-payload-sdk test

Firmware 14.23 needs ps5-payload-sdk at commit `dfcd88c` or later. The test runs the same loader and module on a PC
against a simulated game and headset.

`re2vrprobe.elf` only reads: which modules the running game has loaded, what the PS VR2 libraries export and how the
system classified the game. The report goes to `/data/re2vr/vr_<title id>.txt`, and `tools/exports.py` names the
exports in it.

## Credits and license

GPL-3.0-or-later. The PS VR2 groundwork this project studies is
[AstroBotVR2](https://github.com/theghostonline1/AstroBotVR2) by theghostonline,
[VIVR](https://github.com/thenayr/vivr) by thenayr and
[botw-bettervr-ps5](https://github.com/Papyszoo/botw-bettervr-ps5) by Papyszoo. The PC reference for RE Engine in VR is
[REFramework](https://github.com/praydog/REFramework) by praydog.

Unofficial, not affiliated with Capcom or Sony. No game files are included; you need your own copy.
