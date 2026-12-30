PS5_PAYLOAD_SDK ?= /opt/ps5-payload-sdk
CC := $(PS5_PAYLOAD_SDK)/bin/prospero-clang
CFLAGS := -std=gnu11 -O2 -Wall -Wextra $(if $(SPANISH),-DSPANISH)
HOST_CC ?= cc
HEADERS := $(wildcard src/*.h)
MODULE := vr headset picture screen base

all: re2vrprobe.elf re2vr.elf
re2vrprobe.elf: probe/probe.c probe/text.h
	$(CC) $(CFLAGS) -o $@ probe/probe.c

# Runs inside the game: position independent, no imports. The simulator uses the same file.
build/%.o: src/%.c $(HEADERS)
	@mkdir -p build
	$(CC) -std=gnu11 -O2 -Wall -Wextra -fPIC -ffreestanding -fno-stack-protector -fno-math-errno -fvisibility=hidden -march=x86-64-v2 -c -o $@ $<
build/vr.so: $(MODULE:%=build/%.o)
	$(PS5_PAYLOAD_SDK)/bin/ld.lld -shared -Bsymbolic -z norelro -z now -e vr_frame -o $@ $^
re2vr.elf: src/loader.c src/plat_ps5.c src/bridge.S build/vr.so $(HEADERS)
	$(CC) $(CFLAGS) -DVR_SO='"build/vr.so"' -o $@ src/loader.c src/plat_ps5.c src/bridge.S

# The loader and the module on a PC, against a simulated game and headset.
build/sim: src/loader.c src/bridge.S tests/sim.c build/vr.so $(HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra -Isrc -DVR_SO='"build/vr.so"' -DMENU_WAIT_S=1 -DQUIET_S=5 -o $@ src/loader.c src/bridge.S tests/sim.c -lpthread -lm
test: build/sim
	sh tests/run.sh
clean:
	rm -rf *.elf build
.PHONY: all test clean
