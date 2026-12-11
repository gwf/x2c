PACKAGE := gpu
DEPENDENCY_PREFIX_VAR := GPU_DAWN_PREFIX
include ../package.mk
PACKAGE_NATIVE += builds/shapes-shader.c

ifeq ($(shell uname -s),Darwin)
HOST_SOURCE := src/gpu-mac.m
HOST_FLAGS := -fobjc-arc
HOST_LINK := -lc++ -framework Cocoa -framework QuartzCore -framework Metal -framework IOSurface -framework IOKit
else
HOST_SOURCE := platform/gpu-linux.c
HOST_LINK := -lX11 -lstdc++ -ldl -lrt -lpthread -lm
endif
DAWN_LIBRARY := $(GPU_DAWN_PREFIX)/lib/libwebgpu_dawn.a
PACKAGE_C_FLAGS := --c-include-dir src --c-include-dir "$(GPU_DAWN_PREFIX)/include"
PACKAGE_LINK := $(CURDIR)/builds/libgpu-platform.a $(DAWN_LIBRARY) $(HOST_LINK)
WASM := $(CURDIR)/tools/wasm-cc
WASM_RUNTIME ?= $(ROOT)/builds/wasm/libx2c.a
WASM_FLAGS := --cc $(WASM) --ar emar --meta-cc cc -O2
WASM_MANIFEST := dependency-wasm.json
WEB_PORT := $(shell command -v emcc >/dev/null && command -v emar >/dev/null && \
	CC=emcc AR=emar $(DEPS_TOOL) path $(WASM_MANIFEST) source emdawn)
export GPU_EMDAWN_PORT := $(WEB_PORT)/emdawnwebgpu.port.py
STAGED := $(CURDIR)/builds/bundle/gpu
WEB_STAGED := $(CURDIR)/builds/stage/wasm/gpu

.PHONY: run-discs web-discs serve-discs run-scatter web-scatter wasm-dependency
.PHONY: stage native-stage wasm-stage
run-scatter: builds/scatter
	./builds/scatter

web-scatter: builds/web/scatter.js builds/web/scatter.html
check: builds/discs builds/scatter
short-example: builds/discs
example: builds/scatter
run-discs: builds/discs
	./builds/discs

stage: native-stage wasm-stage
native-stage: bundle
	test -n "$(PREFIX)"
	X2C_HOME="$(PREFIX)" "$(X2C)" install "$(BUNDLE_DIR)/gpu-native.tar.gz"

# Native bundle installation owns the package directory. Add the optional
# browser profile after it, so reinstalling both replaces them in order.
wasm-stage: native-stage $(WEB_STAGED)/builds/gpu.native.rsp
	mkdir -p "$(PREFIX)/packages/gpu/wasm" "$(PREFIX)/packages/gpu/tools"
	cp -R "$(WEB_STAGED)/src" "$(WEB_STAGED)/builds" "$(PREFIX)/packages/gpu/wasm/"
	mkdir -p "$(PREFIX)/packages/gpu/emdawnwebgpu_pkg"
	cp -R "$(WEB_PORT)/." "$(PREFIX)/packages/gpu/emdawnwebgpu_pkg/"
	cp tools/wasm-cc "$(PREFIX)/packages/gpu/tools/"

wasm-dependency:
	CC=emcc AR=emar $(DEPS_TOOL) prepare "$(WASM_MANIFEST)"
	@cd "$(WEB_PORT)/webgpu/include" && $(CHECK_SHA256) "$(CURDIR)/headers-wasm.sha256"

builds/gpu-platform.o: $(HOST_SOURCE) src/gpu-private.h src/gpu-raw.h $(DEPENDENCY_MANIFEST) | builds $(DEPENDENCY_PREREQUISITE)
	$(CC) -O2 $(HOST_FLAGS) -I src -I "$(GPU_DAWN_PREFIX)/include" -c $< -o $@

builds/libgpu-platform.a: builds/gpu-platform.o
	$(AR) rcs $@ $<

$(PACKAGE_ARCHIVE) $(PACKAGE_RESPONSE): builds/libgpu-platform.a
$(PACKAGE_ARCHIVE): builds/shapes-shader.c

$(STAGED)/builds/gpu.native.rsp: $(PACKAGE_ARCHIVE) $(PACKAGE_RESPONSE) src/gpu-host.h src/gpu-raw.h Makefile
	$(MAKE) bundle

builds/discs-shader.c: examples/discs.wgsl tools/embed-wgsl | builds
	tools/embed-wgsl discs_shader $< > $@

builds/shapes-shader.c: src/shapes.wgsl tools/embed-wgsl | builds
	tools/embed-wgsl gpu_shapes_wgsl $< > $@

builds/discs: examples/discs.x examples/discs-shader.h builds/discs-shader.c $(STAGED)/builds/gpu.native.rsp
	$(X2C) build -O2 --package-dir $(dir $(STAGED)) --c-include-dir examples \
	  --build-dir builds/native-demo --output $@ examples/discs.x builds/discs-shader.c

builds/scatter: examples/scatter.x $(STAGED)/builds/gpu.native.rsp
	$(X2C) build -O2 --package-dir $(dir $(STAGED)) \
	  --build-dir builds/native-scatter --output $@ $<

ifeq ($(shell uname -s),Darwin)
.PHONY: check-offscreen
check-offscreen: builds/discs-offscreen builds/scatter-offscreen
	@builds/discs-offscreen --verify-resize > builds/discs-offscreen.log 2>&1 || { cat builds/discs-offscreen.log; exit 1; }
	@grep -F 'Verified 300000 particle positions across resize' builds/discs-offscreen.log
	builds/scatter-offscreen

builds/offscreen-mac.o: tests/offscreen-mac.m $(STAGED)/builds/gpu.native.rsp
	$(CC) -fobjc-arc -I src -I "$(STAGED)/native/include" -c $< -o $@

builds/discs-offscreen: examples/discs.x examples/discs-shader.h builds/discs-shader.c builds/offscreen-mac.o
	$(X2C) build -O2 --package-dir $(dir $(STAGED)) --c-include-dir examples \
	  --build-dir builds/native-discs-offscreen --output $@ $< builds/discs-shader.c builds/offscreen-mac.o

builds/scatter-offscreen: examples/scatter.x builds/offscreen-mac.o
	$(X2C) build -O2 --package-dir $(dir $(STAGED)) \
	  --build-dir builds/native-scatter-offscreen --output $@ $< builds/offscreen-mac.o
endif

# Reuse the native translation of the package interface with a different C host.
web-discs: builds/web/discs.js builds/web/index.html
builds/web/libgpu.a: builds/gpu.c builds/shapes-shader.c src/gpu-core.c src/gpu-host.h src/gpu-private.h src/gpu-raw.h web/gpu-web.c $(WASM_MANIFEST) headers-wasm.sha256 tools/wasm-cc Makefile | wasm-dependency
	mkdir -p $(@D)
	$(X2C) build --kind static-library $(WASM_FLAGS) --c-include-dir src \
	  --build-dir builds/wasm-package --output $@ builds/gpu.c builds/shapes-shader.c src/gpu-core.c web/gpu-web.c

$(WEB_STAGED)/builds/gpu.native.rsp: builds/web/libgpu.a src/gpu-host.h src/gpu-raw.h
	mkdir -p $(WEB_STAGED)/src $(WEB_STAGED)/builds
	cp src/gpu.x src/gpu-host.h src/gpu-raw.h $(WEB_STAGED)/src/
	cp builds/gpu.h builds/gpu.xi builds/web/libgpu.a $(WEB_STAGED)/builds/
	mkdir -p $(WEB_STAGED)/src/webgpu
	cp $(WEB_PORT)/webgpu/include/webgpu/webgpu.h $(WEB_STAGED)/src/webgpu/
	touch $@

builds/web/libdiscs.a: examples/discs.x examples/discs-shader.h builds/discs-shader.c $(WEB_STAGED)/builds/gpu.native.rsp
	$(X2C) build --kind static-library $(WASM_FLAGS) --package-dir $(dir $(WEB_STAGED)) \
	  --c-include-dir examples --build-dir builds/wasm-demo --output $@ examples/discs.x builds/discs-shader.c

builds/web/discs.js: builds/web/libdiscs.a $(WEB_STAGED)/builds/gpu.native.rsp $(WASM_RUNTIME) Makefile
	$(WASM) -sDEFAULT_TO_CXX -O2 $< $(WEB_STAGED)/builds/libgpu.a -Wl,--whole-archive $(WASM_RUNTIME) \
	  -Wl,--no-whole-archive -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web \
	  -sALLOW_MEMORY_GROWTH=1 -o $@

builds/web/libscatter.a: examples/scatter.x $(WEB_STAGED)/builds/gpu.native.rsp
	$(X2C) build --kind static-library $(WASM_FLAGS) --package-dir $(dir $(WEB_STAGED)) \
	  --build-dir builds/wasm-scatter --output $@ $<

builds/web/scatter.js: builds/web/libscatter.a $(WEB_STAGED)/builds/gpu.native.rsp $(WASM_RUNTIME) Makefile
	$(WASM) -sDEFAULT_TO_CXX -O2 $< $(WEB_STAGED)/builds/libgpu.a -Wl,--whole-archive $(WASM_RUNTIME) \
	  -Wl,--no-whole-archive -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web \
	  -sALLOW_MEMORY_GROWTH=1 -o $@

builds/web/scatter.html: web/discs.html
	mkdir -p $(@D)
	sed -e 's/300,000 discs/gpu.x scatterplot/' -e 's/discs.js/scatter.js/' \
	  -e 's/Moving colored particles/Scatterplot/' $< > $@

builds/web/index.html: web/discs.html
	mkdir -p $(@D)
	cp $< $@

PORT_NUMBER ?= 4418
serve-discs: web-discs
	python3 -u -m http.server $(PORT_NUMBER) --bind 127.0.0.1 --directory builds/web
