#include "derive.x"
typedef struct Sample {int x;} Sample;
$derive(Sample, <map>, defaults: {y: 1});
