#include "system-macros.x"
#include "rewrite.x"

typedef int Heading;
static int turn(int degrees) => ((degrees % 360) + 360) % 360;

$rewrite(%(expr ? (op (!quote -) (expr ("Heading") *))))
meta Code opposite(Code node) {
  match (node) case %(expr ? (op ? ?heading)):
    return $!int{ turn($heading + 180) };
  return node;
}

$rewrite(%(expr ? (op (!quote +=) (expr ("Heading") *) ?)))
meta Code rotate(Code node) {
  match (node) case %(expr ? (op ? ?heading ?delta)):
    return $!(rotate_by(&$heading, $delta));
  return node;
}
static int rotate_by(Heading *h, int degrees) => *h = turn(*h + degrees);

typedef struct Length { int cm; } Length;
typedef struct Meters { int value; } Meters;
protocol Length(T) { void T_extend(T &item, const T *extra); }
Length Meters.length(Meters m) => (Length){100 * m.value};
Meters Length.meters(Length l) => (Meters){l.cm / 100};
void Length_extend(Length &item, const Length *extra) { item.cm += extra->cm; }
protocol Length(Meters);

/* A typedef can reuse storage while defining new operations. Explicit
   adoption connects those methods to a protocol; names alone do not. */
typedef Map Set;
static Set Set.new(List keys) {
  Set set = {};
  foreach (Var key in keys) set[key] = 1;
  return set;
}
static Set Set.add(Set a, Set b) => a.copy().merge(b);
static Set Set.mul(Set a, Set b) =>
  Set.new(a.keys().filter(%!(Var key) => key in b));
protocol Map(T) { T T.add(T, T); T T.mul(T, T); }
protocol Map(Set);

int main(void) {
  Set a = Set.new(%(apple pear)), b = Set.new(%(pear bread));
  Set combined = a + b, common = a * b;
  // Map traversal has no promised order; sort before presenting keys.
  puts($dedent(%"
    Union: $(combined.keys().list().sort().repr())
    Intersection: $(common.keys().list().sort().repr())"));
  Heading direction = 350;
  direction += 30;
  printf("Heading: %d, opposite: %d\n", direction, -direction);
  Meters width = {3}, extension = {2};
  Meters_extend(width, &extension);
  printf("Extended width: %d m\n", width.value);
  return 0;
}
