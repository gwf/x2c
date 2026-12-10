#include "derive.x"
typedef struct Sample {int x;} Sample;
$derive(Sample, <equal>, <bogus>);
