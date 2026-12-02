# proj-zorp: PLANET ZORP!, a "stuff coming at you" shooter for an
# unmodified MC-10 with Tandy's 16K RAM pack, from cassette, built on
# mc10-game-engine (the engine/ git submodule: `git submodule update
# --init` after cloning).
#
#   make                 build/zorp.c10, the cassette image (CLOADM, EXEC)
#   make run             run it in the emulator
#   make check           headless checks (needs the VMC10 for Linux emulator)
#   make DEBUG=0         release build: no debug-port writes, no V test key
#   make docs            docs/zorp.pdf, the one-pager (headless Chromium;
#                        its pictures: make shots)
#   make release         release/: the release build and the one-pager
#   make run-release     run release/ in the emulator

ENGINE  ?= engine
VMC10   ?= $(HOME)/vmc10-linux
EMU     ?= $(VMC10)/vmc10
DEBUG   ?= 1
CPPDEFS ?=
CC      ?= cc
CFLAGS  ?= -O2 -Wall -Wextra -std=c11

LOAD     := 5000
CPPFLAGS := -E -P -w -x assembler-with-cpp -I$(ENGINE)/engine -Ibuild -Isrc \
            -DDEBUG=$(DEBUG) -DMEM_20K=1
ENGSRC   := $(wildcard $(ENGINE)/engine/*.asm $(ENGINE)/engine/*.inc)

all: build/zorp.c10

build:
	mkdir -p build

# the engine's cassette tool, built from the submodule
build/mkc10: $(ENGINE)/tools/mkc10.c | build
	$(CC) $(CFLAGS) -o $@ $<

# the sprites and the road, made by the tools
build/zorp_spr.inc: tools/bigspr.py | build
	python3 tools/bigspr.py > $@
build/zorp_road.inc: tools/roadgen.py | build
	python3 tools/roadgen.py > $@

# cpp handles #include/#define, then ASL assembles, p2bin extracts the
# code from $5000 and mkc10 wraps it as a cassette file named ZORP
# (build/flags-DEBUG: a build with other flags assembles again)
FLAGS := build/flags-$(DEBUG)
$(FLAGS): | build
	rm -f build/flags-*
	touch $@
build/zorp.s: src/zorp.asm build/zorp_spr.inc build/zorp_road.inc $(ENGSRC) $(FLAGS) | build
	$(CC) $(CPPFLAGS) $(CPPDEFS) $< -o $@
build/zorp.p: build/zorp.s
	cd build && asl -q -L -U zorp.s
build/zorp.raw: build/zorp.p
	p2bin -q -r '$$$(LOAD)-$$' $< $@
build/zorp.c10: build/zorp.raw build/mkc10
	build/mkc10 $< $@ ZORP $(LOAD) $(LOAD)

# Run in the emulator: 20K (the 16K pack), CLOADM then EXEC
run: build/zorp.c10
	$(EMU) --ram 20 --type 'CLOADM\nEXEC\n' $<

# Headless checks (needs the emulator's harness and ROMs: VMC10=...);
# then the sync check: the picture's switches held to their scanlines with
# the events at 8 places in them (where a player's SPACE at the title
# happens to start the timer), each a build of its own
PHASES  := 0 7 14 21 28 35 42 49
check: build/zorp.c10 $(foreach k,$(PHASES),build/phase/$(k)/zorp.c10)
	VMC10=$(VMC10) python3 tests/check.py build/zorp.c10
	VMC10=$(VMC10) python3 tests/sync.py $(foreach k,$(PHASES),build/phase/$(k)/zorp.c10)
build/phase/%/zorp.c10: src/zorp.asm build/zorp_spr.inc build/zorp_road.inc $(ENGSRC) build/mkc10
	mkdir -p build/phase/$*
	$(CC) $(CPPFLAGS) -DPHASE=$* $(CPPDEFS) $< -o build/phase/$*/zorp.s
	cd build/phase/$* && asl -q -L -U zorp.s
	p2bin -q -r '$$$(LOAD)-$$' build/phase/$*/zorp.p build/phase/$*/zorp.raw
	build/mkc10 build/phase/$*/zorp.raw $@ ZORP $(LOAD) $(LOAD)

# The one-pager: docs/onepager.html -> docs/zorp.pdf (headless Chromium;
# the pictures in docs/img come from tools/shots.py: make shots)
CHROME  ?= chromium
docs: docs/zorp.pdf
docs/zorp.pdf: docs/onepager.html $(wildcard docs/img/*.png) | build
	$(CHROME) --headless --disable-gpu --no-pdf-header-footer \
	    --user-data-dir=$(abspath build/chrome) --print-to-pdf=$@ $<
shots: build/phase/0/zorp.c10
	VMC10=$(VMC10) python3 tools/shots.py build/phase/0/zorp.c10

# The release: a DEBUG=0 build and the one-pager, in release/ (kept in
# the repository)
release: docs/zorp.pdf
	$(MAKE) --no-print-directory DEBUG=0 build/zorp.c10
	mkdir -p release
	cp build/zorp.c10 release/ZORP.C10
	cp docs/zorp.pdf release/zorp.pdf
	$(MAKE) --no-print-directory build/zorp.c10
run-release:
	$(EMU) --ram 20 --type 'CLOADM\nEXEC\n' release/ZORP.C10

clean:
	rm -rf build

.PHONY: all check clean run docs shots release run-release
.PRECIOUS: build/zorp.s build/zorp.p
