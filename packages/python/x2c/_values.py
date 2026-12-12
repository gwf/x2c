"""The Python classes x2c values arrive as."""


class Symbol(str):
    """An x2c symbol such as `<bad-arg>`. It equals the `str` it spells."""
    __slots__ = ()

    def __repr__(self):
        return f"<{self}>"


class Record(dict):
    """A by-value x2c record. Fields are keys and also attributes."""
    __slots__ = ()

    def __getattr__(self, name):
        try:
            return self[name]
        except KeyError:
            raise AttributeError(name) from None

    def __setattr__(self, name, value):
        self[name] = value


class Error(Exception):
    """An x2c Error that reached Python.

    `cause` is the Error's cause symbol and `detail` its fields, each a
    tuple that starts with the field's name.
    """

    def __init__(self, cause, detail=()):
        super().__init__(cause, detail)
        self.cause = cause
        self.detail = detail

    @property
    def fields(self):
        """`detail` as a dict from field name to field value."""
        out = {}
        for item in self.detail:
            if isinstance(item, tuple) and item and isinstance(item[0], str):
                out[str(item[0])] = item[1] if len(item) == 2 else item[1:]
        return out

    def __str__(self):
        if not self.detail:
            return repr(self.cause)
        parts = []
        for item in self.detail:
            if isinstance(item, tuple) and len(item) == 2:
                parts.append(f"{item[0]}={item[1]!r}")
            else:
                parts.append(repr(item))
        return f"{self.cause!r} " + " ".join(parts)


# Tracebacks and pickles name these classes where users import them.
for _public in (Symbol, Record, Error):
    _public.__module__ = "x2c"
del _public
