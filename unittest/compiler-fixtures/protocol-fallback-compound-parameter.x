#include "x2c.x"

typedef struct Meters { int value; } Meters;
typedef struct Box { int width; } Box;
protocol Meters(T) {
  int T_measure(const T item, const T *ptr, const T &ref);
  int T_scale(T *ptr, T &ref);
  void T_fail(T *ptr);
}

Meters Box.meters(Box item) => (Meters){item.width};
Box Meters.box(Meters item) => (Box){item.value};

int Meters_measure(const Meters item, const Meters *ptr, const Meters &ref) {
  return item.value + (ptr ? ptr->value : 0) + (&ref ? ref.value : 0);
}
int Meters_scale(Meters *ptr, Meters &ref) {
  if (ptr) ptr->value *= 2;
  if (&ref) ref.value += 7;
  return 9;
}
void Meters_fail(Meters *ptr) {
  ptr->value = 99;
  raise %(stop);
}
protocol Meters(Box);

int main(void) {
  Box a = {3}, b = {5};
  printf("%d %d\n", Box_measure(a, &a, b), Box_measure(a, NULL, b));
  int result = Box_scale(&a, b);
  printf("%d %d %d\n", result, a.width, b.width);
  int nullable = Box_scale(NULL, b);
  printf("%d %d\n", nullable, b.width);
  try { Box_fail(&a); } catch %(stop): { }
  printf("%d\n", a.width);
  return 0;
}
