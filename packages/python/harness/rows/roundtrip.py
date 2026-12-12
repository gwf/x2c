"""Round trips: send generated values through x2c and compare what returns.

A case is one call whose result is compared with the value Python
expects, by type and by value. Floats compare by their bits.
"""
import array
import collections
import random
import struct

import x2c

import _common
import echo

R = random.Random(20261211)
ALPHABETS = ("abcdefghijklmnopqrstuvwxyz ", "ABC xyz 0123456789_-.,;:!?",
             "\u00e9\u00fc\u00f1\u00e5\u00f8", "\u65e5\u672c\u8a9e\u4e2d",
             "\U0001f600\U0001f680\U0001f9ea", "\t\n\r \\\"'")
SYMBOLS = "abcdefghijklmnopqrstuvwxyz*+?!-"
counts = collections.Counter()
mismatches = []


def text(limit=24):
    if R.random() < 0.05:
        return ""
    out = "".join(R.choice(R.choice(ALPHABETS))
                  for _ in range(R.randrange(1, limit)))
    # One byte that is not UTF-8 crosses as a surrogate escape.
    if R.random() < 0.03:
        out += chr(0xDC80 + R.randrange(128)) + "a"
    return out


def plain(limit=24):
    """Text that is well-formed UTF-8."""
    return "".join(ch for ch in text(limit) if not 0xDC80 <= ord(ch) < 0xDD00)


def whole(bits, signed=True):
    edge = R.random()
    low, high = (-(1 << bits - 1), (1 << bits - 1) - 1) if signed \
        else (0, (1 << bits) - 1)
    if edge < 0.05:
        return low
    if edge < 0.10:
        return high
    if edge < 0.5:
        return R.randrange(max(low, -1000), min(high, 1000) + 1)
    return R.randrange(low, high + 1)


def real():
    edge = R.random()
    if edge < 0.03:
        return R.choice((float("inf"), float("-inf"), float("nan"), -0.0))
    if edge < 0.5:
        return R.uniform(-1e6, 1e6)
    return struct.unpack("d", struct.pack("Q", R.getrandbits(64)))[0]


def single():
    return struct.unpack("f", struct.pack("f", R.uniform(-1e6, 1e6)))[0]


def symbol():
    if R.random() < 0.5:
        return x2c.Symbol("".join(R.choice(SYMBOLS)
                                  for _ in range(R.randrange(1, 10))))
    return x2c.Symbol("long-" + plain(20) + "x")


def short_symbol():
    return x2c.Symbol("".join(R.choice(SYMBOLS)
                              for _ in range(R.randrange(1, 10))))


def key():
    kind = R.random()
    if kind < 0.6:
        return text(10) + "k"
    return whole(31) if kind < 0.9 else short_symbol()


def value(depth=0):
    kind = R.randrange(12 if depth < 3 else 8)
    if kind == 0:
        return None
    if kind == 1:
        return whole(R.choice((8, 31, 32, 63, 64)))
    if kind == 2:
        return whole(64, signed=False)
    if kind == 3:
        return real()
    if kind in (4, 5):
        return text()
    if kind == 6:
        return symbol()
    if kind == 7:
        return bytes(R.getrandbits(8) for _ in range(R.randrange(12)))
    size = R.randrange(5)
    if kind in (8, 9):
        return tuple(value(depth + 1) for _ in range(size))
    if kind == 10:
        return [value(depth + 1) for _ in range(size)]
    return {key(): value(depth + 1) for _ in range(size)}


def same(a, b):
    if type(a) is not type(b):
        return False
    if isinstance(a, float):
        # Every NaN is one value to x2c; its payload does not cross.
        return (a != a and b != b) \
            or struct.pack("d", a) == struct.pack("d", b)
    if isinstance(a, (tuple, list)):
        return len(a) == len(b) and all(map(same, a, b))
    if isinstance(a, dict):
        return len(a) == len(b) and all(
            name in b and type(name) in map(type, b)
            and same(item, b[name]) for name, item in a.items())
    return a == b


def check(label, got, expected):
    counts[label] += 1
    if not same(got, expected) and len(mismatches) < 20:
        mismatches.append(f"{label}: sent {expected!r}, got {got!r}")


def begin(label, sent):
    """Notes the case about to run, for a process that dies in it."""
    _common.note(f"{label}, case {counts[label] + 1:,} of its kind: "
                 + ascii(sent)[:160])


def echoes(label, function, make, cases):
    for _ in range(cases):
        sent = make()
        begin(label, sent)
        check(label, function(sent), sent)


def numbers(label, function, code, make, cases):
    """A typed array arrives as a memoryview of the same elements.

    Every fiftieth array is long enough for its view to take over the
    array's storage. That view is checked again fifty calls later."""
    held, expected = b"", b""
    for at in range(cases):
        values = [make() for _ in range(R.randrange(40))]
        if at % 50 == 0:
            values *= 2048
        packed = array.array(code, values)
        sent = (values, packed, memoryview(packed))[at % 3]
        begin(label, values[:40])
        got = function(sent)
        counts[label] += 1
        good = (isinstance(got, memoryview) and got.format == code
                and got.tobytes() == packed.tobytes())
        if at % 50 == 0:
            good = good and bytes(held) == expected
            held, expected = got, packed.tobytes()
        if not good and len(mismatches) < 20:
            mismatches.append(f"{label}: sent {values[:40]!r}")


def record():
    return x2c.Record(name=text(), count=whole(32),
                      at=x2c.Record(x=real(), y=real()))


def computed(cases):
    for at in range(cases):
        _common.note(f"computed functions, round {at + 1:,}")
        a, b = whole(62), whole(62)
        check("add", echo.add(a, b), a + b)
        words = [plain(8) + "w"
                 for _ in range(R.randrange(6))]
        between = text(3)
        check("join", echo.join(words, between), between.join(words))
        check("gather", echo.gather(a, *words), (a, *words))
        sent = text()
        check("byte_count", echo.byte_count(sent),
              len(sent.encode("utf-8", "surrogateescape")))
        longs = [whole(48) for _ in range(R.randrange(30))]
        check("sum_longs", echo.sum_longs(longs), sum(longs))
        doubles = [R.uniform(-1e6, 1e6) for _ in range(R.randrange(30))]
        total = 0.0
        for item in doubles:
            total += item
        check("sum_doubles", echo.sum_doubles(doubles), total)
        tokens = [R.choice(("alpha", "beta", "gamma", "x", "yy"))
                  for _ in range(R.randrange(20))]
        check("word_counts", echo.word_counts(" ".join(tokens)),
              dict(collections.Counter(tokens)))
        check("mix", echo.mix(3, 0.5, "four", (1, 2)), 3 + 0.5 + 4 + 2)


def functions(cases):
    for at in range(cases):
        sent = value()
        _common.note(f"callbacks and handles, round {at + 1:,}: "
                     + ascii(sent)[:160])
        check("call python", echo.call(lambda item: item, sent), sent)
        check("call two", echo.call_two(lambda a, b: (b, a), sent, 7),
              (7, sent))
        returned = echo.echo_func(lambda item: (item, item))
        check("func result", returned(sent), (sent, sent))
        n, x = whole(40), whole(40)
        # The inner call's function outlives the handle that carried it.
        nested = echo.call_two(lambda a, b: echo.echo_var(b), sent,
                               lambda item: (item, n))
        check("function from a nested call", nested(x), (x, n))
        check("x2c func result", echo.adder(n)(x), n + x)
        check("x2c func argument", echo.call_two(echo.add, n, x), n + x)
        counter = echo.Counter.new(n, "c")
        again = echo.echo_counter(counter)
        echo.Counter.next(counter)
        check("handle", echo.Counter.next(again), n + 2)
        echo.Counter.see(counter, sent)
        check("handle keeps", echo.Counter.seen(again), [sent])
        check("pointer handle", echo.raw_get(echo.raw_new(n)), n)
        flag = n % 2 == 0
        check("bool", echo.echo_bool(flag), flag)
        check("bool result", echo.is_even(n), flag)
        check("bool parameters", echo.count_true(flag, not flag, sent), 1 + (
            1 if sent else 0))
        stack = echo.Stack.new()
        echo.Stack.push(stack, sent)
        echo.Stack.push(stack, n)
        check("typed pointer", echo.Stack.len(echo.Stack.find(stack, 2)), 2)
        check("typed pointer keeps", (echo.Stack.pop(stack),
                                      echo.Stack.pop(stack)), (n, sent))
        check("null pointer", echo.Stack.find(stack, 5), None)
        check("pointer as void *", echo.raw_get(echo.Cell.new(n)), n)
        check("bool as int", echo.echo_var(n % 2 == 0), int(n % 2 == 0))


def main():
    options = _common.arguments()
    for flag in (False, True):
        expected = "yes" if flag else "no"
        check("wrapped String", echo.a0(flag), expected)
        check("wrapped const char *", echo.answer(flag), expected)
        check("wrapped Array", echo.items(flag), [1] if flag else [2])
    check("occupied wrapper name", echo.x2c_wrap_a0(5), 12)
    check("occupied argument name", echo.a2(2, 3, 8), True)
    check("wrapped pointer", echo.Cell.value(echo.maybe_cell(True)), 7)
    check("wrapped null", echo.maybe_cell(False), None)
    n = int(24000 * options.scale)
    echoes("long", echo.echo_long, lambda: whole(64), n)
    echoes("int", echo.echo_int, lambda: whole(32), n)
    echoes("short", echo.echo_short, lambda: whole(16), n)
    echoes("char", echo.echo_char, lambda: whole(8), n)
    echoes("unsigned", echo.echo_unsigned, lambda: whole(32, False), n)
    echoes("unsigned long", echo.echo_ulong, lambda: whole(64, False), n)
    echoes("long long", echo.echo_llong, lambda: whole(64), n)
    echoes("uint8_t", echo.echo_byte, lambda: whole(8, False), n)
    echoes("double", echo.echo_double, real, n)
    echoes("float", echo.echo_float, single, n)
    echoes("String", echo.echo_string, text, n)
    echoes("const char *", echo.echo_text, text, n)
    echoes("Substr", echo.echo_substr, text, n)
    echoes("Symbol", echo.echo_symbol, short_symbol, n)
    echoes("Var", echo.echo_var, value, 4 * n)
    echoes("List", echo.echo_list, lambda: tuple(
        value(2) for _ in range(R.randrange(6))), n)
    echoes("Array", echo.echo_array, lambda: [
        value(2) for _ in range(R.randrange(6))], n)
    echoes("Map", echo.echo_map, lambda: {
        key(): value(2) for _ in range(R.randrange(6))}, n)
    blob = lambda: bytes(R.getrandbits(8) for _ in range(R.randrange(40)))
    echoes("Bytes", echo.echo_bytes, blob, n)
    echoes("Block", echo.echo_block, blob, n)
    numbers("ArrayChar", echo.echo_chars, "b", lambda: whole(8), n)
    numbers("ArrayShort", echo.echo_shorts, "h", lambda: whole(16), n)
    numbers("ArrayInt", echo.echo_ints, "i", lambda: whole(32), n)
    numbers("ArrayLong", echo.echo_longs, "l", lambda: whole(64), n)
    numbers("ArrayFloat", echo.echo_floats, "f", single, n)
    numbers("ArrayDbl", echo.echo_doubles, "d", real, n)
    echoes("ArrayString", echo.echo_strings, lambda: [
        text() for _ in range(R.randrange(8))], n)
    echoes("MapIntInt", echo.echo_int_map, lambda: {
        whole(32): whole(32) for _ in range(R.randrange(8))}, n)
    echoes("MapLongDouble", echo.echo_double_map, lambda: {
        whole(64): R.uniform(-9, 9) for _ in range(R.randrange(8))}, n)
    echoes("MapStringString", echo.echo_string_map, lambda: {
        text(8) + "k": text() for _ in range(R.randrange(8))}, n)
    echoes("MapStringInt", echo.echo_count_map, lambda: {
        text(8) + "k": whole(32) for _ in range(R.randrange(8))}, n)
    echoes("record", echo.echo_point, lambda: x2c.Record(
        x=real(), y=real()), n)
    echoes("nested record", echo.echo_named, record, n)
    computed(n // 2)
    functions(n // 2)
    total = sum(counts.values())
    lines = [f"{len(counts)} kinds of case; seed 20261211"]
    lines += [f"MISMATCH {item}" for item in mismatches]
    _common.finish(
        options.out, total >= 1_000_000 * options.scale and not mismatches,
        f"{total:,} cases, {len(mismatches)} mismatches"
        + ("" if len(mismatches) < 20 else " or more"),
        lines, {"cases": dict(counts)})


if __name__ == "__main__":
    main()
