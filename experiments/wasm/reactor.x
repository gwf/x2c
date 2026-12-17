#include "lisp-bindings.x"

static int cleanups;

static long add(long a, long b) => a + b;

static long checked(long value) {
  defer cleanups++;
  if (value == 42) raise %(answer);
  return value;
}

// A reactor has no generated main to initialize the x2c runtime.
long probe(long n) {
  x2c_initialize();
  auto Lisp lisp = Lisp.new();
  lisp.bind("add", add);
  Array values = auto [n, 35];
  List args = values;
  long sum = lisp.eval(%(add @args)).integer();
  cleanups = 0;
  try sum = checked(sum);
  catch %(answer): sum = -sum;
  return sum + cleanups;
}

#ifdef PROBE_NATIVE
int main(void) {
  printf("%ld\n%ld\n", probe(7), probe(8));
  return 0;
}
#endif
