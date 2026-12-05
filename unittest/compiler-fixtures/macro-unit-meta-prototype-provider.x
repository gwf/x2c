#pragma once
#include "x2c.x"
#include <math.h>

macro Unit $export_math(Name $fn) {
  meta double $fn(double);
}

$export_math(sin);
$export_math(cos);

meta double provider_cos_zero(void) => cos(0.0);
