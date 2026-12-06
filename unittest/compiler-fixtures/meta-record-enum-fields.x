#include "x2c.x"
typedef enum Wide { Limit = 18446744073709551615ULL } Wide;
typedef enum Offset { Low = -3 } Offset;
typedef struct Band {Wide max; Offset low;} Band;
meta static Band band(Band b) => b;
int main(void) {
  Band b = $band((Band){.max = Limit, .low = Low});
  printf("%llu %d\n", (unsigned long long)b.max, (int)b.low); return 0;
}
