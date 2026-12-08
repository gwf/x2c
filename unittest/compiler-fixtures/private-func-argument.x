#include "x2c.x"
#include <stdio.h>

long a0(long value) => value + 1;

int main(void) {
  Func f = a0;
  printf("%ld\n", f(41).integer());
  return 0;
}
