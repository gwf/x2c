#include "x2c.x"

typedef struct Meters { int value; } Meters;
typedef struct Box { int width; } Box;

protocol Meters(T) {
  T *T_read(T item);
}

Meters *Meters_read(Meters item) { (void) item; return NULL; }
Meters Box.meters(Box box) => (Meters){box.width};
protocol Meters(Box);

int main(void) { return 0; }
