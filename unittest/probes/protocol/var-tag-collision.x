/*  var-tag-collision.x -- two type names that encode to one Var tag

    A compact Symbol holds ten characters, so both names below become
    <tagcollisi> when registered directly with x2c_register_descriptor.
    Registering the second descriptor under a tag another name already owns
    is reported and aborts.
 */

#include "x2c.x"

static String _str_one(Var value) { (void) value; return %"one"; }
static String _str_two(Var value) { (void) value; return %"two"; }

int main(void) {
  VarMethods first = { .str = _str_one };
  VarMethods second = { .str = _str_two };
  x2c_register_descriptor(String.new("tagcollisionone"), first);
  x2c_register_descriptor(String.new("tagcollisiontwo"), second);
  printf("reached main\n");
  return 0;
}
