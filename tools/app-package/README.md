# Package an application

Run `x2c-app-package` in the application's root directory. It reads
`app-release.json`. Each operation consumes only the metadata it uses.
For example, a CLI can generate its identity header without Debian or web
release settings. The following example describes a GUI application.

```json
{
  "id": "org.example.editor",
  "slug": "editor",
  "name": "Editor",
  "version": "1.2.0",
  "build": "7",
  "author": "Example Author",
  "support": "https://example.org/apps/editor/support/",
  "homepage": "https://example.org/apps/editor/",
  "icon": "art/icon.png",
  "description": "Plain text editor\nEdit plain text documents.",
  "linux": {
    "section": "editors",
    "categories": ["Office", "TextEditor"],
    "dependencies": ["libc6", "libgl1"],
    "maintainer": "Application maintainer <maintainer@example.org>",
    "comment": "Edit plain text",
    "mime_types": ["text/plain"]
  },
  "web_exclude": ["serve.py"],
  "downloads": ["editor-macos-arm64.zip", "editor-linux-amd64.deb"]
}
```

Use a stable reverse-domain identifier. Packaging adds a lowercase slug
for artifact names. Identity generation alone needs only `id`, `name`,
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
x2c-app-package deb builds/editor builds/licenses builds/dist/editor-linux-amd64.deb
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
single-file argument. The first description line is the Debian summary.
Subsequent lines form its extended description.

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

4. From the x2c checkout, choose a new output directory.

   ```sh
   node tools/app-package/home-screen/package.mjs public release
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

### Host a package for an iPhone on the LAN

Run [host.mjs](home-screen/host.mjs) on the developer machine with Node 26.
It serves one finished package at the root of a dedicated HTTPS origin.
Anyone who can reach that address can read the public files. Use a trusted
private network and a package you control. Keep keys outside both the
input and release directories.

**Before starting**

1. Connect the developer machine and iPhone to the same trusted Wi-Fi.
   The phone must be able to reach the machine on the chosen port.
2. Find the machine's private LAN IPv4 address in its network settings.
   On a Mac with Wi-Fi on en0, use `ipconfig getifaddr en0`. Substitute
   that address for the example below. On the phone, localhost and
   127.0.0.1 refer to the phone. Plain HTTP at a LAN IP does not provide
   the [secure context](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Secure_Contexts)
   required for offline installation.
3. Obtain a valid TLS server certificate for that exact IP address.
   Its Subject Alternative Name must include the IP as an IP address.
   Use a PEM file with the site certificate first, followed by any
   required intermediates, and a matching unencrypted PEM private key.
   Keep the key private on the developer machine. Never supply a CA key.
4. The iPhone must already trust the issuing CA for TLS. Trust on the
   developer machine alone is insufficient. A manually installed profile
   alone does not establish TLS trust. See [Apple's certificate trust
   guidance](https://support.apple.com/en-us/102390). If trust is missing,
   stop and obtain an appropriate certificate from your administrator.

For example, if [mkcert](https://github.com/FiloSottile/mkcert) is already
configured with an existing CA trusted by the phone, you can issue a site
certificate on the developer machine. Use a new private directory outside
the app. Skip this step if you already have the certificate and key.

```sh
mkdir -m 700 "$HOME/x2c-test-tls" &&
  mkcert -cert-file "$HOME/x2c-test-tls/site.pem" -key-file "$HOME/x2c-test-tls/site-key.pem" 192.168.1.23
```

**Start the host**

From the x2c checkout, run this command with your package and credentials.

```sh
node tools/app-package/home-screen/host.mjs release 192.168.1.23 \
  "$HOME/x2c-test-tls/site.pem" "$HOME/x2c-test-tls/site-key.pem"
```

The optional last argument sets the port (default 8443). The host checks
the site certificate's IP and dates. It cannot check the phone's trust.
It reads a snapshot into memory and serves the generated worker and the
assets listed in it. Keep the machine awake and the command running.
Press Control-C to stop.

**Install and test**

1. On the iPhone, open the printed URL in Safari, for example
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
origin for another app. This host uses the root path for the start URL
and worker scope. Give each app its own stable port.

For an update, package into a new directory. Restart the host with that
directory at the original address and port. Open the installed app online
to allow update discovery. The previous version may run during that visit.
After installation, close all windows using the old version and reopen.
A stopped host cannot deliver updates.

The optional `node tools/app-package/test-host.mjs` check uses OpenSSL
with `req -addext` and a temporary loopback certificate. Only the test
client uses that certificate as a trust anchor.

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
in that directory. The app's
`web_exclude` list names basenames to omit. License files become one
`notices.txt`. The generated `release.json` records the identity, Git tag,
full commit ID, and absolute native download URLs. These URLs refer to
`/downloads/<slug>/<filename>` on the homepage host.

The supplied directory must contain every file listed in `downloads`. If
you omit `--downloads`, the tool checks for those files in the site's existing
`downloads/<slug>/` directory. Review the changes to both directories before
publishing the site. If the tagged build produces
`builds/private/<slug>-web-symbols.zip`, staging retains it under
`builds/private/<commit>/` in the calling app checkout. Staging runs locally
and performs no Git writes.

For a native app with a user-initiated updater, add `"commit": "$Format:%H$"` to
`app-release.json` and `app-release.json export-subst` to `.gitattributes`.
The identity header then supplies `APP_COMMIT` as well as `APP_SLUG`.
Build native downloads from the release tag or its `git archive` export.
The release record's `sha256` object maps each native filename to its SHA-256
digest. [app_update](../../packages/app_update/README.md) checks the installed
identity and downloads from the configured HTTPS publisher after the user
chooses to install.

Run `python3 tools/app-package/test-package.py -v` from an x2c checkout
for the focused packaging tests. macOS and Debian artifact checks run on
their respective hosts.
