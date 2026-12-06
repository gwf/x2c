# Working on x2c

Start with the requested behavior, a current implementation, and its tests.
The [root guidance](../AGENTS.md) covers authorization, validation, and
delivery. This page routes tasks to skills and deeper references.

## Learn from working code

- [Writing a good x2c app](writing-x2c-apps.md) gives agents the application
  idioms, x2cui practices, and measured exceptions in one guide.
- [Programming idioms](../docs/src/guide/idioms.md) explains how to choose
  values, collections, protocols, macros, and cleanup.
- [The language tour](../examples/tours/language/) shows the language in
  standalone programs. `examples/manifest.txt` records each example's role,
  check, and expected output; use it to find a relevant smaller example.
- [The implementation map](../docs/src/internals/implementation-map.md)
  connects features to compiler and runtime modules. Read a nearby operation
  and its tests before introducing another implementation.
- [Implementation exemplars](x2c-philosophy.md#exemplars) identifies the
  specific property to learn from each referenced module.

The book under `docs/` owns language and library semantics. This directory
explains how to work on their implementation; link to the book when semantics
are needed rather than maintaining another copy.

## Select the task skill

- [plan-x2c-change](skills/plan-x2c-change/SKILL.md) - answer a question about
  current behavior, or decide a design before implementation.
- [query-x2c-project](skills/query-x2c-project/SKILL.md) - query saved
  compiler-backed project analysis for callers, types, paths, and AST shapes.
- [proposed-module-layout](skills/proposed-module-layout/SKILL.md) - propose
  module components, symbol owners, and private storage changes from source
  responsibilities without implementing the split.
- [execute-x2c-plan](skills/execute-x2c-plan/SKILL.md) - implement, verify, and
  deliver an already-decided change.
- [fix-x2c-bug](skills/fix-x2c-bug/SKILL.md) - reproduce a defect, repair its
  cause, and verify the observable behavior.
- [orchestrate-x2c-work](skills/orchestrate-x2c-work/SKILL.md) - run
  independent changes in parallel worktrees and deliver their combined work
  directly or through the shared integrator.
- [integrate-x2c-prs](skills/integrate-x2c-prs/SKILL.md) - run the standing
  shared integrator, collecting and publishing ready PR batches on `dev`.
- [integrate-x2c-package](skills/integrate-x2c-package/SKILL.md) - integrate a
  C library or judge whether its x2c package is complete.
- [review-x2c-repo](skills/review-x2c-repo/SKILL.md) - investigate the requested
  repository area and report reproduced findings; edit only when authorized.
- [simplify-x2c-source](skills/simplify-x2c-source/SKILL.md) - remove connected
  architectural redundancy while preserving behavior.
- [order-x2c-functions](skills/order-x2c-functions/SKILL.md) - check or revise
  public-first function order and thematic private groups without changing
  function definitions.
- [beautify-x2c-source](skills/beautify-x2c-source/SKILL.md) - rewrite one
  file to the shape standard: short functions, one-line dispatch arms,
  reused owners, glossary names, and reading order, with behavior unchanged.
- [clean-x2c-source](skills/clean-x2c-source/SKILL.md) - improve local source
  style after structural choices are settled, or audit comments.
- [find-redundant-validation](skills/find-redundant-validation/SKILL.md) -
  discover and rank redundant checks without editing.
- [find-x2c-overengineering](skills/find-x2c-overengineering/SKILL.md) - run
  a bounded, cumulative audit for live internal machinery worth deletion
  review.
- [investigate-x2c-overengineering](skills/investigate-x2c-overengineering/SKILL.md)
  - prove or reject one specific overengineering candidate without editing
  production source.
- [release-x2c](skills/release-x2c/SKILL.md) - prepare, stage, promote, and
  verify a release, or recover from a failed one.
- [typesafe-ai](skills/typesafe-ai/SKILL.md) - design and build workflows with
  TypeSafe System One models such as Jev.
- [improve-x2c-agent-process](skills/improve-x2c-agent-process/SKILL.md) -
  review or improve agent guidance and tooling for the requested workflow.
- [agent-failure](skills/agent-failure/SKILL.md) - capture a failure Gary
  explicitly asks to record. It is never selected for ordinary work.

Skills have one canonical copy in `agents/skills/`, exposed through
`.agents/skills` and `.claude/skills`. Authoring guidance is in
[agents/AGENTS.md](AGENTS.md).

## Open references when relevant

- [Code standard](x2c-code-standard.md) - the consolidated definition of
  x2c source style, with rule IDs, detection signals, and repair procedures.
- [Quick start](quick-start.md) - setup, commands, and repository orientation.
- [Philosophy](x2c-philosophy.md) - design principles, implementation facts,
  and the evidence supporting them; read the section relevant to the task.
- [Source style examples](x2c-coding-style-guide.md) - worked examples filed
  under the standard's rule IDs.
- [Module maps](x2c-code-organization-guide.md) - compiler and runtime owners.
- [Releasing](releasing.md) - release workflow stages, site files, versions
  and tags, bundle compatibility, and recovery.
- [Development reference](x2c-development-guide.md) and
  [debugging](x2c-debugging-guide.md) - build details and compiler instruments.
- [Shipped commands](../commands/README.md) include `x2c bind`, `x2c graph`,
  `x2c lint`, and `x2c repl`. The [quick start](quick-start.md#use-the-shipped-commands)
  covers their uses, `--strict-regions`, and building a native module and its
  host with `--kind module` and `--export-runtime`.
- [External commands](external-commands.md) - add or move a command within
  the shared build, identity, manifest, packaging, and smoke-test contract.
- [Lowering with macros](lowering-with-macros.md) - how a compiler lowering
  recognizes its input and writes its output with macros, shown on try, and
  the rules each lowering meets.
- [AST patterns](replacing-manual-ast-walks-with-match.md) - shared canonical
  syntax, Match, templates, and ordinary compiler operations.
- [Source graph](../commands/graph/README.md#investigate-a-change) - optional
  commands for callers, allocation returns, repeated walks, and source paths;
  verify findings in source before changing behavior. Run optional
  `make commands-check` to compile and test it.
- [Adapters, macros, and decorators](adapters-macros-decorators.md) - when
  generation and shared implementations make source clearer.
- [Logger and diagnostics](logger-and-diagnostics-guide.md) - delivery,
  presentation, and lifetime rules.
- [Module catalog](x2c-module-catalog.md) - generated source inventory;
  regenerate it with `make doc-generate`.
- [Documentation checks](x2c-docs-drift-report.md) - what current checks cover
  and what remains unaudited.
