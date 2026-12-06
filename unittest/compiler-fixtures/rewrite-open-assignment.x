#include "rewrite.x"
typedef int Level;
static int bounded(int *slot, int delta) {
  int n = *slot + delta;
  return *slot = n > 99 ? 99 : n;
}
$rewrite(%(expr ? (op (!quote +=) (expr ("Level") *) ?)))
meta Code level_update(Code n) {
  match (n) case %(expr ? (op ? ?slot ?change)):
    return $!(bounded(&$slot, $change));
  return n;
}
int main(void) {
  Level charge = 95;
  charge += 10;
  printf("%d\n", charge);
  return charge != 99;
}
