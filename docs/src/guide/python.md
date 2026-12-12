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

Python compiles each source file on first import. Put `cc` on `PATH` or set
`CC` to the C compiler you want to use. If no compiler is available, the
import raises `ImportError` and explains why.

The bridge caches the compiled image in `~/.cache/x2c/python` unless you set
`X2C_PYTHON_CACHE` to another directory. It rebuilds the image when the
source file or any file it includes changes.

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

When an x2c function returns a typed numeric array such as `ArrayDbl`,
Python receives a writable `memoryview`. If the function allocates a large
array and returns it directly, the view takes ownership of the array's
storage. In all other cases, the bridge copies the data.

When you pass an array to x2c, the bridge always makes a copy. Supply a list
of numbers or a buffer with the same element type, such as
`array.array("d")`.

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

When you pass a handle to another function, the call uses the handle's
storage. The object can therefore keep the values you pass in. Python
releases that storage as a group when it drops the handle.

If a method allocates memory on every call, those allocations can accumulate
for the life of the handle. Release large temporaries inside the x2c
function with `auto` or a nested region, as described in [Scopes and
Lifetime](memory.md).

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

If Python cannot represent a function's parameter or result types, the
bridge omits that function and imports the rest of the file. Call
`x2c.refused(shop)` to list the omitted functions and the reason for each
omission.

Unsupported parameters include references, variadic and named rest
parameters, mutable `char *`, function pointers, and `MapSubInt`. The bridge
also omits functions that use a type without a `Var` conversion or a record
whose fields lack a map conversion. To call one of these functions from
Python, write a wrapper with supported types.
