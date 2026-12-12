"""What every scoreboard row shares: arguments, results, and measures."""
import argparse
import json
import resource
import sys


def arguments():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--wheel")
    parser.add_argument("--root")
    parser.add_argument("--scale", type=float, default=1.0)
    return parser.parse_args()


def finish(out, green, summary, lines=(), data=None):
    """Writes a row's result; the scoreboard stores it for this platform."""
    with open(out, "w") as target:
        json.dump({"status": "green" if green else "red", "summary": summary,
                   "details": {"lines": list(lines), "data": data or {}}},
                  target)


def peak_bytes():
    """The most memory this process has held, in bytes."""
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return peak if sys.platform == "darwin" else peak * 1024
