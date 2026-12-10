#include "x2c.x"

typedef struct { void *user; } Callback;
class Operation struct { Callback callback, *foreign; } *;
Operation Operation.new(void) => Operation.alloc();
Operation Operation.alloc(void) => calloc(1, sizeof(struct Operation));
void Operation.free(Operation op) { free(op); }
$region.effect(Operation.free, %(free));

Operation prepare(void) {
  auto Operation op = Operation.new();
  op.callback.user = op;
  Operation out = op;
  op = NULL;
  return out;
}

void through_pointer(Callback *foreign) {
  auto Operation op = Operation.new();
  op.foreign = foreign;
  op.foreign->user = op;
}

void into_parameter(Operation outer) {
  auto Operation op = Operation.new();
  outer.callback.user = op;
}

void conditional_alias(int other) {
  auto Operation op = Operation.new();
  Operation target = op;
  if (other) target = Operation.new();
  target.callback.user = op;
}
