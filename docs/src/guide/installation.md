# Install a Native Compiler

Install a release with one command, or build and install from a source
checkout. Then create your first project, run it, and build it with debug
information.

## Supported platforms

| System | Architectures | Install |
| --- | --- | --- |
| macOS 15 or later | arm64, x86_64 | release or source |
| Linux with glibc 2.38 or later | x86_64, aarch64 | release or source |
| Windows through WSL2 | as for Linux | release or source |

Ubuntu 24.04 and Debian 13 meet the Linux requirement. For either
installation method, you need a C compiler named `cc` (Clang 15 or later, or
GCC). On macOS, `xcode-select --install` provides one. Native executables
and archives are specific to the platform and architecture on which you
build them.

## Install a release

On Apple silicon, check `uname -m` before installing. Under Rosetta it
prints `x86_64`, so the installer selects the Intel archive. Linking fails
if `cc` targets `arm64`. For a native installation, start an `arm64` shell
with `arch -arm64 /bin/zsh` and install there. If you already installed
the Intel release, choose a fresh `--prefix` and put its `bin` directory
first on `PATH`.

The release installer needs `curl`, `tar`, `shasum` or `sha256sum`, and
`cc`:

```sh
curl -fsSL https://x2c-lang.dev/install.sh | sh
export PATH="$HOME/.local/x2c/bin:$PATH"
x2c --version
```

To keep `x2c` on your `PATH`, add the `export` line to your shell startup
file. To install elsewhere, set `X2C_PREFIX` or pass `--prefix <dir>` to the
installer.

By default the installer reads the current version from
`https://x2c-lang.dev/x2c-version.txt`. To select a particular release, use
`--version <n>`. Pass options to the script with `sh -s --`. Downloads for
earlier releases remain available for all the macOS and Linux architectures
listed above.

After an official installation, check for and install compiler updates with:

```sh
x2c update --check
x2c update
```

The copy of `x2c` you run determines which installation gets updated. The
updater uses that installation's recorded release source and prefix, even if
you set `X2C_HOME` to another directory.

Checking for updates leaves your files alone. An ordinary update never
downgrades the compiler and skips the download if the versions match. To
reinstall a release or select an older one, use `x2c update --version <n>`.
See [compiler updates](../reference/cli.md#compiler-updates) for
compatibility and recovery instructions.

You can also rerun the installer. If an older installation has no record of
its origin, run the installer once with `--replace-origin` before using `x2c
update`. Use that option for a source installation only if you want to
switch to releases. To keep using your own source, run `make install` in
your checkout.

To uninstall, remove the prefix directory and the `export` line from your
shell startup file. Removing the prefix also removes the packages installed
in it:

```sh
rm -rf "$HOME/.local/x2c"
```

## Build from source

A source build needs a GCC- or Clang-compatible C compiler, `ar`, GNU Make,
Git, and Bash. It does not need an existing x2c compiler, because the
checkout contains generated C for the bootstrap:

```sh
git clone https://github.com/gwf/x2c.git
cd x2c
git checkout main
make build-safe
make commands
./x2c --version
```

`make build-safe` builds the compiler as `./x2c`. `make commands` builds the
external commands it runs, such as `x2c new`, `x2c test`, `x2c lint`,
`x2c lsp`, and `x2c repl`.
The checkout is then a complete x2c home. Use `./x2c` there; run
`make build-install` before putting its `bin/` on `PATH`. The
[developer workflow](#developer-workflow) explains using it in place.

To install into a prefix instead:

```sh
make install
export PATH="$HOME/.local/x2c/bin:$PATH"
```

`make install` defaults to `$HOME/.local/x2c`. Run it again from the checkout
to update that installation from your current source, including local edits.
It does not fetch Git changes. `PREFIX=/another/path` selects a different
destination. The installation records its source directory; `x2c update`
shows the corresponding Make command instead of replacing it with a release.

The installer builds the compiler and its commands. It puts the commands in
`libexec/x2c/` and installs the matching runtime, headers, compiler prelude,
and Lisp files. The installation also includes unit interfaces written by
the installed compiler, runnable examples, an empty package directory, and
the license. See [Building the compiler](../internals/building.md) for
details.

## Next steps

With `x2c` on your `PATH`, create a project, run it, and run its test:

```sh
x2c new hello && cd hello && x2c run && x2c test
```

Start `x2c repl` to try expressions interactively. Run `x2c help` for
the command list or `x2c help run` for options to run a program.

## Write a first program

In the new `hello` project, edit `src/main.x` to change the greeting.
The [project generator](../reference/cli.md#start-a-project) also writes
`x2c.toml`, `.gitignore`, and a starter test in `tests/main_test.x`.
For an older project without tests, add the first example from
[Testing Your Project](testing.md) as `tests/main_test.x`.

```x2c
/*  main.x -- greet the name given on the command line */

#include <stdio.h>

int main(int argc, char **argv) {
  String name = argc > 1 ? argv[1] : "world";
  puts(%"Hello, $name!");
  return 0;
}
```

`x2c run` builds the project and runs it. `-q` omits the build report, and
`--` starts the program's arguments:

```sh
x2c run -q
x2c run -q -- Ada
```

```text
Hello, world!
Hello, Ada!
```

You can also build a single source file directly. For source debugging, add
native debug information and disable optimization:

```sh
x2c build -g -O0 src/main.x -o hello
lldb ./hello
```

Source mapping is on by default. On macOS, keep the generated `hello.dSYM`
directory with the executable if you move it. The build normally removes
intermediate objects. Use `--build-dir` to keep and reuse them, or
`--save-temps` alone to keep them in `.x2c-build`.

Use `-g` for native debug information. The `--debug` flag turns on compiler
logging. See [Source mapping](../reference/cli.md#source-mapping) for the
location rules and [packages](packages.md) for instructions on using a C
library.

## Set up an editor

For VS Code, install the
[x2c extension](https://marketplace.visualstudio.com/items?itemName=x2c-lang.x2c-syntax).
It highlights x2c source and starts the language server, which reports
compiler diagnostics and supplies definitions, hover, completion, and rename.
Any other editor with a Language Server Protocol client can start `x2c lsp`;
[Editors](../reference/cli.md#editors) gives the configuration.

## The x2c home

An installed prefix and a source checkout share one layout, the x2c home:

```text
<home>/bin/x2c           the compiler (in a checkout, the bootstrap
                         compiler until `make build-install`)
<home>/bin/x2c-app-package  application packaging command
<home>/include/x2c/      runtime sources and generated headers
<home>/lib/              the runtime archive and unit interfaces
<home>/etc/              compiler prelude and runtime Lisp assets
<home>/etc/app-support.js  browser application support
<home>/etc/web/           x2c web scripts (installed prefix)
<home>/libexec/x2c/      external commands (installed prefix)
<home>/packages/         installed packages, one directory each
<home>/examples/         runnable examples (installed prefix)
<home>/src/              language component sources (installed prefix);
                         all compiler sources (checkout)
<home>/licenses/         license files (installed prefix)
```

If you set `X2C_HOME`, the compiler uses that directory. Otherwise it
searches upward from its executable for the nearest directory containing
both `include/` and `etc/compiler-prelude.x`. If that search fails, it
repeats the search from the current directory.

Run `x2c env home` to see which directory the compiler selected. Run `x2c
env` to see the layout, package roots, and host tools as well. An `import`
searches the explicit `--package-dir` and manifest directories before
`<home>/packages`. You need no extra build flags for a package in that last
directory.

## Compile C against the x2c runtime

A C program can call x2c code through the generated header. Point `-I` at the
include root and write the runtime header as `<x2c/x2c.h>`, so every system
header still resolves to the C library:

```c
#include <string.h>        /* the C library */
#include <x2c/x2c.h>       /* the x2c runtime */
```

```sh
cc app.c -I "$HOME/.local/x2c/include" \
  "$HOME/.local/x2c/lib/libx2c.a" -pthread -lm -o app
```

To compile C generated by `x2c translate` by hand, see
[external builds](../reference/cli.md#dependencies-and-external-builds). To
build a package from a source archive, see [packages](packages.md).

## Package an application

Run the installed `x2c-app-package` in the directory containing the app's
`app-release.json`. The same name, identifier, and version can be used
in native code, the browser, the macOS bundle, and the Linux launcher.

```sh
x2c-app-package identity builds/app-identity.h
x2c-app-package identity-js builds/web/app-identity.js
x2c-app-package mac-bundle builds/editor builds/licenses builds/Editor.app
x2c-app-package web-zip builds/web builds/licenses builds/dist/editor-web.zip
```

The tool also builds Debian packages and stages a tagged web build and
native downloads in a GitHub Pages checkout for review. See the
[manifest and command reference](https://github.com/gwf/x2c/blob/dev/tools/app-package/README.md).
Native apps can offer user-initiated updates from the same Pages site with
the [app_update package](https://github.com/gwf/x2c/blob/dev/packages/app_update/README.md).
A web host can copy `etc/app-support.js` from the installed prefix and call
`showAppFailure(element, appIdentity, message, error)` when its module
fails to load or aborts. The user can copy the report or select it manually.

### Build a terminal program

`x2c web build [--embed-file FILE@/PATH] SOURCE... PUBLIC`
compiles one or more x2c units into a single WebAssembly program. Each
unit needs a distinct basename. Use a fresh output directory for each
build. Edit the generated app name and icon before packaging.

Install Python 3, npm and Emscripten with `emcc` and `emar` on PATH.
The build uses npm to retrieve the pinned terminal libraries in a
temporary directory. It can use cached packages. The browser needs
Memory64, WebAssembly exceptions, JavaScript Promise Integration (JSPI)
and module workers. Test on the intended browser before distributing
a Home Screen app.

Use ordinary standard input and output. Flush prompts before reading.
For full-screen programs, the virtual terminal supports ANSI sequences,
raw input, timed polling and window size queries. Native libraries and
operating system services need WebAssembly equivalents.

The web builder uses the native build command to identify imported packages
from the translated units. It links termbox2 when a unit imports it.
To use the termbox2 package, run `x2c install termbox2` in an installed
toolchain. In a checkout, run `make -C packages/termbox2 prepare`.
For example, supply a log file at the path the program opens.

```sh
x2c web build --embed-file incidents.log@/examples/incidents.log incident-filter.x public
```

Repeat `--embed-file` for additional files. Anyone who downloads the app
can read those files. Each run starts with a fresh virtual filesystem.

### Install a web app on an iPhone

You can distribute a finished web app from a static HTTPS server. Build the
app on your development machine. The iPhone runs the packaged files and
does not need the compiler. The installed [`x2c web` command](../reference/cli.md#x2c-web)
uses Node 26 on the development machine. Run `x2c help web` for usage.

#### Package the public files

Put the app in `public/`. Include `index.html`, a local PNG icon,
`app.webmanifest`, license notices and every asset needed offline.
Use relative URLs. Keep private files and keys outside this directory.
The packager supplies `worker.js`.

For example, if the icon is a 512 by 512 PNG named `icon.png`, use this
manifest.

```json
{
  "name": "My notes",
  "icons": [{"src": "icon.png", "sizes": "512x512", "type": "image/png"}]
}
```

Put `<!-- home-screen -->` once in the head of `index.html` in place of
the manifest and icon links. To show setup progress independently of
the app, include this element in the body.

```html
<output id="offline" data-transient hidden></output>
```

To offer installation guidance, place this optional button in your page.
The packager shows it in a browser tab and hides it in a Home Screen
window or embedded frame. Browsers with an installation prompt can open
it directly. Otherwise the button shows the iPhone steps.

```html
<button type="button" data-x2c-install hidden>Install</button>
```

In your project, package the files into a new directory.

```sh
x2c web pack public release
```

The packager sets the start URL and scope to the package directory.
It adds the installer and records the digest of each asset for the
service worker. You can serve `release/` unchanged at a stable HTTPS URL
ending in a slash. Serve JavaScript and WebAssembly with their correct
media types and allow the inline installer to run.

#### Try the app over Wi-Fi

On a trusted network, use the development machine's private IPv4 address.
The iPhone must be able to reach it. On the phone, `localhost` refers to
the phone itself. Plain HTTP at the machine's LAN address cannot provide
the secure context required for offline installation.

The local host needs [mkcert](https://github.com/FiloSottile/mkcert) on
the development machine and an existing certificate authority that the
phone already trusts for TLS. Otherwise, use a static HTTPS site the phone
trusts. The host does not install certificates or change trust settings.

For a quick test, run `x2c web preview public`. This packages and hosts
a snapshot in memory. You can skip the separate pack step. Restart
the preview to pick up edits.

To test the exact files you packaged in `release/`, run this instead.

```sh
x2c web host release
```

The host selects the private IPv4 address if there is only one. It uses
mkcert to issue a temporary site certificate for that address. If several
addresses are available, supply the Wi-Fi address explicitly, for example
`x2c web host release 192.168.1.23`.
See the [certificate and host instructions](https://github.com/gwf/x2c/blob/dev/tools/app-package/README.md#host-a-package-for-an-iphone-on-the-lan).

Anyone who can reach this port can read the packaged files. Leave the
machine awake and the command running during setup.

1. Scan the terminal QR code with the iPhone Camera or open the printed
   URL in Safari, for example
   `https://192.168.1.23:8443/`. Stop if Safari displays a certificate warning.
2. Tap Share directly or through Page Menu. Choose Add to Home Screen.
3. Enable Open as Web App if offered, then tap Add.
4. Launch from the icon while online. Wait for **Ready offline** if you
   included the status element.
5. Close the app. Stop the host with Control-C and reopen from the icon
   to check the cached files.

#### Update the installation

Keep the same scheme, address, port and app path. A different port or
address creates a different origin. A local installation does not move
to a public site or transfer its saved data there. Use a separate port
for each app with this host. Provide the address followed by the port,
for example `192.168.1.23 8444`.

Package the replacement into a new directory. Restart the host with that
directory at the original URL. Open the installed app online to let the
browser discover the update. A missing or incorrect asset prevents
installation of the replacement. After the update is ready, close all
windows using the old version and reopen the app.

Offline access depends on retained browser storage. The app still needs
to save its own data. Network services still require a connection.

### Serve an ordinary guide alongside an app

Use `--pair GUIDE` with either server. The first argument `--pair` is
reserved. To serve a single directory literally named `--pair`, pass
`./--pair` as its path.

For example, prepare
`counter/index.html` as the guide and `counter/demo/` as the finished
public app. The guide embeds `demo/` and links to the manifest and icons
in `../counter-offline/`. Use a guide directory name starting with a letter
or digit and containing only ASCII letters, digits, underscores and hyphens.

```sh
x2c web preview --pair counter 127.0.0.1 8444
```

Preview packages the demo in memory. To try a saved release instead, stop
preview, pack into a new sibling directory and restart on the same origin.

```sh
x2c web pack counter/demo counter-offline
x2c web host --pair counter 127.0.0.1 8444
```

The printed URL and QR code open the origin root, which redirects to
`/counter/`. The host serves the guide at `/counter/` and matching
demo files under `/counter/demo/`. Only the package at `/counter-offline/` supplies
a worker. The guide and demo must not register workers. An uncached guide
cannot launch the app offline. Keep the installed start URL and scope at
the offline directory. Use a fresh port if a previous worker controls
the root. Keep that port and both paths stable for subsequent updates.

Use only trusted public inputs. Preview includes all non-hidden demo files.
Host checks package digests and limits demo files to matching package names,
excluding the worker. It does not check whether the guide or demo contents
match the release. Restart after changes. Keep keys outside these trees.
The two paths share browser storage and anyone who can reach the server
can read its responses. This server has no authentication.

Loopback works only on the developer machine. For a phone test replace
`127.0.0.1` with a reachable private address on a trusted LAN. The phone
must already trust the HTTPS certificate. Stop on warnings. Verify the
installed icon, start URL, standalone launch, offline restart and update
on the device. Local storage does not move to another origin.

## Packaging and relocation

The `PREFIX` given to `make install` must be absolute and dedicated to x2c.
Move or rename the complete prefix to relocate it. Keep `bin`, `include`,
`lib`, `libexec`, `etc`, `src`, `packages`, and `licenses` together. Paths
may contain spaces. Quote the compiler path when invoking it:

```sh
"/path with spaces/x2c/bin/x2c" build src/main.x -o hello
```

Before you upgrade, make sure no one is compiling against the installation.
Keep `.x2c-install-manifest` and `.x2c-install-origin` in the prefix. The
first records which files the installer owns. The second records where the
installation came from.

A source upgrade prepares the complete installation, then replaces files one
at a time. It removes obsolete files listed in the old inventory and leaves
unrelated files alone, even if a new file would have the same name.

A release upgrade replaces the whole compiler tree and moves the packages
into the new tree. If the installer finds unrelated files outside
`packages/`, it refuses the upgrade.

For a packaging staging directory, use `DESTDIR` with the intended prefix:

```sh
make install PREFIX=/opt/x2c DESTDIR="$PWD/staging"
```

This writes `staging/opt/x2c`. Move that complete directory to its destination;
the staging path is not embedded in the compiler's runtime configuration.
`make dist PREFIX=/opt/x2c` stages the same installation under `dist/` and
writes `dist/x2c-<version>-<platform>.tar.gz` with a `.sha256` beside it.

`make uninstall PREFIX="$HOME/.local/x2c"` removes every file the inventory
owns and any directory that becomes empty. Packages installed under
`<prefix>/packages` are not owned by the compiler inventory: an upgrade keeps
them, and an uninstall leaves the prefix in place when they remain.
Installing these support directories directly into a shared tree such as
`/usr` is not supported.

An installed prefix records `cc` and `ar` in `lib/x2c/toolchain`;
[C compiler and linker
options](../reference/cli.md#c-compiler-and-linker-options) gives the full
tool selection order.

## Windows

Use WSL2. Inside an Ubuntu 24.04 or newer distribution the Linux release
installs with the same command. The installer needs `curl` and a `cc`
(clang 15 or newer, or gcc); `make` is needed only for a source checkout or
package builds:

```sh
sudo apt-get install -y clang make curl
curl -fsSL https://x2c-lang.dev/install.sh | sh
```

Keep the prefix and your projects on the Linux filesystem, under your WSL
home, because builds under `/mnt/c` are slower. Use clang
15 or newer, or `gcc`: Ubuntu 22.04 ships clang 14, which rejects two static
initializers in the runtime.

Native Windows is not supported.

## Developer workflow

Use `main` for released source, a release tag for a particular version, or
`dev` for current development.

After `make build-safe` and `make commands`, the checkout is a complete x2c
home with its own `packages/` directory. Run `./x2c` to use the compiler and
commands you just built.

Initially `bin/x2c` is the bootstrap compiler. Before putting `bin/` on your
`PATH`, run `make build-install`. This links `bin/x2c` to a copy of the
current compiler and copies the shipped commands into `libexec/x2c/`. A
compiler in the checkout's `bin/` links against `builds/0/libx2c.a`, the
runtime built with the headers in `include/x2c`.

Use `PATH` to select the checkout for a shell session or `X2C_HOME` to
select it for one command.

```sh
export PATH="$HOME/src/x2c/bin:$PATH"
X2C_HOME="$HOME/src/x2c" x2c env
```

Choose whether your personal prefix follows releases or your local source.
Use `x2c update` for a release installation, or `make install` in the checkout
for a source installation. `make build-install` only selects the checkout's
branch-named compiler; it does not update your personal prefix. Compiler
development itself runs through `make` inside the checkout and does not depend
on which compiler `PATH` selects.
