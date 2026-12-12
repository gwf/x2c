"""Read what `x2c translate --dump-definitions` prints.

The dump is a sequence of forms. A string is a Python `str`, a bare word a
`Word`, and a list a Python list. `functions()` returns one record for each
public function a unit defines in its own source.
"""
import subprocess


class Word(str):
    """A bare word in a form, as distinct from a quoted string."""
    def __repr__(self):
        return str(self)


_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", "a": "\a",
            "b": "\b", "f": "\f", "v": "\v", "e": "\x1b"}


def read_forms(text):
    """Returns every top-level form of `text`."""
    forms, stack, at, size = [], [], 0, len(text)
    current = forms
    while at < size:
        ch = text[at]
        if ch.isspace():
            at += 1
        elif ch == "(":
            stack.append(current)
            current = []
            at += 1
        elif ch == ")":
            done, current = current, stack.pop()
            current.append(done)
            at += 1
        elif ch == '"':
            at += 1
            out = []
            while text[at] != '"':
                if text[at] == "\\":
                    at += 1
                    out.append(_ESCAPES.get(text[at], text[at]))
                else:
                    out.append(text[at])
                at += 1
            at += 1
            current.append("".join(out))
        else:
            start = at
            while at < size and not text[at].isspace() and text[at] not in '()"':
                at += 1
            current.append(Word(text[start:at]))
    return forms


def field(form, name, default=None):
    for item in form[1:]:
        if isinstance(item, list) and item and item[0] == name:
            return item[1] if len(item) == 2 else item[1:]
    return default


def dump(x2c, sources, extra=()):
    """Returns the forms the compiler reports for `sources`."""
    done = subprocess.run(
        [x2c, "translate", "--dump-definitions", *extra, *sources],
        capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(done.stderr.strip() or "dump-definitions failed")
    return read_forms(done.stdout)


def functions(forms):
    """Yields (unit, record) for each public function defined in source."""
    unit = None
    for form in forms:
        if not form:
            continue
        if form[0] == "unit":
            unit = form[1]
        elif (form[0] == "function" and field(form, "static") == "0"
              and field(form, "origin") == "source"):
            yield unit, {
                "name": field(form, "name"),
                "display": field(form, "display"),
                "doc": field(form, "doc", ""),
                "text": field(form, "text", ""),
                "type": field(form, "type"),
                "params": field(form, "params", []),
            }


def show(type_form):
    """Spells a type form compactly for reports."""
    if isinstance(type_form, list):
        return "(" + " ".join(show(item) for item in type_form) + ")"
    return f'"{type_form}"' if not isinstance(type_form, Word) else str(type_form)
