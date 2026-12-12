"""Turn a built module image into a Python module, and find `name.x`."""
import importlib.abc
import importlib.util
import os
import shlex
import types

from . import _build
from ._values import Error, Record, Symbol

_bridge = None


def core():
    """The extension that holds the x2c runtime, loaded on first use."""
    global _bridge
    if _bridge is None:
        from . import _core
        _core.configure(Error, Symbol, Record)
        _bridge = _core
    return _bridge


def load(path, name=None, flags=()):
    path = os.path.abspath(path)
    if name is None:
        name = os.path.splitext(os.path.basename(path))[0]
    module = types.ModuleType(name)
    module.__file__ = path
    fill(module, path, flags)
    return module


def fill(module, path, flags=()):
    """Builds `path` and gives `module` its functions."""
    name = module.__name__
    manifest, image = _build.build(path, name.rpartition(".")[2], flags)
    plans = {function["name"]: tuple(function["crossings"])
             for function in manifest["functions"]}
    functions, refused = core().load(image, plans)
    refused = {**manifest["refused"], **refused}
    hidden = set(manifest["hidden"])
    public = []
    for note in manifest["functions"]:
        label = note["name"]
        function = functions.get(label)
        if function is None or label in hidden:
            continue
        function.__name__ = function.__qualname__ = label
        function.__module__ = name
        function.__doc__ = _doc(note)
        setattr(module, label, function)
        public.append(label)
        owner, dot, method = note["display"].partition(".")
        if dot and owner not in plans and method.isidentifier():
            group = module.__dict__.get(owner)
            if not isinstance(group, types.SimpleNamespace):
                group = types.SimpleNamespace()
                setattr(module, owner, group)
                public.append(owner)
            setattr(group, method, function)

    def missing(attribute):
        reason = refused.get(attribute)
        if reason:
            raise AttributeError(
                f"{name}.{attribute} cannot be called from Python: {reason}")
        raise AttributeError(
            f"module {name!r} has no attribute {attribute!r}")

    module.__getattr__ = missing
    module.__all__ = public
    module.__x2c_refused__ = refused
    module.__x2c_image__ = image


def _doc(note):
    heading = f"{note['display']}({', '.join(note['params'])})"
    text = note["doc"].strip()
    return f"{heading}\n\n{text}" if text else heading


class Loader(importlib.abc.Loader):
    def __init__(self, path):
        self.path = path

    def create_module(self, spec):
        return None

    def exec_module(self, module):
        flags = shlex.split(os.environ.get("X2C_PYTHON_FLAGS", ""))
        fill(module, self.path, tuple(flags))


def spec_for(name, path):
    spec = importlib.util.spec_from_loader(name, Loader(path), origin=path)
    spec.has_location = True
    return spec
