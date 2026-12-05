#include "x2c.x"
#include "meta.x"
#include "meta-named-parameters-api.h"

int c_defined(int count, double weight) => count + (int) weight;

double x_scale(double base, int factor) => base * factor;

meta String format_rows(List rows) => rows ? rows.repr() : "null";

macro Expression $inproc_params(Expr $fn) =>
  $format_rows($Code.named_parameters($fn));

meta String helper_params(String name) {
  return format_rows(Code.named_parameters(name));
}

macro Decorator $capture_params(Unit $target, Name $out) {
  static String $out = $format_rows($Code.named_parameters($target));
  $target
}

$capture_params(captured_fn_params)
int decorated_fn(int count, String label) => count + label.len();

int main(void) {
  printf("inproc c_add: %s\n", $inproc_params(c_add));
  printf("inproc c_mixed: %s\n", $inproc_params(c_mixed));
  printf("inproc c_unnamed: %s\n", $inproc_params(c_unnamed));
  printf("inproc c_empty: %s\n", $inproc_params(c_empty));
  printf("inproc c_variadic: %s\n", $inproc_params(c_variadic));
  printf("inproc c_defined: %s\n", $inproc_params(c_defined));
  printf("inproc x_scale: %s\n", $inproc_params(x_scale));
  printf("helper c_add: %s\n", $helper_params("c_add"));
  printf("helper c_mixed: %s\n", $helper_params("c_mixed"));
  printf("helper c_unnamed: %s\n", $helper_params("c_unnamed"));
  printf("helper c_empty: %s\n", $helper_params("c_empty"));
  printf("helper c_variadic: %s\n", $helper_params("c_variadic"));
  printf("helper c_defined: %s\n", $helper_params("c_defined"));
  printf("helper x_scale: %s\n", $helper_params("x_scale"));
  printf("helper missing: %s\n", $helper_params("does_not_exist"));
  printf("decorated: %s\n", captured_fn_params);
  return 0;
}
