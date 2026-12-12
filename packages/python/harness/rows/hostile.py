"""Hostile calls: wrong types, arity, and sizes, from threads and workers.

Every call must return or raise a Python exception. The calls run in
child processes, so a process that dies is seen and counted. A
SystemError or MemoryError counts as a failure: it means the bridge
broke its contract with the interpreter.
"""
import array
import collections
import concurrent.futures
import json
import mmap
import multiprocessing
import os
import random
import struct
import subprocess
import sys
import threading
import time

BROKEN = ("SystemError", "MemoryError")


def targets():
    import echo
    return [getattr(echo, name) for name in echo.__all__
            if callable(getattr(echo, name))]


class Stubborn:
    """Refuses every conversion the bridge may try."""
    def __index__(self):
        raise KeyError("no index")

    def __float__(self):
        return "not a float"

    def __len__(self):
        return -1

    def __getitem__(self, at):
        raise LookupError(at)

    def __call__(self, *arguments):
        raise ArithmeticError("called")


def nasty(R, echo, x2c, state):
    """Returns a function that picks one hostile argument."""
    deep = ()
    for _ in range(3000):
        deep = (deep,)
    loop = []
    loop.append(loop)
    ring = {}
    ring["self"] = ring
    counter = echo.Counter.new(1, "hostile")
    raw = echo.raw_new(7)
    growing = [1, 2, 3]
    kept = state["kept"]

    def keep(*arguments):
        # Handles lent to a callable end when it returns.
        kept.extend(arguments)
        del kept[:-8]
        return arguments[0] if arguments else None

    def reenter(*arguments):
        return echo.call(lambda item: item, arguments)

    def forever(*arguments):
        return echo.call(forever, 1)

    def shrink(*arguments):
        growing.clear()
        return 1

    def slow(*arguments):
        time.sleep(0)
        return arguments[0] if arguments else 0

    fixed = [
        None, True, False, 0, 1, -1, 255, 256, 2**31 - 1, 2**31, -2**31 - 1,
        2**63 - 1, 2**63, 2**64 - 1, 2**64, -2**63, -2**63 - 1, 10**40,
        0.0, -0.0, 1.5, float("nan"), float("inf"), 1e308, 1j,
        "", "x", "a\0b", "\ud800", "\udcff", "\u00e9" * 10, "x" * 100_000,
        b"", b"\0\xff", b"x" * 100_000, bytearray(8), memoryview(b"abc"),
        array.array("d", [1.0, 2.0]), array.array("q"), array.array("H", [1]),
        memoryview(array.array("d", range(10)))[::2],
        (), [], {}, (1, (2, (3,))), deep, loop, ring, growing,
        list(range(50_000)), {1: 2, "a": [None]}, {(1, 2): 3}, {None: None},
        {"x": 1.0, "y": 2.0}, {"x": "bad", "y": None}, {"x": 1.0},
        {"name": "n", "count": 1, "at": {"x": 1.0, "y": 2.0}},
        {"name": 1, "count": "c", "at": 5},
        x2c.Symbol("s"), x2c.Symbol(""), x2c.Symbol("not a symbol \u00e9"),
        x2c.Record(x=1.0, y=2.0), object(), type, len, print, Stubborn(),
        Stubborn, range(10), iter([1, 2]), (item for item in (1, 2)),
        frozenset((1, 2)), {1, 2}, sys, NotImplemented, Ellipsis,
        lambda: 1 / 0, lambda *arguments: arguments, lambda item: item,
        lambda *arguments: Stubborn(), keep, reenter, forever, shrink, slow,
        counter, raw, echo.Stack.new(), echo.Cell.new(3),
        echo.add, echo.call, echo.fail, echo.echo_var,
        echo.adder(3), echo.echo_func(len), echo.sum_doubles,
    ]

    def pick():
        choice = R.random()
        if choice < 0.85:
            return R.choice(fixed)
        if choice < 0.90 and kept:
            return R.choice(kept)
        if choice < 0.95:
            return echo.Counter.new(R.randrange(100), "fresh")
        return [pick() for _ in range(R.randrange(4))]

    return pick


def arity(function):
    """The number of parameters the function's heading names."""
    inside = function.__doc__.partition("(")[2].partition(")")[0]
    return len([name for name in inside.split(",") if name.strip()])


def one_call(R, functions, pick, tally, good):
    """Calls one function with hostile arguments.

    Most calls have the right number of arguments, and many change one
    argument of a call that worked, so the bad value arrives after good
    ones have already been converted.
    """
    function = R.choice(functions)
    worked = good.get(function)
    choice = R.random()
    if worked and choice < 0.4:
        arguments = list(R.choice(worked))
        if arguments:
            arguments[R.randrange(len(arguments))] = pick()
    else:
        count = arity(function) if choice < 0.85 else R.choice(
            (0, 1, 2, 3, 4, 7, 300))
        arguments = [pick() for _ in range(count)]
    try:
        function(*arguments)
        tally["returned"] += 1
        kept = good.setdefault(function, [])
        if len(kept) < 8:
            kept.append(tuple(arguments))
    except Exception as problem:
        tally[type(problem).__name__] += 1
        if type(problem).__name__ in BROKEN and len(tally.notes) < 5:
            tally.notes.append(f"{function.__name__}: {problem!r}")


class Tally(collections.Counter):
    notes = []


def worker(seed, count, beat_path):
    """Makes `count` hostile calls; the beat file holds the calls begun."""
    import x2c
    import echo
    R = random.Random(seed)
    functions = targets()
    state = {"kept": []}
    pick = nasty(R, echo, x2c, state)
    tally = Tally()
    tally.notes = []
    with open(beat_path, "r+b") as beat_file:
        beat = mmap.mmap(beat_file.fileno(), 8)
        single = count * 3 // 4
        good = {}
        for index in range(single):
            struct.pack_into("q", beat, 0, index)
            one_call(R, functions, pick, tally, good)
        # Threads: shared handles, shared callables, and threads that end.
        made = [0]
        lock = threading.Lock()

        def run(share, thread_seed):
            mine = random.Random(thread_seed)
            local = Tally()
            for _ in range(share):
                one_call(mine, functions, pick, local, good)
            with lock:
                tally.update(local)
                made[0] += share

        rest = count - single
        waves, at = 0, 0
        while made[0] < rest:
            width = 8 if waves % 2 else 3
            share = max(1, min(200 if waves % 2 else 2000,
                               (rest - made[0]) // width))
            threads = [threading.Thread(target=run, args=(share, seed + at + n))
                       for n in range(width)]
            at += width
            for thread in threads:
                thread.start()
            for thread in threads:
                thread.join()
            struct.pack_into("q", beat, 0, single + made[0])
            waves += 1
    # The module must still work after everything above.
    assert echo.add(2, 3) == 5 and echo.echo_var(("a", 1)) == ("a", 1)
    assert echo.Counter.next(echo.Counter.new(1, "end")) == 2
    return {"calls": sum(tally.values()), "tally": dict(tally),
            "notes": tally.notes, "threads": at}


def pool_task(pair):
    """Runs in a worker process: one good call and one bad one."""
    import x2c
    import echo
    good = echo.add(pair[0], pair[1])
    try:
        echo.add(pair[0], "wrong")
        bad = "returned"
    except Exception as problem:
        bad = type(problem).__name__
    return good, bad


def pools(count):
    """Calls x2c from worker processes started every way Python offers."""
    import x2c
    import echo
    methods = ["spawn", "forkserver"]
    if sys.platform == "linux":
        methods.append("fork")
    tally = collections.Counter()
    notes = []
    share = count // (2 * len(methods)) // 2
    pairs = [(n, n + 1) for n in range(share)]
    for method in methods:
        context = multiprocessing.get_context(method)
        with context.Pool(4) as pool:
            # The function itself crosses to the workers by pickle.
            sums = pool.starmap_async(
                echo.add, pairs, chunksize=256).get(timeout=300)
            both = pool.map_async(
                pool_task, pairs, chunksize=256).get(timeout=300)
        with concurrent.futures.ProcessPoolExecutor(
                4, mp_context=context) as executor:
            again = list(executor.map(echo.add, *zip(*pairs), chunksize=256,
                                      timeout=300))
            try:
                list(executor.map(echo.fail, ["x"] * 8))
                notes.append(f"{method}: echo.fail did not raise")
            except x2c.Error:
                tally[f"{method} errors crossed"] += 8
        expected = [a + b for a, b in pairs]
        if sums != expected or again != expected or any(
                item != (want, "TypeError")
                for item, want in zip(both, expected)):
            notes.append(f"{method}: wrong results from worker processes")
        tally[f"{method} calls"] += 4 * share
    return {"calls": sum(tally.values()), "tally": dict(tally),
            "notes": notes}


def main():
    import _common
    options = _common.arguments()
    total = int(1_040_000 * options.scale)
    in_pools = total // 16
    workers = 8
    share = (total - in_pools) // workers
    here = os.path.abspath(__file__)
    scratch = os.path.dirname(os.path.abspath(options.out))
    running = []
    for index in range(workers):
        beat = os.path.join(scratch, f"hostile-beat-{index}")
        with open(beat, "wb") as out:
            out.write(bytes(8))
        running.append((index, beat, subprocess.Popen(
            [sys.executable, here, "--worker", str(1000 + index),
             str(share), beat], stdout=subprocess.PIPE, text=True)))
    calls, deaths, lines = 0, 0, []
    tally = collections.Counter()
    broken = []
    for index, beat, process in running:
        output, _ = process.communicate()
        try:
            result = json.loads(output.strip().splitlines()[-1])
            assert process.returncode == 0
        except (ValueError, IndexError, AssertionError):
            with open(beat, "rb") as source:
                begun = struct.unpack("q", source.read(8))[0]
            deaths += 1
            calls += begun
            lines.append(f"DEATH worker seed {1000 + index}: exit status "
                         f"{process.returncode} during call {begun}")
            continue
        calls += result["calls"]
        tally.update(result["tally"])
        tally["threads started"] += result["threads"]
        broken += result["notes"]
    try:
        result = pools(in_pools)
        calls += result["calls"]
        tally.update(result["tally"])
        broken += result["notes"]
    except Exception as problem:
        deaths += 1
        lines.append(f"DEATH in a process pool: {problem!r}")
    bad = sum(tally[name] for name in BROKEN)
    threads = tally.pop("threads started", 0)
    outcome = ", ".join(f"{name} {count:,}" for name, count
                        in sorted(tally.items(), key=lambda item: -item[1]))
    lines.insert(0, f"outcomes: {outcome}")
    lines.insert(1, f"{workers} processes, {threads:,} threads, "
                    "process pools by spawn and forkserver"
                    + (" and fork" if sys.platform == "linux" else ""))
    lines += [f"BROKEN {note}" for note in broken]
    _common.finish(
        options.out,
        calls >= 1_000_000 * options.scale and not deaths and not bad
        and not broken,
        f"{calls:,} calls, {deaths} process deaths, "
        f"{bad} interpreter contract failures",
        lines, {"tally": dict(tally)})


if __name__ == "__main__":
    if sys.argv[1:2] == ["--worker"]:
        print(json.dumps(worker(int(sys.argv[2]), int(sys.argv[3]),
                                sys.argv[4])))
    else:
        main()
