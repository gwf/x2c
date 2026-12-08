/*  scripts.x -- script statements and generated entry points

   A script unit that defines `main` rejects top-level statements; one that
   does not runs them, in source order, inside a generated `main`. */

/* Retained token runs and the gap whose conditional directives precede the
   next form. `first` is the first statement, distinct from copied directives.
   A negative first index means no statement has been retained. */
static typedef struct ScriptParse {
  Compiler c;
  Array nodes, statements;
  int gap, first;
} ScriptParse;

/* A script unit's `main` is ordinary source the parser reads after the last
   top-level form: this template with the statement runs, in source order,
   in place of `x2c_script_statements`. The statements run in their own
   function, so the `try` that reports an uncaught error leaves their locals
   ordinary. A failed command's status becomes the exit status; any other
   uncaught error exits with 1. */
static String script_main =
%"static int x2c_script(int argc, char **argv, List args) {
  (void) argc, (void) argv, (void) args;
  x2c_script_statements
  return 0;
}
int main(int argc, char **argv) {
  try {
    return x2c_script(argc, argv, Args.from_argv(argc, argv));
  }
  catch %(cmd-fail (command ?command) (status ?status) *): {
    fprintf(stderr, \"%s: command %s failed with status %ld\\n\",
            argv[0], command.repr().str(), status.integer());
    return (int) status.integer();
  }
  catch %(?code *detail): {
    fprintf(stderr, \"%s: %s %s\\n\",
            argv[0], code, detail.repr().str());
    return 1;
  }
}
";

/** Skips a collected script statement, or diagnoses one beside `main`.
    Called after top-level directives establish source visibility.
*/
int Compiler.skip_collected_script_statement(Compiler c) {
  if (!c.script) return 0;
  if (!c.script.defines_main && c.script_statement_starts()) {
    _skip_script_statement(c);
    return 1;
  }
  _reject_statement(c);
  return 0;
}

// script statements and generated entry points

/* Moves past one run of a script unit's statement tokens, through a `;` or
   a closing `}` outside every bracket. A statement that ends early this
   way leaves its remainder as the next run, and runs are rejoined in order.
*/
static void _skip_script_statement(Compiler c) {
  for (int depth = 0; c.peek(0) != <eof>;) {
    Symbol type = c.peek(0);
    depth += type.group_step();
    c.next();
    if (depth <= 0 && (type == <;> || type == <"}">)) return;
  }
}

/* A script unit either defines `main` or runs its top-level statements, so
   a statement beside `main` is the one form it rejects. */
static void _reject_statement(Compiler c) {
  if (c.script && c.script.defines_main && c.script_statement_executes())
    $fail.compiler_script_main(c, c.token);
}

/* File-scope forms establish effects before the retained statements parse.
   A macro may define main where the initial token scan saw none. Report that
   conflict outside recovery, as for the original script's entry point. */
module void _parse_script(Compiler c, Array nodes) {
  ScriptParse p = {.c = c, .nodes = nodes, .statements = [], .first = -1};
  Token conflict = NULL;
  with (c.recovery_depth = c.recovery_depth + 1) {
    _append_preproc(c, nodes);
    while (c.peek(0) != <eof>) if (!_script_form(p)) break;
    if (p.first >= 0) {
      Token tokens = c.tokenizer.tokens;
      if ("main" in c.fn_defs) conflict = tokens + p.first;
      else {
        _push_conditionals(c, p.statements, p.gap, c.token - tokens);
        _append_script_main(c, p.statements);
        _parse_forms(c, nodes);
      }
    }
  }
  if (conflict) {
    c.token = conflict;
    $fail.compiler_script_main(c, c.token);
  }
}

// Script policy selects retained statements; ordinary parsing owns grammar.
static int _script_form(ScriptParse &p) {
  Compiler c = p.c;
  Token start = c.token, tokens = c.tokenizer.tokens;
  int begin = start - tokens, braces = c.braces.len();
  try {
    if (!c.script.defines_main) {
      _push_conditionals(c, p.statements, p.gap, begin);
      if (c.script_statement_starts()) _hoist(p, begin, tokens);
      else _top_level(c, p.nodes);
    }
    else {
      _reject_statement(c);
      _top_level(c, p.nodes);
    }
    p.gap = _end_index(c, tokens);
    _append_preproc(c, p.nodes);
    _debug_tokens(start, c.token);
  }
  catch %(malformed (category ?category) *): {
    (void) category;
    if (!_recover_form(c, start, braces)) return 0;
    p.gap = _end_index(c, c.tokenizer.tokens);
    _append_preproc(c, p.nodes);
    return c.peek(0) != <eof>;
  }
  return 1;
}

static void _hoist(ScriptParse &p, int begin, Token tokens) {
  _skip_script_statement(p.c);
  p.statements.push(begin);
  p.statements.push(_end_index(p.c, tokens));
  if (p.first < 0) p.first = begin;
}

/* A file-scope conditional directive also governs the statements it
   surrounds, so a copy of each joins the statement runs in source order and
   the script body keeps the file's conditional structure. */
static void _push_conditionals(
  Compiler c, Array statements, int first, int end) {
  Token tokens = c.tokenizer.tokens;
  for (int i = first; i < end; i++) {
    Token token = tokens + i;
    if (token.type != <preproc> ||
        !Compiler.preproc_conditional_kind(token.text))
      continue;
    statements.push(i);
    statements.push(i + 1);
  }
}

/* Replaces the token stream with a copy that ends in the script's `main`.
   The copy keeps every consumed token at its index, so recorded token
   indices stay valid, and drops the trivia already read before end of file.
   `statements` holds each run's first and past-the-end token index. */
static void _append_script_main(Compiler c, Array statements) {
  Token tokens = c.tokenizer.tokens, eof = c.token;
  long kept = _end_index(c, tokens);
  Token first = tokens + statements[0].integer();
  Bytes stream = Bytes.new(sizeof(struct Token));
  stream = stream.append(tokens, kept);
  Tokenizer template = Tokenizer.new(script_main, <x2c>);
  template.scan();
  _retag_keywords(template);
  for (Token token = template.tokens; token.type != <eof>; token++) {
    if (token.text == "x2c_script_statements")
      stream = _append_runs(stream, tokens, statements);
    else stream = _append_placed(stream, token, first);
  }
  stream = stream.append(eof, 1);
  c.tokenizer.tokens = stream;
  c.token = Token.skip_trivia((Token) stream + kept);
}

static Bytes _append_runs(Bytes stream, Token tokens, Array statements) {
  for (int i = 0; i < statements.len(); i += 2) {
    long start = statements[i];
    long end = statements[i + 1];
    stream = stream.append(tokens + start, end - start);
  }
  return stream;
}

/* A template token takes the first statement's position with no length, so
   a diagnostic about it names the script without reading past its text. */
static Bytes _append_placed(Bytes stream, Token token, Token first) {
  struct Token placed = *token;
  placed.line = first.line;
  placed.col = first.col;
  placed.pos = first.pos;
  placed.len = 0;
  // The helper binds under a name that no script identifier can spell.
  if (placed.text == "x2c_script") placed.text = "script body";
  return stream.append(&placed, 1);
}

/* File-scope declarations cannot see the script body's locals. This also
   catches an alias's unresolved reference where its use lands in that body.
   Report the cause and the `static` spelling that shares the variable. */
module void _finish_script(Compiler c, List ast) {
  if (c.script.defines_main || c.error_count()) return;
  List helper = c.sym.lookup(%("script body"), NULL);
  if (!helper) return;
  c.set_fact(%(emitted $helper), c.fresh_global());
  Map locals = _script_locals(c, ast, helper);
  if (!locals.len()) return;
  foreach (List node in ast)
    if (node ~= %(function ? (bind (binding ? ?(String function)) ?)
                   (block *items)) &&
        function != "main")
      _check_local_uses(c, items, locals);
}

static Map _script_locals(Compiler c, List ast, List helper) {
  Map locals = {};
  foreach (List node in ast) match (node) {
    case %(function ? (bind (binding ? "main") ?) ?):
      _name_main_locals(c, node);
    case %(function ? (bind (!quote $helper) ?) (block *items)):
      foreach (List item in items)
        if (item ~= %(at ? (declare ? (bindings *bindings))))
          foreach (List binding in bindings)
            if (binding ~= %(!or (bind (binding ? ?(String name)) ?)
                               (op = (bind (binding ? ?(String name)) ?) ?)))
              locals[name] = 1;
  }
  return locals;
}

/* Only the wrapper's parameters and catch variables are compiler-owned.
   The parameters of the script body are available to its statements. */
static void _name_main_locals(Compiler c, List function) {
  Map facts = c.semantic_binding_facts();
  List node;
  $ast.walk(function, node)
    if (node ~= %(binding ? (!or "argc" "argv" "command" "status" "code"
                                "detail")) && !(%(emitted $node) in facts))
      c.set_fact(%(emitted $node), c.fresh_local());
}

static void _check_local_uses(Compiler c, List items, Map locals) {
  Map facts = c.semantic_binding_facts();
  foreach (List item in items)
    if (item ~= %(at ?origin ?statement)) {
      List node;
      $ast.walk(statement, node)
        if (node ~= %(expr ? (ident ?binding))) {
          String name = Ast.binding_spelling(binding);
          if (!(name in locals) || %(type $binding) in facts) continue;
          c.origin = origin;
          $fail.compiler_script_local(c, NULL, name);
        }
    }
}
