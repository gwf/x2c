# Stage the optional CUI adapter after installing gpu and x2cui.
PREFIX ?= $(abspath ../builds/installed)
GPU_PACKAGE := $(PREFIX)/packages/gpu
CUI_PACKAGE := $(PREFIX)/packages/x2cui
NATIVE_CUI_INCLUDE ?= $(CUI_PACKAGE)/native/include
WASM_CUI_INCLUDE ?= $(CUI_PACKAGE)/wasm/include
GPU_WASM_CC ?= $(GPU_PACKAGE)/tools/wasm-cc
WASM_AR ?= emar
WASM_CPPFLAGS ?= $(CPPFLAGS)
WASM_CFLAGS ?= $(CFLAGS)

BUILD := ../builds/cui
HEADERS := cui-present.h cui-gpu.h
UNITS := cui-present cui-gpu cui-shader

.DEFAULT_GOAL := stage
.PHONY: stage native-stage wasm-stage stage-headers force clean

stage: native-stage wasm-stage

native-stage: $(BUILD)/native/libgpu-cui.a stage-headers
	mkdir -p "$(GPU_PACKAGE)/builds"
	install -m 644 "$<" "$(GPU_PACKAGE)/builds/libgpu-cui.a"

wasm-stage: $(BUILD)/wasm/libgpu-cui.a stage-headers
	mkdir -p "$(GPU_PACKAGE)/wasm/builds"
	install -m 644 "$<" "$(GPU_PACKAGE)/wasm/builds/libgpu-cui.a"

clean:
	rm -rf "$(BUILD)"

stage-headers:
	mkdir -p "$(GPU_PACKAGE)/cui"
	install -m 644 $(HEADERS) "$(GPU_PACKAGE)/cui"

$(BUILD)/cui-shader.c: cui.wgsl ../tools/embed-wgsl
	mkdir -p $(@D)
	../tools/embed-wgsl gpu_cui_wgsl "$<" > "$@.tmp"
	mv "$@.tmp" "$@"

$(BUILD)/native/%.o: %.c $(HEADERS) $(BUILD)/native/config Makefile
	mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -O2 -I "$(GPU_PACKAGE)/src" -I "$(GPU_PACKAGE)/native/include" -I "$(NATIVE_CUI_INCLUDE)" -MMD -MP -c "$<" -o "$@"

$(BUILD)/wasm/%.o: %.c $(HEADERS) $(BUILD)/wasm/config Makefile
	mkdir -p $(@D)
	"$(GPU_WASM_CC)" $(WASM_CPPFLAGS) $(WASM_CFLAGS) -O2 -I "$(GPU_PACKAGE)/wasm/src" -I "$(WASM_CUI_INCLUDE)" -MMD -MP -c "$<" -o "$@"

$(BUILD)/native/cui-shader.o: $(BUILD)/cui-shader.c $(BUILD)/native/config Makefile
	mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -O2 -c "$<" -o "$@"

$(BUILD)/wasm/cui-shader.o: $(BUILD)/cui-shader.c $(BUILD)/wasm/config Makefile
	mkdir -p $(@D)
	"$(GPU_WASM_CC)" $(WASM_CPPFLAGS) $(WASM_CFLAGS) -O2 -c "$<" -o "$@"

# Keep object reuse valid when staging against a different installed profile.
$(BUILD)/native/config: force
	mkdir -p $(@D)
	@printf '%s\n' "$(CC)" "$(CPPFLAGS)" "$(CFLAGS)" "$(GPU_PACKAGE)" "$(NATIVE_CUI_INCLUDE)" > "$@.tmp"
	@if cmp -s "$@.tmp" "$@"; then rm "$@.tmp"; else mv "$@.tmp" "$@"; fi

$(BUILD)/wasm/config: force
	mkdir -p $(@D)
	@printf '%s\n' "$(GPU_WASM_CC)" "$(WASM_CPPFLAGS)" "$(WASM_CFLAGS)" "$(GPU_PACKAGE)" "$(WASM_CUI_INCLUDE)" > "$@.tmp"
	@if cmp -s "$@.tmp" "$@"; then rm "$@.tmp"; else mv "$@.tmp" "$@"; fi

$(BUILD)/native/libgpu-cui.a: $(addprefix $(BUILD)/native/,$(addsuffix .o,$(UNITS)))
	$(AR) rcs "$@" $^

$(BUILD)/wasm/libgpu-cui.a: $(addprefix $(BUILD)/wasm/,$(addsuffix .o,$(UNITS)))
	$(WASM_AR) rcs "$@" $^

-include $(foreach target,native wasm,$(addprefix $(BUILD)/$(target)/,$(addsuffix .d,cui-present cui-gpu)))
