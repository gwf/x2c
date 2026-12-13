/* Count source returns, including one in a lambda. The compiler also
   returns from a Func adapter and a String switch helper. */
#include "rewrite.x"

static int returns;

$rewrite(%(return *))
meta Code count_return(Code node) {
  return $!{ { returns++; $node } };
}

static int choose(String s) {
  switch (s) {
    case "z": return 2;
    default: return 1;
  }
}

int main(void) {
  Func f = %!(x) => { return 4; };
  int result = f(1).int();
  printf("%d %d\n", result, returns);
  int yes = choose("z");
  int no = choose("x");
  printf("%d %d %d\n", yes, no, returns);
  Func empty = %!() => {};
  Func bare = %!() => { return; };
  empty();
  int before = returns;
  bare();
  printf("%d %d\n", before, returns);
  return 0;
}
