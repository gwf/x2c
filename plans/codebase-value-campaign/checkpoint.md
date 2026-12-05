# Codebase value campaign checkpoint

> Status: Review requested, December 5, 2026. The installed SQLite milestone works on macOS arm64. Four first-wave submissions are open. No campaign PR has merged into the recorded dev baseline.

Start with the [amended master plan](campaign-master-plan.md) for the approved goals and [evidence by workstream](evidence/README.md) for the measurements, small client programs and outstanding cases. The [original plan](campaign-master-plan-original.md) records the proposals before amendment.

## What an external user can do

An author used an installed x2c to generate a package from the SQLite C header. A separate project installed the prepared package, built it and called SQLite. The query `SELECT 6 * 7` returned 42 using both the system library and a pinned static archive. The consumer ran with the compiler checkout, author directory and dependency cache inaccessible. Installing a source package that declares a native dependency is the next proposed package milestone.

The latest region change checks the fifth Block and Buffer release definition. For `Bytes.cleanup` the compiler must establish the current Block, its backing and the effects of child finalizers. A resize wrapper that registers an unknown callback and a subsequent cleanup both fail strict translation. A callback that writes only the first byte of its own nonempty record passes. The runtime retains the original finalizer order. The checker verifies definitions visible during translation. Importers rely on the provider declaration.

## Existing submissions

GitHub reported all four open against `dev` with the `integration-ready` label at the revisions below. The branch tip was `dc79240c51daa27ecd445f3e06abdd2cde8562e6`. Refresh each PR before merging.

| PR | Workstream | Submitted head |
| --- | --- | --- |
| [#770](https://github.com/gwf/x2c/pull/770) | 2. Runtime I/O | `bd0cc5d006950b2e1f8608132c2bba341d21e103` |
| [#771](https://github.com/gwf/x2c/pull/771) | 6a. Concurrency ownership | `5409be2cb05ce3381e6cbed897bab897c4974d43` |
| [#772](https://github.com/gwf/x2c/pull/772) | 1. Build speed | `4360f632ba37e8832c8ac9e7016f89ae8471622c` |
| [#773](https://github.com/gwf/x2c/pull/773) | 4. Metaprogramming and proposed tags | `5a56ce75d65955ab81abac6c26cc44ab4393d654` |

**Review #773 together with the subsequent tag correction.** Its hashed default collides for PackageValue1 and Votnvsca and changes yyjson's published Boolean tag. Gary approved retaining the compact spelling, making tag queries agree with boxing and registration, and using explicit tags to disambiguate packages. The collision and yyjson acceptance results were obtained after that correction.

## The 16 workstreams

| Stream | Verified result | Remaining scope or qualification |
| --- | --- | --- |
| 1. Build speed | Four paired 16-unit x2cui builds had median wall times of 9.100 s on dev and 6.146 s on #772. The cache checks passed. | Timing applies to that developer build. |
| 2. Runtime I/O | The combined I/O, collection and concurrency suites passed 185 tests. | Review the changes in #770 alongside the combined first wave. |
| 3. Regions | Strict mode verified the five visible Block and Buffer releases. Fourteen invalid Block variants produced no C, H or XI. | Typed-array export remains unproved. The earlier Array.sort_by diagnostic and full-runtime interface difference remain. |
| 4. Metaprogramming | Both collision cases and the published yyjson Boolean tag passed with corrected defaults. | Address the uncorrected proposal in #773 before landing. |
| 5. Opt-in arena | At depth 18, six paired binarytrees runs had median times of 369.715 ms on dev and 91.661 ms with the arena. | Ordinary Scope workloads slowed. The Lisp reader trial gave little benefit. Keep adoption limited. |
| 6a. Ownership | The recovered ownership submission passed in the three-PR first-wave combination. | Review #771 on the proposed landing tree. |
| 6b. Cooperative I/O | A loopback client transferred 2 MiB through 511 partial writes and received EOF. | Timer and multi-channel waiting, full HTTP use and Linux runtime verification remain. A 32-dispatch polling experiment is separate. |
| 7. Compiler extensions | Three autodiff examples and 16 tests exercised the existing extension interface. | More general rewrites and aggregate marshaling still need a caller. |
| 8a. FFI | The installed binding generator worked. Compiler metadata replaced x2cui's 372-function parameter-name table. | Broader handle and callback features remain. |
| 8b. Package composition | The external consumer ran both SQLite packages. | Source installation of native dependencies, transitive dependencies and target composition remain. |
| 9. Generics and derive | Four signed packed-array types passed their caller tests and 308 signature comparisons. SQLite exercised the existing row and equality derives. | Public generators, maps, sets and further derives remain. |
| 10. Commands and LSP | Installed bind, graph, lint and repl each exercised a real workflow. The editor handled ordered UTF-16 edits and restored a closed header from disk. | Lint quick fixes and idle indexing remain. Assess commands individually. |
| 11. Embedded Lisp | Planning only. | Implementation remains queued. |
| 12. Runtime native modules | Planning only. | Implementation remains queued. |
| 13. Live builder | An offscreen native client selected a button, edited its label, saved and reopened the view. | Palette, anonymous components, reordering and compiled handlers remain. |
| 14. Generated C and Wasm | All 66 gallery examples have generated C previews. The checks compared 198 files. | The public Wasm demos remain. |

## Recovery and revision map

Six workers had source changes when credits ran out. Four submissions had reached GitHub. The region worker stopped during verification. The arena worker had a separate implementation. The other ten workstreams were at the planning stage. Recovery verified the coordinator and all six worktrees, including their Git HEADs, staged and unstaged diffs, and retained untracked files. Work continued in an independent clone.

These are the revisions that produced the results. Some verifications ran on different branches. The combined compiler does not include all later implementations.

| Work | Revision used |
| --- | --- |
| Three-PR first wave (I/O, ownership, build) | `5f3c770ace4b938eec4a398cc587f9787be35dba` |
| Tag correction on #773 | `b795b1a1b1a755f3239ca9691c9b5b8803f8e4a8` |
| Installed binding generation | `025d459ebea729091808af7aa4dfa3bf1f45f761` |
| x2cui metadata consumer | `528bd09665d80087302510475eb154980afc25df` |
| Combined bind, metadata and corrected first wave | `62f3b6cf97b8e39d6b1017c7b02d1b049f397b9e` |
| Combined compiler including commands and LSP | `bf67824d896246c544dbdcfef313cecb96c872bd` |
| Checked view and resize wrappers | `e3a90660460a49e326620f8b1e154ae7fb2d8818` |
| Cooperative sockets (includes scheduling work) | `9bcfac9c167eae71493bdf43de67a6241e91b8d3` |
| Typed containers | `490e8f2b85391d1eb4686f07fae55b4a6abb89b0` |
| Native builder | `5aea5e8ffda8d3efae4ebe13587bb06ded3eb5bd` |
| Generated-C preview | `01fb17df02d7c37da8578ecb5a068e3ea4378ab8` |

The original nine-file arena change was recovered as a working-tree patch on the dev baseline. The Lisp reader arena trial and bounded scheduler sampling were measured alternatives. Their results and trial patches are in the evidence index.

## Reviewer brief

Read the amended plan and the evidence for each stream. Compare the submitted heads with the approved behavior, including the tag correction. Identify which results belong to a single implementation, which were tested together, and which remain experiments or plans. Reproduce the focused checks needed for each merge decision. Apply the repository integration procedure to the exact combined revision before publishing. Record what landed, what needs repair and the next concrete consumer milestone.
