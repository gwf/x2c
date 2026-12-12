# Call x2c from Python

The `x2c` Python package imports an x2c source file as a Python module.
Install the wheel, save ordinary x2c in `shop.x`, and run `import shop`.
The source needs no binding code and does not mention Python.

```x2c
#include "substring-map.x"
#include "typed-map.x"

/** One line of an order. */
typedef struct Line { String item; int count; double price; } Line;

/** Returns what one order line costs. */
double cost(Line line) => line.count * line.price;

/** Returns `price` after `discount`, a fraction from 0 to 1. */
double discounted(double price, double discount) {
  if (discount < 0 || discount > 1)
    raise %(bad-arg (operation "discounted") (discount $discount));
  return price * (1 - discount);
}

/** Returns how often each word of `text` occurs. */
MapSubInt word_counts(String text) {
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in text) counts.increment(word);
  return counts;
}
```

Python finds `shop.x` on `sys.path`, compiles it once, and calls its
public functions. A doc comment becomes the function's docstring.

```python
>>> import shop
>>> shop.cost({"item": "tea", "count": 3, "price": 4.5})
13.5
>>> shop.word_counts("to be or not to be")
{'to': 2, 'be': 2, 'or': 1, 'not': 1}
>>> shop.discounted(10.0, 1.5)
Traceback (most recent call last):
  ...
x2c.Error: <bad-arg> operation='discounted' discount=1.5
```

The complete example is in `examples/apps/python-import/`.

## Install the package

The wheel holds the x2c compiler, the runtime, its headers, the bridge,
and type stubs. It supports CPython 3.12 and later on macOS arm64 and
Linux x86-64. From a checkout, `make python-wheel` writes it to
`packages/python/builds/dist/`.

```sh
python3 -m pip install packages/python/builds/dist/x2c-*.whl
```

The first import of a source file compiles it, so the machine needs a C
compiler: `cc` on `PATH`, or the program that `CC` names. Without one the
import raises `ImportError` with a message that says so. The compiled
image is cached under `~/.cache/x2c/python`, or the directory that
`X2C_PYTHON_CACHE` names, and is rebuilt when the source or a file it
includes changes.

A Python module of the same name wins over an `.x` file. `x2c.load(path)`
loads a source file by path without `sys.path`.
`python3 -m x2c build shop.x` compiles ahead of time, and
`python3 -m x2c stubs shop.x` writes `shop.pyi` for a type checker.

## How values cross

Arguments and results are converted by the declared x2c types. A value
is copied unless the table says otherwise.

| x2c | Python |
| --- | --- |
| integer types | `int`; a value outside the type raises `OverflowError` |
| `bool` | `bool` |
| `double`, `float` | `float` |
| `String`, `const char *`, `Substr`, `Path` | `str` |
| `Symbol` | `x2c.Symbol`, a `str` that prints as `<name>` |
| `List` | `tuple` as a result; `list` or `tuple` as an argument |
| `Array` | `list` as a result; `list` or `tuple` as an argument |
| `Map` and typed maps | `dict` |
| `Bytes`, a `Block` of bytes | `bytes`; any buffer as an argument |
| typed numeric arrays | `memoryview`; see below |
| `ArrayString` | `list` of `str` |
| a record passed by value | `x2c.Record`, a `dict` with attributes |
| `Func` | a callable in both directions |
| `Var` | any value above, chosen by the value |
| a class or other pointer | `x2c.Handle`; a null result is `None` |
| `void` | `None` |

A numeric typed array such as `ArrayDbl` returns as a writable
`memoryview`. When the function itself returns a large array that the call
allocated, the view takes over its x2c storage. Any other array is copied.
As an argument it takes a list of numbers or any buffer of the same element
type, such as `array.array("d")`, and copies it.

A record type needs no declaration beyond its `struct`. The package
derives its map conversion as
[Deriving Record Mappings](deriving-records.md) describes. Python passes a
`dict` with every field and receives an `x2c.Record`.

A `String` cannot hold a NUL character, so a `str` that contains one
raises `ValueError`. Bytes that are not UTF-8 arrive as surrogate escapes
and return unchanged. Python's `True` and `False` arrive in a `Var` as 1
and 0.

Methods keep their type's name: `Cart Cart.new(void)` is
`shop.Cart.new()`, and `double Cart.add(Cart cart, Line line)` is
`shop.Cart.add(cart, line)`.

## Errors

An x2c Error that leaves a function arrives as `x2c.Error`. Its `cause`
is the cause Symbol, `detail` is the tuple of fields, and `fields` is the
same detail as a `dict`.

```python
try:
    shop.discounted(10.0, 1.5)
except x2c.Error as problem:
    print(problem.cause, problem.fields)
```

A wrong argument count, a wrong argument type, or an integer that does
not fit raises `TypeError`, `OverflowError`, or `ValueError` before any
x2c code runs. An exception that a Python callback raises passes through
the x2c function that called it and arrives unchanged. x2c code can
catch it as `<py-error>`.

The bridge checks every argument, so no Python call can pass x2c a value
of the wrong type. It cannot protect against a fault inside the x2c code
itself, such as unbounded recursion or a bad pointer.

## Handles and memory

Each call runs in its own region. Results are copied to Python and the
region is released when the call returns, so repeated calls use constant
memory.

A function that returns a class or another pointer gives Python an
`x2c.Handle`. The storage of that call then stays alive until Python
drops the handle. Two handles are equal when they hold the same object.
A handle whose pointer type has a name is accepted only by parameters of
that type; `void *` accepts any pointer handle.

Later calls that receive a handle run in the handle's storage, so the
object can keep what it is given. That storage is released as a whole
when the handle is dropped. A method that allocates on every call
therefore grows until then. Release large temporary values inside the
x2c function, with `auto` or a nested region, as
[Scopes and Lifetime](memory.md) describes.

A handle that a Python callback receives as an argument is lent for that
call. Using it after the callback returns raises `ReferenceError`.

## Callbacks and threads

A Python callable passes wherever x2c declares a `Func`, and a `Func`
result is callable from Python. Arguments and results cross as `Var`
values.

Calls may come from any Python thread. A call holds the interpreter
lock, so x2c functions do not run in parallel with Python code. A handle
that is in use on one thread raises `<bad-state>` when another thread
calls with it at the same time.

## Functions Python cannot call

A function with a type that has no Python form is left out of the
module, and the rest of the file still imports. `x2c.refused(shop)`
returns each such function with the reason. The reasons are a reference
parameter, a variadic or named rest parameter, a mutable `char *`
parameter, a function pointer parameter, a `MapSubInt` parameter, a type
with no `Var` conversion, and a record whose fields have no map
conversion. Wrap such a function in one whose types cross.
