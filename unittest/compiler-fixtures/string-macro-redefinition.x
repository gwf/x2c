#define LABEL "r" "ed"
#define QUOTE(x) #x
#ifdef USE_ALT
#define CONDITIONAL "alpha"
#else
#define CONDITIONAL "beta"
#endif

String first(void) { return LABEL; }
String pre(void) { String s = "pre" LABEL "!"; return s; }
const char *native_one(void) { return QUOTE(LABEL); }
int first_test(String word) {
  switch (word) { case LABEL: return 1; default: return 0; }
}
#undef LABEL
#define LABEL "bl" /* joined */ "ue"

String second(void) { return LABEL; }
String post(void) { return "post" LABEL "!"; }
const char *native_two(void) { return QUOTE(LABEL); }
int second_test(String word) {
  switch (word) { case LABEL: return 1; default: return 0; }
}

// The native compiler selects each later definition where it appears.
// The first function and the eager cache precede these directives.
#undef LABEL
#define TAKE_GREEN
#ifdef TAKE_GREEN
#define LABEL "gr" "een"
#else
#define LABEL "other"
#endif
static String saved = LABEL;
inline String joined(void) { return "pre:" LABEL; }
static int third_test(String word) {
  switch (word) { case LABEL: return 1; default: return 0; }
}

#undef LABEL
#undef TAKE_GREEN
#ifdef TAKE_GREEN
#define LABEL "other"
#else
#define LABEL "gold"
#endif
inline String last(void) { return LABEL; }
const char *native_last(void) { return QUOTE(LABEL); }
#undef LABEL

// A conditional inside a function can select the old definition, change
// both arms, or change just one word of an adjacent literal.
#define SHADE "red"
#ifdef USE_ALT
#undef SHADE
#define SHADE "other"
#endif
String base(void) { return SHADE; }
#ifdef USE_ALT
#define PREFIX "light:"
#else
#define PREFIX "dark:"
#endif
inline String inside(void) {
#define TAKE_BLUE
#ifdef TAKE_BLUE
#undef SHADE
#define SHADE "bl" "ue"
#else
#undef SHADE
#define SHADE "other"
#endif
  String chosen = PREFIX SHADE;
#undef TAKE_BLUE
#undef SHADE
  return chosen;
}
#undef PREFIX
int inside_test(String word) {
#ifdef TAKE_BLUE
#define SHADE "blue"
#else
#define SHADE "green"
#endif
  switch (word) { case SHADE: return 1; default: return 0; }
#undef SHADE
}

// Each case takes the definition at its own label, even on the first
// use of the name in the switch.
#define WORD "one"
#define OTHER "old"
int changed_labels(String word) {
  switch (word) {
    case WORD: return 1;
#undef WORD
#define WORD "two"
#undef OTHER
#define OTHER "new"
    case WORD: return 2;
    case OTHER: return 3;
    default: return 0;
  }
}

int main(void) {
  String a = first(), b = second(), conditional = CONDITIONAL;
  printf("%s %s %s %s %s\n", a, b, pre(), post(), conditional);
  printf("%d %d %d %d\n", first_test("red"), first_test("blue"),
         second_test("red"), second_test("blue"));
  printf("%s %s\n", native_one(), native_two());
  printf("%s %s %d %d %s %s\n", saved, joined(), third_test("green"),
         third_test("red"), last(), native_last());
  printf("%s %s %d %d\n", base(), inside(), inside_test("blue"),
         inside_test("green"));
  printf("%d %d %d %d\n", changed_labels("one"), changed_labels("two"),
         changed_labels("old"), changed_labels("new"));
  return 0;
}
