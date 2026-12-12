---
name: find-x2c-overengineering
description: >-
  Run a bounded audit of current hand-authored x2c
  compiler and runtime source for private machinery that may be unnecessary or
  over-engineered. Use when asked to find live bloat, performative engineering,
  invented internal requirements, or promising deletion candidates in src/
  and lib/. Report candidates. Retain a cumulative record only when requested.
---

# Find x2c overengineering

Find connected internal machinery whose removal may simplify the current
program. Apply PR-10 to public APIs and the standard's "Finding bad code"
section to mechanical scores.

## Select a bounded sample

For an ordinary review, report findings in the reply. With a prepared
checkout, run the scanner from the repository root with temporary state.
See [command effects](../../quick-start.md#command-effects-and-read-only-work)
before using `make commands`. Respect narrower file and output limits.
Inspect source directly when the scanner would exceed them.

```sh
state=$(mktemp -d /tmp/x2c-scan.XXXXXXXX) || exit 1
scanner=agents/skills/find-x2c-overengineering/scripts/overengineering
builds/0/x2c script "$scanner" scan --state-root "$state"
```

To check changes to the scanner itself, the optional
`python3 agents/skills/find-x2c-overengineering/scripts/test-overengineering.py`
probe uses isolated fixtures after `make commands`.

For an explicitly cumulative audit, omit `--state-root` to use
`~/.codex/x2c-overengineering/<repository-id>/runs/`. The command prints
the new run path. It selects up to five private regions. Use `--budget N`
only when the user requests a different bound. A selection alone does
not establish review.

Read [the evidence schema](references/evidence.md), the selected functions or
types in full, their producers and production consumers, relevant tests and
documentation, `git blame`, introducing commits, and available session logs.
Stay within the selected budget. For a cumulative audit, record completed
reviews, including empty and refuted searches, as the schema describes.
Report missing evidence and unreviewed selections separately.

## Decide what belongs in the tracked ledger

Create or update `plans/overengineering-candidates.md` only for an
explicitly requested tracked ledger of source-reviewed live candidates.
Historical calibration is in
[the history](../../../plans/HISTORY.md#reviews-simplification-and-deferred-research).
A live row must name the current
file, function or type, exact lines, machinery, actual consumers, smallest
removal hypothesis, strongest keep case, provenance, confidence, and one next
proof. Do not put a mechanical hit in the ledger before reading its source.

Admit a live candidate only when it is an inward-facing abstraction without an
independent current purpose: a mirror, ledger, registry, replay layer,
reconciliation path, adapter round-trip, or derived state that callers can
bypass in favor of the real owner while preserving intended behavior. Before
presenting it, state the behavior that remains and the existing path that will
provide it. If removal disables a working capability, reject the hit before it
enters the live table. Low adoption never turns a feature into a candidate.

Use these statuses only: `open`, `confirmed`, `rejected`, `superseded`, and
`removed`. Deleted historical examples are calibration, never live candidates.
Mark a row stale when its recorded source digest differs from the current
region; do not preserve an old verdict across changed code without review.

## Apply the hard exclusions

- Inspect only `src/**/*.x` and hand-authored `lib/**/*.x`; exclude
  generated files (including `lib/x2c.x` and `src/linked-meta.x`), examples,
  packages, tools, and tests. Attribute members to their physical files.
- Apply PR-10 to public operations, PR-2 and PR-3 to duplicate owners,
  and FA-7 to forwarding chains. Apply PR-4 and TE-2 to test evidence.
- Separate direct session evidence from inference. Flag review becoming
  implementation, post-hoc plan expansion, and an edge case becoming an
  unbounded completeness obligation.
- Never edit production source or begin a deletion. Use
  `investigate-x2c-overengineering` for one uncertain candidate and
  `simplify-x2c-source` only after Gary authorizes removal.

## Trace a known deletion for calibration

```sh
builds/0/x2c script agents/skills/find-x2c-overengineering/scripts/overengineering \
  trace-deletion COMMIT
```

This attributes deleted parent-side ranges, including deleted files and
replacement hunks. Blame proves last-line provenance, not conceptual origin;
squashes remain provenance walls. Keep restored iterator, error-record, and
source-map deletions as negative controls rather than proof of overengineering.
