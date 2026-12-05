# x2c Codebase Value Optimization — Master Plan & Decision Slate

> Status: Historical planning record. Gary approved these 16 workstreams after this document was written. The review copy preserves the proposal and points its source links at the planning baseline. The [amended master plan](campaign-master-plan.md) records the later decisions, and the [checkpoint](checkpoint.md) records implementation and review status.

> **Status:** Proposed (Phase 1 distributed planning & centralized aggregation complete; read-only, zero repository files modified).
> **Baseline:** `origin/dev` at `dc79240c51daa27ecd445f3e06abdd2cde8562e6` (worktree `HEAD` `cc7baad53`; Phase 2 workers will each branch from fresh `origin/dev` or pinned `--depends-on` heads).
> **Delivery:** Single-purpose PRs targeting `dev` via `tools/integrate-dev.py submit` (shared integrator owns final `bootstrap/`, `lib/x2c.x`, generated docs, and publication gate).

---

## 1. Key Architectural Catches From Distributed Planning

Planning all tracks in parallel before editing uncovered six concrete codebase facts that shape the PRs below:

1. **PR 3 (Cross-unit regions vs. `proof-cold-collection` & `-j` determinism):** Caching *inferred* body summaries in `<stem>.xi` during `x2c translate` would break both `make proof-cold-collection` (byte-identical `.c`/`.h`/`.xi` under `--no-interfaces`, where headers are shallow-parsed without bodies) and [run-header-cache.sh](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/unittest/probes/run-header-cache.sh#L131-L173) (order- and `-j`-invariant warnings). Instead, header-declared `$region.effect(Target, %(...))` contracts travel identically through shallow cold walks, `.xi` replay, and `import "pkg"`, while `Compiler.check_regions` verifies callee bodies (`inferred <= declared`), deleting ~160 hardcoded rows + `_typed_families` in `src/regions/runtime.x` and duplicate validation in `x2c-graph`.
2. **PR 1 (Root cause of `x2c build`'s fork-per-unit penalty):** [declarations.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/collect/declarations.x#L363) unconditionally merges main-unit `c.deps` into `process_cache[path][3]` when any public `inline` exists. Fixing that single leak lets a bounded `jobs`-worker pool reuse warm `process_cache` and warm `MetaHelper` processes across all units with 100% byte-identical `.d`, `.c`, `.h`, and `.xi`.
3. **PR 2 & PR 5 (`Substr` vs. `Buffer` and `Scope` arena invariants):** [lib/substring.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/substring.x#L11-L14) requires an immutable canonical `String`, so non-interning line reading belongs on `Buffer` (`File.readline_buffer`). Transparent slab allocation inside ordinary `Scope` would leak freed small allocations in long-lived scopes and break zero-copy `Scope.move`; an opt-in `Scope.open_arena` / `Scope.new_arena` using unused bit 1 (`0x2`) of `ScopeAlloc.prev` preserves public `struct Scope` ABI, O(1) `Scope.owner`, `Map._rebuild`, and ASan poisoning while targeting ~0.18x–0.30x C on `binarytrees`.
4. **PR 6 (`lib/http.x` 64 KiB stack frame & clean 6a/6b split):** Dropping the default `Task` stack 32x (8 MiB → 256 KiB) uncovered `char bytes[65536];` in [lib/http.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/http.x#L394) — the only >8 KiB stack frame in `lib/`. Replacing it with a 4 KiB stack fast path + `Block` spill makes 256 KiB stacks safe under ASan. Splitting **PR 6a (Ownership Ergonomics)** → **PR 6b (`Task` Reactor + `Channel.select`)** keeps both PRs focused.
5. **PR 9 (Boxed value-struct `export_context` use-after-free & opt-in `Var` boxing):** In [protocol-adapters.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/components/protocol-adapters.x#L177-L187), boxed value-struct `export_context` thunks currently call `T_var` (`Var.box_record`) inside the closing source scope rather than `Context.export_destination`. PR 9 fixes that in 10 lines and makes `Var` boxing opt-in on `$array.of`/`$map.of`/`$set.of` via base-free `protocol Index` + `protocol Container` (preventing exhaustion of the 30 direct `VAR_DIRECT_ROWS` slots).
6. **PR 10, PR 12 & PR 13 readiness gaps:** [render.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/bind/render.x#L100) emits `include ../package.mk` (unbuildable outside a checkout until `etc/package.mk` is installed); [runtime-native-modules.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/runtime-native-modules.md) needs macOS `--loader` vs. `-undefined dynamic_lookup` settled; and [x2cui-builder.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/x2cui-builder.md) has 3 drifts from `x2cui-lisp-surface` "As built" (missing runtime component table, missing `grid`/`stack`, missing `cui_last_id` capture).

---

## 2. PR Dependency Graph (16 Single-Purpose PRs)

Splitting PR 6 into **6a / 6b** and PR 8 into **8a / 8b** puts **10 PRs in Wave 0** (fully parallel off `origin/dev`), **4 PRs in Wave 1**, and **2 PRs in Wave 2**.

```mermaid
flowchart LR
  subgraph W0["Wave 0: Independent off origin/dev (10 PRs, parallel)"]
    P1["PR 1: Build & Meta Speed"]
    P2["PR 2: Idiomatic I/O + MapSubInt"]
    P3["PR 3: $region.effect & Strict Regions"]
    P4["PR 4: Meta Params, Header Queries, Var Tags & Macro Meta"]
    P5["PR 5: Scope Bump-Arena Fast Lane"]
    P6a["PR 6a: send_owned & Thread.start_exported"]
    P7["PR 7: POD Stage, Open $rewrite & Compound-T Protocols"]
    P8b["PR 8b: x2c install Native Deps, Transitive x2c.toml & static-lib"]
    P11["PR 11: Embedded Lisp Synergy"]
    P12["PR 12: NativeModule Runtime Loading"]
  end

  subgraph W1["Wave 1: Dependent Capabilities (4 PRs)"]
    P6b["PR 6b: Task Reactor, 256 KiB Stack, Timers & Channel.select"]
    P8a["PR 8a: lib/ffi.x, Upgraded x2c bind & x2cui Cleanup"]
    P9["PR 9: $array.of / $map.of / $set.of & Upgraded $derive"]
    P10["PR 10: Ship bind/graph/lint/repl + lint-Backed lsp"]
  end

  subgraph W2["Wave 2: Live Showcase & Site (2 PRs)"]
    P13["PR 13: x2cui Live Builder"]
    P14["PR 14: Public /demos/ Wasm Showcase & Build-Time x2c->C"]
  end

  P6a --> P6b
  P4 --> P8a
  P4 --> P9
  P6a -.->|"preserve !source.pool export fast path"| P9
  P8a --> P10
  P3 -.->|"shared .xi region contracts"| P10
  P11 -.->|"optional Lisp synergy"| P13
  P12 -.->|"optional live compiled handlers"| P13
```

### Cross-PR File Coordination Matrix

| Shared file / boundary | Touching PRs | Coordination rule |
| --- | --- | --- |
| `src/components/protocol-adapters.x` | PR 4, PR 7, PR 9 | Distinct functions; PR 4 lands before PR 9; shared integrator handles final `linked-meta.x` / `bootstrap/` |
| `lib/meta.x` & `src/meta-sdk/` | PR 4 (`lib/meta.x`, `types.x`), PR 7 (`rewrites.x` only) | Zero overlapping functions or declarations |
| `lib/typed-array.x`, `lib/typed-map.x` | PR 6a (3-line `!source.pool` fast path), PR 9 (collapse to `$array.of`/`$map.of`) | PR 6a precedes PR 9 so PR 9 preserves the fast path |
| `lib/file.x`, `lib/http.x` | PR 2 (`write_buffer`/`readline_buffer`), PR 6b (`ECANCELED`, 4 KiB `_line`, `mode: <tasks>`) | Disjoint regions; clean 3-way merge |
| `commands/bind/` & `commands/manifest.txt` | PR 8a (bind upgrade + `etc/package.mk`), PR 10 (graduate to `shipped`) | Hard chain: `PR 4 -> PR 8a -> PR 10` |
| `lib/x2c.x`, `bootstrap/`, `src/linked-meta.x` | Generated artifacts | Workers rebootstrap locally only when needed for self-compilation; shared integrator owns final regeneration |

---

## 3. Consolidated Decision Slate (All Consequential Choices)

Every item below has a **recommended default**. You can reply **"approve all defaults"** (or override specific IDs, e.g. `1a=B, 6b-2=512 KiB`) and specify whether you want to start **Wave 0** right away.

### Wave 0 Decisions

| ID | PR | Choice | Recommended Default |
| --- | --- | --- | --- |
| **1a** | PR 1 | Unresolved system `-l` flags (e.g. `-lz` in macOS dyld cache) in `meta-project.x` | **Skip relink** when not found in explicit `-L`/`LIBRARY_PATH` (always hash resolved files + `search:absent` markers) |
| **1b** | PR 1 | Whole-runtime link (`-force_load`/`--whole-archive`) in `meta-project.x` | Gate on `h.modules.len() > 0 \|\| Compiler.extension_archive()` |
| **1c** | PR 1 | Worker scheduling in `src/translation.x` | Bounded `jobs`-worker dynamic pool with `poll()` (replaces fork-per-unit and `usleep(1000)`) |
| **2a** | PR 2 | Non-interning line iteration API | Ship **both** `File.readline_buffer(File, Buffer)` and `Buffer.try_next` (`foreach (Buffer line in Stdin)`) |
| **2b** | PR 2 | Update `knucleotide/main.x:68` to `counts[key] += 1` alongside `_read()` | **Yes** (existing idiomatic Map update) |
| **3a** | PR 3 | Cross-unit region boundary in `translate` vs. `x2c graph certify` | Header-declared `$region.effect` in `translate` (100% cold-walk & `-j` deterministic); unannotated multi-unit inference stays in `x2c graph certify` |
| **3b** | PR 3 | `--strict-regions` / `#pragma x2c strict-regions` on unannotated external calls | Escalate existing region findings + raw-store/ended-read checks only (do **not** reject every unannotated C call in v1) |
| **3c** | PR 3 | Scope of `lib/` `$region.effect` migration in PR 3 | Migrate **all** ~165 `src/regions/runtime.x` rows into `lib/` headers in PR 3 after local rebootstrap (deleting `_typed_families` and `pooled_results`) |
| **4a** | PR 4 | Parameter-name API in `lib/meta.x` | Add **`Type.named_parameters(Type)`** returning `((name type) ...)` (preserves 100% compatibility for existing `Type.parameters`) |
| **4b** | PR 4 | Package `Var` tag ceiling (>10-char prefixed symbols) | Auto-derive collision-free `Type.tag_name` in `protocol Var(T)` for long/package names + expose `$var.tag(T)` so manual `Var.new` matches registered tags |
| **5a** | PR 5 | `Scope` arena design & `binarytrees` adoption | **Opt-in** `Scope.new_arena` / `Scope.open_arena` (reject cross-scope `Scope.move` with `<bad-state>`, allow whole-scope `Scope.transfer`); adopt in `binarytrees/tuned.x` only |
| **5b** | PR 5 | Arena slab caching / `Scope.reset` | Keep PR 5 minimal (no slab cache, no `Scope.reset`; add only if benchmarked later) |
| **6a-1** | PR 6a | `Thread` export API & `$take` macro | Ship `Thread.start_exported` + `Thread.start_raw_exported`; document `auto Map p = {}; ch.send_owned(p); p = NULL;` (no unsafe `$take` macro) |
| **7a** | PR 7 | Allowed POD struct field types across `meta`/runtime | Allow C-constant POD **plus** `String`/`Symbol`/`List`/`Array`/`Map`/`Var` (everything `meta_value_expression` lowers); keep `union` and raw pointers rejected |
| **7b** | PR 7 | Mutable `T *` / `T &` write-back in protocol fallback adapters | Copy-in/copy-out requiring `forward` + `reverse`; write-back on normal return (no `defer` write-back on `Error`); update the 3 superseded negative fixtures and add `union`/raw-ptr/`T **` negative fixtures |
| **8b-1** | PR 8b | `x2c install` for `dependency.json` packages & `static-lib` deps | Allow `x2c install` to build `dependency.json` native packages via shared cache; propagate `--x-include-dir` in `native.rsp`; add transitive `x2c.toml` deps & `static-lib` target deps |
| **11a** | PR 11 | `(map fn arr)` / `(filter pred arr)` return type & `yyjson` aliases | Preserve container type (`Array` → `Array`, `List` → `List`); keep `json-len`/`json-keys`/`json-list` as thin compatibility aliases; reserve session handles for packages (keep core file I/O stateless) |
| **12a** | PR 12 | `plans/runtime-native-modules.md` 3 open questions + macOS link mode | Accept `dlopen` behind `--export-runtime`; accept functions-only after first thread starts; accept `--export-runtime` / `--kind module` / `NativeModule`; use `--loader <host-exe>` on macOS |

### Wave 1 & Wave 2 Decisions

| ID | PR | Choice | Recommended Default |
| --- | --- | --- | --- |
| **6b-1** | PR 6b | Default `Task` stack size & `Channel.try_receive`/`select` API | **256 KiB** default (with `http.x` 64 KiB frame removed); `Symbol` `<data>`/`<empty>`/`<closed>` for `try_receive`; direct `Channel.select(ChannelCase *, int, long long)` without a DSL macro |
| **8a-1** | PR 8a | `lib/ffi.x` & `x2c bind` standalone Makefile | Ship `lib/ffi.x` (`$ffi.handle`, `$ffi.callback`); install `etc/package.mk` so `x2c bind` builds cleanly outside a checkout; delete `x2cui`'s Python `_parameter_names` table |
| **9a** | PR 9 | Container generator placement, protocols & `Var` boxing | Prelude-visible `$array.of` / `$map.of` / `$set.of` (`lib/array/generics.x`, `lib/map/{generics,set}.x`); add `protocol Index(T)` + `protocol Container(T)`; opt-in `box: 1` / `tag: <sym>`; set ops `unite`/`intersect`/`difference`/`is_subset` |
| **9b** | PR 9 | `$derive` syntax & `<var>` implicit kinds | `defaults: { field: expr }` via `Entry @options`; `<var>` auto-emits `<equal>` + `<hash>` when absent |
| **10a** | PR 10 | Command graduation & default LSP lint rules | Graduate all 4 (`bind`, `graph`, `lint`, `repl`) to `shipped` (~3–5 MB compressed tarball delta); run `<language>` rules + the 4 auto-fixable idiom rules as LSP Hints by default |
| **13a** | PR 13 | `plans/x2cui-builder.md` approval, tree syntax & `free` patch | Approve starting PR 13 (with the 3 audit fixes: component table, `grid`/`stack`, `cui_last_id`); lock `(component (options) ...)`; ship v1 with CUI flow layout first and defer the `free` patch unless requested |
| **14a** | PR 14 | Public `/demos/` promotion & "x2c → C" preview | Promote `x2cui` Wasm demos to `/demos/` (redirect `/secret/`), add `demos` to top nav; build-time `x2c translate` tabs (`x2c` \| `Generated C` \| `Generated H`) with collapsible boilerplate header |

---

## 4. Per-PR Decision-Complete Plans

Every plan below follows [plans/README.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/README.md) (Result, Files & Design, Compatibility/Bootstrap, Focused Validation, and the 4-point `Plan review`).

---

### PR 1 (Wave 0) — Compiler Build & Metaprogramming Speed

- **Result:** Eliminate redundant warm relinks, serial group compilation, whole-runtime links, per-frame IPC overhead, fork-per-unit `x2c build` overhead, and `usleep(1000)` polling while keeping crash/timeout isolation and byte-identical `.d`/`.c`/`.h`/`.xi` outputs.
- **Design & files:**
  - [src/meta-project.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/meta-project.x): Replace `_search_link`'s blanket relink (`L113-123`) with explicit `-L`/`LIBRARY_PATH` library resolution + `search:absent` markers hashed into `h.deps`; reuse unchanged `group-K.o` and compile dirty groups in parallel via `lib/process.x` `Job`; gate `-force_load`/`--whole-archive` (`L654-672`) on `h.modules.len() > 0 || Compiler.extension_archive()`.
  - [src/meta-helper-client.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/meta-helper-client.x), `etc/meta-helper.x`, [lib/datum.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/datum.x): Hoist `SIGPIPE` ignore to `_call_helper`; use cursor-indexed `Buffer` reads and persistent write `Buffer`s (eliminating O(N^2) copies and `String` allocations); add per-call `helper_query_cache` in `etc/meta-helper.x` for pure read-only SDK queries (cleared on mutating queries).
  - [src/collect/declarations.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/collect/declarations.x) (`L363`): Restrict `_cache_dependencies(entry[3], c.deps)` to `c.interface_provider` so main-unit non-inline full-parse deps never leak into `process_cache`.
  - [src/translation.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/translation.x) (`L188-438`): Replace 1-fork-per-unit + `usleep(1000)` polling with a bounded `min(jobs, total)` persistent worker pool over request/reply pipes woken by `poll()`, preserving deterministic stderr order and `Build` progress callbacks.
- **Compatibility / Bootstrap:** Zero public ABI changes; no bootstrap transition needed (`etc/meta-helper.x` hash auto-invalidates old helper caches).
- **Focused validation:** `run-header-cache.sh` (warm vs. cold `.d` byte parity), `make proof-cold-collection`, `run-meta-helper.sh` (warm `-L/-l` inode reuse + `libother.a` edit invalidation + crash/timeout isolation), `run-meta-cache-key.sh`, `run-cli-boundary.sh`, before/after timing on `make stage-1` and multi-unit `x2c build -j8`.
- **Plan review:**
  - *Trusted facts:* `process_cache` (`collect/cache.x`) and `_replay_cached` already own transitive include deps; `MetaHelper` owns process isolation.
  - *Reuse / deletion:* Deletes blanket `_search_link`, `_wait_worker` `usleep(1000)`, and `t.unit_dirs ? t.total` 1-unit slicing; reuses `Job`, `manifest` digests, and `_replay_cached`. New: `-L`/`-l` file resolver, per-call query `Map`, worker-pool pipes.
  - *Idiom:* Plain `Job`, `Buffer`, `Map`, `poll()`; no daemon or binary RPC schema.
  - *Validators / negative fixtures:* None added; existing probes gain warm-vs-cold `.d` parity and `-L/-l` invalidation assertions.

---

### PR 2 (Wave 0) — Idiomatic Runtime Performance (Non-Interning I/O + `MapSubInt` Lookups)

- **Result:** Eliminate accidental `String` interning on text I/O hot paths and expose O(1) lookups already generated inside `MapSubInt`, dropping idiomatic `fasta` (`5.92x` → ~2.0–2.8x C), `revcomp` (`7.84x` → ~2.2–3.2x C), and `knucleotide/tuned.x` (`1.88x` → ~1.35–1.55x C).
- **Design & files:**
  - [lib/file.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/file.x): Add `File.write_buffer(File, Buffer)`, chunked `File.readline_buffer(File, Buffer)` (1024-byte stack chunks, unlocks `flockfile` on embedded NUL `<bad-arg>` or `<io-fail>`), batch `File.readline_into` with the same chunk loop, and add `Buffer.try_next(File, int &, Buffer &)` for `foreach (Buffer line in Stdin)` (reusing `src/builtins.x:213`).
  - [lib/buffer.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/buffer.x): Add `Buffer.write_buffer(Self, Buffer)` (self-alias safe, trusts no-NUL invariant) and `Buffer.startswith(Buffer, const char *)`.
  - [lib/substring-map.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/substring-map.x): Expose `len`, `try_get`, `get`, `getindex`, `getdefault`, `contains` delegating directly to already-generated `try_get_entry` and `find_index`.
  - Cleanup & shootout: Replace raw `.content.bytes` writes in `lib/http.x`, `lib/list/rendering.x`, `commands/repl/repl-worker.x`; update `fasta/main.x`, `revcomp/main.x`, `knucleotide/main.x`, and delete `_lookup` in `knucleotide/tuned.x`.
- **Compatibility / Bootstrap:** Additive runtime API only; `lib/x2c.x` membership unchanged (`substring-map.x` stays optional); no bootstrap refresh needed.
- **Focused validation:** `test-file`, `test-buffer`, `test-substring`, `test-typed-map`, `test-http` under `X2C_SCOPE_ACCOUNTING=1` (asserting 0 new `Pool` internings); shootout SHA-256 + `local` timings for `fasta`, `revcomp`, `knucleotide`.
- **Plan review:**
  - *Trusted facts:* `Buffer` owns no-NUL bytes (`Buffer.write_buffer` does not re-scan); `File.readline_buffer` validates NULs once at external I/O entry; `MapSubInt` delegates to `$map.grouped.core.family`.
  - *Reuse / deletion:* Deletes `knucleotide/tuned.x`'s linear `_lookup` and raw `.content.bytes` peeks; introduces no new types or storage layers.
  - *Idiom:* 3–25 line methods matching `readline_into`/`write_all`/`try_get` naming.
  - *Validators / negative fixtures:* Embedded-NUL check in `File.readline_buffer` (`Buffer` invariant), `MapSubInt.get` absence raise (`bad-arg`), null receiver check in `Buffer.write_buffer`.

---

### PR 3 (Wave 0) — Modular Cross-Unit Region Safety (`$region.effect` & Strict Mode)

- **Result:** Header-declared lifetime contracts via `macro Unit $region.effect(Expr $target, Expr $effect);`, callee-side contract verification (`inferred <= declared`) in `Compiler.check_regions`, deletion of ~165 hardcoded rows + `_typed_families` from `src/regions/runtime.x` and duplicate validation from `x2c-graph`, plus opt-in `--strict-regions` / `#pragma x2c strict-regions`.
- **Design & files:**
  - [etc/compiler-prelude.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/etc/compiler-prelude.x), [src/builtins.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/builtins.x), `src/parse/{parse,binding,units}.x`, `src/collect/{declarations,packages}.x`: Register `$region.effect`, resolve targets via `c.resolve_expression`, validate via one shared `Compiler.valid_region_effect`, publish `("source-node" (region-effect NAME))` through `.xi` (`interface 8` unchanged) and `import "pkg"`.
  - `src/regions/{regions,runtime,analysis,flows,walk}.x`, `src/compiler/{compiler,lifecycle,parsing/parse}.x`, `src/meta-native/bindings.x`, `commands/graph/{x2c-graph,lifetime}.x`: Install `c.region_effects`, verify `(summary OWNER SINKS)` against defining bodies in `_verify_contracts`, honor `w.strict` for raw-store and ended-read checks, escalate region diagnostics to errors before emission when `strict_regions` is set; delete duplicate `_certify_effect` in `x2c-graph`.
  - `src/cli/{cli,parsing}.x`, `src/frontend.x`, `src/translation.x`, `src/generate/projection.x`, `commands/build/build.x`: Wire `--strict-regions` and strip `#pragma x2c strict-regions`.
  - Local rebootstrap, then migrate `lib/` contracts into owning headers (and `packages/sqlite`/`packages/yyjson` exemplars) and shrink `src/regions/runtime.x` (~268 → ~75 lines).
- **Compatibility / Bootstrap:** `.xi` remains `interface 8`; zero runtime ABI changes; single-branch local rebootstrap transition before migrating `lib/` headers; `stage-1 --fatal-warnings` verifies all migrated `lib/` contracts without enabling `--strict-regions`.
- **Focused validation:** New fixtures (`region-contracts-cross-unit`, `region-contract-invalid`, `region-strict-cli`, `region-strict-pragma`, `region-meta-contract`), `make verify-fixtures`, `run-header-cache.sh`, `make stage-1 && make proof-cold-collection`, `commands/graph/tests/certify.sh`.
- **Plan review:**
  - *Trusted facts:* `src/collect/` owns `.xi` integrity; `c.resolve_expression` owns target resolution; `Compiler.valid_region_effect` validates once at source entry.
  - *Reuse / deletion:* Deletes ~160 hardcoded rows, `pooled_results`, `_typed_families`, and `x2c-graph`'s duplicate validator; reuses `macro Unit` `<required>` shallow collection, `source-node` `.xi` transport, and `w.audit`/`w.meta` checks. New: `Compiler.region_effects`, `_verify_contracts` (~35 lines), `strict_regions` flag.
  - *Idiom:* Identical `etc/compiler-prelude.x` + `source-node` pattern to `$x2c.foreign.alias` and `$cleanup.by`.
  - *Validators / negative fixtures:* `valid_region_effect`, `_verify_contracts` mismatch diagnostic, and strict-mode pre-emission rejection.

---

### PR 4 (Wave 0 Foundation) — Meta Parameter Names, Header Queries, Package `Var` Tags & Macro `meta` Prototypes

- **Result:** Remove the four compiler/meta ceilings blocking zero-Python C wrapping and clean macro-generated typed APIs:
  1. Preserve C/x2c prototype parameter names during declaration collection and expose `meta List Type.named_parameters(Type)` (returning `((name type) ...)` while keeping `Type.parameters` unchanged).
  2. Expose `meta List x2c_header_declarations(String header_suffix)` in `lib/meta.x` so compile-time generators can enumerate functions/types/enums collected from an included header without Python regexes.
  3. Eliminate the 10-character compact `Symbol` package `Var` tag collision ([yyjson.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/packages/yyjson/src/yyjson.x#L108-L113), [autodiff.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/packages/autodiff/src/autodiff.x#L44)): when `protocol Var(T)` omits an explicit `tag` and the prefixed/lowercase spelling exceeds 10 chars or cannot round-trip through compact `Symbol`, auto-derive a collision-free tag via `Type.tag_name` (`x2c_register_tagged_descriptor`, already in [lib/dispatch.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/dispatch.x#L599-L627)) and expose `macro Expression $var.tag(Type $t)` so manual `Var.new($var.tag(T), v)` matches the registered tag.
  4. Allow `macro Unit` expansions to emit `meta` prototypes visible to collection and `meta-project.x` (removing the limitation noted in [lib/typed-array.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/typed-array.x#L167-L169)).
- **Design & files:**
  - `src/parse/declarators.x`, `src/collect/declarations.x`, `src/collect/interfaces.x`: Retain optional parameter-name metadata on collected function rows and track declaration source file paths.
  - [lib/meta.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/meta.x), [src/meta-sdk/types.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/meta-sdk/types.x), `etc/meta-queries.x`: Implement `Type.named_parameters`, `x2c_header_declarations`, and `Type.var_tag_symbol` (backing `$var.tag`).
  - [src/components/protocol-adapters.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/components/protocol-adapters.x) (`L104-121`), `etc/compiler-prelude.x`: Emit `x2c_register_tagged_descriptor` for long/package `protocol Var(T)` participants and provide `$var.tag(T)`.
  - `src/parse/units.x`, `src/collect/declarations.x`, `src/meta-project.x`: Register `meta` prototypes produced by `macro Unit` expansions during shallow collection and meta scanning.
- **Compatibility / Bootstrap:** Additive `lib/meta.x` queries; existing short built-in and custom `Var` tags keep identical symbols; **bootstrap transition** (Wave 1 PRs 8a and 9 depend on PR 4's head via `--depends-on`).
- **Focused validation:** Compiler fixtures for `Type.named_parameters` (named + unnamed C prototypes), `x2c_header_declarations`, two 10+ char package types adopting `protocol Var` with `$var.tag(T)` without collision, and a `macro Unit` emitting a `meta` prototype consumed by a downstream `meta` function; `make proof-cold-collection` and `run-protocol-boundaries.sh`.
- **Plan review:**
  - *Trusted facts:* `src/parse/declarators.x` already parses parameter names before discarding them; `x2c_register_tagged_descriptor` and `Type.tag_name` already own explicit custom tags.
  - *Reuse / deletion:* Reuses `x2c_register_tagged_descriptor`, `Type.tag_name`, and existing `macro Unit` shallow collection; directly enables deleting 240 lines of Python-scraped `_parameter_names` in PR 8a and 33 manual `meta` prototypes in PR 9.
  - *Idiom:* Extends `lib/meta.x` with `Type.*` queries matching `Type.fields` / `Type.members`.
  - *Validators / negative fixtures:* Negative fixture verifying an explicit conflicting `tag` still aborts cleanly; missing/unknown header suffix returns `NULL`.

---

### PR 5 (Wave 0) — `Scope` Bump-Arena Fast Lane

- **Result:** Opt-in bump-allocating `Scope` mode (`Scope.new_arena`, `Scope.new_arena_named`, `Scope.open_arena`) backed by 4 KiB→64 KiB slabs in private `ScopeRecord`, cutting `binarytrees/tuned.x` from `1.09x C` to an estimated `0.18x–0.30x C` with zero public `struct Scope` ABI changes.
- **Design & files:**
  - `lib/scope/scope.x`: Extend private `ScopeRecord` with `ScopeSlab slabs`, `arena_cursor`/`arena_end`, `arena_live_allocs`/`bytes`, `is_arena` (`struct Scope` and `struct ScopeAlloc` unchanged).
  - `lib/scope/allocation.x`: Use unused bit 1 (`0x2`) of the `-16` header (`ScopeArenaHeader { uintptr_t owner_tagged; size_t requested_size; }`) for non-finalized allocations `<= 4096` B. O(1) `Scope.owner`; `Scope.malloc_finalized` stays on `scope.first` (preserving LIFO finalization); `Scope.free` updates accounting/ASan poison without libc `free`; `Scope.realloc` handles shrink/grow/spill; cross-scope `Scope.move` raises `<bad-state>`; `Scope.move_before` supports `Map._rebuild` in same/outer arena scopes; `<sanitizer/asan_interface.h>` poisoning under ASan.
  - `lib/scope/regions.x` & `lib/scope/accounting.x`: Add `Scope.new_arena`, `Scope.new_arena_named`, `Scope.open_arena`; drain `children` + `first` before bulk-freeing `slabs` in `_destroy_chain`; add `_record_arena_release` and include `arena_live_allocs` in named-scope leak reports.
  - `examples/shootout/benchmarks/binarytrees/tuned.x`: Adopt `Scope.open_arena(); defer Scope.close();`.
- **Compatibility / Bootstrap:** Zero ABI changes; `scope-preinit.c` standalone linkage preserved; no bootstrap refresh needed.
- **Focused validation:** `test-scope`, `test-storage-ownership`, `test-channel-batch`, `test-context` (`X2C_SCOPE_ACCOUNTING=0` & `1`), `run-scope-shutdown`, `run-full-sanitizer.sh` (ASan/UBSan), `binarytrees` SHA-256 + `local` benchmark.
- **Plan review:**
  - *Trusted facts:* Pointer alignment establishes bit 1 == 0 on ordinary `ScopeAlloc.prev`; bit 1 == 1 dispatches arena pointers with no side table.
  - *Reuse / deletion:* Reuses `ScopeRecord`, `_record_retain`/`Scope.close`, `_data_malloc`, and `auto (&arena)`. New: 16 B `ScopeSlab` and 16 B `ScopeArenaHeader`.
  - *Idiom:* Constructors on `Scope` rather than a parallel `Arena` type; `xmalloc`/`Array`/`Map`/`Buffer` work automatically.
  - *Validators / negative fixtures:* Cross-scope `Scope.move`/`move_before` `<bad-state>` (prevents UAF on bulk slab free) + `_Static_assert` alignment checks.

---

### PR 6a (Wave 0) — Concurrency Ownership Ergonomics (`send_owned` + `Thread.start_exported`)

- **Result:** Extend `Channel.send_owned` beyond `Array`/`Map` to `Buffer`, `Block`, `Bytes`, all 7 typed arrays, all 4 typed maps, and custom `Var` types implementing `export_context` (with zero `VarMethods` ABI change), and add opt-in `Thread.start_exported` / `Thread.start_raw_exported`.
- **Design & files:**
  - `lib/context.x`: Add 6-line `Context.export_into(Scope, Pool, Scope *, Pool, Var)`; `Context.export_scope` becomes a 1-line wrapper.
  - `lib/dispatch.x`: Add 3-line `Var.has_export_context(Var)`.
  - [lib/typed-array.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/typed-array.x) (`L91`), [lib/typed-map.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/typed-map.x) (`L343, 358`): Add 1-line `if (!source.pool) return NULL;` zero-copy fast path for shared-pool `String` containers.
  - [lib/channel.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/channel.x): Extend `_container` to `<block>`, `<bytes>`, `<buffer>`, and route `Var.has_export_context` values through `Context.export_into` into a detached transport scope (with full rollback on failed send and empty-scope cleanup on receive).
  - `lib/thread.x`: Add `Thread.start_exported` / `Thread.start_raw_exported` using private `result_scope`, exporting worker results before `work` closes and moving them into the caller's Scope on `join` / cleaning up on discarded joins.
- **Compatibility / Bootstrap:** Zero breaking changes to `Thread.start`, `Channel.send_owned`, or `VarMethods`; no bootstrap refresh needed.
- **Focused validation:** `channel_suite`, `channel_batch_suite`, `thread_suite`, `thread_batch_suite`, `context_suite` under `X2C_SCOPE_ACCOUNTING=1` and `make verify-sanitize` (ASan/UBSan).
- **Plan review:**
  - *Trusted facts:* `Scope.owner`, `Scope.transfer`, `Block.move_to`, `Buffer.move_to`, and `VarMethods.export_context` already own storage graphs.
  - *Reuse / deletion:* Replaces `<array>`/`<map>` special case in `channel.x` with shared `move_to`/`export_into` dispatch; skips unsafe `$take` macro in favor of declaration `auto` + `p = NULL;`.
  - *Idiom:* Composes `Context.export_into` and existing `VarMethods` descriptors with zero new ownership tables.
  - *Validators / negative fixtures:* Existing `<bad-types>` / `<bad-state>` causes; negative test for unexportable worker result surfacing cleanly as `<join-fail>` without leaking `result_scope`.

---

### PR 6b (Wave 1; depends on PR 6a) — `Task` Reactor, 256 KiB Stack, Timers & `Channel.select`

- **Result:** Multi-channel `Channel.select` + `Channel.try_*` across both `Thread` and `Task`, cooperative `Task.sleep` / `Task.yield` / task-aware `Time.sleep`, 256 KiB default task stack (32x virtual reduction; removes `lib/http.x:394`'s 64 KiB stack array), POSIX `poll()` reactor inside `TaskRun`, transparent yielding `Socket`/`Listener` streams, and opt-in `HttpServer` `mode: <tasks>`.
- **Design & files:**
  - [lib/channel.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/channel.x): Add `Channel.try_send`, `try_send_owned`, `try_receive` (returning `<data>`/`<empty>`/`<closed>`), `ChannelCase`, and `Channel.select(cases, count, timeout_ms)` using strictly ascending `(uintptr_t)` channel lock ordering, fairness rotation, and atomic `SelectState` wakeup across both `Thread` and `Task`.
  - [lib/task.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/task.x), `lib/thread.x`, `lib/time.x`: Lower default stack to `256u << 10`; add monotonic `run.timers`, `Task.sleep`, `Task.yield`, task-aware `Time.sleep`, `wake_fd_plus_one` on `X2CChannelMonitor` for immediate `Thread.stop` wakeup, and lazy POSIX `poll()` reactor + `wake_pipe` (zero overhead when `fd_waiters == NULL`; compiled out cleanly under `__EMSCRIPTEN__`).
  - `lib/task/stack.c`, `lib/net.x`, [lib/file.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/file.x), [lib/http.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/http.x): Add `x2c_task_socket_stream` (`funopen` on macOS, `fopencookie` on Linux, accepting `poll_fn` callback so standalone `task-stack-layout.c` still links without `libx2c.a`); task-aware `Listener.accept`/`Socket.connect`/`Socket.adopt` (OS-thread path keeps `File.fdopen` unchanged); `ECANCELED` -> `x2c_thread_cancel()` in `lib/file.x` after `funlockfile`; replace 64 KiB `_line` array in `lib/http.x` with 4 KiB stack + `Block` spill and add `mode: <tasks>` to `HttpServer.new`.
- **Compatibility / Bootstrap:** Zero ABI breaks; OS-thread `Socket`/`HttpServer` behavior unchanged; Wasm `wasm-runtime` / `wasm-runtime-tasks` stay clean (note: Wasm `<alloc-fail>` probes relying on 8 MiB stack must pass `X2C_TASK_STACK_BYTES`).
- **Focused validation:** `channel_suite`, `channel_batch_suite`, `task_suite`, `net_suite`, `http_suite`, `time_suite` (including 64 concurrent keep-alive HTTP clients on 1 OS thread, opposing-order `select` lock stress test, `ECANCELED` cleanup), `run-task-backend.sh`, `make verify-sanitize`, optional Wasm task probe.
- **Plan review:**
  - *Trusted facts:* `X2CChannelMonitor`, `x2c_thread_channel_enter`/`leave`, and `_x2c_stack_floor` already serialize stop/wait and stack recursion bounds.
  - *Reuse / deletion:* Deletes `lib/http.x:394`'s 64 KiB stack array; reuses `HttpServer`'s `_worker`/`_connection` verbatim in `<tasks>` mode. New: `SelectState`, `run.timers`/`fd_waiters` + lazy `wake_pipe`, `x2c_task_socket_stream`.
  - *Idiom:* Plain structs (`ChannelCase`), POSIX `poll()`, `Symbol` statuses, keyword options (`mode: <tasks>`); no async/await pass or future framework.
  - *Validators / negative fixtures:* Duplicate-pointer check across `<send-owned>` select cases (`<bad-arg>`); negative tests for closed-channel select send, rollback, timeout, and task cancellation unlocking `flockfile`.

---

### PR 7 (Wave 0) — Open Compiler Extension Boundary (`stage.x` Aggregates, Open `$rewrite`, Compound-`T` Protocols)

- **Result:** Allow POD structs across the `meta`/runtime boundary (lowering to C compound literals / static initializers), open `Code.register_rewrite` to general statements (`if`/`while`/`do`/`for`/`return`/`block`/`stmnt`), non-indexed assignments, and non-`Var` unary/postfix ops, and support `const T`, `const T *`, `T *`, `const T &`, and `T &` in protocol fallback adapters.
- **Design & files:**
  - `src/stage.x`, `src/meta-group/{selection,emission}.x`: Add single POD classifier `Compiler.meta_pod_struct`; generate field-tree marshaling wrappers (`("x2c.record" ...)`) in `meta-group/emission.x` so POD structs cross out-of-process helper pipes safely via `lib/datum.x`; lift compound/braced literals in `meta_argument` and lower to C99 compound literals / file-scope braced initializers in `meta_value_expression`.
  - `src/meta-sdk/rewrites.x`, `src/macros/rewrites.x`, `src/transform/traversal.x`, `src/expressions/operators.x`, `src/compiler/compiler.x`: Open statement/assignment/unary dispatch in `Code.register_rewrite` (excluding `defer`); guard `_step_tag` with one null-checked `c.user_node_rewrites` map (zero overhead when unused; `SlotWatch` already protects all `<node>` heads).
  - `src/protocol/resolution.x`, [src/components/protocol-adapters.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/components/protocol-adapters.x): Add `_parameter_t_shape` (`<bare>`, `<const-ptr>`, `<mut-ptr>`, `<const-ref>`, `<mut-ref>`, `<nested>`); generate `NULL`-safe copy-in / copy-out wrappers in `_protocol_forward` / `_protocol_function`.
- **Compatibility / Bootstrap:** Zero runtime ABI changes; touches `src/meta-sdk/rewrites.x` only (disjoint from PR 4); updates 3 previously-negative fixtures (`meta-record-value-result`, `meta-record-file-scope-result`, `protocol-fallback-compound-parameter`) and adds real negative fixtures (`union`, raw-pointer struct, `T **`, compound return `T *`). Changes linked component `protocol-adapters.x` (converges in stage 1).
- **Focused validation:** Positive & negative compiler fixtures for all 3 features, `run-protocol-boundaries.sh`, `run-meta-helper.sh`, `run-meta-cache-key.sh`, `make proof-cold-collection`.
- **Plan review:**
  - *Trusted facts:* `Sym.field_order` establishes struct fields; `SlotWatch` owns statement-rewrite recursion; `protocol/resolution.x` proves converter presence before `protocol-adapters.x` emits wrappers.
  - *Reuse / deletion:* Deletes blanket aggregate refusal, assignment/unary gates, and compound-parameter rejection; reuses `lib/datum.x`, `SlotWatch`, and `conform`. New: field-tree marshal wrapper, `user_node_rewrites`, `_parameter_t_shape`.
  - *Idiom:* Tagged `List` marshaling, C99 initializers, `$!` quotations.
  - *Validators / negative fixtures:* Rejects `union`, raw-pointer structs, `T **`, compound-`T` returns, and mutable `T *` without reverse converter.

---

### PR 8a (Wave 1; depends on PR 4) — `lib/ffi.x`, Upgraded `x2c bind` & `x2cui` Python-Scraper Deletion

- **Result:** Factor out one reusable C-wrapping foundation (`lib/ffi.x`), upgrade `x2c bind` to emit named parameters, `#define` constants, struct handles, and standalone-prefix Makefiles, and delete `packages/x2cui`'s Python-generated `_parameter_names` table.
- **Design & files:**
  - `lib/ffi.x` (new optional runtime module):
    - `$ffi.handle(Name, CType, release_fn, ...)`: emits finalized `Scope.malloc_finalized` handle wrapper + idempotent `close`/`free` + `Cleanup` + `.native()` + optional `Var` boxing via PR 4's `$var.tag(Name)`.
    - `$ffi.callback` / `FfiBoundary`: one shared C-callback Error-capture trampoline (`try` + `Error.snapshot_in` + re-raise after C returns), replacing hand-rolled copies across `libcurl`, `libuv`, `sqlite`, `torch`, `x2cui`.
  - [packages/x2cui/src/x2cui-generate.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/packages/x2cui/src/x2cui-generate.x) & `packages/x2cui/tools/gen-arrays.py`: Replace the 240-line `_parameter_names` table with PR 4's `Type.named_parameters` query; migrate `packages/sqlite/src/sqlite.x` (and/or `libcurl.x`) onto `lib/ffi.x` as working exemplars.
  - [commands/bind/survey.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/bind/survey.x), [commands/bind/render.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/bind/render.x), `etc/x2c-payload.x`: Use PR 4's real C parameter names (replacing `arg1, arg2`), surface scalar/string `#define` constants from the header scan, support opt-in complete-struct handles (`--struct-handle` for `libuv`-style handles), guard deprecated SDK declarations, and install `packages/package.mk` to `<prefix>/etc/package.mk` so `render.x:100` works outside a checkout.
- **Compatibility / Bootstrap:** Additive optional `lib/ffi.x`; preserves existing `x2c bind` marker-region regeneration and package ABI; depends on PR 4 (`--depends-on`).
- **Focused validation:** `unittest/test-ffi.x` (handle finalization, idempotent close, callback Error capture/re-raise), `commands/bind/tests/run.sh` (including `sqlite3.h` named params, `#define` constants, struct handle fixture, standalone installed-prefix build), `make -C packages/x2cui check`, `make -C packages/sqlite check`.
- **Plan review:**
  - *Trusted facts:* PR 4's `Type.named_parameters` and `$var.tag` own parameter spellings and collision-free package tags; `Scope.malloc_finalized` owns deterministic handle release.
  - *Reuse / deletion:* Deletes 240-line `_parameter_names` table in `x2cui-generate.x` and duplicated callback trampolines across packages; reuses `Scope.malloc_finalized`, `Cleanup`, and `Error.snapshot_in`.
  - *Idiom:* Small `macro Unit` / `macro Decorator` wrappers in `lib/ffi.x`, preserving direct raw C API access.
  - *Validators / negative fixtures:* Callback Error propagation test (proves C stack is never unwound across by `siglongjmp`) and double-close idempotency test.

---

### PR 8b (Wave 0) — Package Ecosystem & Multi-Target Build DAGs

- **Result:** Turn `packages/` from a repo-internal showcase into an installable, composable ecosystem: `x2c install` builds `dependency.json` native packages, `native.rsp` propagates `--x-include-dir`, `x2c.toml`/`x2c.lock` resolve transitive package dependencies, and `x2c.toml` `static-lib` targets can depend on other `static-lib` targets.
- **Design & files:**
  - [commands/package/package.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/package/package.x) & `packages/package.mk`: Remove the blanket `$report.install.dependencies_missing` rejection (`L64-65`) when a source package includes `dependency.json` — invoke `deps.py` preparation into the shared cache and build `builds/lib<name>.a` + `native.rsp` during staging; allow `native.rsp` to carry `--x-include-dir` (fixing manual consumer flags documented in [FOREIGN-C-QUALIFIERS.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/packages/FOREIGN-C-QUALIFIERS.md#L27-L31)); add transitive `x2c.toml` package dependency resolution (cycle-checked, pinned into `x2c.lock`).
  - [src/project/planning.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/project/planning.x) (`L209-223`): Lift the `static-lib` target dependency ban (`L210-213`), topologically ordering transitive `static-lib` archive links for downstream executables/tests and diagnosing cycles cleanly.
- **Compatibility / Bootstrap:** Fully backward-compatible with existing `x2c.toml` and 6-field `x2c.lock`; no bootstrap refresh needed.
- **Focused validation:** `sh commands/package/tests/run.sh` (add source-with-`dependency.json` fixture, transitive package fixture, `--x-include-dir` propagation check), `unittest/` project-planning fixtures (transitive `static-lib` DAG + cycle rejection).
- **Plan review:**
  - *Trusted facts:* `packages/tools/deps.py` already owns pinned upstream fetches/SHA-256 verification; `x2c-package` already owns staging locks and `x2c.lock`.
  - *Reuse / deletion:* Deletes the `dependencies_missing` refusal and the `static-lib` dependency ban; reuses `deps.py` and existing `ProjectBuild` topological target ordering.
  - *Idiom:* Reuses existing `x2c.toml`/`x2c.lock`/`native.rsp` contracts with no new package-manager format.
  - *Validators / negative fixtures:* Transitive dependency cycle detection (both `x2c.toml` targets and packages) and digest-mismatch refusal.

---

### PR 9 (Wave 1; depends on PR 4, soft: PR 6a) — One-Line Generics (`$array.of`, `$map.of`, `$set.of`) & Upgraded `$derive`

- **Result:** Prelude-visible one-line type-directed containers (`$array.of(Name, T, ...)`, `$map.of(Name, K, V, ...)`, `$set.of(Name, T, ...)`), collapsing `lib/typed-array.x` + `lib/typed-map.x` by **-447 lines** with 100% ABI parity, plus upgraded `$derive` (`defaults: { ... }`, direct `Buffer`-streaming `<json>`, `<hash>`, `<compare>`, `<var>`, `<export>`) and the boxed value-struct `export_context` scope fix.
- **Design & files:**
  - `lib/protocols.x`: Add base-free `protocol Index(T)` (`getindex`/`setindex`/`updateindex`/`postfixindex`) and `protocol Container(T)` (`truth`/`equal`/`compare`) beside `protocol Contains(T)` so non-`Var` containers support `[]=`/`+=`/`if (c)`/`==` without spending `Var` tags.
  - `lib/integer-ops.x`, `lib/array/{array,generics}.x`, `lib/map/{map,generics,set}.x`: Add unsigned support in `$integer.update`; shared `meta` type classifier; `$array.of` (with `data()`/`at()`), `$map.of` (move `#include "group-match.h"` public), dedicated key-only `$set.of` (`lib/map/set.x`, avoiding 2x padding waste); opt-in `Var` boxing (`box: 1` / `tag:`).
  - [lib/typed-array.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/typed-array.x) (189 → ~48 lines, or ~27 lines using PR 4's macro `meta` prototypes) & [lib/typed-map.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/typed-map.x) (371 → ~65 lines, preserving PR 6a's `!source.pool` fast path).
  - [lib/derive.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/lib/derive.x): Add `Entry @options` (`defaults: { ... }`), compile-time key-sorted `Buffer.write_json` (zero temporary `Map`s; preserves `<map>`-only nested struct fallback), `<hash>`, `<compare>`, `<var>` (`Var.box_record`, auto-emits `<equal>`/`<hash>` when absent), `<export>`.
  - [src/components/protocol-adapters.x](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/src/components/protocol-adapters.x) (`L177-187`): Add 10-line `_protocol_export_record` allocating exported value structs in `Context.export_destination(source)`.
- **Compatibility / Bootstrap:** 100% ABI/layout/tag parity for all existing `Array*`, `Map*`, and `$derive` callers; regenerates `src/linked-meta.x`.
- **Focused validation:** `typed_array_suite`, `typed_map_suite`, `typed_list_suite`, `derive_suite`, `context_suite`, `var_suite`, new `test-set.x` (all under `X2C_SCOPE_ACCOUNTING=1`), compiler fixtures for `$array.of`/`$map.of`/`$set.of`/`$derive`, and `packages/sqlite/tests/derive/reading_test.x`.
- **Plan review:**
  - *Trusted facts:* `lib/meta.x` `Type.*` queries establish exact semantic types; `_x2c_json_write`, `Var.box_record`, `Block`, and `x2c_map_group_match` remain sole owners.
  - *Reuse / deletion:* Deletes ~447 lines of hand-written boilerplate in `lib/typed-array.x` and `lib/typed-map.x`. New: `protocol Index`/`Container` (~18 lines), `lib/map/set.x` (~200 lines), `_protocol_export_record` (~18 lines).
  - *Idiom:* Uses `meta` introspection, `Entry @options`, `$!` quotations, `try_next`, `auto`, and `Var.box_record`.
  - *Validators / negative fixtures:* Compile-time `x2c_diagnostic_fail` for unhashable struct Map/Set key, non-boxable `box: 1` element, and unknown field in `defaults:`.

---

### PR 10 (Wave 1; depends on PR 8a, soft: PR 3) — Graduate `bind`/`graph`/`lint`/`repl` & `lint`-Backed `lsp`

- **Result:** Graduate all 4 experimental commands to `shipped` in [commands/manifest.txt](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/manifest.txt) (so `make install` and releases ship all 10 commands) and upgrade `commands/lsp/` with `lint`-backed `textDocument/codeAction` Quick Fixes (proven byte-identical `.c`/`.h`), incremental sync (`change: 2`), and cooperative single-threaded idle workspace indexing.
- **Design & files:**
  - [commands/manifest.txt](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/commands/manifest.txt), `tools/test-local-install.sh`, `tools/check-install-script.sh`, `docs/src/reference/cli.md`, `commands/**/README.md`: Flip `bind`, `graph`, `lint`, `repl` to `shipped` and add sub-second installed-prefix smoke checks (relies on PR 8a's `etc/package.mk` install for `x2c bind`).
  - `commands/lint/{lint,fix,x2c-lint}.x`: Pair fix edits with `(code, line, message)`; extract `Lint.check_parsed(l, c, ast, rows)` (so LSP never re-parses); expose `Lint.prove_overlay` in `fix.x` proving byte-identical `.c`/`.h` in-process on `SourceView` overlays without mutating disk.
  - `commands/lsp/{lsp,analysis,references,actions}.x`: Add `commands/lsp/actions.x` (~120 lines) serving `textDocument/codeAction`; switch `textDocumentSync.change` to `2` (applying every range/full `contentChanges` entry in order); factor `ProjectBuild.plan` input discovery out of `references.x` into `LspWorkspace.project_inputs` and drain 1 unanalyzed file per idle slice within the 64 MiB restart checkpoint.
- **Compatibility / Bootstrap:** Backward-compatible LSP (`change: 2` still accepts full-text edits); zero new Makefile gates (`commands-check` already tests all 10 commands); no bootstrap refresh needed.
- **Focused validation:** `make commands && make commands-check`, `sh tools/test-local-install.sh`, `bash tools/check-install-script.sh`, extended `commands/lsp/tests/{features,protocol}.py` (UTF-16 incremental edits, Quick Fix on unsaved overlay, idle `workspace/symbol`), `python3 commands/lsp/tests/restart.py "$PWD"`.
- **Plan review:**
  - *Trusted facts:* `commands/manifest.txt` is the single maturity owner; `LspWorkspace.analyze` owns open parses/overlays; `fix.x` owns C/H equivalence proof.
  - *Reuse / deletion:* Zero duplicated lint rules; deletes duplicate `ProjectBuild.plan` discovery in `references.x`. New: `actions.x` (~120 lines) and `index_queue`.
  - *Idiom:* Single-threaded cooperative loop with existing 64 MiB checkpointing; no thread pool or parallel AST DB.
  - *Validators / negative fixtures:* `fix.x` equivalence gate prevents behavior-changing Quick Fixes; negative tests for UTF-16 incremental edits and unparseable overlays returning empty `codeAction`s.

---

### PR 11 (Wave 0) — Embedded Lisp Synergy

- **Result:** Polymorphic Lisp sequence/collection ops over `List`, `Array`, `Map`, and `String`; automatic `Lambda` → `Func` coercion at the native call boundary (deleting 26 hand-maintained callback wrappers in `lib/lisp/native.x`); session-scoped `Cleanup` handles (`Lisp.own` + stateful `sqlite` Lisp API); and stdlib exposure (`time`, `url`, `encoding`, `json`, `args`, `random`, `path`) in `lib/lisp-targets/`.
- **Design & files:**
  - `lib/lisp/primitives.x`, `lib/lisp-targets/{algorithms,lisp-targets}.x`, `etc/init.xlisp`: Keep `car`/`cdr`/`cons` strictly `List`-typed; add polymorphic `len`/`length`, `ref`/`get`, `keys`, `values`, `contains?`, `reverse`, `array?`, `map?`, plus `Array`-aware `map`/`filter`/`foldl`. Expose `Json.parse`, `Time.*`, `Url.*`, `String.base64_*`/`hex_*`/`percent_*`, `Path.*`, `Random.uuid_v4`, `Args.parse` in `lisp-targets.x` (stays outside `lib/x2c.x` prelude).
  - `lib/lisp/{evaluate,native}.x`: Add one 15-line variadic `_lisp_lambda_func` bridge (`Func.new_context` rest adapter); coerce `<lambda>` arguments into `Func` slots on the `<lambda>` slow path in `_apply`; **delete 26 hand-written callback wrappers** from `lib/lisp/native.x` (retaining only `_iter_init` and the 10 Lisp-truth `_predicate_*` wrappers).
  - `lib/lisp/sessions.x`, `lib/lisp-bindings.x`, `packages/sqlite/src/sqlite.x`, `packages/yyjson/src/yyjson.x`: Add `Lisp.own(lisp, ptr)` (rejecting frozen sessions with `<bad-state>`); switch `sqlite` `Database`/`Prepared` to `Scope.malloc_finalized` and add stateful `sqlite-open`/`close`/`db-query`/`db-execute`/`transaction` (directly accepting Lisp lambdas!); keep stateless `sqlite-query`/`execute` and `yyjson` `json-*` aliases for compatibility.
- **Compatibility / Bootstrap:** Additive runtime Lisp API; zero size increase for non-Lisp programs; no bootstrap refresh needed.
- **Focused validation:** `unittest/test-lisp.x` (polymorphic ops, `car`/`cdr` negative tests, `Lambda`→`Func` coercion + wrong-session `<bad-state>`, `Lisp.own` cleanup + frozen rejection, new stdlib bindings), `make -C packages/sqlite test`, `make -C packages/yyjson test`, verify `examples/foreach.x` binary size unchanged.
- **Plan review:**
  - *Trusted facts:* `Func.signature()` owns parameter types; `Scope.malloc_finalized_in` + `Lisp.storage()` own deterministic LIFO cleanup on `Lisp.destroy`.
  - *Reuse / deletion:* Deletes 26 hand-written wrappers in `lib/lisp/native.x`; reuses `Scope.malloc_finalized_in` and existing stdlib modules.
  - *Idiom:* Composes `Func` rest adapters, `Var` tags, and `Scope` finalizers; no refcounting GC or second FFI layer.
  - *Validators / negative fixtures:* Existing `<bad-types>`, `<bad-state>`, `<bad-arity>`; negative tests for `car`/`cdr` on `Array`/`Map`, wrong-session callback, frozen `Lisp.own`, and closed SQLite handle.

---

### PR 12 (Wave 0) — `NativeModule` Runtime Loading *(Audit of Existing Plan)*

- **Source plan:** [plans/runtime-native-modules.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/runtime-native-modules.md) (proposed 2026-11-24).
- **Audit result against `origin/dev` (`dc79240c5`):** **Zero architectural drift.** `run-preprocessor-boundary.sh:112-113`, `src/toolchain.x:380-386`, `src/meta-group/emission.x:325-341`, `src/meta-native/modules.x:241-285`, `src/meta-group/staging.x:104-120`, and thread-start descriptor freeze (`lib/thread.x:149`, `lib/var/classes.x:85-92`) all match the plan verbatim.
- **2 implementation clarifications identified in audit:**
  1. **macOS host link:** Add `--loader <host-exe>` to `x2c build --kind module` (populated by `NativeModule.build` via `x2c_get_executable()`) instead of hardcoding `bin/x2c` as `-bundle_loader`.
  2. **Internal Symbol disambiguation:** `src/cli/requests.x:11` uses `<module>` for `"meta-module"`; give `"module"` a distinct internal Symbol (e.g. `<runtime-module>`).
- **Compatibility / Bootstrap:** Opt-in `--export-runtime`; ordinary builds remain unchanged; requires one bootstrap refresh because the compiler starts calling `lib/native-module.x`.

---

### PR 13 (Wave 2; soft: PR 11, PR 12) — `x2cui` Live Direct-Manipulation Builder *(Audit of Existing Plan)*

- **Source plan:** [plans/x2cui-builder.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/x2cui-builder.md) (proposed 2026-11-24).
- **Audit result against `origin/dev` (`dc79240c5`):** Recent `x2cui` tooltip/TextField/input commits do not conflict, and all CUI inspector/canvas/input-hook primitives are already wrapped in `packages/x2cui/src/x2cui.x`. **3 concrete drifts from `x2cui-lisp-surface` "As built" must be added to PR 13's scope:**
  1. **Runtime component table (~60 lines in `x2cui-view-generate.x`):** "As built" emitted `if` chains instead of a table; add a read-only `ViewComponentInfo` / `ViewOptionInfo` table generated from the same `Type.fields`/`Type.members` queries to drive the palette and inspector.
  2. **Add `grid` and `stack` to `_view_functions`** (`x2cui-view-generate.x:43-51`), which currently lists 31 components and omits both.
  3. **Capture `cui_id` (`cui_last_id`) inside generated `_view_draw_*`** (`x2cui-view-generate.x:178-199`) and invoke `view.on_draw(user, node, parent, id)` while tracking the parent stack.
- **Validation:** Off-screen click-to-select (handler suppressed), drag-reorder saved tree check, HyperCard message bubbling with/without `(pass)`, and load/save round-trip.

---

### PR 14 (Wave 2) — Public `/demos/` Wasm Showcase & Build-Time "x2c → C" Preview (`site/`)

- **Result:** Promote the already-built interactive `x2cui` Wasm + WebGL 2 demos out of `/secret/` onto public, indexable `/demos/` with full capability detection + visual fallbacks, and add instant, zero-server **"x2c → Generated C / H"** tabs on every `/examples/` gallery and tour page.
- **Design & files:**
  - `site/src/pages/demos/index.astro`, `site/scripts/cui-demos.mjs`, `site/src/components/SiteHeader.astro`, `packages/x2cui/web/index.html`, `site/public/demos/{gallery,stress}.png`: Install `gallery` and `stress` into `site/dist/demos/{gallery,stress}/` (strip `noindex`, add canonicals/sitemap inclusion, keep `/secret/*` as `noindex` redirects); add WebGL 2 detection (`canvas.getContext("webgl2")`) alongside Memory64 + JSPI and render off-screen preview PNG + browser requirement note + local run command when unsupported.
  - `site/scripts/translate-examples.mjs` (~80 lines, SHA-256 cached in `builds/site/translated/`, mirroring `playground-programs.mjs`), `site/package.json`, `site/src/lib/example-catalog.ts`, `site/src/components/ExamplesTopic.astro`: Run `builds/0/x2c translate --plain --no-deps` at site-build time for every `examples/gallery.json` entry; render build-time Shiki-highlighted `x2c` | `Generated C` | `Generated H` tabs (with wide-viewport side-by-side toggle and line-count badge). No live compile server (honoring [plans/HISTORY.md](https://github.com/gwf/x2c/blob/dc79240c51daa27ecd445f3e06abdd2cde8562e6/plans/HISTORY.md#L248-L249)).
- **Compatibility / Bootstrap:** Pure static Astro build (`site/` + `packages/x2cui/web/index.html` only); zero compiler/runtime changes; `/secret/` URLs preserved via redirects.
- **Focused validation:** `npm --prefix site test`, `make site-build && make site-check`, Playwright checks verifying `/demos/gallery/` live canvas, mocked missing JSPI / WebGL 2 visual fallback, and `/examples/essentials/` `Generated C` tab matching `builds/0/x2c translate`.
- **Plan review:**
  - *Trusted facts:* `builds/0/x2c translate` owns exact generated C/H; `packages/x2cui` `make web` already builds the Wasm bundles; `check-built-site.mjs` already checks canonicals/sitemap/`noindex`.
  - *Reuse / deletion:* Reuses `cui-demos.mjs`, `playground-programs.mjs`'s SHA-256 cache pattern, Shiki `x2cDarkTheme`, and Playwright. New: `translate-examples.mjs` (~80 lines), `/demos/` landing page, WebGL 2 fallback check, ~20-line tab switcher.
  - *Idiom:* Pure static site generation matching `astro.config.mjs`; zero backend service.
  - *Validators / negative fixtures:* Client-side Memory64/JSPI/WebGL 2 checks prevent downloading multi-MB `.wasm` files only to trap; Playwright negative mocks verify clean fallback UI.
