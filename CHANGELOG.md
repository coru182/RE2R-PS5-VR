# Changelog

The version is the one that `re2vr.elf` shows when it starts. The builds before the first public version go by their number.

## 0.1.1-alpha

Build 19. Confirmed on console:

- **The flashlight lights what is ahead.** It was pointed backwards: the hand that had it was very bright, and little else was
- **A gun that you take out is in your hand at once**, from where you put it away and with the directional buttons. It used to follow the character while they took it from their back, and long guns came out crooked

Not yet confirmed:

- **Sharper where you look**, a new option of the menu, in *View*. The headset follows your eyes, and the picture is sharper right there. It is off until you choose it, and only then are your eyes looked at. *With a lens* shows where the mod believes that you look. The headset has to have eye tracking enabled in the console's settings, and adjusted for you
- **RE2 version 01.000.003** (80240 types), with the same file. Nobody has tried it on a console yet. What the mod needs of the game's engine is somewhere else in that version: it finds it by itself and checks it whole, and with anything not as expected it says so, does not start and the game goes on as usual. With 80165 types it uses the same places as always
- **A gun is always held in the same way, with the flashlight on too.** The character carries a long gun at their side then, and it went there in your hand
- **With your left hand at the gun, or on its way there with something to load, the flashlight lights where the gun points.** Its light comes out along the barrel, with any gun
- The flashlight stays still in your left hand while you aim with a long gun, and nothing that the character does puts out its light
- The flashlight goes on and off by itself without the character's own animation, which moved the gun in your hand. It takes a third of a second of darkness to go on and a second of light to go off, so the edge of a dark place is not a flicker
- **A clear view through the sight of the LE 5**, and a small red mark in it shows where the shot goes. In the game its glass is tinted, and little can be seen through it: it is out of the model while the mod is there

## 0.1.0-alpha

Build 15, the first public version. Confirmed on console, except where the version above corrects it:

- **Reloading part by part**, each kind of gun in its own way: take the magazine out, take another one from your belt, pull the slide; load shells one by one and pump after each shot; open, fill and close what opens. The parts and how far they go come from the game's own animations. The two ways of before are still in the menu
- **A quick reload**: take the new magazine from your belt first, and on the way to the gun press Circle. The old one falls and the new one goes in; both are seen meanwhile
- *Only by hand*, a new way of reloading: Circle is the button of the magazine, and it falls out
- **Guns are put away on your body**: a short one at your right hip, a long one over your right shoulder, with the right grip. There, and in the same way, you take them out
- With no ammunition left there is nothing to take from the belt. There were magazines for ever
- One shell each time that the hand goes to the belt, and it leaves the hand when it goes into the gun
- The left hand has magazines, shells and slides inside of the fist. They were turned, and next to it. A shell is held as the character has it when they load the gun
- Rocket launchers shoot where they point. They shot at one fixed place
- The left hand no longer spins while a shotgun is pumped
- HDR can stay on in the console: while the mod is there, the game does not use it

Not yet confirmed:

- The slide is taken where the hand is, between its middle and its back end
- The left hand takes hold of a gun once it rests on it, and not when it goes by to load it
- The free left hand, the one with the knife and the one with the flashlight are turned as the player's: the side of the thumb was measured wrong
- The knife no longer goes away when a hand is lost for a moment or the grip slips
- The cross of the weapons comes in the middle of where you look, and stays there
- 120 Hz can stay on in the console too
- Turning at once, 30 or 45 degrees with each push
- Crosshair on or off, strength of the vibration, and a sharper picture (the contrast adaptive sharpening that the game's renderer already has)
- The menu has groups, a page on how to reload each kind of gun, and is in English or Spanish, as the game is or as you choose. One file for both
- *Debug messages* in the menu: with *No*, the notifications only say what fails or what you ask for. Every one says which build it is, and so does the menu
- Messages in the headset when a gun is not ready and what it needs
- After a stutter the pace is back on the next picture, instead of half a second later
- *Something is wrong?* in the menu marks the moment in the report. The report of the run before is kept, and nothing in it says who you are

## 11

Confirmed on console, except where the version above corrects it.

- Guns are upright from the first frame, and their flash comes out of the barrel
- Reloading from the belt
- A knife that cuts when you swing it
- The flashlight goes on and off at once, and no longer goes away after a pause

## 10

Confirmed on console.

- Shots leave from the gun in your hand and go where it points
- Pause, map and inventory come where you are looking
- The flashlight is held as the character holds it. Along the hand is an option
- The menu can fill the item box with things to try

## 9

Confirmed on console.

- The gun is upright in the hand and shoots
- Buttons as in REFramework, and one for the flashlight
- The left hand takes hold of the gun by itself

## 8

- The PS VR2 Sense controllers: arms, hands and gun. Position of the head as well as its turn

## 7

Confirmed on console.

- First person, and a menu with L3 + R3 made with the game's own interface
- Less blending with the frames before, no screen-space reflections

## 6

Confirmed on console.

- 90 pictures per second, one for each refresh of the headset. The trail behind what moves almost went away
- Starts by itself a few seconds after the game does

## 1 to 5

- A test picture in the headset, the game on a big screen, one camera for each eye with the head moving both, and five ways of drawing compared with the headset on
