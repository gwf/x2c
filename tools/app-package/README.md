# Package an application

Run `x2c-app-package` in the application's root directory. It reads
`app-release.json`. Each operation consumes only the metadata it uses.
For example, a CLI can generate its identity header without Debian or web
release settings. The following example describes a GUI application.

```json
{
  "id": "org.example.editor",
  "name": "Editor",
  "version": "1.2.0",
  "build": "7",
  "author": "Example Author",
  "support": "https://example.org/apps/editor/support/",
  "homepage": "https://example.org/apps/editor/",
  "icon": "art/icon.png",
  "summary": "Plain text editor",
  "description": "Edit plain text documents.",
  "linux": {
    "section": "editors",
    "categories": ["Office", "TextEditor"],
    "maintainer": "Application maintainer <maintainer@example.org>",
    "comment": "Edit plain text",
    "mime_types": ["text/plain"]
  }
}
```

Use a stable reverse-domain identifier. The artifact slug defaults to the last
component of the ID in lowercase. Set `slug` to override it.
Identity generation alone needs only `id`, `name`,
`version`, and `homepage`.
Write the version and optional build number as strings. The build number
defaults to the version. The optional icon is a square PNG. Supply a
1024-pixel source for a full-resolution macOS icon. Linux installs the
PNG at its original resolution.
The web archive includes the artwork as `app-icon.png` and a relative
`app.webmanifest` for the app's subdirectory. Reference those files with
`<link rel="icon" href="./app-icon.png">` and
`<link rel="manifest" href="./app.webmanifest">` in the app's HTML.

## Build artifacts

```sh
x2c-app-package identity builds/app-identity.h
x2c-app-package identity-js builds/web/app-identity.js
x2c-app-package info-plist builds/Info.plist
x2c-app-package mac-bundle builds/editor builds/licenses builds/Editor.app
x2c-app-package mac-zip builds/Editor.app builds/dist/editor-macos-arm64.zip
x2c-app-package deb --native-app builds/editor builds/licenses builds/dist/editor-linux-amd64.deb
x2c-app-package web-zip builds/web builds/licenses builds/dist/editor-web.zip
```

The identity header defines `APP_ID`, `APP_NAME`, `APP_VERSION`, `APP_BUILD`,
and `APP_HOMEPAGE` as UTF-8 C string constants. The JavaScript module exports
the same five fields as `appIdentity` with lowercase keys. Both commands
preserve the timestamp of an identical output. Pass `--version VERSION`
before a build subcommand to override the manifest version.

For a native About window, set `author` in the manifest to produce `APP_AUTHOR`.
Pass the compiler and installed x2cui bundle record used for the build.

```sh
x2c-app-package identity --x2cui "$X2C_HOME/bin/x2c" \
  "$X2C_HOME/packages/x2cui/BUNDLE.json" builds/app-identity.h
```

The resulting `APP_BUILT_WITH` string
lists that compiler's version, the first 12 digits of the bundled x2cui source
revision, and the bundled CUI dependency version. The full x2cui revision
is in the SDK's `packages/x2cui/BUNDLE.json`.

The macOS bundle contains the executable, generated property list, notices,
and optional icon. The tool uses macOS system tools to convert the icon,
ad-hoc sign the bundle, verify the signature, and archive it with its parent
directory. For Debian packaging, run on the target architecture with GNU
`strip`, `dpkg`, and `dpkg-deb`. Set Linux desktop categories to install a graphical launcher. A CLI or server
can supply just the Debian section, maintainer and any runtime dependencies.
Its package installs the executable and notices. Supplying MIME types enables the launcher's
single-file argument. Set `summary` to a single line and put the
longer text in `description`. Without `summary`, the first line of
`description` supplies the Debian summary as before.

Use `deb --native-app` for the standard Ubuntu 24.04 x2cui desktop
application with app_native and its updater. Add extra requirements in
`linux.dependencies`. Without the flag, that list specifies all dependencies.

The application supplies a directory of its dependency notices to all three
packagers. For a web archive, the tool also collects the Emscripten notices
from the active SDK reported by `em-config EMSCRIPTEN_ROOT`. It includes the
app's optional local launcher at `tools/serve.py` under `<slug>-web/serve.py`.
The archive contains the web directory's files by default. To select exact
files, append paths relative to that directory to the `web-zip` command.
The app owns its page, assets and browser launch behavior.

## Keep private debugging symbols

Set the optional HTTPS `support` URL to enable Open Support Page. The build
makes it available as `APP_SUPPORT` and `appIdentity.support`. A web identity
with a source revision includes `appIdentity.commit`.

Run `symbols` on each platform that produced a release artifact. Supply the
unstripped native executable and its dSYM on macOS, the unstripped executable
on Ubuntu, or the Wasm modules and Emscripten function maps for a web build.

```sh
x2c-app-package symbols builds/private/editor-mac.zip builds/editor builds/editor.dSYM
```

Retain the archive with the release tag. Each archive includes the app ID,
version, build and configured source revision. Keep private archives outside
the public web directory and the manifest's download list.

## Prepare a Home Screen app from a public directory

Build the application on the developer's machine. The optional
[Home Screen packager](home-screen/package.mjs) takes the finished public files
of any browser application. It runs under Node 26 without npm dependencies.
The phone needs only a browser and the assets on a static HTTPS host.

1. Collect the public files, including notices and every asset needed
   offline. Use the declared icon and manifest from the web archive when
   available. Keep private files and symbols out of this directory.
2. Include an `index.html` and an `app.webmanifest` with a name and a local
   PNG icon. Use relative URLs. Put a single `<!-- home-screen -->` marker
   inside the document head in place of manifest and icon links. Reserve
   `worker.js` for the generated service worker.
3. For independent installation feedback, place the following element
   in the body. The inline installer can display it before the app starts.

   ```html
   <output id="offline" data-transient hidden></output>
   ```

   To add an optional installation button, choose its location in the
   page. The button stays hidden in embedded and standalone windows.

   ```html
   <button type="button" data-x2c-install hidden>Install</button>
   ```

4. In your project, choose a new output directory.

   ```sh
   x2c web pack public release
   ```

The packager copies regular files, skips hidden paths and rejects symbolic
links. Serve the result unchanged at a stable directory URL ending in a
slash. The installer needs permission to run inline JavaScript and the
worker must be served as JavaScript. The resolved start URL identifies the
installation. Its scope and cache are specific to that directory. Storage
such as `localStorage` and IndexedDB is still shared by origin. The app owns
its keys, persistence and recovery.

Open the URL in Safari and use Share > Add to Home Screen. Let the initial
installation finish online. To update, publish the whole replacement at
the same URL. The worker checks each asset against its digest before
installation succeeds. A missing or incorrect file leaves the previous
worker active. An installed update waits for windows using the old files
to close. Reopen after activation to use the new files. A saved offline
copy depends on retained browser storage.

For a local example, run `node site/tests/home-screen-browser.mjs` with
the site's Playwright dependencies installed. The test uses loopback and
disposable data.

### Offer installation from an ordinary page

The [counter example](paired/index.html) embeds a working app in a guide.
The guide links to a separate Home Screen package for the same app.
The example uses plain HTML and JavaScript. You can substitute a finished
web app with its own runtime. Installation from the guide still needs
verification on a physical iPhone.

From the repository root, use an installed x2c with Node 26 and Python 3.
Keep the server running while you try the two paths.

```sh
example=tools/app-package/paired
out=$(mktemp -d /tmp/counter.XXXXXXXX)
mkdir -p "$out/counter/demo"
cp "$example/index.html" "$out/counter/"
cp "$example/public/"* "$out/counter/demo/"
cp site/public/apple-touch-icon.png "$out/counter/demo/icon.png"
x2c web pack "$out/counter/demo" "$out/counter-offline"
python3 -m http.server 18444 --bind 127.0.0.1 --directory "$out"
```

1. Open `http://127.0.0.1:18444/counter/` on the developer machine.
   Tap Count, choose Full screen, then use Back or Return to guide.
   The same iframe expands below the return button. Browser controls
   remain available. For a direct visit to `/counter/#demo`, choose
   Return to guide. Back can leave the site. The guide and its unpackaged
   demo register no worker.
2. Open `http://127.0.0.1:18444/counter-offline/` online. The packaged
   counter starts separately. Tap Count and wait for Ready offline.
3. Stop the server. Restart the same browser profile and open the second
   URL again. Check the saved count. Only the packaged path has offline
   support. The two counters use separate keys in the same origin's storage.
   If storage fails, the counter reports that changes are temporary.

The guide links to the packaged manifest and icons. Relative to that
manifest, `./` resolves to `/counter-offline/` for the start URL, default
identity and scope. The worker controls that directory. If a device opens
the guide in standalone mode, the top-level guide replaces itself with the
app. If the device starts at an uncached guide while offline, the
redirect cannot run. Keep the app at a stable
scheme, host, port and path. Check for older workers covering either path
before adapting an existing site.

For an update, rebuild into a fresh directory. Serve the replacement at
the same URLs with correct cache validators. Reopen online to check for
updates. Close all clients of the old package before testing the new
version offline. Browser storage can be cleared or evicted.

If you have the local HTTPS prerequisites below, you can serve the pair
without a separate static server. Stop the Python server first. Run
`x2c web preview --pair "$out/counter" 127.0.0.1 8444` to package the demo
in memory, or `x2c web host --pair "$out/counter" 127.0.0.1 8444` to use
the saved sibling release. The root redirects to the guide. Use a fresh
port if an older worker controls the root. Keep the port stable for updates.

Loopback works only on the developer machine. For an iPhone test, use a
reachable private address instead of loopback. Serve the entire pair at one
HTTPS origin reachable from the phone with a certificate the phone trusts.
Open the guide in Safari, choose Share > Add to Home Screen and check the
name and artwork. Launch online and verify standalone display and the
actual start URL. Wait for Ready offline, close the app and relaunch
with all networking off. Check saved state and repeat after an online
update.

For an optional automated check, run `node site/tests/paired-home-screen.mjs`
from the repository root with `x2c` on PATH and the site's Playwright and
Chromium available. The test creates fresh packages, a browser profile and
a loopback server on an available port. It simulates standalone signals and
requests updates explicitly. It does not measure automatic update timing,
install an app or verify screen reader speech.

### Host a package for an iPhone on the LAN

Run `x2c web host` on the developer machine with Node 26.
By default it serves one package at the root of a dedicated HTTPS origin.
Anyone who can reach that address can read the public files. Use a trusted
private network and a package you control. Keep keys outside both the
input and release directories.

**Start the host**

Use a machine with [mkcert](https://github.com/FiloSottile/mkcert) already
configured. The iPhone must already trust the same certificate authority
(CA) for TLS. If it does not, use a static HTTPS site with a certificate
the phone trusts. Do not bypass a Safari certificate warning.

Connect both devices to the same trusted Wi-Fi. For a one-step preview,
run `x2c web preview public` in the application directory. This packages
a snapshot in memory. Restart to pick up changes. To serve an existing
release instead, run the following command.

```sh
x2c web host release
```

The host selects the machine's private LAN IPv4 address when there is
exactly one. It asks mkcert to issue a site certificate for that IP
using its existing CA. It loads the certificate and private key into
memory and removes the temporary files. It does not install certificates
or change trust settings. It cannot check the phone's trust. A manually
installed profile alone does not establish TLS trust. See
[Apple's certificate trust guidance](https://support.apple.com/en-us/102390).

If several addresses are available, specify the one reachable from the
iPhone. You can also choose a port instead of the default 8443.

```sh
x2c web host release 192.168.1.23 8444
```

For a test on the developer machine alone, use `127.0.0.1` as the address.
On the iPhone, localhost refers to the phone. Plain HTTP at a LAN IP
does not provide the [secure context](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Secure_Contexts)
required for offline installation.

The host reads a snapshot into memory and serves the generated worker
and the assets listed in it. Keep the machine awake and the command
running. Press Control-C to stop.

**Install and test**

1. Scan the QR code with the iPhone Camera or open the URL in Safari, for example
   `https://192.168.1.23:8443/`. Stop on any certificate warning.
2. Tap Share directly or through Page Menu. Tap Add to Home Screen.
   Turn on Open as Web App if offered and tap Add.
   See [Apple's Safari instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/ios).
3. Launch from the icon while online. Wait for Ready offline if the app
   includes the status element above. Loading the Safari tab alone does
   not confirm installation in the Home Screen app.
4. Close the app, stop the host and reopen from the icon to test cached
   files. Network services still require connectivity. Clearing or losing
   browser storage can remove cached files or saved data.

**Updates and identity**

Reserve the same scheme, address and port for this app. A different IP
or port creates a [different origin](https://developer.mozilla.org/en-US/docs/Web/Security/Same-origin_policy).
Changing the IP also requires a certificate covering the new IP. A local
installation does not follow a move to a public site. Do not reuse its
origin for another app. The default start URL and worker scope use the
root path. With `--pair counter`, both use `/counter-offline/`. Keep the
directory name stable and give each app its own port.

For an update, package into a new directory. Restart the host with that
directory at the original address and port. Open the installed app online
to allow update discovery. The previous version may run during that visit.
After installation, close all windows using the old version and reopen.
A stopped host cannot deliver updates.

After `make commands`, the optional `node tools/app-package/test-host.mjs`
check exercises all three commands. It uses mkcert
with a disposable CA. Only the loopback test client trusts that CA.

## Stage a tagged release for review

The app must provide a `make web-dist` target that produces
`builds/dist/<slug>-web.zip`. Supply the build toolchain in the same
environment used for a normal build. The site checkout must have a
`CNAME` matching the host in the app's HTTPS homepage.

```sh
x2c-app-package stage v1.2.0 /path/to/site --downloads /path/to/tested-native-packages
```

The tool extracts the tag into a temporary directory and runs the tagged
Makefile with the tagged version. It mirrors the public archive contents
into `apps/<slug>/`. This requires `rsync` on the host and removes stale files
in that directory. The local launcher `serve.py` stays in the ZIP and is
omitted from the public root. The app's `web_exclude` list names basenames to omit. License files become one
`notices.txt`. The generated `release.json` records the identity, Git tag,
full commit ID, and absolute native download URLs. These URLs refer to
`/downloads/<slug>/<filename>` on the homepage host.

By default, stage requires `<slug>-macos-arm64.zip` and
`<slug>-linux-amd64.deb`. Use a manifest `downloads` list for custom names
or an empty list for a web-only release. Explicit `--target macos-arm64`
and `--target linux-amd64` options select the standard filenames for just
those targets and take precedence over the list.

The supplied directory must contain every selected file. If
you omit `--downloads`, the tool checks for those files in the site's existing
`downloads/<slug>/` directory. Review the changes to both directories before
publishing the site. If the tagged build produces
`builds/private/<slug>-web-symbols.zip`, staging retains it under
`builds/private/<commit>/` in the calling app checkout. Staging runs locally
and performs no Git writes.

For native updates, track a file named `.git-archive-id` containing
`$Format:%H$` and add `.git-archive-id export-subst` to `.gitattributes`.
In a checkout the packager reads HEAD. Git records the exact revision
in the marker when exporting an archive. An explicit manifest `commit`
still takes precedence, including the original Git substitution form.
The identity header then supplies `APP_COMMIT` as well as `APP_SLUG`.
Build native downloads from the release tag or its `git archive` export.
The release record's `sha256` object maps each native filename to its SHA-256
digest. [app_update](../../packages/app_update/README.md) checks the installed
identity and downloads from the configured HTTPS publisher after the user
chooses to install.

Run `python3 tools/app-package/test-package.py -v` from an x2c checkout
for the focused packaging tests. macOS and Debian artifact checks run on
their respective hosts.
