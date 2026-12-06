#include "x2c.x"
typedef struct Optional {String label; Symbol key; Array a; Map m; List list; Var v;} Optional;
meta static Optional identity(Optional o) => o;
meta static Optional zero(void) => (Optional){};
meta static Optional sentinel(void) => (Optional){.v = void};
int main(void) {
 Optional a = $zero(), b = $identity((Optional){}), d = $sentinel();
 printf("%d %d %d %d\n", !a.a && !a.list && !a.label, !b.m && !b.key,
        a.v.is_null(), d.v is void);
 return 0;
}
