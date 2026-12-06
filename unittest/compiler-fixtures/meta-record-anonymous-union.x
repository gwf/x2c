#include "x2c.x"

typedef struct Sample {
  unsigned sensor;
  union { int count; float value; };
} Sample;

meta static Sample reading(void) => (Sample){.sensor = 7, .count = 9};
int main(void) { return $reading().count; }
