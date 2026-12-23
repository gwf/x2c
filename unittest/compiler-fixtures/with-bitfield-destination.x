#include "x2c.x"

typedef struct Flags { unsigned on : 1; } Flags;

int main(void) {
  Flags flags = {0};
  Flags *view = &flags;
  with (view->on = 1) { flags.on = 0; }
  return 0;
}
