#!/bin/sh
# Every way it can end, with the exit code and the state the game has to be left in. With names: only those.
rm -rf build/out; mkdir -p build/out
back="mistakes 0, game alive 1, code restored 1"
clean="$back, direct memory left 0, headset off 1"
own="the game's limits: its own"
only=" $* "
run() { # mode, exit code, what has to be in the output. kept: what the menu wrote down another time
    case "$only" in "  " | *" $1 "*) ;; *) return ;; esac
    out=build/out/$1; mkdir -p "$out"; mode=$1; want=$2; shift 2
    echo "the report of another run" > "$out/re2vr.txt"
    if [ -n "$kept" ]; then echo "$kept" > "$out/menu.txt"; fi
    MODE=$mode OUT=$out timeout 90 build/sim > "$out/log.txt" 2>&1
    code=$?; ok=1
    [ $code -eq "$want" ] || ok=0
    for text; do grep -q "$text" "$out/log.txt" || { ok=0; echo "$mode: not there: $text"; }; done
    if grep -q "another run" "$out/re2vr.txt"; then [ "$mode" = open ] || ok=0; else [ "$mode" != open ] || ok=0; fi
    if grep -qs "another run" "$out/re2vr_prev.txt"; then [ "$mode" != open ] || ok=0; else [ "$mode" = open ] || { ok=0; echo "$mode: the report before is lost"; }; fi
    if [ $ok = 1 ]; then echo "ok    $mode"; else echo "WRONG $mode (exit $code)"; tail -7 "$out/log.txt"; touch build/out/failed; fi
}
# closed by the player: at the start, with the sticks and when the room changes, the screen is placed
run ok 10 "mistakes 0" "^.notice. re2vr 0.1.1-alpha build [0-9]*: RE2 found" "^.notice. re2vr 0.1.1-alpha build [0-9]*: The headset is starting" "^.notice. re2vr 0.1.1-alpha build [0-9]*: RE2 is in the headset" "^.notice. re2vr 0.1.1-alpha build [0-9]*: RE2 closed. The report is in build/out/ok/re2vr.txt" "for the game it has neither HDR nor 120 Hz$" "HDR off" "the TV -> 0x0: with HDR, picture of kind 2, refreshes of kind 0x3" "EnableVrMode(90 Hz) -> 0x0" "one picture every refresh" "screen placed 3, read the other way 1," "output started 1" "the first picture after [3-6]\." "at most; steps.*" "average.*steps" ", good;" "the player asks for the big screen" "RESULT 10: the game closed" &
# from inside the game: at the start, with the sticks, when the room changes and when it is put on again, the view is centred
run inside 10 "mistakes 0" "screen placed [2-5]," "centred 4 times, the screen to the eyes [23] times, head foreseen within 0" "no head from the tracker, [34].... us ahead: 0x8a740001" ": inside the game" ": hidden" ": on the big screen" "the player asks for the inside of the game" "the head of 1 frames before" "the next way of drawing" ", good;" "headset taken off" "a stutter at picture .* after the last change: the game's thread took [45].... us" "stutters inside the game: [12] with its thread busy, . with the GPU busy, . right after a change, . of another kind" "RESULT 10: the game closed" &
# the buttons of two Sense controllers reach the game as if they were its own
run hands 10 "$back" "headset off 1" "the Sense controllers did all their steps" "the buttons of the Sense controllers go to the game" "register the right one -> 0x8a740009" "the headset does not see the left Sense" "$own" "RESULT 10: the headset showed the game" &
run stop 10 "$back" "headset off 1" ", good;" "$own" "the game can use its HDR and its 120 Hz again$" "RESULT 10: the headset showed the game" &
# the game asks about the TV in another way: it goes to 120 Hz, and the module puts the output as usual
run asks 10 "mistakes 0" "question 4 of the game about it is .*, left alone" "HDR ON" "EnableVrMode(120 Hz) -> 0x80290019" "the TV's output, as usual -> 0x0" "output started 1" ", good;" "RESULT 10: the game closed" &
run wedge 10 "mistakes 0" "output started 3" ", good;" "RESULT 10: the game closed" &
# the headset does not take 90 Hz, and it says something of itself that is not known
run only120 10 "mistakes 0" "output started 1" "still not ready -> 0x0, status 1" "one picture every two refreshes" ", good;" &
# the game is too slow for 90 Hz: the scripts ask for the other pace
run slow 10 "mistakes 0" "output started 2" "EnableVrMode(90 Hz) -> 0x0" "EnableVrMode(120 Hz) -> 0x0" "one picture every two refreshes" ", good;" &
run off 10 "mistakes 0" "Turn the headset on" "the headset is ready, [23] seconds later" "output started 1" ", good;" &
# the library of the headset was loaded before it was connected
run unplugged 10 "mistakes 0" "sceHmd2Open -> 0x8a720007: waiting" "Turn the headset on" "unload libSceVrTracker2 -> 0x0, libSceHmd2 -> 0x0" "output started 1" ", good;" &
# who does not want to be told how it goes: only that it is ready, and what fails
quiet=618475290625 none="not shown, as the player chose:"
kept=$quiet run remade 10 "mistakes 0" "^.notice. .*: Ready. Turn the headset on" "$none RE2 found" "$none The headset is starting" "$none RE2 is in the headset" "$none RE2 closed" "the game has made other pictures" "output started 2" ", good;" &
run closes 4 "mistakes 0" &
run refused 12 "$clean" "$own" "the TV's output, as usual -> 0x0" "The console did not give the headset" &
run notvr 11 "$clean" "$own" &
kept=$quiet run nohmd 13 "$clean" "$own" "$none RE2 found" "^.notice. .*: No headset turned on" &
run nomem 15 "$clean" "$own" &
run missing 14 "$clean" "$own" &
run late 15 "$clean" "$own" &
run stuck 5 "$back" "$own" &
run frozen 5 "$back" "$own" &
# in the language that the player chose, or in the one of the versions before it could be chosen
kept=68719476737 run picture 16 "$back" "$own" "picture is not as expected" &
run dirty 2 "$back" "$own" "already has another mod" &
kept=137438953473 run build 1 "$back" "No es la version de RE2 analizada" &
kept=1 run open 1 "$back" "RE2 ya esta abierto" &
wait
[ ! -e build/out/failed ]
