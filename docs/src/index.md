# The x2c Book

x2c adds dynamic values, collections, and compile-time programming to C. It
translates your program to C, so you can use your usual native tools. We
wrote both the compiler and the runtime in x2c.

If you already write C, start with a program you know. Keep its data layout,
expressions, headers, and libraries. Try an array that grows as you add
elements, or use a macro to generate a family of functions.

This book is a guide to writing x2c programs and a specification of the
language and library. To get started, [install a native
compiler](guide/installation.md).

Keep the [cheatsheet](../cheatsheet/) ([PDF](../x2c-cheatsheet.pdf)) nearby, or
[download the complete book (PDF)](../x2c-book.pdf) for offline reading.

## What x2c adds

Here are some of the names you'll encounter in the examples.

- `Var` holds values and pointers with runtime type information, alongside
  ordinary static types.
- `String` provides immutable text with interpolation. Immutable `List`
  values share structure and support mapping, filtering, and folding.
  Mutable `Array` and `Map` containers grow automatically and store `Var`s.
  Instantiate typed arrays, maps, or sets with `$array.of`, `$map.of`,
  or `$set.of`.
- `Symbol` provides compact named values without declaring an enum.
  `SymbolSet` gives those names an explicit order and indexing.
- `Iter` composes traversal operations, and `foreach` visits collections
  and `File` contents.
- `protocol` defines interfaces that concrete types explicitly adopt.
  Namespaced methods, inherited typedef methods, delegation, and static or
  dynamic dispatch let types share behavior while retaining C layouts.
- `Func` holds callable functions and capturing lambdas. Expression-bodied
  functions, dot methods, and call chains are also available.
- `Scope` and `Context` manage allocation lifetimes and isolated runtime
  state without garbage collection. Pools give immutable values nested
  lifetimes. Use [arenas](guide/memory.md) to release small allocations
  together. The [region checker](guide/regions.md) diagnoses values that
  can outlive their storage.
- `match` selects the first matching case for structured `List` data and
  exposes named captures as local variables.
- `Thread` runs work on native threads and returns results through `join`.
  `Mutex` coordinates access to shared mutable data. `Channel` passes values
  between threads or `Task`s, which run cooperatively on one thread.
- `Error` carries structured failures. `try`, `catch`, and `raise` handle
  them. `finally` and `defer` run cleanup when control leaves a block.
- `macro` expands to parsed source at compile time. Names that a macro
  template declares stay private to each expansion. `Type`
  holes specialize code for concrete types, including typed collections.
  `Decorator` macros transform the expression or source item that follows.
  The optional [autodiff package](guide/autodiff.md) uses them to
  generate dual-number types from a `Type` hole and forward- and
  reverse-mode derivative functions with decorators.
- `import` brings packages into a local namespace, including wrapped C
  libraries and their x2c and Lisp bindings. Use typed handles to
  [wrap a C library](guide/wrapping-c-libraries.md), or call functions by
  name from [native modules](guide/native-modules.md).
- Use `Lisp` to evaluate a configuration file or a domain-specific language
  at run time. Write compile-time code in ordinary x2c.

The [command-line toolchain](reference/cli.md#commands) includes eleven
commands. Start a project with `new`, then use `build` and `test`. Try
expressions in `repl`, inspect code with `graph` and `lint`, or connect your
editor to `lsp`. Use `bind` and `package` to work with C libraries and
packages. To install a newer compiler release, run `x2c update`. Use `web`
to build, package, host, and preview web applications.

## Reading the book

If you've written a tagged union by hand, look at `Var` first. If you've
written the same loop to visit a dozen different containers, start with
`foreach`.

- The [language guide](guide/from-c.md) shows how to use x2c and when its
  features help.
- The [language reference](reference/language.md) states exact syntax and
  semantics.
- The [standard library](library/overview.md) describes the available modules
  and links to their API reference, generated from the source.
- [Compiler architecture](internals/architecture.md) explains the self-hosting
  implementation for readers who want to study or modify it.

The book describes implemented behavior. Its x2c samples compile with the
current compiler. Samples with expected output produce the output shown.

### Running the samples

Some examples omit setup code. Expand the code block to see any hidden lines
before you copy the example.

If the example contains only statements, put them inside `int main(void) {
... return 0; }` and run `x2c run file.x`. You can also start the file with
`#!/usr/bin/env -S x2c script` and run the statements directly with `x2c
script file.x`. See [scripting](guide/scripting.md) and [Run a
script](reference/cli.md#run-a-script).
