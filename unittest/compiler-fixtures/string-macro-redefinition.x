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

int main(void) {
  String a = first(), b = second(), conditional = CONDITIONAL;
  printf("%s %s %s %s %s\n", a, b, pre(), post(), conditional);
  printf("%d %d %d %d\n", first_test("red"), first_test("blue"),
         second_test("red"), second_test("blue"));
  printf("%s %s\n", native_one(), native_two());
  return 0;
}
