#include "x2c.x"
#define COUNT 3
typedef struct Calibration {int sample[COUNT];} Calibration;
meta static Calibration calibrate(Calibration c) {
  c.sample[1] *= 5;
  return c;
}
int main(void) {
  Calibration c = $calibrate((Calibration){.sample = {3, 4, 5}});
  printf("%d %d %d\n", c.sample[0], c.sample[1], c.sample[2]);
  return 0;
}
