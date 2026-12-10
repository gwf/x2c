#include "rewrite.x"

typedef struct Sample { int value; } Sample;
static Sample sample = {21};
macro Expression $Sample.twice(Expr $s) => ($s).value * 2;

$rewrite(%(return *))
meta Code twice_result(Code node) {
  if (node ~= %(return ? (expr ? (literal ? "77"))))
    return $!{ return sample.twice(); };
  return node;
}

static int result(void) {
  return 77;
}

int main(void) {
  printf("%d\n", result());
  return 0;
}
