# How it works

RE2 has no VR mode on PS5, and a flat game is not allowed to use the headset. This page explains how a payload gives it both, while the game runs and without touching its files. The details, with the addresses and what went wrong on the way, are in the [design notes](DESIGN.md).

```mermaid
flowchart LR
  subgraph P["Payload process"]
    L["loader.c"]
  end
  subgraph G["Game process"]
    B["bridge.S<br/>called once per frame"] --> V["Headset's module<br/>vr.c, headset.c, pace.c, hands.c"]
    B --> C["Script core<br/>core/, Lua 5.4"]
    C --> S["Scripts<br/>scene, menu, hands, reload, holster"]
    S <--> E["RE Engine"]
    V <--> H["libSceHmd2<br/>libSceVrTracker2"]
    V <-- "where the head and the hands are,<br/>which picture is of which head" --> C
  end
  L -- "marks, memory, copies, hooks" --> G
  G -- "what both parts say" --> L
  L <--> D["/data/re2vr"]
```

## 1. Before the game starts

The headset's libraries refuse a process that the system does not know as a PS VR2 title. The payload goes first, waits for the game to be opened and changes that one attribute in the kernel's record of the process. The record is found by its contents, and it goes away with the process.

At the same moment it makes the game leave memory for the headset. The renderer takes all the direct memory that is free when it starts, so it is told that there are 256 MB less.

## 2. Getting in

As soon as the game draws, the loader checks that it is the build that was analysed: its type database, its counts, the start of each function that is going to change and the format of its picture. If anything differs it leaves without writing.

Then a small stub goes into unused space at the end of the game's code, and a function that runs once per frame jumps to it. Through it, the *game* asks for memory with its own functions. Two parts are copied there, read back, compared and made executable: one for the headset and one for the scripts.

## 3. Two cameras in one frame

RE Engine can draw several cameras in one frame. The game's own one gets the left half of the picture, and a second one, made by the scripts, the right half. Just before the scene is drawn both go to where the eyes of the player are, and right after it the game's camera goes back, so the game never notices.

An eye sees more to its own side than to the other. No camera of the game can be told that, so the function that builds the projection is taken over, for those two cameras only. Something similar happens to mirrors, to what blends each frame with the ones before, and to the interface, that hangs in the scene where the game's camera would have it.

## 4. Pace

The headset shows 90 pictures per second. The game is slowed down or let go so that each of its pictures is ready just before a refresh, and each one is sent with the head that it was drawn for: the system corrects what the head has turned since. When a frame takes too long, the picture before stays for one more refresh and the pace picks up on the next one.

If the graphics chip does not keep up, the picture gets smaller, a bit at a time, down to half.

## 5. Hands

The tracker says where both controllers are. In first person, between what the game says of its character and the drawing of the frame, the scripts move the bones of both arms so that the hands end where the player's are. The gun hangs from the hand as the game hangs it, so each one is held as its animators meant.

RE2 decides where a shot goes before all that, with its own camera. What it asks the gun at that moment is answered with where the gun is seen, so that bullets, flashes and the reticle come from there.

The rest of the time the game does not know: it moves the character, plays its animations and gets the arms back after each frame.

## 6. Reloading

All the guns of the game name their parts the same way: slide, trigger, magazine. Where each part goes, and when, is in the animation that the game plays when the character reloads. The scripts read those animations a few samples per frame, the first time that each gun is in the hand, and from then on move the parts with the hand of the player. The bullets go in with the game's own function, so what it counts is what there is, and with none left there is nothing to take from the belt.

The animation of the character that goes with that one says how they have a shell in the hand, and that is how you have it. A gun has only one magazine: for the new one to be in your hand while the old one is still in its place, or falls, there is a second copy of the gun of which only the magazine is seen.

## 7. Safety

- Nothing on the disk of the game changes. Closing it removes everything.
- Every write checks what was there first.
- If the scripts fail, the big screen stays. If the hands fail, the arms are the game's again. If the menu fails, the buttons still change the camera.
- If the game crashes, a handler writes down where before it goes.
- The code of an encrypted game is never read from memory: that can hang a console.
