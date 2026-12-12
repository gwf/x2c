"""Lets `import name` find `name.x`. Loaded at startup from x2c.pth.

The finder runs after Python's own, so a Python module of the same name
wins. Nothing of x2c is imported until a `.x` file is found.
"""
import os
import sys


class X2cFinder:
    @staticmethod
    def find_spec(name, path=None, target=None):
        file = name.rpartition(".")[2] + ".x"
        for entry in sys.path if path is None else path:
            if not isinstance(entry, str):
                continue
            folder = entry or os.getcwd()
            if not os.path.isfile(os.path.join(folder, file)):
                continue
            # A file system that ignores case must not match `Name.x`.
            if file not in os.listdir(folder):
                continue
            from x2c._loader import spec_for
            return spec_for(name, os.path.join(folder, file))
        return None

    @staticmethod
    def invalidate_caches():
        pass


if not any(getattr(finder, "__name__", "") == "X2cFinder"
           for finder in sys.meta_path):
    sys.meta_path.append(X2cFinder)
