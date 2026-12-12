"""What every scoreboard row shares: arguments, results, and measures."""
import argparse
import json
import mmap
import resource
import signal
import sys

# The bytes of the file that holds a row's latest note.
NOTE_SIZE = 512
_note = None


def arguments():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--wheel")
    parser.add_argument("--root")
    parser.add_argument("--scale", type=float, default=1.0)
    parser.add_argument("--jobs", type=int, default=4)
    options = parser.parse_args()
    global _note
    _note = shared(options.out + ".last", NOTE_SIZE)
    return options


def shared(path, size):
    """A zeroed file of `size` bytes, mapped so that every write reaches
    the file even when the process then dies."""
    with open(path, "wb") as out:
        out.write(bytes(size))
    with open(path, "r+b") as file:
        return mmap.mmap(file.fileno(), size)


def note(text):
    """Records the case the row is on. The scoreboard reports it when the
    row's process ends without a result."""
    if _note is not None:
        data = text.encode("utf-8", "replace")[:NOTE_SIZE - 1]
        _note[:len(data) + 1] = data + b"\0"


def read_note(path):
    """The latest note in the file at `path`, or None."""
    try:
        with open(path, "rb") as source:
            data = source.read(NOTE_SIZE).split(b"\0")[0]
    except OSError:
        return None
    return data.decode("utf-8", "replace") or None


def exit_reason(status):
    """How a child process ended, from its return code."""
    if status >= 0:
        return f"exit status {status}"
    try:
        return f"signal {signal.Signals(-status).name}"
    except ValueError:
        return f"signal {-status}"


def tail(path, lines=8, width=200):
    """The last lines of a log file, safe to print."""
    try:
        with open(path, "rb") as source:
            source.seek(0, 2)
            source.seek(max(0, source.tell() - 16384))
            text = source.read().decode("utf-8", "replace")
    except OSError:
        return []
    return [ascii(line[:width])[1:-1]
            for line in text.splitlines()[-lines:] if line.strip()]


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
