#include "context.x"
#include "typed-array.x"

static int hashes;
static unsigned count_hash(Var key) {
  hashes++;
  return key.fallback_hash();
}

int main(void) {
  x2c_register_builtin_descriptor(<block>, (VarMethods){ .hash = count_hash });
  x2c_register_builtin_descriptor(<string>, (VarMethods){ .hash = count_hash });
  Context source = Context.open_isolated();
  ArrayString strings = [String.new("private"), ""];
  Var block = strings.block();
  Var empty = (String) NULL;
  hashes = 0;
  (void) block.hash();
  (void) empty.hash();
  int control = hashes;
  ArrayString result = source.export(strings);
  int during = hashes - control;
  source.close();
  printf("control hashes %d, export hashes %d, same array %d, value %s\n",
         control, during, (void *) strings == (void *) result,
         result[0]);
  return 0;
}
