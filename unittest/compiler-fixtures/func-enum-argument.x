#include "x2c.x"
#include "func-enum-argument-values.h"

/* An enumerator passes to a Func as its integer value, and an enum object
   also passes by reference. */

enum { UNTAGGED = 4 };
enum Color { RED, GREEN = 2 };
typedef enum Mood { SAD, GLAD = 5 } Mood;

static int twice(int value) { return value * 2; }
static void cheer(Mood &mood) { mood = GLAD; }

int main(void) {
  enum { LOCAL = 9 };
  Func same = %!(value) => value, doubled = twice, cheered = cheer;
  enum Color color = GREEN;
  Mood mood = SAD;
  cheered(mood);
  printf(
    "%d %d %d %d\n", same(UNTAGGED).int(), same(GREEN).int(),
    same(GLAD).int(), same(LOCAL).int());
  printf("%d %d\n", same(color).int(), same(mood).int());
  printf("%d %d\n", doubled(GREEN).int(), doubled(INCLUDED).int());
  return 0;
}
