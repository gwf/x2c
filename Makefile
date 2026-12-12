###############################################################################
# Makefile for the x2c compiler
###############################################################################
include etc/make-command.mk
include etc/help.mk
include etc/branch.mk
include etc/build-config.mk
###############################################################################
.DEFAULT_GOAL := build
.SUFFIXES:
.DELETE_ON_ERROR:

CORE_TARGETS = build build-safe commands commands-check verify examples \
	check precommit agent-pr-check sanity-check clean help stats
BUILD_TARGETS = build-install bootstrap-build bootstrap-refresh \
	stage-1 stage-2 stage-3 packages runtime-pic python-wheel wasm-runtime \
	wasm-runtime-threads \
	wasm-runtime-tasks
VERIFY_TARGETS = verify-sanitize verify-fixtures verify-fixtures-update \
	proof-artifact-atomicity proof-raw-symbols proof-conformance \
	proof-cold-collection \
	build-recovery check-native-modules packages-check tools-check \
	python-check
DIFF_TARGETS = stage-diff-0 stage-diff-1 stage-diff-2 stage-diff-3 \
	stage-diff-all
DOC_TARGETS = doc-generate doc-check doc-examples doc-outputs doc-build doc-pdf \
	doc-serve \
	examples-update
SITE_TARGETS = site site-build site-check site-serve
BENCHMARK_TARGETS = bm-all bm-scan bm-string bm-list bm-block-buffer \
	bm-scope bm-file bm-logger bm-iter bm-exception bm-var bm-varops \
	bm-map bm-map-standard-smoke bm-map-standard-campaign \
	bm-map-u32-smoke bm-map-u32-campaign bm-compiler bm-build-scaling \
	bm-match-cache bm-c2x2c performance-snapshot
SHOOTOUT_TARGETS = shoot-check shoot-run shoot-update shoot-calibrate
CONFIG_TARGETS = configure configure-packages config-debug config-optimize \
	config-show clean-all
INSTALL_TARGETS = install uninstall dist
COMPAT_TARGETS = unittest docs bootstrap debug

.PHONY: $(CORE_TARGETS) $(BUILD_TARGETS) $(VERIFY_TARGETS) \
	$(DIFF_TARGETS) $(DOC_TARGETS) \
	$(SITE_TARGETS) \
	$(BENCHMARK_TARGETS) $(SHOOTOUT_TARGETS) \
	$(CONFIG_TARGETS) $(INSTALL_TARGETS) $(COMPAT_TARGETS) \
	bootstrap-ready \
	check-after-precommit rebuild-from-bootstrap
# Stage-0 bootstrap artifacts we expect before incremental builds/tests.
BOOTSTRAP_SENTINEL = bin/x2c-bootstrap
STAGE0_X2C ?= ./builds/0/x2c
STATS_COLOR ?= auto
COMMAND_NAMES = $(shell cut -d'|' -f1 commands/manifest.txt)
# Commands load native modules, which bind to the command's own runtime, so
# they link the whole runtime archive like the compiler.
COMMAND_OS := $(shell uname -s)
COMMAND_LINK_FLAGS =
ifeq ($(COMMAND_OS),Darwin)
COMMAND_LINK_FLAGS = -Wl,-force_load,builds/0/libx2c.a
endif
ifeq ($(COMMAND_OS),Linux)
COMMAND_LINK_FLAGS = -Xlinker -export-dynamic \
	-Wl,--whole-archive,builds/0/libx2c.a,--no-whole-archive
endif

bootstrap-ready: configure
	@if [ ! -f $(BOOTSTRAP_SENTINEL) ]; then \
		echo "[bootstrap] Missing $(BOOTSTRAP_SENTINEL); running " \
			"'make build-safe' first..."; \
		$(MAKE) build-safe; \
	fi

##@ Getting started
configure:						## Report core build prerequisites
	@./configure

configure-packages:					## Report package build prerequisites
	@./configure --packages

build: bootstrap-ready					## Build the runtime and compiler; rewrites stale lib/x2c.x, src/linked-meta.x, and etc/meta-queries.x
	$(MAKE) -C include all
	$(MAKE) -C lib x2c.x
	$(MAKE) meta-generated
	$(PARALLEL_MAKE) -C builds x2c

# Classification depends on source bodies and the compiler that analyzes them.
# Content checks also catch provider changes within one Make timestamp tick.
# The stamp holds its outputs' checksums, so an output that a restore or merge
# replaced is generated again.
META_INPUTS := $(shell find src lib etc -type f \
  \( -name '*.x' -o -name '*.h' -o -name '*.xlisp' \) \
  ! -path src/linked-meta.x ! -path etc/meta-queries.x | LC_ALL=C sort) \
  tools/gen-linked-meta.sh tools/gen-meta-queries.sh \
  tools/sources.sh Makefile
META_OUTPUTS := src/linked-meta.x etc/meta-queries.x
.PHONY: meta-generated meta-inputs-force
meta-generated: debug/meta-inputs.list
	$(MAKE) debug/meta-generated.stamp
meta-inputs-force:

ifneq ($(words $(wildcard $(META_OUTPUTS))),2)
.PHONY: debug/meta-generated.stamp
endif

debug/meta-inputs.list: meta-inputs-force
	@mkdir -p debug
	@cksum $(META_INPUTS) "$$(command -v "$${X2C:-bin/x2c-bootstrap}")" >$@.tmp
	@if cmp -s $@.tmp $@; then rm $@.tmp; \
	  else mv $@.tmp $@; rm -f debug/meta-generated.stamp; fi
	@cksum $(META_OUTPUTS) 2>/dev/null | \
	  cmp -s - debug/meta-generated.stamp || rm -f debug/meta-generated.stamp

debug/meta-generated.stamp: $(META_INPUTS)
	@set -e; dump=$@.dump; trap 'rm -f "$$dump"' EXIT; \
	  tools/gen-linked-meta.sh src/linked-meta.x "$$dump"; \
	  tools/gen-meta-queries.sh etc/meta-queries.x "$$dump"; \
	  cksum $(META_OUTPUTS) >$@

build-safe: configure					## Conservatively rebuild the compiler
	$(MAKE) -C bootstrap clean
	$(MAKE) bootstrap-build
	$(MAKE) rebuild-from-bootstrap

rebuild-from-bootstrap:
	$(MAKE) -C builds clean
	$(MAKE) build

commands: build					## Build checkout external commands; build rewrites stale generated sources
	@$(MAKE) --no-print-directory command-artifacts

LSP_LINT_SOURCES := $(addprefix commands/lint/,lint.x tokens.x declarations.x idioms.x fix.x)

.PHONY: command-artifacts
command-artifacts:
	@mkdir -p builds/0/libexec builds/0/commands
	@cp commands/manifest.txt builds/0/libexec/commands.txt
	@. commands/parallel.sh; \
	  for name in $(filter-out build,$(COMMAND_NAMES)); do \
	    shared=; [ "$$name" != lsp ] || shared="$(LSP_LINT_SOURCES)"; \
	    parallel_start "x2c-$$name" $(STAGE0_X2C) build --plain \
	      -j $(BUILD_JOBS) --build-dir "builds/0/commands/$$name-cc" \
	      --output "builds/0/libexec/x2c-$$name" \
	      --x-include-dir . --x-include-dir src \
	      --c-include-dir builds/0/src \
	      $(COMMAND_LINK_FLAGS) \
	      commands/$$name/*.x $$shared builds/0/commands/identity.x \
	      builds/0/libx2c-dev.a; \
	  done; \
	  parallel_wait

commands-check: commands				## Run external command smoke tests
	@. commands/parallel.sh; \
	  for name in $(COMMAND_NAMES); do \
	    parallel_start "$$name" sh "commands/$$name/tests/run.sh"; \
	  done; \
	  parallel_wait

examples: build						## Check curated examples
	$(MAKE) -C examples check

# packages/Makefile lists the packages; each package's Makefile names its
# applications and its own `check`.
packages: configure-packages				## Build packages and examples
	$(MAKE) build
	$(MAKE) -C packages examples
	$(MAKE) -C examples/packages/http-json-releases build
	$(MAKE) -C examples/apps/notes build

# Optional: the completed packages need a prepared dependency cache, so this
# stays out of check and precommit. Run it after a compiler or runtime change
# that could reach a package client.
packages-check: build					## Test the completed packages
	$(MAKE) -C packages check
	$(MAKE) -C examples/packages/http-json-releases test
	$(MAKE) -C examples/apps/notes check

check: build						## Run extended checks; build rewrites stale generated sources
	time $(MAKE) doc-check
	$(MAKE) check-after-precommit
	$(MAKE) stage-diff-all

check-after-precommit:
	time $(MAKE) proof-artifact-atomicity
	time $(MAKE) verify
# Example checks are optional.
# Run `make examples doc-examples` manually.
	time $(MAKE) doc-outputs

clean:							## Remove ordinary generated output
	$(MAKE) -C builds clean
	$(MAKE) -C include clean
	$(MAKE) -C examples clean
	$(MAKE) -C unittest clean

help: export PRINT_HELP_PYSCRIPT := $(PRINT_HELP_PYSCRIPT)
help:							## Show grouped Make targets
	@python3 -c "$$PRINT_HELP_PYSCRIPT" < $(firstword $(MAKEFILE_LIST))

stats:							## Show repository statistics
	@python3 tools/repo-metrics.py --summary --color="$(STATS_COLOR)"

##@ Maintainer readiness

# `stage-diff-0` requires the refreshed bootstrap to reproduce stage 0, so the
# compiler is at its fixed point. Stage 1 adds the build with fatal warnings
# and `-Werror`; a further stage would compile the same C with the same flags.
# `make stage-3` and `stage-diff-all` run the later rounds on demand, and the
# nightly snapshot runs them every day.
precommit: build					## Readiness sequence, not a commit prerequisite; rewrites bootstrap/ and stale generated sources
	$(MAKE) bootstrap-refresh
# Refresh already compiles the clean bootstrap from the current C/H.
	$(MAKE) rebuild-from-bootstrap
	$(MAKE) stage-1
	$(MAKE) stage-diff-0
	$(MAKE) stage-diff-1

# After precommit, these checks share no outputs, so they run at once, each
# with its own log under debug/agent-pr-check. Precommit made the build and
# stage 1, so the steps do not remake them. The commands are made first
# because the CLI probe in verify reads their manifest, and the atomicity
# proof runs first because verify cleans unittest/build, where it works.
AGENT_PR_STEPS = doc-check proof-cold-collection verify doc-outputs \
	commands-check

agent-pr-check:					## Run the complete pull request check once; rewrites bootstrap/ and stale generated sources
	time $(MAKE) precommit
	time $(MAKE) commands proof-artifact-atomicity
	time tools/run-make-steps.sh debug/agent-pr-check \
		-o build -o stage-1 -o commands -- $(AGENT_PR_STEPS)

sanity-check: bootstrap-refresh			## Prove bootstrap recovery and self-hosting; rewrites bootstrap/ and stale generated sources
# Refresh compiles the clean bootstrap; stage-3 cleans and rebuilds stages 0-3.
	$(MAKE) stage-3

##@ Build and stages
build-install: commands					## Install this compiler in bin
	$(STAGE0_X2C) script etc/x2c-payload.x commands --prefix "$(CURDIR)"
	cp tools/app-package/app-package ./bin/x2c-app-package
	rm -f ./bin/x2c-$(BRANCH)
	cp builds/0/x2c ./bin/x2c-$(BRANCH)
	rm -f ./bin/x2c
	ln -s x2c-$(BRANCH) ./bin/x2c

bootstrap-build:					## Build the bootstrap compiler
	$(PARALLEL_MAKE) -C bootstrap

bootstrap-refresh: build				## Refresh the portable bootstrap
	$(MAKE) -C bootstrap realclean
	cp builds/0/lib/*.[ch] bootstrap/lib/
	cp builds/0/src/*.[ch] bootstrap/src/
	@set -e; for area in lib src; do \
		for directory in builds/0/$$area/*/; do \
			[ ! -d "$$directory" ] || cp -R "$${directory%/}" bootstrap/$$area/; \
		done; \
	done
	$(MAKE) bootstrap-build

stage-1: build						## Build through compiler stage 1
	$(PARALLEL_MAKE) -C builds test

stage-2: build						## Build through compiler stage 2
	$(PARALLEL_MAKE) -C builds selftest

stage-3: bootstrap-ready				## Clean builds/ and build stages 0 to 3; rewrites no tracked file
	time $(PARALLEL_MAKE) -C builds stresstest

# A runtime image is a shared object. Hosts other than macOS need its
# runtime compiled as position-independent code, kept beside the ordinary
# archive where `x2c build --kind module --export-runtime` looks for it.
runtime-pic: build					## Build the position-independent runtime for runtime images
	@mkdir -p builds/0/lib-pic
	@ls builds/0/lib/*.c | xargs -P $(BUILD_JOBS) -I{} sh -c \
	  '$(CC) $(BUILD_CFLAGS) -fPIC -iquote builds/0/lib -iquote include/x2c \
	    -c "{}" -o "builds/0/lib-pic/$$(basename "{}" .c).o"'
	$(AR) rcs builds/0/libx2c-pic.a.new \
	  $(patsubst builds/0/lib/%.c,builds/0/lib-pic/%.o,\
	    $(wildcard builds/0/lib/*.c))
	@mv builds/0/libx2c-pic.a.new builds/0/libx2c-pic.a

# The Python wheel ships an installation of this build. Linux links the
# bridge against the position-independent runtime.
PYTHON ?= python3
python-wheel: commands $(if $(filter Darwin,$(shell uname -s)),,runtime-pic)	## Build the Python wheel in packages/python/builds/dist
	@$(MAKE) --no-print-directory install \
	  PREFIX=$(CURDIR)/packages/python/builds/home \
	  >debug/python-install.log 2>&1 || { tail -20 debug/python-install.log; exit 1; }
	$(PYTHON) packages/python/wheel.py wheel

# Reuse stage zero's runtime C without adding another target to its build.
WASM_CC ?= emcc
WASM_AR ?= emar
WASM_CFLAGS ?= -fsigned-char -Os -m64 -sSUPPORT_LONGJMP=emscripten
wasm-runtime: build					## Build the optional Memory64 runtime
	@mkdir -p builds/wasm/lib
	@set -e; for c in builds/0/lib/*.c; do \
	  $(WASM_CC) $(WASM_CFLAGS) -iquote builds/0/lib -iquote include/x2c \
	    -c "$$c" -o "builds/wasm/lib/$$(basename "$$c" .c).o"; \
	done
	@rm -f builds/wasm/libx2c.a
	$(WASM_AR) rcs builds/wasm/libx2c.a \
	  $(patsubst builds/0/lib/%.c,builds/wasm/lib/%.o,\
	    $(wildcard builds/0/lib/*.c))

# Pthread objects cannot be mixed with the default single-threaded archive.
# Browsers need COOP/COEP headers; Node can grow beyond the prewarmed pool.
wasm-runtime-threads: build				## Build the optional Memory64 pthread runtime
	@mkdir -p builds/wasm/threads/lib
	@set -e; for c in builds/0/lib/*.c; do \
	  $(WASM_CC) $(WASM_CFLAGS) -pthread -iquote builds/0/lib -iquote include/x2c \
	    -c "$$c" -o "builds/wasm/threads/lib/$$(basename "$$c" .c).o"; \
	done
	@rm -f builds/wasm/threads/libx2c.a
	$(WASM_AR) rcs builds/wasm/threads/libx2c.a \
	  $(patsubst builds/0/lib/%.c,builds/wasm/threads/lib/%.o,\
	    $(wildcard builds/0/lib/*.c))

wasm-runtime-tasks: build				## Build the optional Memory64 Asyncify runtime
	@mkdir -p builds/wasm/tasks/lib
	@set -e; for c in builds/0/lib/*.c; do \
	  $(WASM_CC) $(WASM_CFLAGS) -DX2C_WASM_TASKS -iquote builds/0/lib -iquote include/x2c \
	    -c "$$c" -o "builds/wasm/tasks/lib/$$(basename "$$c" .c).o"; \
	done
	@rm -f builds/wasm/tasks/libx2c.a
	$(WASM_AR) rcs builds/wasm/tasks/libx2c.a \
	  $(patsubst builds/0/lib/%.c,builds/wasm/tasks/lib/%.o,\
	    $(wildcard builds/0/lib/*.c))

##@ Verification and proofs
# The CLI probe runs x2c-package and x2c-new, whose embedded identity must
# match the current compiler.
verify: commands					## Build the compiler and commands, then run unit suites, compiler fixtures, and probes; build rewrites stale generated sources
	$(STAGE0_X2C) script unittest/probes/run-suite-coverage
	$(MAKE) -C unittest clean
	$(PARALLEL_MAKE) -C unittest test-all
	$(PARALLEL_MAKE) -C unittest compiler-fixtures scope-probes \
		error-probes varops-probes
	# thread_suite alone proves suites do not rely on earlier registration.
	(cd ./unittest && X2C_SCOPE_ACCOUNTING=1 ./test-all thread_suite)
	(cd ./unittest && X2C_SCOPE_ACCOUNTING=1 ./test-all)

verify-sanitize: build					## Run tests under ASan and UBSan
	$(PARALLEL_MAKE) -C unittest sanitizer

verify-fixtures: commands				## Check compiler phase fixtures
	$(MAKE) -C unittest compiler-fixtures

verify-fixtures-update: build				## Rewrite compiler fixture output
	$(MAKE) -C unittest update-compiler-fixtures

proof-artifact-atomicity:				## Prove artifact updates are atomic
	$(STAGE0_X2C) script unittest/probes/run-artifact-atomicity

build-recovery: build					## Check incremental build recovery
	$(STAGE0_X2C) script unittest/probes/run-build-recovery

proof-raw-symbols: build				## Check raw symbol collection parity
	./unittest/probes/run-raw-symbol-sweep.sh

proof-cold-collection: stage-1				## Check stage 1 against a cold translation
	./tools/check-cold-collection.sh

proof-conformance: build ## Optional runtime conformance comparison between prelude and live symbol modes
	$(STAGE0_X2C) script tools/check-conformance-coherence

check-native-modules: commands			## Build, load, and reject native modules
	./unittest/probes/run-native-modules.sh
	./unittest/probes/run-runtime-native-module.sh

# Optional: no gate runs the Python scoreboard. `linux` in place of `run`
# fills the Linux x86-64 cells from containers.
python-check: python-wheel				## Optional: run and print the Python scoreboard
	$(PYTHON) packages/python/harness/scoreboard.py run

# Optional: no gate runs these offline probes of the Python tools. They build
# nothing and use temporary directories, stubs, and synthetic records.
TOOL_TESTS = agent-failure build-scaling build-scaling-history examples \
	gate-state harness-metrics integrate-dev performance-snapshot

tools-check:						## Run the optional offline probes of the Python tools
	@set -e; for name in $(TOOL_TESTS); do \
	  echo "tools/test-$$name.py"; \
	  python3 "tools/test-$$name.py"; \
	done
	python3 tools/app-package/test-package.py

##@ Stage comparison
stage-diff-0:						## Compare bootstrap and stage 0
	./tools/check-generated-stages.sh bootstrap builds/0

stage-diff-1:						## Compare stages 0 and 1
	./tools/check-generated-stages.sh builds/0 builds/1

stage-diff-2:						## Compare stages 1 and 2
	./tools/check-generated-stages.sh builds/1 builds/2

stage-diff-3:						## Compare stages 2 and 3
	./tools/check-generated-stages.sh builds/2 builds/3

stage-diff-all: stage-3				## Compare every generated stage
	$(MAKE) stage-diff-0
	$(MAKE) stage-diff-1
	$(MAKE) stage-diff-2
	$(MAKE) stage-diff-3

##@ Documentation and examples
doc-generate:						## Regenerate derived documentation
	$(STAGE0_X2C) script tools/gen-module-catalog --write
	$(STAGE0_X2C) script tools/gen-api-reference --write
	$(STAGE0_X2C) script tools/gen-llms-txt --write

doc-check: build					## Check documentation drift; build rewrites stale generated sources
	$(STAGE0_X2C) script tools/check-docs
	$(STAGE0_X2C) script tools/gen-llms-txt --check

doc-examples: build					## Build, then compile every example in the book; build rewrites stale generated sources
	$(STAGE0_X2C) script tools/check-doc-examples

doc-outputs: build					## Run book examples that show output
	$(STAGE0_X2C) script tools/check-doc-examples --outputs

doc-build: site/node_modules/.package-lock.json		## Render the documentation book
	@command -v mdbook >/dev/null 2>&1 || { \
		echo "mdbook not installed; run: cargo install mdbook --locked" >&2; \
		exit 1; \
	}
	mdbook build docs

PANDOC ?= pandoc
TYPST ?= typst

doc-pdf:						## Typeset the book as a PDF (Pandoc 3.12+, Typst 0.15+)
	@command -v $(PANDOC) >/dev/null 2>&1 && command -v $(TYPST) >/dev/null 2>&1 || { \
		echo "doc-pdf needs Pandoc 3.12+ and Typst 0.15+; on macOS run: brew install pandoc typst (see docs/README.md)" >&2; \
		exit 1; \
	}
	@$(PANDOC) --version | awk 'NR == 1 { split($$2, v, "."); if (v[1] < 3 || (v[1] == 3 && v[2] < 12)) { \
		print "doc-pdf needs Pandoc 3.12 or newer, found " $$2 "; see docs/README.md" > "/dev/stderr"; exit 1 } }'
	cd docs/src && SOURCE_DATE_EPOCH=$$(git log -1 --format=%ct) $(PANDOC) SUMMARY.md --from=commonmark_x --to=typst \
		--lua-filter=../../tools/book-pdf.lua --template=../book.typ \
		--syntax-highlighting=none --pdf-engine=$(TYPST) \
		--output=../x2c-book.pdf

doc-serve: site/node_modules/.package-lock.json		## Serve the book with live reload
	@command -v mdbook >/dev/null 2>&1 || { \
		echo "mdbook not installed; run: cargo install mdbook --locked" >&2; \
		exit 1; \
	}
	mdbook serve docs --open

site/node_modules/.package-lock.json: site/package.json site/package-lock.json
	npm ci --prefix site

site: site/node_modules/.package-lock.json		## Serve the complete site with live reload
	@command -v mdbook >/dev/null 2>&1 || { \
		echo "mdbook not installed; run: cargo install mdbook --locked" >&2; \
		exit 1; \
	}
	npm --prefix site run dev -- --host 127.0.0.1 --force

site-build: site/node_modules/.package-lock.json		## Render the public site and book
	@command -v mdbook >/dev/null 2>&1 || { \
		echo "mdbook not installed; run: cargo install mdbook --locked" >&2; \
		exit 1; \
	}
	npm --prefix site run build

site-check: site-build					## Check the rendered public site
	node site/scripts/check-built-site.mjs

site-serve: site-build					## Serve the complete public site
	npm --prefix site run preview -- --host 127.0.0.1

examples-update: build					## Rewrite expected example output
	$(MAKE) -C examples update

##@ Benchmarks
PERFORMANCE_ARGS ?=

performance-snapshot:					## Record representative performance
	python3 tools/performance-snapshot.py $(PERFORMANCE_ARGS)

RUNTIME_BENCHMARKS = bm-scan bm-string bm-list bm-block-buffer bm-scope \
	bm-file bm-logger bm-iter bm-exception bm-var bm-varops

bm-all: build						## Run the current runtime timings
	@set -e; for target in $(RUNTIME_BENCHMARKS); do \
		echo "x2c-performance-target,$$target"; \
		$(MAKE) $$target; \
	done

# Shared benchmark steps: translate and compile one focused benchmark
# ($(1) = source stem) with the build's flags, and the 5-sample run loop
# shared by the timing targets.
define RUN_X2C_BENCHMARK
	mkdir -p unittest/build/benchmarks
	./builds/0/x2c translate --out-dir unittest/build/benchmarks \
		unittest/benchmarks/$(1).x
	$(CC) $(BUILD_CFLAGS) -iquote include/x2c \
		unittest/build/benchmarks/$(1).c \
		-L builds/0 -lx2c -lm -o unittest/build/benchmarks/$(1)
endef

define RUN_BENCHMARK_SAMPLES
	@set -e; for sample in 1 2 3 4 5; do \
		echo "sample,$$sample"; \
		./unittest/build/benchmarks/$(1); \
	done
endef

bm-scan: build						## Run focused scanner timings
	$(call RUN_X2C_BENCHMARK,scan-hot-paths)
	./unittest/build/benchmarks/scan-hot-paths

bm-string: build					## Run focused String timings
	$(call RUN_X2C_BENCHMARK,string-hot-paths)
	$(call RUN_BENCHMARK_SAMPLES,string-hot-paths)

bm-list: build						## Run focused List timings
	$(MAKE) -C unittest benchmark-list

bm-block-buffer: build					## Run Block and Buffer timings
	$(call RUN_X2C_BENCHMARK,block-buffer-hot-paths)
	$(call RUN_BENCHMARK_SAMPLES,block-buffer-hot-paths)

bm-scope: build						## Run focused Scope timings
	$(MAKE) -C unittest scope-benchmark

bm-file: build						## Run focused File timings
	$(call RUN_X2C_BENCHMARK,file-hot-paths)
	X2C_SCOPE_ACCOUNTING=1 ./unittest/build/benchmarks/file-hot-paths

# Each Logger copy takes the build's flags and then its own optimization
# level, which wins.
bm-logger: build					## Run focused Logger timings
	mkdir -p unittest/build/benchmarks
	./builds/0/x2c translate --out-dir unittest/build/benchmarks \
		unittest/benchmarks/logger-hot-paths.x
	$(CC) $(BUILD_CFLAGS) -O0 -g -iquote include/x2c \
		unittest/build/benchmarks/logger-hot-paths.c \
		-L builds/0 -lx2c -lm \
		-o unittest/build/benchmarks/logger-hot-paths-debug
	$(CC) $(BUILD_CFLAGS) -O2 -iquote include/x2c \
		unittest/build/benchmarks/logger-hot-paths.c \
		-L builds/0 -lx2c -lm \
		-o unittest/build/benchmarks/logger-hot-paths-optimized
	@set -e; for mode in debug optimized; do \
		for sample in 1 2 3 4 5; do \
			echo "$$mode-sample,$$sample"; \
			./unittest/build/benchmarks/logger-hot-paths-$$mode; \
		done; \
	done

bm-iter: build						## Run focused Iter timings
	$(MAKE) -C unittest iter-benchmark

bm-exception: build					## Run focused exception timings
	$(MAKE) -C unittest exception-benchmark

bm-var: build						## Run existing Var hot paths
	$(call RUN_X2C_BENCHMARK,var-hot-paths)
	$(call RUN_BENCHMARK_SAMPLES,var-hot-paths)

bm-varops: build					## Check Var operator fast lanes
	./unittest/benchmarks/run-varops-hot-paths.sh

bm-map: build						## Compare Map with pinned klib khashl
	./unittest/benchmarks/hash-table/direct/run.sh

C2X2C_BENCHMARK_ARGS ?=

bm-c2x2c: build					## Compare end-to-end word counts with C
	CC="$(CC)" python3 tools/c2x2c-benchmark.py $(C2X2C_BENCHMARK_ARGS)

bm-map-standard-smoke: build			## Smoke-test recognized Map suites
	./unittest/benchmarks/hash-table/run-jackson.sh smoke matched
	./unittest/benchmarks/hash-table/run-jackson.sh smoke fixed-policy
	./unittest/benchmarks/hash-table/run-udb3.sh smoke

bm-map-standard-campaign: build			## Run full external Map campaign
	./unittest/benchmarks/hash-table/run-jackson.sh full matched
	./unittest/benchmarks/hash-table/run-jackson.sh full fixed-policy
	./unittest/benchmarks/hash-table/run-udb3.sh full

bm-map-u32-smoke: build				## Smoke-test runtime-free U32Map
	./unittest/benchmarks/hash-table/run.py smoke

bm-map-u32-campaign: build			## Run full runtime-free U32Map campaign
	./unittest/benchmarks/hash-table/run.py full

bm-compiler: stage-1					## Measure representative translation
	./unittest/benchmarks/run-compiler-translation.sh

bm-build-scaling: stage-2				## Measure size-normalized build cost
	./tools/build-scaling.py


bm-match-cache: stage-1					## Run Match cache acceptance gates
	./unittest/benchmarks/run-match-cache-benchmark.sh

##@ Shootout
shoot-check: build				## Check official Benchmarks Game outputs
	python3 examples/shootout/tools/shootout.py check --profile quick

shoot-run: build					## Run against pinned Benchmarks Game references
	python3 examples/shootout/tools/shootout.py run

shoot-update: build					## Refresh the tracked shootout table
	python3 examples/shootout/tools/shootout.py update

shoot-calibrate: build					## Recalibrate all shootout data
	python3 examples/shootout/tools/shootout.py calibrate

##@ Configuration and maintenance
config-debug:						## Switch to debug build mode
	@echo "Switching to debug build mode..."
	@echo "debug" > $(BUILD_MODE_LOCAL_FILE)
	@echo "Build mode set to: Debug build with symbols and warnings"
	@echo "Run 'make clean' and 'make' to rebuild with debug flags"

config-optimize:					## Switch to optimized build mode
	@echo "Switching to optimized build mode..."
	@echo "optimize" > $(BUILD_MODE_LOCAL_FILE)
	@echo "Build mode set to: Optimized build for performance"
	@echo "Run 'make clean' and 'make' to rebuild with optimization flags"

config-show:						## Show current build configuration
	@echo "Current build mode: $(BUILD_MODE)"
	@echo "Full LTO: $(BUILD_LTO)"
	@echo "Description: $(BUILD_DESCRIPTION)"
	@echo "Compiler flags: $(BUILD_CFLAGS)"
	@echo "Final-link flags: $(BUILD_LDFLAGS)"

clean-all: clean					## Also remove bootstrap objects
	$(MAKE) -C bootstrap clean

###############################################################################
# Installation.
PREFIX ?= $(HOME)/.local/x2c
install: commands					## Install the built toolchain in PREFIX
	$(STAGE0_X2C) script etc/x2c-payload.x install --prefix "$(PREFIX)" \
	  --destdir "$(DESTDIR)"

uninstall: build					## Remove the installation under PREFIX
	$(STAGE0_X2C) script etc/x2c-payload.x uninstall --prefix "$(PREFIX)"

# A release tarball of the PREFIX installation, staged under dist/.
DIST_PLATFORM = $(shell uname -s | tr A-Z a-z)-$(shell uname -m)
DIST_VERSION = $(shell builds/0/x2c --version | cut -d' ' -f2)
dist: commands						## Package the PREFIX installation under dist/
	rm -rf dist/stage
	$(STAGE0_X2C) script etc/x2c-payload.x install --prefix "$(PREFIX)" \
	  --destdir "$(CURDIR)/dist/stage" --distribution
	tar -C "dist/stage$(dir $(PREFIX))" -czf \
	  "dist/x2c-$(DIST_VERSION)-$(DIST_PLATFORM).tar.gz" \
	  "$(notdir $(PREFIX))"
	cd dist && shasum -a 256 "x2c-$(DIST_VERSION)-$(DIST_PLATFORM).tar.gz" \
	  >"x2c-$(DIST_VERSION)-$(DIST_PLATFORM).tar.gz.sha256"

# Existing directory names must still dispatch their compatibility targets.
unittest: verify
docs: doc-generate
bootstrap: bootstrap-build
debug: config-debug
