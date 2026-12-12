"""Check report selection, disclosure and rotation using an isolated macOS home."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import uuid

SOURCE = Path(__file__).resolve().parents[1] / "src"


def put(directory, name, day, *, bundle="org.example.test", version="2.1",
        path="/Applications/Test.app/Contents/MacOS/test"):
    meta = dict(app_name="test", app_version=version, build_version="7", bundleID=bundle,
                bug_type="309", slice_uuid=str(uuid.uuid4()), incident_id=str(uuid.uuid4()),
                timestamp=f"2026-11-{day:02} 12:00:00.00 -0800")
    secret = "/Users/test/secret-note.md"
    report = dict(procName="test", procPath=path, cpuType="ARM-64", osVersion={"build": "26A0"},
                  exception={"type": "EXC_CRASH", "signal": "SIGABRT", "message": secret},
                  faultingThread=0, threads=[{"name": secret, "frames": [
                      {"imageIndex": 0, "imageOffset": 407, "symbol": secret}]}],
                  usedImages=[{"path": secret, "uuid": meta["slice_uuid"]}])
    file = directory / name
    file.write_text(json.dumps(meta) + "\n" + json.dumps(report))
    return file, meta["slice_uuid"].upper()


def check(root):
    directory = root / "Library/Logs/DiagnosticReports"
    directory.mkdir(parents=True)
    main = root / "main.c"
    main.write_text("""
#include <stdio.h>
#include "crash-reader.h"
int main(int argc, char **argv) {
    struct crash_report report;
    if (!app_crash_read("org.example.test", "test", argc == 2 ? argv[1] : "",
                        &report)) return 1;
    puts(report.key);
    puts(report.date);
    puts(report.version);
    fputs(report.text, stdout);
    return 0;
}
""")
    binary = root / "probe"
    subprocess.run(["cc", "-fobjc-arc", "-framework", "Foundation", "-I", SOURCE,
                    SOURCE / "report-macos.m", main, "-o", binary], check=True)

    def read(*args):
        return subprocess.run([binary, *args], capture_output=True, text=True,
                              env=dict(os.environ, CFFIXED_USER_HOME=str(root)))

    assert read().returncode == 1
    for i, prefix in enumerate(("/private/tmp/*", "/tmp/run", "/var/tmp/build",
                                "/private/var/folders/aa/bb/T/test")):
        put(directory, f"test-temp-{i}.ips", 6, version="9.9",
            path=f"{prefix}/Test.app/Contents/MacOS/test")
    assert read().returncode == 1
    put(directory, "test-earlier.ips", 1, version="1.0")
    latest, image = put(directory, "test-latest.ips", 2)
    put(directory, "test-foreign.ips", 3, bundle="org.other.test")
    (directory / "test-incomplete.ips").write_text("{")
    result = read()
    key, date, version, report = result.stdout.split("\n", 3)
    assert (date, version) == ("2026-11-02", "2.1")
    assert result.returncode == 0 and image in report and "+0x197" in report
    assert "2.1 (build 7)" in report and "EXC_CRASH SIGABRT" in report
    assert "secret" not in report and "/" not in report
    assert read(key).returncode == 1
    latest.unlink()
    assert read(key).returncode == 1
    put(directory, "test-next.ips", 4, version="1.2",
        path="/Users/USER/*/Test.app/Contents/MacOS/test")
    next_report = read(key)
    assert next_report.returncode == 0
    assert next_report.stdout.splitlines()[1:3] == ["2026-11-04", "1.2"]


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
    print("macOS crash identity, privacy, stack offsets and dismissal passed")
