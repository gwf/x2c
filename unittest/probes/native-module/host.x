#include "native-module.x"
#include "time.x"
#include <assert.h>

static Var worker(Var input) => input;

static int rejected(Path image, String expected) {
  int caught = 0;
  try NativeModule.load(image);
  catch %(bad-state (operation ?) (reason ?reason) *):
    caught = reason.str().contains(expected);
  return caught;
}

int main(int argc, char **argv) {
  assert(argc >= 3);
  String mode = String.new(argv[1]);
  Path input = String.new(argv[2]);
  if (mode == "ordinary") return !rejected(input, "--export-runtime");
  if (mode == "mismatch") return !rejected(input, "stamp mismatch");
  if (mode == "hostless")
    return NativeModule.load(input)["version"]().integer() != 17;
  if (mode == "changed") {
    NativeModule changed = NativeModule.build(input);
    return changed["version"]().integer() != 79;
  }
  assert(argc == 6);
  Path source = String.new(argv[3]);
  Duration start = Time.monotonic();
  NativeModule first = NativeModule.build(source);
  Func old = first["version"];
  assert(old().integer() == 31);
  double cold = Time.monotonic().sub(start).total_seconds() * 1000.0;
  start = Time.monotonic();
  NativeModule cached = NativeModule.build(source);
  assert(cached["version"]().integer() == 31);
  double warm = Time.monotonic().sub(start).total_seconds() * 1000.0;
  Path registered = String.new(argv[4]);
  {
    Context context = auto Context.open_isolated_named("load native image");
    NativeModule loaded = NativeModule.load(registered);
    assert(loaded["read_cell"](2).integer() == 4);
  }
  Thread thread = Thread.start(worker, 1);
  assert(thread.join().integer() == 1);
  thread.free();
  source.write_text("long version(void) => 47;\n");
  NativeModule second = NativeModule.build(source);
  assert(second["version"]().integer() == 47 && old().integer() == 31);
  assert(rejected(registered, "frozen"));
  assert(rejected(String.new(argv[5]), "frozen"));
  NativeModule direct = NativeModule.load(input);
  assert(direct.names().len() == 2 && direct["hidden"] == NULL);
  assert(direct["version"]().integer() == 17);
  printf("50-line cold %.3f ms, cached %.3f ms\n", cold, warm);
  puts("retained Func, functions after thread, descriptor freeze passed");
  return 0;
}
