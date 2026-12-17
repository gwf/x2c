/*  test-lisp.x -- unit tests for the Lisp runtime */

#include "test-support.x"
#include "lisp-bindings.x"
#include "test-macros.x"
#include "datum.x"
#include "path.x"

// reader - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

static void lisp_read_prefixes_without_session(void) {
  const char *sources[] = {"'x", "`x", ",x", ",@x"};
  const char *names[] = {"quote", "quasiquote", "unquote", "unquote-splicing"};
  for (int i = 0; i < 4; i++) {
    Context inner = Context.open_isolated_named("reader without session");
    unsigned cursor = 0;
    Var value = void;
    EXPECT_INT_EQ(Lisp.read(NULL, String.new(sources[i]), cursor, value),
                  <value>);
    EXPECT_INT_EQ(cursor, strlen(sources[i]));
    List form = value;
    EXPECT_TRUE(form.try_own());
    inner.close();
    EXPECT_TRUE(form.car() == Atom.intern(names[i]));
    EXPECT_STR_EQ(form.cadr().str(), "x");
  }
}

static Var _read1(Lisp lisp, const char *text, Symbol *status) {
  unsigned cursor = 0;
  Var out = void;
  Symbol result = lisp.read(String.new(text), cursor, out);
  if (status) *status = result;
  return out;
}

/* A reader failure transfers, so the cursor, the untouched destination, and
   the reported position are all observed from the catch. */
static void _expect_read_failure(
  Lisp lisp, String source, Symbol expected, unsigned start, int line,
  int column) {
  unsigned cursor = 0;
  Var out = Var.new(<i32>, 777), untouched_out = out;
  Symbol code = 0;
  List detail = NULL;
  try lisp.read(source, cursor, out);
  catch %(incomplete *cause): { code = <incomplete>; detail = cause; }
  catch %(malformed *cause): { code = <malformed>; detail = cause; }
  EXPECT_INT_EQ(code, expected);
  EXPECT_INT_EQ(cursor, start);
  EXPECT_VAR_EQ(out, untouched_out);
  if (!EXPECT_NOT_NULL(detail)) return;
  EXPECT_INT_EQ(Var.integer(detail.assoc(<line>)), line);
  EXPECT_INT_EQ(Var.integer(detail.assoc(<column>)), column);
}

static void lisp_read_integer_value(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "42", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_TRUE(value is <i32>);
  EXPECT_INT_EQ(value.integer(), 42);
  value = _read1(lisp, "-7", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_INT_EQ(value.integer(), -7);
  value = _read1(lisp, "+9", &status);
  EXPECT_INT_EQ(value.integer(), 9);
  lisp.destroy();
}

static void lisp_read_float_value(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "3.5", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_TRUE(value is <f64>);
  EXPECT_TRUE(value == 3.5);
  lisp.destroy();
}

static void lisp_read_string_value(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "\"hi\\nthere\"", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_TRUE(value is <string>);
  EXPECT_STR_EQ(value.string(), "hi\nthere");
  lisp.destroy();
}

static void lisp_read_identifier_representations(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var first = _read1(lisp, "foo-bar!", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_TRUE(first is <symbol>);
  EXPECT_STR_EQ(first.str(), "foo-bar!");
  Var second = _read1(lisp, "foo-bar!", &status);
  EXPECT_TRUE(first == second);
  Var long_name = _read1(lisp, "foo-bar-long", &status);
  EXPECT_TRUE(long_name.is_atom());
  EXPECT_TRUE(long_name is <lsym>);
  Var mixed_case = _read1(lisp, "Foo", &status);
  EXPECT_TRUE(mixed_case.is_atom());
  EXPECT_TRUE(mixed_case is <symbol>);
  Var escaped = _read1(lisp, "foo\\ bar", &status);
  EXPECT_STR_EQ(escaped.str(), "foo bar");
  Var comparison = _read1(lisp, "<=", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_STR_EQ(comparison.str(), "<=");
  lisp.destroy();
}

static void lisp_read_case_sensitive_long_identifiers(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var alpha = _read1(lisp, "VeryLongIdentifierNameAlpha", &status);
  Var beta = _read1(lisp, "VeryLongIdentifierNameBeta", &status);
  Var lower = _read1(lisp, "verylongidentifiernamealpha", &status);
  EXPECT_TRUE(alpha != beta);
  EXPECT_TRUE(alpha != lower);
  EXPECT_STR_EQ(alpha.str(), "VeryLongIdentifierNameAlpha");
  lisp.destroy();
}

static void lisp_read_compact_symbol_literal(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "<sym>", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_TRUE(value is <symbol>);
  EXPECT_VAR_EQ(value, Var.new(<symbol>, <sym>));
  lisp.destroy();
}

static void lisp_read_list_form(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "(add 1 (sub 2 3))", &status);
  EXPECT_INT_EQ(status, <value>);
  if (!EXPECT_TRUE(value is <list>)) return;
  List form = value;
  (Symbol operation, int argument, List inner) = form;
  EXPECT_STR_EQ(operation.str(), "add");
  EXPECT_INT_EQ(argument, 1);
  EXPECT_STR_EQ(inner.car().str(), "sub");
  EXPECT_INT_EQ(form.len(), 3);
  lisp.destroy();
}

static void lisp_read_matches_x2c_list_literal(void) {
  Lisp lisp = Lisp.kernel();
  Var actual = lisp.eval_string(
    "'((enum \"TagId\") (struct (* int)) (op &&) (dim (8)))");
  List expected = %((enum "TagId")
                    (struct (* int)) (op &&) (dim (8)));
  EXPECT_VAR_EQ(actual, expected.var());
  lisp.destroy();
}

static void lisp_read_quote_sugar(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  List form = Var.list(_read1(lisp, "'x", &status));
  if (!EXPECT_NOT_NULL(form)) return;
  (Symbol quote, Symbol quoted_name) = form;
  EXPECT_STR_EQ(quote.str(), "quote");
  EXPECT_STR_EQ(quoted_name.str(), "x");
  form = Var.list(_read1(lisp, "`(a ,b ,@c)", &status));
  if (!EXPECT_NOT_NULL(form)) return;
  (Symbol quasiquote, List body) = form;
  List (unquote, splice) = body.cdr();
  EXPECT_STR_EQ(quasiquote.str(), "quasiquote");
  EXPECT_STR_EQ(unquote.car().str(), "unquote");
  EXPECT_STR_EQ(splice.car().str(), "unquote-splicing");
  lisp.destroy();
}

static void lisp_read_comments_and_whitespace(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  Var value = _read1(lisp, "  // note\n  41", &status);
  EXPECT_INT_EQ(status, <value>);
  EXPECT_INT_EQ(value.integer(), 41);
  value = _read1(lisp, "/* block\n comment */ 43", &status);
  EXPECT_INT_EQ(value.integer(), 43);
  lisp.destroy();
}

static void lisp_read_eof_cases(void) {
  Lisp lisp = Lisp.kernel();
  Symbol status;
  _read1(lisp, "", &status);
  EXPECT_INT_EQ(status, <eof>);
  _read1(lisp, "   // only a comment", &status);
  EXPECT_INT_EQ(status, <eof>);
  unsigned cursor = 2;
  Var untouched = 73;
  EXPECT_INT_EQ(Lisp.read(NULL, NULL, cursor, untouched), <eof>);
  EXPECT_INT_EQ(cursor, 2);
  EXPECT_INT_EQ(Lisp.read(NULL, "42", NULL, untouched), <eof>);
  EXPECT_VAR_EQ(untouched, (Var) 73);
  foreach (String source, %("42" "'x")) {
    cursor = 0;
    EXPECT_INT_EQ(Lisp.read(NULL, source, cursor, NULL), <value>);
    EXPECT_INT_EQ(cursor, source.len());
    EXPECT_INT_EQ(Lisp.read(NULL, source, cursor, untouched), <eof>);
    EXPECT_VAR_EQ(untouched, (Var) 73);
  }
  lisp.destroy();
}

static void lisp_read_incomplete_resets_cursor(void) {
  Lisp lisp = Lisp.kernel();
  _expect_read_failure(lisp, "  (add 1", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "\"open", <incomplete>, 0, 1, 1);
  _expect_read_failure(lisp, "'", <incomplete>, 0, 1, 1);
  lisp.destroy();
}

static void lisp_read_malformed_reports_error(void) {
  Lisp lisp = Lisp.kernel();
  _expect_read_failure(lisp, ")", <malformed>, 0, 1, 1);
  lisp.destroy();
}


static void lisp_read_classifies_lexical_failures(void) {
  Lisp lisp = Lisp.kernel();
  _expect_read_failure(lisp, "  \"open", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  /* open", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  <open", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  <\"\\x", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  <\"\\u12", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  '", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  (a", <incomplete>, 2, 1, 3);
  _expect_read_failure(lisp, "  name\\", <incomplete>, 2, 1, 3);

  _expect_read_failure(lisp, "\n  \"\\z\"", <malformed>, 3, 2, 3);
  char raw[] = {' ', ' ', '"', 'a', '\n', 'b', '"', 0};
  _expect_read_failure(lisp, String.new(raw), <malformed>, 2, 1, 3);
  _expect_read_failure(lisp, "  1e+", <malformed>, 2, 1, 3);
  _expect_read_failure(lisp, "  <>", <malformed>, 2, 1, 3);
  _expect_read_failure(lisp, "  <a b>", <malformed>, 2, 1, 3);
  _expect_read_failure(lisp, "  ) trailing", <malformed>, 2, 1, 3);
  lisp.destroy();
}


static void lisp_read_advances_cursor_across_forms(void) {
  Lisp lisp = Lisp.kernel();
  unsigned cursor = 0;
  Var out = void;
  String source = "1 (a b)\n\"s\"";
  EXPECT_INT_EQ(lisp.read(source, cursor, out), <value>);
  EXPECT_INT_EQ(out.integer(), 1);
  EXPECT_INT_EQ(lisp.read(source, cursor, out), <value>);
  EXPECT_TRUE(out is <list>);
  EXPECT_INT_EQ(lisp.read(source, cursor, out), <value>);
  EXPECT_TRUE(out is <string>);
  EXPECT_INT_EQ(lisp.read(source, cursor, out), <eof>);
  lisp.destroy();
}

// evaluator - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

static Var _ev(Lisp lisp, const char *text) {
  return lisp.eval_string(String.new(text));
}

static Var _ev2(Lisp lisp, const char *left, const char *right) {
  return lisp.eval_string(String.new(left) + String.new(right));
}

static void lisp_canonical_names_outlive_initial_context(void) {
  Context initial_context =
    Context.open_isolated_named("Lisp canonical-name initialization");
  Lisp initial = Lisp.kernel();
  EXPECT_TRUE(_ev(initial, "'(initialized)") is <list>);
  initial.destroy();
  initial_context.close();

  Lisp lisp = Lisp.kernel();
  Var result = _ev(lisp, "`(1 ,@(quote (2 3)))");
  EXPECT_TRUE(result == %(1 2 3));
  lisp.destroy();
}

static Symbol _raised_code(Lisp lisp, const char *text) {
  Symbol code = 0;
  try _ev(lisp, text);
  catch %(bad-arg *): code = <bad-arg>;
  catch %(bad-arity *): code = <bad-arity>;
  catch %(bad-sig *): code = <bad-sig>;
  catch %(bad-state *): code = <bad-state>;
  catch %(call-stack *): code = <call-stack>;
  catch %(interrupt *): code = <interrupt>;
  catch %(bad-types *): code = <bad-types>;
  catch %(malformed *): code = <malformed>;
  catch %(no-symbol *): code = <no-symbol>;
  catch %(not-call *): code = <not-call>;
  catch %(not-found *): code = <not-found>;
  catch %(unbound *): code = <unbound>;
  catch %(void-op *): code = <void-op>;
  return code;
}

static Symbol _raised_code2(Lisp lisp, const char *left, const char *right) {
  String text = String.new(left) + String.new(right);
  return _raised_code(lisp, text);
}

static Var _native_add2(Var a, Var b) {
  return a.binary(<+>, b);
}

static Var _native_identity(Var value) => value;
static Var _native_void(void) => void;

static char order_log[64];

static Var _native_log(Var v) {
  strcat(order_log, v.str());
  return v;
}

$lisp.binding(test_policy, "native-sum")
static int _lisp_bound_sum(int left, int right) {
  return left + right;
}

$lisp.binding(test_policy, "native-pair")
static List _lisp_bound_pair(String label, int value) {
  return $(label, value);
}

static String _lisp_bound_greet(String name) {
  return %"hello $name";
}

static Var _lisp_bound_raise(Var value) {
  raise %(format (value $value));
  return void;
}

static void _install(Lisp lisp, const char *name, FuncAdapter fn, List sig) {
  Func func = Func.new(fn, sig);
  lisp.set_global(String.new(name), Func.var(func));
  Var installed = void;
  EXPECT_TRUE(lisp.try_get(String.new(name), installed));
}

static Lisp _session(void) {
  Lisp lisp = Lisp.kernel();
  _install(lisp, "add", _native_add2,
           %((func (("Var") ("Var"))) "Var"));
  _install(lisp, "log!", _native_log,
           %((func (("Var"))) "Var"));
  return lisp;
}

static Lisp _boot_session(void) {
  Lisp lisp = Lisp.kernel();
  File bootstrap = File.open("../etc/init.xlisp", "r");
  if (!EXPECT_NOT_NULL(bootstrap)) return lisp;
  lisp.eval_file(bootstrap);
  bootstrap.close();
  return lisp;
}

static void lisp_eval_self_and_quote(void) {
  Lisp lisp = Lisp.kernel();
  Var absent = void;
  EXPECT_FALSE(lisp.try_get("read-file", absent));
  EXPECT_FALSE(lisp.try_get("Map.new", absent));
  EXPECT_FALSE(lisp.try_get("defun", absent));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "42")), 42);
  EXPECT_TRUE(_ev(lisp, "\"s\"") is <string>);
  EXPECT_TRUE(_ev(lisp, "()").is_nil());
  EXPECT_TRUE(_ev(lisp, "").is_nil());
  Var quoted = _ev(lisp, "(quote foo)");
  EXPECT_TRUE(quoted is <symbol>);
  EXPECT_STR_EQ(quoted.str(), "foo");
  EXPECT_VAR_EQ(_ev(lisp, "'foo"), quoted);
  lisp.destroy();
}

static void lisp_eval_def_and_globals(void) {
  Lisp lisp = _session();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(def x 41)")), 41);
  Var native = void;
  EXPECT_TRUE(lisp.try_get("add", native));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(add x 1)")), 42);
  Var stored = void;
  EXPECT_TRUE(lisp.try_get("x", stored));
  EXPECT_INT_EQ(stored.integer(), 41);
  EXPECT_FALSE(lisp.try_get("missing", stored));
  lisp.set_global("y", Var.new(<i32>, 5));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "y")), 5);
  EXPECT_INT_EQ(_raised_code(lisp, "unbound-name"), <unbound>);
  lisp.destroy();
}

/* A null session breaks the call's contract. A null name or output, or an
   absent name, finds nothing. */
static void lisp_try_get_rejects_a_null_session(void) {
  Lisp missing = NULL, lisp = Lisp.kernel();
  lisp.set_global("x", 1);
  Var stored = 7;
  int rejected = 0;
  try missing.try_get("x", stored);
  catch %(bad-arg (operation "Lisp.try_get")): rejected = 1;
  EXPECT_INT_EQ(rejected, 1);
  EXPECT_FALSE(lisp.try_get(NULL, stored));
  EXPECT_FALSE(lisp.try_get("x", NULL));
  EXPECT_FALSE(lisp.try_get("missing", stored));
  EXPECT_INT_EQ(stored.integer(), 7);
  lisp.destroy();
}

static void lisp_host_binding_shadows_only_the_child(void) {
  Lisp parent = Lisp.kernel();
  parent.set_global("inherited", 1);
  parent.freeze();
  Lisp child = Lisp.kernel(), sibling = Lisp.kernel();
  child.adopt(parent);
  sibling.adopt(parent);
  EXPECT_INT_EQ(_ev(child, "inherited").integer(), 1);
  child.set_global("inherited", 2);
  EXPECT_INT_EQ(_ev(child, "inherited").integer(), 2);
  EXPECT_INT_EQ(_ev(parent, "inherited").integer(), 1);
  EXPECT_INT_EQ(_ev(sibling, "inherited").integer(), 1);
  EXPECT_INT_EQ(_raised_code(child, "(def inherited 3)"), <bad-state>);
  EXPECT_INT_EQ(_ev(child, "inherited").integer(), 2);
  child.destroy();
  sibling.destroy();
  parent.destroy();
}

static void lisp_remove_global_reveals_ancestor(void) {
  auto Lisp parent = Lisp.kernel(), child = Lisp.kernel();
  parent.set_global("inherited", 1);
  parent.freeze();
  child.adopt(parent);
  child.set_global("inherited", 2);
  Var old = _ev(child, "inherited");
  child.remove_global("inherited");
  EXPECT_INT_EQ(old.integer(), 2);
  EXPECT_INT_EQ(_ev(child, "inherited").integer(), 1);
  child.remove_global("missing");
  int caught = 0;
  try child.remove_global(NULL);
  catch %(bad-arg (operation "Lisp.remove_global")): caught++;
  child.freeze();
  try child.remove_global("inherited");
  catch %(bad-state (operation "Lisp.remove_global") *): caught++;
  Lisp absent = NULL;
  try absent.remove_global("inherited");
  catch %(bad-arg (operation "Lisp.remove_global")): caught++;
  EXPECT_INT_EQ(caught, 3);
}

static void lisp_def_replaces_host_x2c_names(void) {
  Lisp lisp = Lisp.kernel();
  lisp.set_global("x2c.answer", 42);
  EXPECT_INT_EQ(_raised_code(lisp, "(def x2c.answer 43)"), 0);
  EXPECT_INT_EQ(_ev(lisp, "x2c.answer").integer(), 43);
  EXPECT_INT_EQ(_raised_code(lisp, "(def x2c.other 1)"), 0);
  Var stored = void;
  EXPECT_TRUE(lisp.try_get("x2c.other", stored));
  EXPECT_INT_EQ(stored.integer(), 1);
  lisp.destroy();
}

static void lisp_null_session_members_raise_bad_arg(void) {
  Lisp missing = NULL, parent = Lisp.kernel();
  int budget = 0, adopted = 0, orphan = 0, frozen = 0;
  try missing.call_budget(5);
  catch %(bad-arg (operation "Lisp.call_budget")): budget = 1;
  try missing.adopt(parent);
  catch %(bad-arg (operation "Lisp.adopt")): adopted = 1;
  try parent.adopt(missing);
  catch %(bad-arg (operation "Lisp.adopt")): orphan = 1;
  try missing.freeze();
  catch %(bad-arg (operation "Lisp.freeze")): frozen = 1;
  EXPECT_TRUE(budget);
  EXPECT_TRUE(adopted);
  EXPECT_TRUE(orphan);
  EXPECT_TRUE(frozen);
  parent.destroy();
}

static void lisp_transports_void_outside_collections(void) {
  Lisp lisp = _boot_session();
  _install(lisp, "identity", _native_identity,
           %((func (("Var"))) "Var"));
  _install(lisp, "no-value", _native_void,
           %((func ((void))) "Var"));

  lisp.set_global("global-void", void);
  Var stored = 7;
  EXPECT_TRUE(lisp.try_get("global-void", stored));
  EXPECT_TRUE(stored is void);
  EXPECT_TRUE(_ev(lisp, "global-void") is void);
  EXPECT_TRUE(_ev(lisp, "(identity (no-value))") is void);
  EXPECT_TRUE(_ev(lisp, "((lambda (value) value) (no-value))") is void);
  EXPECT_TRUE(_ev(lisp, "(let ((value (no-value))) value)") is void);

  EXPECT_TRUE(_ev(lisp,
    "(def held (let ((value (no-value))) (lambda () value)))")
    is <lambda>);
  EXPECT_TRUE(_ev(lisp, "(held)") is void);
  EXPECT_TRUE(_ev(lisp, "(def defined-void (no-value))") is void);
  EXPECT_TRUE(_ev(lisp, "defined-void") is void);
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(cond ((no-value) 1) (true 2))")), 2);

  EXPECT_INT_EQ(
    _raised_code(lisp, "((lambda (head . rest) rest) 1 (no-value))"),
    <void-op>);

  EXPECT_TRUE(_ev(lisp, "(List.getindex '() 0)") is void);
  EXPECT_TRUE(_ev(lisp, "(List.last '())") is void);
  EXPECT_TRUE(_ev(lisp, "(List.assoc '() 'missing)") is void);
  EXPECT_TRUE(_ev(lisp, "(List.get '() 0)") is void);
  EXPECT_TRUE(_ev(lisp, "(Array.getindex (Array.new) 0)") is void);
  EXPECT_TRUE(_ev(lisp, "(Array.take_last (Array.new))") is void);
  EXPECT_TRUE(_ev(lisp, "(Array.shift (Array.new))") is void);
  EXPECT_INT_EQ(
    _raised_code(lisp, "(Array.remove (Array.new) 0)"), <bad-arg>);
  EXPECT_TRUE(_ev(lisp, "(Map.get (Map.new) 'missing)") is void);
  EXPECT_TRUE(_ev(lisp, "(Map.del (Map.new) 'missing)") is void);

  EXPECT_INT_EQ(_raised_code(lisp, "(cons (no-value) '())"),
                <void-op>);
  EXPECT_INT_EQ(
    _raised_code(lisp, "(Array.push (Array.new) (no-value))"), <void-op>);
  EXPECT_INT_EQ(
    _raised_code(lisp, "(Array.setindex (Array.new) 0 1)"), <bad-arg>);
  EXPECT_INT_EQ(
    _raised_code(lisp, "(Array.insert (Array.new) 1 7)"), <bad-arg>);
  EXPECT_INT_EQ(
    _raised_code(lisp,
                 "(Map.setindex (Map.new) 'key (no-value))"),
    <void-op>);
  lisp.destroy();
}

static void lisp_eval_cond_nil_only_false(void) {
  Lisp lisp = Lisp.kernel();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(cond (() 1) (0 2) (3 4))")), 2);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(cond (\"\" 7))")), 7);
  EXPECT_TRUE(_ev(lisp, "(cond (() 1))").is_nil());
  EXPECT_INT_EQ(_raised_code(lisp, "(cond)"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cond 5)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cond (1))"), <bad-arity>);
  lisp.destroy();
}

static void lisp_eval_lambda_application(void) {
  Lisp lisp = _session();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "((lambda (x) (add x 1)) 4)")), 5);
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda (x) x))"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda (x) x) 1 2)"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "(lambda (x))"), <bad-sig>);
  EXPECT_INT_EQ(_raised_code(lisp, "(1 2)"), <not-call>);
  lisp.destroy();
}

static void lisp_apply_uses_evaluated_values(void) {
  Lisp lisp = _boot_session();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(apply + '(10 20 12))")), 42);
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(apply (lambda (a b) (+ a b)) '(19 23))")), 42);
  EXPECT_INT_EQ(_raised_code(lisp, "(apply + 7)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(apply quote '(x))"), <not-call>);

  Var plus = void;
  EXPECT_TRUE(lisp.try_get("+", plus));
  EXPECT_INT_EQ(Var.integer(lisp.apply(plus, %(20 22))), 42);
  lisp.destroy();
}

/* Nine values do not fit the inline argument array, so `apply` takes their
   FuncArgs from the session scope and frees them when the native returns
   and when it raises. Each form runs once first, so the measured runs count
   only storage that a repeated call keeps. */
static void lisp_apply_frees_wide_native_arguments(void) {
  Lisp lisp = _boot_session();
  const char *sum = "(apply + '(1 2 3 4 5 6 7 8 9))";
  const char *bad_sum = "(apply + '(1 2 3 4 5 6 7 8 (9)))";
  _ev(lisp, sum);
  _raised_code(lisp, bad_sum);
  size_t before = Scope.stats().live_requested_bytes;
  EXPECT_INT_EQ(Var.integer(_ev(lisp, sum)), 45);
  EXPECT_INT_EQ(_raised_code(lisp, bad_sum), <bad-types>);
  EXPECT_INT_EQ(Scope.stats().live_requested_bytes, before);
  lisp.destroy();
}

static void lisp_call_budget_stops_a_loop(void) {
  // A loop that recurses in tail position reuses its frame and nests
  // nothing, so the call-depth budget never sees it. The call budget does.
  // The default is large enough that only a computation that does not end
  // reaches it, so this session sets a small one.
  Lisp lisp = Lisp.kernel();
  lisp.call_budget(4000);
  _ev(lisp, "(def spin (lambda (n) (spin n)))");
  EXPECT_INT_EQ(_raised_code(lisp, "(spin 0)"), <call-stack>);

  // The budget is per evaluation, not per session: a later call that stays
  // inside it returns normally.
  _ev(lisp, "(def once (lambda (n) n))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(once 3)")), 3);
  lisp.destroy();
}

static void lisp_call_budget_stays_exhausted(void) {
  // The budget belongs to the public entry, not to the call that ran it out.
  // One entry naming several runaways spends one budget between them and
  // reports once: the first exhausts it and no later call renews it. A
  // fresh entry opens a fresh budget.
  Lisp lisp = Lisp.kernel();
  lisp.call_budget(4000);
  _ev(lisp, "(def spin (lambda (n) (spin n)))");
  _ev(lisp, "(def once (lambda (n) n))");
  EXPECT_INT_EQ(
    _raised_code(lisp, "(spin 0) (spin 1) (spin 2) (once 3)"), <call-stack>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(once 3)")), 3);
  lisp.destroy();
}

/* A budget allows at least one call. A rejected budget leaves the session's
   budget as it was. */
static void lisp_call_budget_must_be_positive(void) {
  Lisp lisp = Lisp.kernel();
  int zero = 0, negative = 0;
  try lisp.call_budget(0);
  catch %(bad-arg (operation "Lisp.call_budget") *): zero = 1;
  try lisp.call_budget(-5);
  catch %(bad-arg (operation "Lisp.call_budget") *): negative = 1;
  EXPECT_INT_EQ(zero, 1);
  EXPECT_INT_EQ(negative, 1);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "((lambda (n) n) 3)")), 3);
  lisp.destroy();
}

static void lisp_eval_rest_parameters(void) {
  Lisp lisp = Lisp.kernel();
  EXPECT_VAR_EQ(_ev(lisp, "((lambda (a . r) r) 1 2 3)"),
                _ev(lisp, "(quote (2 3))"));
  EXPECT_TRUE(_ev(lisp, "((lambda (a . r) r) 1)").is_nil());
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda (a .) a) 1)"), <bad-sig>);
  lisp.destroy();
}

static void lisp_eval_capture_semantics(void) {
  Lisp lisp = _session();
  _ev(lisp, "(def mk (lambda (n) (lambda (x) (add x n))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "((mk 5) 3)")), 8);
  _ev(lisp, "(def gv 1)");
  _ev(lisp, "(def gf (lambda () gv))");
  _ev(lisp, "(def gv 2)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(gf)")), 2);

  // A body that is one bare name is still a read of that name.
  _ev(lisp, "(def mkk (lambda (k) (lambda () k)))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "((mkk 2))")), 2);

  // A quasiquote evaluates an unquote inside a quoted subform, so a name
  // read there belongs to the closure too.
  _ev(lisp, "(def mkq (lambda (a) (lambda () `(quote ,a))))");
  EXPECT_VAR_EQ(_ev(lisp, "((mkq 5))"), _ev(lisp, "(quote (quote 5))"));
  lisp.destroy();
}

static void lisp_captures_reserved_spelled_local_values(void) {
  Lisp lisp = auto Lisp.kernel();
  lisp.set_global("make", _ev(lisp, "lambda"));
  const char *names[] = {
    "quote", "quasiquote", "lambda", "macro", "cond", "def", "bind",
    "eval", "import", "apply"};
  for (int i = 0; i < (int) (sizeof(names) / sizeof(names[0])); i++) {
    String name = String.new(names[i]);
    EXPECT_TRUE(_ev(lisp, %"(((make ($name) (make () $name)) 42))") == 42);
  }
}

static void lisp_reader_releases_scratch_after_failure(void) {
  Lisp lisp = auto Lisp.kernel();
  String source = "(a (b \"\\z\"))";
  int caught = 0, mark = Error.mark(), depth = Error.handler_depth();
  ScopeStats before = {0};
  for (int i = 0; i < 21; i++) {
    unsigned cursor = 0;
    Var out = void;
    try lisp.read(source, cursor, out);
    catch %(malformed *): caught++;
    Error.restore(depth, mark);
    if (!i) before = Scope.stats();
  }
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(caught, 21);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void lisp_retains_reads_after_global_special_rebinding(void) {
  const char *names[] = {"quote", "quasiquote"};
  for (int i = 0; i < 2; i++) {
    Lisp lisp = auto Lisp.kernel();
    lisp.set_global("make", _ev(lisp, "lambda"));
    String name = String.new(names[i]);
    _ev(lisp, %"(def saved ((make (x) (make () ($name x))) 42))");
    EXPECT_TRUE(_ev(lisp, "(saved)") == Atom.intern("x"));
    _ev(lisp, %"(def $name (make (v) v))");
    EXPECT_TRUE(_ev(lisp, "(saved)") == 42);
  }
  const char *makers[] = {"lambda", "macro"};
  for (int i = 0; i < 2; i++) {
    Lisp lisp = auto Lisp.kernel();
    lisp.set_global("make", _ev(lisp, "lambda"));
    String name = String.new(makers[i]);
    _ev(lisp, %"(def saved ((make (x) (make () ($name () x))) 42))");
    EXPECT_TRUE(_ev(lisp, "(saved)") is <lambda>);
    _ev(lisp, %"(def $name (make (params body) body))");
    EXPECT_TRUE(_ev(lisp, "(saved)") == 42);
  }
}

static void lisp_capture_follows_local_callable_identity(void) {
  Lisp lisp = auto Lisp.kernel();
  lisp.set_global("make", _ev(lisp, "lambda"));
  EXPECT_TRUE(_ev(lisp,
    "(((make (quote) (make () (quote 9))) (make (x) 42)))") == 42);
  EXPECT_TRUE(_ev(lisp,
    "(((make (q x) (make () (q x))) quote 42))") == Atom.intern("x"));
  EXPECT_TRUE(_ev(lisp,
    "(((make (qq x) (make () (qq ((unquote x))))) quasiquote 42))") == %(42));
  EXPECT_TRUE(_ev(lisp,
    "((((make (mk x) (mk (x) (mk () x))) make 1) 2))") == 2);
  EXPECT_TRUE(_ev(lisp,
    "(((make (mk x) (mk (x x) x)) make 1) 2 3)") == 3);
  _ev(lisp, "(def saved ((make (x) (make (head) (head x))) 42))");
  EXPECT_TRUE(_ev(lisp, "(saved quote)") == Atom.intern("x"));
  EXPECT_TRUE(_ev(lisp, "(saved (make (v) v))") == 42);
  EXPECT_TRUE(_ev(lisp,
    "(((make (x) ((macro () (make () x)))) 42))") == 42);
}

static void lisp_interrupt_transfers_until_owner_clears_it(void) {
  Lisp lisp = auto Lisp.kernel();
  lisp.set_interrupted(1);
  defer lisp.set_interrupted(0);
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda (x) x) 9)"), <interrupt>);
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda (x) x) 9)"), <interrupt>);
  lisp.set_interrupted(0);
  EXPECT_TRUE(_ev(lisp, "((lambda (x) x) 9)") == 9);
}

static void lisp_eval_globals_shadow_reserved(void) {
  Lisp lisp = Lisp.kernel();
  EXPECT_STR_EQ(_ev(lisp, "(quote a)").str(), "a");
  _ev(lisp, "(def cond 99)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "cond")), 99);
  lisp.destroy();
}

static void lisp_eval_alias_chains(void) {
  Lisp lisp = _session();
  _ev(lisp, "(def plus add)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(plus 1 2)")), 3);
  _ev(lisp, "(def plus2 plus)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(plus2 1 2)")), 3);
  lisp.destroy();
}

static void lisp_eval_left_to_right_arguments(void) {
  Lisp lisp = _session();
  order_log[0] = 0;
  _ev(lisp, "((lambda (a b) a) (log! 1) (log! 2))");
  EXPECT_STR_EQ(String.new(order_log), "12");

  order_log[0] = 0;
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(add (log! 1) (log! 2))")), 3);
  EXPECT_STR_EQ(String.new(order_log), "12");

  order_log[0] = 0;
  EXPECT_INT_EQ(_raised_code(lisp, "(log! (log! 1) (log! 2))"), <bad-arity>);
  EXPECT_STR_EQ(String.new(order_log), "12");

  order_log[0] = 0;
  EXPECT_INT_EQ(_raised_code2(lisp,
    "(add (log! 1) (log! 2) (log! 3) (log! 4) (log! 5) ",
    "(log! 6) (log! 7) (log! 8) (log! 9))"), <bad-arity>);
  EXPECT_STR_EQ(String.new(order_log), "123456789");
  lisp.destroy();
}


static void lisp_eval_multiple_forms_share_one_stream(void) {
  Lisp lisp = _session();
  order_log[0] = 0;
  ScopeStats before = Scope.stats();
  Var result = _ev(lisp, "(log! 1) (log! 2) 9");
  ScopeStats after = Scope.stats();
  EXPECT_STR_EQ(String.new(order_log), "12");
  EXPECT_INT_EQ(result.integer(), 9);
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);

  order_log[0] = 0;
  before = Scope.stats();
  EXPECT_INT_EQ(_raised_code(lisp, "(log! 3) missing (log! 4)"), <unbound>);
  after = Scope.stats();
  EXPECT_STR_EQ(String.new(order_log), "3");
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);

  order_log[0] = 0;
  before = Scope.stats();
  EXPECT_INT_EQ(_raised_code(lisp, "(log! 5) \"\\z\""), <malformed>);
  after = Scope.stats();
  EXPECT_STR_EQ(String.new(order_log), "5");
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);
  lisp.destroy();
}


static void lisp_eval_macro_semantics(void) {
  Lisp lisp = _session();
  _ev2(lisp, "(def twice (macro (e) ",
       "(quasiquote (add (unquote e) (unquote e)))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(twice 21)")), 42);
  order_log[0] = 0;
  _ev(lisp, "(def m (macro (e) (quasiquote (log! (unquote e)))))");
  _ev(lisp, "(m 7)");
  _ev(lisp, "(m 8)");
  EXPECT_STR_EQ(String.new(order_log), "78");
  _ev(lisp, "(def m (macro (e) (quasiquote (add (unquote e) 10))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(m 1)")), 11);
  lisp.destroy();
}

static void lisp_eval_quasiquote(void) {
  Lisp lisp = _session();
  EXPECT_VAR_EQ(_ev(lisp, "`(1 ,(add 1 1) ,@(quote (3 4)))"),
                _ev(lisp, "(quote (1 2 3 4))"));
  EXPECT_VAR_EQ(_ev(lisp, "``(a ,(b ,(add 1 2)))"),
                _ev(lisp, "'(quasiquote (a (unquote (b 3))))"));
  EXPECT_INT_EQ(_raised_code(lisp, "`,@(quote (1))"), <bad-types>);
  lisp.destroy();
}


static void lisp_quasiquote_elements_stay_data(void) {
  Lisp lisp = _session();
  EXPECT_VAR_EQ(_ev(lisp, "`(a unquote (add 1 2))"),
                _ev(lisp, "'(a unquote (add 1 2))"));
  EXPECT_VAR_EQ(_ev(lisp, "`(a unquote-splicing (add 1 2))"),
                _ev(lisp, "'(a unquote-splicing (add 1 2))"));
  EXPECT_VAR_EQ(
    _ev(lisp, "`(a quasiquote ,(add 1 2))"), %(a quasiquote 3).var());
  EXPECT_VAR_EQ(_ev(lisp, "`(a ,@'() b ,@'(1 2) c)"), %(a b 1 2 c).var());
  EXPECT_VAR_EQ(_ev(lisp, "((lambda (x) `(a ,x ,@(quote (2 3)))) 1)"),
                %(a 1 2 3).var());
  EXPECT_VAR_EQ(_ev(lisp, "``(unquote ,(add 1 2))"),
                _ev(lisp, "'(quasiquote (unquote 3))"));
  EXPECT_VAR_EQ(_ev(lisp, "``(quasiquote ,,(add 1 2))"),
                _ev(lisp, "'(quasiquote (quasiquote (unquote (unquote "
                          "(add 1 2)))))"));
  EXPECT_INT_EQ(_raised_code(lisp, "`(a (unquote))"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "`(a (unquote 1 2))"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "`(a (unquote-splicing))"), <bad-arity>);
  EXPECT_INT_EQ(
    _raised_code(lisp, "`(a (unquote-splicing 1 2))"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "`(a ,@1)"), <bad-types>);
  order_log[0] = 0;
  EXPECT_VAR_EQ(_ev(lisp, "`(,(log! 1) ,@(log! '(2 3)) ,(log! 4))"),
                %(1 2 3 4).var());
  EXPECT_STR_EQ(String.new(order_log), "1( 2 3 )4");
  order_log[0] = 0;
  EXPECT_INT_EQ(_raised_code(lisp, "`(,(log! 1) ,@2 ,(log! 3))"), <bad-types>);
  EXPECT_STR_EQ(String.new(order_log), "1");
  order_log[0] = 0;
  EXPECT_INT_EQ(_raised_code(lisp, "`,@(log! 1)"), <bad-types>);
  EXPECT_STR_EQ(String.new(order_log), "1");
  order_log[0] = 0;
  EXPECT_INT_EQ(_raised_code(lisp,
    "`(,(log! 1) (unquote-splicing (log! 2) (log! 3)))"), <bad-arity>);
  EXPECT_STR_EQ(String.new(order_log), "1");
  EXPECT_INT_EQ(_raised_code(lisp, "``(a (unquote))"), <bad-arity>);
  _install(lisp, "no-value", _native_void, %((func ((void))) "Var"));
  List nil_result = _ev(lisp, "`(a ,'() b)");
  EXPECT_TRUE(nil_result == %(a () b));
  EXPECT_TRUE(_ev(lisp, "`,(no-value)") is void);
  EXPECT_INT_EQ(_raised_code(lisp, "`(a ,(no-value) b)"), <void-op>);
  lisp.destroy();
}

static void lisp_quasiquote_width_releases_scratch(void) {
  $test.scoped();
  Lisp lisp = Lisp.kernel();
  Array values = [];
  for (int i = 0; i < 100000; i++) values.push(i);
  List expected = values.list_free();
  List expression = %(quasiquote $expected);
  lisp.eval(%(quasiquote (warm)));
  ScopeStats before = Scope.stats();
  EXPECT_TRUE(lisp.eval(expression) == expected);
  EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
  EXPECT_INT_EQ(
    Scope.stats().live_requested_bytes, before.live_requested_bytes);
  _raised_code(lisp, "`(a ,@1)");
  before = Scope.stats();
  for (int i = 0; i < 3; i++) {
    EXPECT_INT_EQ(_raised_code(lisp, "`(a ,@1)"), <bad-types>);
    EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
    EXPECT_INT_EQ(
      Scope.stats().live_requested_bytes, before.live_requested_bytes);
  }
  lisp.destroy();
}

static void lisp_eval_list_literal_reader_prefixes(void) {
  Lisp lisp = Lisp.new();
  lisp.set_global("tail", %(3 4));
  EXPECT_VAR_EQ(
    lisp.eval(%(`(1 ,(+ 1 1) ,@tail))),
    %(1 2 3 4).var()
  );
  List quoted = %('x y);
  EXPECT_INT_EQ(quoted.len(), 2);
  List quoted_form = quoted.car();
  (Symbol quote, Symbol quoted_name) = quoted_form;
  EXPECT_STR_EQ(quote.str(), "quote");
  EXPECT_STR_EQ(quoted_name.str(), "x");
  List ordinary = %("a" 1, "b" 2);
  EXPECT_INT_EQ(ordinary.len(), 4);
  EXPECT_STR_EQ(Var.list(ordinary[2]).car().str(), "unquote");
  List leading = %(`x y);
  EXPECT_INT_EQ(leading.len(), 2);
  (List leading_form, Symbol trailing) = leading;
  (Symbol quasiquote, Symbol leading_name) = leading_form;
  EXPECT_STR_EQ(quasiquote.str(), "quasiquote");
  EXPECT_STR_EQ(leading_name.str(), "x");
  EXPECT_STR_EQ(trailing.str(), "y");
  List nested = %(`(a b) c);
  EXPECT_INT_EQ(nested.len(), 2);
  (List nested_form, Symbol nested_trailing) = nested;
  EXPECT_STR_EQ(nested_form.car().str(), "quasiquote");
  EXPECT_STR_EQ(nested_trailing.str(), "c");
  lisp.destroy();
}

static void lisp_eval_strips_locals(void) {
  Lisp lisp = _session();
  _ev(lisp, "(def y 10)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "((lambda (y) (eval (quote y))) 5)")), 10);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(eval (quote (add 1 2)))")), 3);
  lisp.destroy();
}

static void lisp_eval_bind_native(void) {
  Lisp lisp = Lisp.kernel();
  Var first = _ev(lisp,
    "(bind \"Var_car\" '((func ((\"Var\"))) \"Var\"))");
  Var second = _ev(lisp,
    "(bind \"Var_car\" '((func ((\"Var\"))) \"Var\"))");
  EXPECT_TRUE(first is <func>);
  EXPECT_TRUE(first.pointer() == second.pointer());
  EXPECT_STR_EQ(Var.string(_ev2(lisp,
    "((bind \"lisp_string_downcase\" (quote ((func ((\"String\"))) ",
    "\"Var\"))) \"ABC\")")), "abc");
  EXPECT_INT_EQ(_raised_code(lisp, "(bind \"Var_car\" 1)"), <bad-sig>);
  EXPECT_INT_EQ(_raised_code(lisp, "(bind 1 (quote ((func ((void))) void)))"),
                <bad-types>);
  /* Only the compiler-generated target table is reachable now, so a linked
     symbol outside it is refused like any unknown name. */
  EXPECT_INT_EQ(_raised_code(lisp,
                String.new("(bind \"nosuchsym\" ") +
                  "(quote ((func ((void))) void)))"),
                <no-symbol>);
  EXPECT_INT_EQ(_raised_code(lisp,
                String.new("(bind \"String_strip\" ") +
                  "(quote ((func ((\"String\") (* char))) \"String\")))"),
                <no-symbol>);
  lisp.destroy();
}

static void lisp_default_session_is_ready(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_INT_EQ(Var.integer(lisp.eval(%(+ 20 22))), 42);
  EXPECT_STR_EQ(Var.string(lisp.eval(%(lower "READY"))), "ready");
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(String.strip \" x \")")), "x");
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(String.strip \" x \" nil)")), "x");
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(String.strip \" x \" \"\")")), " x ");
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(String.startswith \"abc\" \"z\" \"ab\")")), 1);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(String.endswith \"abc\")")), 0);
  EXPECT_STR_EQ(Var.string(_ev(lisp,
    "(String.replace \"aaa\" \"a\" \"b\" 2)")), "bba");
  lisp.destroy();
}

/* `car` and `cdr` reach whatever the program evaluated, so the tag decides
   before a cell is read. Without the check `(cdr "x")` reads raw memory. */
static void lisp_car_and_cdr_check_the_operand_tag(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_INT_EQ(_raised_code(lisp, "(car \"x\")"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cdr \"x\")"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(car 5)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cdr 5)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cdr 'name)"), <bad-types>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(car '(1 2))")), 1);
  EXPECT_VAR_EQ(_ev(lisp, "(cdr '(1 2))"), %(2).var());
  EXPECT_TRUE(_ev(lisp, "(cdr ())").is_nil());
  lisp.destroy();
}

/* A standard operation that reads an operand as a `String` or `List`
   checks its tag as the Func adapter does, rather than converting a wrong
   tag to NULL and returning a wrong value. */
static void lisp_standard_operations_check_object_operands(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_INT_EQ(_raised_code(lisp, "(string-append \"a\" 1)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(string-append \"a\" nil)"),
                <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(search-replace 5 'a 'z)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(search-replace \"abc\" 'a 'z)"),
                <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(append '(1) 7)"), <bad-types>);
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(string-append \"a\" \"b\")")), "ab");
  EXPECT_VAR_EQ(_ev(lisp, "(search-replace '(a b) 'a 'z)"),
                _ev(lisp, "'(z b)"));
  EXPECT_TRUE(_ev(lisp, "(search-replace nil 'a 'z)").is_nil());
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(append nil 7)")), 7);
  lisp.destroy();
}


/* Numeric comparison compares numeric values, so the integer and floating
   encodings of one value compare equal rather than by the Var total order,
   which orders them by rank to keep every value sortable. */
static void lisp_numeric_comparison_reads_the_value(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_VAR_EQ(_ev(lisp, "(= 1 1.0)"), <true>.var());
  EXPECT_VAR_EQ(_ev(lisp, "(= 5 (- 3000000005 3000000000))"), <true>.var());
  EXPECT_VAR_EQ(_ev(lisp, "(<= 1 1.0)"), <true>.var());
  EXPECT_VAR_EQ(_ev(lisp, "(>= 1.0 1)"), <true>.var());
  EXPECT_TRUE(_ev(lisp, "(< 1.0 1)").is_nil());
  EXPECT_TRUE(_ev(lisp, "(< 1 1.0)").is_nil());
  EXPECT_TRUE(_ev(lisp, "(= 1 2)").is_nil());
  EXPECT_VAR_EQ(_ev(lisp, "(< 1 1.5 2)"), <true>.var());
  EXPECT_VAR_EQ(_ev(lisp, "(> 2 1.5 1)"), <true>.var());
  EXPECT_INT_EQ(_raised_code(lisp, "(= 1 \"x\")"), <bad-types>);
  lisp.destroy();
}


static String _nested_reader_source(String open, String close, int count) {
  Buffer source = auto Buffer.new();
  source.write("  ");
  for (int i = 0; i < count; i++) source.write(open);
  source.write("x");
  if (close) for (int i = 0; i < count; i++) source.write(close);
  return source;
}

/* Lists and reader prefixes share the same nesting limit. */
static void lisp_read_fences_nesting_depth(void) {
  Lisp lisp = Lisp.kernel();
  foreach (String open in %("(" "'" "`" "," ",@" "('")) {
    String close = open[0] == '(' ? ")" : NULL;
    int nesting = open == "('" ? 2 : 1;
    unsigned cursor = 0;
    Var out = void;
    EXPECT_INT_EQ(lisp.read(
      _nested_reader_source(open, close, 1023 / nesting), cursor, out),
      <value>);
    EXPECT_TRUE(out is not void);
    cursor = 0;
    out = 17;
    int caught = 0;
    try lisp.read(
      _nested_reader_source(open, close, 1024 / nesting), cursor, out);
    catch %(size-limit *detail): {
      caught++;
      EXPECT_INT_EQ(detail.assoc(<depth>).int(), 1024);
      EXPECT_STR_EQ(detail.assoc(<operation>).string(), "Lisp.read");
    }
    EXPECT_INT_EQ(caught, 1);
    EXPECT_INT_EQ(cursor, 2);
    EXPECT_INT_EQ(out.int(), 17);
  }
  unsigned cursor = 0;
  Var out = void;
  int caught = 0;
  try lisp.read(_nested_reader_source("'", NULL, 200000), cursor, out);
  catch %(size-limit *): caught++;
  EXPECT_INT_EQ(caught, 1);
  Symbol status;
  EXPECT_TRUE(_read1(lisp, "((((((((((x))))))))))", &status) is <list>);
  EXPECT_INT_EQ(status, <value>);
  lisp.destroy();
}

/* Each read's status, cursor, and value as one comparable text. */
static String _read_outcome(Lisp lisp, String source, int tokenized) {
  unsigned cursor = 0;
  Var value = void;
  Symbol status = <eof>;
  try {
    if (!tokenized) status = lisp.read(source, cursor, value);
    else {
      Scope tokens_scope = auto Scope.new_named("reader comparison tokens");
      Tokenizer tokenizer = Tokenizer.from_lisp(source, &tokens_scope);
      status = tokenizer.read_lisp_form(source, 0, cursor, value);
    }
  }
  catch %(incomplete *): status = <incomplete>;
  catch %(malformed *): status = <malformed>;
  catch %(size-limit *): status = <size-limit>;
  Buffer out = auto Buffer.new();
  out.printf("%s %u ", (char *) status.str(), cursor);
  if (value is not void) out.write_datum(value, 1);
  return out;
}

/* The consolidated reader agrees with the token reader, including on
   spellings its fast path leaves to that reader. */
static void lisp_read_fast_path_matches_token_reader(void) {
  Lisp lisp = Lisp.kernel();
  foreach (String source, %(
      "(head \"a\\\"b\" \"x\\\\y\" -5 -0 2147483648 tail)"
      "  ( a ( b ) () )  " "++" ".x" ".5" "+5" "007" "1234567890123456789"
      "999999999999999999" "-999999999999999999"
      "9223372036854775807" "9223372036854775808"
      "-9223372036854775808" "-9223372036854775809"
      "9999999999999999999" "10000000000000000000"
      "//b" "/*b*/" "a//b" "<sym>" "'q" "1.5" "0x10" "foo\\ bar"
      "\"\\x41\"" "(a . b)" "(a" "" "x\"y\""
      "  \"\\q\"" "  (a" "  \"\\400\"" "  1e+" "  // only a comment"))
    EXPECT_STR_EQ(_read_outcome(lisp, source, 1),
                  _read_outcome(lisp, source, 0));
  for (int depth = LISP_READ_DEPTH_MAX - 1;
       depth <= LISP_READ_DEPTH_MAX; depth++) {
    Buffer source = auto Buffer.new();
    for (int i = 0; i < depth; i++) source.write("(");
    source.write("x");
    for (int i = 0; i < depth; i++) source.write(")");
    EXPECT_STR_EQ(_read_outcome(lisp, source, 1),
                  _read_outcome(lisp, source, 0));
  }
  lisp.destroy();
}

/* Both datum entries leave the failing form and destination untouched. */
static void lisp_datum_rejects_malformed_string_escapes(void) {
  foreach (String text, %("\"\\q\"" "\"\\8\"" "(head \"\\q\")"))
    for (int tagged = 0; tagged < 2; tagged++)
      for (unsigned start = 0; start <= 2; start += 2) {
        String source = start ? %"xx$text" : text;
        unsigned cursor = start;
        Var value = 73;
        Symbol status = 0;
        try {
          if (tagged) source.read_datum(cursor, value);
          else source.read_lisp_form(cursor, value);
        }
        catch %(malformed *): status = <malformed>;
        EXPECT_INT_EQ(status, <malformed>);
        EXPECT_INT_EQ(cursor, start);
        EXPECT_VAR_EQ(value, (Var) 73);
      }
}

/* Valid escapes retain the reader's decoded value through both entries. */
static void lisp_datum_reads_valid_string_escapes(void) {
  foreach (List pair, %(
      ("\"\\x41\"" "A") ("\"\\n\"" "\n")
      ("\"\\\\\"" "\\") ("\"\\\"\"" "\"")))
    for (int tagged = 0; tagged < 2; tagged++) {
      String source = pair.car();
      unsigned cursor = 0;
      Var value = void;
      int read = tagged ? source.read_datum(cursor, value)
                       : (source.read_lisp_form(cursor, value) == <value>);
      EXPECT_TRUE(read);
      EXPECT_INT_EQ(cursor, source.len());
      EXPECT_VAR_EQ(value, pair.cadr());
    }
}

/* Ordinary datum text rejects process addresses before a surrounding
   collection can use them, and its writer cannot persist one. */
static void lisp_datum_rejects_token_addresses(void) {
  foreach (String text, %(
      "(x2c.token 1)"
      "(item (x2c.token 1))"
      "(x2c.array (x2c.token 1))"
      "(x2c.map ((x2c.token 1) value))"
      "(x2c.map (key (x2c.token 1)))"
      "(x2c.quote (item (x2c.token 1)))")) {
    unsigned cursor = 0;
    Var value = 73;
    int caught = 0;
    try text.read_datum(cursor, value);
    catch %(malformed (operation "String.read_datum")
                      (reason "x2c.token requires a private datum frame")):
      caught++;
    EXPECT_INT_EQ(caught, 1);
    EXPECT_VAR_EQ(value, (Var) 73);
  }

  struct Token token = {.text = "word", .type = <eof>};
  Buffer out = auto Buffer.new();
  EXPECT_FALSE(out.write_datum(Token.var(&token), 1));
  EXPECT_INT_EQ(out.len(), 0);

  // Quoting preserves the tag itself as ordinary list data.
  String quoted = "(x2c.quote (x2c.token 1))";
  unsigned cursor = 0;
  Var literal = void;
  EXPECT_TRUE(quoted.read_datum(cursor, literal));
  EXPECT_TRUE(literal is <list>);
  EXPECT_TRUE(out.write_datum(literal, 1));
  EXPECT_STR_EQ(out.str(), quoted);
}

/* The private framed protocol still restores a live borrowed Token for its
   trusted process peers. */
static void lisp_datum_frames_round_trip_token_addresses(void) {
  struct Token token = {
    .text = "word", .type = <eof>, .line = 3, .col = 5, .len = 4, .pos = 8};
  Buffer frame = auto Buffer.new();
  EXPECT_TRUE(frame.write_datum_frame(Token.var(&token)));
  size_t used = 0;
  Var value = void;
  EXPECT_TRUE(frame.str().read_datum_frame(used, value));
  EXPECT_INT_EQ(used, frame.len());
  EXPECT_TRUE(value is <token>);
  EXPECT_TRUE(value.token() == &token);
}

/* A Lisp string takes the escapes of an x2c string: `\x`, `\u`, and `\U`
   read one or two hexadecimal digits, and a decoded NUL is dropped. Both
   reader paths and evaluation agree. */
static void lisp_strings_take_x2c_escapes(void) {
  Lisp lisp = Lisp.kernel();
  foreach (List pair, %(
      ("\"\\x41\"" "A") ("\"\\u41\"" "A") ("\"\\U41\"" "A")
      ("\"\\x414\"" "A4") ("\"\\u0041\"" "41") ("\"a\\0b\"" "ab"))) {
    String source = pair.car();
    Symbol status = 0;
    EXPECT_VAR_EQ(_read1(lisp, source, &status), pair.cadr());
    EXPECT_INT_EQ(status, <value>);
    EXPECT_STR_EQ(_read_outcome(lisp, source, 1),
                  _read_outcome(lisp, source, 0));
    EXPECT_VAR_EQ(lisp.eval_string(source), pair.cadr());
  }
  foreach (String source, %("\"\\q\"" "\"\\u\"" "(head \"\\xg\")")) {
    EXPECT_STR_EQ(_read_outcome(lisp, source, 0), "malformed 0 ");
    EXPECT_STR_EQ(_read_outcome(lisp, source, 1), "malformed 0 ");
  }
  lisp.destroy();
}

/* A written Atom reads back as itself, including a spelling that opens a
   reader comment. */
static void lisp_datum_atom_round_trips(void) {
  foreach (String spelling, %("/" "/=" "//b" "/*b" "//" "/*")) {
    Buffer out = auto Buffer.new();
    EXPECT_TRUE(out.write_datum(Atom.intern(spelling), 1));
    unsigned cursor = 0;
    Var back = void;
    EXPECT_TRUE(String.read_datum(out, cursor, back));
    EXPECT_TRUE(back.is_atom());
    EXPECT_STR_EQ(back.str(), spelling);
  }
}

static void lisp_datum_buffer_frame_round_trips(void) {
  long payload = 42;
  Var token = Var.new(<token>, &payload);
  Buffer out = auto Buffer.new();
  Buffer body = auto Buffer.new();
  EXPECT_TRUE(out.write_datum_frame_with(body, token));
  size_t cursor = 0;
  Var back = void;
  EXPECT_TRUE(out.read_datum_frame(cursor, back));
  EXPECT_INT_EQ(cursor, 0);
  EXPECT_INT_EQ(out.len(), 0);
  EXPECT_TRUE(back is <token>);
  EXPECT_TRUE(back.pointer() == &payload);
}

/* A written Symbol reads back as itself in both modes, and plain data reads
   back through `Lisp.read` too. The empty Symbol has no plain spelling. */
static void lisp_datum_symbol_round_trips(void) {
  foreach (String spelling, %("<<" "<x" "a b" "<<=" "a\"b" "a\\b" "line\n"))
    for (int tagged = 0; tagged < 2; tagged++) {
      Symbol symbol = Symbol.new(spelling);
      Buffer out = auto Buffer.new();
      EXPECT_TRUE(out.write_datum(symbol, tagged));
      unsigned cursor = 0;
      Var back = void;
      EXPECT_TRUE(String.read_datum(out, cursor, back));
      EXPECT_VAR_EQ(back, Symbol.var(symbol));
      if (tagged) continue;
      cursor = 0;
      EXPECT_INT_EQ(Lisp.read(NULL, out, cursor, back), <value>);
      EXPECT_VAR_EQ(back, Symbol.var(symbol));
    }
  Buffer out = auto Buffer.new();
  EXPECT_FALSE(out.write_datum((Symbol) 0, 0));
}


static void lisp_pattern_matching_operations(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_VAR_EQ(_ev(lisp, "(match '(add 1 2) '(add ?x ?y))"),
                %((?y 2) (?x 1)).var());
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(bound (match '(add 1 2) '(add ?x ?y)) '?x)")), 1);
  EXPECT_VAR_EQ(_ev(lisp, "(match '(nil-case) '(other))"), nil.var());
  EXPECT_VAR_EQ(_ev(lisp, "(match-replace '(+ x 0) '(+ ?a 0) '(id ?a))"),
                %(id x).var());
  // A bare-binder template replaces with a scalar, which the List-typed
  // List.match_replace cannot return.
  EXPECT_VAR_EQ(_ev(lisp, "(match-replace '(+ x 0) '(+ ?a 0) '?a)"),
                Symbol.var(<x>));
  EXPECT_VAR_EQ(_ev(lisp, "(search '(f (+ x 0)) '(+ ?a 0))"),
                %(((* (+ x 0)) (?a x))).var());
  EXPECT_VAR_EQ(
    _ev(lisp, "(search-replace '(f (+ x 0) (g (+ y 0))) '(+ ?a 0) '?a)"),
    %(f x (g y)).var());
  // The whole subject is a subtree too.
  EXPECT_VAR_EQ(_ev(lisp, "(search-replace '(+ x 0) '(+ ?a 0) '?a)"),
                Symbol.var(<x>));
  lisp.destroy();
}

static void lisp_match_case_dispatch(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  String rules = String.new("(defun simplify (e) (match-case e") +
    " ((+ ?x 0) ?x) ((* ?x 0) 0) ((!or (a) (b)) 'alt)" +
    " ((tag) 'no-binders) (else e)))";
  lisp.eval_string(rules);
  EXPECT_VAR_EQ(_ev(lisp, "(simplify '(+ q 0))"), Symbol.var(<q>));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(simplify '(* z 0))")), 0);
  EXPECT_VAR_EQ(_ev(lisp, "(simplify '(b))"), Symbol.var(<alt>));
  // A pattern with no binders still matches; match returns (()), not nil.
  EXPECT_VAR_EQ(_ev(lisp, "(simplify '(tag))"), Symbol.var(<no-binders>));
  EXPECT_VAR_EQ(_ev(lisp, "(simplify '(- a b))"), %(- a b).var());
  // A binder repeated in one pattern must bind the same value twice.
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(match-case '(dup 5 5) ((dup ?v ?v) ?v) (else 0))")), 5);
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(match-case '(dup 5 6) ((dup ?v ?v) ?v) (else 0))")), 0);
  // Without an else clause an exhausted match-case is nil.
  EXPECT_VAR_EQ(_ev(lisp, "(match-case '(x) ((y) 1))"), nil.var());
  // A run binder reaches the body, and a bare wildcard binds nothing.
  EXPECT_VAR_EQ(
    _ev(lisp, "(match-case '(dim 4 (int)) ((dim ? *rest) *rest))"),
    %((int)).var());
  // A binder too long for a compact Symbol reads as an lsym and still binds.
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(match-case '(tag 7) ((tag ?abcdefghij) ?abcdefghij) (else 0))")), 7);
  EXPECT_VAR_EQ(_ev(lisp, "(binder? '?abcdefghij)"), Symbol.var(<true>));
  EXPECT_VAR_EQ(_ev(lisp, "(binder? '?)"), nil.var());
  // A pattern describes a List shape, so an atom subject falls through.
  EXPECT_VAR_EQ(_ev(lisp, "(match 'atom '(?a ?b))"), nil.var());
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(match-case \"text\" ((?a ?b) 1) (else 0))")), 0);
  lisp.destroy();
}

static void lisp_bare_session_has_only_primitives(void) {
  Lisp lisp = Lisp.kernel();
  if (!EXPECT_NOT_NULL(lisp)) return;
  EXPECT_INT_EQ(_raised_code(lisp, "(defun answer () 42)"), <unbound>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "((lambda (x) x) 42)")), 42);
  lisp.destroy();
}

static void lisp_inferred_direct_binding(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  $lisp.bind(lisp, "greet", _lisp_bound_greet);
  EXPECT_STR_EQ(
    Var.string(lisp.eval(%(greet "Ada"))), "hello Ada"
  );
  lisp.bind("method-greet", _lisp_bound_greet);
  EXPECT_STR_EQ(Var.string(lisp.eval(%(method-greet "Ada"))), "hello Ada");
  Lisp.bind(lisp, "typed-greet", _lisp_bound_greet);
  EXPECT_STR_EQ(Var.string(lisp.eval(%(typed-greet "Ada"))), "hello Ada");
  Func callable = _lisp_bound_greet;
  int reads = 0;
  lisp.bind("handle-greet", (reads++, callable));
  EXPECT_INT_EQ(reads, 1);
  EXPECT_STR_EQ(Var.string(lisp.eval(%(handle-greet "Ada"))), "hello Ada");
  lisp.destroy();
}

static void lisp_group_install_and_typed_result(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  $lisp.install(lisp, test_policy);
  EXPECT_INT_EQ(Var.integer(lisp.eval(%(native-sum 19 23))), 42);
  List result = lisp.eval(%(native-pair "limit" 7));
  (String label, int value) = result;
  EXPECT_STR_EQ(label, "limit");
  EXPECT_INT_EQ(value, 7);
  lisp.destroy();
}

static void lisp_group_installs_into_separate_sessions(void) {
  Lisp first = Lisp.new(), second = Lisp.new();
  if (!EXPECT_NOT_NULL(first) || !EXPECT_NOT_NULL(second)) {
    first.destroy();
    second.destroy();
    return;
  }
  $lisp.install(first, test_policy);
  $lisp.install(second, test_policy);
  EXPECT_INT_EQ(Var.integer(first.eval(%(native-sum 1 2))), 3);
  EXPECT_INT_EQ(Var.integer(second.eval(%(native-sum 4 5))), 9);
  first.destroy();
  second.destroy();
}

static void lisp_inferred_binding_transfers_native_error(void) {
  Lisp lisp = Lisp.new();
  if (!EXPECT_NOT_NULL(lisp)) return;
  $lisp.bind(lisp, "raise-native", _lisp_bound_raise);
  int caught = 0;
  try lisp.eval(%(raise-native 17));
  catch %(format (value 17)): caught = 1;
  EXPECT_TRUE(caught);
  lisp.destroy();
}

static int source_storage_drops;

static void _source_storage_drop(void *storage) {
  (void) storage;
  source_storage_drops++;
}

static Var _source_storage_result(int value) {
  Lisp lisp = Lisp.active();
  int *local = Scope.malloc_finalized_in(
    lisp.automatic_storage(), sizeof(int), _source_storage_drop);
  *local = value;
  if (value < 0) raise %(format);
  int *result = Scope.malloc_in(lisp.result_storage(), sizeof(int));
  *result = *local;
  return (void *) result;
}

static int _source_storage_read(Var value) => *(int *) value.pointer();

static int _source_storage_fail(Lisp lisp, List failure) {
  int caught = 0;
  try lisp.eval(failure);
  catch %(format *): caught = 1;
  return caught;
}

static void lisp_source_frames_own_automatic_and_result_storage(void) {
  Lisp lisp = Lisp.kernel();
  $lisp.bind(lisp, "owned-result", _source_storage_result);
  $lisp.bind(lisp, "read-result", _source_storage_read);
  lisp.set_global(<owned>, lisp_source_function(
    _ev(lisp, "(lambda (x) (owned-result x))")));
  lisp.set_global(<read-owned>, lisp_source_function(
    _ev(lisp, "(lambda (x) (read-result (owned x)))")));
  List failure = %(owned -1);
  EXPECT_TRUE(_source_storage_fail(lisp, failure));
  source_storage_drops = 0;
  Var result = _ev(lisp, "(owned 17)");
  EXPECT_INT_EQ(source_storage_drops, 1);
  EXPECT_INT_EQ(_source_storage_read(result), 17);
  EXPECT_INT_EQ(_ev(lisp, "(read-owned 23)").int(), 23);
  EXPECT_INT_EQ(source_storage_drops, 2);
  ScopeStats before = Scope.stats();
  EXPECT_TRUE(_source_storage_fail(lisp, failure));
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(source_storage_drops, 3);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(_source_storage_read(result), 17);
  lisp.destroy();
}

static void lisp_binding_storage_belongs_to_session(void) {
  Lisp warm = Lisp.new();
  $lisp.bind(warm, "greet", _lisp_bound_greet);
  warm.destroy();
  ScopeStats before = Scope.stats();
  Lisp lisp = Lisp.new();
  $lisp.bind(lisp, "greet", _lisp_bound_greet);
  lisp.destroy();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);
  EXPECT_INT_EQ((int) after.live_allocations, (int) before.live_allocations);
}

/* Every conversion of a direct function shares one handle, so each session
   borrows it rather than freeing it on destroy. */
static void lisp_direct_function_binds_in_successive_sessions(void) {
  for (int i = 0; i < 2; i++) {
    Lisp lisp = Lisp.new();
    Lisp.bind(lisp, "greet", _lisp_bound_greet);
    EXPECT_STR_EQ(Var.string(lisp.eval(%(greet "Ada"))), "hello Ada");
    lisp.destroy();
  }
}

static void lisp_eval_file_runs_forms(void) {
  Path dir = Path.temp_dir(), forms = dir.join("forms.xlisp");
  try {
    Lisp lisp = Lisp.kernel();
    forms.write_text("(def z 7)\n// comment\nz\n");
    File source = File.open(forms, "r");
    EXPECT_INT_EQ(Var.integer(lisp.eval_file(source)), 7);
    source.close();
    forms.write_text("");
    source = File.open(forms, "r");
    EXPECT_TRUE(lisp.eval_file(source).is_nil());
    source.close();
    lisp.destroy();
  }
  finally dir.remove_tree();
}


static void lisp_eval_file_transfers_read_failure(void) {
  Lisp lisp = Lisp.kernel();
  File source = File.open("/dev/null", "w");
  if (!EXPECT_NOT_NULL(source)) {
    lisp.destroy();
    return;
  }
  int caught = 0;
  try lisp.eval_file(source);
  catch %(io-fail *): caught = 1;
  EXPECT_TRUE(caught);
  source.close();
  lisp.destroy();
}


static void lisp_eval_file_rejects_embedded_nul(void) {
  Lisp lisp = Lisp.kernel();
  File source = tmpfile();
  if (!EXPECT_NOT_NULL(source)) {
    lisp.destroy();
    return;
  }
  unsigned char bytes[] = {'1', '\0', '2'};
  EXPECT_INT_EQ(source.write(bytes, 1, sizeof(bytes)), sizeof(bytes));
  source.rewind();
  int caught = 0;
  try lisp.eval_file(source);
  catch %(bad-arg *): caught = 1;
  EXPECT_TRUE(caught);
  source.close();
  lisp.destroy();
}


static void lisp_bootstrap_arithmetic_and_strings(void) {
  Lisp lisp = _boot_session();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(let* ((x 6) (y (+ x 1))) (* x y))")),
                42);
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(+ \"Value: \" 7)")), "Value: 7");
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(lower \"ABC\")")), "abc");
  EXPECT_STR_EQ(Var.string(_ev(lisp,
                "(string-append \"minimal\" \"-\" \"lisp\")")),
                "minimal-lisp");
  EXPECT_FALSE(_ev(lisp, "(string? (string-append \"\" \"\"))").is_nil());
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(substring \"scheme\" 1 4)")), "che");
  EXPECT_FALSE(_ev(lisp, "(string? (substring \"scheme\" 1 1))").is_nil());
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(string-length \"scheme\")")), 6);
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(repr '(a 1))")), "(a 1)");
  EXPECT_FALSE(_ev(lisp, "(string? (str \"\"))").is_nil());
  EXPECT_FALSE(_ev(lisp, "(string? (string-downcase \"\"))").is_nil());
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(/ 8 2)")), 4);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(- 5)")), -5);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(/ 8)")), 0);
  EXPECT_FALSE(_ev(lisp, "(= 3 3 3)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(< 1 2 3)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(<= 1 1 2)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(> 3 2 1)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(>= 3 3 2)").is_nil());
  lisp.destroy();
}

/* Machine and Lisp frame storage is allocated on the session scope rather than
   the C stack. While it was a stack local, every evaluator frame reserved
   about 44 KB and recursion died with SIGSEGV past 88 levels -- inside the
   reach of the stdlib list primitives, which then recursed once per element.
   They are iterative now; the long lists below keep them so. */
static void lisp_deep_recursion_survives_stack(void) {
  Lisp lisp = _boot_session();
  _ev(lisp, "(def down (lambda (k) (if (= k 0) 0 (down (- k 1)))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(down 1000)")), 0);
  _ev(lisp, "(def slow (lambda (k . rest) (if (= k 0) 0 (slow (- k 1)))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(slow 1000)")), 0);
  _ev2(lisp, "(def build (lambda (k acc)",
             " (if (= k 0) acc (build (- k 1) (cons k acc)))))");
  _ev(lisp, "(def wide (build 5000 nil))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(length wide)")), 5000);
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp, "(length (map (lambda (v) v) wide))")), 5000);
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp, "(length (filter (lambda (v) true) wide))")), 5000);
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp, "(length (append wide (list 0)))")), 5001);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(length (reverse wide))")), 5000);
  _ev(lisp, "(def huge (build 300000 nil))");
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp, "(length (append huge (list 0)))")), 300001);
  lisp.destroy();
}

/* `(+ 1 (+ 1 ... 0))`, nested `depth` deep. */
static Var _nested_sum(int depth) {
  Var form = 0;
  for (int i = 0; i < depth; i++) form = %(+ 1 $form);
  return form;
}

/* Evaluating, quasiquoting, or capturing through a nested form nests C
   frames as a call does, so a form nested past the evaluator's share of the
   stack raises instead of overflowing. */
static void lisp_nested_forms_stop_at_the_stack_limit(void) {
  Lisp lisp = _boot_session();
  EXPECT_INT_EQ(Var.integer(lisp.eval(_nested_sum(1000))), 1000);
  // Bound the available stack so even small optimized capture frames reach it.
  unsigned long low = (unsigned long) __builtin_frame_address(0) - (256UL << 10);
  Var deep = _nested_sum(20000);
  List forms =
    %($deep (quasiquote $deep) ((lambda (x) (lambda () $deep)) 1));
  with (x2c_execution_stack_low = low) {
    foreach (Var form in forms) {
      int limited = 0;
      try lisp.eval(form);
      catch %(call-stack (operation "eval")): limited = 1;
      EXPECT_INT_EQ(limited, 1);
    }
  }
  EXPECT_INT_EQ(Var.integer(lisp.eval(_nested_sum(10))), 10);
  lisp.destroy();
}

static void lisp_mutual_tail_calls_run_in_constant_stack(void) {
  Lisp lisp = _boot_session();
  _ev(lisp,
    "(def even (lambda (n) "
    "(cond ((= n 0) true) (true (odd (- n 1)))))) "
    "(def odd (lambda (n) "
    "(cond ((= n 0) nil) (true (even (- n 1))))))");
  EXPECT_TRUE(_ev(lisp, "(even 10000)").truth());
  EXPECT_TRUE(_ev(lisp, "(even 10001)").is_nil());
  _ev(lisp,
    "(def count (lambda (n) "
    "(cond ((= n 0) 0) (true (+ 1 (count (- n 1)))))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(count 10)")), 10);

  _ev(lisp,
    "(def left (lambda (n . rest) "
    "(cond ((= n 0) rest) (true (right (- n 1) 17))))) "
    "(def right (lambda (n . rest) "
    "(cond ((= n 0) rest) (true (left (- n 1) 17)))))");
  EXPECT_VAR_EQ(_ev(lisp, "(left 10000)"), %(17).var());
  EXPECT_VAR_EQ(_ev(lisp, "(left 10001)"), %(17).var());
  lisp.call_budget(100);
  EXPECT_INT_EQ(_raised_code(lisp, "(left 1000)"), <call-stack>);
  EXPECT_VAR_EQ(_ev(lisp, "(left 10)"), %(17).var());
  lisp.destroy();
}

static void lisp_tail_arguments_macros_and_captures(void) {
  Lisp lisp = _session();
  _ev(lisp,
    "(def wrap (macro (e) e)) "
    "(def last (lambda (a b . rest) b)) "
    "(def start (lambda () (wrap (last (log! 1) (log! 2)))))");
  order_log[0] = 0;
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(start)")), 2);
  EXPECT_STR_EQ(String.new(order_log), "12");
  _ev(lisp,
    "(def handoff (lambda (f . rest) f)) "
    "(def capture (lambda (value) (handoff (lambda () value)))) "
    "(def kept (capture '(3 4 5)))");
  EXPECT_VAR_EQ(_ev(lisp, "(kept)"), %(3 4 5).var());
  EXPECT_INT_EQ(_raised_code(lisp,
    "((lambda () (last (log! 3) missing)))"), <unbound>);
  EXPECT_INT_EQ(_raised_code(lisp, "((lambda () (last 1)))"), <bad-arity>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(start)")), 2);
  lisp.destroy();
}

static Lisp tail_reentry_session;

static Var _native_tail_reenter(Var value) {
  Var nested = _ev(tail_reentry_session,
    "((lambda (x) ((lambda (y . rest) y) x)) 7)");
  return _native_add2(value, nested);
}

static void lisp_tail_calls_allow_native_reentry(void) {
  Lisp lisp = _session();
  Lisp previous = tail_reentry_session;
  tail_reentry_session = lisp;
  defer tail_reentry_session = previous;
  _install(lisp, "reenter", _native_tail_reenter,
    %((func (("Var"))) "Var"));
  _ev(lisp,
    "(def finish (lambda (x . rest) x)) "
    "(def start (lambda () (finish (reenter 5))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(start)")), 12);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(start)")), 12);
  lisp.destroy();
}

/* The nine variadic arithmetic operators are native so compiled calls
   avoid evaluator dispatch for variadic lambdas. These Lisp definitions
   provide a reference implementation; compare every result and raised code. */
static void _same(Lisp lisp, const char *fresh, const char *old) {
  Symbol left = _raised_code(lisp, fresh), right = _raised_code(lisp, old);
  EXPECT_INT_EQ((int) left, (int) right);
  if (!left) EXPECT_VAR_EQ(_ev(lisp, fresh), _ev(lisp, old));
}

static void lisp_native_operators_match_their_lisp_definitions(void) {
  Lisp lisp = _boot_session();
  _ev2(lisp, "(defun o+ (. v) (if (null? v) 0 (foldl _add ",
             "(if (string? (car v)) \"\" 0) v)))");
  _ev2(lisp, "(defun o- (. v) (cond ((null? v) (sub)) ((null? (cdr v)) ",
             "(sub 0 (car v))) (true (foldl sub (car v) (cdr v)))))");
  _ev(lisp, "(defun o* (. v) (foldl mul 1 v))");
  _ev2(lisp, "(defun o/ (. v) (cond ((null? v) (div)) ((null? (cdr v)) ",
             "(div 1 (car v))) (true (foldl div (car v) (cdr v)))))");
  _ev2(lisp, "(defun oe (a b . r) (if (eq? (_compare a b) 0) ",
             "(if (null? r) true (apply oe (cons b r))) false))");
  _ev2(lisp, "(defun ol (a b . r) (if (eq? (_compare a b) -1) ",
             "(if (null? r) true (apply ol (cons b r))) false))");
  _ev2(lisp, "(defun ole (a b . r) (if (eq? (_compare a b) 1) false ",
             "(if (null? r) true (apply ole (cons b r)))))");
  _ev2(lisp, "(defun og (a b . r) (if (eq? (_compare a b) 1) ",
             "(if (null? r) true (apply og (cons b r))) false))");
  _ev2(lisp, "(defun oge (a b . r) (if (eq? (_compare a b) -1) false ",
             "(if (null? r) true (apply oge (cons b r)))))");

  _same(lisp, "(+)", "(o+)");
  _same(lisp, "(+ 5)", "(o+ 5)");
  _same(lisp, "(+ 1 2 3)", "(o+ 1 2 3)");
  _same(lisp, "(+ \"a\" \"b\" \"c\")", "(o+ \"a\" \"b\" \"c\")");
  _same(lisp, "(+ \"x\" 1)", "(o+ \"x\" 1)");
  _same(lisp, "(+ 1 nil)", "(o+ 1 nil)");
  _same(lisp, "(apply + '(10 20 12))", "(apply o+ '(10 20 12))");
  _same(lisp, "(-)", "(o-)");
  _same(lisp, "(- 7)", "(o- 7)");
  _same(lisp, "(- 10 3 2)", "(o- 10 3 2)");
  _same(lisp, "(*)", "(o*)");
  _same(lisp, "(* 2 3 4)", "(o* 2 3 4)");
  _same(lisp, "(/)", "(o/)");
  _same(lisp, "(/ 4)", "(o/ 4)");
  _same(lisp, "(/ 100 5 2)", "(o/ 100 5 2)");
  _same(lisp, "(= 1)", "(oe 1)");
  _same(lisp, "(= 1 1 1)", "(oe 1 1 1)");
  _same(lisp, "(= 1 2)", "(oe 1 2)");
  _same(lisp, "(= \"a\" \"a\")", "(oe \"a\" \"a\")");
  _same(lisp, "(< 1 2 3)", "(ol 1 2 3)");
  _same(lisp, "(< 1 3 2)", "(ol 1 3 2)");
  _same(lisp, "(<= 1 1 2)", "(ole 1 1 2)");
  _same(lisp, "(<= 2 1)", "(ole 2 1)");
  _same(lisp, "(> 3 2 1)", "(og 3 2 1)");
  _same(lisp, "(> 1 2)", "(og 1 2)");
  _same(lisp, "(>= 2 2 1)", "(oge 2 2 1)");
  _same(lisp, "(>= 1 2)", "(oge 1 2)");
  lisp.destroy();
}

static void lisp_generated_filter(void) {
  for (int embedded = 0; embedded < 2; embedded++) {
    auto lisp = embedded ? Lisp.new() : _boot_session();
    _install(lisp, "log!", _native_log, %((func (("Var"))) "Var"));
    EXPECT_VAR_EQ(_ev(lisp, "(filter (lambda (x) 0) '(1 2 3))"),
                  _ev(lisp, "'(1 2 3)"));
    EXPECT_VAR_EQ(_ev(lisp, "(filter (lambda (x) \"\") '(1 2 3))"),
                  _ev(lisp, "'(1 2 3)"));
    EXPECT_TRUE(_ev(lisp, "(filter (lambda (x) nil) '(1 2 3))").is_nil());
    order_log[0] = 0;
    EXPECT_TRUE(_ev(lisp, "(filter log! '())").is_nil());
    EXPECT_INT_EQ(order_log[0], 0);
    EXPECT_VAR_EQ(_ev(lisp, "(filter log! '(1 2 3))"), _ev(lisp, "'(1 2 3)"));
    EXPECT_STR_EQ(String.new(order_log), "123");
    _ev(lisp, "(def car (lambda (x) 99))");
    _ev(lisp, "(def cdr (lambda (x) nil))");
    _ev(lisp, "(def cons (lambda (a b) nil))");
    EXPECT_VAR_EQ(_ev(lisp, "(filter (lambda (x) true) '(1 2 3))"),
                  _ev(lisp, "'(1 2 3)"));
    _ev(lisp, "(def filter (lambda (p xs) 'changed))");
    EXPECT_VAR_EQ(_ev(lisp, "(filter log! '(1 2 3))"), _ev(lisp, "'changed"));
  }
}

static void lisp_generated_algorithms(void) {
  for (int embedded = 0; embedded < 2; embedded++) {
    auto lisp = embedded ? Lisp.new() : _boot_session();
    _install(lisp, "log!", _native_log, %((func (("Var"))) "Var"));
    order_log[0] = 0;
    EXPECT_VAR_EQ(_ev(lisp, "(map log! '(1 2 3))"), _ev(lisp, "'(1 2 3)"));
    EXPECT_STR_EQ(String.new(order_log), "123");
    order_log[0] = 0;
    EXPECT_INT_EQ(Var.integer(_ev(lisp,
      "(foldl (lambda (a x) (+ (* a 10) (log! x))) 0 '(1 2 3))")), 123);
    EXPECT_STR_EQ(String.new(order_log), "123");
    order_log[0] = 0;
    EXPECT_TRUE(_ev(lisp, "(map log! nil)").is_nil());
    EXPECT_INT_EQ(Var.integer(_ev(lisp,
      "(foldl (lambda (a x) (log! x)) 7 nil)")), 7);
    EXPECT_INT_EQ(order_log[0], 0);

    EXPECT_VAR_EQ(_ev(lisp, "(assoc 'key '(7 nil other (key 9)))"),
                  _ev(lisp, "'(key 9)"));
    EXPECT_TRUE(_ev(lisp, "(assoc 'missing '(7 nil other (key 9)))").is_nil());
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(append 7)")), 7);
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(append nil nil 7)")), 7);
    EXPECT_INT_EQ(_raised_code(lisp, "(append 7 '(1))"), <bad-types>);
    EXPECT_TRUE(_ev(lisp, "(eq? not null?)").is_nil());
    EXPECT_TRUE(_ev(lisp, "(not 0)").is_nil());
    EXPECT_TRUE(_ev(lisp, "(null? 0)").is_nil());
    EXPECT_VAR_EQ(_ev(lisp, "(not nil)"), Symbol.var(<true>));
    EXPECT_VAR_EQ(_ev(lisp, "(null? nil)"), Symbol.var(<true>));
    EXPECT_VAR_EQ(_ev(lisp, "(_binders '(?a (*b ?a) ? * ?abcdefghij))"),
                  _ev(lisp, "'(?a *b ?a ?abcdefghij)"));
    EXPECT_VAR_EQ(_ev(lisp, "(_binder-lets 'subject '(?a *b ?a))"),
      _ev(lisp, "'((?a (bound subject '?a)) (*b (bound subject '*b)) "
                "(?a (bound subject '?a)))"));
    EXPECT_VAR_EQ(_ev(lisp, "(_binders '?a)"), _ev(lisp, "'(?a)"));
    EXPECT_TRUE(_ev(lisp, "(_binders 42)").is_nil());
    EXPECT_TRUE(_ev(lisp, "(_binders nil)").is_nil());
    EXPECT_TRUE(_ev(lisp, "(_binder-lets 'subject nil)").is_nil());
    EXPECT_INT_EQ(_raised_code(lisp, "(_binder-lets 'subject 42)"),
                  <bad-types>);
  }
}

static void lisp_bootstrap_collections_and_macros(void) {
  Lisp lisp = _boot_session();
  EXPECT_VAR_EQ(_ev(lisp, "(map (lambda (x) (* x x)) '(1 2 3))"),
                _ev(lisp, "'(1 4 9)"));
  EXPECT_VAR_EQ(_ev(lisp, "(filter (lambda (x) (> x 1)) '(1 2 3))"),
                _ev(lisp, "'(2 3)"));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(foldl + 0 '(10 20 12))")), 42);
  EXPECT_VAR_EQ(_ev(lisp, "(append '(1 2) '(3 4))"), _ev(lisp, "'(1 2 3 4)"));
  EXPECT_VAR_EQ(_ev(lisp, "(reverse '(1 2 3))"), _ev(lisp, "'(3 2 1)"));
  EXPECT_VAR_EQ(_ev(lisp, "(member 2 '(1 2 3))"), _ev(lisp, "'(2 3)"));
  EXPECT_VAR_EQ(_ev(lisp, "(assoc 'b '((a 1) (b 2)))"), _ev(lisp, "'(b 2)"));
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(cadr (assoc '?x (match '(1 2) '(?x ?y))))")), 1);
  EXPECT_VAR_EQ(
    _ev(lisp, "(cadr (assoc '?value (match '(same same) '(?value ?value))))"),
    _ev(lisp, "'same")
  );
  EXPECT_TRUE(_ev(lisp, "(match '(same other) '(?value ?value))").is_nil());
  EXPECT_VAR_EQ(
    _ev(lisp,
      "(cadr (assoc '*same (match '(a pivot a) '(*same pivot *same))))"),
    _ev(lisp, "'(a)")
  );
  EXPECT_TRUE(_ev(lisp, "(match '(a pivot b) '(*same pivot *same))").is_nil());
  EXPECT_FALSE(_ev(lisp, "(match '(literal) '(literal))").is_nil());
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
                "(length (match '(literal) '(literal)))")), 1);
  _ev(lisp, "(def match 17)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "match")), 17);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(length '(1 2 3))")), 3);

  _ev(lisp, "(def touched 0)");
  EXPECT_TRUE(_ev(lisp, "(and false (def touched 1))").is_nil());
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "touched")), 0);
  EXPECT_VAR_EQ(_ev(lisp, "(or true (def touched 2))"), _ev(lisp, "true"));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "touched")), 0);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(and 1 2 3)")), 3);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(or nil 0 3)")), 0);
  lisp.destroy();
}

static void lisp_bootstrap_predicates_are_exact(void) {
  Lisp lisp = _boot_session();
  Array array = [];
  Map map = {};
  lisp.set_global("array-value", array);
  lisp.set_global("map-value", map);

  EXPECT_FALSE(_ev(lisp, "(list? nil)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(list? '(1))").is_nil());
  EXPECT_FALSE(_ev(lisp, "(pair? '(1))").is_nil());
  EXPECT_TRUE(_ev(lisp, "(pair? nil)").is_nil());
  EXPECT_TRUE(_ev(lisp, "(list? array-value)").is_nil());
  EXPECT_TRUE(_ev(lisp, "(list? map-value)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(atom? array-value)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(number? 1.5)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(string? \"x\")").is_nil());
  EXPECT_FALSE(_ev(lisp, "(symbol? 'x)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(procedure? +)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(procedure? (lambda (x) x))").is_nil());
  lisp.destroy();
}

static void lisp_standard_environment_includes_io(void) {
  Path dir = Path.temp_dir(), io = dir.join("io.txt");
  try {
    for (int embedded = 0; embedded < 2; embedded++) {
      Lisp lisp = embedded ? Lisp.new() : _boot_session();
      EXPECT_INT_EQ(Var.integer(_ev(lisp, "(fib 8)")), 21);
      EXPECT_VAR_EQ(_ev(lisp, "(sort '(3 1 2))"), _ev(lisp, "'(1 2 3)"));
      EXPECT_VAR_EQ(_ev(lisp, "(subst 'x 'a '(a (b a)))"),
                    _ev(lisp, "'(x (b x))"));
      EXPECT_FALSE(
        _ev(lisp, %"(write-file \"$io\" \"minimal sdk\")").is_nil());
      EXPECT_STR_EQ(Var.string(_ev(lisp, %"(read-file \"$io\")")),
                    "minimal sdk");
      EXPECT_FALSE(_ev(lisp, %"(write-file \"$io\" \"\")").is_nil());
      Var empty = _ev(lisp, %"(read-file \"$io\")");
      EXPECT_TRUE(empty is <string>);
      EXPECT_NULL(empty.string());
      lisp.destroy();
    }
  }
  finally dir.remove_tree();
}

static void lisp_standard_environment_uses_library_operations(void) {
  Lisp lisp = Lisp.new();
  _install(lisp, "no-value", _native_void,
           %((func ((void))) "Var"));
  Var value = void;
  EXPECT_TRUE(lisp.try_get("Map.new", value));

  EXPECT_VAR_EQ(_ev(lisp, "(List.getindex '(a b c) 1)"), _ev(lisp, "'b"));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(List.index '(a b c) 'c)")), 2);
  EXPECT_VAR_EQ(_ev(lisp, "(Array.list (List.array '(a b)))"),
                _ev(lisp, "'(a b)"));
  EXPECT_STR_EQ(Var.string(_ev(lisp, "(String.join \"-\" '(\"a\" \"b\"))")),
                "a-b");
  EXPECT_STR_EQ(Var.string(_ev(
    lisp, "(String.format \"%s=%04d\" \"answer\" 42)")),
    "answer=0042");
  EXPECT_VAR_EQ(_ev(lisp, "(String.split \"a b\" \" \")"),
                _ev(lisp, "'(\"a\" \"b\")"));
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(Var.convert 3.9 'i32)")), 3);
  EXPECT_VAR_EQ(_ev(lisp, "(Var.parse \"hey\" 'symbol)"), _ev(lisp, "'hey"));

  /* A Map built here is the library's Map, so the entries read back as
     ordinary pairs. */
  EXPECT_VAR_EQ(
    _ev(lisp, "(let ((m (Map.new)))"
              "  (begin (Map.setindex m 'a 1) (Map.setindex m 'b 2)"
              "         (List.sort (Map.list m))))"),
    _ev(lisp, "'((a 1) (b 2))"));
  EXPECT_VAR_EQ(
    _ev(lisp, "(List.map '(1 2 3) (lambda (x) (+ x 10)))"),
    _ev(lisp, "'(11 12 13)"));
  EXPECT_VAR_EQ(
    _ev(lisp, "(List.filter '(0 () 2) (lambda (x) x))"),
    _ev(lisp, "'(0 2)"));
  EXPECT_FALSE(_ev(lisp, "(List.any '(0) (lambda (x) x))").is_nil());
  EXPECT_FALSE(_ev(lisp, "(List.all '(0) (lambda (x) x))").is_nil());
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp,
      "(List.foldl '(1 2 3) (no-value) (lambda (a b) (+ a b)))")),
    6);
  EXPECT_TRUE(_ev(lisp, "(List.foldl '() (no-value) nil)") is void);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(List.foldl '(4 5) (no-value) nil)"), <bad-arg>);
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(List.foldl '(4) (no-value) nil)")), 4);
  EXPECT_INT_EQ(_raised_code(lisp, "(String.map \"abc\" nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(lisp, "(String.filter \"abc\" nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.next (Iter.map (range 1 3 1) nil))"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.next (Iter.filter (range 1 3 1) nil))"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.foldl (range 1 3 1) 0 nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(lisp, "(List.any '(4) nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(lisp, "(List.all '(4) nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(lisp, "(List.find '(4) nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.any (range 1 3 1) nil)"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.next (Iter.scan (range 1 3 1) 0 nil))"), <bad-arg>);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Iter.next (Iter.map2 (range 1 3 1) (range 1 3 1) nil))"),
    <bad-arg>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(List.any '() nil)")), 0);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(List.all '() nil)")), 1);
  EXPECT_TRUE(_ev(lisp, "(List.find '() nil)") is void);
  EXPECT_INT_EQ(Var.integer(
    _ev(lisp, "(List.find '(0 2) (lambda (x) x))")), 0);
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(Array.find (List.array '(0 20 30)) (lambda (x) (> x 10)))")), 20);
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(Array.find (List.array '(0 20)) (lambda (x) x))")), 0);
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(Array.index (List.array '(0 20)) 20)")), 1);
  EXPECT_INT_EQ(_raised_code(
    lisp, "(Array.find (List.array '(0 20)) nil)"), <bad-arg>);
  EXPECT_TRUE(_ev(lisp, "(Array.find (List.array '()) nil)") is void);
  EXPECT_VAR_EQ(_ev(lisp, "(Iter.list (range 3))"), _ev(lisp, "'(0 1 2 3)"));
  EXPECT_VAR_EQ(_ev(lisp, "(Iter.list (range 1 3))"), _ev(lisp, "'(1 2 3)"));
  EXPECT_VAR_EQ(_ev(lisp, "(Iter.list (range 3 1 -1))"), _ev(lisp, "'(3 2 1)"));
  EXPECT_VAR_EQ(
    _ev(lisp, "(Iter.list (Iter.map (range 1 3 1)"
              "                     (lambda (x) (+ x 20))))"),
    _ev(lisp, "'(21 22 23)"));
  EXPECT_VAR_EQ(
    _ev(lisp, "(Iter.list (Iter.filter (range 1 3 1) (lambda (x) 0)))"),
    _ev(lisp, "'(1 2 3)"));
  EXPECT_STR_EQ(
    Var.string(_ev(lisp, "(String.filter \"abc\" (lambda (x) 0))")),
    "abc");
  EXPECT_TRUE(_ev(lisp,
    "(Iter.next (Iter.head (range 1 3 1) 0))") is void);
  EXPECT_TRUE(_ev(lisp,
    "(Iter.find (range 1 3 1) (lambda (x) (no-value)))") is void);
  EXPECT_INT_EQ(Var.integer(_ev(lisp,
    "(Iter.foldl (range 1 3 1) (no-value) (lambda (a b) (+ a b)))")),
    6);
  EXPECT_TRUE(_ev(lisp,
    "(Iter.min (Iter.head (range 1 3 1) 0))") is void);
  EXPECT_TRUE(_ev(lisp,
    "(Iter.max (Iter.head (range 1 3 1) 0))") is void);
  lisp.destroy();
}

static void lisp_iterator_callbacks_share_the_entry_budget(void) {
  Lisp lisp = _boot_session();
  lisp.call_budget(40);
  EXPECT_INT_EQ(
    _raised_code(
      lisp,
      "(Iter.count (Iter.map (range 1 200 1) (lambda (x) x)))"),
    <call-stack>);
  lisp.destroy();
}

static void lisp_iterator_callbacks_stay_with_their_session(void) {
  Lisp first = _boot_session(), second = _boot_session();
  Var iter = _ev(first,
    "(Iter.map (range 1 3 1) (lambda (x) (+ x 1)))");
  second.set_global("foreign-iter", iter);
  EXPECT_INT_EQ(
    _raised_code(second, "(Iter.list foreign-iter)"), <bad-state>);
  second.destroy();
  first.destroy();
}

static void lisp_callback_arguments_precede_session_checks(void) {
  auto lisp = _boot_session();
  Iter mapped = _ev(lisp,
    "(Iter.map (range 1 3 1) (lambda (x) (+ x 1)))");
  Func unary = mapped.aux;
  int value = 7, caught = 0;
  FuncArg args[2] = {
    FuncArg.reference(&value, %(int)),
    FuncArg.reference(&value, %(int))
  };
  try unary.apply(1, args);
  catch %(bad-types (sig ?) (index ?index) *): {
    EXPECT_INT_EQ(index.integer(), 0);
    caught++;
  }
  try unary.apply_value(7);
  catch %(bad-state (operation "Lisp callback") *): caught++;
  Iter scanned = _ev(lisp,
    "(Iter.scan (range 1 3 1) 0 (lambda (a b) (- a b)))");
  Func binary = scanned.aux;
  try binary.apply(2, args);
  catch %(bad-types (sig ?) (index ?index) *): {
    EXPECT_INT_EQ(index.integer(), 0);
    caught++;
  }
  Func map = _ev(lisp, "(bind \"List_map\" nil)");
  try map.apply(2, args);
  catch %(bad-types (sig ?) (index ?index) *): {
    EXPECT_INT_EQ(index.integer(), 0);
    caught++;
  }
  EXPECT_INT_EQ(caught, 4);
  lisp.set_global("retained-map", mapped);
  lisp.set_global("retained-scan", scanned);
  EXPECT_VAR_EQ(_ev(lisp, "(Iter.list retained-map)"), %(2 3 4).var());
  EXPECT_VAR_EQ(_ev(lisp, "(Iter.list retained-scan)"), %(-1 -3 -6).var());
}

static void lisp_iterator_storage_leaves_with_the_session(void) {
  Lisp warm = _boot_session();
  _ev(warm, "(Iter.list (Iter.map (range 1 3 1) (lambda (x) x)))");
  warm.destroy();

  ScopeStats before = Scope.stats();
  for (int i = 0; i < 3; i++) {
    Lisp lisp = _boot_session();
    _ev(lisp, "(Iter.list (Iter.map (range 1 3 1) (lambda (x) x)))");
    lisp.destroy();
  }
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);
}

static void lisp_bootstrap_import_uses_current_session(void) {
  Path dir = Path.temp_dir(), script = dir.join("import.xlisp");
  Path missing = dir.join("missing.xlisp");
  try {
    script.write_text("(def imported 73)\nimported\n");
    Lisp lisp = _boot_session();
    EXPECT_INT_EQ(Var.integer(_ev(lisp, %"(import \"$script\")")), 73);
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "imported")), 73);
    EXPECT_INT_EQ(_raised_code(lisp, %"(import \"$missing\")"),
                  <not-found>);
    lisp.destroy();
  }
  finally dir.remove_tree();
}

static void lisp_sessions_release_scopes(void) {
  Lisp warm = Lisp.kernel();
  warm.eval_string("(def w (lambda (a) a)) (w 4)");
  warm.destroy();
  ScopeStats before = Scope.stats();
  for (int i = 0; i < 3; i++) {
    Lisp lisp = Lisp.kernel();
    lisp.eval_string("(def w (lambda (a) a)) (w 4)");
    lisp.destroy();
  }
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ((int) after.live_scopes, (int) before.live_scopes);
}

// Evaluator semantics: scoping, effect order, macro rebinding, tail calls.

static Var _sem_add(Var a, Var b) => a.binary(<+>, b);

static Lisp _sem_session(void) {
  Lisp lisp = Lisp.kernel();
  _install(lisp, "add", _sem_add, %((func (("Var") ("Var"))) "Var"));
  _install(lisp, "log!", _native_log, %((func (("Var"))) "Var"));
  _ev(lisp, "(def helper (lambda (x bias) (add x bias)))");
  _ev(lisp, "(def make-brancher (lambda (bias)"
            " (lambda (x) (cond (x (helper x bias)) (1 bias)))))");
  _ev(lisp, "(def brancher (make-brancher 5))");
  return lisp;
}

static void lisp_free_names_are_lexical(void) {
  Lisp lisp = _sem_session();
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(brancher 7)")), 12);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(brancher 0)")), 5);
  _ev(lisp, "(def wrapper (lambda (add) (brancher 7)))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(wrapper 99)")), 12);
  _ev(lisp, "(def helper 42)");
  EXPECT_INT_EQ(_raised_code(lisp, "(brancher 7)"), <not-call>);
  EXPECT_INT_EQ(_raised_code(lisp, "(brancher 1 2)"), <bad-arity>);
  lisp.destroy();

  lisp = Lisp.new();
  _ev(lisp, "(def x 1)");
  _ev(lisp, "(defun read-x () x)");
  _ev(lisp, "(defun mid (x) (read-x))");
  _ev(lisp, "(defun local-read (v) (let ((x v)) (read-x)))");
  _ev(lisp, "(defun local-closure (v) (let ((x v)) (lambda () (+ x 0))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(mid 99)")), 1);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(local-read 9)")), 1);
  _ev(lisp, "(def saved (local-closure 11))");
  _ev(lisp, "(local-closure 22)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(saved)")), 11);
  lisp.destroy();
}

static void lisp_arguments_run_left_to_right(void) {
  Lisp lisp = _sem_session();
  order_log[0] = 0;
  _ev(lisp, "(def observer (lambda (a b) b))");
  _ev(lisp, "(def nested (lambda (x) (observer (log! 5) (log! 6))))");
  _ev(lisp, "(observer (log! 1) (log! 2))");
  _ev(lisp, "(nested 1)");
  _ev(lisp, "(def ordered (lambda () ((lambda (a b) b) (log! 3) (log! 4))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(ordered)")), 4);
  EXPECT_STR_EQ(String.new(order_log), "125634");
  order_log[0] = 0;
  _ev(lisp, "(def dotted (lambda () ((lambda (x . rest) x) (log! 1) 2)))");
  _ev(lisp, "(def wrong (lambda () ((lambda (x) x) (log! 2) (log! 3))))");
  _ev(lisp, "(def malformed (lambda () ((lambda 1 2) (log! 4))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(dotted)")), 1);
  EXPECT_INT_EQ(_raised_code(lisp, "(wrong)"), <bad-arity>);
  EXPECT_INT_EQ(_raised_code(lisp, "(malformed)"), <bad-sig>);
  EXPECT_STR_EQ(String.new(order_log), "123");
  lisp.destroy();
}

static void lisp_local_bindings(void) {
  Lisp lisp = Lisp.new();
  _ev(lisp, "(defun parallel (x) (let ((x 2) (y x)) y))");
  _ev(lisp, "(defun sequential (x) (let* ((x 2) (y x)) y))");
  _ev(lisp, "(defun shadow (x) (let ((x 2)) (let ((x 3)) x)))");
  _ev(lisp, "(defun duplicate () ((lambda (x x) x) 2 3))");
  _ev(lisp, "(defun pick (e) (match-case e ((tag ?v) ?v) (else 0)))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(parallel 7)")), 7);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(sequential 7)")), 2);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(shadow 7)")), 3);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(duplicate)")), 3);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(pick '(tag 7))")), 7);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(pick '(other 7))")), 0);
  _ev(lisp, "(defmacro match-case (e . cases) 31)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(pick '(tag 7))")), 31);
  _ev(lisp, "(defmacro let (bindings body) 41)");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(parallel 8)")), 41);
  lisp.destroy();

  lisp = Lisp.new();
  _ev(lisp, "(defun count-local (n)"
            " (let ((saved n))"
            " (if (= saved 0) 0 (+ 1 (count-local (- saved 1))))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(count-local 140)")), 140);
  lisp.destroy();
}

static void lisp_macros_expand_at_each_call(void) {
  Lisp lisp = Lisp.new();
  _ev(lisp, "(def y 1)");
  _ev(lisp, "(def count 0)");
  _ev(lisp, "(defmacro get-y () (list 'quote y))");
  _ev(lisp, "(defun quoted-y () (list 'quote y))");
  _ev(lisp, "(defmacro helper-y () (quoted-y))");
  _ev(lisp, "(defmacro counted-y ()"
            " (cond ((def count (+ count 1)) (list 'quote y))))");
  _ev(lisp, "(defun direct (v) (let ((y v)) (get-y)))");
  _ev(lisp, "(defun indirect (v) (let ((y v)) (helper-y)))");
  _ev(lisp, "(defun counted () (let ((y 42)) (counted-y)))");
  for (int i = 0; i < 3; i++) {
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(direct 7)")), 1);
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(indirect 9)")), 1);
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(counted)")), 1);
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "count")), i + 1);
  }
  _ev(lisp, "(defun pick (a b) (if a a b))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(pick 1 2)")), 1);
  _ev(lisp, "(defmacro if (c x y) `(cond (,c ,y) (true ,x)))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(pick 1 2)")), 2);
  _ev(lisp, "(def version 10)");
  _ev(lisp, "(defmacro versioned () (list 'quote version))");
  _ev(lisp, "(defun read-version (ignored) (versioned))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(read-version ())")), 10);
  EXPECT_INT_EQ(
    Var.integer(_ev(lisp, "(read-version (def version 40))")), 40);
  _ev(lisp, "(defmacro fresh () (list 'quote (lambda () 7)))");
  Var first = _ev(lisp, "(fresh)"), second = _ev(lisp, "(fresh)");
  EXPECT_TRUE(first != second);
  EXPECT_INT_EQ(Var.integer(lisp.apply(second, %())), 7);
  lisp.destroy();

  lisp = _sem_session();
  order_log[0] = 0;
  _ev(lisp, "(def effect (macro () (cond ((log! 1) 42))))");
  _ev(lisp, "(def choose (lambda (flag)"
            " ((lambda (x) (cond (flag (effect)) (1 x))) 7)))");
  _ev(lisp, "(def forever (macro () (forever)))");
  _ev(lisp, "(def skip (lambda (flag) (cond (flag (forever)) (1 9))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(choose ())")), 7);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(skip ())")), 9);
  EXPECT_INT_EQ(order_log[0], 0);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(choose 1)")), 42);
  EXPECT_STR_EQ(String.new(order_log), "1");
  lisp.destroy();
}

static void lisp_rebound_specials_take_effect(void) {
  const char *names[] = { "quote", "cond", "quasiquote" };
  const char *forms[] = { "(quote 7)", "(cond (1 7))", "(quasiquote (7))" };
  for (int special = 0; special < 3; special++) {
    Lisp lisp = _sem_session();
    String name = String.new(names[special]);
    String form = String.new(forms[special]);
    _ev(lisp, "(def replacement (macro (x) 99))");
    _ev(lisp, %"(def f (lambda (x) $(form)))");
    _ev(lisp, "(f 0)");
    order_log[0] = 0;
    EXPECT_INT_EQ(Var.integer(_ev(lisp, "(f (cond ((log! 1) " +
                                  %"(def $(name) replacement))))")), 99);
    EXPECT_STR_EQ(String.new(order_log), "1");
    lisp.destroy();
  }

  Lisp lisp = Lisp.kernel();
  _ev(lisp, "(def replacement (macro (x) 99))");
  _ev(lisp, "(def f (lambda (flag) (cond (flag (quasiquote "
            "((unquote (cond ((def quote replacement) 5))) "
            "(unquote (quote 7))))) (1 0))))");
  EXPECT_TRUE(_ev(lisp, "(f 1)") == %(5 99));
  lisp.destroy();

  lisp = Lisp.kernel();
  _ev(lisp, "(def side 0) (def f (lambda (flag) (cond (flag "
            "(quasiquote ((unquote-splicing 7) "
            "(unquote (def side 1))))) (1 0))))");
  EXPECT_INT_EQ(_raised_code(lisp, "(f 1)"), <bad-types>);
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "side")), 0);
  _ev(lisp, "(def g (lambda (x) (quasiquote ((unquote-splicing x)))))");
  Var original = _ev(lisp, "(def xs (quote (1 2 3)))");
  EXPECT_TRUE(_ev(lisp, "(g xs)").u64 == original.u64);
  lisp.destroy();
}

static void lisp_tail_calls_stay_flat(void) {
  Lisp lisp = Lisp.new();
  _ev(lisp, "(defun cd (n a) (if (= n 0) a (cd (- n 1) (+ a 1))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(cd 100000 0)")), 100000);
  _ev(lisp, "(defun seen (n) "
            "(cond ((= n 0) 7) ((def last n) (seen (- n 1)))))");
  EXPECT_INT_EQ(Var.integer(_ev(lisp, "(seen 100000)")), 7);
  _ev(lisp, "(def old cd)");
  _ev(lisp, "(def cd 5)");
  EXPECT_INT_EQ(_raised_code(lisp, "(old 3 0)"), <not-call>);
  lisp.destroy();
}


static void lisp_polymorphic_collections(void) {
  Lisp lisp = auto Lisp.new();
  _ev(lisp, "(def a (List.array '(1 2 3)))");
  _ev(lisp, "(def m (Json.parse \"{\\\"a\\\":2}\"))");
  EXPECT_INT_EQ(_ev(lisp, "(len a)").integer(), 3);
  EXPECT_INT_EQ(_ev(lisp, "(length m)").integer(), 1);
  EXPECT_INT_EQ(_ev(lisp, "(get a 1)").integer(), 2);
  EXPECT_INT_EQ(_ev(lisp, "(ref m \"a\")").integer(), 2);
  EXPECT_VAR_EQ(_ev(lisp, "(keys m)"), %("a").var());
  EXPECT_VAR_EQ(_ev(lisp, "(values m)"), %(2).var());
  EXPECT_FALSE(_ev(lisp, "(contains? m \"a\")").is_nil());
  EXPECT_FALSE(_ev(lisp, "(array? a)").is_nil());
  EXPECT_FALSE(_ev(lisp, "(map? m)").is_nil());
  EXPECT_TRUE(_ev(lisp, "(array? m)").is_nil());
  EXPECT_VAR_EQ(_ev(lisp, "(Array.list (reverse a))"), %(3 2 1).var());
  EXPECT_VAR_EQ(_ev(lisp, "(Array.list a)"), %(1 2 3).var());
  EXPECT_STR_EQ(_ev(lisp, "(reverse \"abc\")").string(), "cba");
  EXPECT_VAR_EQ(_ev(lisp, "(Array.list (map (lambda (x) (+ x 1)) a))"),
                %(2 3 4).var());
  EXPECT_VAR_EQ(_ev(lisp, "(Array.list (filter (lambda (x) (> x 1)) a))"),
                %(2 3).var());
  EXPECT_INT_EQ(_ev(lisp, "(foldl - 10 a)").integer(), 4);
  EXPECT_INT_EQ(_ev(lisp, "(foldl + 4 m)").integer(), 6);
  EXPECT_STR_EQ(_ev(lisp, "(map (lambda (byte) (+ byte 1)) \"abc\")").string(), "bcd");
  EXPECT_STR_EQ(_ev(lisp, "(filter (lambda (byte) 0) \"abc\")").string(), "abc");
  EXPECT_VAR_EQ(_ev(lisp, "(values (map (lambda (x) (+ x 1)) m))"), %(3).var());
  EXPECT_INT_EQ(_ev(lisp, "(len (filter (lambda (x) nil) m))").integer(), 0);
  EXPECT_INT_EQ(_raised_code(lisp, "(car a)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cdr m)"), <bad-types>);
  EXPECT_INT_EQ(_raised_code(lisp, "(cons 4 a)"), <bad-types>);
}

static Func _keep_lisp_callback(Func callback) => callback;

static void lisp_callable_parameter_accepts_a_lambda(void) {
  Lisp first = auto Lisp.new(), second = auto Lisp.new();
  first.bind("keep", _keep_lisp_callback);
  Var callback = _ev(first, "(keep (lambda (a b c) (- a b c)))");
  first.set_global("held", callback);
  EXPECT_INT_EQ(_ev(first, "(held 8 2 1)").integer(), 5);
  second.set_global("held", callback);
  EXPECT_INT_EQ(_raised_code(second, "(held 8 2 1)"), <bad-state>);
  EXPECT_INT_EQ(_raised_code(first, "(held 8 2)"), <bad-arity>);
}

static int owned_releases;
static void _release_owned(void *unused) { (void)unused; owned_releases++; }

static void lisp_owns_finalized_storage(void) {
  Lisp lisp = Lisp.kernel();
  owned_releases = 0;
  auto {
    lisp.own(Scope.malloc_finalized(1, _release_owned));
    lisp.freeze();
    int rejected = 0;
    try lisp.own(Scope.malloc_finalized(1, _release_owned));
    catch %(bad-state *_): rejected = 1;
    EXPECT_INT_EQ(rejected, 1);
  }
  EXPECT_INT_EQ(owned_releases, 1);
  lisp.destroy();
  EXPECT_INT_EQ(owned_releases, 2);
}

static void lisp_optional_standard_library(void) {
  Lisp lisp = auto Lisp.new();
  EXPECT_STR_EQ(_ev(lisp, "(Url.str (Url.parse \"https://example.org/a\"))").string(),
                "https://example.org/a");
  EXPECT_INT_EQ((int)_ev(lisp,
    "(Time.unix_seconds (Time.parse \"1970-01-01T00:00:07Z\"))").floating(), 7);
  EXPECT_STR_EQ(_ev(lisp, "(String.hex_decode (String.hex_encode \"abc\"))").string(), "abc");
  EXPECT_STR_EQ(_ev(lisp, "(String.base64_encode \"x\")").string(), "eA==");
  EXPECT_STR_EQ(_ev(lisp, "(String.percent_decode \"a%20b\")").string(), "a b");
  EXPECT_STR_EQ(_ev(lisp, "(Path.basename (Path.join \"/x\" \"y\"))").string(), "y");
  EXPECT_INT_EQ(_ev(lisp, "(len (Random.uuid_v4))").integer(), 36);
  EXPECT_STR_EQ(_ev(lisp, "(ref (Args.parse '(\"page\") '((name))) \"name\")").string(), "page");
}

void lisp_suite(void) {
  $test.run(lisp_polymorphic_collections);
  $test.run(lisp_callable_parameter_accepts_a_lambda);
  $test.run(lisp_owns_finalized_storage);
  $test.run(lisp_optional_standard_library);

  $test.run(lisp_remove_global_reveals_ancestor);
  $test.run(lisp_read_prefixes_without_session);
  $test.run(lisp_canonical_names_outlive_initial_context);
  $test.run(lisp_read_integer_value);
  $test.run(lisp_read_float_value);
  $test.run(lisp_read_string_value);
  $test.run(lisp_read_identifier_representations);
  $test.run(lisp_read_case_sensitive_long_identifiers);
  $test.run(lisp_read_compact_symbol_literal);
  $test.run(lisp_read_list_form);
  $test.run(lisp_read_matches_x2c_list_literal);
  $test.run(lisp_read_quote_sugar);
  $test.run(lisp_read_comments_and_whitespace);
  $test.run(lisp_read_eof_cases);
  $test.run(lisp_read_incomplete_resets_cursor);
  $test.run(lisp_read_malformed_reports_error);
  $test.run(lisp_read_classifies_lexical_failures);
  $test.run(lisp_read_advances_cursor_across_forms);
  $test.run(lisp_eval_self_and_quote);
  $test.run(lisp_eval_def_and_globals);
  $test.run(lisp_host_binding_shadows_only_the_child);
  $test.run(lisp_def_replaces_host_x2c_names);
  $test.run(lisp_null_session_members_raise_bad_arg);
  $test.run(lisp_transports_void_outside_collections);
  $test.run(lisp_eval_cond_nil_only_false);
  $test.run(lisp_eval_lambda_application);
  $test.run(lisp_apply_uses_evaluated_values);
  $test.run(lisp_apply_frees_wide_native_arguments);
  $test.run(lisp_call_budget_stops_a_loop);
  $test.run(lisp_call_budget_stays_exhausted);
  $test.run(lisp_call_budget_must_be_positive);
  $test.run(lisp_try_get_rejects_a_null_session);
  $test.run(lisp_eval_rest_parameters);
  $test.run(lisp_eval_capture_semantics);
  $test.run(lisp_captures_reserved_spelled_local_values);
  $test.run(lisp_reader_releases_scratch_after_failure);
  $test.run(lisp_retains_reads_after_global_special_rebinding);
  $test.run(lisp_capture_follows_local_callable_identity);
  $test.run(lisp_interrupt_transfers_until_owner_clears_it);
  $test.run(lisp_eval_globals_shadow_reserved);
  $test.run(lisp_eval_alias_chains);
  $test.run(lisp_eval_left_to_right_arguments);
  $test.run(lisp_eval_multiple_forms_share_one_stream);
  $test.run(lisp_eval_macro_semantics);
  $test.run(lisp_eval_quasiquote);
  $test.run(lisp_quasiquote_elements_stay_data);
  $test.run(lisp_quasiquote_width_releases_scratch);
  $test.run(lisp_eval_list_literal_reader_prefixes);
  $test.run(lisp_eval_strips_locals);
  $test.run(lisp_eval_bind_native);
  $test.run(lisp_default_session_is_ready);
  $test.run(lisp_car_and_cdr_check_the_operand_tag);
  $test.run(lisp_standard_operations_check_object_operands);
  $test.run(lisp_numeric_comparison_reads_the_value);
  $test.run(lisp_read_fences_nesting_depth);
  $test.run(lisp_read_fast_path_matches_token_reader);
  $test.run(lisp_datum_rejects_malformed_string_escapes);
  $test.run(lisp_datum_reads_valid_string_escapes);
  $test.run(lisp_datum_rejects_token_addresses);
  $test.run(lisp_datum_frames_round_trip_token_addresses);
  $test.run(lisp_strings_take_x2c_escapes);
  $test.run(lisp_datum_atom_round_trips);
  $test.run(lisp_datum_buffer_frame_round_trips);
  $test.run(lisp_datum_symbol_round_trips);
  $test.run(lisp_pattern_matching_operations);
  $test.run(lisp_match_case_dispatch);
  $test.run(lisp_bare_session_has_only_primitives);
  $test.run(lisp_inferred_direct_binding);
  $test.run(lisp_group_install_and_typed_result);
  $test.run(lisp_group_installs_into_separate_sessions);
  $test.run(lisp_inferred_binding_transfers_native_error);
  $test.run(lisp_source_frames_own_automatic_and_result_storage);
  $test.run(lisp_binding_storage_belongs_to_session);
  $test.run(lisp_direct_function_binds_in_successive_sessions);
  $test.run(lisp_eval_file_runs_forms);
  $test.run(lisp_eval_file_transfers_read_failure);
  $test.run(lisp_eval_file_rejects_embedded_nul);
  $test.run(lisp_bootstrap_arithmetic_and_strings);
  $test.run(lisp_deep_recursion_survives_stack);
  $test.run(lisp_nested_forms_stop_at_the_stack_limit);
  $test.run(lisp_mutual_tail_calls_run_in_constant_stack);
  $test.run(lisp_tail_arguments_macros_and_captures);
  $test.run(lisp_tail_calls_allow_native_reentry);
  $test.run(lisp_native_operators_match_their_lisp_definitions);
  $test.run(lisp_generated_filter);
  $test.run(lisp_generated_algorithms);
  $test.run(lisp_bootstrap_collections_and_macros);
  $test.run(lisp_bootstrap_predicates_are_exact);
  $test.run(lisp_standard_environment_includes_io);
  $test.run(lisp_standard_environment_uses_library_operations);
  $test.run(lisp_iterator_callbacks_share_the_entry_budget);
  $test.run(lisp_iterator_callbacks_stay_with_their_session);
  $test.run(lisp_callback_arguments_precede_session_checks);
  $test.run(lisp_iterator_storage_leaves_with_the_session);
  $test.run(lisp_bootstrap_import_uses_current_session);
  $test.run(lisp_sessions_release_scopes);
  $test.run(lisp_free_names_are_lexical);
  $test.run(lisp_arguments_run_left_to_right);
  $test.run(lisp_local_bindings);
  $test.run(lisp_macros_expand_at_each_call);
  $test.run(lisp_rebound_specials_take_effect);
  $test.run(lisp_tail_calls_stay_flat);
}
