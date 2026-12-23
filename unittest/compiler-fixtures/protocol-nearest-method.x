#include "x2c.x"
#include <stdio.h>

/* A type between the adopter and the receiver supplies its own members to
   dot calls, operators, `in`, `foreach`, truth tests, and managed locals. */
class Resource { int id; } *;
void Resource.init(Resource r, int id) { r.id = id; }

class Stream Resource;
void Stream.cleanup(Stream s) { printf("close%d ", s.id); s.free(); }
int Stream.equal(Stream a, Stream b) => a.id == b.id;
String Stream.str(Stream s) => %"stream$(s.id)";

class Log Stream;
typedef Stream Handle;

typedef List Row;
typedef Row Record;
static int calls;
Var Row.getindex(Row r, int i) { calls++; return r[i]; }
int Row.contains(Row r, Var item) { calls++; return !(item in (List) r); }
Iter Row.iter(Row r, Iter dest) { calls++; return List.iter(r, dest); }
int Row.truth(Row r) => 0;

/* This body compares with the inherited member. */
int Row.equal(Row a, Row b) { calls++; return a == b; }

/* A method no adoption would accept leaves the inherited member in place. */
typedef List Plain;
int Plain.contains(Plain p) => 7;

/* A nearer method also replaces an inherited base default. */
typedef struct Base { int x; } *Base;
typedef struct Parent { int x; } *Parent;
typedef Parent Child;
typedef Child Leaf;
Base Parent.base(Parent value) => (Base) value;
protocol Base(T) { int T.equal(T, T); int T.rank(T); }
int Base.equal(Base a, Base b) => 1;
int Base.rank(Base value) => 10;
int Child.equal(Child a, Child b) => 0;
protocol Base(Parent);

int main(void) {
  {
    auto Stream s = Stream.new(1);
    auto Log l = Log.new(2);
    auto Handle h = Stream.new(3);
    printf("%s %s %s %s\n", l.str(), %"$l", h.str(), %"$h");
  }
  printf("\n");
  Log a = Log.new(4), b = Log.new(4);
  printf("%d %d\n", a == b, a.equal(b));

  Record r = %(1 2 3), same = %(1 2 3);
  int first = r[0], sum = 0;
  foreach (int value, r) sum += value;
  printf("%d %d %d %d %d", first, sum, 9 in r, r == same, r ? 1 : 0);
  printf(" %d\n", calls);

  Plain plain = %(1 2);
  printf("%d %d\n", 2 in plain, plain.contains());

  struct Parent one = {1}, two = {1};
  Parent p = &one, q = &two;
  Leaf m = &one, n = &two;
  printf("%d %d %d %d\n", p == q, m == n, m.equal(n), m.rank());
  return 0;
}
