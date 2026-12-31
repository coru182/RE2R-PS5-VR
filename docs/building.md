# Building and testing

## The payload

Needs Linux (or WSL), GNU Make, Python 3, clang 18 with lld, and [ps5-payload-sdk](https://github.com/ps5-payload-dev/sdk). Firmware 14.23 needs commit `dfcd88c` of the SDK or a later one.

```sh
git clone https://github.com/ps5-payload-dev/sdk
make -C sdk DESTDIR=/opt/ps5-payload-sdk install

make PS5_PAYLOAD_SDK=/opt/ps5-payload-sdk
nc -w 3 <console-ip> 9021 < re2vr.elf
```

| Payload | Purpose |
|---|---|
| `re2vr.elf` | The mod |
| `re2vrprobe.elf` | Only reads: which modules the running game has loaded, what the PS VR2 libraries export and how the system classified the game. It writes `/data/re2vr/vr_<title id>.txt`, and `tools/exports.py` names the exports in it |

## Tests without a console or the game

```sh
make PS5_PAYLOAD_SDK=/opt/ps5-payload-sdk test
```

It runs the same loader, headset module and script core that go to the console against a simulated game and headset, once for each of the 24 ways in which a run can go: the normal ones, a headset that is off or taken away, a game that is too slow, one that crashes, closes or is another build, libraries that refuse, memory that is missing. Each run checks how the game is left. `sh tests/run.sh hands slow` runs only those.

## Tests with your own copy of the game

They need data of the game that is not included and must not be shared:

| Command | What it needs | What it does |
|---|---|---|
| `TDB=file make scene-test` | A copy of the game's type database, taken while it runs | The scripts, with the game's real types and an engine made of stand-ins: cameras, menu, hands, every kind of gun, how what goes into them is held, where they are put away, the flashlight with each one of them, and the sight of one, with a model made for the tests. Ten parts, less than a minute each |
| `GAME=directory make real-test` | The decrypted executable, in parts (see `tests/real.h`) | Hooks the game's own functions and runs them |

## Another build of the game

The addresses are in `src/game.h`, found by static analysis, and [DESIGN.md](DESIGN.md) says how each one is used. The loader checks the type database, its counts and the start of the functions it changes before it writes anything. Never bypass that check: a wrong address crashes the game.
