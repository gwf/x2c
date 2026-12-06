#include "x2c.x"

typedef struct Reading {
  unsigned device;
  unsigned : 2;
  struct {
    unsigned sample;
    unsigned : 0;
    struct { int delta; int peak; };
  };
  unsigned : 1;
  int count;
} Reading;

meta static Reading scale(Reading r) {
  r.sample *= 2;
  r.delta += r.peak;
  return r;
}

static Reading fixed = $scale((Reading){.peak = 6, .device = 8,
                                         .sample = 4, .delta = 3, .count = 2});
int main(void) {
  Reading local = $scale((Reading){7, {3, {-2, 5}}, 2});
  Reading flat = $scale((Reading){1, 2, 3, 4, 5});
  printf("%u %u %d %d %d\n", fixed.device, fixed.sample, fixed.delta,
         fixed.peak, fixed.count);
  printf("%u %u %d %d %d\n", local.device, local.sample, local.delta,
         local.peak, local.count);
  printf("%u %u %d %d %d\n", flat.device, flat.sample, flat.delta,
         flat.peak, flat.count);
  return 0;
}
