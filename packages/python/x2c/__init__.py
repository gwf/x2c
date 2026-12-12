"""Import x2c source files as Python modules.

With this package installed, `import name` finds `name.x` on `sys.path`,
compiles it once, and returns a module whose functions are the public
functions of that file. An x2c Error arrives as `x2c.Error`.
"""
import _x2c_hook  # noqa: F401  (the finder, when x2c.pth did not run)

from ._values import Error, Record, Symbol
from ._build import BuildError

__all__ = ["BuildError", "Error", "Function", "Handle", "Record", "Symbol",
           "cache_dir", "load", "refused"]
__version__ = "0.1.0"


def load(path, name=None, flags=()):
    """Returns the module for the x2c source file at `path`.

    `flags` are extra `x2c build` arguments, such as `("--package",
    "sqlite")`. The module is not entered in `sys.modules`.
    """
    from . import _loader
    return _loader.load(path, name, tuple(flags))


def refused(module):
    """Returns `{function: reason}` for what `module` could not bind."""
    return dict(getattr(module, "__x2c_refused__", {}))


def cache_dir():
    """Returns the directory that holds compiled module images."""
    from . import _build
    return _build.cache_dir()


def __getattr__(name):
    if name in ("Function", "Handle"):
        from . import _loader
        return getattr(_loader.core(), name)
    raise AttributeError(f"module 'x2c' has no attribute {name!r}")
