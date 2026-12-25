PACKAGE := x2cui
DEPENDENCY_PREFIX_VAR := CUI_PREFIX
include profiles.mk
include ../package.mk

CUI_INCLUDE := $(CUI_PREFIX)/include

ifeq ($(shell uname -s),Darwin)
PACKAGE_NATIVE += builds/x2cui-exit-cocoa.o builds/x2cui-menu-cocoa.o
$(PACKAGE_ARCHIVE) $(PACKAGE_MODULE): builds/x2cui-exit-cocoa.o builds/x2cui-menu-cocoa.o
builds/x2cui-menu-cocoa.o: src/x2cui-menu-cocoa.m src/x2cui-menu-platform.h | builds $(DEPENDENCY_PREREQUISITE)
	$(CC) $(CFLAGS) -I$(CUI_INCLUDE) -O2 -fobjc-arc -c $< -o $@

builds/x2cui-exit-cocoa.o: src/x2cui-exit-cocoa.m src/x2cui-exit-platform.h | builds $(DEPENDENCY_PREREQUISITE)
	$(CC) $(CFLAGS) -I$(CUI_INCLUDE) -O2 -fobjc-arc -c $< -o $@
endif

# --c-include-dir is a C-compiler flag. x2c's own collection needs -I to read
# CUI's headers, which declare every type the package's methods take.
PACKAGE_X_FLAGS += -I $(CUI_INCLUDE)
PACKAGE_C_FLAGS := --c-include-dir src --c-include-dir examples --c-include-dir $(CUI_INCLUDE)
PACKAGE_LINK := --x-include-dir $(CUI_INCLUDE) $(CUI_PREFIX)/lib/libcui.a $(CUI_SYSTEM_LIBS)
HOVER_LINK := $(CUI_SYSTEM_LIBS)

# Each example with files of its own keeps them in a directory beside it.
PACKAGE_X_FLAGS += --x-include-dir examples

.PHONY: run run-lisp run-interactive \
	run-gallery run-stress web web-check web-serve refused-literal

.PHONY: wasm-stage check-hover-help

check: test run run-lisp refused-literal check-hover-help check-planner

check-hover-help: builds/check-hover-help
	./builds/check-hover-help

builds/check-hover-help: tests/hover-help.c $(DEPENDENCY_PREREQUISITE) | builds
	$(CC) $(CFLAGS) -I$(CUI_INCLUDE) $< $(CUI_PREFIX)/lib/libcui.a \
	  $(HOVER_LINK) -o $@

# The form refuses an Array literal where CUI writes through the array,
# one with a variable in an element, and a C array of CUI's records.
refused-literal: build | builds
	! $(X2C) translate --out-dir builds/refused $(PACKAGE_X_FLAGS) \
	  tests/refused-literal.x >builds/refused.log 2>&1
	grep -q "CUI writes through this array" builds/refused.log
	grep -q "an element is not a constant" builds/refused.log
	grep -q "records in a collection" builds/refused.log

short-example: builds/todo

example: builds/gallery builds/mail builds/orders builds/particle-studio builds/file-sizes builds/planner

# The gated runs draw off screen and write PNGs. A window needs a
# WindowServer connection, which no gate has.
run: builds/todo builds/mail builds/orders builds/scenes builds/stress
	./builds/todo --shot builds/todo.png
	./builds/mail --shot builds/mail.png
	./builds/orders --shot builds/orders.png
	./builds/stress --frames 30
	./builds/scenes --shots builds/shots
	./builds/scenes --check $(CUI_INCLUDE)/cui/cui.h

# The window is a List a Lisp session holds; the gated run clicks it off
# screen.
run-lisp: builds/live
	./builds/live --shot builds/live.png

run-interactive: builds/todo
	./builds/todo builds/todo.txt

run-gallery: builds/gallery
	./builds/gallery

.PHONY: planner check-planner
planner: builds/planner

check-planner: builds/check-planner
	./builds/check-planner

builds/planner: MAIN := examples/planner/main.x
builds/check-planner: MAIN := tests/planner.x
builds/check-planner: tests/planner.x
builds/planner builds/check-planner: $(wildcard examples/planner/*.x) $(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir $@-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $(MAIN)

# The frame rate stops at the display's rate; `stress --no-vsync` lifts it.
run-stress: builds/stress
	./builds/stress

# Each file under examples/scenes is a unit of its own beside the entry.
SCENE_UNITS := $(wildcard examples/scenes/*.x)

builds/scenes: examples/scenes.x $(SCENE_UNITS) \
		$(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/scenes-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $< $(SCENE_UNITS)

# The gallery's pages are units under examples/gallery.
GALLERY_UNITS := $(wildcard examples/gallery/*.x)

builds/gallery: examples/gallery.x $(GALLERY_UNITS) \
		$(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/gallery-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $< $(GALLERY_UNITS)

# The browser build. Emscripten compiles CUI with its SDL2 window layer,
# the package, and the gallery to 64-bit WebAssembly, and links them with
# x2c's browser runtime (`make wasm-runtime` at the repository root).
WASM_RUNTIME := $(ROOT)/builds/wasm/libx2c.a
WASM_MANIFEST := dependency-wasm.json
WASM_DEPS := CC=emcc AR=emar $(DEPS_TOOL)
WASM_CC := $(CURDIR)/tools/wasm-cc
WASM_CUI = $(shell $(WASM_DEPS) path $(WASM_MANIFEST) prefix)
WASM_LINK := -sALLOW_MEMORY_GROWTH=1 -sEXIT_RUNTIME=1 \
	-sINITIAL_MEMORY=64MB -sMAXIMUM_MEMORY=1GB -sSTACK_SIZE=8MB
# Callbacks are synchronous; only the frame loop's explicit async imports
# suspend. Marking nested longjmp invoke_* wrappers as suspending breaks JSPI.
WASM_JSPI := -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1

wasm-stage:
	@test -n "$(PREFIX)" && test -n "$(WASM_CUI)"
	$(WASM_DEPS) prepare $(WASM_MANIFEST)
	mkdir -p "$(PREFIX)/packages/x2cui/wasm/include" "$(PREFIX)/packages/x2cui/wasm/lib"
	cp -R "$(WASM_CUI)/include/." "$(PREFIX)/packages/x2cui/wasm/include/"
	cp -R "$(WASM_CUI)/lib/." "$(PREFIX)/packages/x2cui/wasm/lib/"

web: builds/web/gallery.js builds/web/stress.js builds/web/index.html

# Draws every page of the gallery off screen under Node.
web-check: builds/web/gallery-node.cjs
	node $< --shots builds/web/pages

web-serve: web
	python3 -m http.server 4399 --bind 127.0.0.1 --directory builds/web

builds/web/index.html: web/index.html | builds/web
	cp $< $@

builds/web:
	mkdir -p $@

$(WASM_RUNTIME):
	@echo "missing $@: run 'make wasm-runtime' at the repository root"
	@exit 1

# The link inputs of a browser program: its objects, the package's
# archive, x2c's browser runtime, and CUI's browser archive. The list keeps
# its time while it names the same inputs and none of them is newer, so
# the link runs only after a change. WEB_UNITS names a program's other
# units.
builds/web/gallery.rsp: WEB_UNITS := $(GALLERY_UNITS)
builds/web/gallery.rsp: $(GALLERY_UNITS)

builds/web/stress.rsp: examples/stress-platform.h
builds/web/stress.js: builds/web/stress-platform.o
builds/web/stress.js: WEB_NATIVE := builds/web/stress-platform.o

builds/web/stress-platform.o: web/stress-platform.c | builds/web
	$(WASM_CC) -Os -c $< -o $@

# APP_DIR names another directory for a program outside this package.
APP_DIR ?= examples
builds/web/%.rsp: $(APP_DIR)/%.x \
		$(PACKAGE_CONSUMER_DEPS) $(WASM_MANIFEST) tools/wasm-cc \
		| builds/web
	$(WASM_DEPS) prepare $(WASM_MANIFEST)
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar -Os \
	  --output builds/web/libx2cui.a --build-dir builds/web/package \
	  --c-include-dir src --c-include-dir examples --c-include-dir $(WASM_CUI)/include \
	  $(filter %.c,$(PACKAGE_GENERATED)) $(filter %.c,$(PACKAGE_NATIVE))
	mkdir -p builds/web/$*/obj
	$(X2C) build -c --cc $(WASM_CC) --meta-cc cc -Os \
	  --build-dir builds/web/$* --x-include-dir src \
	  --package-dir .. -I $(WASM_CUI)/include --x-include-dir examples \
	  --c-include-dir src --c-include-dir examples --c-include-dir $(WASM_CUI)/include \
	  $(if $(WEB_UNITS),,--output builds/web/$*/obj/$*.o) \
	  $< $(WEB_UNITS)
	{ find builds/web/$*/obj -name '*.o'; \
	  echo builds/web/libx2cui.a; \
	  echo -Wl,--whole-archive; echo $(WASM_RUNTIME); \
	  echo -Wl,--no-whole-archive; \
	  echo $(WASM_CUI)/lib/libcui.a; } > $@.new
	if cmp -s $@.new $@ && \
	    [ -z "$$(find builds/web/$*/obj builds/web/libx2cui.a \
	               -type f -newer $@)" ]; \
	  then rm -f $@.new; else mv $@.new $@; fi

.PRECIOUS: builds/web/%.rsp

builds/web/%.js: builds/web/%.rsp $(WASM_RUNTIME) Makefile web/frame-wait.js
	$(WASM_CC) -Os @$< $(WEB_NATIVE) -o $@ $(WASM_LINK) -sMODULARIZE=1 -sEXPORT_ES6=1 \
	  -sENVIRONMENT=web $(WASM_JSPI) --js-library web/frame-wait.js -sMIN_WEBGL_VERSION=2 \
	  -sMAX_WEBGL_VERSION=2 -sGL_ENABLE_GET_PROC_ADDRESS=1

builds/web/%-node.cjs: builds/web/%.rsp $(WASM_RUNTIME) Makefile
	$(WASM_CC) -Os @$< -o $@ $(WASM_LINK) $(WASM_JSPI) -sENVIRONMENT=node \
	  -sNODERAWFS=1

# Runs a hidden application on Cocoa or an X server (including Xvfb).
.PHONY: check-menu
check-menu: builds/check-menu
	./builds/check-menu

ifeq ($(shell uname -s),Darwin)
MENU_TEST_NATIVE := builds/menu-cocoa.o
builds/menu-cocoa.o: tests/menu-cocoa.m | builds
	$(CC) $(CFLAGS) -O2 -fobjc-arc -c $< -o $@
endif

builds/check-menu: tests/menu.x $(MENU_TEST_NATIVE) $(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/check-menu-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $< $(MENU_TEST_NATIVE)

# Native hidden-window checks require a WindowServer or an X server.
.PHONY: check-exit
check-exit: builds/check-exit
	./builds/check-exit

ifeq ($(shell uname -s),Darwin)
builds/exit-cocoa.o: tests/exit-cocoa.m | builds $(DEPENDENCY_PREREQUISITE)
	$(CC) $(CFLAGS) -O2 -fobjc-arc -I $(CUI_INCLUDE) -c $< -o $@

builds/check-exit: tests/exit.x builds/exit-cocoa.o $(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/check-exit-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $< builds/exit-cocoa.o
else ifeq ($(filter -lX11,$(CUI_SYSTEM_LIBS)),-lX11)
builds/check-exit: tests/exit-x11.x tests/exit-x11.c $(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/check-exit-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) $< tests/exit-x11.c
else
builds/check-exit: package-build-force
	@echo "check-exit needs the X11 or Cocoa profile" >&2
	@exit 1
endif

.PHONY: web-exit
web-exit: builds/web/check-exit.js builds/web/check-exit.html

builds/web/check-exit.rsp: tests/exit-browser.x tests/exit-browser.c $(PACKAGE_CONSUMER_DEPS) \
    $(WASM_MANIFEST) tools/wasm-cc | builds/web
	$(WASM_DEPS) prepare $(WASM_MANIFEST)
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar -Os \
	  --output builds/web/libx2cui.a --build-dir builds/web/package \
	  --c-include-dir src --c-include-dir $(WASM_CUI)/include \
	  $(filter %.c,$(PACKAGE_GENERATED)) $(filter %.c,$(PACKAGE_NATIVE))
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar --meta-cc cc -Os \
	  --output builds/web/check-exit.a --build-dir builds/web/check-exit-build \
	  --package-dir .. -I $(WASM_CUI)/include --c-include-dir $(WASM_CUI)/include \
	  tests/exit-browser.x tests/exit-browser.c
	@printf '%s\n' builds/web/check-exit.a builds/web/libx2cui.a \
	  -Wl,--whole-archive $(WASM_RUNTIME) -Wl,--no-whole-archive \
	  $(WASM_CUI)/lib/libcui.a > $@

builds/web/check-exit.js: builds/web/check-exit.rsp $(WASM_RUNTIME) Makefile
	$(WASM_CC) -Os @$< -o $@ $(WASM_LINK) $(WASM_JSPI) \
	  -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web \
	  -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 -sGL_ENABLE_GET_PROC_ADDRESS=1 \
	  '-sEXPORTED_FUNCTIONS=["_main","_exit_browser_unsaved","_exit_browser_request","_exit_browser_pending","_exit_browser_answer"]'

builds/web/check-exit.html: tests/exit-browser.html | builds/web
	cp $< $@
