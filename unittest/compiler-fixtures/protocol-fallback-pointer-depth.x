#include "x2c.x"

typedef struct Meters { int value; } Meters;
typedef struct Box { int width; } Box;

protocol Meters(T) {
  int T_read(T **item);
}

int Meters_read(Meters **item) => (*item)->value;
Meters Box.meters(Box box) => (Meters){box.width};
protocol Meters(Box);

int main(void) { return 0; }
