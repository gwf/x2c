#include "x2c.x"

Array saved_value(void) {
  Array a = auto [];
  Array out = a;
  a = NULL;
  return out;
}

Array conditional_disarm(int flag) {
  auto Array a = [];
  Array out = a;
  if (flag) a = NULL;
  return out;
}

Array closed_scope(void) {
  Scope.open();
  auto Array a = [];
  Array out = a;
  a = NULL;
  Scope.close();
  return out;
}

Array replacement(void) {
  auto Array a = [];
  a = [];
  return a;
}

Array conditional_assignment(int flag) {
  auto Array a = NULL;
  Array next = [];
  if (flag) a = next;
  return next;
}

Array second_owns_value(void) {
  auto Array a = [];
  auto Array b = a;
  a = NULL;
  return b;
}

Array saved_parameter(Array input) {
  Array a = auto input;
  Array out = a;
  a = NULL;
  return out;
}

Array managed_parameter(Array input) {
  auto Array a = input;
  return input;
}
