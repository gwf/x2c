#include "x2c.x"

// The host C compiler decides which subobject a brace initializes after
// elided values, because it alone knows these bounds.
enum { ROWS = 2, COLS = 2, WIDTH = 4 };
#define LAST (COLS - 1)

struct Pair { int number; Var value; };
struct Pair make(int number) => (struct Pair) {number, "made"};
typedef struct Record {
  char names[COLS][WIDTH];
  int count;
  String text;
  char tail[WIDTH];
  Var value;
} Record;

static int calls;
static int next(void) { return ++calls; }

static int numbers[ROWS][COLS] = {1, 2, {3}};
static String words[ROWS][COLS] = {"a", "b", {"c"}};
static struct Pair pairs[ROWS][COLS] = {make(1), {2, "two"}, {{3, 4.5}}};
static struct { String name; struct { Var value; int sizes[COLS]; } in[COLS]; }
  nameless[ROWS] = {"n", {{1, {2, 3}}, "e", 4, 5}, "m", {{.sizes = {6}}}};
static Record records[ROWS] = {
  "ab", "cd", 1, "s1", "t1", "v1", "ef", "gh", 2, "s2", {'x', 'y'}, 2.5};
static char deep_text[ROWS][COLS][WIDTH] = {"a", "b", {{'c'}, "d"}};

static void print_records(Record *rows) {
  for (int i = 0; i < ROWS; i++)
    printf(
      "%s %s %d %s %s %s\n", rows[i].names[0], rows[i].names[1],
      rows[i].count, rows[i].text, rows[i].tail, rows[i].value.repr());
}

int main(void) {
  printf(
    "%d %d %d %d\n", numbers[0][0], numbers[0][1], numbers[1][0],
    numbers[1][1]);
  printf(
    "%s %s %s %d\n", words[0][0], words[0][1], words[1][0],
    words[1][1] == NULL);
  printf(
    "%d %s %d %s %d\n", pairs[0][0].number, pairs[0][1].value.repr(),
    pairs[1][0].number, pairs[1][0].value.repr(), pairs[1][1].number);
  printf(
    "%d %s %d %s %d\n", nameless[0].in[0].sizes[1],
    nameless[0].in[1].value.repr(), nameless[0].in[1].sizes[1],
    nameless[1].name, nameless[1].in[0].sizes[0]);
  print_records(records);
  printf("%s %s %s\n", deep_text[0][1], deep_text[1][0], deep_text[1][1]);

  Record local[ROWS] = {
    "ab", "cd", 1, "s1", "t1", "v1", "ef", "gh", 2, "s2", {'x', 'y'}, 2.5};
  print_records(local);
  int cube[ROWS][COLS][COLS] = {1, 2, {3}, {{4}, 5, 6}};
  printf(
    "%d %d %d %d %d\n", cube[0][1][0], cube[0][1][1], cube[1][0][0],
    cube[1][0][1], cube[1][1][1]);
  int chosen[ROWS][COLS] = {next(), next(), {[LAST] = next()}};
  printf("%d %d %d\n", chosen[1][0], chosen[1][1], calls);
  Var empty[ROWS][COLS] = {1, "x", {}};
  Map maps[ROWS][COLS] = {{}, {{}, {}}};
  printf(
    "%s %d %d %d\n", empty[0][1].repr(), empty[1][0].u64 == 0,
    maps[0][0] == NULL, maps[1][1] == NULL);
  return 0;
}
