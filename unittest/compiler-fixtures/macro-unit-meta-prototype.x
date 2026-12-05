#include "macro-unit-meta-prototype-provider.x"

macro Unit $export_local(Name $fn) {
  meta double $fn(double);
}

$export_local(sqrt);

meta double importer_eval(void) => sin(0.0) + cos(0.0) + sqrt(9.0);

int main(void) {
  printf("direct=%.1f %.1f %.1f\n", $sin(0.0), $cos(0.0), $sqrt(16.0));
  printf("provider=%.1f importer=%.1f\n",
    $provider_cos_zero(), $importer_eval());
  return 0;
}
