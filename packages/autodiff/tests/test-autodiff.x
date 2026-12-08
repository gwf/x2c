/*  test-autodiff.x -- dual-number family and derivative transformations */

#include "x2c.x"
import "autodiff" with AdTape, AdNode;
#include <math.h>
#include "test-support.x"
#include "../../../unittest/test-macros.x"

typedef struct Dual { double value; double tangent; } Dual;
typedef struct Dual2 { Dual value; Dual tangent; } Dual2;
$ad.dual(Dual, dual, <dual>, double, sin, cos, exp, log, sqrt, tanh);
$ad.dual(Dual2, dual2, <dual2>, Dual,
         Dual.sin, Dual.cos, Dual.exp, Dual.log, Dual.sqrt, Dual.tanh);

static int _near(double a, double b) => fabs(a - b) < 1e-6;

static Dual _dual_mix(Dual x) {
  Dual one = 1.0;
  return x.exp().log().sqrt() * x.tanh() / (x.sin() + one) - x.cos();
}

static double _dual_mix_primal(double x) =>
  _dual_mix((Dual) { x, 0.0 }).value;

static void autodiff_dual_matches_finite_difference(void) {
  double h = 1e-6;
  Dual result = _dual_mix((Dual) { 0.7, 1.0 });
  double estimate =
    (_dual_mix_primal(0.7 + h) - _dual_mix_primal(0.7 - h)) / (2 * h);
  EXPECT_TRUE(_near(result.value, _dual_mix_primal(0.7)));
  EXPECT_TRUE(_near(result.tangent, estimate));
}

static void autodiff_dual_operators_and_converters(void) {
  Dual x = { 3.0, 1.0 };
  Dual two = 2.0;
  Dual y = x * two - x / two + -x;
  EXPECT_TRUE(_near(y.value, 6.0 - 1.5 - 3.0));
  EXPECT_TRUE(_near(y.tangent, 2.0 - 0.5 - 1.0));
  y *= 2.0;
  EXPECT_TRUE(_near(y.tangent, 2.0 * (2.0 - 0.5 - 1.0)));
  EXPECT_TRUE(x > two);
  EXPECT_TRUE(two < x);
  Var boxed = x;
  Dual back = boxed;
  EXPECT_TRUE(_near(back.value, 3.0));
}

static Dual2 _second(Dual2 x) => x.exp() * x.sin();

static void autodiff_nested_family_gives_second_derivative(void) {
  Dual2 x = { { 0.7, 1.0 }, { 1.0, 0.0 } };
  Dual2 result = _second(x);
  double expect = 2.0 * exp(0.7) * cos(0.7);
  EXPECT_TRUE(_near(result.value.value, exp(0.7) * sin(0.7)));
  EXPECT_TRUE(_near(result.tangent.tangent, expect));
}

$ad.forward()
static double _fwd_helper(double a, int k) => pow(a, 2.0) * (double) k;

$ad.forward()
static double _fwd_mixed(double x, double y, int n) {
  double s = 0.0;
  for (int i = 1; i <= n; i++) s += _fwd_helper(x, i) / (double) i;
  double t = x * y + 3.0;
  if (t > 1.0) t *= t;
  else t = -t;
  int j = 0;
  while (j < 2) {
    s -= sin(t) / x;
    j++;
  }
  double u = t > 4.0 ? sqrt(t) : exp(t);
  return u + s - 2.0 * y + tanh(x) + log(x);
}

$ad.reverse()
static double _rev_helper(double a, double b) => a * b + sin(a);

$ad.reverse()
static double _rev_mixed(double x, double y, int n) {
  double s = 0.0;
  for (int i = 1; i <= n; i++) s += _rev_helper(x, y) * (double) i;
  double t = x * y + 3.0;
  if (t > 1.0) t *= t;
  else t = -t;
  int j = 0;
  do {
    s -= sin(t) / x;
    j++;
  } while (j < 2);
  double u = t > 4.0 ? sqrt(t) : exp(t);
  return u + s - 2.0 * y + tanh(x) + log(x);
}

static double _fwd_in_x(double x) => _fwd_mixed(x, 2.0, 3);
static double _rev_in_x(double x) => _rev_mixed(x, 2.0, 3);
static double _rev_in_y(double y) => _rev_mixed(1.0, y, 3);
static double _central(double (*f)(double), double at) {
  double h = 1e-6;
  return (f(at + h) - f(at - h)) / (2 * h);
}

static void autodiff_forward_transform_matches_finite_difference(void) {
  double tangent = _fwd_mixed_dot(1.0, 1.0, 2.0, 0.0, 3);
  EXPECT_TRUE(fabs(tangent - _central(_fwd_in_x, 1.0)) < 1e-5);
  EXPECT_TRUE(fabs(_fwd_mixed_dot(1.0, 0.0, 2.0, 1.0, 3)
                   - _central(%!(y) => _fwd_mixed(1.0, y, 3), 2.0)) < 1e-5);
}

static void autodiff_reverse_transform_matches_finite_difference(void) {
  double x_grad, y_grad;
  double value = _rev_mixed_grad(1.0, 2.0, 3, &x_grad, &y_grad);
  EXPECT_TRUE(fabs(value - _rev_mixed(1.0, 2.0, 3)) < 1e-12);
  EXPECT_TRUE(fabs(x_grad - _central(_rev_in_x, 1.0)) < 1e-5);
  EXPECT_TRUE(fabs(y_grad - _central(_rev_in_y, 2.0)) < 1e-5);
}

$ad.forward()
static double _both(double a, double b) {
  double p = 1.0;
  int k = 0;
  while (k < 3) {
    p *= a + b / (double) (k + 1);
    k++;
  }
  return p;
}

$ad.reverse()
static double _both_grad_source(double a, double b) {
  double p = 1.0;
  int k = 0;
  while (k < 3) {
    p *= a + b / (double) (k + 1);
    k++;
  }
  return p;
}

static void autodiff_forward_and_reverse_agree(void) {
  double a_grad, b_grad;
  _both_grad_source_grad(0.5, 1.5, &a_grad, &b_grad);
  EXPECT_TRUE(fabs(a_grad - _both_dot(0.5, 1.0, 1.5, 0.0)) < 1e-12);
  EXPECT_TRUE(fabs(b_grad - _both_dot(0.5, 0.0, 1.5, 1.0)) < 1e-12);
}

static double _taped(double x0, double y0, double *x_grad, double *y_grad) {
  AdTape tape = AdTape.new();
  AdNode x = tape.input(x0), y = tape.input(y0);
  AdNode s = tape.input(0.0), t = x * y + tape.input(3.0);
  AdNode limit = tape.input(100.0);
  while (t < limit) {
    s = s + t.sin() / x;
    t = t * t;
  }
  AdNode r = s - y.exp() + x.sqrt().log().tanh().cos() - (-x);
  tape.backward(r);
  if (x_grad) *x_grad = x.adjoint;
  if (y_grad) *y_grad = y.adjoint;
  return r.value;
}

static double _taped_in_x(double x) => _taped(x, 2.0, NULL, NULL);
static double _taped_in_y(double y) => _taped(1.5, y, NULL, NULL);

static void autodiff_tape_matches_finite_difference(void) {
  $test.scoped();
  double x_grad, y_grad;
  _taped(1.5, 2.0, &x_grad, &y_grad);
  EXPECT_TRUE(fabs(x_grad - _central(_taped_in_x, 1.5)) < 1e-5);
  EXPECT_TRUE(fabs(y_grad - _central(_taped_in_y, 2.0)) < 1e-5);
}

static void autodiff_tape_rejects_foreign_nodes_without_mutation(void) {
  $test.scoped();
  AdTape tape = AdTape.new(), other = AdTape.new();
  AdNode x = tape.input(2.0), y = other.input(3.0);
  Array nodes = tape->nodes, other_nodes = other->nodes;
  for (int operation = 0; operation < 4; operation++) {
    int caught = 0;
    try {
      switch (operation) {
        case 0: (void) (x + y); break;
        case 1: (void) (x - y); break;
        case 2: (void) (x * y); break;
        case 3: (void) (x / y); break;
      }
    }
    catch %(bad-arg (library "autodiff") *): caught = 1;
    EXPECT_TRUE(caught);
    EXPECT_INT_EQ(nodes.len(), 1);
    EXPECT_INT_EQ(other_nodes.len(), 1);
  }
  AdNode result = x * x;
  tape.backward(result);
  EXPECT_TRUE(_near(x.adjoint, 4.0));
  y.adjoint = 7.0;
  int caught = 0;
  try tape.backward(y);
  catch %(bad-arg (library "autodiff") *): caught = 1;
  EXPECT_TRUE(caught);
  EXPECT_TRUE(_near(x.adjoint, 4.0));
  EXPECT_TRUE(_near(result.adjoint, 1.0));
  EXPECT_TRUE(_near(y.adjoint, 7.0));
  tape.backward(result);
  EXPECT_TRUE(_near(x.adjoint, 4.0));
}

$ad.reverse()
static double _control(double x, double y, int n) {
  double s = 0.0;
  for (int i = 0; i < n; i++) {
    if (i == 1) continue;
    if (s > 40.0) break;
    s += x * x * (double) i + fabs(y) * hypot(x, y);
  }
  double t = x * y + 3.0;
  if (t > 100.0) return t * s;
  int j = 0;
  do {
    s -= sin(t) / x;
    j++;
    if (j > 5) break;
  } while (j < 2);
  return s * atan2(y, x) + fmax(x, y) + fmin(x, y) * log1p(x) - cbrt(y);
}

$ad.checkpoint(4)
static double _checkpointed(double x, double y, int n) {
  double s = 0.0;
  for (int i = 0; i < n; i++) {
    if (i == 1) continue;
    if (s > 40.0) break;
    s += x * x * (double) i + fabs(y) * hypot(x, y);
  }
  double t = x * y + 3.0;
  int j = 0;
  do {
    s -= sin(t) / x;
    j++;
    if (j > 5) break;
  } while (j < 2);
  return s * atan2(y, x) + fmax(x, y) + fmin(x, y) * log1p(x) - cbrt(y);
}

static double _control_in_x(double x) => _control(x, 2.0, 6);
static double _control_in_y(double y) => _control(1.0, y, 6);

static void autodiff_reverse_replays_break_continue_and_return(void) {
  double x_grad, y_grad;
  double value = _control_grad(1.0, 2.0, 6, &x_grad, &y_grad);
  EXPECT_TRUE(fabs(value - _control(1.0, 2.0, 6)) < 1e-12);
  EXPECT_TRUE(fabs(x_grad - _central(_control_in_x, 1.0)) < 1e-5);
  EXPECT_TRUE(fabs(y_grad - _central(_control_in_y, 2.0)) < 1e-5);
  /* The early return path. */
  value = _control_grad(10.0, 20.0, 6, &x_grad, &y_grad);
  EXPECT_TRUE(fabs(value - _control(10.0, 20.0, 6)) < 1e-9);
  EXPECT_TRUE(fabs(x_grad - _central(%!(x) => _control(x, 20.0, 6), 10.0))
              < 1e-3);
}

static void autodiff_checkpoint_agrees_with_full_recording(void) {
  double x_grad, y_grad, x_check, y_check;
  double value = _control_grad(1.0, 2.0, 6, &x_grad, &y_grad);
  double replay = _checkpointed_grad(1.0, 2.0, 6, &x_check, &y_check);
  EXPECT_TRUE(fabs(value - replay) < 1e-12);
  EXPECT_TRUE(fabs(x_grad - x_check) < 1e-12);
  EXPECT_TRUE(fabs(y_grad - y_check) < 1e-12);
  /* Many blocks, one snapshot each. */
  _control_grad(0.1, 0.2, 5000, &x_grad, &y_grad);
  _checkpointed_grad(0.1, 0.2, 5000, &x_check, &y_check);
  EXPECT_TRUE(fabs(x_grad - x_check) < 1e-9);
  EXPECT_TRUE(fabs(y_grad - y_check) < 1e-9);
}

static void autodiff_dual_mixed_operands_and_pow(void) {
  Dual x = { 3.0, 1.0 };
  Dual a = x * 2.0, b = 2.0 - x, c = x / 4.0 + 1.5;
  EXPECT_TRUE(_near(a.value, 6.0) && _near(a.tangent, 2.0));
  EXPECT_TRUE(_near(b.value, -1.0) && _near(b.tangent, -1.0));
  EXPECT_TRUE(_near(c.value, 2.25) && _near(c.tangent, 0.25));
  EXPECT_TRUE(x > 1.0 && !(5.0 < x));
  Dual three = 3.0;
  Dual p = x.pow(three), q = (-x).fabs();
  EXPECT_TRUE(_near(p.value, 27.0) && _near(p.tangent, 27.0));
  EXPECT_TRUE(_near(q.value, 3.0) && _near(q.tangent, 1.0));
}

$ad.both()
static double _stepped(double x, double y, int n) {
  double s = 0.0;
  for (double t = x; t < 5.0; t += 1.0) s += t * y;
  for (int i = 0; i < n; i++) {
    for (int j = 0; j < 2; j++) s += sin(x) * (double) j;
    if (i == 2) continue;
    s += cos(x * y) * (double) i;
  }
  return s;
}

static int _stepped_n = 6;
static double _stepped_in_x(double x) => _stepped(x, 1.5, _stepped_n);
static double _stepped_in_y(double y) => _stepped(0.7, y, _stepped_n);

static void autodiff_continue_with_step_and_for_double(void) {
  double x_grad, y_grad;
  for (_stepped_n = 1; _stepped_n <= 6; _stepped_n++) {
    int n = _stepped_n;
    _stepped_grad(0.7, 1.5, n, &x_grad, &y_grad);
    double dx = _central(_stepped_in_x, 0.7);
    double dy = _central(_stepped_in_y, 1.5);
    EXPECT_TRUE(fabs(x_grad - dx) < 1e-5);
    EXPECT_TRUE(fabs(y_grad - dy) < 1e-5);
    EXPECT_TRUE(fabs(_stepped_dot(0.7, 1.0, 1.5, 0.0, n) - dx) < 1e-5);
    EXPECT_TRUE(fabs(_stepped_dot(0.7, 0.0, 1.5, 1.0, n) - dy) < 1e-5);
  }
}

$ad.both()
static double _scaled_steps(double x) {
  double sum = 0.0;
  for (double t = x; t < 5.0; t *= 2.0) {
    if (t > 1.5 && t < 2.5) continue;
    sum += t;
  }
  return sum;
}

$ad.forward()
static double _assigned_steps(double x) {
  double t = 0.0, sum = 0.0;
  int i = 0;
  for (t = x * x; i < 3; i++, t *= x) sum += t;
  return sum;
}

static void autodiff_differentiates_loop_clauses(void) {
  double gradient;
  _scaled_steps_grad(1.0, &gradient);
  EXPECT_TRUE(_near(gradient, 5.0));
  EXPECT_TRUE(_near(_scaled_steps_dot(1.0, 1.0), gradient));
  EXPECT_TRUE(_near(_scaled_steps_dot(1.0, 1.0),
                    _central(_scaled_steps, 1.0)));
  EXPECT_TRUE(_near(_assigned_steps_dot(1.2, 1.0),
                    _central(_assigned_steps, 1.2)));
}

static void autodiff_tape_skips_inactive_adjoints(void) {
  $test.scoped();
  AdTape tape = AdTape.new();
  AdNode x = tape.input(0.0);
  AdNode before = x.sqrt();
  AdNode result = x + x;
  AdNode after = x.log();
  tape.backward(result);
  EXPECT_TRUE(_near(x.adjoint, 2.0));
  EXPECT_TRUE(_near(before.adjoint, 0.0));
  EXPECT_TRUE(_near(after.adjoint, 0.0));
  tape.backward(before);
  EXPECT_TRUE(isinf(x.adjoint));
  tape.backward(result);
  EXPECT_TRUE(_near(x.adjoint, 2.0));
}

$ad.both()
static double _grouped_calls(double x) =>
  log(x + 1.0) + acosh(x + 1.0) + log2(x + 1.0) + pow(x + 1.0, x - 0.5);

$ad.both()
static double _grouped_updates(double x) {
  double s = x * x;
  s *= x + 1.0;
  s /= x + 2.0;
  s -= x - 1.0;
  return s;
}

static void autodiff_keeps_operand_grouping(void) {
  double gradient;
  _grouped_calls_grad(1.0, &gradient);
  EXPECT_TRUE(fabs(gradient - _central(_grouped_calls, 1.0)) < 1e-5);
  EXPECT_TRUE(fabs(_grouped_calls_dot(1.0, 1.0) - gradient) < 1e-12);
  _grouped_updates_grad(2.0, &gradient);
  EXPECT_TRUE(fabs(gradient - _central(_grouped_updates, 2.0)) < 1e-5);
  EXPECT_TRUE(fabs(_grouped_updates_dot(2.0, 1.0) - gradient) < 1e-12);
}

$ad.both()
static double _power(double x, double y) => pow(x, y);

$ad.both()
static double _root_plus(double x, double y) => sqrt(x) + y;

static void autodiff_forward_skips_partials_without_tangent(void) {
  double x_grad, y_grad;
  _power_grad(0.0, 2.0, &x_grad, &y_grad);
  EXPECT_TRUE(_near(x_grad, 0.0));
  EXPECT_TRUE(_near(_power_dot(0.0, 1.0, 2.0, 0.0), x_grad));
  _root_plus_grad(0.0, 2.0, &x_grad, &y_grad);
  EXPECT_TRUE(_near(y_grad, 1.0));
  EXPECT_TRUE(_near(_root_plus_dot(0.0, 0.0, 2.0, 1.0), y_grad));
}

$ad.both()
static double _source_names(double x, double x_dot, int x_grad) {
  double x_bar = x * x_dot;
  for (int _ad_trip2 = 0; _ad_trip2 < x_grad; _ad_trip2++)
    x_bar += x;
  return x_bar;
}

static void autodiff_preserves_source_names(void) {
  double dx, dy;
  EXPECT_TRUE(_near(_source_names_grad(2.0, 3.0, 2, &dx, &dy), 10.0));
  EXPECT_TRUE(_near(dx, 5.0));
  EXPECT_TRUE(_near(dy, 2.0));
  EXPECT_TRUE(_near(_source_names_dot(2.0, 1.0, 3.0, 1.0, 2), 7.0));
}

static void autodiff_suite(void) {
  $test.run(autodiff_dual_matches_finite_difference);
  $test.run(autodiff_dual_operators_and_converters);
  $test.run(autodiff_nested_family_gives_second_derivative);
  $test.run(autodiff_forward_transform_matches_finite_difference);
  $test.run(autodiff_reverse_transform_matches_finite_difference);
  $test.run(autodiff_forward_and_reverse_agree);
  $test.run(autodiff_tape_matches_finite_difference);
  $test.run(autodiff_tape_rejects_foreign_nodes_without_mutation);
  $test.run(autodiff_reverse_replays_break_continue_and_return);
  $test.run(autodiff_checkpoint_agrees_with_full_recording);
  $test.run(autodiff_dual_mixed_operands_and_pow);
  $test.run(autodiff_continue_with_step_and_for_double);
  $test.run(autodiff_differentiates_loop_clauses);
  $test.run(autodiff_tape_skips_inactive_adjoints);
  $test.run(autodiff_keeps_operand_grouping);
  $test.run(autodiff_forward_skips_partials_without_tangent);
  $test.run(autodiff_preserves_source_names);
}

int main(void) {
  TestHarness_begin();
  $test.suite(autodiff_suite);
  return TestHarness_finish();
}
