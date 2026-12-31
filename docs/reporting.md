# Reporting a problem

This alpha is out to find what fails. A report that says *when* it happened and carries the file of that run is usually enough to find why.

## While you play

As soon as something odd happens, tap **L3 + R3**, open **Something is wrong?** and choose **Mark this moment**. The report then keeps how everything was right there: where the character is, the gun and its parts, both hands, the camera and the times of the picture. Mark as many moments as you want.

## Afterwards

1. **Close the game**, for the report to be whole.
2. Copy `/data/re2vr/re2vr.txt` from the console, over FTP or with a file manager. If you have opened the game again since, that run is in `re2vr_prev.txt`.
3. [Open an issue](../../../issues/new/choose), say what happened and attach the file. A video or a picture helps a lot: the console's own captures work while you are in the headset.

If the game crashed there is nothing else to do: the report says where.

## What the report has

It is plain text, so you can read it before sending it:

- The firmware, which build of the game it is, and what the loader checked and changed
- The pace of the picture: frames per second, times of the graphics chip, each stutter with what took long
- Which camera, menu and guns were in use, what the hands took and let go of, how each gun was loaded, each shot with where it left from
- What is chosen in the menu of the mod
- With *Sharper where you look* on, how many times the headset saw both eyes, and the last place where they looked, in degrees
- The distance between the lenses of the headset, what the console sends to the TV (size, refresh rate, HDR or not), and the lines of the console's own log that are about the headset and the video output

## What it does not have

No names, accounts, e-mail addresses, network addresses or serial numbers. From the log of the console, only the lines about the headset and the video output pass, and among those, none that mentions a user, a device number or which TV it is. The filter is `fit_to_share` in [`src/loader.c`](../src/loader.c), and the tests cover it.

Please do not attach game files.

## What helps most right now

- Version 01.000.003 of the game: whether it starts at all. If it does not, the file says which part of the game is not as expected, and that is all that is needed to go on
- Other consoles: the standard PS5, and firmware other than 14.23
- Claire, and the other characters
- Every area past the hall of the police station, bosses, the sewers, the lab
- How each gun loads part by part: which one feels wrong, and in which step
- Whether every gun stays still in your hand with the flashlight on, and lights where it points with both hands on it: which one does not
- Whether you can see well through the sight of the LE 5, and whether the shots go to its red mark
- Whether turning at once, or anything else, makes you dizzy
