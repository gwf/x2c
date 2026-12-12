"""Speed: elapsed time, best of 5, of the same work in x2c through the
bridge and in idiomatic Python.

Each line names one workload, the best of five timings on each side, and
their ratio. A ratio below 1 is a loss for x2c and is printed as one. The
call overhead line is the prototype's measurement: a loop of add(i, 1)
less the same loop with an empty body, against the prototype's 342 ns.
"""
import array
import base64
import collections
import hashlib
import json
import os
import subprocess
import time

import _common
import bench

PROTOTYPE_NS = 342


def best(function, repeats=5):
    """The least elapsed seconds of `repeats` runs, and the last result."""
    least, out = None, None
    for _ in range(repeats):
        start = time.perf_counter()
        out = function()
        spent = time.perf_counter() - start
        least = spent if least is None else min(least, spent)
    return least, out


def loop(call, count):
    def run():
        for i in range(count):
            call(i, 1)
    return run


def empty(count):
    def run():
        for i in range(count):
            pass
    return run


def py_add(a, b):
    return a + b


def py_collatz_best(limit):
    best_start, best_steps = 1, 0
    for start in range(1, limit):
        n, steps = start, 0
        while n != 1:
            n = 3 * n + 1 if n % 2 else n // 2
            steps += 1
        if steps > best_steps:
            best_start, best_steps = start, steps
    return best_start


def py_prime_count(limit):
    sieve = bytearray([1]) * limit
    sieve[0:2] = b"\x00\x00"
    for n in range(2, int(limit ** 0.5) + 1):
        if sieve[n]:
            sieve[n * n::n] = bytes(len(range(n * n, limit, n)))
    return sum(sieve)


def py_harmonics(count):
    out, total = array.array("d"), 0.0
    for n in range(1, count + 1):
        total += 1.0 / n
        out.append(total)
    return out


def workloads(scale):
    words = int(200_000 * scale)
    text = " ".join(f"w{i % 5000}" for i in range(words))
    count = int(1_000_000 * scale)
    doubles = array.array("d", (i * 0.5 for i in range(count)))
    floats = list(doubles)
    records = [{"id": i, "name": f"item {i}", "n": i % 97,
                "tags": ["a", "b"], "ratio": i / 7}
               for i in range(int(20_000 * scale))]
    document = json.dumps(records)
    megabyte = ("0123456789abcdef" * 65536)[:int(1_048_576 * scale)]
    blob = megabyte.encode()
    integers = list(range(int(100_000 * scale)))
    table = {f"key{i}": i for i in range(int(10_000 * scale))}
    collatz = int(300_000 * scale)
    primes = int(2_000_000 * scale)
    calls = int(100_000 * scale)

    def same_floats(a, b):
        return abs(a - b) <= 1e-9 * max(1.0, abs(b))

    yield ("Collatz: longest chain below %s" % f"{collatz:,}",
           lambda: bench.collatz_best(collatz),
           lambda: py_collatz_best(collatz), None)
    yield ("primes below %s (x2c loop; Python slice sieve)" % f"{primes:,}",
           lambda: bench.prime_count(primes),
           lambda: py_prime_count(primes), None)
    yield ("count %s words (MapSubInt; Counter)" % f"{words:,}",
           lambda: bench.word_counts(text),
           lambda: collections.Counter(text.split(" ")),
           lambda a, b: a == dict(b))
    yield ("unique words, no dict returned",
           lambda: bench.unique_words(text),
           lambda: len(set(text.split(" "))), None)
    yield ("sum of squares, %s doubles (ArrayDbl; list)" % f"{count:,}",
           lambda: bench.sum_squares(doubles),
           lambda: sum(x * x for x in floats), same_floats)
    yield ("dot product, %s doubles" % f"{count:,}",
           lambda: bench.dot(doubles, doubles),
           lambda: sum(map(float.__mul__, floats, floats)), same_floats)
    yield ("build %s doubles (shared storage; array)" % f"{count:,}",
           lambda: bench.harmonics(count), lambda: py_harmonics(count),
           lambda a, b: len(a) == len(b) and same_floats(a[-1], b[-1]))
    yield ("JSON: sum a field of %s records" % f"{len(records):,}",
           lambda: bench.json_total(document),
           lambda: sum(record["n"] for record in json.loads(document)), None)
    yield ("JSON: parse to Python values, %s bytes" % f"{len(document):,}",
           lambda: bench.json_parse(document),
           lambda: json.loads(document),
           lambda a, b: len(a) == len(b) and a[-1]["name"] == b[-1]["name"])
    yield ("JSON: write %s records" % f"{len(records):,}",
           lambda: bench.json_write(records),
           lambda: json.dumps(records, separators=(",", ":")),
           lambda a, b: len(a) > 0 and len(b) > 0)
    yield ("SHA-256 of %s bytes" % f"{len(blob):,}",
           lambda: bench.sha256(megabyte),
           lambda: hashlib.sha256(blob).hexdigest(), None)
    yield ("base64 of %s bytes" % f"{len(blob):,}",
           lambda: bench.base64_encode(blob),
           lambda: base64.b64encode(blob).decode(), None)
    yield ("x2c calls a Python function %s times" % f"{calls:,}",
           lambda: bench.call_many(lambda i: i + 1, calls),
           lambda: sum(map(lambda i: i + 1, range(calls))), None)
    # What a value costs to cross and come back; Python's side copies it.
    yield ("cross: str of %s bytes, in only" % f"{len(megabyte):,}",
           lambda: bench.byte_length(megabyte),
           lambda: len(megabyte.encode()), None)
    yield ("cross: str of %s bytes, in and out" % f"{len(megabyte):,}",
           lambda: bench.echo_string(megabyte),
           lambda: megabyte.encode().decode(), None)
    yield ("cross: list of %s ints, in and out" % f"{len(integers):,}",
           lambda: bench.echo_array(integers), lambda: list(integers), None)
    yield ("cross: dict of %s entries, in and out" % f"{len(table):,}",
           lambda: bench.echo_map(table), lambda: dict(table), None)
    yield ("cross: %s doubles, in and out" % f"{count:,}",
           lambda: bench.echo_doubles(doubles),
           lambda: array.array("d", doubles),
           lambda a, b: len(a) == len(b) and a[-1] == b[-1])


def machine():
    """What else the machine is doing; timings taken under load are slow."""
    listed = subprocess.run(["ps", "-Ao", "pid=,pcpu=,comm="],
                            capture_output=True, text=True).stdout
    busy = []
    for line in listed.splitlines():
        pid, share, name = (line.split(None, 2) + ["", ""])[:3]
        if pid.isdigit() and int(pid) != os.getpid():
            try:
                busy.append((float(share), os.path.basename(name.strip())))
            except ValueError:
                pass
    top = ", ".join(f"{name} {share:.0f}%"
                    for share, name in sorted(busy, reverse=True)[:5]
                    if share >= 10)
    return (f"1-minute load average {os.getloadavg()[0]:.1f} on "
            f"{os.cpu_count()} CPUs; other processes above 10% of a CPU: "
            f"{top or 'none'}")


def main():
    options = _common.arguments()
    lines, table, wrong = [f"machine at start: {machine()}"], [], []
    calls = int(1_000_000 * options.scale)
    _common.note("call overhead")
    idle = best(empty(calls))[0]
    ours = (best(loop(bench.add, calls))[0] - idle) / calls * 1e9
    theirs = (best(loop(py_add, calls))[0] - idle) / calls * 1e9
    lines.append(f"call overhead, add(i, 1): x2c {ours:.0f} ns, Python "
                 f"function {theirs:.0f} ns, prototype {PROTOTYPE_NS} ns")
    lines.append(f"{'workload':52} {'x2c ms':>9} {'Python ms':>10}  result")
    for name, x2c_side, python_side, agree in workloads(options.scale):
        _common.note(f"workload: {name}")
        mine, got = best(x2c_side)
        other, expected = best(python_side)
        if not (agree(got, expected) if agree else got == expected):
            wrong.append(name)
        ratio = other / mine if mine else float("inf")
        verdict = (f"x2c {ratio:.1f}x faster" if ratio >= 1
                   else f"x2c {1 / ratio:.1f}x slower")
        lines.append(f"{name:52} {mine * 1e3:9.2f} {other * 1e3:10.2f}  "
                     f"{verdict}")
        table.append({"workload": name, "x2c_ms": mine * 1e3,
                      "python_ms": other * 1e3})
    lines += [f"WRONG RESULT {name}" for name in wrong]
    lines.append(f"machine at end: {machine()}")
    losses = sum(1 for row in table if row["x2c_ms"] > row["python_ms"])
    green = ours < PROTOTYPE_NS and not wrong
    _common.finish(
        options.out, green,
        f"call overhead {ours:.0f} ns (prototype {PROTOTYPE_NS} ns); "
        f"{len(table)} workloads, x2c slower on {losses}", lines,
        {"call_ns": ours, "python_call_ns": theirs, "table": table,
         "wrong": wrong})


if __name__ == "__main__":
    main()
