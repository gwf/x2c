#include "rewrite.x"

static int number = 8;

$rewrite(%(return *))
meta Code invalid_result(Code node) {
  if (node ~= %(return ? (expr ? (literal ? "77"))))
    return $!{ return number is <int>; };
  return node;
}

int result(void) {
  return 77;
}
