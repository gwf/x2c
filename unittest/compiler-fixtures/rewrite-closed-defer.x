#include "rewrite.x"

$rewrite(%(defer *))
meta Code replace_defer(Code node) { return node; }

int main(void) { return 0; }
