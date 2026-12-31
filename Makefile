PS5_PAYLOAD_SDK ?= /opt/ps5-payload-sdk
CC := $(PS5_PAYLOAD_SDK)/bin/prospero-clang
LD := $(PS5_PAYLOAD_SDK)/bin/ld.lld
CFLAGS := -std=gnu11 -O2 -Wall -Wextra
HOST_CC ?= cc
HEADERS := $(wildcard src/*.h)

all: re2vrprobe.elf re2vr.elf
re2vrprobe.elf: probe/probe.c probe/text.h
	$(CC) $(CFLAGS) -o $@ probe/probe.c

# Two parts run inside the game, and the simulator uses the same files.
# The headset's: position independent, no imports.
MODULE := vr headset hands pace picture screen base
build/%.o: src/%.c $(HEADERS)
	@mkdir -p build
	$(CC) -std=gnu11 -O2 -Wall -Wextra -fPIC -ffreestanding -fno-stack-protector -fno-math-errno -fvisibility=hidden -march=x86-64-v2 -c -o $@ $<
build/vr.so: $(MODULE:%=build/%.o)
	$(LD) -shared -Bsymbolic -z norelro -z now -e vr_frame -o $@ $^

# The script core: Lua and the game's types. A few functions come from the game's own C library.
LUA := third_party/lua
LUA_SRC := $(filter-out $(addprefix $(LUA)/,lua.c luac.c onelua.c ltests.c liolib.c loadlib.c linit.c),$(wildcard $(LUA)/*.c))
CORE_SRC := $(wildcard core/*.c)
CORE_HEADERS := $(wildcard core/*.h $(LUA)/*.h) $(HEADERS)
CORE_CC = $(CC) -c -O2 -fPIC -march=x86-64-v2 -fvisibility=hidden -fno-stack-protector -Wall -Icore -I$(LUA) -Isrc -D_GNU_SOURCE -DNDEBUG
build/core/%.o: core/%.c $(CORE_HEADERS)
	@mkdir -p build/core
	$(CORE_CC) $(if $(filter runtime,$*),-fno-builtin) -o $@ $<
build/core/%.o: $(LUA)/%.c $(CORE_HEADERS)
	@mkdir -p build/core
	$(CORE_CC) -o $@ $<
build/core/prelude.c: core/prelude.lua
	@mkdir -p build/core
	python3 -c "d=open('core/prelude.lua','rb').read();print('#include <stddef.h>\nconst char recore_prelude[]={'+','.join(map(str,d))+',0};\nconst size_t recore_prelude_len=%d;'%len(d))" > $@
build/core/prelude.o: build/core/prelude.c
	$(CORE_CC) -o $@ $<
build/core.so: $(CORE_SRC:core/%.c=build/core/%.o) $(LUA_SRC:$(LUA)/%.c=build/core/%.o) build/core/prelude.o
	$(LD) -shared -Bsymbolic -z norelro -z now -e core_frame -o $@ $^

# The scripts go together: what is inside the game first, so that the lines of its messages are the ones of its file.
SCRIPTS := $(addprefix core/,scene.lua menu.lua sight.lua reload.lua holster.lua hands.lua box.lua)
build/scripts.lua: $(SCRIPTS)
	@mkdir -p build
	@test $$(cat $(SCRIPTS) | wc -c) -lt 524288 || { echo "the scripts do not fit: A_SCRIPT_SIZE, in src/shared.h"; exit 1; }
	cat $(SCRIPTS) > $@
INSIDE := build/vr.so build/core.so build/scripts.lua
BLOBS := -DVR_SO='"build/vr.so"' -DCORE_SO='"build/core.so"' -DSCENE='"build/scripts.lua"'
re2vr.elf: src/loader.c src/plat_ps5.c src/bridge.S $(INSIDE) $(HEADERS)
	$(CC) $(CFLAGS) $(BLOBS) -o $@ src/loader.c src/plat_ps5.c src/bridge.S

# The loader and both parts on a PC, against a simulated game and headset.
build/sim: src/loader.c src/bridge.S tests/sim.c tests/other.h tests/real.h $(INSIDE) $(HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra -Isrc $(BLOBS) -DQUIET_S=5 -DNO_BLACK_BOX -o $@ src/loader.c src/bridge.S tests/sim.c -lpthread -lm -ldl
test: build/sim
	sh tests/run.sh
# With the game's own functions and types, for whoever has them (see tests/real.h): GAME=directory make real-test
build/sim-hooks: src/loader.c src/bridge.S tests/sim.c tests/other.h tests/real.h tests/hooks.lua $(INSIDE) $(HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra -Isrc $(subst build/scripts.lua,tests/hooks.lua,$(BLOBS)) -DHOOKS -DQUIET_S=5 -DNO_BLACK_BOX -o $@ src/loader.c src/bridge.S tests/sim.c -lpthread -lm -ldl
# The same, but the loader and the core have to find by themselves what is known of that build
build/loader-look.o: src/loader.c tests/hooks.lua $(INSIDE) $(HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra $(subst build/scripts.lua,tests/hooks.lua,$(BLOBS)) -DLOOK_ANYWAY -DQUIET_S=5 -DNO_BLACK_BOX -c -o $@ src/loader.c
build/sim-look: build/loader-look.o src/bridge.S tests/sim.c tests/other.h tests/real.h $(INSIDE) $(HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -Wall -Wextra -Isrc $(subst build/scripts.lua,tests/hooks.lua,$(BLOBS)) -DHOOKS -o $@ build/loader-look.o src/bridge.S tests/sim.c -lpthread -lm -ldl
real-test: build/sim build/sim-hooks build/sim-look
	sh tests/run_real.sh

# What happens inside the game, with a copy of its type database: TDB=file make scene-test
SCENE_SRC := tests/scene.c core/recore.c core/tdb.c core/eyes.c core/bones.c core/glass.c core/gaze.c build/core/prelude.c $(LUA_SRC)
build/scene: $(SCENE_SRC) tests/model.h tests/sharp.h $(CORE_HEADERS)
	$(HOST_CC) -std=gnu11 -g -O1 -march=x86-64-v2 -Wall -Icore -I$(LUA) -Isrc -D_GNU_SOURCE -o $@ $(SCENE_SRC) -lm
scene-test: build/scene build/scripts.lua
	build/scene $(TDB) build/scripts.lua tests/glass.lua
	build/scene $(TDB) build/scripts.lua tests/scene.lua
	build/scene $(TDB) build/scripts.lua tests/scene.lua person
	build/scene $(TDB) build/scripts.lua tests/scene.lua hands
	build/scene $(TDB) build/scripts.lua tests/scene.lua reload
	build/scene $(TDB) build/scripts.lua tests/scene.lua holsters
	build/scene $(TDB) build/scripts.lua tests/scene.lua quick
	build/scene $(TDB) build/scripts.lua tests/scene.lua grasp
	build/scene $(TDB) build/scripts.lua tests/scene.lua sight
	build/scene $(TDB) build/scripts.lua tests/scene.lua torch
	build/scene $(TDB) build/scripts.lua tests/scene.lua gaze
	build/scene $(TDB) build/scripts.lua tests/scene.lua gaze-refused
	build/scene $(TDB) build/scripts.lua tests/scene.lua gaze-lost
clean:
	rm -rf *.elf build
.PHONY: all test real-test scene-test clean
