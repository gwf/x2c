# Releasing x2c

Everyday work integrates on `dev`, the repository's default branch. `main`
names the commit of the latest release. A release selects one exact source
commit, fully builds and verifies it at `https://staging.x2c-lang.dev`, then
promotes those same compiler and package archives to production. `main`
advances only for a deliberate release, preserving individual commits,
preferably by fast-forward. Development may continue after candidate
selection.

Gary decides each publication by asking for it: a release, or a website
update. That one request covers every step below, including staging,
advancing `main`, the tag, and promotion. The session performs them without
further questions and reports once, with the verified live result or the
exact failure. Approval of a plan or an implementation is not a request to
publish. The [release skill](skills/release-x2c/SKILL.md) owns task
execution; [deployment operations](../etc/release/README.md) owns provisioning,
and recovery commands. Ordinary validation gates
and their costs are unchanged.

A release does not publish x2c.build. That site is a separate project that
uses the [browser SDK](../wasm/README.md).

## The pieces

- `Compiler.version` in `src/cli/requests.x` identifies the compiler version.
  The CLI boundary probe carries a corresponding version string.
- `candidate.yml` manually builds the selected full source SHA. It builds
  the compiler on four platforms and the
  [released package bundles](#released-packages), then
  typesets the complete book PDF, then assembles immutable archives,
  destination indexes and both complete sites.
  It publishes nothing. Tags do not trigger a rebuild.
- Candidate identity is `candidate-<full-sha>-<run-id>-<attempt>`, separate
  from compiler version. A rebuild creates a new identity and requires fresh
  verification, even when its version is unchanged.
- `stage.yml` uploads the candidate to `gwf/x2c-staging`, deploys its complete
  site, verifies live installation on four platforms, and attests the exact
  candidate and site manifests from the immutable build artifact. Staging uses
  its own installer defaults, candidate URLs and explicit index.
- `promote.yml` checks the selected candidate's GitHub-signed staging
  attestations and the published main/tag state, uploads the retained
  archives, publishes the release, deploys the retained production site and
  verifies it. It builds nothing.
- `verify.yml` supplies the release-only install/package checks;
  `restore-pages.yml` restores a previously verified production site.

The compiler builds on `macos-15`, `macos-15-intel`, `ubuntu-24.04`, and
`ubuntu-24.04-arm`. Pinned runners preserve known deployment targets and C
libraries.

`candidate.json` binds archives to source SHA, workflow revision, run,
version, sizes and hashes. Site and verification receipts bind destination
output to that manifest. Named staging/production indexes preserve their
separate URLs; the site publishes its selected index as `packages/index.txt`.
The successful `stage.yml` run attests the candidate manifest and both site
receipts in `gwf/x2c`, outside staging release authority; promotion accepts
only those signed digests. Version, index, installer and site deploy together.
They are no longer release pointer commits on `main`.

## Released packages

`PLATFORMS` and `BUNDLES` in `tools/release-candidate.py` own the released
set. `candidate.yml` builds its matrices from them, and assembly and live
verification check against them. A release publishes these packages:

- Native bundles of pcre2, yyjson, libcurl, termbox2, libuv, and blis on
  all four platforms.
- A native torch bundle on darwin-arm64 and linux-x86_64, the two platforms
  for which PyTorch ships prebuilt CPU libtorch.
- Source archives of app_update, autodiff, and greet. `tools/gen-package-index`
  selects packages under `packages/` and `examples/packages/` with a
  `src/<name>.x` entry and no dependency manifest or `.checkout-only` marker.

raylib and SQLite have no release bundles. Experimental `x2cui`,
`file_store`, `gpu`, and `gpu/cui` are checkout-only. `app_crash` and
`app_native` are also checkout-only. Build their bundles from a checkout
with the package's Makefile. `PACKAGES` in
`packages/Makefile` is a different list: the packages that `make packages`,
`make packages-check` check. The release-validation workflow excludes Torch
and does not run the notes application.

## Cut a release

1. Land intended work and version preparation on `dev`, including generated
   bootstrap updates and the existing source gate. Update `src/cli/requests.x`
   and the version expectations in `unittest/probes/run-cli-boundary.sh` when
   changing the version. Give the release-notes heading, and any changelog
   entry that ships with the release, its date in this step. Do not change
   that date after publication. Select a full source
   SHA containing that work and the published history.
2. Dispatch the full candidate build at that exact SHA:

   ```sh
   gh workflow run candidate.yml --repo gwf/x2c --ref dev \
     -f source_sha="$source_sha"
   ```

   Record the specific successful run ID and candidate identity from its
   manifest. Do not infer identity from whichever run happens to finish last.
3. Stage the selected build using the current staging output commit:

   ```sh
   gh workflow run stage.yml --repo gwf/x2c --ref dev \
     -f build_run="$build_run" -f identity="$candidate" \
     -f expected_output="$staging_output_sha"
   ```

   This step needs the provisioned staging repository, Pages domain and
   scoped publication credential described in deployment operations. A failed
   stage or verification is not a promotable candidate. The final full build
   must precede final staging verification; never rebuild after testing and
   substitute the new bytes.
4. Advance main and create the annotated tag:

   ```sh
   tools/release-main "$source_sha" "$version"
   ```

   The command fetches, checks that main fast-forwards to the source SHA and
   that the commit declares the version, then pushes main and the tag. It
   works from any directory and under any worktree delivery context. A
   repeated run completes a missing step, and `--dry-run` makes every check
   and pushes nothing. Stop on an ancestry conflict or existing conflicting
   tag. Never force main or move a public tag. This action does not publish
   assets by itself and can temporarily put main ahead of the production
   site.
5. Dispatch the selected candidate against the observed current production
   version:

   ```sh
   gh workflow run promote.yml --repo gwf/x2c --ref main \
     -f identity="$candidate" -f expected_version="$current_version"
   ```

   Follow that exact run through upload, Pages, live checks and retained
   proof. Report completion only after production verification succeeds.

Rerun a failed job when the failure is in the runner or a service and not
in the candidate, and say so in the final report.

The retained legacy `pages.yml` source is not part of candidate promotion;
its workflow registration stays disabled, and it is never dispatched as an
alternative to deploying the selected site archive. The 0.15.0 and 0.15.1
releases established the production baseline and recovery path recorded
under deployment operations.

## Update only the website

A website correction does not need a release. The website is built from the
whole `dev` tree, so the book it publishes describes `dev`. Cut a patch
release instead when the book has documented behavior the released compiler
lacks.

1. Stage the selected `dev` commit, using the current staging output commit:

   ```sh
   gh workflow run stage.yml --repo gwf/x2c --ref dev -f mode=website \
     -f source_sha="$source_sha" -f expected_output="$staging_output_sha"
   ```

   Record the run ID. The run verifies the live staging website, then builds
   and keeps the production website for the same commit. Its summary lists
   the book files changed since the production release.
2. Check the staged website, then promote the kept archive:

   ```sh
   gh workflow run promote.yml --repo gwf/x2c --ref main -f mode=website \
     -f website_run="$website_run" -f source_sha="$source_sha" \
     -f expected_version="$current_version"
   ```

   The run deploys without building and compares the live site with the
   archive. The released installer, version, package index, and book PDF
   stay byte for byte. Stop before this step and ask Gary when the staging
   run's list shows book changes that describe unreleased behavior.

[Deployment operations](../etc/release/README.md#website-only-updates) has
the details.

## Versions and packages

While x2c is `0.x`, bump the last number for fixes and the middle number when
behavior users depend on changes. Correct defective published bytes with a
new patch release. Preserve public tags, candidate assets and production
archives for lockfiles; never overwrite them or delete them as rollback.

A bundle records its compiler version, not candidate identity. Install matched
candidate packages with an explicit staging index in a fresh prefix, without
`--force`. Bare `x2c install <name>` defaults to production even when the
compiler came from staging. A production user on an older version must upgrade
before installing packages from the current index; lockfiles retain exact URLs.

## Recovery

Publication spans branches, tags, Releases and Pages and is not atomic.
Upload and verify all assets before exposing release/site pointers. Repeating
an interrupted upload accepts existing identical bytes and adds missing files;
a digest conflict stops it. Rebuilding cannot repair a partial publication:
resume from the retained candidate, or prepare a new candidate.

If assets are complete but Pages failed, retry the retained site deployment.
If production verification fails, restore the previous complete verified site
and latest-release designation using `restore-pages.yml`. Keep tags/assets
available and report any discrepancy between main and the restored site.
Legacy releases without retained candidate proof need the explicit baseline
recovery procedure, not a fabricated receipt. A rollback cannot uninstall
already downloaded bytes; prepare a patch release for broken public archives.

Production fixes normally land on `dev` and select a new candidate. An urgent
fix based on published main must merge back into dev before the next normal
selection. Do not reset dev or discard newer integration commits.
