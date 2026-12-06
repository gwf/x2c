#include "x2c.x"

typedef struct Meters { int value; } Meters;
typedef struct Box { int width; } Box;

protocol Meters(T) {
  void T_write(T *item);
}

void Meters_write(Meters *item) { item->value = 7; }
Meters Box.meters(Box box) => (Meters){box.width};
protocol Meters(Box);

int main(void) { return 0; }
