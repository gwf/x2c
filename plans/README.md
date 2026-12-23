# plans/

Internal design and execution records for maintainers; not user documentation.

Active plans live here while their work needs a design or execution record.
Each opens with a `> Status:` block stating its actual state. Durable plans
follow the review below; workspace notes belong in `.context/`.

[HISTORY.md](HISTORY.md) is the single compressed historical record. It keeps
material outcomes, supersession, and evidence limits. Git retains the complete
original plans and research files. Finished plans can be folded into that
record; their instructions do not remain current requirements.

The book owns language/library contracts. Source owners and current repository
guidance own implementation and workflow. A historical rejection does not
forbid a different design or a new workload-supported investigation.

## Current work

The [x2c.build split](x2c-build.md) records the interface that the separate
project uses. The plans for [the IDE](try-ide.md), [its programs](try-apps.md)
and [installation](try-install.md) are historical.

The [0.17.0 mitigation record](0.17.0-mitigation.md) is finished. Release
0.17.0 was published on 2026-12-14. The record keeps the review
dispositions, verification and deferrals.

The [release and development history](HISTORY.md#016-releases-and-subsequent-development)
records the published 0.16 series, installed-package evidence, and completed
compiler, package, website, and UI plans.

Deep List rendering remains deferred. The approved structured lint work
covers optional List output and a thin compiler consumer. Included-header
attribute macros work with `--cpp`. Their visibility in ordinary mode remains
an open question. The [November follow-up](HISTORY.md#deferred-items-follow-up-2026-11-15)
records the earlier findings. The x2cui builder's free-placement mode remains
future work.

## Required plan review

Before a plan is presented for approval, end it with a short `## Plan review`
that states:

- which exact facts existing producers or boundaries establish, and whether
  any proposed consumer rechecks those facts;
- what existing code the design deletes or reuses, and why each new helper,
  representation, traversal, cache, or other lasting mechanism is necessary;
- why the resulting source is direct and idiomatic x2c rather than a framework
  imported from another compiler or language; and
- every proposed validator, dedicated diagnostic, and negative fixture, with
  the wrong output, corrupted state, unsafe native crossing, or deliberate
  public behavior it protects. If there are none, say so.

Revise the design before approval when this review finds a duplicated
guarantee or machinery whose only benefit is earlier or more specific failure.
Tests, fixtures, performance work, and green gates may prove a design; they do
not justify keeping the machinery they exercise.

Each planned change also ends implementation with a source review before
the publication proof. That review inspects the completed authored diff for
the same trusted facts, deletion and reuse opportunities, unnecessary
machinery, and idiomatic x2c choices, and fixes what it finds. It is not a new
gate or a report.
