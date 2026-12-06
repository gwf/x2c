/*  host.x -- call an ordinary x2c function from a runtime module */
#include "native-module.x"

int main(int argc, char **argv) {
  if (argc != 2) return 2;
  NativeModule module = NativeModule.build(String.new(argv[1]));
  Func square = module["square"];
  printf("%lld\n", square(7).integer());
  return 0;
}
