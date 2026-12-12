---
name: investigate-x2c-overengineering
description: >-
  Deeply adjudicate one current x2c src/ or lib/ overengineering candidate by
  tracing its behavior, consumers, ownership, history, and session provenance.
  Use after a bounded audit identifies a specific mechanism. This skill proves
  or rejects the candidate. Record the result only when requested.
---

# Investigate one x2c overengineering candidate

Resolve one named mechanism, a row from `plans/overengineering-candidates.md`,
or a region selected by `find-x2c-overengineering`. Stay within that scope. Do
not implement a deletion.

Read [the adjudication checklist](references/adjudication.md). Trace the full
connected mechanism: producers, consumers, ownership and lifetime, errors,
side effects, generated output, tests, documentation, and history. When commit
provenance points to an agent session, inspect the raw session and distinguish
what it states from what the code history merely suggests.

Present the retained behavior and existing owner before counts and the
removal hypothesis.

Choose exactly one disposition:

- `confirmed`: an existing path preserves every intended capability and a
  connected purposeless abstraction can plausibly disappear;
- `rejected`: the machinery carries a distinct current obligation;
- `superseded`: current source no longer matches the recorded candidate;
- `removed`: the region is absent from the current tree; or
- `open`: one named, bounded proof is still missing.

Use `open` for one bounded uncertainty about purpose or retained behavior.
Apply PR-10 before treating absent in-tree callers as evidence.

Report the disposition, exact current lines, evidence, strongest
counterargument, confidence, and next proof. Update the tracked row or
external report only when the request authorizes that record. If the
original run is unavailable, give the evidence in the reply.

A `confirmed` result is a recommendation, not authorization. Hand an approved
removal to `simplify-x2c-source`. Never edit `src/`, `lib/`, generated output,
tests, or documentation while using this skill.
