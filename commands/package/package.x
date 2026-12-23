/*  package.x -- Package installation into the x2c home

    Copyright (c) 2026 Gary William Flake.

    `x2c install`, `remove`, and `list` manage `<home>/packages`. Fetching
    and extraction run host tools as child processes. A package is staged in
    a sibling directory, built there when it is source, and published with
    one rename. Installs and removals in one home run one at a time.
*/

#pragma x2c strict-regions
#pragma once
#include "system-macros.x"
#include "project/project.x"
#include "compiler/compiler.x"

/* Options owned by the package command, independent of a build request. */
typedef struct PackageOptions {
  String sha256, index, lock;
  List inputs;
  int quiet, force;
} PackageOptions;

#include <stdio.h>
#include <string.h>
#include <sys/utsname.h>
#include <unistd.h>

#include "digest.x"
#include "json.x"

/* install command reports. */

static macro Stmt $report.install.version_pinned(
  Expr $name, Expr $resolved, Expr $version) =>
  _error(%"the index has $($name) $($resolved), not the pinned $($version)");

static macro Stmt $report.install.source_conflict(Expr $name) =>
  _error(%"installed source package '$(
    $name)' differs from the pinned SHA-256. Run 'x2c remove $(
    $name)' and rebuild");

static macro Stmt $report.install.spec_unknown(Expr $spec) =>
  _error(%"unknown package spec '$($spec)'");

static macro Stmt $report.install.source_missing(Expr $spec) =>
  _error(%"no such package directory or archive '$($spec)'");

static macro Stmt $report.install.name_invalid(Expr $name) =>
  _error(%"'$($name)' is not a package name");

static macro Stmt $report.install.target_unmanaged(Expr $target) =>
  _error(%"$($target) exists and is not an installed package");

static macro Stmt $report.install.bundle_version_missing(Expr $name) =>
  _error(%"bundle $($name) has no readable BUNDLE.json version");

static macro Stmt $report.install.bundle_version_wrong(
  Expr $name, Expr $built, Expr $current, Expr $advice) =>
  _error(
    %"bundle $($name) was built for '$($built)', not '$(
      $current)'; $($advice)");

static macro Stmt $report.install.bundle_archive_missing(Expr $name) =>
  _error(%"bundle $($name) has no builds/lib$($name).a");

static macro Stmt $report.install.entry_missing(Expr $spec, Expr $name) =>
  _error(%"$($spec) has no src/$($name).x or src/$($name).xp entry unit");

static macro Stmt $report.install.index_missing(Expr $location) =>
  _error(%"no package index at $($location)");

static macro Stmt $report.install.package_missing(
  Expr $name, Expr $platform, Expr $location) =>
  _error(%"no package '$($name)' for $($platform) in $($location)");

static macro Stmt $report.install.home_missing(Expr $command) =>
  Diagnostics.driver_error(
    %"$($command): no x2c home: install the compiler or set X2C_HOME");

static macro Stmt $report.install.tool_failed(Expr $what, Expr $detail) =>
  _error(%"$($what) failed: $($detail)");

static macro Stmt $report.install.digest_mismatch(
  Expr $p, Expr $expected, Expr $actual) =>
  _error(%"sha256 mismatch for $($p): expected $($expected), got $($actual)");

static macro Stmt $report.install.archive_shape(Expr $tarball) =>
  _error(%"$($tarball) must contain one package directory");

static macro Stmt $report.install.remove_missing(Expr $name) =>
  Diagnostics.driver_error(%"remove: no installed package '$($name)'");

static macro Stmt $report.install.remove_unmanaged(Expr $target) =>
  Diagnostics.driver_error(
    %"remove: $($target) is not an installed package; remove it by hand");

static macro Stmt $report.install.lock_waiting(Expr $packages) =>
  fprintf(
    stderr, "x2c: waiting for another install or removal in %s\n", $packages);

static macro Stmt $report.install.installed(Expr $packages, Expr $name) =>
  fprintf(stderr, "x2c: installed %s/%s\n", $packages, $name);

static macro Stmt $report.install.removed(Expr $target) =>
  fprintf(stderr, "x2c: removed %s\n", $target);

static macro Stmt $report.install.none_installed(Expr $packages) =>
  fprintf(stderr, "x2c: no packages are installed in %s\n", $packages);

static macro Expression $report.install.start_failed(
  Expr $program, Expr $error) =>
  %"cannot run $($program): $(String.new(strerror((int) $error)))";

// the packages lock

/* The packages lock this process holds, and the staging directory it is
   filling. `Diagnostics.driver_error` exits without running deferred cleanup,
   so every failing exit below releases both first. */
static int _packages_lock = -1;
static String _staging = NULL;

/* Returns the home's packages directory, created and locked for this
   install or removal, so another one waits for it to finish and, unless
   `quiet`, says so. `_release_packages` drops the lock as soon as the
   packages are in place; a `run` that installed a dependency must not hold
   it while the program runs. */
static String _locked_packages(String command, int quiet) {
  Path packages = _home_packages(command), lock = %"$packages/.lock";
  if (_packages_lock >= 0) return packages;
  try packages.make_dirs();
  catch %(io-fail *detail): _host_error(detail);
  int held = Path.lock_file(lock, 0);
  if (held < 0) {
    if (!quiet)
      $report.install.lock_waiting(packages);
    held = Path.lock_file(lock, 1);
  }
  _packages_lock = held;
  return packages;
}

/* Staging directories left by an interrupted install are removed first; the
   caller holds the packages lock, so none belongs to a running install. */
static String _work_directory(String packages) {
  foreach (String name, Path.list_dir(packages))
    if (name.startswith(".install.")) Path.remove_tree(%"$packages/$name");
  Path work = %"$packages/.install.%ld".printf((long) getpid());
  work.make_dirs();
  _staging = work;
  atexit(_release_packages);
  return work;
}

/* Removes the staging directory and then releases the lock, so a waiting
   install never meets a half-removed directory. Both are absent after a
   successful command, which makes this safe to repeat. */
static void _release_packages(void) {
  String work = _staging;
  _staging = NULL;
  if (work) {
    try Path.remove_tree(work);
    catch: {}
  }
  if (_packages_lock >= 0) close(_packages_lock);
  _packages_lock = -1;
}

static void _error(const char *message) {
  _release_packages();
  Diagnostics.driver_error(%"install: $message");
}

static void _host_error(List detail) {
  _release_packages();
  Diagnostics.host_error(detail);
}

// installing

/* One install under the packages lock. The package comes from the local
   directory or tarball `source`, or from the archive at `url`; `sha256`
   checks a download or a tarball. `spec` is the operand that named the
   package, and `version` the version it resolved to. `packages` is the
   home's packages directory and `work` the staging directory. */
static typedef struct Install {
  PackageOptions request, String spec, source, url, sha256, version;
  String packages, work;
} Install;

/* One traversal under the home lock. Each fetched pin has its own work
   directory so its parent can stay staged while its children are built. */
static typedef struct Resolution {
  List locked, Map selected, Array rows;
} Resolution;

/** Installs the package named by the request's one operand and returns 0.
    The operand is a local directory, a local `.tar.gz`, a URL with
    `--sha256`, or a name resolved through the package index. A bundle is
    verified against this compiler's version unless `--force`; the compiler
    builds source packages with their pinned dependencies. Failures exit with
    status 2.
*/
int PackageOptions.install(PackageOptions request) {
  Install i = _locked_install(request, request.inputs.car());
  defer _release_packages();
  i.sha256 = request.sha256;
  _locate(i);
  Resolution pins = {.selected = {}, .rows = []};
  _install_package(i, pins, NULL);
  return 0;
}

/* An install of `spec` that holds the packages lock and owns a fresh
   staging directory; the caller defers `_release_packages`. */
static Install _locked_install(PackageOptions request, String spec) {
  String packages = _locked_packages("install", request.quiet);
  return (Install) {
    .request = request, .spec = spec, .packages = packages,
    .work = _work_directory(packages)};
}

/* The operand is a URL, a local path, or a name the index resolves. */
static void _locate(Install &i) {
  String spec = i.spec;
  if (_remote(spec)) {
    if (!i.sha256) _error("a URL needs --sha256 <hex>");
    i.url = spec;
  }
  else if (Path.exists(spec)) i.source = spec;
  else if (spec.is_identifier())
    _resolve(i, _index_row(i.request, spec, i.work));
  else if ("/" in spec || spec.endswith(".tar.gz"))
    $report.install.source_missing(spec);
  else $report.install.spec_unknown(spec);
}

/* A resolved row names the version to record and the archive to fetch. */
static void _resolve(Install &i, List row) {
  i.version = row[1];
  i.url = row[4];
  i.sha256 = row[5];
}

/* Stages, builds, and publishes one package. */
static void _install_package(Install &i, Resolution &pins, List parents) {
  String package = _unpacked(i), name = Path.basename(package);
  if (!name.is_identifier()) $report.install.name_invalid(name);
  if (i.version && name != i.spec)
    _error(%"archive for $(i.spec) contains package $name");
  String staged = %"$(i.work)/$name";
  try Path.copy_tree(package, staged);
  catch %(io-fail *detail): _host_error(detail);
  _require_pins(
    i, pins, ProjectBuild.package_pins(staged), cons(name, parents));
  if (_installed_kind(staged) == "bundle")
    _check_bundle(i, staged, name, pins.locked);
  else {
    _build_source(staged, name, i.spec);
    _mark_source(i, staged, name);
  }
  _publish(staged, i.packages, name);
  if (!i.request.quiet)
    $report.install.installed(i.packages, name);
}

/* The package directory: `source` itself, or the tarball that `source`
   names or `url` downloads, checked and unpacked in the work directory. */
static String _unpacked(Install &i) {
  String source = i.source;
  if (i.url) {
    source = _fetch(i.url, i.work, "package.tar.gz");
    _verify(source, i.sha256);
  }
  else if (i.sha256 && !Path.is_dir(source)) _verify(source, i.sha256);
  return Path.is_dir(source) ? Path.absolute(source) : _unpack(source, i.work);
}

/* SOURCE.json records where a source package came from. A local path
   carries no version of its own. The package it replaces recorded one, and
   a project pin matches a name and a version, so dropping it would send the
   next build back to the index. */
static void _mark_source(Install &i, String staged, String name) {
  String version = i.version;
  if (!version) version = _installed_version(%"$(i.packages)/$name", NULL);
  Map record = {
    "package": name, "source": i.url ? i.url : Path.absolute(i.spec),
    "x2c_version": Compiler.version()
  };
  if (version) record["version"] = version;
  if (i.sha256) record["sha256"] = i.sha256;
  Path.write_text(%"$staged/SOURCE.json", %"$(Var.pretty_json(record))\n");
}

/* Publishes the staged package with one rename, replacing an installed
   package of the same name; a directory that is not an installed package is
   never replaced. The replaced package moves aside inside the work
   directory, which the caller removes. */
static void _publish(String staged, String packages, String name) {
  Path target = %"$packages/$name";
  if (target.exists()) {
    if (!_installed_kind(target))
      $report.install.target_unmanaged(target);
    target.move_to(%"$staged.previous");
  }
  Path.move_to(staged, target);
}

// bundles and source packages

static void _check_bundle(
  Install &i, String package, String name, List locked) {
  Var record = _marker(%"$package/BUNDLE.json");
  String built = _marker_string(record, "x2c_version");
  String current = Compiler.version();
  if (!built) $report.install.bundle_version_missing(name);
  if (built != current && !i.request.force) {
    String advice = %"use a bundle built for '$current'";
    if (_locked_row(locked, name, i.version))
      advice = %"remove the $name bundle row from $(
        i.request.lock) and rebuild";
    $report.install.bundle_version_wrong(name, built, current, advice);
  }
  if (!Path.is_file(%"$package/builds/lib$name.a"))
    $report.install.bundle_archive_missing(name);
}

/* A source package translates in package mode under its staged parent, so
   its public names carry the `<name>__` prefix, then archives. When the
   interfaces translation wrote record a native `meta` prototype of its own,
   it also builds the module an import loads. These are the commands
   `packages/package.mk` runs. */
static void _build_source(String package, String name, String spec) {
  String src = %"$package/src", x2c = Compiler.driver_executable();
  if (!x2c) _error("matching compiler is unavailable; reinstall x2c");
  List units = _source_units(src, name, spec);
  Path builds = _empty_builds(package);
  if (_native_manifest(package)) {
    _build_native(package, x2c);
    return;
  }
  List paths = $("-I", src, "--package-dir", Path.dirname(package));
  _run(%($x2c "translate" "--out-dir" $builds @paths @units), "translate");
  _run(
    $(
      x2c, "build", "--kind", TargetKind.of(<static-lib>).spelling, "--output",
      %"$builds/lib$name.a", "--build-dir", %"$builds/cc",
      @paths, @units, @(_files_with(src, ".c"))),
    "build");
  if (_native_meta(builds, name))
    _run(
      $(
        x2c, "build", "--kind", TargetKind.of(<module>).spelling, "--output",
        %"$builds/$name.module", "--build-dir", %"$builds/module", @paths,
        @units, @(_files_with(src, ".c"))),
      "module build");
  Path.write_text(%"$builds/$name.native.rsp", NULL);
}

/* The package's x2c units include its `src/<name>.x` or `.xp` entry. */
static List _source_units(String src, String name, String spec) {
  List units = NULL;
  try units = _files_with(src, ".x").append(_files_with(src, ".xp"));
  catch %(not-found *): {}
  if (!(%"$src/$name.x" in units) && !(%"$src/$name.xp" in units))
    $report.install.entry_missing(spec, name);
  return units;
}

static int _native_manifest(Path package) =>
  package.join("dependency.json").is_file() ||
  Path.glob(package.join("dependency-*.json")) != NULL;

/* Source Makefiles include ../package.mk. Stage that include beside the
   package and resolve its support files in the compiler's installation. */
static void _build_native(Path package, String x2c) {
  Path support = Path.join(Compiler.home_dir(), "etc");
  if (!support.join("package.mk").is_file()) support = Compiler.home_packages();
  Path recipe = package.dirname().join("package.mk");
  try {
    recipe.remove_file();
    recipe.symlink_to(support.join("package.mk"));
  }
  catch %(io-fail *detail): _host_error(detail);
  _run(
    $("make", "-s", "-C", package, %"X2C=$x2c", %"PACKAGE_SUPPORT=$support/",
      "build"), "native package build");
  String name = package.basename();
  foreach (String product in $(%"lib$name.a", %"$name.native.rsp"))
    if (!Path.is_file(%"$package/builds/$product"))
      _error(%"native package build did not produce builds/$product");
}

/* Only what this compiler builds belongs in the installed package, so a
   builds directory the source tree carried is not archived with it. */
static Path _empty_builds(String package) {
  Path builds = %"$package/builds";
  try builds.remove_tree();
  catch %(io-fail *detail): _host_error(detail);
  builds.make_dirs();
  return builds;
}

/* Whether translation recorded a native `meta` prototype that the package
   owns, so an import loads its module. */
static int _native_meta(String builds, String name) {
  String row = %"native-meta \"$(name)__";
  return _files_with(builds, ".xi").any(
    %!(String path) => row in Path.read_text(path));
}

// installed packages

/* A local path overrides the installed version's source, even if the
   installer verified a digest supplied for a local archive. */
static String _installed_version(String package, String *archive_sha) {
  String kind = _installed_kind(package);
  if (!kind) return NULL;
  Var record = _marker(%"$package/$(kind.upper()).json");
  if (kind == "bundle") return _marker_string(record, "dependency_version");
  if (archive_sha && _remote(_marker_string(record, "source")))
    *archive_sha = _marker_string(record, "sha256");
  return _marker_string(record, "version");
}

/* `bundle` or `source` for an installed package, or NULL for a directory
   without an install marker. */
static String _installed_kind(String package) {
  List names;
  try names = Path.list_dir(package);
  catch %((!or not-found io-fail) *): return NULL;
  if ("BUNDLE.json" in names) return "bundle";
  if ("SOURCE.json" in names) return "source";
  // A case-insensitive install can write the receipt through source.json.
  Path receipt = Path.join(package, "SOURCE.json");
  if (receipt.is_file()) {
    Var record = _marker(receipt);
    if (_marker_string(record, "package") == Path.basename(package) &&
        _marker_string(record, "source")) return "source";
  }
  return NULL;
}

/* Read each receipt once for all its fields. A damaged receipt refuses
   its command instead of aborting it. */
static Var _marker(String path) {
  try return Json.read_file(path);
  catch: return NULL;
}

static String _marker_string(Var marker, String field) {
  if (marker is not <map>) return NULL;
  Var value = marker[field];
  return value is <string> ? value : NULL;
}

// the index

/* Returns the package rows of `text`: its lines holding the six fields
   `name version kind platform url sha256`, where `kind` is `source` or
   `bundle` and a source row's platform is `-`. Blank lines, `#` comments,
   and lines with another field count are skipped. The package index and a
   project lockfile share this format. */
static List install_rows(String text) {
  Array rows = [];
  foreach (String line, text.split_lines()) {
    List fields = line.split(" ").filter(%!(String field) => field != NULL);
    if (!line.startswith("#") && fields.len() == 6) rows.push(fields);
  }
  return rows.list_free();
}

/* The index's first bundle row for `name` on this platform, else its last
   source row for `name`. */
static List _index_row(PackageOptions request, String name, String work) {
  String location = request.index ? request.index :
    "https://x2c-lang.dev/packages/index.txt";
  String path =
    _remote(location) ? _fetch(location, work, "index.txt") : location;
  String platform = _platform(), text = NULL, List source = NULL;
  try text = Path.read_text(path);
  catch %(not-found *): $report.install.index_missing(location);
  foreach (List row, install_rows(text)) {
    if (row.car() != name) continue;
    String kind = row[2], target = row[3];
    if (kind == "bundle" && target == platform) return row;
    if (kind == "source") source = row;
  }
  if (source) return source;
  $report.install.package_missing(name, platform, location);
  return NULL;
}

// host tools

static String _home_packages(String command) {
  String packages = Compiler.home_packages();
  if (!packages)
    $report.install.home_missing(command);
  return packages;
}

static String _platform(void) {
  struct utsname host;
  if (uname(&host)) _error("cannot identify the host platform");
  return %"$(String.new(host.sysname).lower())-$(String.new(host.machine))";
}

/* Runs one host tool, or exits with what it wrote to stderr. */
static void _run(List arguments, const char *what) {
  Job job = NULL;
  String errors = NULL;
  try job = arguments.job().options(stderr: <capture>).start();
  catch %((!or not-found io-fail) *detail): {
    long error = detail.assoc(<"errno">);
    errors = $report.install.start_failed(arguments.car(), error);
  }
  int status = job ? job.status() : 127;
  if (job) errors = job.errors_text;
  if (!status) return;
  // A tool's own message names the tool, as `curl: (6) ...` does.
  String detail = errors ? errors.strip(" \n") : NULL;
  if (!detail) detail = %"$(arguments.car()) exited with status $status";
  $report.install.tool_failed(what, detail);
}

static int _remote(String spec) =>
  spec.startswith("http://", "https://", "file://");

static String _fetch(String url, String directory, String name) {
  String target = %"$directory/$name";
  _run(%("curl" "-fsSL" "-o" $target $url), "download");
  return target;
}

static void _verify(Path p, String expected) {
  File input = auto File.open(p, "rb");
  String actual = input.sha256();
  if (actual != expected.lower())
    $report.install.digest_mismatch(p, expected, actual);
}

/* A tarball unpacks to exactly one top directory, the package. */
static String _unpack(String tarball, String work) {
  Path extracted = %"$work/extracted";
  extracted.make_dirs();
  _run(%("tar" "-xzf" $tarball "-C" $extracted), "extract");
  List top = _entries(extracted);
  if (!top || top.cdr() || !Path.is_dir(%"$extracted/$(top.car())"))
    $report.install.archive_shape(tarball);
  return %"$extracted/$(top.car())";
}

static List _entries(String directory) =>
  Path.list_dir(directory).filter(%!(String name) => !name.startswith("."));

static List _files_with(String directory, String suffix) {
  Array paths = [];
  foreach (String name, _entries(directory))
    if (name.endswith(suffix)) paths.push(%"$directory/$name");
  return paths.list_free();
}

// removing and listing

/** Removes the installed package named by the request's one operand.
    A directory without an install marker is left alone. Returns 0.
*/
int PackageOptions.remove_package(PackageOptions request) {
  String name = request.inputs.car();
  String target = %"$(_home_packages("remove"))/$name";
  if (!name.is_identifier())
    $report.install.remove_missing(name);
  // A removal with nothing to remove refuses without taking the lock, and
  // the same decision is made again under it, since another removal may
  // have taken the package while this one waited.
  _check_removable(target, name);
  _locked_packages("remove", request.quiet);
  defer _release_packages();
  _check_removable(target, name);
  try Path.remove_tree(target);
  catch %(io-fail *detail): _host_error(detail);
  if (!request.quiet) $report.install.removed(target);
  return 0;
}

/* Refuses a removal that has nothing to remove, naming which case it is. */
static void _check_removable(String target, String name) {
  if (!Path.exists(target))
    $report.install.remove_missing(name);
  if (!_installed_kind(target))
    $report.install.remove_unmanaged(target);
}

/** Lists installed packages as `name version kind` lines and returns 0. */
int PackageOptions.list_packages(PackageOptions request) {
  String packages = _home_packages("list");
  int listed = 0;
  foreach (String name, Path.is_dir(packages) ? _entries(packages) : NULL) {
    String package = %"$packages/$name", kind = _installed_kind(package);
    if (!kind) continue;
    String version = _installed_version(package, NULL);
    printf("%s %s %s\n", name, version ? version : "-", kind);
    listed++;
  }
  if (!listed) $report.install.none_installed(packages);
  return 0;
}

// project dependencies

/* Prepares the declared name/version pairs, preserving the lockfile's
   archive choices and leaving satisfied installations offline. */
int PackageOptions.ensure(PackageOptions request) {
  if (!request.inputs) {
    try Path.remove_file(request.lock);
    catch %(io-fail *detail): Diagnostics.host_error(detail);
    return 0;
  }
  Install i = {.request = request, .packages = _home_packages("install")};
  defer _release_packages();
  for (;;) {
    Resolution pins = {
      .locked = _read_lock(request.lock), .selected = {}, .rows = []};
    if (_require_pins(i, pins, request.inputs, NULL)) {
      List rows = pins.rows.list_free();
      if (List.equal(rows, pins.locked)) return 0;
      if (_packages_lock >= 0) {
        _write_lock(request.lock, rows);
        return 0;
      }
    }
    // A satisfied read-only home needs no lock. Reread under the home lock
    // before changing an installation or publishing different lock rows.
    _locked_packages("install", request.quiet);
  }
}

static int _require_pins(
  Install &i, Resolution &pins, List inputs, List parents) {
  for (List rest = inputs; rest; rest = rest.cdr().cdr())
    if (!_require_pin(i, pins, rest.car(), rest.cadr(), parents)) return 0;
  return 1;
}

static int _require_pin(
  Install &parent, Resolution &pins, String name, String version,
  List parents) {
  if (name in parents) _error(%"package dependency cycle reaches '$name'");
  if (name in pins.selected) {
    String selected = pins.selected[name];
    if (selected != version)
      _error(%"conflicting versions for $name: $selected and $version");
    return 1;
  }
  pins.selected[name] = version;
  Install i = {.request = parent.request, .spec = name,
    .packages = parent.packages};
  Path installed = %"$(i.packages)/$name";
  List row = _locked_row(pins.locked, name, version);
  String archive_sha = NULL;
  int present = _installed_version(installed, &archive_sha) == version;
  if (!row || !present) {
    if (_packages_lock < 0) return 0;
    if (!_staging) _work_directory(i.packages);
    i.work = %"$(_staging)/.pins/$(pins.selected.len())";
    Path.make_dirs(i.work);
  }
  if (!row) row = _index_row(i.request, name, i.work);
  String resolved = row[1];
  if (resolved != version)
    $report.install.version_pinned(name, resolved, version);
  if (present && i.request.lock && row[2] == "source" && archive_sha &&
      archive_sha.lower() != ((String) row[5]).lower())
    $report.install.source_conflict(name);
  pins.rows.push(row);
  if (present)
    return _require_pins(
      i, pins, ProjectBuild.package_pins(installed), cons(name, parents));
  _resolve(i, row);
  _install_package(i, pins, parents);
  return 1;
}

/* The lockfile's rows, or NULL when it is absent. */
static List _read_lock(String path) {
  String text = NULL;
  try text = Path.read_text(path);
  catch %(not-found *): return NULL;
  return install_rows(text);
}

/* The lockfile row that pins `entry` at its version, or NULL when the
   lockfile has none and the index has to resolve it. */
static List _locked_row(List rows, String name, String version) {
  List found = NULL;
  foreach (List row, rows)
    if (row.car() == name && row.cadr() == version) found = row;
  return found;
}

static void _write_lock(String path, List rows) {
  Buffer out = auto Buffer.new();
  out.write(
    $dedent(%"
    # x2c lockfile. Written by x2c build; keep it with the manifest.
    # name version kind platform url sha256
    "));
  foreach (List row, rows) {
    out.write(" ".join(row));
    out.write_char('\n');
  }
  String text = out;
  try Path.publish_files($(path, text));
  catch %(io-fail *detail): Diagnostics.host_error(detail);
}
