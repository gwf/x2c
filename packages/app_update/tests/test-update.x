import "app_update" with AppUpdate;
#include <unistd.h>

static Symbol finish(AppUpdate update) {
  for (int i = 0; i < 1500; i++) {
    Symbol state = update.phase();
    if (state != <checking> && state != <installing>) return state;
    usleep(10000);
  }
  return <timeout>;
}

static bool expect(AppUpdate update, Symbol actual, Symbol expected) {
  if (actual == expected) return true;
  fprintf(stderr, "Unexpected phase: %s\n", update.message() ? update.message() : "(no message)");
  return false;
}

int main(int argc, char **argv) {
  if (argc == 2 && !strcmp(argv[1], "--resume=one argument & two")) {
    puts("resumed");
    return AppUpdate.relaunch();
  }
  if (argc != 3) return 2;
  String scenario = String.new(argv[2]);
  String installed = scenario == "shorter" || scenario == "available" ? "1.10.0" : "1.10";
  auto AppUpdate update = AppUpdate.new("org.example.probe", "probe", String.new(argv[1]),
          installed, "4", "1111111111111111111111111111111111111111");
  if (update.restart(NULL) || AppUpdate.relaunch()) return 1;
  if (scenario == "restart") {
    update.state = <installed>;
    if (update.restart(NULL)) return 1;
    update.installed_path = realpath(argv[0], NULL);
    if (!update.restart("--resume=one argument & two") || update.restart(NULL)) return 1;
    update = update.close();
    return AppUpdate.relaunch();
  }
  update.install();
  if (!expect(update, update.phase(), <idle>)) return 1;
  update.check();
  update.check();
  if (scenario == "close-during-check") return 0;
  if (scenario == "current" || scenario == "older" || scenario == "older-build")
    return !expect(update, finish(update), <current>);
  if (scenario == "shorter") {
#ifdef __linux__
    return !expect(update, finish(update), <failed>) || !strstr(update.message(), "downgrade");
#else
    return !expect(update, finish(update), <available>);
#endif
  }
  if (scenario == "available" || scenario == "refresh" || scenario == "higher-build")
    return !expect(update, finish(update), <available>);
  if (scenario == "tampered" || scenario == "download-redirect") {
    if (!expect(update, finish(update), <available>)) return 1;
    update.install();
    if (!expect(update, finish(update), <failed>)) return 1;
    if (update.restart(NULL)) return 1;
    if (scenario == "tampered" && !strstr(update.message(), "SHA-256")) return 1;
  } else if (!expect(update, finish(update), <failed>)) return 1;
  update.check();
  return !expect(update, finish(update), scenario == "tampered" || scenario == "download-redirect"
      ? <available> : <failed>);
}
