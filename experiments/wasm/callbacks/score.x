#include "x2c.x"
#include "meta.x"
#include <stdio.h>

typedef String Name;
typedef int Size;

meta static int score(int n) {
  int sum = 0;
  for (int i = 0; i < n; i++) {
    sum += Type.is_text(%("Name"));
    sum -= Type.is_text(%("Size"));
  }
  return sum;
}

int main(void) {
  printf("%d %d %d %d\n", $score(1), $score(128), $score(128), $score(128));
  return 0;
}
