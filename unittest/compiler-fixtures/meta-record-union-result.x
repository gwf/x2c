#include "x2c.x"

typedef union Sample { int code; double level; } Sample;
meta static Sample sample(void) => (Sample){.code = 3};
int main(void) { return $sample().code; }
