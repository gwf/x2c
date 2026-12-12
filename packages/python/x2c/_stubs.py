"""Write a type stub for the module an x2c source file becomes."""
from . import _forms

_INTEGERS = {"i8", "u8", "i16", "u16", "i32", "u32", "i48", "u48", "long",
             "ulong", "llong", "ullong"}
_FLOATS = {"f32", "f64", "ldouble"}
_NUMBERS = {"arraychar": "int", "arrayshort": "int", "arrayint": "int",
            "arraylong": "int", "arrayfloat": "float", "arraydbl": "float"}
_MAPS = {"mapintint": "dict[int, int]", "maplongdou": "dict[int, float]",
         "mapstrings": "dict[str, str]", "mapstrint": "dict[str, int]",
         "mapsubint": "dict[str, int]"}
_PLAIN = {"string": "str", "symbol": "Symbol", "var": "object",
          "array": "list[object]", "map": "dict[object, object]",
          "void": "None", "func": "Callable[..., object]"}


def annotation(crossing, kind, result):
    """The Python type of one value, from its crossing and x2c type."""
    if crossing == "(struct)":
        return "str" if kind in (["Substr"], ["Substring"]) else "Record"
    if kind in (["bool"], ["_Bool"]):
        return "bool" if result else "object"
    if crossing in _INTEGERS:
        return "int"
    if crossing in _FLOATS:
        return "float"
    if crossing in _PLAIN:
        return _PLAIN[crossing]
    if crossing == "list":
        return "tuple[object, ...]" if result else "Sequence[object]"
    if crossing == "bytes":
        return "bytes" if result else "bytes | bytearray | memoryview"
    if crossing in _NUMBERS:
        return "memoryview" if result else (
            f"Sequence[{_NUMBERS[crossing]}] | bytes | bytearray | memoryview")
    if crossing == "arraystr":
        return "list[str]" if result else "Sequence[str]"
    if crossing in _MAPS:
        return _MAPS[crossing]
    if crossing == "p48" and kind == ["*", "const", "char"]:
        return "str"
    return "Handle"


def stub(manifest):
    """Returns the text of a `.pyi` file for a built module."""
    hidden = set(manifest["hidden"])
    lines = ["from typing import Callable, Sequence", "",
             "from x2c import Handle, Record, Symbol", ""]
    for note in manifest["functions"]:
        if note["name"] in hidden:
            continue
        signature = _forms.read_forms(note["signature"])[0]
        kinds = signature[0][1]
        crossings = note["crossings"]
        parameters = []
        for at, crossing in enumerate(crossings[1:]):
            label = note["params"][at] if at < len(note["params"]) else ""
            label = label if label.isidentifier() else f"arg{at}"
            kind = kinds[at] if at < len(kinds) else []
            if kind[:1] == ["...."]:
                parameters.append(f"*{label}: object")
                break
            parameters.append(f"{label}: {annotation(crossing, kind, 0)}")
        else:
            if parameters:
                parameters.append("/")
        result = annotation(crossings[0], signature[1:], 1)
        lines.append(
            f"def {note['name']}({', '.join(parameters)}) -> {result}: ...")
    for function, reason in sorted(manifest["refused"].items()):
        lines.append(f"# {function}: {reason}")
    return "\n".join(lines) + "\n"
