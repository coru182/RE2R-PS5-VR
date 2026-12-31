<p align="center">
  <img src="docs/images/banner.jpg" alt="RE2R PS5 VR: your head, your hands, Raccoon City">
</p>

<p align="center">
  <b>Resident Evil 2 (2019) from the inside, in the PlayStation VR2, running natively on PS5.</b><br>
  First or third person, 90 frames per second, with your head and your hands. No PC in the middle.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-b3262b"></a>
  <img alt="Platform: PS5 and PS VR2" src="https://img.shields.io/badge/platform-PS5%20%2B%20PS%20VR2-2b2d33">
  <img alt="Firmware tested: 14.23" src="https://img.shields.io/badge/firmware%20tested-14.23-2b2d33">
  <img alt="Status: public alpha" src="https://img.shields.io/badge/status-public%20alpha-c98a1b">
</p>

<p align="center">
  <a href="#getting-started">Getting started</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#reloading">Reloading</a> ·
  <a href="docs/reporting.md">Report a problem</a> ·
  <a href="docs/how-it-works.md">How it works</a> ·
  <a href="docs/building.md">Building</a> ·
  <a href="README.es.md">Español</a>
</p>

---

The police station was always meant to be walked through with a flashlight in one hand. This puts you there: the game draws one view for each eye, your head is the camera, and with the PS VR2 Sense controllers the arms of the character are yours. You aim by aiming, hold a shotgun with both hands, and when the magazine runs out you take it out, put another one in and pull the slide.

<p align="center">
  <img src="docs/images/weapons.webp" width="800" alt="What one eye sees in the hall of the police station: a pistol drawn from the hip and loaded in a hurry, a submachine gun held with both hands and loaded, a shotgun, and the flamethrower">
  <br><sub>What the right eye sees. Captured on a PS5 Pro. Brightness raised for readability.</sub>
</p>

> [!IMPORTANT]
> **This is an alpha, and it is out to collect reports.** It is played and made on a single console, mostly in the hall of the police station; nobody has gone through the campaign with it yet. Use a save you can afford to lose, and [tell what does not work](docs/reporting.md).

## Features

- **Two real cameras**, one for each eye, at 90 frames per second: one new picture for each refresh of the headset
- **First person or third person**, changed from the menu at any moment
- **Your whole head**: turn, lean, crouch, take a step. The character walks after you
- **Your hands** with the Sense controllers: arms, fingers, guns and flashlight go where your hands go, and shots go where the gun points
- **Guns held with both hands**: rest the left one on it and it takes hold
- **Reloading part by part**, each kind of gun in its own way: magazines and slides, shells one by one, pumps, cylinders. Or straight from the belt, or with the button
- **Guns put away on your body**: a short one at your right hip, a long one over your right shoulder, and out of there again
- **A sight to look through**: the one of the LE 5 submachine gun is clear here, with a red mark where the shot goes
- **A flashlight that follows you**: in your left hand, or on the gun while both hands hold it. In the dark it goes on by itself
- **A knife that cuts when you swing it**
- **Sharper where you look**, if you choose it: the headset follows your eyes and the picture is sharper right there
- **Comfort**: turning in steps, eye height, crosshair on or off, smoothing, sharpness, vibration
- **A menu inside the headset**, drawn with the game's own interface, in English and Spanish. It also says what each button does and how each gun is loaded
- **Menus, maps and films on a big screen** that hangs where you are looking
- **Memory only**: no game file is modified; closing the game removes everything
- **A report for each run**, without names or accounts, that says what happened if something goes wrong

<table>
  <tr>
    <td><img src="docs/images/flashlight.jpg" alt="The flashlight in the left hand and a magnum in the right one"></td>
    <td><img src="docs/images/two-hands.jpg" alt="A shotgun held with both hands"></td>
  </tr>
  <tr>
    <td><img src="docs/images/police-station.jpg" alt="A submachine gun over the seal of the Raccoon City police"></td>
    <td><img src="docs/images/flamethrower.jpg" alt="The flamethrower in the hall of the police station"></td>
  </tr>
</table>

## Status

| Area | State |
|---|---|
| Picture in the headset: 3D, 90 frames per second | Works on console |
| First and third person, position and turn of the head | Works on console |
| Sense controllers: arms, buttons, aiming, shooting, holding with both hands | Works on console |
| Flashlight in the hand | Works on console |
| Flashlight on the gun, with both hands on it | New in this release, not yet confirmed on console |
| Looking through the sight of the LE 5 | New in this release, not yet confirmed on console |
| Sharper where you look | New in this release, not yet tried on a console |
| Menu, item box filled with things to try | Works on console |
| Reloading from the belt | Works on console |
| HDR and 120 Hz left on in the console | HDR: works on console. 120 Hz: not yet confirmed |
| Knife by swinging it | Works on console. It went away in some positions: corrected since, not yet confirmed |
| Reloading part by part | Works on console with a pistol, the magnum, a submachine gun and the shotgun. Revolvers, grenade launcher, flamethrower and spark shot: not yet confirmed |
| How the left hand holds magazines, shells and slides | Works on console |
| Reloading only by hand, with Circle as the button of the magazine | Works on console |
| The new magazine in your hand before the old one is out, one shell each time, nothing at the belt without ammunition | Works on console |
| Guns put away at the hip or over the shoulder | Works on console. With the flashlight on, long guns came out crooked: corrected in this release, not yet confirmed |
| Rocket launchers, pump shotguns with both hands | Work on console |
| Turning in steps, crosshair off, vibration, sharpness, choosing the language | Not yet confirmed on console |
| Throwing grenades, breaking free, scenes | With the game's own arms and animations |
| Playing as anyone other than Leon | Untested |
| Version 01.000.003 of the game | New in this release, not yet tried on a console |
| Standard PS5 | Untested. The picture gets smaller by itself if the graphics chip does not keep up |
| Firmware other than 14.23 | Untested |
| Other areas, bosses, long sessions | Untested |
| Playing left-handed | Not supported yet: the gun goes in the right hand |

## Requirements

| | |
|---|---|
| **Console** | A PS5 that can already run ELF payloads. Tested on a PS5 Pro with firmware 14.23 |
| **Headset** | PlayStation VR2. The Sense controllers are optional: without them you aim with the DualSense |
| **Game** | Resident Evil 2, PS5 version, `PPSA04288`, in one of the two builds below. With any other one it says so and leaves the game alone |
| **Screen** | Any. HDR, 120 Hz and VRR can stay on in the console. While the mod is there, the game does not use the first two |

The builds of the game are told apart by the number of types in their type database:

| Build | State |
|---|---|
| **80165 types** | Works on console. Every result under [Status](#status) comes from this one |
| **80240 types** (version 01.000.003) | New in this release, not yet tried on a console. The mod finds by itself most of what it needs of this one, and checks it before it changes anything. If a part is not as expected, it says so and the game goes on as usual. If you have it, [please tell how it went](../../issues/new/choose) |

## Getting started

1. **Get the payload.** Take `re2vr.elf` from [Releases](../../releases), or [build it](docs/building.md).
2. **With the game closed**, send `re2vr.elf` to your ELF loader, usually on port 9021:
   ```sh
   nc -w 3 <console-ip> 9021 < re2vr.elf
   ```
3. **When the notification asks for it**, turn the headset on and open the game. You have three minutes.
4. The headset starts by itself a few seconds after the game's first pictures. **Put it on** and load a save.
5. **Turn both Sense controllers on** with their PS buttons, and leave the DualSense aside.

Repeat steps 2 to 5 each time you start the game. The TV shows both eyes meanwhile.

To try things without playing for hours, open the menu with **L3 + R3** and choose **Fill the item box**: guns, ammunition, knives, grenades and medicine, in any item box of the game.

## Controls

They follow the ones of [REFramework](https://github.com/praydog/REFramework), the VR mod of the PC. The menu lists them too.

| Sense | In first person |
|---|---|
| **Right trigger** | Shoot. The gun is always ready: there is no need to aim first |
| **Right grip** | Aim. Raising the gun to your eyes does it too. At your right hip or over your right shoulder, [put the gun away](#putting-guns-away) or take it out |
| **Left hand on the gun** | Rest it there, and it takes hold. With the left grip it does so at once, and does not let go |
| **The sight of the LE 5** | Raise the gun to your eye and look through its sight: a small red mark shows where the shot goes |
| **Left grip** | At the gun or at your belt, to [reload](#reloading). With the hand up, the knife, that cuts when you swing your right hand, or a grenade, that the right trigger throws |
| **Left trigger**, a tap | Flashlight. In the dark it also goes on by itself. While your left hand is at the gun, its light comes out along the barrel |
| **Left trigger** held + **left stick** | The directional buttons: change weapon |
| **Left stick** / pressed | Walk to where you look / run |
| **Right stick** / pressed | Turn / another kind of ammunition |
| **Circle** | Reload, as in the game. With a new magazine in your left hand, or if you chose to do it [only by hand](#reloading), the one in the gun falls out |
| **Cross** / **Triangle** | Action / inventory |
| **Options** / held | Pause / map |
| **L3 + R3**, a tap | The menu of the mod. In the game's own menus, it centres the view |
| **L3 + R3**, held for a second and a half | Out to a big screen, and back in |

In third person, or with the DualSense, each button does what it does in the game.

## Reloading

With your left hand and its grip. **Reload** in the menu says how:

| Option | What it does |
|---|---|
| *By hand or with Circle* | The default. Part by part, as below; Circle does all of it by itself, as in the game |
| *Only by hand* | Part by part too, and Circle is the button of the magazine: it falls out. What opens is opened and closed with it |
| *From the belt* | Only take the ammunition to the gun; the character does the rest |
| *Only with Circle* | As in the game |

| Gun | How |
|---|---|
| **Pistols, submachine guns** | 1. Grip at the butt, or at the magazine: it comes out and falls<br>2. Grip at your belt: there is another one in your hand. Take it to the gun<br>3. If the gun was empty, take the slide with the grip, pull it back and let it go |
| **Shotguns** | Grip at your belt and take the shell to the gun, one each time. After each shot, pump: with your left hand on the pump, back and forwards |
| **Revolvers, grenade launcher** | 1. Grip in the middle of the gun: it opens<br>2. Grip at your belt, and take the rounds to it<br>3. Grip again, or a flick of the wrist: it closes |
| **Flamethrower, spark shot** | As a magazine, without a slide: the tank comes out and another one goes in |
| **The rest** | Grip at your belt, and take the ammunition to the gun |

**In a hurry**, take the new magazine first: grip at your belt, and on the way to the gun press **Circle**. The old one falls and the new one goes in. A revolver or a grenade launcher opens with it, and the rounds go in.

As in a real gun, the slide is only needed when nothing was left in the chamber. A magazine that you take out does not lose its bullets. With no ammunition left there is nothing at your belt, except to put back the magazine that you have just taken out. The controllers vibrate when something is within reach, and a message says what is missing if you pull the trigger of a gun that is not ready. While a gun waits to be loaded, the left hand does not take hold of it by itself.

## Putting guns away

With your right hand and its grip, and without looking: the controller vibrates when it is there.

| Place | What goes there |
|---|---|
| **Your right hip**, opposite the ammunition | Pistols, revolvers, magnum |
| **Over your right shoulder** | Shotguns, submachine guns, launchers |

With the gun in your hand, the grip leaves it there. With nothing, or with one of the other kind, it takes out the last one that you had. It is the game that changes the gun, as with the directional buttons. **Put the gun away** in the menu turns it off.

## The menu

Tap **L3 + R3** while you play. Up and down move, left and right change, **Cross** chooses, **Circle** closes. What you choose is kept. At the top it says which version and build it is, and so does every notification.

| Page | What is there |
|---|---|
| **Camera**, **Picture**, **Centre the view** | First or third person; inside the game or on a big screen; what you are looking at becomes the front |
| **View** | Eye height, eyes forward, smoothing (less of it, less of a trail), sharpness, sharper [where you look](#sharper-where-you-look), crosshair |
| **Movement** | Turning: smooth, or 30 or 45 degrees at once. Walking to where you look, or to the front |
| **Hands and guns** | Hands on or off, reload, put the gun away, how it aims, angle of the gun, flashlight, vibration |
| **Sense buttons**, **How to reload** | The tables above, in the headset |
| **Fill the item box** | Things to try. If you save the game afterwards, they stay in it |
| **Something is wrong?** | Marks the moment in the report, and says how to send it |
| **Debug messages** | *No*: the notifications only say what fails, or what you ask for |
| **Language / Idioma** | English or Spanish. The first time, the one of the game |

### Sharper where you look

The game draws the picture at 90% of its size and then makes it bigger and sharper, all of it the same. With this option the part that you look at is made sharper than the rest, and it follows your eyes. It is still the picture that the game drew: there is no more detail in it, it is seen better.

1. In the console: **Settings**, **Accessories**, **PlayStation VR2**, **Eye Tracking**. *Enable Eye Tracking*, and *Adjust Eye Tracking* once with the headset on.
2. In the game, tap **L3 + R3**, **View**, **Sharper where you look**.
3. *With a lens, to try it* makes what you look at bigger. If the lens is somewhere else, adjust the eye tracking again. Then choose *Yes* or *Yes, more*.

Your eyes are looked at only while the option is on. Where they look is used for the next picture and not kept: the report says how many times both were seen, and the last place.

## Troubleshooting

Each run writes `/data/re2vr/re2vr.txt`; the one before stays in `re2vr_prev.txt`. [How to report a problem](docs/reporting.md).

| Message or problem | What to do |
|---|---|
| *RE2 is already open* | Close it. The payload goes first, from the home screen |
| *This is not the RE2 build that was analysed* | It is none of the [supported builds](#requirements). Nothing was changed |
| *This RE2 is newer than the one that was analysed, and a part of it is not as expected* | Nothing was changed. [Please report it](../../issues/new/choose) with the file: it says which part it was, and that is what is needed to support it |
| *RE2 already has another mod loaded* | Close the game and start it with this one alone |
| *The console did not give the headset to the game* | Close the game and repeat once. If it happens again, turn HDR and 120 Hz off in the console's settings (Screen and Video), and please report it |
| *No headset turned on* / *Turn the headset on* | Turn it on before opening the game. If it already was, close the game and start again |
| *RE2 left no memory for the headset* | Close it and repeat once |
| *Ray tracing could not be turned off* | Turn it off in the game: Options, Graphics |
| *Could not take you inside the game* | It stays on the big screen. Please report it |
| The hands are not yours | Turn on both Sense controllers. They only work in first person |
| The gun points higher or lower than your hand | Menu, Hands and guns, Gun angle |
| You cannot see well through the sight of the LE 5 | Please report it: the file says how the model of the gun is made |
| A gun is crooked in your hand, or the flashlight gives no light | Please report which gun it is: the file says how each one goes in the hand |
| *The headset does not see your eyes* | The middle of the view is sharper meanwhile. See [how to turn eye tracking on](#sharper-where-you-look) |
| *The picture cannot be sharper where you look* | The rest goes on as always. Please report it: the file says why |
| You see the inside of the neck or of the clothes | Menu, View, Eyes forward |
| A trail behind what moves | Menu, View, Smoothing: *Little* |
| The picture swims when you turn your head | Hold L3 + R3 with **R1**: another choice of three |
| *RE2 crashed* | Attach the report to [an issue](../../issues/new/choose) |

While it works, the mod turns off ray tracing and the effects that do not go with two eyes: motion blur, depth of field, film grain, lens distortion, volumetric light and screen-space reflections.

## Repository layout

| Path | Contents |
|---|---|
| `src/` | The loader and the headset's module: pictures, head, hands and pace |
| `core/` | Lua inside the game, and the scripts: cameras, menu, hands, reloading, the sight, holsters |
| `tests/` | A simulated game and headset, and what is tested with them on a PC |
| `docs/` | [How it works](docs/how-it-works.md), the [design notes](docs/DESIGN.md), [building](docs/building.md) |
| `probe/`, `tools/` | A payload that only reads, to study the headset's libraries |
| `third_party/lua/` | Lua 5.4.7 |

## Credits

- **praydog** and contributors, for [REFramework](https://github.com/praydog/REFramework): what RE Engine needs in VR, and controls worth copying
- **theghostonline**, for [AstroBotVR2](https://github.com/theghostonline1/AstroBotVR2); **thenayr**, for [VIVR](https://github.com/thenayr/vivr), which had the idea of making the picture sharper where the player looks; and **Papyszoo**, for [botw-bettervr-ps5](https://github.com/Papyszoo/botw-bettervr-ps5): the groundwork on the PS VR2 that this project studied
- **glvckoma**, for the addresses of version 01.000.003 that the scripts need, and **JhoanMancilla**, for checking them on another console: both for [RE2R-PS5-COOP](https://github.com/coru182/re2r-ps5-coop/issues/1)
- **John Törnblom** and contributors, for [ps5-payload-sdk](https://github.com/ps5-payload-dev/sdk)
- **Lua.org, PUC-Rio**, for [Lua](https://www.lua.org/)

## License

[GPL-3.0-or-later](LICENSE). Third-party components keep their own licenses, listed in [THIRD_PARTY.md](THIRD_PARTY.md).

Unofficial fan project, not affiliated with or endorsed by Capcom or Sony Interactive Entertainment. Resident Evil is a trademark of Capcom. No game files are included: you need your own copy. Screenshots belong to their respective owners. Use at your own risk.
