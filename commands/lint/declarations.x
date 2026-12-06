#pragma indent
/*  declarations.x -- rules over the declarations the compiler parsed

    A unit's top-level forms, their token spans, and its function
    definitions come from the compiler's parse of the unit, so a declaration
    is what the parser read, never a pattern in the text. The compiler's
    tokens may be expanded; physical source offsets map each written
    function back into the raw tokens `Lint` scanned. A module unit holds
    several files, so each file's rules keep only the forms in that file.
*/
#include "generate/generate.x"
#include "lint.x"
#include <ctype.h>
#include <string.h>

static const SymbolSet qualifier_words =
  %<const volatile restrict register struct union enum>

/* The line, in the linted file, of the first `(` among the compiler's
   tokens `start` to `end`. Returns 0 for a declaration in another file,
   for a macro invocation, whose declarations are generated, and for a
   `meta` declaration, which declares a compile-time operation. */
static int _prototype_line(Lint l, Compiler c, int start, int end):
  struct Token *tokens = c.tokenizer.tokens
  while tokens[start].type == <space> || tokens[start].type == <comment>:
    start++
  if tokens[start].text == "meta" || tokens[start].text[0] == '$': return 0
  int at = start
  while at < end && tokens[at].type != <"(">: at++
  return l.unit_line(c, tokens + (at < end ? at : start))

/* Complete-unit collection removes ordinary prototypes. Required separate
   implementation and binding boundaries use explained local allowances;
   runtime co-recursion and shallow collection remain review candidates. */
static void _prototype(Lint l, int line, int defined):
  if defined && lint_under(l.path, "lib"):
    l.add("same-file-forward-declaration", line,
          "retain only for genuine co-recursion or literal shallow "
          "collection")
  else if defined:
    l.add("forward-declaration", line,
          "retain only for a required same-unit binding boundary")
  else if lint_under(l.path, "src"):
    l.add("src-forward-declaration", line,
          "retain only for a required implementation or binding boundary")
  else:
    l.add("runtime-forward-declaration", line,
          "retain only for cross-unit co-recursion or literal shallow "
          "collection")

/* Reports each written function prototype. */
static void _prototypes(Lint l, Compiler c, List ast):
  Map defined = {}, facts = c.semantic_binding_facts()
  foreach List node in ast:
    match node:
      case %(function ? (bind ?binding ?) ?): defined[binding] = 1
  foreach List node in ast:
    Var span
    if !facts.try_get(%(definition-span $node), span): continue
    match node:
      case %(declare ?type (bindings *items)):
        Var (start, end) = span.list()
        int line = _prototype_line(l, c, start.int(), end.int())
        foreach List item in items:
          match item:
            case %(bind ?binding ?):
              List single = %(declare $type (bindings $item))
              if line && single.type_from_ast().is_function():
                _prototype(l, line, binding in defined)

/* Facts about each line of one function that a rename leaves unchanged,
   read from the code that remains once comments and literals are masked:
   the change in `(` and `[` depth, whether a comment touches the line, the
   first code character, whether the code ends a statement, opens a
   continuation, or closes with `)`, and whether the line starts a control
   header. */
static typedef struct Lines:
  int count
  int *delta, *comment, *code, *ends, *opener, *closer, *control
  char *lead
Lines

static inline int _masked(Token t) =>
  t.type == <space> || t.type == <comment> || lint_text(t)

static int *_ints(int n) => xcalloc(n, sizeof(int))

/* Collects the facts of lines `first_line` onward from the tokens `from`
   up to `to`. */
static Lines _lines(Lint l, int from, int to, int first_line):
  int n = l.tokens[to - 1].line - first_line + 1
  Lines lines = {n, _ints(n), _ints(n), _ints(n), _ints(n), _ints(n),
                 _ints(n), _ints(n), xcalloc(n, 1)}
  for (int at = from; at < to; at++):
    Token t = l.at(at)
    int line = t.line - first_line
    if t.type == <comment>:
      int end = l.end_line(at) - first_line
      for (; line <= end && line < n; line++):
        lines.comment[line] = 1
      continue
    if _masked(t): continue
    if lint_opens(t) && strchr("([", t.text[t.len - 1]): lines.delta[line]++
    if t.type == <")"> || t.type == <"]">: lines.delta[line]--
    if !lines.code[line]:
      int next = l.next(at)
      lines.lead[line] = t.text[0]
      lines.control[line] = lint_control(t) ||
        t.text == "else" && next < to && lint_control(l.at(next))
    lines.code[line] = 1
    lines.ends[line] = strchr(";{}:", t.text[t.len - 1]) != NULL
    lines.closer[line] = t.type == <")">
    lines.opener[line] = t.text == "else" ||
      strchr("([=", t.text[t.len - 1]) != NULL ||
      t.text == ">" && l.tokens[at - 1].text == "="
  return lines

static String _join(String left, String right):
  int n = left.len()
  if n && (left[n - 1] == '(' || left[n - 1] == '['): return left + right
  return %"$left $right"

/* The number of lines that `text[start, stop)` takes when each line joins
   its predecessor wherever the result stays within 79 columns. A line that
   opens a call, an expression body, an assignment, or a control body joins
   its successor only when that completes the statement. */
static int _rejoined(Lines lines, Array text, int start, int stop):
  String first = text[start], whole = first.strip()
  int indent = first.len() - first.lstrip().len()
  for (int at = start + 1; at < stop; at++):
    String line = text[at]
    whole = _join(whole, line.strip())
  if indent + whole.len() <= 79: return 1
  String previous = first.rstrip()
  int result = 1, depth = 0, control = lines.control[start]
  int opener = lines.opener[start], closer = lines.closer[start]
  for (int at = start + 1; at < stop; at++):
    String line = text[at]
    depth += lines.delta[at - 1]
    int head = control && !depth && closer
    String joined = _join(previous, line.strip())
    if joined.len() <= 79 && !(head && result > 1) &&
       (at == stop - 1 || !(head || opener)):
      previous = joined
      if !lines.code[at]: continue
    else:
      previous = line.rstrip()
      result++
    opener = lines.opener[at]
    closer = lines.closer[at]
  return result

/* The lines saved when the text `before` becomes `after`: each wrapped
   statement without a comment is rejoined both ways. */
static int _saved(Lines lines, Array before, Array after):
  int saved = 0, start = 0, depth = 0
  for (int at = 0; at < lines.count; at++):
    depth += lines.delta[at]
    int open = lines.code[at] && lines.lead[at] != '#' && !lines.ends[at]
    if depth > 0 || open: continue
    int clean = at > start
    for (int line = start; clean && line <= at; line++):
      if lines.comment[line]: clean = 0
      if line > start && strchr(")]}#", lines.lead[line]): clean = 0
    if clean:
      int shrink = _rejoined(lines, before, start, at + 1) -
                   _rejoined(lines, after, start, at + 1)
      if shrink > 0: saved += shrink
    start = at + 1
    depth = 0
  return saved

/* Whether the token at `at` refers to the variable `name`: an identifier
   that is not a member name, in code or unquoted in a Lisp form. */
static int _reference(Lint l, int at, String name):
  Token t = l.at(at)
  if t.type != <ident> || t.text != name: return 0
  String before = at ? l.tokens[at - 1].text : NULL
  if l.quoted[at]: return before == "$" || before == "@"
  return before != "." && before != "->"

static int _referenced(Lint l, int from, int to, String name):
  for (int at = from; at < to; at++):
    if _reference(l, at, name): return 1
  return 0

/* The identifier words of each parameter between `open` and `close`,
   without qualifiers. */
static List _parameter_words(Lint l, int open, int close):
  Array parameters = [], words = []
  int depth = 0
  for (int at = open + 1; at < close; at++):
    Token t = l.at(at)
    if !depth && t.type == <",">:
      parameters.push(words.list_free())
      words = []
      continue
    if lint_opens(t): depth++
    else if lint_closes(t): depth--
    if lint_word(t) && !qualifier_words.contains(t.type):
      words.push(t.text)
  parameters.push(words.list_free())
  return parameters.list_free()

/* The subject's short name: the first letter of `owner`, lower case,
   repeated until no reference among the tokens `from` to `to` uses it. */
static String _short_name(Lint l, String owner, int from, int to):
  char letter = 0
  for (char *ch = owner; !letter && *ch; ch++):
    if isalpha((unsigned char) *ch): letter = tolower((unsigned char) *ch)
  int length = 1
  while _referenced(l, from, to, String.new_fill(letter, length)): length++
  return String.new_fill(letter, length)

/* Reports a method definition `Owner.member(Owner name, ...)` whose subject
   parameter would save lines under the style guide's short name. The
   declarator is the tokens `start` to `body`, and the definition ends
   before `end`. A symmetric operation, whose other parameters include an
   `Owner`, has no subject. */
static void _subject(Lint l, int start, int body, int end):
  int open = start
  while open < body && l.tokens[open].type != <"(">: open++
  if open >= body || open < 3 || l.tokens[open - 2].type != <"."> ||
     l.tokens[open - 1].type != <ident> || l.tokens[open - 3].type != <ident>:
    return
  String owner = l.tokens[open - 3].text
  List parameters = _parameter_words(l, open, l.partner[open])
  List subject = parameters.car()
  if subject.len() != 2 || subject.car().string() != owner: return
  foreach List other in parameters.cdr():
    if other && other.car().string() == owner: return
  String old = subject.cadr()
  int from = l.first[l.tokens[open].line]
  String name = _short_name(l, owner, from, end)
  if old == String.new_fill(name[0], old.len()): return
  int line_start = l.tokens[from].pos - (l.tokens[from].col - 1)
  int stop = l.tokens[end - 1].pos + l.tokens[end - 1].len
  String before = String.new_len(l.text + line_start, stop - line_start)
  Buffer after = auto Buffer.new()
  after.write_len(l.text + line_start, l.tokens[from].pos - line_start)
  for (int at = from; at < end; at++):
    Token t = l.at(at)
    if _reference(l, at, old): after.write(name)
    else: after.write_len(l.text + t.pos, t.len)
  Lines lines = _lines(l, from, end, l.tokens[from].line)
  int saved = _saved(lines, before.split("\n"), after.str().split("\n"))
  if saved <= 0: return
  String plural = saved > 1 ? "s" : ""
  l.add("subject-parameter-name", l.tokens[open].line,
        %"name the $owner subject $name to save $saved line$plural " +
        %"(found $old)")

/* The bindings the functions of `ast` declare as plain values: locals and
   parameters without pointer or array modifiers, which callers own. */
static Map _plain_locals(List ast):
  Map locals = {}
  foreach List node in ast:
    match node:
      case %(function *):
        foreach List hit in node.search(%(bind (binding ?id ?) ())):
          locals[hit.assoc(<?id>)] = 1
  return locals

/* Whether the body uses the pointer parameter `p` only through `*p` and
   `p->field`, so it never tests, stores, indexes, or passes the address. */
static int _alias_uses(List body, Var p):
  int uses = body.search(%(ident (binding $p ?))).len()
  int through =
    body.search(%(op (!quote *) (expr ? (ident (binding $p ?))))).len() +
    body.search(%(op -> (expr ? (ident (binding $p ?))) ?)).len()
  return uses && uses == through

/* Whether argument `index` of every call is `&v` for a caller's plain
   variable `v`. */
static int _alias_arguments(List calls, int index, Map locals):
  foreach List call in calls:
    List args = call.assoc(<*args>)
    Var argument = args[index]
    match argument:
      case %(expr ? (op & (expr ? (ident (binding ?v ?))))):
        if !(v in locals): return 0
      default:
        return 0
  return 1

/* Reports a `T *p` parameter of a static function that `&` of one caller
   variable always supplies and that the body only dereferences. Buffers
   (`char` and `void` pointees), functions used other than by a direct call,
   and functions other units can call keep their pointer spelling. */
static void _reference_parameters(Lint l, Compiler c, List ast, List rows):
  Map locals = _plain_locals(ast), lines = {}
  foreach List row in rows:
    match row:
      case %(function ?name ? ? ? ?(int line) *):
        line = l.text_line(c, line)
        if line: lines[name] = line
  foreach List node in ast:
    match node:
      case %(function ?modifiers
             (bind (binding ?fn ?function) ((fnmod (params *params))))
             ?body):
        if !(<static> in modifiers) || !(function in lines): continue
        List calls = ast.search(%(call (expr ? (ident (binding $fn ?)))
                                        (args *args)))
        if !calls || ast.search(%(ident (binding $fn ?))).len() != calls.len():
          continue
        int index = 0
        foreach List param in params:
          match param:
            case %(param ?type (bind (binding ?p ?name) (*))):
              if !(<char> in type) && !(<void> in type) &&
                 _alias_uses(body, p) &&
                 _alias_arguments(calls, index, locals):
                l.add("reference-parameter", lines[function].int(),
                      %"`$name` aliases one caller variable; declare it " +
                      "as a `&` reference parameter")
          index++

/* Origin anchors locate declarations, including all comma-separated binders
   and for-loop initializers. A declaration's type and initializer are not
   traversed as new declarations. */
static void _saved_bindings(Lint l, Compiler c, List node, int line):
  match node:
    case %(at ?origin ?child):
      List location = c.origin_location(origin.int())
      if location: line = location.assoc(<line>).int()
      _saved_bindings(l, c, child, line)
      return
    case %((!or declare decl) ? (bindings *items)):
      foreach List item in items:
        match item:
          case %(op = ?left ?): item = left
        match item:
          case %(bind (binding ? ?name) ?):
            String word = name
            if word.startswith("old_", "saved_", "previous_"):
              l.add("saved-local", line,
                    %"review $word as a scoped override")
      return
    case %(typedef *): return
  foreach Var child in node:
    if child is <list>: _saved_bindings(l, c, child, line)

static void _saved_locals(Lint l, Compiler c, List ast, List rows):
  Map lines = {}
  foreach List row in rows:
    match row:
      case %(function ?name ? ? ? ?(int line) ? ? source *):
        line = l.text_line(c, line)
        if line: lines[name] = line
  foreach List node in ast:
    match node:
      case %(function ? (bind (binding ? ?name) ?) ?body):
        if name in lines: _saved_bindings(l, c, body, lines[name].int())

/* Bound references include calls and function values. Source spans keep
   corpus spelling guards outside the authored definition. */
static void _unused_statics(Lint l, Compiler c, List ast, List rows):
  Map referenced = {}, absent = {}
  Ast.collect_binding_references(ast, referenced)
  foreach List node in ast:
    match node:
      case %(function ?modifiers (bind (binding ?id ?name) ?) ?):
        if <static> in modifiers && !(id in referenced):
          absent[name] = c.emitted_binding_name(%(binding $id $name))
  foreach List row in rows:
    match row:
      case %(function ?name ?display ? ? ?(int line) ? ? source
             (?(int start) ?) (? ?(int end) *)):
        if name in absent:
          if start < 0 || end <= start || end >= c.tokenizer.tokens.len():
            continue
          // A definition lies in one file of the unit.
          struct Token *tokens = c.tokenizer.tokens
          int first = l.unit_line(c, tokens + start)
          if !first: continue
          int last = l.unit_line(c, tokens + end - 1)
          line = l.text_line(c, line)
          l.unused.push($(name, display, absent[name], line, first, last))

/* A compiler token boundary in this file's raw stream. The last boundary
   follows the token, so a module member's last byte maps in that member. */
static int _source_index(Lint l, Compiler c, int index, int after):
  if index < 0 || index >= c.tokenizer.tokens.len(): return -1
  struct Token *tokens = c.tokenizer.tokens
  Token token = tokens + index
  if !token.len: return -1
  int position = token.pos + (after ? token.len - 1 : 0), offset
  String path = lint_source_position(c, position, offset)
  if path != Path.resolved_absolute(l.path):
    return -1
  offset += after
  if offset < 0 || offset > l.text.len(): return -1
  int low = 0, high = l.count
  while low < high:
    int middle = low + (high - low) / 2
    if l.tokens[middle].pos < offset: low = middle + 1
    else: high = middle
  if low == l.count: return after && offset == l.text.len() ? low : -1
  return l.tokens[low].pos == offset ? low : -1

/* Generated bodies have no matching written opening token. Other C macro
   expansions can change token counts before a function or inside it. */
static int _written_function(
  Lint l, Compiler c, int &start, int &body, int &end):
  int first = _source_index(l, c, start, 0)
  int opening = _source_index(l, c, body, 0)
  int stop = _source_index(l, c, end - 1, 1)
  if first < 0 || opening < first || stop <= opening: return 0
  struct Token *tokens = c.tokenizer.tokens
  if l.tokens[opening].text != tokens[body].text: return 0
  start = first, body = opening, end = stop
  return 1

/** Runs the rules that read the compiler's parse of the unit: `ast`, its
    `Compiler.definition_rows` `rows`, and the facts `c` recorded while
    parsing it.
*/
void Lint.declaration_rules(Lint l, Compiler c, List ast, List rows):
  _prototypes(l, c, ast)
  if "saved-local" in l.selected: _saved_locals(l, c, ast, rows)
  if "uncalled-static-function" in l.selected:
    _unused_statics(l, c, ast, rows)
  if "reference-parameter" in l.selected:
    _reference_parameters(l, c, ast, rows)
  foreach List row in rows:
    match row:
      case %(function ? ?name ? ? ? ? ? source (?(int start) ?(int body))
             (? ?(int end) *)):
        if l.layout || !_written_function(l, c, start, body, end): continue
        l.functions.push($(name, start, body, end))
        if "subject-parameter-name" in l.selected:
          _subject(l, start, body, end)

#include "idioms.x"

/** Checks declaration and member idioms against the existing parse. */
void Lint.check_parsed(Lint l, Compiler c, List ast, List rows):
  l.declaration_rules(c, ast, rows)
  l.member_arrows(c, ast)
