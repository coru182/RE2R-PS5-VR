PS5_PAYLOAD_SDK ?= /opt/ps5-payload-sdk
CC := $(PS5_PAYLOAD_SDK)/bin/prospero-clang
CFLAGS := -std=gnu11 -O2 -Wall -Wextra $(if $(SPANISH),-DSPANISH)

re2vrprobe.elf: probe/probe.c probe/text.h
	$(CC) $(CFLAGS) -o $@ probe/probe.c
clean:
	rm -f *.elf
.PHONY: clean
