# Invoke from packages/x2cui alongside its Makefile.
vpath examples/%.x ../..
IDE := ../../examples/ide
SAMPLES := foreach.x power/iterators.x power/match.x magic/fields.x
builds/ide builds/web/ide.rsp: $(IDE)/host.h
builds/web/ide.js: WEB_NATIVE := builds/web/ide-host.o
builds/web/ide.js: WASM_LINK += --embed-file ../../wasm/terminal/hello.x@wasm/terminal/hello.x \
  $(foreach file,$(SAMPLES),--embed-file ../../examples/$(file)@examples/$(file))
builds/web/ide.js: builds/web/ide-host.o ../../wasm/terminal/hello.x $(addprefix ../../examples/,$(SAMPLES))
builds/web/ide-host.o: $(IDE)/host.c $(IDE)/host.h $(WASM_MANIFEST) | builds/web/ide.rsp
	$(WASM_CC) -Os -I$(WASM_CUI)/include -c $< -o $@
builds/ide: PACKAGE_C_FLAGS += --c-include-dir ../../examples
builds/web/ide.rsp: export CPATH := $(abspath ../../examples)

.PHONY: ide
ide: builds/web/ide.js
	@test -n "$(PUBLIC)" && test -f "$(PUBLIC)/try/translate.mjs" || \
	  { echo "Set PUBLIC to a local site with the /try compiler assets."; exit 1; }
	mkdir -p "$(PUBLIC)/try"
	cp $(IDE)/webmcp.mjs $(IDE)/compiler.mjs $(IDE)/expand.mjs builds/web/ide.js builds/web/ide.wasm "$(PUBLIC)/try/"
	node $(IDE)/build-components.mjs "$(PUBLIC)/try/components.mjs"
