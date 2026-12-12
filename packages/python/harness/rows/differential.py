"""Library differential: x2c library calls beside the Python standard
library calls that document the same result.

Each case sends one generated input to both. A disagreement is explained
when the x2c documentation states the difference; the explanation is
named and counted. Any other disagreement is unexplained.

Kept: Json.parse and Var.json against json; String.sha256 against
hashlib; base64, base64url, hexadecimal, and percent-encoding against
base64, binascii, and urllib.parse; String.is_utf8, code_point_count, and
from_code_point against str; Url.parse_query and Url.format_query against
urllib.parse; Url.parse and Url.str against urlsplit, on references that
RFC 3986 allows.

Dropped: Json.read_file, Json.write_file, File.sha256, and Var.pretty_json
(file handles, or a layout json.dumps does not produce); the String forms
of the decoders, which refuse a NUL byte that Python text can hold, in
favor of the Block forms; String.code_points and
String.try_next_code_point (an iterator and reference parameters); and
Url.parse on text outside RFC 3986, which x2c refuses by contract and
urlsplit accepts by contract.
"""
import base64
import binascii
import collections
import hashlib
import json
import random
import struct
import urllib.parse

import x2c

import _common
import library

R = random.Random(20261212)
agreed = collections.Counter()
explained = collections.Counter()
unexplained = []
LETTERS = ("abcdefghijklmnopqrstuvwxyz", "ABC XYZ 0189 _-.~!*'();:@&=+$,/?#[]",
           "\u00e9\u00fc\u00f1 \u65e5\u672c\u8a9e \U0001f600",
           "\t\n\r\"\\\x01\x1f\x7f%")


def text(limit=16, alphabet=None):
    return "".join(R.choice(alphabet or R.choice(LETTERS))
                   for _ in range(R.randrange(limit)))


def blob(limit=24):
    return bytes(R.getrandbits(8) for _ in range(R.randrange(limit)))


def raw(data):
    """Bytes as the text that crosses to x2c as those bytes."""
    return data.decode("utf-8", "surrogateescape")


def raw_bytes(value):
    return value.encode("utf-8", "surrogateescape")


def outcome(function, *arguments):
    """('value', result) or ('raises', exception type name)."""
    try:
        return "value", function(*arguments)
    except Exception as problem:
        return "raises", type(problem).__name__


def judge(family, sent, ours, theirs, reason=None):
    """Counts one case. `reason` names a documented difference, if any."""
    if ours == theirs or (ours[0] == "raises" and theirs[0] == "raises"):
        agreed[family] += 1
    elif reason:
        explained[f"{family}: {reason}"] += 1
    elif len(unexplained) < 200:
        unexplained.append(
            f"{family}: input {sent!r}: x2c {ours!r}, Python {theirs!r}")


# JSON

def json_value(depth=0):
    kind = R.randrange(9 if depth < 3 else 6)
    if kind == 0:
        return None
    if kind == 1:
        return R.random() < 0.5
    if kind == 2:
        bits = R.choice((8, 31, 63))
        return R.randrange(-(1 << bits), 1 << bits)
    if kind == 3:
        return R.choice((R.uniform(-1e3, 1e3), R.uniform(-1e300, 1e300),
                         struct.unpack("d", struct.pack(
                             "Q", R.getrandbits(62)))[0], 0.5, -0.0, 1e22))
    if kind in (4, 5):
        return text().replace("\x00", "")
    size = R.randrange(5)
    if kind in (6, 7):
        return [json_value(depth + 1) for _ in range(size)]
    return {text(8): json_value(depth + 1) for _ in range(size)}


def from_x2c(value):
    """An x2c JSON value as json.loads would return it."""
    if isinstance(value, list):
        return [from_x2c(item) for item in value]
    if isinstance(value, dict):
        return {name: from_x2c(item) for name, item in value.items()}
    if isinstance(value, x2c.Handle):
        truth = library.json_truth(value)
        return bool(truth) if truth >= 0 else value
    return value


def same(a, b):
    if type(a) is not type(b):
        return False
    if isinstance(a, float):
        return struct.pack("d", a) == struct.pack("d", b)
    if isinstance(a, list):
        return len(a) == len(b) and all(map(same, a, b))
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    return a == b


def parse_case(document):
    theirs = outcome(json.loads, document)
    ours = outcome(lambda: from_x2c(library.json_parse(document)))
    if ours[0] == theirs[0] == "value" and same(ours[1], theirs[1]):
        ours = theirs
    reason = None
    if ours != theirs and theirs[0] == "value":
        if any(word in document for word in ("NaN", "Infinity")):
            reason = "NaN and Infinity are not JSON; json.loads accepts them"
        elif "\\u0000" in document.lower():
            reason = "Json.parse refuses \\u0000, which a String cannot hold"
        elif big_integer(theirs[1]) or ours[0] == "value" and \
                big_integer(theirs[1], ours[1]):
            reason = "an integer beyond unsigned long becomes a double"
        elif "\\ud" in document.lower():
            reason = "Json.parse refuses an unpaired surrogate escape"
        elif has_infinity(theirs[1]):
            reason = ("Json.parse refuses a number too large for a double; "
                      "json.loads returns an infinity")
    judge("Json.parse", document, ours, theirs, reason)


def big_integer(theirs, ours=None):
    """Whether a document holds an integer no 64-bit type holds."""
    if isinstance(theirs, int) and not isinstance(theirs, bool):
        return not -(1 << 63) <= theirs < (1 << 64)
    if isinstance(theirs, list):
        return any(big_integer(item) for item in theirs)
    if isinstance(theirs, dict):
        return any(big_integer(item) for item in theirs.values())
    return False


def has_infinity(value):
    if isinstance(value, float):
        return value in (float("inf"), float("-inf"))
    if isinstance(value, list):
        return any(map(has_infinity, value))
    return isinstance(value, dict) and any(map(has_infinity, value.values()))


def mutate(document):
    if not document:
        return "["
    at = R.randrange(len(document))
    choice = R.randrange(6)
    if choice == 0:
        return document[:at]
    if choice == 1:
        return document[:at] + R.choice(",:[]{}\"\\ \n01-.eE") + document[at:]
    if choice == 2:
        return document[:at] + document[at + 1:]
    if choice == 3:
        return document + R.choice((",", " x", "]", "}", " 1", "\n", "\t "))
    if choice == 4:
        return R.choice(("NaN", "-Infinity", "[1e999]", "\"\\u0000\"",
                         "\"\\ud800\"", "[01]", "1" + "0" * 30, "-0", "1E5",
                         "[1.]", "[.5]", "\"\t\"", "{\"a\":1,\"a\":2}",
                         "18446744073709551616", "\"\\ud83d\\ude00\""))
    return " \n" + document + "\r\t "


def json_cases(count):
    for at in range(count):
        value = json_value()
        document = json.dumps(
            value, ensure_ascii=at % 2 == 0,
            separators=R.choice(((",", ":"), (", ", ": "))),
            indent=R.choice((None, None, 2)))
        parse_case(document)
        parse_case(mutate(document))
        # Var.json: compact, names in byte order. A float's spelling is
        # compared by reading it back; other documents by their text.
        sendable = no_booleans(value)
        expected = json.dumps(sendable, ensure_ascii=False, sort_keys=True,
                              separators=(",", ":"))
        ours = outcome(library.json_write, sendable)
        theirs = ("value", expected)
        if ours != theirs and ours[0] == "value" and has_float(sendable):
            back = outcome(json.loads, ours[1])
            if back[0] == "value" and same(back[1], json.loads(expected)):
                ours = theirs
        judge("Var.json", sendable, ours, theirs)


def no_booleans(value):
    """Python's bool crosses as an int, so it is not part of this case."""
    if isinstance(value, bool):
        return int(value)
    if isinstance(value, list):
        return [no_booleans(item) for item in value]
    if isinstance(value, dict):
        return {name: no_booleans(item) for name, item in value.items()}
    return value


def has_float(value):
    if isinstance(value, float):
        return True
    if isinstance(value, list):
        return any(map(has_float, value))
    return isinstance(value, dict) and any(map(has_float, value.values()))


# digests and encodings

def spoil(encoded, alphabet):
    """A near miss of valid encoded text."""
    if not encoded:
        return R.choice(("=", "A", "%", "zz=", "%4"))
    at = R.randrange(len(encoded))
    choice = R.randrange(5)
    if choice == 0:
        return encoded[:at]
    if choice == 1:
        return encoded[:at] + R.choice(alphabet) + encoded[at + 1:]
    if choice == 2:
        return encoded[:at] + R.choice(" \n=%-_+/gG") + encoded[at:]
    if choice == 3:
        return encoded + R.choice(("=", "==", "A", "\n", "%", "%G0"))
    return encoded.rstrip("=")


def url64(encoded):
    """URL-safe base64 with optional padding: Python's decoder, told to
    refuse other characters, given the padding when the text has none."""
    if set(encoded) - set(B64URL + "="):
        raise ValueError("not URL-safe base64")
    if "=" not in encoded:
        encoded += "=" * (-len(encoded) % 4)
    return base64.b64decode(encoded.replace("-", "+").replace("_", "/"),
                            validate=True)


B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
B64URL = B64[:-2] + "-_"
HEX = "0123456789abcdefABCDEF"


def encoding_cases(count):
    for _ in range(count):
        data = blob()
        words = raw(data).replace("\x00", "")
        judge("String.sha256", words, outcome(library.sha256, words),
              ("value", hashlib.sha256(raw_bytes(words)).hexdigest()))
        encoded = base64.b64encode(data).decode()
        judge("base64_encode", data, outcome(library.base64_encode, data),
              ("value", encoded))
        for sent in (encoded, spoil(encoded, B64)):
            judge("base64_decode", sent, outcome(library.base64_decode, sent),
                  outcome(base64.b64decode, sent, None, True))
        encoded = base64.urlsafe_b64encode(data).decode()
        judge("base64url_encode", data,
              outcome(library.base64url_encode, data),
              ("value", encoded.rstrip("=")))
        for sent in (encoded, encoded.rstrip("="), spoil(encoded, B64URL)):
            judge("base64url_decode", sent,
                  outcome(library.base64url_decode, sent),
                  outcome(url64, sent))
        encoded = data.hex()
        judge("hex_encode", data, outcome(library.hex_encode, data),
              ("value", encoded))
        for sent in (encoded, encoded.upper(), spoil(encoded, HEX)):
            judge("hex_decode", sent, outcome(library.hex_decode, sent),
                  outcome(binascii.unhexlify, sent))
        quoted = urllib.parse.quote(raw_bytes(words), safe="")
        judge("percent_encode", words,
              outcome(library.percent_encode, words), ("value", quoted))
        for sent in (quoted, quoted.lower(), text(12),
                     spoil(quoted, HEX + "%")):
            ours = outcome(lambda: raw_bytes(library.percent_decode(sent)))
            theirs = outcome(urllib.parse.unquote_to_bytes, sent)
            reason = None
            if ours[0] == "raises" and theirs[0] == "value":
                reason = ("an invalid escape or %00 raises; unquote keeps "
                          "the text")
            judge("percent_decode", sent, ours, theirs, reason)
        judge("is_utf8", words, outcome(library.is_utf8, words),
              ("value", int(outcome(raw_bytes(words).decode)[0] == "value")))
        clean = text()
        if "\x00" not in clean:
            judge("code_point_count", clean,
                  outcome(library.code_point_count, clean),
                  ("value", len(clean)))
        point = R.choice((R.randrange(1, 0x110000), R.randrange(1, 0x800),
                          R.randrange(0xD7F0, 0xE010), 0x110000, -1))
        judge("from_code_point", point,
              outcome(library.from_code_point, point),
              outcome(lambda: chr(point).encode("utf-8").decode("utf-8")))


# URLs

UNRESERVED = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"


def component(limit=8, extra=""):
    out = []
    for _ in range(R.randrange(limit)):
        if R.random() < 0.15:
            out.append("%" + R.choice("0123456789ABCDEF")
                       + R.choice("123456789ABCDEF"))
        else:
            out.append(R.choice(UNRESERVED + extra))
    return "".join(out)


def reference():
    """A URL that RFC 3986 allows, built from its components."""
    scheme = R.choice(("http", "https", "ftp", "x-app", "a1+b.c"))
    host = R.choice(("example.com", "localhost", "127.0.0.1", "[::1]",
                     "[2001:db8::7]", "a-b.example.org", component(6) + "h"))
    user = R.choice(("", "", "user@", "user:pw@"))
    port = R.choice(("", "", ":80", ":8443", ":65535"))
    path = "".join("/" + component(6, "!$&'()*+,;=:@")
                   for _ in range(R.randrange(4)))
    query = R.choice(("", "?" + component(8, "=&+/?:@") + "q"))
    fragment = R.choice(("", "#" + component(6, "/?:@") + "f"))
    return f"{scheme}://{user}{host}{port}{path}{query}{fragment}"


def their_parts(url):
    split = urllib.parse.urlsplit(url)
    user = split.netloc.rpartition("@")[0]
    return {"scheme": split.scheme, "userinfo": user,
            "host": split.hostname or "", "port": split.port or 0,
            "path": split.path, "query": split.query,
            "fragment": split.fragment}


def url_cases(count):
    for _ in range(count):
        url = reference()
        ours, theirs = outcome(library.url_parts, url), outcome(
            their_parts, url)
        reason = None
        if ours != theirs and ours[0] == theirs[0] == "value" and dict(
                ours[1], host="") == dict(theirs[1], host="") and \
                ours[1]["host"].lower() == theirs[1]["host"].lower():
            reason = ("Url.parse keeps the host as written; urlsplit "
                      "lowercases it")
        judge("Url.parse", url, ours, theirs, reason)
        judge("Url.str", url, outcome(library.url_text, url),
              ("value", urllib.parse.urlunsplit(urllib.parse.urlsplit(url))))
        pairs = [(text(6), text(6)) for _ in range(R.randrange(5))]
        pairs = [(a.replace("\x00", ""), b.replace("\x00", ""))
                 for a, b in pairs]
        query = "&".join(
            R.choice((urllib.parse.quote_plus(a), urllib.parse.quote(a, "")))
            + R.choice(("=", "=", ""))
            + urllib.parse.quote(b, safe="")
            for a, b in pairs) + R.choice(("", "&", "&&x"))
        theirs = outcome(lambda: {
            raw_bytes(a): raw_bytes(b) for a, b in urllib.parse.parse_qsl(
                query, keep_blank_values=True, errors="surrogateescape")})
        ours = outcome(lambda: {
            raw_bytes(a): raw_bytes(b)
            for a, b in library.parse_query(query).items()})
        judge("Url.parse_query", query, ours, theirs)
        fields = dict(pairs)
        judge("Url.format_query", fields,
              outcome(library.format_query, fields),
              ("value", urllib.parse.urlencode(
                  sorted(fields.items(), key=lambda item: item[0].encode()),
                  quote_via=urllib.parse.quote, safe="")))


def main():
    options = _common.arguments()
    n = int(20000 * options.scale)
    for cases in (json_cases, encoding_cases, url_cases):
        _common.note(f"{cases.__name__}: {n:,} rounds")
        cases(n)
    cases = sum(agreed.values()) + sum(explained.values()) + len(unexplained)
    lines = [f"{cases:,} cases over {len(agreed)} library calls; "
             f"{sum(agreed.values()):,} agree"]
    lines += [f"explained {count:6,}  {reason}"
              for reason, count in explained.most_common()]
    lines += [f"UNEXPLAINED {item}" for item in unexplained[:12]]
    _common.finish(
        options.out, not unexplained and options.scale >= 1,
        f"{cases:,} cases, {sum(explained.values()):,} explained "
        f"disagreements, {len(unexplained)} unexplained", lines,
        {"agreed": dict(agreed), "explained": dict(explained),
         "unexplained": unexplained})


if __name__ == "__main__":
    main()
