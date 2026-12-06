#include "rewrite.x"

typedef int Level;
static int previous(Level *value) {
  int old = *value;
  *value += 10;
  return old;
}

$rewrite(%(expr ? (op (!quote -) (expr ("Level") *))))
meta Code invert_level(Code node) {
  match (node) case %(expr ? (op ? ?value)):
    return $!int{ 100 - $value };
  return node;
}
$rewrite(%(expr ? (postfix (!quote ++) (expr ("Level") *))))
meta Code step_level(Code node) {
  match (node) case %(expr ? (postfix ? ?value)):
    return $!int{ previous(&$value) };
  return node;
}

int main(void) {
  Level level = 4;
  int inverted = -level;
  int old = level++;
  int native = 4;
  int plain = -native;
  native++;
  printf("%d %d %d %d %d\n", inverted, old, level, plain, native);
  return 0;
}
