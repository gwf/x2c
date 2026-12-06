#include "x2c.x"

typedef struct Tag { unsigned char bytes[5]; } Tag;
meta static Tag tag(Tag value) => value;

int main(void) {
  Tag t = $tag((Tag){.bytes = "A\0" "\xff" "B"});
  printf("%u %u %u %u %u\n", t.bytes[0], t.bytes[1], t.bytes[2],
         t.bytes[3], t.bytes[4]);
  return 0;
}
