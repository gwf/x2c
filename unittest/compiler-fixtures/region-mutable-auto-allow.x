#include "x2c.x"

Array transfer(void) {
  auto Array a = [];
  Array out = a;
  a = NULL;
  return out;
}

Array previous(void) {
  auto Array a = [];
  Array out = a;
  a = [];
  return out;
}

Array both_disarmed(void) {
  auto Array a = [];
  auto Array b = a;
  Array out = b;
  a = NULL;
  b = NULL;
  return out;
}

Array transfer_parameter(Array input) {
  auto Array a = input;
  Array out = a;
  a = NULL;
  return out;
}
