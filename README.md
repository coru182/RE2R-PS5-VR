# RE2R-PS5-VR

Resident Evil 2 (2019) in the PlayStation VR2 on a jailbroken PS5: single player, stereo 3D, head tracking.

> **Early work.** Nothing here has shown a picture in the headset yet. The test picture has run once on a
> console: the headset opened, but the game had left no memory for it.

## Plan

| Stage | Goal | Status |
|---|---|---|
| 0 | Survey: headset library, its exports and the game's classification on the console's firmware | probe ready, not run yet |
| 1 | A test picture in the headset from inside the game | the headset opens; version 2 makes room in memory, not run on a console yet |
| 2 | The game's own picture on a large virtual screen | |
| 3 | One view per eye, and the head moving the camera | |
| 4 | First person, menus and HUD, comfort options | |
| 5 | PS VR2 Sense controllers and motion aiming | |

The reasoning and the open questions are in [docs/DESIGN.md](docs/DESIGN.md).

## Probe

`re2vrprobe.elf` reads which modules the running game has loaded, what the PS VR2 libraries export and how the system
classified the game. It never reads code and never writes to the game or the system. The report goes to
`/data/re2vr/vr_<title id>.txt`.

    make PS5_PAYLOAD_SDK=/path/to/ps5-payload-sdk     # SPANISH=1 for Spanish messages
    python3 tools/exports.py vr_PPSAxxxxx.txt         # names the exports in a report

Firmware 14.23 needs ps5-payload-sdk at commit `dfcd88c` or later.

## Test picture

`re2vr1.elf` shows a test picture on the PS VR2 for 30 seconds from inside RE2 and then removes itself. Only the build
`PPSA04288` with 80165 types is accepted. Turn HDR off and set the console to 60 Hz first.

1. With RE2 **closed**, send the payload.
2. Open RE2 when the notification asks for it, turn the headset on and stay in the main menu.
3. After a minute the test starts. The report is `/data/re2vr/re2vr1.txt`.

`make test` runs it on a PC against a simulated game and headset (needs the SDK and a C compiler).

## Credits and license

GPL-3.0-or-later. The PS VR2 groundwork this project studies is
[AstroBotVR2](https://github.com/theghostonline1/AstroBotVR2) by theghostonline,
[VIVR](https://github.com/thenayr/vivr) by thenayr and
[botw-bettervr-ps5](https://github.com/Papyszoo/botw-bettervr-ps5) by Papyszoo. The PC reference for RE Engine in VR is
[REFramework](https://github.com/praydog/REFramework) by praydog.

Unofficial, not affiliated with Capcom or Sony. No game files are included; you need your own copy.
