#include "x2c.x"

// Each object has a type with no name, so its deferred assignment takes the
// compound literal's type from the object.
enum { COUNT = 2 };
typedef struct { String name; int size; } Pair[2];

static struct { String name; int size; } one = {"one", 1};
static struct { String name; int size; } unsized[] = {{"a", 1}, {"b", 2}};
static struct { String name; int size; } bound[COUNT] = {"c", 3, "d", 4};
static Pair pair = {{"e", 5}, {.size = 6}};
static union { int number; String name; } either = {.name = "union"};
static const struct { String name; } fixed[2] = {[1] = {"const"}};
static struct { struct { Var value; }; char tail[4]; } inner = {{"in"}, "xy"};
struct { List items; } shared = {%(a b)};
static struct {
  String name;
  struct { Var value; char text[4]; } rows[2];
} deep[2] = {{"f", {{1, "gh"}}}, {.rows[1] = {2.5, "ij"}}};

int main(void) {
  static struct { String name; int size; } local[] = {{"k", 7}, {"l", 8}};
  printf(
    "%s %d %s %d %s %d\n", one.name, one.size, unsized[1].name,
    unsized[0].size, bound[1].name, bound[0].size);
  printf(
    "%s %d %s %s\n", pair[0].name, pair[1].size, either.name, fixed[1].name);
  printf("%s %s %s\n", inner.value.repr(), inner.tail, shared.items.repr());
  printf(
    "%s %s %s %s %s\n", deep[0].name, deep[0].rows[0].value.repr(),
    deep[0].rows[0].text, deep[1].rows[1].value.repr(), deep[1].rows[1].text);
  printf("%s %d\n", local[1].name, local[0].size);
  return 0;
}
