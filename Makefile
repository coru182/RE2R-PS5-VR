PS5_PAYLOAD_SDK ?= /opt/ps5-payload-sdk
CC := $(PS5_PAYLOAD_SDK)/bin/prospero-clang
CFLAGS := -std=gnu11 -O2 -Wall -Wextra $(if $(SPANISH),-DSPANISH)
HOST_CC ?= cc
S1 := $(wildcard stage1/*.h)

all: re2vrprobe.elf re2vr1.elf
re2vrprobe.elf: probe/probe.c probe/text.h
	$(CC) $(CFLAGS) -o $@ probe/probe.c

# Runs inside the game: position independent, no imports. The simulator uses the same file.
build/vr.so: stage1/vr.c stage1/shared.h
	@mkdir -p build
	$(CC) -std=gnu11 -O2 -Wall -Wextra -fPIC -ffreestanding -fno-stack-protector -fvisibility=hidden -march=x86-64-v2 -c -o build/vr.o stage1/vr.c
	$(PS5_PAYLOAD_SDK)/bin/ld.lld -shared -Bsymbolic -z norelro -z now -e vr_frame -o $@ build/vr.o
re2vr1.elf: stage1/loader.c stage1/plat_ps5.c stage1/bridge.S build/vr.so $(S1)
	$(CC) $(CFLAGS) -DVR_SO='"build/vr.so"' -o $@ stage1/loader.c stage1/plat_ps5.c stage1/bridge.S

# The loader and the module on a PC, against a simulated game and headset.
build/sim: stage1/loader.c stage1/bridge.S tests/sim.c build/vr.so $(S1)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra -Istage1 -DVR_SO='"build/vr.so"' -DMENU_WAIT_S=1 -DSHOW_S=3 -DQUIET_S=5 -o $@ stage1/loader.c stage1/bridge.S tests/sim.c -lpthread
test: build/sim
	sh tests/run.sh
clean:
	rm -rf *.elf build
.PHONY: all test clean
