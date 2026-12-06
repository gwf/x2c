#include "x2c.x"
typedef struct Extent { int width, height; } Extent;
meta static Extent size(int n) => (Extent){n, 2};
meta static Extent shift(Extent e) => (Extent){e.width + 1, e.height};
static Extent item = $shift($size(2));
int main(void) {printf("%d %d\n", item.width, item.height); return 0;}
