#include "x2c.x"

typedef struct Point { int x; } Point;

int main(void) {
  Point p = {1};
  puts(%"$(p.y)");
  return 0;
}
