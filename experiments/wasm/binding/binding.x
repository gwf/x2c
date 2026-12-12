#include "lisp-bindings.x"
#include "file.x"
#include "time.x"

extern void *guest_new(int delta);
extern void *guest_reactor(const void *bytes, size_t size);
extern int guest_call(void *guest, long x, long *out);
extern void guest_delete(void *guest);

static Var wasm_step(Func fn, const FuncArg *args) {
  void *const *guest = fn.context();
  long x = x2c_func_value_argument(fn, args, 0, <long>).integer();
  long result;
  if (!guest_call(*guest, x, &result)) raise %(guest-trap);
  return Var.new(<long>, result);
}

static Var native_step(Func fn, const FuncArg *args) {
  long *const *count = fn.context();
  long x = x2c_func_value_argument(fn, args, 0, <long>).integer();
  if (x == -1) raise %(guest-trap);
  **count += 2;
  return Var.new(<long>, x + **count);
}

static Func exported(void *guest) =>
  Func.new_context(wasm_step, %((func ((long))) long), &guest, sizeof guest);

static double elapsed_ms(Duration start) =>
  Time.monotonic().sub(start).total_seconds() * 1000;

static void measure(const char *name, Func fn) {
  const long calls = 200000;
  Duration start = Time.monotonic();
  for (long i = 1; i <= calls; i++) {
    long x = 4294967296L + i;
    if (fn(x).integer() != x + 4 + 2 * i) {
      fprintf(stderr, "%s failed at %ld\n", name, i);
      exit(1);
    }
  }
  double ms = elapsed_ms(start);
  printf("%s %ld calls %.3f ms %.1f ns/call OK\n",
         name, calls, ms, ms * 1e6 / calls);
}

static int check_reactor(const char *path) {
  File file = auto File.open(path, "rb");
  Block bytes = auto Block.new(sizeof(char));
  if (file.read_into(bytes) != <data>) return 1;
  void *guest = guest_reactor(bytes.bytes, bytes.length);
  defer guest_delete(guest);
  auto Lisp lisp = Lisp.new();
  Func probe = exported(guest);
  lisp.bind("probe", probe);
  long wide = 4294967303L;
  if (probe(7).integer() != -41 || lisp.eval(%(probe 8)).integer() != 44 ||
      lisp.eval(%(probe $wide)).integer() != wide + 36) return 1;
  puts("x2c Memory64 reactor, direct and Lisp calls OK");
  return 0;
}

int main(int argc, char **argv) {
  if (argc == 2) return check_reactor(argv[1]);
  if (argc != 1) return 2;
  Duration start = Time.monotonic();
  void *v1 = guest_new(1);
  defer guest_delete(v1);
  Func held = exported(v1);
  printf("v1 setup %.3f ms\n", elapsed_ms(start));

  void *v2 = NULL;
  defer if (v2) guest_delete(v2);
  // The session owns both Funcs and ends before either store is deleted.
  auto Lisp lisp = Lisp.new();
  if (held(40).integer() != 41) return 1;
  lisp.bind("step", held);
  if (lisp.eval(%(step 40)).integer() != 42) return 1;

  start = Time.monotonic();
  v2 = guest_new(2);
  Func current = exported(v2);
  printf("v2 setup %.3f ms\n", elapsed_ms(start));

  lisp.bind("step", current);
  if (lisp.eval(%(step 50)).integer() != 52) return 1;
  if (held(40).integer() != 43) return 1;
  printf("v1 direct 41 Lisp 42 reload v2 52 held v1 43 OK\n");

  try {
    lisp.eval(%(step -1));
    return 1;
  }
  catch %(guest-trap): printf("unreachable caught\n");
  if (lisp.eval(%(step 40)).integer() != 44) return 1;
  printf("v2 after trap 44 OK\n");

  long state = 2;
  long *count = &state;
  Func native = Func.new_context(
    native_step, %((func ((long))) long), &count, sizeof count);
  if (native(40).integer() != 44) return 1;
  measure("native", native);
  measure("wasm", current);
  return 0;
}
