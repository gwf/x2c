# Syntax Specifications

The token grammar and lexical transition rules describe how the compiler
parses x2c. Maintainers write the specification data in `etc/syntax/` by
hand, so it may lag behind the parser. The compiler is authoritative. The
[language reference](../language.md) defines the meaning and constraints of
each form.

- [Source grammar](grammar.md): EBNF, precedence, contextual decisions, and
  macro extension contracts. The [EBNF file](x2c.ebnf) is the same grammar
  included in that chapter, generated from `etc/syntax/grammar.x`.
- [Lexical specification](lexical.md): byte classes, ordered recognition,
  numeric and escape rules, nested modes, token reclassification, layout,
  and failure behavior.
- [x2c syntax map](../../guide/x2c-syntax-map.md): the additions beyond C11,
  grouped for onboarding and linked to the specification data.

The grammar describes source after tokenization and indentation rewriting.
Parsing also depends on names, types, macro signatures, and preprocessor
state. The grammar marks these dependencies as external recognizers. A
context-free reading of the grammar alone cannot establish that a program is
valid.

The [AST grammar](../../internals/ast-grammar.md) separately documents the
canonical List forms, their fields, and their compiler stages.

[Syntax as data](data.md), under Compiler internals, describes the data
behind these pages and the other sources of syntax rules in the repository.
