from typing import Callable

class Handle:
    """A value x2c owns. It stays valid while Python holds it."""

class Function:
    """An x2c function."""
    __name__: str
    __qualname__: str
    __module__: str
    __doc__: str | None
    def __call__(self, *arguments: object) -> object: ...

def configure(error: type, symbol: type, record: type, /) -> None: ...
def load(
    path: str, plans: dict[str, tuple[str, ...]], /
) -> tuple[dict[str, Function], dict[str, str]]: ...
def classify(
    signature: tuple[object, ...], crossings: tuple[str, ...],
    records: object, /
) -> str | None: ...
