#include "x2c.x"

// A String promotion of a macro takes the definitions in force at its use,
// including those of the macros its body names.
#define VERSION "1"
#define NAME "app-" VERSION
int early(void) { String word = "k"; return word.len(); }
String first(void) { return NAME; }
int first_case(String word) {
  switch (word) { case NAME: return 1; default: return 0; }
}
#undef VERSION
#define VERSION "2"
String second(void) { return NAME; }
int second_case(String word) {
  switch (word) { case NAME: return 1; case "app-1": return 2; }
  return 0;
}
static String saved = NAME;
inline String shared(void) { return NAME; }
int equal(String word) => word == NAME;
Var boxed(void) { return NAME; }
const char *native(void) { return NAME; }

// C selects both the outer definition and the one its body names.
#define TAKE_FIRST 1
#if TAKE_FIRST
#define LABEL "a" TAIL
#else
#define LABEL "b" TAIL MISSING
#endif
#if TAKE_FIRST
#define TAIL "x"
#else
#define TAIL "y"
#endif
String tail_one(void) { return LABEL; }
#undef TAIL
#if TAKE_FIRST
#define TAIL
#else
#define TAIL "z"
#endif
String tail_two(void) { return LABEL "!"; }
int tail_case(String word) {
  switch (word) { case LABEL: return 1; case "ax": return 2; }
  return 0;
}
#ifdef NEVER
#define ABSENT "never" TAIL
String absent(void) { return ABSENT; }
#endif

// A name for another macro, and a definition inside a function.
#define ONE "one"
#define TWO "two"
#define CURRENT ONE
#define ALIAS "<" CURRENT ">"
String alias(void) {
  String before = ALIAS;
#undef CURRENT
#define CURRENT TWO
  String after = ALIAS;
  return before + after;
}

// Only C can expand a call, so its String is built at the use.
#define TEXT_(value) #value
#define TEXT(value) TEXT_(value)
#define MAJOR 1
#define RELEASE "v" TEXT(MAJOR)
String release_one(void) { return RELEASE; }
#undef MAJOR
#define MAJOR 2
String release_two(void) { return RELEASE; }
#undef MAJOR

int main(void) {
  printf(
    "%s %s %s %s %s %s\n", first(), second(), saved, shared(),
    boxed().repr(), native());
  printf(
    "%d %d %d %d %d\n", first_case("app-1"), first_case("app-2"),
    second_case("app-2"), second_case("app-1"), equal("app-2"));
  printf(
    "%s %s %d %d\n", tail_one(), tail_two(), tail_case("a"),
    tail_case("ax"));
  printf("%s %s %s\n", alias(), release_one(), release_two());
  return early() - 1;
}
