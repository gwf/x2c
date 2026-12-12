/*  echo.x -- one function for each type that crosses to Python

    Each `echo_` function returns its argument. The round trip, hostile
    call, and memory rows of the Python scoreboard call them.
*/

#include "substring-map.x"
#include "typed-array.x"
#include "typed-map.x"
#include <stdbool.h>
#include <stdint.h>

typedef struct Point { double x, y; } Point;
typedef struct Named { String name; int count; Point at; } Named;

bool echo_bool(bool v) => v;
bool is_even(long n) => n % 2 == 0;
long count_true(bool a, bool b, bool c) => a + b + c;
void take_bool(bool v) {}

// Occupy both a wrapper name and names it might use for arguments.
int x2c_wrap_a0(int n) => n + 7;
String a0(bool yes) => yes ? "yes" : "no";
bool a2(int x, int y, int z) => x + 2 * y == z;
const char *answer(bool yes) => yes ? "yes" : "no";
Array items(bool yes) => yes ? [1] : [2];

long echo_long(long v) => v;
int echo_int(int v) => v;
short echo_short(short v) => v;
char echo_char(char v) => v;
unsigned echo_unsigned(unsigned v) => v;
unsigned long echo_ulong(unsigned long v) => v;
long long echo_llong(long long v) => v;
uint8_t echo_byte(uint8_t v) => v;
double echo_double(double v) => v;
float echo_float(float v) => v;
String echo_string(String v) => v;
Symbol echo_symbol(Symbol v) => v;
const char *echo_text(const char *v) => v;
Substr echo_substr(Substr v) => v;
Var echo_var(Var v) => v;
List echo_list(List v) => v;
Array echo_array(Array v) => v;
Map echo_map(Map v) => v;
Bytes echo_bytes(Bytes v) => v;
Block echo_block(Block v) => v;
ArrayChar echo_chars(ArrayChar v) => v;
ArrayShort echo_shorts(ArrayShort v) => v;
ArrayInt echo_ints(ArrayInt v) => v;
ArrayLong echo_longs(ArrayLong v) => v;
ArrayFloat echo_floats(ArrayFloat v) => v;
ArrayDbl echo_doubles(ArrayDbl v) => v;
ArrayString echo_strings(ArrayString v) => v;
MapIntInt echo_int_map(MapIntInt v) => v;
MapLongDouble echo_double_map(MapLongDouble v) => v;
MapStringString echo_string_map(MapStringString v) => v;
MapStringInt echo_count_map(MapStringInt v) => v;
Point echo_point(Point v) => v;
Named echo_named(Named v) => v;
Func echo_func(Func v) => v;

// Results that Python can compute for itself.

long add(long a, long b) => a + b;
void nothing(void) {}
double mix(int a, double b, String c, List d) => a + b + c.len() + d.len();
List gather(long first, List @rest) => cons(first, rest);
int byte_count(String text) => text.len();

long sum_longs(ArrayLong values) {
  long total = 0;
  foreach (long value in values) total += value;
  return total;
}

double sum_doubles(ArrayDbl values) {
  double total = 0;
  foreach (double value in values) total += value;
  return total;
}

String join(ArrayString parts, String between) {
  Buffer out = Buffer.new();
  int first = 1;
  foreach (String part in parts) {
    // The empty String is NULL, which Buffer.write refuses.
    if (!first && between) out.write(between);
    if (part) out.write(part);
    first = 0;
  }
  return out;
}

MapSubInt word_counts(String text) {
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in text) counts.increment(word);
  return counts;
}

/* Refuses a count that would make a test function run for minutes. */
static void _bounded(String operation, long count) {
  if (count > 1000000)
    raise %(bad-arg (operation $operation) (reason "count is too large"));
}

// Python callables as Func.

Var call(Func f, Var v) => f(v);
Var call_two(Func f, Var a, Var b) => f(a, b);
long call_many(Func f, long times) {
  _bounded("call_many", times);
  long total = 0;
  for (long i = 0; i < times; i++) total += (long) f(i);
  return total;
}
Func adder(long n) => %!(long x) => x + n;

// Handles: one type with a Var tag and one bare pointer.

typedef struct Counter { long n; String label; Array seen; } *Counter;
Var Counter.var(Counter c) => Var.new(<counter>, c);
Counter Var.counter(Var v) => (Counter) v.pointer();
protocol Var(Counter);

Counter Counter.new(long start, String label) {
  Counter c = Scope.malloc(sizeof(struct Counter));
  c.n = start;
  c.label = label;
  c.seen = [];
  return c;
}
long Counter.next(Counter c) => ++c.n;
String Counter.label(Counter c) => c.label;
void Counter.rename(Counter c, String label) { c.label = label; }
void Counter.see(Counter c, Var value) { c.seen.push(value); }
Array Counter.seen(Counter c) => c.seen;
Counter Counter.pair(Counter a, Counter b) {
  Counter c = Counter.new(a.n + b.n, a.label);
  c.seen.push(a.seen);
  c.seen.push(b.seen);
  return c;
}
List Counter.scratch(Counter c, int n) {
  _bounded("Counter.scratch", n);
  List out = NULL;
  for (int i = 0; i < n; i++) out = cons(c.n + i, out);
  return out;
}
Counter echo_counter(Counter c) => c;

// Two pointer types with no Var tag. Python tells them apart by name.

typedef struct Stack { Array items; } *Stack;
typedef struct Cell { long value; } *Cell;

Stack Stack.new(void) {
  Stack stack = Scope.malloc(sizeof(struct Stack));
  stack.items = [];
  return stack;
}
void Stack.push(Stack s, Var value) { s.items.push(value); }
Var Stack.pop(Stack s) {
  Var top = s.items[-1];
  s.items.pop();
  return top;
}
long Stack.len(Stack s) => s.items.len();
Stack Stack.find(Stack s, long size) => s.items.len() == size ? s : NULL;

Cell Cell.new(long value) {
  Cell cell = Scope.malloc(sizeof(struct Cell));
  cell.value = value;
  return cell;
}
long Cell.value(Cell cell) => cell.value;
const Cell maybe_cell(bool yes) => yes ? Cell.new(7) : NULL;

void *raw_new(long value) {
  long *cell = Scope.malloc(sizeof(long));
  *cell = value;
  return cell;
}
long raw_get(void *cell) => *(long *) cell;

// Errors.

long fail(String reason) {
  raise %(bad-arg (operation "fail") (reason $reason));
}

/* Raises with a region and a pool still open. */
long fail_open(int depth) {
  _bounded("fail_open", depth);
  Scope.open();
  Array kept = [];
  for (int i = 0; i < depth; i++) kept.push(%"item $i");
  if (depth > 3) Pool.open();
  raise %(bad-state (operation "fail_open") (depth $depth));
}

long fail_in(Func f, Var v) {
  try return (long) f(v);
  catch %(py-error): raise %(bad-arg (operation "fail_in") (reason "python"));
}

long at(Array items, int index) => (long) items[index];
long parse_long(String text) {
  long value;
  if (!text.try_long(value))
    raise %(malformed (operation "parse_long") (text $text));
  return value;
}
