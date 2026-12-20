// Stutter. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/stutter.c
import "x2cui" with App, Ui, TextField;
#include <string.h>
#include <stdio.h>
module { "chrome.x" }

// A value is an atom number, a pair index or a negative primitive.
// nil doubles as the empty list. Only atoms compare equal.
enum { NIL, TRUE_ATOM, QUOTE, LAMBDA, IF, CAR, CDR, CONS, EQUAL, SET };
enum { ATOMS = 512, LIMIT = ATOMS + 10240, DEPTH = 2048, INPUT = 16384 };
enum { UNBOUND = -100 };
typedef struct { char name[80]; int value; } SymbolEntry;
typedef struct { int head, tail; bool function, marked; } Pair;
static SymbolEntry atoms[ATOMS];
static Pair cells[LIMIT];
static int names, unused, collections;
static const char *error, *unknown;

static bool atom(int x) => x >= 0 && x < ATOMS;
static bool list(int x) => !x || (x >= ATOMS && !cells[x].function);
static int head_of(int x) => cells[x].head;
static int tail_of(int x) => cells[x].tail;

static int fail(const char *message) {
  error = message;
  return NIL;
}

static int intern(const char *name, int n) {
  if (n >= sizeof atoms[0].name) return fail("Atom too long");
  for (int i = 0; i < names; i++)
    if (!strncmp(atoms[i].name, name, n) && !atoms[i].name[n]) return i;
  if (names == ATOMS) return fail("Atom table full");
  SymbolEntry *a = &atoms[names];
  memcpy(a.name, name, n);
  a.name[n] = 0;
  a.value = UNBOUND;
  return names++;
}

// The evaluator can suspend between any two instructions. A frame
// remembers the remaining arguments and where to resume after a call.
enum { EVAL, APPLY, TEST, FIRST, SECOND, ARGUMENT, BODY };
typedef struct { int state, expr, fn, a, base; } Frame;
typedef struct { int name, value; } Binding;
static Frame stack[DEPTH];
static Binding bindings[DEPTH];
static int depth, bound, value;

static void mark(int x) {
  static int todo[LIMIT];
  int n = 0;
  while (true) {
    if (x >= ATOMS && !cells[x].marked) {
      cells[x].marked = true;
      todo[n++] = tail_of(x);
      x = head_of(x);
    }
    else if (n) x = todo[--n];
    else return;
  }
}

// Keep the atoms, pending calls, saved bindings and last result alive.
static void collect(void) {
  for (int i = 0; i < names; i++) mark(atoms[i].value);
  for (int i = 0; i < depth; i++) {
    mark(stack[i].expr);
    mark(stack[i].fn);
    mark(stack[i].a);
  }
  for (int i = 0; i < bound; i++) mark(bindings[i].value);
  mark(value);
  unused = 0;
  for (int i = ATOMS; i < LIMIT; i++) {
    if (cells[i].marked) cells[i].marked = false;
    else {
      cells[i].tail = unused;
      unused = i;
    }
  }
  collections++;
}

static int pair(int a, int b, bool function) {
  if (!unused) return fail("Heap full");
  int x = unused;
  unused = tail_of(x);
  cells[x] = (Pair){a, b, function, false};
  return x;
}

static char input[INPUT];
static const char *cursor;

static char peek(void) {
  while (*cursor) {
    if (*cursor == ';') cursor += strcspn(cursor, "\n");
    else if (*cursor <= ' ') cursor++;
    else break;
  }
  return *cursor;
}

static int parse(int level) {
  if (level > 128) return fail("Expression too deep");
  char c = peek();
  if (!c) return fail("Expected an expression");
  cursor++;
  if (c == ')') return fail("Unexpected )");
  if (c == '\'') {
    int quoted = pair(parse(level + 1), NIL, false);
    return pair(QUOTE, quoted, false);
  }
  if (c != '(') {
    const char *start = cursor - 1;
    cursor += strcspn(cursor, "()'; \t\r\n");
    return intern(start, cursor - start);
  }

  int first = NIL, last = NIL;
  while (!error && peek() != ')') {
    if (!*cursor) return fail("Missing )");
    int node = pair(parse(level + 1), NIL, false);
    if (last) cells[last].tail = node;
    else first = node;
    last = node;
  }
  if (!error) cursor++;
  return first;
}

static int apply(int fn, int a, int b) {
  switch (-fn) {
    case CAR: return list(a) ? head_of(a) : fail("car needs a list");
    case CDR: return list(a) ? tail_of(a) : fail("cdr needs a list");
    case CONS: return list(b) ? pair(a, b, false) : fail("cons needs a list");
    case EQUAL: return atom(a) && a == b ? TRUE_ATOM : NIL;
    case SET:
      if (!atom(a)) return fail("set needs an atom");
      return atoms[a].value = b;
  }
  return fail("Unknown primitive");
}

static void push(int expr) {
  if (depth == DEPTH) fail("Call stack full");
  else stack[depth++] = (Frame){EVAL, expr};
}

// A lambda uses dynamic scope. Evaluate all actual arguments in the
// caller before temporarily replacing the values of the formal names.
static void exchange(int i) {
  Binding *b = &bindings[i];
  int saved = atoms[b.name].value;
  atoms[b.name].value = b.value;
  b.value = saved;
}

static void argument(Frame &f) {
  if (f.a) {
    f.state = ARGUMENT;
    push(head_of(f.expr));
  }
  else {
    for (int i = bound - 1; i >= f.base; i--) exchange(i);
    f.state = BODY;
    push(tail_of(f.fn));
  }
}

static void restore(Frame f) {
  for (int i = f.base; i < bound; i++) exchange(i);
  bound = f.base;
}

static void step(void) {
  Frame *f = &stack[depth - 1];
  int expr = f.expr;
  switch (f.state) {
    case EVAL:
      if (atom(expr)) {
        value = atoms[expr].value;
        if (value == UNBOUND) {
          unknown = atoms[expr].name;
          fail("Unbound atom");
        }
        depth--;
        return;
      }
      f.state = APPLY;
      push(head_of(expr));
      return;

    case APPLY: {
      int args = tail_of(expr);
      f.fn = value;
      if (value == -QUOTE) value = head_of(args);
      else if (value == -LAMBDA) {
        int params = head_of(args);
        if (!list(params)) return (void)fail("Expected parameter list");
        for (int p = params; p; p = tail_of(p))
          if (!atom(head_of(p))) return (void)fail("Expected parameter name");
        value = pair(params, head_of(tail_of(args)), true);
      }
      else if (value < 0) {
        f.state = value == -IF ? TEST : FIRST;
        f.expr = tail_of(args);
        push(head_of(args));
        return;
      }
      else if (value >= ATOMS && cells[value].function) {
        f.base = bound;
        f.a = head_of(value);
        f.expr = args;
        argument(*f);
        return;
      }
      else value = expr;
      break;
    }
    case TEST:
      f.expr = value ? head_of(expr) : head_of(tail_of(expr));
      f.state = EVAL;
      return;
    case FIRST:
      f.a = value;
      f.state = SECOND;
      push(head_of(expr));
      return;
    case SECOND:
      value = apply(f.fn, f.a, value);
      break;
    case ARGUMENT:
      if (bound == DEPTH) return (void)fail("Binding stack full");
      bindings[bound++] = (Binding){head_of(f.a), value};
      f.a = tail_of(f.a);
      f.expr = tail_of(expr);
      argument(*f);
      return;
    case BODY:
      restore(*f);
      break;
  }
  depth--;
}

// Keep the latest results, with a limit on the size of a printed list.
enum { HISTORY = 100, LINE = 768 };
static char results[HISTORY][LINE];
static int lines, used;
static bool running;

static void append(const char *s) {
  char *out = results[lines % HISTORY];
  while (*s && used < LINE - 4) out[used++] = *s++;
  if (used == LINE - 4) strcpy(out + used, "...");
  else out[used] = 0;
}

static void show(int x, int level) {
  if (used >= LINE - 4) return;
  if (level > 128) append("...");
  else if (x < 0) append(x >= -IF ? "<special>" : "<primitive>");
  else if (atom(x)) append(atoms[x].name);
  else if (cells[x].function) {
    append("(lambda ");
    show(head_of(x), level + 1);
    append(" ");
    show(tail_of(x), level + 1);
    append(")");
  }
  else {
    append("(");
    for (; x && used < LINE - 4; x = tail_of(x)) {
      show(head_of(x), level + 1);
      if (tail_of(x)) append(" ");
    }
    append(")");
  }
}

static void stop(void) {
  while (depth) {
    Frame f = stack[--depth];
    if (f.state == BODY) restore(f);
    else if (f.state == ARGUMENT) bound = f.base;
  }
  running = false;
}

static void reset(void) {
  const char *primitives[] = {
    "nil", "t", "quote", "lambda", "if", "car", "cdr", "cons", "equal", "set"
  };
  running = false;
  error = NULL;
  names = depth = bound = lines = value = 0;
  for (int i = 0; i <= SET; i++) {
    intern(primitives[i], strlen(primitives[i]));
    atoms[i].value = i < QUOTE ? i : -i;
  }
  collect();
  collections = 0;
}

static void run(const char *program) {
  strcpy(input, program);
  cursor = input;
  running = true;
}

// Bound both evaluation and the number of forms parsed per frame.
static void advance(void) {
  int forms = 0;
  for (int i = 0; i < 8000 && forms < 8 && running; i++) {
    bool reading = !depth;
    if (reading) {
      if (!peek()) {
        running = false;
        return;
      }
      forms++;
      value = NIL;
      error = unknown = NULL;
      collect();
      push(parse(0));
    }
    else {
      if (!unused) collect();
      step();
    }
    if (depth && !error) continue;
    used = 0;
    if (error) {
      append(error);
      if (unknown) {
        append("  ");
        append(unknown);
      }
      stop();
      running = !reading;
    }
    else show(value, 0);
    lines++;
  }
}

// Three complete CBN scripts follow the short opening example.
static String programs[] = {
  "(set 'twice\n"
  "  (lambda (f x) (f (f x))))\n"
  "(twice cdr '(a b c d e))\n"
  "\n"
  "(set 'reverse\n"
  "  (lambda (xs acc)\n"
  "    (if xs (reverse (cdr xs)\n"
  "                   (cons (car xs) acc))\n"
  "        acc)))\n"
  "(reverse '(a b c d e) nil)",

  "'my-name-is-gary\n"
  "'(this is a better way of writing a string of text)\n"
  "'(here is a list (with a list (with a list) and another (l"
  "ist)))\n"
  "()\n"
  "nil\n"
  "this-is-an-unquoted-undefined-atom\n"
  "(choke on this list)\n"
  ";\n"
  ";\n"
  ";\n"
  "(set 'name 'gary)\n"
  "name\n"
  "(set 'ten '10)\n"
  "ten\n"
  "(set ten '5-plus-5)\n"
  "ten\n"
  "10\n"
  ";\n"
  ";\n"
  ";\n"
  "(car '((a b c) x y))\n"
  "(cdr '((a b c) x y))\n"
  "(car (car '((a b c) x y)))\n"
  "(cdr (cdr '((a b c) x y)))\n"
  "(car (cdr (cdr (car '((a b c) x y)))))\n"
  "(cons 'a nil)\n"
  "(cons 'a '(b))\n"
  "(cons '(a b c) '(x y))\n"
  "(cons '(a b c) nil)\n"
  "\n",

  "\n"
  "(set '0 nil)\n"
  "(set '1+ (lambda (x) (cons t x)))\n"
  "(set '1- (lambda (x) (cdr x)))\n"
  "\n"
  "(set '1 (1+ 0))\n"
  "(set '2 (1+ 1))\n"
  "(set '3 (1+ 2))\n"
  "(set '4 (1+ 3))\n"
  "(set '5 (1+ 4))\n"
  "(set '6 (1+ 5))\n"
  "(set '7 (1+ 6))\n"
  "(set '8 (1+ 7))\n"
  "(set '9 (1+ 8))\n"
  "(set '10 (1+ 9))\n"
  "\n"
  "(set '& (lambda (x y) (if x (if y t))))\n"
  "(set '| (lambda (x y) (if x t (if y t))))\n"
  "(set '! (lambda (x) (if x nil t)))\n"
  "(set 'xor (lambda (x y) (| (& x (! y)) (& (! x) y))))\n"
  "\n"
  "(set '= (lambda (x y) (if (& x y) (= (1- x) (1- y)) (if (|"
  " x y) nil t))))\n"
  "(set '< (lambda (x y) (if (& x y) (< (1- x) (1- y)) (if (|"
  " x y) (if x nil t)) nil)))\n"
  "(set '<= (lambda (x y) (| (= x y) (< x y))))\n"
  "(set '> (lambda (x y) (! (<= x y))))\n"
  "(set '>= (lambda (x y) (| (= x y) (> x y))))\n"
  "(set '+ (lambda (x y) (if y (1+ (+ x (1- y))) x)))\n"
  "(set '- (lambda (x y) (if y (1- (- x (1- y))) x)))\n"
  "(set '* (lambda (x y) (if y (+ (* x (1- y)) x) 0)))\n"
  "(set '% (lambda (x y) (if (> x y) (% (- x y) y) (if (< x y"
  ") x 0))))\n"
  "(set '/ (lambda (x y) (if (< x y) 0 (1+ (/ (- x y) y)))))\n"
  "(set '^ (lambda (x y) (if y (* x (^ x (1- y))) 1)))\n"
  "(set 'log (lambda (x y) (if (>= x y) (1+ (log (/ x y) y)) "
  "0)))\n"
  "(set 'gcd (lambda (x y) (if y (gcd y (% x y)) x)))\n"
  "(set 'fib (lambda (x) (if (< x 2) x (+ (fib (- x 2)) (fib "
  "(- x 1))))))\n"
  "\n"
  "\n"
  "(set 'append (lambda (x y) (if x (if y (cons (car x) (appe"
  "nd (cdr x) y)) x) (if y y))))\n"
  "(set 'reverse (lambda (x) (if x (append (reverse (cdr x)) "
  "(cons (car x) nil)) nil)))\n"
  "(set 'length (lambda (x) (if x (1+ (length (cdr x))) 0)))\n"
  "\n"
  "(set 'string->digit\n"
  "     (lambda (x)\n"
  "       (if (= x 9) '(9)\n"
  "\t (if (= x 8) '(8)\n"
  "\t   (if (= x 7) '(7)\n"
  "\t     (if (= x 6) '(6)\n"
  "\t       (if (= x 5) '(5)\n"
  "\t\t (if (= x 4) '(4)\n"
  "\t\t   (if (= x 3) '(3)\n"
  "\t\t     (if (= x 2) '(2)\n"
  "\t\t       (if (= x 1) '(1) '(0))))))))))))\n"
  "\n"
  "\n"
  "(set 'digit->string\n"
  "     (lambda (x)\n"
  "       (if (equal x '9) 9\n"
  "\t (if (equal x '8) 8\n"
  "\t   (if (equal x '7) 7\n"
  "\t     (if (equal x '6) 6\n"
  "\t       (if (equal x '5) 5\n"
  "\t\t (if (equal x '4) 4\n"
  "\t\t   (if (equal x '3) 3\n"
  "\t\t     (if (equal x '2) 2\n"
  "\t\t       (if (equal x '1) 1 0)))))))))))\n"
  "\n"
  "(set 'string->list\n"
  "     (lambda (x) (if (> x 9)\n"
  "\t\t     (append (string->list (/ x 10)) (string->digit (% x"
  " 10)))\n"
  "\t\t   (string->digit x))))\n"
  "\n"
  "(set 'list->string\n"
  "     (lambda (x) (if (= (length x) 1) (digit->string (car "
  "x))\n"
  "\t\t   (+ (digit->string (car (reverse x)))\n"
  "\t\t      (* 10 (list->string (reverse (cdr (reverse x))))))"
  ")))\n"
  "\n"
  "(set 'atom? (lambda (x) (equal x x)))\n"
  "(set 'list? (lambda (x) (if x (! (atom? x)) t)))\n"
  "\n"
  "(string->list (fib (+ 10 5)))\n"
  "\n",

  "\n"
  "(set 'caar (lambda (x) (car (car x))))\n"
  "(set 'cadr (lambda (x) (car (cdr x))))\n"
  "(set 'cddr (lambda (x) (cdr (cdr x))))\n"
  "(set 'caaar (lambda (x) (car (car (car x)))))\n"
  "(set 'caadr (lambda (x) (car (car (cdr x)))))\n"
  "(set 'cadar (lambda (x) (car (cdr (car x)))))\n"
  "(set 'caddr (lambda (x) (car (cdr (cdr x)))))\n"
  "(set 'cdaar (lambda (x) (cdr (car (car x)))))\n"
  "(set 'cdadr (lambda (x) (cdr (car (cdr x)))))\n"
  "(set 'cddar (lambda (x) (cdr (cdr (car x)))))\n"
  "(set 'cdddr (lambda (x) (cdr (cdr (cdr x)))))\n"
  "\n"
  "\n"
  "(set '0 nil)\n"
  "(set 'i1+ (lambda (x) (cons t x)))\n"
  "(set 'i1- (lambda (x) (cdr x)))\n"
  "\n"
  "(set '1 (i1+ 0))\n"
  "(set '2 (i1+ 1))\n"
  "(set '3 (i1+ 2))\n"
  "(set '4 (i1+ 3))\n"
  "(set '5 (i1+ 4))\n"
  "(set '6 (i1+ 5))\n"
  "(set '7 (i1+ 6))\n"
  "(set '8 (i1+ 7))\n"
  "(set '9 (i1+ 8))\n"
  "(set '10 (i1+ 9))\n"
  "\n"
  "(set 'i& (lambda (x y) (if x (if y t))))\n"
  "(set 'i| (lambda (x y) (if x t (if y t))))\n"
  "(set 'i! (lambda (x) (if x nil t)))\n"
  "(set 'ixor (lambda (x y) (i| (i& x (i! y)) (i& (i! x) y)))"
  ")\n"
  "\n"
  "(set 'i= (lambda (x y) (if (i& x y) (i= (i1- x) (i1- y)) ("
  "if (i| x y) nil t))))\n"
  "(set 'i< (lambda (x y) (if (i& x y) (i< (i1- x) (i1- y)) ("
  "if (i| x y) (if x nil t)) nil))) \n"
  "(set 'i<= (lambda (x y) (i| (i= x y) (i< x y))))\n"
  "(set 'i> (lambda (x y) (i! (i<= x y))))\n"
  "(set 'i>= (lambda (x y) (i| (i= x y) (i> x y))))\n"
  "(set 'i+ (lambda (x y) (if y (i1+ (i+ x (i1- y))) x)))\n"
  "(set 'i- (lambda (x y) (if y (i1- (i- x (i1- y))) x)))\n"
  "(set 'i* (lambda (x y) (if y (i+ (i* x (i1- y)) x) 0)))\n"
  "(set 'i% (lambda (x y) (if (i> x y) (i% (i- x y) y) (if (i"
  "< x y) x 0))))\n"
  "(set 'i/ (lambda (x y) (if (i< x y) 0 (i1+ (i/ (i- x y) y)"
  "))))\n"
  "(set 'i^ (lambda (x y) (if y (i* x (i^ x (i1- y))) 1)))\n"
  "(set 'ilog (lambda (x y) (if (i>= x y) (i1+ (ilog (i/ x y)"
  " y)) 0)))\n"
  "(set 'igcd (lambda (x y) (if y (igcd y (i% x y)) x)))\n"
  "(set 'ifib (lambda (x) (if (i< x 2) x (i+ (ifib (i- x 2)) "
  "(ifib (i- x 1))))))\n"
  "\n"
  "(set 'append (lambda (x y) (if x (if y (cons (car x) (appe"
  "nd (cdr x) y)) x) (if y y))))\n"
  "(set 'reverse (lambda (x) (if x (append (reverse (cdr x)) "
  "(cons (car x) nil)) nil)))\n"
  "(set 'length (lambda (x) (if x (i1+ (length (cdr x))) 0)))\n"
  "\n"
  "\n"
  "(set 'string->digit\n"
  "     (lambda (x)\n"
  "       (if (i= x 9) '(9)\n"
  "\t (if (i= x 8) '(8)\n"
  "\t   (if (i= x 7) '(7)\n"
  "\t     (if (i= x 6) '(6)\n"
  "\t       (if (i= x 5) '(5)\n"
  "\t\t (if (i= x 4) '(4)\n"
  "\t\t   (if (i= x 3) '(3)\n"
  "\t\t     (if (i= x 2) '(2)\n"
  "\t\t       (if (i= x 1) '(1) '(0))))))))))))\n"
  "\n"
  "\n"
  "(set 'digit->string\n"
  "     (lambda (x)\n"
  "       (if (equal x '9) 9\n"
  "\t (if (equal x '8) 8\n"
  "\t   (if (equal x '7) 7\n"
  "\t     (if (equal x '6) 6\n"
  "\t       (if (equal x '5) 5\n"
  "\t\t (if (equal x '4) 4\n"
  "\t\t   (if (equal x '3) 3\n"
  "\t\t     (if (equal x '2) 2\n"
  "\t\t       (if (equal x '1) 1 0)))))))))))\n"
  "\n"
  "(set 'string->list\n"
  "     (lambda (x) (if (> x 9)\n"
  "\t\t     (append (string->list (i/ x 10)) (string->digit (i%"
  " x 10)))\n"
  "\t\t   (string->digit x))))\n"
  "\n"
  "(set 'list->string\n"
  "     (lambda (x)\n"
  "       (if x\n"
  "\t   (if (i= (length x) 1) (digit->string (car x))\n"
  "\t     (i+ (digit->string (car (reverse x)))\n"
  "\t\t (i* 10 (list->string (reverse (cdr (reverse x)))))))\n"
  "\t nil)))\n"
  "\n"
  "\n"
  ";; Returns the integer portion of a float list, e.g.\n"
  ";; (1 2 3 . 4 5 6) -> (1 2 3)\n"
  ";;\n"
  "(set 'float-int\n"
  "     (lambda (x)\n"
  "       (if (equal (car x) '-) (float-int (cdr x))\n"
  "\t (if (equal (car x) '.) nil\n"
  "\t   (cons (car x) (float-int (cdr x)))))))\n"
  "\n"
  ";; Returns the fraction portion of a float list, e.g.\n"
  ";; (1 2 3 . 4 5 6) -> (4 5 6)\n"
  ";;\n"
  "(set 'float-frac\n"
  "     (lambda (x)\n"
  "       (if (equal (car x) '.) (cdr x)\n"
  "\t (float-frac (cdr x)))))\n"
  "\n"
  "(set 'float-sign\n"
  "     (lambda (x) (equal (car x) '-)))\n"
  "\n"
  "(set '_clip-frac (lambda (x) (if (equal (car x) '0) (_clip"
  "-frac (cdr x)) x)))\n"
  "(set 'clip-frac (lambda (x) (reverse (_clip-frac (reverse "
  "x)))))\n"
  "\n"
  "(set 'prog9 (lambda (1 2 3 4 5 6 7 8 9) 9))\n"
  "\n"
  "(set 'list->float\n"
  "     (lambda (x int frac sgn num den gcd)\n"
  "       (prog9\n"
  "\t(set 'int (list->string (float-int x)))\n"
  "\t(set 'frac (list->string (float-frac x)))\n"
  "\t(set 'sgn (float-sign x))\n"
  "\t(set 'den (i^ 10 (length (float-frac x))))\n"
  "\t(set 'num (i+ (i* int den) frac))\n"
  "\t(set 'gcd (igcd num den))\n"
  "\t(set 'den (i/ den gcd))\n"
  "\t(set 'num (i/ num gcd))\n"
  "\t(cons sgn (cons num (cons den nil)))\n"
  ")))\n"
  "\n"
  "(set 'float list->float)\n"
  "\n"
  ";;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;\n"
  "\n"
  "(set '=\n"
  "     (lambda (x y)\n"
  "       (i&\n"
  "\t(i! (ixor (car x) (car y))) ;;; signs are the same\n"
  "\t(i&\n"
  "\t (i= (car (cdr x)) (car (cdr y))) ;;; numer is the same\n"
  "\t (i= (car (cdr (cdr x))) (car (cdr (cdr y)))) ;;; denom i"
  "s the same\n"
  "\t ))))\n"
  "\n"
  "(set '_<\n"
  "     (lambda (x y)\n"
  "       (i< (i* (cadr x) (caddr y)) (i* (cadr y) (caddr x))"
  ")))\n"
  "\n"
  "(set '<\n"
  "     (lambda (x y)\n"
  "       (if (i& (car x) (i! (car y))) t      ;;; x<0, y>0\n"
  "\t (if (i& (i! (car x)) (car y)) nil  ;;; x>0, y<0\n"
  "\t   (if (car x)\n"
  "\t       (i! (_<                      ;;; x<0, y<0\n"
  "\t\t    (cons nil (cons (cadr x) (cons (caddr x) nil)))\n"
  "\t\t    (cons nil (cons (cadr y) (cons (caddr y) nil)))\n"
  "\t\t    ))\n"
  "\t       (_<                          ;;; x>0, y>0\n"
  "\t\t(cons nil (cons (cadr x) (cons (caddr x) nil)))\n"
  "\t\t(cons nil (cons (cadr y) (cons (caddr y) nil)))\n"
  "\t\t)\n"
  "\t       )))))\n"
  "\n"
  "(set '<= (lambda (x y) (i| (= x y) (< x y))))\n"
  "(set '> (lambda (x y) (i! (<= x y))))\n"
  "(set '>= (lambda (x y) (i! (< x y))))\n"
  "\n"
  "(set '+-\n"
  "     (lambda (x y op a b c d ad+cb bd gcd)\n"
  "       ((lambda (1 2 3 4 5 6 7 8) 8)\n"
  "\t(set 'a (cadr x))\n"
  "\t(set 'b (caddr x))\n"
  "\t(set 'c (cadr y))\n"
  "\t(set 'd (caddr y))\n"
  "\t(set 'ad+cb (if (equal op '+)\n"
  "\t\t\t(i+ (i* a d) (i* c b))\n"
  "\t\t\t(i- (i* a d) (i* c b))))\n"
  "\t(set 'bd (i* b d))\n"
  "\t(set 'gcd (igcd ad+cb bd))\n"
  "\t(cons nil (cons (i/ ad+cb gcd) (cons (i/ bd gcd) nil)))\n"
  "\t)))\n"
  "\n"
  "(set '0.0 '(nil nil (t)))\n"
  "(set '>=0 (lambda (x) (>= x 0.0)))\n"
  "(set '<0 (lambda (x) (< x 0.0)))\n"
  "\n"
  "(set 'abs (lambda (x) (cons nil (cons (cadr x) (cons (cadd"
  "r x) nil)))))\n"
  "(set '*-1 (lambda (x)\n"
  "\t    (if (i= (cadr x) 0) x\n"
  "\t      (cons (i! (car x)) (cons (cadr x) (cons (caddr x) n"
  "il))))))\n"
  "\n"
  "(set '+\n"
  "     (lambda (x y)\n"
  "       (if (i& (>=0 x) (>=0 y)) (+- x y '+)\n"
  "\t (if (i& (<0 x) (<0 y)) (*-1 (+- x y '+))\n"
  "\t   (if (i& (<0 x) (>= (abs x) (abs y)))\n"
  "\t       (*-1 (+- x y '-))\n"
  "\t     (if (i& (>=0 x) (>= (abs x) (abs y)))\n"
  "\t\t (+- x y '-)\n"
  "\t       (if (<0 y) (*-1 (+- y x '-))\n"
  "\t\t (+- y x '-)\n"
  "\t\t )))))))\n"
  "\n"
  "(set '- (lambda (x y) (+ x (*-1 y))))\n"
  "\n"
  "(set '*\n"
  "     (lambda (x y ac bd gcd)\n"
  "       ((lambda (1 2 3 4) 4)\n"
  "\t(set 'ac (i* (cadr x) (cadr y)))\n"
  "\t(set 'bd (i* (caddr x) (caddr y)))\n"
  "\t(set 'gcd (igcd ac bd))\n"
  "\t(cons (ixor (car x) (car y))\n"
  "\t      (cons (i/ ac gcd) (cons (i/ bd gcd) nil)))\n"
  "\t)))\n"
  "\n"
  "(set '^-1\n"
  "     (lambda (x)\n"
  "       (cons (car x) (cons (caddr x) (cons (cadr x) nil)))"
  "))\n"
  "\n"
  "(set '/ (lambda (x y) (* x (^-1 y))))\n"
  "\n"
  "(set 'newton-sqrt-step\n"
  "     (lambda (x xx)\n"
  "       (- x (/ (- (* x x) xx)\n"
  "\t       (* x '(nil (t t) (t)))))))\n"
  "\n"
  "(set 'newton-sqrt\n"
  "     (lambda (x xx s)\n"
  "       (if s (newton-sqrt (newton-sqrt-step x xx) xx (i1- "
  "s))\n"
  "\t (newton-sqrt-step x xx))))\n"
  "\n"
  ";; should put search for closest integer solution\n"
  "(set 'sqrt-guess\n"
  "     (lambda (x) (+ (/ x '(nil (t t) (t))) '(nil (t) (t t "
  "t t)))))\n"
  "\n"
  "(set 'sqrt\n"
  "     (lambda (x)\n"
  "       (newton-sqrt (sqrt-guess x) x 1)))\n"
  "\n"
  "(newton-sqrt-step (sqrt-guess (float '(4 . 0))) (float '(4"
  " . 0)))\n"
  "\n"
  ";(sqrt (float '(4 . 0)))\n"
  "\n"
  "\n"
};

int main(void) {
  App app = auto App.open(
    title: "Stutter", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  List names = %("Lists" "Sample" "Fibonacci" "Fractions");
  int index = 0;
  TextField source = TextField.of(programs[index], INPUT);
  reset();
  run(source.buffer);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    if (running) advance();
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        if (ui.select("sample", names, index, width: 126)) {
          reset();
          source.set(programs[index]);
          run(source.buffer);
        }
        if (chrome_action(ui, running ? CUI_ICON_SQUARE : CUI_ICON_PLAY,
                          running ? "Stop" : "Evaluate")) {
          if (running) stop();
          else run(source.buffer);
        }
        if (chrome_action(ui, CUI_ICON_ROTATE_CCW, "Reset")) {
          reset();
          source.set(programs[index]);
        }
        ui.spacer();
        chrome_help(ui, "Edit the Lisp program and press Evaluate. Newest results appear first. "
                        "Reset restores the sample and clears bindings.");
      }
      ui.column (width: fill, height: fill, gap: 6, pad: 6) {
        ui.textarea("program", source, width: fill,
                    height: (ui.viewport_size().y - 2 * chrome_bar_height) * 0.48);
        ui.scroll (id: "results", height: fill, width: fill, gap: 6) {
          for (int i = 0; i < HISTORY && i < lines; i++) {
            int n = lines - i - 1;
            ui.text(String.new(results[n % HISTORY]), width: fill, font: mono);
          }
        }
      }
      chrome_footer(ui, String.format("Results %d    Collections %d", lines, collections));
    }
    if (running) ui.request_redraw();
  }
  return 0;
}
