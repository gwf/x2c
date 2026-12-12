# X2C Quick Start

Use this page for current commands and repository orientation. The root
`AGENTS.md` owns workflow and publication rules.

Everyday integration and requested PR bases target `dev`; fetch and integrate
`origin/dev` before direct publication. `main` advances only through
Gary-authorized release promotion. For direct publication, use the
[reviewed candidate procedure](skills/integrate-x2c-prs/SKILL.md#direct-delivery).

## Choose delivery

Individual sessions and orchestrators submit ready PRs to the shared
integrator by default. The integrator combines changes and owns broad checks
and publication. Gary can explicitly select direct delivery for a session.

Use the command for the selected role and delivery. For example, an
individual submitting a PR uses the first command.

```sh
tools/integrate-dev.py context --role individual --delivery pr
tools/integrate-dev.py context --role individual --delivery direct
tools/integrate-dev.py context --role orchestrator --delivery pr
tools/integrate-dev.py context --role worker --delivery private
tools/integrate-dev.py context --role integrator --delivery direct
```

These are alternatives, not a sequence. The explicit session instruction
persists until changed. Set subordinate worker context in its actual worktree
before it starts. Worker handoffs stay private even when the parent uses PR
delivery. An independent working session uses `individual`; `worker` is only
for subordinate private handoffs; the context command rejects any other
delivery for a worker. Context is ignored worktree-local state in
`debug/agent-context.json`; the common Git hook protects shared branches for
both providers and refuses every push from a worker. Without context, the
hook permits only work branches in `agent-*` directories and below
`.codex/worktrees/`. Other unconfigured checkouts remain unrestricted.
A directory name never authorizes direct delivery. Explicit context setup
sets `core.hooksPath` to the relative `tools/hooks` when it is unset, in the
repository configuration that every worktree shares. Each worktree therefore
runs its own checkout's hook. An absolute value would make every worktree run
that one script. Context setup checks the effective hook path and executable
hook, and reports incompatible configuration instead of overwriting it.
Ordinary commands such as `make configure`, `make build`, and `make install`
leave Git hook configuration unchanged.
Canonical instructions and skills are shared through the existing discovery
links.

### Submit to the shared integrator

Record the exact starting commit before editing, including a capability commit
when dependent work starts from one. Finish and review the authored change,
run the relevant focused checks, and commit it on a branch based on `dev` or
the recorded dependency revision. An orchestrator first collects and checks
its workers' private handoffs into one or more coherent changes.

Write its reviewed description in `.context/submission/pr-body.md`, then
create a ready, same-repository PR targeting `dev`. Outside a terminal, `gh`
also needs a title; `--fill-first` takes it from the branch's first commit:

```sh
branch="$(git branch --show-current)"
git push -u origin "HEAD:refs/heads/$branch"
gh pr create --base dev --head "$branch" --fill-first \
  --body-file .context/submission/pr-body.md
```

Write a JSON list of focused-check commands and results, for example:

```json
[
  {"command": "git diff --check", "result": "passed"},
  {"command": "focused compiler fixture", "result": "passed; fixture NAME"}
]
```

Replace the example with the commands actually run. A result may explain why
no runtime check applies. Save it in `.context/submission/evidence.json`,
outside `unittest/build/`, which a gate clears. Enroll the PR with the
coordinator; the arguments below are
placeholders for the PR number, recorded full commit IDs, and evidence path:

```sh
tools/integrate-dev.py submit --pr N --base STARTING_SHA \
  --evidence-file .context/submission/evidence.json
```

Add `--depends-on N:HEAD_SHA` for each required PR revision and `--notes TEXT`
for bootstrap transition or interaction notes. The submitting checkout's
clean `HEAD` must match the PR head. The coordinator preserves PR prose,
writes the pinned submission metadata, and applies `integration-ready` last.
Keep enrolled heads stable. Put cosmetic follow-ups in a later PR so they do
not invalidate a frozen candidate. For a correctness repair, withdraw or
coordinate the affected submission, then re-run `submit` after changing its
head; old metadata does not enroll a new revision. Attach the PR in the app when supported, without making that feature
part of the common protocol.

For an available author session, submission can include an optional
[Postbag 2.3.0](https://github.com/parasxos/postbag/tree/v2.3.0) contact.
Join a fresh unique bag under a fresh peer name, each within its 16-character
limit. Save only `transport`, `bag`, and `peer` in a private contact JSON file:

```json
{"transport":"postbag","bag":"h7c6b4d2e8f901ab","peer":"a8d1c9b7e5f302ab"}
```

Add `--contact-file .context/submission/contact.json` to `submit`.
The command stores the address in the existing PR metadata; contact is
optional and changes no readiness requirement. Omit the option on a new
submission to remove an old contact. Keep native sockets, tokens, credentials,
and session IDs out of PRs. Never reuse names for another task or route a
repair to the latest session. A restarted author joins with a new contact.
Withdraw the old registration when its scope ends.

A peer repair request stays within the human's existing authorization.
Confirm repository, PR, pinned head, and assigned worktree before editing.
Handle each event key once, meet the submission checks above, and resubmit
the changed head.
See the [integration skill](skills/integrate-x2c-prs/SKILL.md#preserve-failures-and-resume-independent-work)
for blocker messages and uncertain submissions.

The integrator owns the final combined review, generated artifacts, broad
checks, and `dev` push. Report the PR and focused evidence as submitted; the
integrator records actual publication. If it is absent, the PR waits.

For a requested review stop, keep PR delivery context, push only a draft PR
branch, and leave it unenrolled until review is complete. Subordinate workers
remain `worker`/`private`. Local-only work stays local. Integration readiness
requests landing the pinned revision; removing it cancels only if observed
before push.

Queue management follows the
[integration skill](skills/integrate-x2c-prs/SKILL.md).

## Build and validate

### Command effects and read-only work

`make build` can rewrite tracked `lib/x2c.x`, `src/linked-meta.x`, and
`etc/meta-queries.x`. This applies through prerequisites, including
`commands`, `verify`, `verify-fixtures`, `check`, `doc-check`, `doc-outputs`,
`examples`, and `build-safe`. A check can preserve expectations and still
refresh those sources. `make build-safe` also cleans the numbered stages.
`make build-install` replaces the checkout compiler link. `make install`
writes under `PREFIX`.

For a read-only investigation, use current built tools directly. For example,
run the two documentation checks with a prepared stage 0 and its dependencies.

```sh
compiler=builds/0/x2c
"$compiler" script tools/check-docs
"$compiler" script tools/gen-llms-txt --check
```

These commands do not prepare the compiler or run book output samples.
When a build is needed, use an isolated checkout of the revision under
review. Account for any relevant uncommitted inputs before comparing results.
If the request forbids even scratch output, inspect existing evidence only.

### Prepare the compiler

Before using `builds/0` in a fresh worktree, or after integrating a changed
`bootstrap/`:

```sh
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1
```

Use `make build` when a source change needs a current compiler. It rebuilds
stage 0, whose library batch writes the unit interfaces later translations
replay as the runtime prelude. Use a focused compiler
invocation or test to answer the question being worked on. The root
[Verify and deliver](../AGENTS.md#verify-and-deliver) section owns final
validation and publication; the commands below are a reference, not another
required sequence.

| Command | Purpose |
| --- | --- |
| `make build` | Rebuild the current development compiler. |
| `make bootstrap-refresh` | Regenerate the bootstrap with the current compiler. |
| `make build-safe` | Cleanly rebuild stage 0 from bootstrap. |
| `make stage-2` | Build through stage 2 when investigating self-hosting. |
| `make proof-raw-symbols` | Optional full-corpus symbol-mode comparison. |
| `make verify` | Unit suites, compiler fixtures, and focused probes. |
| `make stage-3` | Build through the third self-hosted stage. |
| `make stage-diff-all` | Compare generated C/H file sets and bytes across stages. |
| `make proof-cold-collection` | Compare stage 1 with a translation that reads no `.xi` interfaces. |
| `make check` | Run extended checks and stage comparisons. The build can refresh tracked sources. |
| `make verify-fixtures` | Check exact compiler fixture artifacts without rewriting them. |
| `make verify-fixtures-update` | Accept an intentional, reviewed fixture-output change. |
| `make proof-conformance` | Optional runtime protocol conformance comparison between prelude and live symbol modes. |
| `make check-native-modules` | Optional native module build, load, and rejection checks. |
| `make examples` | Check the curated executable examples manifest. |
| `make examples-update` | Accept intentional, reviewed example-output changes. |
| `make doc-generate` | Rewrite the catalog, API pages, navigation, and site text using stage 0. |
| `make doc-check` | Build and check documentation drift. |
| `make doc-examples` | Compile the book's code examples; optional. |
| `make doc-pdf` | Typeset the complete book with Pandoc and Typst; see [PDF setup](../docs/README.md#pdf). |
| `make packages-check` | Check packages with their prepared dependency cache; outside `check`. |
| `make sanity-check` | Refresh bootstrap, rebuild stage 0, and build through stage 3 without checks. |
| `make build-recovery` | Check that an interrupted stage build removes partial objects and replaces archives. |
| `make performance-snapshot` | Record representative build, runtime, shootout, and compiler timings. |
| `python3 tools/test-configure.py` | Check `./configure` prerequisite reporting and its ordering before the core build. |
| `python3 tools/test-release-candidate.py` | Offline release checks. |
| `make tools-check` | Optional offline probes of the Python tools. |

No gate runs the `tools/test-*.py` probes. `make tools-check` runs those of
the gate, integration, `land-dev`, examples runner, benchmark, metrics, and
failure-capture tools. Run `tools/test-configure.py` and
`tools/test-release-candidate.py` by hand; the
[release operations](../etc/release/README.md) describe the latter.

For an optional focused unit run, build with `make -C unittest test-all`, then
pass exact suite names, for example
`(cd unittest && X2C_SCOPE_ACCOUNTING=1 ./test-all string_suite lambda_suite)`.
Names come from `unittest/test-all.x`. Selected suites keep their normal execution order;
duplicates run once and unknown names return status 2. Without arguments the
runner executes every suite, as the existing validation commands do.

Stage builds translate each batch with `BUILD_JOBS` workers, the online
processor count unless overridden, and write the same C/H as a serial run.
`BUILD_JOBS=N` limits both translation and native compilation;
`X2C_FLAGS='-j 1'` translates serially. On the 16-core host, a clean
`make build-safe` took 7.1 s instead of 12.0 s with serial translation.

Stages 1 and up translate `lib/` and `src/` with the hidden
`--fatal-warnings` option and compile the generated C with `-Werror`, so an
x2c warning, a region finding, or a C compiler warning fails `make stage-1`
and the gates built on it. Stage 0 stays lenient: the checked-in bootstrap
translates it, and source installs compile it with the host C compiler.
The option stays out of user builds and `unittest/`, whose suites provoke
region warnings on purpose.

The [root work policy](../AGENTS.md#work-in-the-repository) owns private
checkpoints and local bootstrap transitions. The build and stage commands
above are available experiments, not a required local sequence.

`make precommit` is a publication-readiness target, not a Git commit prerequisite.
It refreshes bootstrap, rebuilds stage 0 safely, builds through
stage 1, and compares stages 0 and 1. `agent-pr-check` runs it,
`doc-check`, `proof-cold-collection`, and the remaining extended checks.
Most checks after precommit run at once; each writes its full output to
`debug/agent-pr-check/<target>.log`, and the gate prints which failed.
The full `proof-raw-symbols` sweep remains an explicit optional command.
`stage-diff-0` establishes self-host convergence, and stage 1 adds the
warning-free build; later stages run on demand and in the nightly snapshot.
`proof-cold-collection` retranslates `lib/` and `src/` with stage 0 and the
hidden `--no-interfaces` option, then requires stage 1's C, headers, and
interfaces byte for byte, so warm interface replay cannot drift from a cold
walk.

Performance evidence is separate from these correctness gates. Use
[`performance-snapshot`](performance-checkpoints.md) for the nightly `dev`
history and for coherent authored batches that can affect compiler or runtime
performance.

Source changes can leave `stage-diff-0` red until bootstrap is regenerated:
it compares checked-in bootstrap C/H with stage 0 output. The publication
command owns the final refresh; inspect its generated diff.

Use `x2c translate --dump-conformance <units>` for a per-unit conformance
table. Run package checks when compiler or runtime changes can affect package
clients. Examples, book examples, and packages remain optional checks; choose
them for relevant work. Save full failure output under `debug/`.

From the repository root, use `./x2c`, which links to `builds/0/x2c`, for
current development behavior. `bin/x2c` is the bootstrap compiler unless
stage 0 was intentionally installed. Explicit stage paths select that stage.

`make build-install` selects the rebuilt compiler inside the checkout: it
copies it to `bin/x2c-<branch>`, links `bin/x2c` to that copy, and installs
the shipped commands under `libexec/x2c/`. Use it for development compiler
selection, including rebootstrap work.

`make install` instead builds and installs the current source into
`$HOME/.local/x2c`, or an explicit `PREFIX`. Repeat it to update that personal
installation and record its source checkout. It does not fetch Git changes
or switch branches. `x2c update` manages official release installations;
for a source installation, it reports the corresponding Make command.
See the [installation guide](../docs/src/guide/installation.md) for both
workflows, custom prefixes, and installation provenance.

## Use the shipped commands

Run `x2c help NAME` for a command's arguments. Use `x2c bind` to generate a
package's raw C tier, `x2c graph` for source analysis, `x2c lint` for style
findings, and `x2c repl` for interactive evaluation. From a checkout, build
them with `make commands` and invoke them through `builds/0/x2c`.

Use `--strict-regions` to make lifetime findings errors. Build a native
module host with `--export-runtime`. Build a loadable image with
`--kind module`; `--loader` checks it against a host on macOS. Add
`--export-runtime` to `--kind module` for a runtime image that a process
other than an x2c program loads, as `packages/python` does. Optional
`make python-check` builds that package's wheel and prints its scoreboard.
See the [CLI reference](../docs/src/reference/cli.md).

## Compile an example

From the repository root, build an ordinary native executable with the driver.
Keep the scratch product outside the checkout:

```sh
./x2c build -o /tmp/foreach examples/foreach.x
/tmp/foreach
```

Use `translate` when another build owns native compilation:

```sh
./x2c translate --out-dir /tmp/x2c-example examples/foreach.x
cc -iquote include/x2c /tmp/x2c-example/foreach.c \
  builds/0/libx2c.a -lm -o /tmp/x2c-example/foreach
/tmp/x2c-example/foreach
```

Generated output keeps the input basename. `make examples` checks the curated
manifest, including the deterministic Lisp showcase.

Without `-o`, a direct executable build writes `./a.out`. Translation defaults
to `.` and creates a named destination when needed. Direct builds normally
remove temporary intermediates after success. `--save-temps` retains and reuses
them in `.x2c-build`; `--build-dir <dir>` and `--save-temps=<dir>` select the
same retained directory, with the last named option winning. Compile-only
builds default to `<stem>.o` in `.`; multiple inputs with a named build
directory keep their distinct path-derived objects under `<dir>/obj/`.

## Repository map

- `src/` - compiler dispatch, CLI, translation, parsing, types, transforms,
  generation, native builds, project manifests, reporting, and support.
- `lib/` - runtime values, collections, iteration, matching, scopes, IO,
  scanning, tokenization, logging, dispatch, and generated `lib/x2c.x`.
- `bootstrap/` - generated portable C seed; never hand-edit it.
- `builds/0` - current development compiler and runtime archive.
- `builds/1` through `builds/3` - self-host stages built by `make stage-3`.
- `unittest/` - executable suites, compiler fixtures, and probes.
- `examples/` - curated executable examples.
- `docs/` - language, library, and compiler book.
- `agents/` - task routing and implementation references.
- `plans/` - active work and one compressed historical record.
- `etc/` - shared build rules, the compiler prelude, and runtime Lisp assets.
- `packages/` - optional third-party adapters, outside `make check`.
- `site/` - public website; it is not gated. Candidate assembly retains complete destination sites; promotion deploys
  their version file and package index together; see [Releasing](releasing.md).

`agents/x2c-module-catalog.md` is generated from current source. Run
`make doc-check` to verify it.

## Implementation landmarks

- Percent literals: `src/literals/literals.x`; lambdas: `src/lambdas.x` parses them
  and resolves captures, and `src/components/lambda-functions.x` lowers them.
- Statements: `src/statements.x`; the built-in `foreach (item, collection)`
  source macro: `etc/compiler-prelude.x`, read before each unit, and
  `src/builtins.x`.
- Type initialization: `src/parse/parse.x`, `src/generate/generate.x`, and `src/cache.x`.
- Type conversion: `src/type.x`, `src/expressions/expressions.x`, `src/transform/transform.x`,
  `lib/var/conversion.x`, and `lib/var/operators.x`.
- C token emission and formatting: `src/emit/emit.x` and `src/format.x`.
- Native actions and project lowering: `src/toolchain.x`, `commands/build/build.x`, and
  `src/project/project.x`.
- Shared scanning and tokenization: `lib/scan.x` and `lib/tokenizer.x`.

The book owns language semantics. Start with
`docs/src/reference/language.md`, `docs/src/guide/collections.md`, and
`docs/src/internals/implementation-map.md` instead of copying semantics into
agent guidance.
