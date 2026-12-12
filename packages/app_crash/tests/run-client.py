"""Exercise an installed-style caller without touching real preferences or reports."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as home:
    root = Path(home)
    env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home, XDG_CONFIG_HOME=str(root / "config"))
    def run(*args):
        subprocess.run([sys.argv[1], *args], check=True, env=env, timeout=15)
    run()  # The first launch has an empty cursor.
    if sys.platform == "darwin":
        from test_report_macos import put
        reports = root / "Library/Logs/DiagnosticReports"
        reports.mkdir(parents=True, exist_ok=True)
        put(reports, "test-tmp.ips", 3, path="/private/tmp/*/Test.app/Contents/MacOS/test")
        run()
        _, image = put(reports, "test-first.ips", 1, version="1.0")
        run(image, "Test 1.0 crashed on 2026-11-01.")
        run()  # Dismissal survives restart.
        _, image = put(reports, "test-next.ips", 2)
        run(image, "Test 2.1 crashed on 2026-11-02.")
        run()
