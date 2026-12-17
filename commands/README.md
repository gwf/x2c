# External commands

Each directory here is an ordinary x2c program that the driver runs as
`x2c <name>`. [manifest.txt](manifest.txt) lists every command as
`name|maturity|summary`. `make commands` builds all of them into
`builds/0/libexec`; an install includes only the `shipped` ones.

The shipped commands are [bind](bind/README.md), [build](build/),
[graph](graph/README.md), [lint](lint/README.md), [lsp](lsp/README.md),
[new](new/README.md), [package](package/README.md), [repl](repl/README.md),
[test](test/), [update](update/), and [web](web/).

The [command-line reference](../docs/src/reference/cli.md#commands)
describes what users see. Each command keeps its tests in `<name>/tests/`.
