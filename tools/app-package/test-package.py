"""Focused tests for artifact layout and tagged site staging."""
import io
import json
import tarfile
import hashlib
from pathlib import Path
import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile
import zlib


TOOL = Path(__file__).resolve().with_name("app-package")


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def write_icon(path):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    row = bytes([0]) + bytes([128, 32, 96, 255]) * 64
    path.write_bytes(b"\x89PNG\r\n\x1a\n" +
                     chunk(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 6, 0, 0, 0)) +
                     chunk(b"IDAT", zlib.compress(row * 64)) + chunk(b"IEND", b""))


class PackageTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "app"
        self.manifest = {
            "slug": "sample", "id": "org.example.sample", "name": "Sample",
            "version": "2.1", "build": "4", "homepage": "https://example.org/apps/sample/",
            "description": "Sample application\nA longer description.",
            "downloads": ["sample-native.zip"], "web_exclude": ["serve.py", "private.html"],
            "icon": "app.png", "linux": {
                "section": "editors", "categories": ["Office", "TextEditor"],
                "dependencies": ["libc6"], "maintainer": "Maintainer <app@example.org>",
                "comment": "Edit documents", "mime_types": ["text/plain"],
            },
        }
        self.save_manifest()
        write_icon(self.app / "app.png")
        write(self.app / "licenses/example/LICENSE", "sample license")
        self.env = os.environ.copy()

    def save_manifest(self):
        write(self.app / "app-release.json", json.dumps(self.manifest))

    def invoke(self, *args, ok=True):
        proc = subprocess.run(args, env=self.env, cwd=self.app,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if ok:
            self.assertEqual(proc.returncode, 0, proc.stderr)
        else:
            self.assertNotEqual(proc.returncode, 0)
        return proc.stdout.decode()

    def test_identity(self):
        self.manifest["name"] = 'A "title" \\ caf\u00e9'
        self.save_manifest()
        self.invoke(TOOL, "--version", "2.2", "identity", "out/app.h")
        output = self.app / "out/app.h"
        header = output.read_text()
        timestamp = output.stat().st_mtime_ns
        self.invoke(TOOL, "--version", "2.2", "identity", "out/app.h")
        self.assertEqual(output.stat().st_mtime_ns, timestamp)
        self.invoke(TOOL, "identity-js", "out/app.js")
        module = (self.app / "out/app.js").read_text()
        data = json.loads(module.removeprefix("export const appIdentity = ").rstrip(";\n"))
        self.assertEqual(data["name"], self.manifest["name"])
        self.assertIn('#define APP_NAME "A \\042title\\042 \\134 caf\\303\\251"', header)
        self.assertIn('#define APP_VERSION "2.2"', header)
        self.assertIn('#define APP_BUILD "4"', header)
        self.invoke(TOOL, "info-plist", "out/Info.plist")
        plist = plistlib.loads((self.app / "out/Info.plist").read_bytes())
        self.assertEqual(plist["CFBundleVersion"], "4")
        self.assertEqual(plist["CFBundleIconFile"], "sample.icns")
        self.assertEqual(plist["CFBundleDisplayName"], self.manifest["name"])

    def test_symbols(self):
        write(self.app / "module.wasm", "exact module")
        write(self.app / "example.dSYM/DWARF/example", "private symbols")
        self.invoke(TOOL, "symbols", "private/example.zip", "example.dSYM", "module.wasm")
        with ZipFile(self.app / "private/example.zip") as archive:
            self.assertEqual(archive.read("module.wasm"), b"exact module")
            self.assertEqual(archive.read("example.dSYM/DWARF/example"), b"private symbols")
            self.assertEqual(json.loads(archive.read("identity.json"))["build"], "4")

    def test_x2cui_about_identity(self):
        self.manifest["author"] = "Example Author"
        self.save_manifest()
        sdk = self.root / "sdk"
        compiler = sdk / "bin/x2c"
        write(compiler, "#!/bin/sh\necho 'x2c 2.1'\n")
        compiler.chmod(0o755)
        record = sdk / "packages/x2cui/BUNDLE.json"
        bundle = {"x2c_version": "x2c 1.0", "dependency_version": "1.4.0-dev.c0ffee"}
        write(record, json.dumps(bundle))
        self.invoke(TOOL, "identity", "--x2cui", compiler, record, "out/app.h", ok=False)
        bundle["source_revision"] = "abcdef0123456789" * 2 + "abcdef01"
        write(record, json.dumps(bundle))
        self.invoke(TOOL, "identity", "--x2cui", compiler, record, "out/app.h")
        header = (self.app / "out/app.h").read_text()
        self.assertIn('#define APP_AUTHOR "Example Author"', header)
        self.assertIn('#define APP_BUILT_WITH "x2c 2.1, x2cui abcdef012345, CUI 1.4.0-dev.c0ffee"', header)

    def test_update_identity_from_checkout_and_archive(self):
        self.manifest["commit"] = "$Format:%H$"
        self.check_revision("app-release.json")

    def check_revision(self, marker):
        self.manifest["support"] = "https://example.org/issues"
        self.save_manifest()
        write(self.app / ".gitattributes", marker + " export-subst\n")
        self.invoke("git", "init", "-q")
        self.invoke("git", "add", ".")
        self.invoke("git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                    "-c", "commit.gpgsign=false", "commit", "-qm", "release")
        commit = self.invoke("git", "rev-parse", "HEAD").strip()
        self.invoke(TOOL, "identity", "checkout.h")
        header = (self.app / "checkout.h").read_text()
        self.assertIn(f'#define APP_COMMIT "{commit}"', header)
        self.assertIn('#define APP_SUPPORT "https://example.org/issues"', header)
        self.invoke(TOOL, "identity-js", "app.js")
        identity = json.loads((self.app / "app.js").read_text().split(" = ", 1)[1].rstrip(";\n"))
        self.assertEqual((identity["commit"], identity["support"]), (commit, self.manifest["support"]))
        self.assertIn('#define APP_SLUG "sample"', header)
        self.invoke(TOOL, "info-plist", "sample.plist")
        self.assertEqual(plistlib.loads((self.app / "sample.plist").read_bytes())["X2CReleaseCommit"], commit)
        self.invoke("git", "archive", "-o", "source.tar", "HEAD")
        source = self.root / "export"
        source.mkdir()
        with tarfile.open(self.app / "source.tar") as tree:
            for name in {"app-release.json", marker}:
                (source / name).write_bytes(tree.extractfile(name).read())
        subprocess.run([TOOL, "identity", "export.h"], cwd=source, check=True)
        self.assertEqual(header, (source / "export.h").read_text())

    def test_archive_marker(self):
        del self.manifest["slug"], self.manifest["build"]
        self.manifest["id"] = "org.example.Sample"
        write(self.app / ".git-archive-id", "$Format:%H$\n")
        self.check_revision(".git-archive-id")
        self.assertIn('#define APP_BUILD "2.1"', (self.app / "checkout.h").read_text())
        self.manifest["slug"] = "other"
        self.save_manifest()
        self.invoke(TOOL, "identity", "override.h")
        self.assertIn('#define APP_SLUG "other"', (self.app / "override.h").read_text())
        write(self.app / ".git-archive-id", "bad revision")
        self.invoke(TOOL, "identity", "invalid.h", ok=False)

    def test_identity_rejects_non_string_values(self):
        for key in ("id", "name", "version", "build", "homepage"):
            with self.subTest(key=key):
                original = self.manifest[key]
                self.manifest[key] = 7
                self.save_manifest()
                proc = subprocess.run([TOOL, "identity", "out/app.h"], cwd=self.app,
                                      env=self.env, capture_output=True, text=True)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIn("must", proc.stderr)
                self.assertNotIn("Traceback", proc.stderr)
                self.manifest[key] = original

    @unittest.skipUnless(sys.platform == "darwin", "requires macOS bundle tools")
    def test_mac_archive(self):
        write(self.app / "main.c", "int main(void) { return 0; }\n")
        self.invoke("cc", "main.c", "-o", "sample")
        (self.app / "sample").chmod(0o644)
        self.invoke(TOOL, "mac-bundle", self.app / "sample", "licenses", "out/Sample.app")
        self.assertEqual((self.app / "out/Sample.app/Contents/MacOS/sample").stat().st_mode & 0o777, 0o755)
        with self.subTest("replace existing bundle"):
            self.invoke(TOOL, "mac-bundle", self.app / "sample", "licenses", "out/Sample.app")
        self.invoke(TOOL, "mac-zip", "out/Sample.app", "out/mac.zip")
        with ZipFile(self.app / "out/mac.zip") as archive:
            for name in ("MacOS/sample", "Resources/licenses/example/LICENSE", "Resources/sample.icns"):
                self.assertIn("Sample.app/Contents/" + name, archive.namelist())
            self.assertFalse(any(name.startswith("Sample.app/") and Path(name).name.startswith("._")
                                 for name in archive.namelist()))
        self.invoke("ditto", "-x", "-k", "out/mac.zip", "unpacked")
        self.invoke("codesign", "--verify", "--strict", "unpacked/Sample.app")

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("dpkg-deb"), "requires Debian tools")
    def test_deb(self):
        self.manifest["description"] = "Sample application  \n  A longer description.  \n  \n"
        self.save_manifest()
        (self.app / "licenses/example/LICENSE").chmod(0o600)
        previous = os.umask(0o077)
        try:
            self.invoke(TOOL, "deb", "/bin/true", "licenses", "out/sample.deb")
        finally:
            os.umask(previous)
        payload = subprocess.check_output(
            ["dpkg-deb", "--fsys-tarfile", self.app / "out/sample.deb"])
        with tarfile.open(fileobj=io.BytesIO(payload)) as archive:
            for member in archive:
                mode = 0o755 if member.isdir() or member.name == "./usr/bin/sample" else 0o644
                self.assertEqual(member.mode, mode, member.name)
        self.assertEqual(self.invoke("dpkg-deb", "-f", "out/sample.deb", "Version").strip(), "2.1")
        description = self.invoke("dpkg-deb", "-f", "out/sample.deb", "Description")
        self.assertIn("A longer description.", description)
        self.assertNotIn("  A longer description.", description)
        self.invoke("dpkg-deb", "-x", "out/sample.deb", "extracted")
        base = self.app / "extracted/usr/share"
        entry = (base / "applications/org.example.sample.desktop").read_text()
        self.assertIn("Exec=sample %f\n", entry)
        self.assertTrue((base / "icons/hicolor/64x64/apps/org.example.sample.png").is_file())
        self.assertTrue((base / "doc/sample/licenses/example/LICENSE").is_file())

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("dpkg-deb"), "requires Debian tools")
    def test_native_app_deb(self):
        self.manifest.update(summary="Sample application", description="A longer description.")
        self.manifest["linux"]["dependencies"] = ["curl", "libextra"]
        self.save_manifest()
        self.invoke(TOOL, "deb", "--native-app", "/bin/true", "licenses", "out/sample.deb")
        deps = self.invoke("dpkg-deb", "-f", "out/sample.deb", "Depends").strip()
        self.assertEqual(deps, "curl, pkexec, libc6 (>= 2.39), libglib2.0-0t64, "
                         "libgtk-3-0t64, libx11-6, libgl1, zenity, xdg-utils, libextra")
        self.assertEqual(self.invoke("dpkg-deb", "-f", "out/sample.deb", "Description").strip(),
                         "Sample application\n A longer description.")
        for key, invalid in (("summary", "bad\n"), ("description", None), ("dependencies", "curl")):
            fields = self.manifest["linux"] if key == "dependencies" else self.manifest
            original, fields[key] = fields[key], invalid
            self.save_manifest()
            self.invoke(TOOL, "deb", "--native-app", "/bin/true", "licenses", "out/bad.deb", ok=False)
            fields[key] = original

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("dpkg-deb"), "requires Debian tools")
    def test_deb_rejects_short_slug(self):
        self.manifest["slug"] = "a"
        self.save_manifest()
        self.invoke(TOOL, "deb", "/bin/true", "licenses", "out/a.deb", ok=False)
        self.assertFalse((self.app / "out/a.deb").exists())

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("dpkg-deb"), "requires Debian tools")
    def test_headless_deb(self):
        self.manifest["linux"] = {"section": "utils", "maintainer": "Maintainer <app@example.org>"}
        self.save_manifest()
        self.invoke(TOOL, "deb", "/bin/true", "licenses", "out/cli.deb")
        self.invoke("dpkg-deb", "-x", "out/cli.deb", "cli")
        root = self.app / "cli/usr"
        self.invoke(root / "bin/sample")
        self.assertFalse(self.invoke("dpkg-deb", "-f", "out/cli.deb", "Depends").strip())
        self.assertTrue((root / "share/doc/sample/licenses/example/LICENSE").is_file())
        self.assertFalse((root / "share/applications").exists())
        self.assertFalse((root / "share/icons").exists())

    def test_web_archive_avoids_duplicate_launcher_and_notices(self):
        sdk = self.root / "sdk"
        for name in ("LICENSE", "AUTHORS", "system/lib/compiler-rt/LICENSE.TXT",
                     "system/lib/libc/musl/COPYRIGHT", "system/lib/llvm-libc/LICENSE.TXT"):
            write(sdk / name, "SDK notice")
        em_config = self.root / "bin/em-config"
        write(em_config, '#!/bin/sh\nprintf "%s\\n" "$TEST_SDK"\n')
        em_config.chmod(0o755)
        self.env.update(TEST_SDK=str(sdk), PATH=str(em_config.parent) + os.pathsep + self.env["PATH"])
        write(self.app / "web/index.html", "page")
        write(self.app / "web/serve.py", "stale launcher")
        write(self.app / "web/licenses/local.txt", "stale notice")
        write(self.app / "tools/serve.py", "current launcher")
        self.invoke(TOOL, "web-zip", "web", "licenses", "out/web.zip")
        with ZipFile(self.app / "out/web.zip") as archive:
            names = archive.namelist()
            self.assertEqual(len(names), len(set(names)))
            self.assertEqual(archive.read("sample-web/serve.py"), b"current launcher")
            self.assertNotIn("sample-web/licenses/local.txt", names)
            self.assertIn("sample-web/licenses/example/LICENSE", names)
        (self.app / "tools/serve.py").unlink()
        self.invoke(TOOL, "web-zip", "web", "licenses", "out/web-only.zip")
        with ZipFile(self.app / "out/web-only.zip") as archive:
            self.assertEqual(archive.read("sample-web/serve.py"), b"stale launcher")

    @unittest.skipUnless(shutil.which("rsync"), "requires rsync")
    def test_tagged_site(self):
        self.manifest["web_exclude"] = ["private.html"]
        self.save_manifest()
        fake_sdk = self.root / "sdk"
        for name in ("LICENSE", "AUTHORS", "system/lib/compiler-rt/LICENSE.TXT",
                     "system/lib/libc/musl/COPYRIGHT", "system/lib/llvm-libc/LICENSE.TXT"):
            write(fake_sdk / name, "fixture SDK notice")
        em_config = self.root / "bin/em-config"
        write(em_config, '#!/bin/sh\nprintf "%s\\n" "$TEST_SDK"\n')
        em_config.chmod(0o755)
        self.env.update(TEST_SDK=str(fake_sdk), APP_PACKAGE=str(TOOL),
                        PATH=str(em_config.parent) + os.pathsep + self.env["PATH"])
        for name in ("index.html", "private.html", "sub/asset", "extra.html"):
            write(self.app / "web" / name, name)
        write(self.app / "tools/serve.py", "# local launcher")
        write(self.app / "Makefile", "web-dist:\n\t@echo \"$(VERSION)\" > web/version.txt\n"
              "\t\"$(APP_PACKAGE)\" symbols builds/private/sample-web-symbols.zip web/version.txt\n"
              "\t\"$(APP_PACKAGE)\" web-zip web licenses "
              "builds/dist/sample-web.zip index.html private.html sub/asset version.txt\n")
        self.invoke("git", "init", "-q")
        self.invoke("git", "add", ".")
        self.invoke("git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                    "-c", "commit.gpgsign=false", "commit", "-qm", "sample")
        self.invoke("git", "tag", "v2.1")
        self.invoke("make", "web-dist")
        with ZipFile(self.app / "builds/dist/sample-web.zip") as archive:
            self.assertIn("sample-web/serve.py", archive.namelist())
            self.assertIn("sample-web/private.html", archive.namelist())
            self.assertNotIn("sample-web/extra.html", archive.namelist())
        self.manifest.update(version="different", slug="unrelated", downloads=[])
        self.save_manifest()
        site = self.root / "site"
        target = site / "apps/sample"
        write(site / "CNAME", "example.org")
        write(self.root / "downloads/sample-native.zip", "native artifact")
        write(target / "previous", "stale")
        write(site / "apps/other/index.html", "untouched")
        self.env.update(VERSION="wrong-env-version", MAKEFLAGS=" -- VERSION=wrong-makeflag")
        self.invoke(TOOL, "stage", "v2.1", site, "--downloads", self.root / "downloads")
        self.assertEqual((target / "sub/asset").read_text(), "sub/asset")
        self.assertEqual(sorted(p.name for p in target.iterdir()),
                         ["app-icon.png", "app.webmanifest", "index.html", "notices.txt",
                          "release.json", "sub", "version.txt"])
        manifest = json.loads((target / "app.webmanifest").read_text())
        self.assertEqual(manifest["name"], "Sample")
        self.assertEqual(manifest["icons"][0]["sizes"], "64x64")
        self.assertEqual((target / "app-icon.png").read_bytes(), (self.app / "app.png").read_bytes())
        self.assertIn("sample license", (target / "notices.txt").read_text())
        self.assertIn("fixture SDK notice", (target / "notices.txt").read_text())
        record = json.loads((target / "release.json").read_text())
        self.assertEqual(record["sha256"], {"sample-native.zip": hashlib.sha256(b"native artifact").hexdigest()})
        self.assertEqual(record["version"], "2.1")
        self.assertEqual((target / "version.txt").read_text().strip(), "2.1")
        self.assertEqual(record["commit"], self.invoke("git", "rev-parse", "HEAD").strip())
        self.assertEqual(record["downloads"], ["https://example.org/downloads/sample/sample-native.zip"])
        retained = self.app / "builds/private" / record["commit"] / "sample-web-symbols.zip"
        with ZipFile(retained) as archive:
            self.assertEqual(archive.read("version.txt").strip(), b"2.1")
        self.assertEqual((site / "downloads/sample/sample-native.zip").read_text(), "native artifact")
        self.assertEqual((site / "apps/other/index.html").read_text(), "untouched")

        # Restage over different bytes with the same length and timestamp.
        write(target / "index.html", "stale.html")
        rsync = self.root / "bin/rsync"
        self.env["TEST_RSYNC"] = shutil.which("rsync")
        write(rsync, '#!/bin/sh\nset -e\n'
              'for arg do source=$target; target=$arg; done\n'
              'touch -t 202401010000 "${source}index.html" "${target}index.html"\n'
              'exec "$TEST_RSYNC" "$@"\n')
        rsync.chmod(0o755)
        self.invoke(TOOL, "stage", "v2.1", site)
        self.assertEqual((target / "index.html").read_text(), "index.html")

        del self.manifest["slug"], self.manifest["downloads"]
        self.save_manifest()
        self.invoke("git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                    "-c", "commit.gpgsign=false", "commit", "-qm", "defaults", "app-release.json")
        self.invoke("git", "tag", "defaults")
        native = site / "downloads/sample"
        write(native / "sample-macos-arm64.zip", "mac")
        self.invoke(TOOL, "stage", "defaults", site, ok=False)
        self.invoke(TOOL, "stage", "defaults", site, "--target", "macos-arm64")
        record = json.loads((target / "release.json").read_text())
        self.assertEqual(list(record["sha256"]), ["sample-macos-arm64.zip"])
        write(native / "sample-linux-amd64.deb", "linux")
        self.invoke(TOOL, "stage", "defaults", site)
        record = json.loads((target / "release.json").read_text())
        self.assertEqual(record["downloads"], ["https://example.org/downloads/sample/" + name
                         for name in ("sample-macos-arm64.zip", "sample-linux-amd64.deb")])
        self.assertFalse((target / "serve.py").exists())

        write(site / "CNAME", "other.example.org")
        self.invoke(TOOL, "stage", "v2.1", site, ok=False)
        write(site / "CNAME", "example.org")
        target.rename(site / "apps/preserved")
        target.symlink_to(site / "apps/other", target_is_directory=True)
        self.invoke(TOOL, "stage", "v2.1", site, ok=False)
        self.assertEqual((site / "apps/other/index.html").read_text(), "untouched")


if __name__ == "__main__":
    unittest.main()
