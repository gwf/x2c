import "app_crash" with AppCrash;
#include <unistd.h>

// The launcher supplies a fresh per-user store and optional OS fixture.
int main(int argc, char **argv) {
  auto AppCrash report = AppCrash.new("org.example.test", "test");
  Symbol phase = report.phase();
  for (int i = 0; i < 1000 && phase == <checking>; ++i) {
    usleep(10000);
    phase = report.phase();
  }
  if (argc == 1) return phase != <none>;
  if (phase != <available> || !strstr(report.text(), argv[1])) return 1;
  if (argc != 3 || strcmp(report.message("Test"), argv[2])) return 1;
  report.dismiss();
  return report.phase() != <none>;
}
