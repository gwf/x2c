#include "x2c.x"

typedef struct Row { const int *data; int count; } Row;
meta static Row sample(void) => (Row){0};
int main(void) { return $sample().count; }
