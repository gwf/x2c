#pragma indent
// A line that ends at the `}` of an explicit block takes no `;`. One that
// ends at the `}` of a type or a value still does.
struct Point { int x, y; }
struct Handler { int (*call)(int); }
enum Color { RED, GREEN }
struct Point origin = {1, 2}
int primes[] = {
  2, 3, 5
}

int one(int n) { return n; }
int two(int n) {
  return n * 2;
}
struct Point point(int x, int y) { return (struct Point) {x, y}; }
int Point_sum(struct Point p) => p.x + p.y

typedef struct Box { int size; } *Box
int Box.grow(Box box, int by) { box->size += by; return box->size; }
int Box.default(Box box) { return box->size = 1; }
protocol Growing(T) { int T.grow(T, int); }

macro Stmt $swap(Expr $a, Expr $b) { int held = $a; $a = $b; $b = held; }
macro Unit $answer(Name $name) {
  static int $name(void) { return 42; }
}
$answer(fixture_answer);
meta static List seven(void):
  return $!Expr{ 7 }

int classify(int n):
  if (n < 0) { return -1; }
  else if (n == 0) {
    return 0;
  }
  else { n = 1; }
  return n

struct Point corner(int far):
  struct Point near = {0, 0}
  if far: return (struct Point) {9, 9}
  return near

int main(void):
  int left = 1, right = 2, i = 0
  $swap(left, right)
  do { i++; }
  while (i < 3)
  try { raise %(explicit); }
  catch %(explicit): { puts("caught"); }
  finally { puts("finally"); }
  { int inner = 4; i += inner; }
  Func twice = %!(int n) => { return 2 * n; }
  Map ages = {"ann": 3}
  Map chosen = i ? ages : {"bob": 4}
  struct Box room = {5}
  Box box = &room
  foreach (int prime in %(2 3)) { i += prime; }
  with (left = 8) {
    i += left;
  }
  printf("%d %d %d %d\n", one(1), two(2), Point_sum(point(3, 4)),
         fixture_answer())
  printf("%d %d %d\n", classify(-5), classify(0), classify(5))
  printf("%d %d %d %d\n", left, right, i, corner(1).x + corner(0).x)
  printf("%d %d %d\n", (int) twice(6), chosen.len(), box.grow(2))
  printf("%d %d %d\n", origin.y, primes[2], GREEN)
  printf("%d %d\n", box.default(), $seven())
  return 0
