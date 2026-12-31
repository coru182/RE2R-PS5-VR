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
    [ "$name" = scene ] || [ "$(cat "$out/menu.txt")" = "5 6 2" ] || ok=0 # what the player chose
    if [ $ok = 1 ]; then echo "ok    $name"; else echo "WRONG $name (exit $code)"; tail -6 "$out/log.txt"; touch build/out-real/failed; fi
}
run scene build/sim "ready to go inside the game" "scene script loaded" "now: the game is starting" &
hooks() { # name, program, and more of the same
    name=$1; program=$2; shift 2
    run "$name" "$program" "not shown, as the player chose: Primero saca el cargador" "build [0-9]*: Falta el cargador" "El arma todavia tiene el cargador anterior" "Primero abri el arma: con Circulo" "No te queda municion" "function 3 at 0x28f15a0, used by 1: taken over" "function 4 at 0x29516e0, used by 1: taken over" "function 5 at 0x2b87140, used by .: taken over" "function 6 at 0xad7280, used by .: taken over" "function 7 at 0x17e94f0, used by .: taken over" "function 8 at 0x19a2e00, used by .: taken over" "function 9 at 0x40f0b0, used by .*: taken over" "function 10 at 0x19a2580, used by .*: taken over" "function 11 at 0x10b6d30, used by .*: taken over" "function 12 at 0x82cd90, used by .*: taken over" "function 13 at 0x1419ee0, used by .*: taken over" "function 14 at 0x178e4a0, used by .*: taken over" "function 15 at 0x5960640, used by .*: taken over" "function 16 at 0x295a990, used by .*: taken over" "the eyes: [1-9][0-9]* pictures of an eye made sharper with .*, put right; 0 not as expected" "by their names: more than 100 of each" "blows of the scripts [1-9][0-9]*, and not [0-9]$" "shots 1.., of kind 4, the game's at 7 8 9, and 7 8 9" "the game says of the flashlight: false" "kept from before: 62672162783309" "both sticks: 1" "given back twice 1..: 0x.*, from" "functions called .*quiet [1-9][0-9]* times and not [1-9].*flashlight on [1-9][0-9]* times and not [1-9].*shots by the hand [1-9][0-9]*, and not [0-9]$" "interface 2" "$@"
}
hooks hooks build/sim-hooks &
# what it finds by itself is what was known
hooks look build/sim-look "the renderer's start: 0x2b6d140, 0x0 further" "whether the TV has HDR: 0x2b6c3d0, 0x0 further" "whether the TV takes 120 Hz: 0x2b6c430, 0x0 further" "HDR, asked again: 0x2b6fb40, 0x0 further" "a picture for the TV: 0x2b6f830, 0x0 further" "the end of a frame: 0x1e96d30, 0x0 further" "the projection of a camera: 0x1ea19f0, 0x0 further" "the drawing of an interface: 0x22d8800, 0x0 further" "the place of an interface: 0x22d90a0, 0x0 further" "the matrices of a scene: 0x29516e0, 0x0 further" "the camera of a mirror: 0x28f15a0, 0x0 further" "video memory that comes back: 0x2b87140, 0x0 further" "the vertices of a model: 0x2b645e0, 0x0 further" "the triangles of a model: 0x2b64110, 0x0 further" "the picture made big again: 0x295a990, 0x0 further" "numbers for a program: 0x2bd7380, 0x0 further" "a program that runs: 0x2bd7b90, 0x0 further" "what goes through the lists: 0x2b748bf, 0x0 further" "what a program gets: 0x2b7cfa0, 0x0 further" "memory 0x5a15c00, renderer 0x8cf36e0, guard 0x678ec60, vertices 0x66e96d0, triangles 0x66e9658" &
wait
[ ! -e build/out-real/failed ]
