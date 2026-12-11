/*  help.x -- command help and option rendering

    Copyright (c) 2026 Gary William Flake.
*/

/* A command's help lists its option groups in this order. */
static typedef struct CliGroup { Symbol group, const char *title; } CliGroup;

static CliGroup cli_groups[] = {
  { <global>,     "Global options:" },
  { <target>,     "Target options:" },
  { <output>,     "Output options:" },
  { <source>,     "Translation options:" },
  { <package>,    "Package options:" },
  { <c-compiler>, "C compiler options:" },
  { <linker>,     "Linker options:" },
  { <inspection>, "Inspection options:" },
  { <general>,    "General options:" },
  { 0 }
};

/* A command's help page: its usage, its options, the rows for `@<file>` and,
   when the command reads it, `--`, then any closing notes. */
static typedef struct HelpPage {
  Symbol command, const char *usage, *response, *end, *notes;
} HelpPage;

static HelpPage help_pages[] = {
  { <translate>,
    $dedent(%"
      Usage:
        x2c translate [options] <input.x>...

      Translate each x2c input into a matching C source and header."),
    "Read additional arguments from a response file", "End option parsing",
    $dedent(%"
      The output directory defaults to the current directory. Use --out-dir
      to select another directory; missing directories are created.
      Shell wildcards are allowed because the shell expands them; x2c does not
      interpret wildcard characters in input operands.
      Inputs translate in parallel, one job per online processor. Under Make
      the default is one job; -j 1 translates serially.") },
  { <build>,
    $dedent(%"
      Usage:
        x2c build [options] <input>...
        x2c build [options] [--target <name>]

      Translate x2c sources, compile C sources, and link one target.
      With explicit inputs, the default target is an executable. Without
      inputs, x2c reads the nearest x2c.toml and builds its default
      target."),
    "Read additional arguments from a response file", "End option parsing",
    $dedent(%"
    Inputs
      Pass .x, .c, .o, or .a files. Expand wildcards in the shell.
      Directories and unexpanded wildcards are rejected. x2c links
      the runtime and required platform libraries automatically.

    Direct builds
      Executables default to a.out. Libraries default to
      lib<first-input-stem>.a or <first-input-stem>.so. Compile-only
      builds write <stem>.o in the current directory, or keep multiple
      objects in a named build directory.

    Project builds
      Products go in <project>/.x2c-build/. A single target is selected
      automatically. For several targets, use --target or
      project.default-target. Profiles apply only when selected.

    Intermediates and jobs
      Direct builds use temporary files. --save-temps keeps and reuses them
      in .x2c-build. To choose the directory, use --save-temps=<dir> or
      --build-dir <dir>. The last named directory wins.
      Jobs default to one under Make and one per online processor otherwise.

    Debugging
      --debug logs compiler activity. Use -g -O0 to debug the original x2c
      sources. Use --no-source-map for locations in the generated C.") },
  { <run>,
    $dedent(%"
      Usage:
        x2c run [build-options] <input>... [-- <argument>...]
        x2c run [build-options] [--target <name>] [-- <argument>...]

      Build one executable and run it. Arguments after -- are passed
      unchanged to the executable."),
    "Read additional arguments from a response file",
    "End build options and begin program arguments",
    $dedent(%"
      The selected target must be executable. After a successful build,
      x2c returns the program's exit status.
      Explicit inputs use runs/ in the script cache, with argv[0] set to
      the first input's absolute path. Unchanged runs skip the build.
      --rebuild builds again; --clean removes the entry without running it.
      -o, --build-dir, --save-temps, and --compile-commands bypass that cache.
      --save-temps retains and reuses intermediates in .x2c-build.
      --save-temps=<dir> and --build-dir <dir> select the retained directory;
      the last named directory wins. Manifest products default to
      <project>/.x2c-build/<target-product>.
      --debug logs compiler activity; use -g -O0 for source debugging.
      --no-source-map uses generated C locations.
      See 'x2c help build' for other build defaults.") },
  { <new>,
    $dedent(%"
      Usage:
        x2c new [options] <dir>

      Create x2c.toml, src/main.x, tests/main_test.x, and .gitignore in
      <dir>. The directory may be missing or empty."),
    "Read additional arguments from a response file", NULL,
    $dedent(%"
      The target is named after the last component of <dir>, which may
      contain letters, digits, '_', and '-'. Inside <dir>, run 'x2c run'
      to start the program and 'x2c test' to run its test.") },
  { <script>,
    $dedent(%"
      Usage:
        x2c script [options] <file> [<argument>...]

      Run an x2c source file as a script. The first run builds an executable
      in the per-user cache; later runs start it directly until the script, a
      file it includes or imports, the compiler, the runtime, or an option
      changes."),
    "Read additional arguments from a response file", NULL,
    $dedent(%"
      Every word after <file> is passed unchanged to the script, including
      words that begin with - or @. A script whose first line is the shebang
      '#!/usr/bin/env -S x2c script' runs directly. The cache is X2C_CACHE_DIR,
      XDG_CACHE_HOME/x2c, or ~/.cache/x2c. Builds remove the entries of
      scripts that no longer exist.") },
  { <env>,
    $dedent(%"
      Usage:
        x2c env [options] [name]

      Print the home, executable, command directory, identity, include
      directory, runtime archive, prelude interface and the runtime units
      it lacks interfaces for, package roots, host tools, and script cache
      this compiler resolved, one 'name = value' line each, or only one
      value."),
    "Read additional arguments from a response file", NULL,
    $dedent(%"
      The home is X2C_HOME when set; otherwise the nearest directory above
      the executable, then above the current directory, holding include/
      and etc/compiler-prelude.x. Package roots join with ':'.") },
  { <install>,
    $dedent(%"
      Usage:
        x2c install [options] <package>

      Install one package under <home>/packages. The package is a local
      directory, a local .tar.gz, a URL with --sha256, or a name resolved
      through the package index. A bundle installs as built; a
      source package is built by this compiler."),
    "Read additional arguments from a response file", NULL,
    $dedent(%"
      A bundle records the x2c version that built it and is refused for
      another version unless --force. A source package with dependency.json
      builds its pinned native dependencies through the shared cache.") },
  { <remove>,
    $dedent(%"
      Usage:
        x2c remove [options] <name>

      Remove one installed package from <home>/packages."),
    "Read additional arguments from a response file" },
  { <list>,
    $dedent(%"
      Usage:
        x2c list [options]

      List installed packages as 'name version kind' lines."),
    "Read additional arguments from a response file" },
  { 0 }
};

// help

/* Prints top-level help for command 0, or one command's help, and exits. */
module void _help_exit(Symbol command, int status) {
  if (!command) _print_top_help();
  else if (command == <help>) _print_help_usage();
  else _print_page(*_help_page(command));
  exit(status);
}

static void _print_help_usage(void) {
  puts(
    $dedent(%"
    Usage:
      x2c help [command]

    With no command, list commands and global options. Use 'x2c help help'
    for this usage, or 'x2c help <command>' for a command's options."));
}

static void _print_top_help(void) {
  puts(
    $dedent(%"
      Usage:
        x2c <command> [options]

      x2c translates x2c source to C and can optionally compile and link the
      result with the host C toolchain.

      Quick Start:
        x2c new hello && cd hello
        x2c run
        x2c test                  # Try x2c repl for an interactive session"));

  Array commands = auto [];
  for (CliCommand *command = cli_commands; command.name; command++)
    commands.push($(command.name.str(), String.new(command.description)));
  _add_external_commands(commands);
  _print_command_group(commands, "Build & Run");
  _print_command_group(commands, "Develop & Inspect");
  _print_command_group(commands, "Packages & Updates");
  _print_options(0);
  puts("\nInput syntax:\n");
  _print_help_row(
    "@<file>", "Read additional arguments from a response file", 2);
  _print_help_row("--", "End option parsing", 2);
  puts("");
  puts(
    $dedent(%"
      Run 'x2c help <command>' or 'x2c <command> --help' for command help."));
}

/* Installed external commands list themselves in `commands.txt`, one
   `name|maturity|summary` line each. */
static void _add_external_commands(Array commands) {
  String libexec = Compiler.home_libexec();
  File manifest = libexec ? fopen(%"$libexec/commands.txt", "r") : NULL;
  if (!manifest) return;
  defer manifest.close();
  foreach (String line in manifest) {
    List fields = line.rstrip("\r\n").split("|", 2);
    String name = fields.car();
    if (fields.len() == 3 && name && !CliRequest.is_builtin(name))
      commands.push($(name, fields.caddr()));
  }
}

static void _print_command_group(Array commands, String title) {
  printf("\n%s:\n", title);
  foreach (String (name, summary) in commands)
    if (_command_group(name) == title)
      printf("  %-12s%s\n", name, summary);
}

static String _command_group(String name) {
  if (%("translate" "build" "run" "new" "script").contains(name))
    return "Build & Run";
  if (%("install" "remove" "list" "package" "update").contains(name))
    return "Packages & Updates";
  return "Develop & Inspect";
}

/* Reports whether `name` is an external command this compiler should
   have: one in a checkout's command manifest, or one an installed home
   lists in `commands.txt`. */
module int _external_listed(String name) {
  String libexec = Compiler.home_libexec(), manifest = NULL;
  if (Compiler.stage_dir())
    manifest = %"$(x2c_get_root())/commands/manifest.txt";
  else if (libexec) manifest = %"$libexec/commands.txt";
  if (!manifest || !Path.is_file(manifest)) return 0;
  foreach (String line in Path.read_text(manifest).split_lines())
    if (line.startswith(%"$name|")) return 1;
  return 0;
}

static HelpPage *_help_page(Symbol command) {
  for (HelpPage *page = help_pages; page.command; page++)
    if (page.command == command) return page;
  $fail.cli_help_unknown(command);
}

static void _print_page(HelpPage &page) {
  puts(page.usage);
  _print_options(page.command);
  _print_help_row("@<file>", page.response, 2);
  if (page.end) _print_help_row("--", page.end, 2);
  if (!page.notes) return;
  puts("");
  puts(page.notes);
}

/* Top-level help lists its few options under one title; a command's help
   groups its options under titles in a fixed order. */
static void _print_options(Symbol command) {
  if (!command) command = <top>;
  if (command == <top>) {
    puts("\nGlobal options:");
    for (CliOption *option = cli_options; option.spelling; option++)
      if (_listed(*option, command)) _print_option(*option);
    return;
  }
  for (CliGroup *group = cli_groups; group.group; group++)
    _print_group(command, *group);
}

/* A group's title prints only above options the command lists. */
static void _print_group(Symbol command, CliGroup &group) {
  CliOption *option = cli_options;
  while (option.spelling && !_in_group(*option, command, group.group))
    option++;
  if (!option.spelling) return;
  printf("\n%s\n", group.title);
  for (; option.spelling; option++)
    if (_in_group(*option, command, group.group)) _print_option(*option);
}

static int _in_group(CliOption &option, Symbol command, Symbol group) =>
  _listed(option, command) && option.group == group;

static int _listed(CliOption &option, Symbol command) =>
  !option.hidden && (command in option.commands);

static void _print_option(const CliOption &option) {
  String spelled;
  if (option.label) spelled = option.label;
  else if (option.alias) spelled = %"$(option.spelling), $(option.alias)";
  else spelled = option.spelling;
  String label = option.value ? %"$spelled $(option.value)" : spelled;
  _print_help_row(label, option.description, label.startswith("--") ? 6 : 2);
}

/* A long label puts its description on the next line, and a description
   wraps at spaces to stay within 79 columns. */
static void _print_help_row(
  const char *label, const char *description, int indent) {
  const int column = 30, int room = 79 - column;
  int width = indent + (int) strlen(label);
  printf("%*s%s", indent, "", label);
  if (width >= column) {
    puts("");
    width = 0;
  }
  String rest = String.new(description);
  while (rest.len() > room) {
    int cut = rest[:room + 1].rfind(" ");
    if (cut < 0) cut = room;
    printf("%*s%s\n", column - width, "", rest[:cut]);
    rest = rest[cut + (rest[cut] == ' '):];
    width = 0;
  }
  printf("%*s%s\n", column - width, "", rest);
}
