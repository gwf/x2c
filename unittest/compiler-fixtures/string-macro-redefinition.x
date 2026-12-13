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

int main(void) {
  String a = first(), b = second(), conditional = CONDITIONAL;
  printf("%s %s %s %s %s\n", a, b, pre(), post(), conditional);
  printf("%d %d %d %d\n", first_test("red"), first_test("blue"),
         second_test("red"), second_test("blue"));
  printf("%s %s\n", native_one(), native_two());
  printf("%s %s %d %d %s %s\n", saved, joined(), third_test("green"),
         third_test("red"), last(), native_last());
  return 0;
}
