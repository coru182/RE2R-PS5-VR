#!/bin/sh
# The script core with the game's own types and functions: GAME=directory (see tests/real.h).
[ -n "$GAME" ] || { echo "GAME is not set"; exit 2; }
rm -rf build/out-real; mkdir -p build/out-real
run() { # name, program, what has to be in the output
    out=build/out-real/$1; mkdir -p "$out"; name=$1; program=$2; shift 2
    echo 77 9 3 > "$out/menu.txt" # from the second one on, they are of the scripts
    GAME=$GAME MODE=stop OUT=$out timeout 60 "$program" > "$out/log.txt" 2>&1
    code=$?; ok=1
    [ $code -eq 10 ] || ok=0
    for text in "$@" "for the game it has neither HDR nor 120 Hz$" "frame stages: attached" "the scripts left the scene as it was" "mistakes 0, game alive 1, code restored 1"; do grep -q "$text" "$out/log.txt" || ok=0; done
    grep -q "ERROR" "$out/log.txt" && ok=0
    [ "$name" != hooks ] || [ "$(cat "$out/menu.txt")" = "5 6 2" ] || ok=0 # what the player chose
    if [ $ok = 1 ]; then echo "ok    $name"; else echo "WRONG $name (exit $code)"; tail -6 "$out/log.txt"; touch build/out-real/failed; fi
}
run scene build/sim "ready to go inside the game" "scene script loaded" "now: the game is starting" &
run hooks build/sim-hooks "not shown, as the player chose: Primero saca el cargador" "build [0-9]*: Falta el cargador" "El arma todavia tiene el cargador anterior" "Primero abri el arma: con Circulo" "No te queda municion" "function 3 at 0x28f15a0, used by 1: taken over" "function 4 at 0x29516e0, used by 1: taken over" "function 5 at 0x2b87140, used by .: taken over" "function 6 at 0xad7280, used by .: taken over" "function 7 at 0x17e94f0, used by .: taken over" "function 8 at 0x19a2e00, used by .: taken over" "function 9 at 0x40f0b0, used by .*: taken over" "function 10 at 0x19a2580, used by .*: taken over" "function 11 at 0x10b6d30, used by .*: taken over" "function 12 at 0x82cd90, used by .*: taken over" "function 13 at 0x1419ee0, used by .*: taken over" "function 14 at 0x178e4a0, used by .*: taken over" "by their names: more than 100 of each" "blows of the scripts [1-9][0-9]*, and not [0-9]$" "shots 1.., of kind 4, the game's at 7 8 9, and 7 8 9" "the game says of the flashlight: false" "kept from before: 62672162783309" "both sticks: 1" "given back twice 1..: 0x.*, from" "functions called .*quiet [1-9][0-9]* times and not [1-9].*flashlight on [1-9][0-9]* times and not [1-9].*shots by the hand [1-9][0-9]*, and not [0-9]$" "interface 2" &
wait
[ ! -e build/out-real/failed ]
