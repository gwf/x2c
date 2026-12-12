---
slug: autodiff
section: magic
tab: autodiff
title: Fit a growth curve.
---

<!-- ignore: the import needs the autodiff package directory. -->
```x2c,ignore
~// Fit the two parameters of a logistic growth model to observations by
~// gradient descent. The loss integrates the model with 4000 Euler steps and
~// compares it with the observed curve along the way, so its gradient runs
~// through a long loop with a branch inside; $ad.checkpoint keeps the tape
~// small by replaying the loop in blocks of 64 steps.
~#include "x2c.x"
~#include <stdio.h>
~#include <math.h>
import "autodiff";

~// The observations come from the same model with rate 0.9 and capacity 50.
~static double observed(double t) => 50.0 / (1.0 + 49.0 * exp(-0.9 * t));
~
$ad.checkpoint(64)
static double loss(double rate, double capacity) {
  double p = 1.0, t = 0.0, sum = 0.0;
  for (int step = 0; step < 4000; step++) {
    p += 0.0025 * rate * p * (1.0 - p / capacity);
    t += 0.0025;
    if (step % 400 == 399) {
      double residual = p - 50.0 / (1.0 + 49.0 * exp(-0.9 * t));
      sum += residual * residual;
    }
  }
  return sum;
}

int main(void) {
  double rate = 0.5, capacity = 30.0, d_rate, d_capacity, h = 1e-6;
  double value = loss_grad(rate, capacity, &d_rate, &d_capacity);
~  printf("loss %.6f\n", value);
~  // Three decimals: the central difference subtracts two losses near 4702
~  // that differ by about 0.03, which leaves ten or eleven good digits, so
~  // printing six decimals would show digits that vary between platforms.
~  printf("d/drate     %.3f  finite difference %.3f\n", d_rate,
~         (loss(rate + h, capacity) - loss(rate - h, capacity)) / (2 * h));
~  printf("d/dcapacity %.3f  finite difference %.3f\n", d_capacity,
~         (loss(rate, capacity + h) - loss(rate, capacity - h)) / (2 * h));
  for (int i = 1; i <= 200; i++) {
    value = loss_grad(rate, capacity, &d_rate, &d_capacity);
    rate -= 1e-5 * d_rate;
    capacity -= 1e-2 * d_capacity;
    if (i % 50 == 0)
      printf("step %2d  loss %10.6f  rate %.4f  capacity %.4f\n",
             i, value, rate, capacity);
  }
~  printf("observed(4) %.4f  model(4) %.4f\n", observed(4.0),
~         capacity / (1.0 + (capacity - 1.0) * exp(-rate * 4.0)));
  return 0;
}
```

Can we recover a growth rate and a maximum population from ten observations? We know the answer because we generated the observations with a rate of 0.9 and a capacity of 50. For each pair of estimates, `loss` simulates 4,000 time steps and measures the squared error at those ten points.

`$ad.checkpoint(64)` is a decorator implemented with x2c `meta` functions.
It reads the typed syntax tree and generates `loss_grad` beside the original
function. The generated function returns the loss and writes its derivatives
into `d_rate` and `d_capacity`. Those derivatives account for the entire
simulation, including the branch that selects which steps contribute to
the error. The compiler itself has no differentiation code.

<section class="code-note" data-code-line="17">

### Improve the fit.

The outer loop adjusts the two estimates 200 times. Starting from 0.5 and 30, it reaches approximately 0.9006 and 49.9922.

To save memory, the generated code keeps a checkpoint every 64 simulation steps. When it needs intermediate values to compute derivatives, it replays that block of steps from the checkpoint.

The full program also compares the generated gradient with finite
differences before fitting.

<a href="https://github.com/gwf/x2c/blob/main/packages/autodiff/src/autodiff-macros.x" data-example-action="source">Autodiff macros</a>

</section>
