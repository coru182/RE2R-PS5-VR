#!/bin/sh
# Every way the test can end, with the exit code and the state the game has to be left in.
rm -rf build/out; mkdir -p build/out
clean="mistakes 0, game alive 1, code restored 1, direct memory left 0, headset off 1"
run() { # mode, exit code, what the last line has to say
    out=build/out/$1; mkdir -p "$out"
    MODE=$1 OUT=$out PICTURE=$out/picture.ppm timeout 60 build/sim > "$out/log.txt" 2>&1
    code=$?
    if [ $code -eq "$2" ] && grep -q "$3" "$out/log.txt"; then echo "ok    $1"; else echo "WRONG $1 (exit $code)"; tail -5 "$out/log.txt"; touch build/out/failed; fi
}
run ok 10 "$clean" &
run refused 12 "$clean" &
run notvr 11 "$clean" &
run nohmd 13 "$clean" &
run nomem 15 "$clean" &
run missing 14 "$clean" &
run stuck 5 "mistakes 0, game alive 1, code restored 1" &
run late 15 "$clean" &
run only90 10 "$clean" &
run closes 4 "mistakes 0" &
run dirty 2 "mistakes 0, game alive 1, code restored 1" &
run build 1 "mistakes 0, game alive 1, code restored 1" &
run open 1 "mistakes 0, game alive 1, code restored 1" &
wait
[ ! -e build/out/failed ]
