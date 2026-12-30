#!/bin/sh
# Every way it can end, with the exit code and the state the game has to be left in.
rm -rf build/out; mkdir -p build/out
clean="mistakes 0, game alive 1, code restored 1, direct memory left 0, headset off 1"
run() { # mode, exit code, what has to be in the output
    out=build/out/$1; mkdir -p "$out"; mode=$1; want=$2; shift 2
    MODE=$mode OUT=$out timeout 90 build/sim > "$out/log.txt" 2>&1
    code=$?; ok=1
    [ $code -eq "$want" ] || ok=0
    for text; do grep -q "$text" "$out/log.txt" || ok=0; done
    if [ $ok = 1 ]; then echo "ok    $mode"; else echo "WRONG $mode (exit $code)"; tail -6 "$out/log.txt"; touch build/out/failed; fi
}
# closed by the player: at the start, with the sticks and when the room changes, the screen is placed
run ok 10 "mistakes 0" "screen placed 3, read the other way 1," "output started 1" "the player asks for the big screen" "RESULT 10: the game closed" &
# from inside the game: at the start, with the sticks, when the room changes and when it is put on again, the view is centred
run inside 10 "mistakes 0" "centred 4 times, head foreseen within 0" "no head from the tracker, 4.... us ahead: 0x8a740001" ": inside the game" ": hidden" ": on the big screen" "the player asks for the inside of the game" "the head of 1 frames before" "the next way of drawing" "times: 0 refreshes missed" "headset taken off" "RESULT 10: the game closed" &
run stop 10 "mistakes 0, game alive 1, code restored 1" "headset off 1" "RESULT 10: the headset showed the game" &
run wedge 10 "mistakes 0" "output started 3" "RESULT 10: the game closed" &
run only90 10 "mistakes 0" "output started 1" &
run closes 4 "mistakes 0" &
run refused 12 "$clean" &
run notvr 11 "$clean" &
run nohmd 13 "$clean" &
run nomem 15 "$clean" &
run missing 14 "$clean" &
run late 15 "$clean" &
run stuck 5 "mistakes 0, game alive 1, code restored 1" &
run picture 16 "mistakes 0, game alive 1, code restored 1" &
run dirty 2 "mistakes 0, game alive 1, code restored 1" &
run build 1 "mistakes 0, game alive 1, code restored 1" &
run open 1 "mistakes 0, game alive 1, code restored 1" &
wait
[ ! -e build/out/failed ]
