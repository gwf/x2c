#include "x2c.x"

#define LIMIT 6

int main(void) {
  Func same = %!(value) => value;
  same(LIMIT);
  return 0;
}
