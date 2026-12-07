#include "meta.x"
#include "rewrite.x"

typedef struct Size { int width, height; } Size;
meta static Size double_size(Size s) =>
  (Size){2 * s.width, 2 * s.height};

/* An ordinary call runs now; $ calls a meta function during translation. A
   macro receives syntax. Its declared locals are private per expansion;
   free names resolve at the call site unless kept with using. */
meta static int cube(int n) => n * n * n;
static int factor = 2;
macro Expression $scaled(Expr $n) => $n * factor;
macro Expression $fixed(Expr $n) using factor => $n * factor;

macro Decorator $twice(Stmt $body) {
  { for (int repeat = 0; repeat < 2; repeat++) $body }
}
keyword twice $twice;

// A quotation writes generated code in source form; the hole inserts syntax.
meta static List report_code(List value) =>
  $!{ printf("Generated report: %s\n", (Var) $value); };
macro Stmt $report(Expr $value) => $report_code($value);

static int announce(int points) {
  printf("Score: %d\n", points);
  return points;
}

// A marked return publishes the value before leaving its function.
typedef int Score;
$rewrite(%(return ? (expr ("Score") *)))
meta Code report_score(Code node) {
  match (node) case %(return ? ?score):
    return $!{ return announce($score); };
  return node;
}

static int finish(Score points) { return points; }

int main(void) {
  int n = 3;
  printf("Runtime cube: %d\nCompile-time cube: %d\n", cube(n), $cube(3));
  int factor = 10;
  printf("Caller name result: %d\nKept name result: %d\n", $scaled(3), $fixed(3));
  int total = 0;
  twice { total++; }
  $report(total);
  // Lisp is a runtime library, not the implementation of meta functions.
  Lisp lisp = auto Lisp.new();
  puts(%"Runtime Lisp result: $(lisp.eval(%(+ 2 3)))");
  Size doubled = $double_size((Size){3, 5});
  printf("Doubled size: %d x %d\n", doubled.width, doubled.height);
  finish(12);
  return 0;
}
