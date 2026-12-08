#include "x2c.x"
#include <stdio.h>

int main(void) {
  Var x2c_match_value_0 = 17;
  match (%(5)) case %(?outer): {
    match (%(9)) case %(?inner):
      printf("%d %d %d\n", x2c_match_value_0.int(), outer.int(), inner.int());
  }
  return 0;
}
