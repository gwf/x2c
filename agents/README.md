# Working on x2c

Use the [root instructions](../AGENTS.md) for scope, authorization and
delivery. Start with the requested result, a relevant working example and its tests.
Use [quick start](quick-start.md) for setup, [command effects](quick-start.md#command-effects-and-read-only-work)
and the [repository map](quick-start.md#repository-map).

## Select the task skill

Choose by what the user wants back. A question about an operation does
not authorize running it. For example, explain how to publish from the
delivery instructions. Operate the queue only when assigned integration.

For a report, stop after gathering evidence and identifying gaps. If a
review leads to a requested fix, keep the reproducer and use the repair
skill. If the intended behavior is unsettled, check the book and ask
about the specific conflict before changing the implementation.

### Understand, plan or implement

- [plan-x2c-change](skills/plan-x2c-change/SKILL.md) answers a behavior question
  or settles a design. Present a plan only for a proposed change.
- [query-x2c-project](skills/query-x2c-project/SKILL.md) follows callers, types,
  paths and syntax in compiler-backed snapshots.
- [proposed-module-layout](skills/proposed-module-layout/SKILL.md) assigns
  operations and storage to proposed components without moving source.
- [execute-x2c-plan](skills/execute-x2c-plan/SKILL.md) implements and verifies
  a decided change.
- [fix-x2c-bug](skills/fix-x2c-bug/SKILL.md) reproduces a defect, traces its
  cause and verifies an authorized repair.
- [integrate-x2c-package](skills/integrate-x2c-package/SKILL.md) integrates a
  C library or assesses an existing package against developer tasks.
- [typesafe-ai](skills/typesafe-ai/SKILL.md) covers workflows with TypeSafe
  System One models such as Jev.

### Investigate or improve source

- [review-x2c-repo](skills/review-x2c-repo/SKILL.md) reports reproduced
  findings and gaps for the requested area.
- [find-redundant-validation](skills/find-redundant-validation/SKILL.md)
  ranks checks and traces the guarantees behind them.
- [find-x2c-overengineering](skills/find-x2c-overengineering/SKILL.md)
  discovers candidates for removal in a bounded sample.
- [investigate-x2c-overengineering](skills/investigate-x2c-overengineering/SKILL.md)
  establishes whether one candidate serves an independent purpose.
- [simplify-x2c-source](skills/simplify-x2c-source/SKILL.md) removes connected
  machinery while preserving behavior.
- [order-x2c-functions](skills/order-x2c-functions/SKILL.md) checks or changes
  reading order while keeping definitions intact.
- [beautify-x2c-source](skills/beautify-x2c-source/SKILL.md) reshapes functions
  and organizes one file.
- [clean-x2c-source](skills/clean-x2c-source/SKILL.md) handles local style,
  spelling, layout and comment audits.

### Coordinate and publish

- [orchestrate-x2c-work](skills/orchestrate-x2c-work/SKILL.md) coordinates
  isolated implementation workers and collects private handoffs.
- [integrate-x2c-prs](skills/integrate-x2c-prs/SKILL.md) operates the standing
  integration queue. Ordinary authors [submit](quick-start.md#submit-to-the-shared-integrator).
- [release-x2c](skills/release-x2c/SKILL.md) stages, promotes, verifies or
  recovers an explicitly requested release or website update.

### Maintain the harness

- [improve-x2c-agent-process](skills/improve-x2c-agent-process/SKILL.md)
  reviews or changes agent guidance and tools on request.
- [agent-failure](skills/agent-failure/SKILL.md) records an incident only
  when Gary explicitly invokes it.

Keep one [canonical skill directory](skills/README.md). Follow the
[authoring guidance](AGENTS.md) when editing it.

## Open references when relevant

- Learn from [idioms](../docs/src/guide/idioms.md), [the language tour](../examples/tours/language/),
  [checked examples](../examples/manifest.txt) and [writing apps](writing-x2c-apps.md).
  The [book](../docs/src/SUMMARY.md) owns semantics.
- Locate code through [source ownership](../src/README.md),
  [implementation map](../docs/src/internals/implementation-map.md),
  [module maps](x2c-code-organization-guide.md), the generated
  [catalog](x2c-module-catalog.md) and [source graph](../commands/graph/README.md#investigate-a-change).
- Apply the [standard](x2c-code-standard.md). Consult [worked examples](x2c-coding-style-guide.md),
  [contract evidence](x2c-philosophy.md) and [exemplars](x2c-philosophy.md#exemplars).
- For compiler work see [AST patterns](replacing-manual-ast-walks-with-match.md),
  [lowering](lowering-with-macros.md), [adapters and macros](adapters-macros-decorators.md),
  [debugging](x2c-debugging-guide.md) and [diagnostics](logger-and-diagnostics-guide.md).
- For builds and delivery see [development](x2c-development-guide.md),
  [shipped commands](../commands/README.md), [external commands](external-commands.md),
  [documentation checks](x2c-docs-drift-report.md), [performance](performance-checkpoints.md)
  and [releasing](releasing.md).
