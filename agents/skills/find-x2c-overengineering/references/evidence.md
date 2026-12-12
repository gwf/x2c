# Evidence record

Each scan writes a new run directory. Keep the inventory and selection intact.
Record the review separately so an interrupted selection remains eligible.

## Read a scan

- `commands.txt` records the scan command.
- `inventory.json` version 2 lists the physical files of the authored
  compiler and runtime units, including nested members. Its source digest
  covers their sorted paths and contents. `unlocated` lists definitions
  without a usable physical range. Treat them as coverage gaps.
- Each region has a `path:symbol` candidate ID. Its `span` holds zero-based
  byte offsets in that file, with the end excluded. `start` and `end` are
  inclusive one-based lines. The region digest covers the exact span.
- The scanner ranks authored functions and private typedefs of structs and
  enums with at least five members. A lint match adds half its weight,
  rounded down and capped at 15. A five-site bookkeeping match therefore
  contributes zero points. Reference counts are spelling estimates. Verify
  callers and provenance in source before drawing conclusions.
- `selection.json` records the budget and selected regions. Selection
  alone never counts as a completed review.

## Record a review

Write the evidence for each reviewed region in `report.md`. Append one JSON
object per completed review to `attempts.jsonl`. Include `candidate_id`,
`source_digest`, `outcome`, `reason`, and any `commits` or `sessions`.
Copy the digest from the region. The outcomes are `candidate`, `empty`,
and `refuted`.

A later scan of the same state directory skips a completed region only
when its physical candidate ID and body digest still match. This applies
to earlier logs too. Version 1 scans used expanded offsets against entry
files. Verify their locations before citing them. Leave old runs intact.

When Gary requests a tracked ledger, use this table.

| Candidate | Location | Machinery | Claimed purpose | Production consumers | Overreach evidence | Removal hypothesis | Strongest keep case | Provenance | Status / confidence | Next proof |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |

Refresh line numbers whenever reviewing a row. Confidence describes the
evidence for the disposition. Confirm public obligations independently of
observed callers.
