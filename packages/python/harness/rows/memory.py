"""Memory: call each supported type 1,000,000 times and watch the peak.

Each case runs in its own process. After 100,000 warm-up calls the
process's peak resident size is read, the case runs 1,000,000 more calls,
and the peak is read again. A case is flat when the peak grew by less than
one mebibyte, which is about one byte for each call.
"""
import array
import json
import subprocess
import sys

LIMIT = 1 << 20


def cases():
    import x2c
    import echo
    point = x2c.Record(x=1.5, y=-2.5)
    named = x2c.Record(name="memory", count=3, at=point)
    words = ["alpha", "beta", "gamma", "delta"] * 4
    doubles = array.array("d", range(64))
    mixed = ("text", 7, 2.5, None, [1, 2, 3], {"k": (1, 2)}, b"bytes")
    counter = echo.Counter.new(0, "kept")
    state = {"n": 0}

    def unique():
        state["n"] += 1
        return f"label {state['n']}"

    def raises(function, *arguments):
        def run():
            try:
                function(*arguments)
            except Exception:
                pass
        return run

    def handle_life():
        made = echo.Counter.new(1, "life")
        echo.Counter.see(made, mixed)
        echo.Counter.next(echo.echo_counter(made))

    flat = {
        "long": lambda: echo.echo_long(1 << 40),
        "int": lambda: echo.echo_int(-7),
        "unsigned long": lambda: echo.echo_ulong((1 << 64) - 1),
        "bool": lambda: echo.is_even(echo.count_true(True, False, 1)),
        "double": lambda: echo.echo_double(2.5),
        "float": lambda: echo.echo_float(2.5),
        "String": lambda: echo.echo_string("a string of ordinary length"),
        "String, each one new": lambda: echo.echo_string(unique()),
        "const char *": lambda: echo.echo_text("text"),
        "Substr": lambda: echo.echo_substr("a view of text"),
        "Symbol": lambda: echo.echo_symbol(x2c.Symbol("name")),
        "Var": lambda: echo.echo_var(mixed),
        "List": lambda: echo.echo_list(mixed),
        "Array": lambda: echo.echo_array(list(mixed)),
        "Map": lambda: echo.echo_map({"a": 1, "b": mixed}),
        "Bytes": lambda: echo.echo_bytes(b"some bytes to copy"),
        "Block": lambda: echo.echo_block(b"some bytes to copy"),
        "ArrayChar": lambda: echo.echo_chars(b"\x01\x02\x03"),
        "ArrayShort": lambda: echo.echo_shorts([1, 2, 3]),
        "ArrayInt": lambda: echo.echo_ints([1, 2, 3]),
        "ArrayLong": lambda: echo.echo_longs([1, 2, 3]),
        "ArrayFloat": lambda: echo.echo_floats([1.0, 2.0]),
        "ArrayDbl from a buffer": lambda: echo.echo_doubles(doubles),
        "ArrayDbl from a list": lambda: echo.echo_doubles([1.0, 2.0, 3.0]),
        "ArrayString": lambda: echo.echo_strings(words),
        "MapIntInt": lambda: echo.echo_int_map({1: 2, 3: 4}),
        "MapLongDouble": lambda: echo.echo_double_map({1: 2.0}),
        "MapStringString": lambda: echo.echo_string_map({"a": "b"}),
        "MapStringInt": lambda: echo.echo_count_map({"a": 1, "b": 2}),
        "MapSubInt result": lambda: echo.word_counts("a b a c"),
        "record": lambda: echo.echo_point(point),
        "nested record": lambda: echo.echo_named(named),
        "rest arguments": lambda: echo.gather(1, "two", 3.0),
        "Python callable as Func": lambda: echo.call(len, "four"),
        "Func result": lambda: echo.adder(3)(4),
        "Func argument returned": lambda: echo.echo_func(len)("abc"),
        "handle made, used, dropped": handle_life,
        "pointer handle": lambda: echo.raw_get(echo.raw_new(5)),
        "typed pointer handle": lambda: echo.Cell.value(echo.Cell.new(5)),
        "method on a kept handle": lambda: echo.Counter.next(counter),
        "text from a kept handle": lambda: echo.Counter.label(counter),
        "x2c Error": raises(echo.fail, "reason"),
        "Error with a region left open": raises(echo.fail_open, 5),
        "wrong argument type": raises(echo.echo_long, "text"),
        "Python exception in a callable": raises(echo.call, lambda v: 1 / 0, 1),
    }
    # A handle keeps what its methods allocate until the handle is dropped.
    kept = {
        "kept handle: method that allocates":
            lambda: echo.Counter.scratch(counter, 8),
        "kept handle: new text stored each call":
            lambda: echo.Counter.rename(counter, unique()),
    }
    return flat, kept


def measure(label, calls):
    import _common
    flat, kept = cases()
    run = {**flat, **kept}[label]
    for _ in range(calls // 10):
        run()
    before = _common.peak_bytes()
    for _ in range(calls):
        run()
    return {"growth": _common.peak_bytes() - before}


def main():
    import _common
    options = _common.arguments()
    calls = int(1_000_000 * options.scale)
    flat, kept = cases()
    lines, grew, data = [], [], {}
    for label in [*flat, *kept]:
        _common.note(f"{label}: {calls:,} calls in a child process")
        done = subprocess.run(
            [sys.executable, __file__, "--case", label, str(calls)],
            capture_output=True, text=True)
        try:
            growth = json.loads(done.stdout)["growth"]
        except (ValueError, KeyError):
            grew.append(label)
            lines.append(f"FAILED {label}: "
                         f"{_common.exit_reason(done.returncode)}")
            continue
        data[label] = growth
        if label in kept:
            lines.append(f"by design, {label}: {growth / calls:.0f} bytes "
                         "a call until the handle is dropped")
        elif growth >= LIMIT * max(options.scale, 0.05):
            grew.append(label)
            lines.append(f"GREW {label}: {growth:,} bytes over {calls:,} "
                         f"calls ({growth / calls:.1f} a call)")
    most = max((data[label] for label in flat if label in data), default=0)
    lines.insert(0, f"{len(flat)} cases of {calls:,} calls each; largest "
                    f"peak growth of a flat case {most:,} bytes")
    _common.finish(
        options.out, not grew and options.scale >= 1,
        f"{len(flat) - len(grew)} of {len(flat)} cases flat"
        + (f"; grew: {', '.join(grew)}" if grew else ""), lines, data)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--case"]:
        print(json.dumps(measure(sys.argv[2], int(sys.argv[3]))))
    else:
        main()
