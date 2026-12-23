#include "x2c.x"

/* A lambda reaches a function-local type through storage, qualifiers, and
   declarators, and it names that type's enumerators as constants. */

static int static_record(void) {
  static struct { int count; } value = {40};
  Func f = %!() using &value => ++value.count;
  f();
  return value.count;
}

static int static_enum(void) {
  static enum { low, high = 7 } value = high;
  Func f = %!() => high - low;
  return f().int() + value;
}

static int const_record(void) {
  const struct Record { int count; } value = {4};
  Func reference = %!() using &value => value.count;
  Func snapshot = %!() => value.count;
  return reference().int() * 10 + snapshot().int();
}

static int const_table(void) {
  static const struct { int count; } table[] = {{4}, {5}};
  Func f = %!(int i) using &table => table[i].count;
  return f(1).int();
}

static int enum_reference(void) {
  enum Mode { ready = 1, done };
  enum Mode value = done;
  Func f = %!() using &value => { value = ready; };
  f();
  return value;
}

static int enum_typedef(void) {
  typedef enum Mode { ready = 1, done } Mode;
  Mode value = ready;
  Func f = %!() using &value => { value = done; };
  f();
  return value;
}

static int enum_constants(void) {
  enum Mode { ready = 3, done };
  Func f = %!(int mode) => {
    int counts[ready] = {0};
    switch (mode) {
      case ready: return sizeof counts / sizeof *counts;
      case done: return done;
    }
    return counts[0];
  };
  return f(3).int() * 10 + f(4).int();
}

static int array_reference(void) {
  struct Record { int count; } values[2] = {{2}, {3}};
  Func f = %!(int i) using &values => values[i].count++;
  f(1);
  return values[1].count;
}

static int copied_record(void) {
  struct Record { int count; } first = {2};
  struct Record second = first;
  Func f = %!() using &second => second.count++;
  f();
  return first.count * 10 + second.count;
}

static int pointer_reference(void) {
  struct Record { int count; } value = {6};
  volatile struct Record *pointer = &value;
  Func f = %!() using &pointer => ++pointer.count;
  f();
  return value.count;
}

static int types_in_lambda(void) {
  Func f = %!(int i) => {
    static struct Record { int count; } table[] = {{4}, {5}};
    enum Mode { ready = 1 } mode = ready;
    return table[i].count + mode;
  };
  return f(1).int();
}

int main(void) {
  printf(
    "%d %d %d %d\n",
    static_record(), static_enum(), const_record(), const_table());
  printf("%d %d %d\n", enum_reference(), enum_typedef(), enum_constants());
  printf(
    "%d %d %d\n",
    array_reference(), copied_record(), pointer_reference());
  printf("%d\n", types_in_lambda());
  return 0;
}
