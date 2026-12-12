# Repository guidelines

x2c is a shipped, self-hosting superset of C developed on `dev`. Only a
requested release advances `main`. The compiler (`src/`) and runtime (`lib/`)
are working examples of the language.

Treat Gary's architecture and established boundary contracts as premises.
Inspect the owning contract when uncertain. Surface concrete conflicts before
changing the architecture, adding compensating machinery or imposing new
caller obligations. This takes precedence over generic robustness,
verification and completion guidance.

## Start with the task

Read the nearest `AGENTS.md`, any named plan or specification, relevant
source and tests, and a working example. Use the [task directory](agents/README.md)
to select the smallest matching skill and references.

@agents/README.md

Questions, investigations, reviews and plans are read-only. Answer in the
conversation unless Gary authorizes a saved record or other changes.
Respect limits on scratch work too. See
[command effects](agents/quick-start.md#command-effects-and-read-only-work)
before building in a checkout under review.

Implementation authorizes routine choices, verification and delivery within
scope. Complete missing plan details and design review yourself. Resolve
consequential open choices with Gary, especially public semantics,
compatibility and caller obligations. If a repair would roughly double the
code, concepts, validation or cost, simplify the boundary or ask first.
Follow explicit direction with the smallest proportionate action. Depart
from it only for a concrete safety or correctness risk and state the risk.

When Gary flags incorrect, slow, wasteful or off-scope work, stop that work
and check the concern against a known baseline before continuing.

Use subagents for independent discovery or bounded work. Before launching
implementation workers, load `orchestrate-x2c-work`. The parent owns
delivery. Workers return private handoffs. Verify reported findings against
current source and reproduce claimed behavior before acting or reporting.

## Write x2c that belongs here

The [book](docs/src/SUMMARY.md) owns language and library semantics.
Source and tests establish current behavior. Update the book when documented
behavior changes. Prefer composing existing operations and language features.
Follow connected simplifications across files within the requested scope.

- Follow the [code standard](agents/x2c-code-standard.md), including PR-4 on
  trusting established facts, PR-6 on representations and ER-4/ER-5 on
  shared Error causes. Consult the [philosophy](agents/x2c-philosophy.md)
  for the facts behind the rules.
- Use [Match and literal templates](agents/replacing-manual-ast-walks-with-match.md)
  for AST structure. Reuse ordinary binding, typing, scope, lifecycle,
  placement, diagnostics and emission order.
- Accept any canonical AST List by structure and position. Compile-time
  code can construct these forms. Do not authenticate origin or add a
  second validator. See "Macro-visible syntax" in the
  [language reference](docs/src/reference/language.md).
- Free names in macros resolve where the expansion lands. Only `using name`
  retains a file-scope declaration. `using $name` creates a fresh private
  name. Preserve these choices.
- Emitted calls and bootstrap depend on public runtime signatures. Preserve
  that ABI unless the task authorizes a compatibility change.

Review the design before implementation and the authored diff before
publication validation. Remove duplicated checks and unnecessary machinery.
Look for existing code to reuse or delete. Fix what you find within scope.
Durable plans follow [plans/README.md](plans/README.md).

## Work in the repository

Inspect tracked and untracked changes before committing. Preserve unrelated
work. Destructive operations outside the request require approval. Keep
temporary outputs in `/tmp` or `unittest/build/`, notes in `.context/` and
full failure logs in `debug/`. Keep new files ASCII and remove debug probes
from shipped code.

Edit authoritative sources. Use the [generation targets](agents/x2c-development-guide.md#authoritative-and-generated-files)
for derived files. Never hand-edit bootstrap C/H.

Private commits are checkpoints, including incomplete experiments. A local
commit alone requires no build, test, gate, performance checkpoint, generated
refresh or separate bootstrap commit. Keep the compiler and bootstrap usable
for the next step. Refresh bootstrap before adopting a capability the seed
cannot consume. Introduction, rebootstrap and adoption may share one branch
and publication batch. Published tips must rebuild from their shipped seed.

## Repo map

See [source ownership](src/README.md) and the
[repository map](agents/quick-start.md#repository-map).

## Verify and deliver

Reproduce defects before editing. Verify observable behavior with focused
tests or executable examples. Follow [test instructions](unittest/AGENTS.md)
and preserve expectations during ordinary checks.

Before using `builds/0` in a fresh worktree or after integrating changed
`bootstrap/`, run `mkdir -p debug && make build-safe >debug/bootstrap.log 2>&1`.
Use [quick start](agents/quick-start.md) for focused and optional commands.

### Select integration ownership

Respect intended design succession across branches. Reassess intervening
fixes and tests against a replacement design. Preserve unaffected
requirements. Merge order and timestamps alone cannot decide precedence.

Establish or switch [delivery context](agents/quick-start.md#choose-delivery)
with `tools/integrate-dev.py context --role <role> --delivery <delivery>`.
The selected mode authorizes its necessary network operations.
Stop on conflicting hook configuration. Tell workers the selected delivery
and set each to `worker`/`private`. Workers never merge `dev`, gate or push.

- By default, individuals and orchestrators [submit a ready PR](agents/quick-start.md#submit-to-the-shared-integrator)
  targeting `dev` with focused evidence. Enroll the pinned revision through
  `tools/integrate-dev.py submit`. A PR alone does not enroll it. Without
  an integrator, submissions wait. Withdrawals apply when observed before push.
- Local-only work stays local. For a requested review stop, keep PR
  context, push only a draft PR branch and leave it unenrolled.
- Direct delivery requires Gary's explicit instruction. The individual
  or orchestrator then owns integration, review, validation and publication.
  Follow the [two-step procedure](agents/skills/integrate-x2c-prs/SKILL.md#direct-delivery).
  Use `--review-stop` before `--publish-reviewed`.

### Validate publication

The standing `integrate-x2c-prs` session or explicitly selected direct
publisher owns final generated artifacts, applicable performance work and
[publication validation](agents/skills/integrate-x2c-prs/SKILL.md#validate-publication)
once per coherent batch. Review generated changes before publishing the
pinned candidate. Report whether work is local, submitted or published.

### Process ceiling

Preserve existing validation targets. Changes to `precommit`, Gary's readiness
sequence, must simplify it, speed it up or be necessary for build correctness.
Keep `sanity-check` to bootstrap refresh, safe rebuild and builds through
stage 3. Additions to `agent-pr-check` require removing or consolidating
comparable existing work.

Get Gary's explicit approval before adding, expanding or reordering process
that increases build or precommit time, or adding a recurring gate, test
requirement, planning step or commit step. Identify comparable work to
remove or consolidate. Keep optional checks optional.

## Report delivery state

Follow Clear communication in the maintainer's personal agent settings.
Distinguish current repository requirements from recommendations. Verify
worktree and remote state before saying a workspace is safe to delete.
