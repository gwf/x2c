#include "x2c.x"
macro Stmt $escape() {
  int item = 1;
  return &item;
}
static int *escaped(void) { $escape(); }
macro Stmt $read() {
  using $p;
  char *$p = Scope.malloc(1);
  Scope.free($p);
  (void) *$p;
}
static void read_freed(void) { $read(); }
