PACKAGE := file_store
include ../package.mk

PACKAGE_C_FLAGS := --c-include-dir src
# Compile-time helpers link native dependencies, not the public x2c archive.
SUPPORT_SOURCES := $(PACKAGE_NATIVE)
PACKAGE_NATIVE :=
PACKAGE_LINK := $(CURDIR)/builds/libfile_store_support.a
DEPENDENCY_MANIFEST := bundle.json

$(PACKAGE_ARCHIVE) $(PACKAGE_RESPONSE): builds/libfile_store_support.a

builds/libfile_store_support.a: $(SUPPORT_SOURCES) src/file-store-platform.h package-build-force | builds
	$(X2C) build --kind static-library --output $@ --build-dir builds/support \
	  $(PACKAGE_C_FLAGS) $(SUPPORT_SOURCES)

.PHONY: run web
check: test run
short-example example: builds/note
run: builds/note
	./builds/note

WASM_CC := $(CURDIR)/tools/wasm-cc
WASM_RUNTIME := $(ROOT)/builds/wasm/libx2c.a
web: builds/web/libfile_store.a builds/web/libfile_store_support.a

builds/web/libfile_store.a: $(PACKAGE_GENERATED) package-build-force
	mkdir -p builds/web
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar -Os \
	  --build-dir builds/web/cc --output $@ --c-include-dir src \
	  $(PACKAGE_GENERATED)

builds/web/libfile_store_support.a: $(SUPPORT_SOURCES) src/file-store-platform.h package-build-force
	mkdir -p builds/web
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar -Os \
	  --build-dir builds/web/support --output $@ --c-include-dir src $(SUPPORT_SOURCES)

builds/test-file-store: tests/test-file-store.x tests/fixture.c $(PACKAGE_CONSUMER_DEPS) | builds
	$(X2C) build --output $@ --build-dir builds/test-file-store-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) --x-include-dir $(ROOT)/unittest \
	  tests/test-file-store.x tests/fixture.c $(ROOT)/unittest/test-support.x \
	  $(ROOT)/unittest/match-recursive.x $(ROOT)/unittest/test-macros.x

.PHONY: web-test
web-test: builds/web/test-file-store.js builds/web/test-file-store.html

builds/web/test-file-store.a: tests/test-file-store.x tests/fixture.c $(PACKAGE_CONSUMER_DEPS)
	$(X2C) build --kind static-library --cc $(WASM_CC) --ar emar --meta-cc cc -Os \
	  --output $@ --build-dir builds/web/test-file-store-build \
	  $(PACKAGE_X_FLAGS) $(PACKAGE_C_FLAGS) --x-include-dir $(ROOT)/unittest \
	  tests/test-file-store.x tests/fixture.c $(ROOT)/unittest/test-support.x \
	  $(ROOT)/unittest/match-recursive.x $(ROOT)/unittest/test-macros.x

builds/web/test-file-store.js: builds/web/test-file-store.a builds/web/libfile_store.a builds/web/libfile_store_support.a $(WASM_RUNTIME) Makefile
	$(WASM_CC) -Os $< builds/web/libfile_store.a builds/web/libfile_store_support.a \
	  -Wl,--whole-archive $(WASM_RUNTIME) -Wl,--no-whole-archive \
	  -o $@ -sALLOW_MEMORY_GROWTH=1 -sEXIT_RUNTIME=1 \
	  -sINITIAL_MEMORY=64MB -sMAXIMUM_MEMORY=1GB -sSTACK_SIZE=8MB \
	  -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1 -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=web

builds/web/test-file-store.html: tests/browser.html
	mkdir -p builds/web
	cp $< $@
