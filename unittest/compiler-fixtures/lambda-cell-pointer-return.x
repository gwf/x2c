#include "x2c.x"

/* A local and a parameter that a lambda shares by reference move into
   their cells in a function whose declarator returns a pointer, as in any
   other function, so the lambda outlives the call. */

static Func kept;

static int *counter(void) {
  int count = 1;
  kept = %!() using &count => ++count;
  return NULL;
}

static char **parameter(int start) {
  kept = %!() using &start => ++start;
  return NULL;
}

static int clobber(int depth) {
  volatile int filler[64];
  for (int i = 0; i < 64; i++) filler[i] = depth + i;
  return depth ? clobber(depth - 1) + filler[7] : filler[9];
}

int main(void) {
  (void) counter();
  (void) clobber(4);
  int first = kept().int();
  (void) parameter(40);
  (void) clobber(4);
  printf("%d %d %d\n", first, kept().int(), kept().int());
  return 0;
}
