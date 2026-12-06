#include "rewrite.x"

static int visits;
static void visited(int digit) { visits = visits * 10 + digit; }

$rewrite(%(if *))
meta Code trace_if(Code node) {
  if (node ~= %(if (expr ? (literal ? "101")) *)) return $!{ visited(1); };
  return node;
}
$rewrite(%(while *))
meta Code trace_while(Code node) {
  if (node ~= %(while (expr ? (literal ? "102")) *)) return $!{ visited(2); };
  return node;
}
$rewrite(%(do *))
meta Code trace_do(Code node) {
  if (node ~= %(do ? (expr ? (literal ? "103")))) return $!{ visited(3); };
  return node;
}
$rewrite(%(for *))
meta Code trace_for(Code node) {
  if (node ~= %(for ? (expr ? (literal ? "104")) *)) return $!{ visited(4); };
  return node;
}
$rewrite(%(block *))
meta Code trace_block(Code node) {
  if (node ~= %(block (at ? (stmnt (expr ? (literal ? "105"))))))
    return $!{ visited(5); };
  return node;
}
$rewrite(%(stmnt *))
meta Code trace_statement(Code node) {
  if (node ~= %(stmnt (expr ? (literal ? "106")))) return $!{ visited(6); };
  return node;
}
$rewrite(%(return *))
meta Code trace_return(Code node) {
  if (node ~= %(return ? (expr ? (literal ? "107"))))
    return $!{ return 7; };
  return node;
}

static int exercise(void) {
  if (101) return -1;
  while (102) return -2;
  do return -3; while (103);
  for (; 104;) return -4;
  { 105; }
  106;
  return 107;
}
int main(void) {
  int result = exercise();
  printf("%d %d\n", visits, result);
  return visits != 123456 || result != 7;
}
