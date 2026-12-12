# Automatic Differentiation

The `autodiff` package differentiates ordinary `double` code four ways:

- Dual numbers carry a derivative through operators at runtime.
- `$ad.forward()` generates a tangent function beside a decorated function,
  at compile time, from the typed AST.
- `$ad.reverse()` generates a gradient function the same way, recording a
  tape during the forward sweep. `$ad.checkpoint(K)` computes the same
  gradient with a tape about `K` times smaller.
- `autodiff.x` records a runtime tape for code that the decorators cannot
  transform.

Install the optional package with `x2c install autodiff`. All four methods
use ordinary x2c macros, protocols, decorators, and runtime code. The
compiler has no built-in support for differentiation. The package in
`packages/autodiff` has no native dependency.

The runtime unit, `autodiff.x`, includes `autodiff-macros.x`. A single
`import "autodiff";` therefore gives you both the macros and the runtime
tape. You can also include the macro module directly by path. The examples
below use its short name. The
package's [README](https://github.com/gwf/x2c/blob/main/packages/autodiff/README.md)
lists its files and checks.
For other specialized capabilities, see [Advanced Topics](../library/advanced-topics.md).

## Dual numbers

Declare a struct with `value` and `tangent` fields and let `$ad.dual`
generate its arithmetic. The scalar type and the primitives it lifts are
holes, so the same family nests:

<!-- ignore: the macros need the autodiff package source path. -->
```x2c,ignore
~#include <math.h>
#include "autodiff-macros.x"

typedef struct Dual { double value; double tangent; } Dual;
typedef struct Dual2 { Dual value; Dual tangent; } Dual2;

$ad.dual(Dual, dual, <dual>, double, sin, cos, exp, log, sqrt, tanh);
$ad.dual(Dual2, dual2, <dual2>, Dual,
         Dual.sin, Dual.cos, Dual.exp, Dual.log, Dual.sqrt, Dual.tanh);

static Dual2 cube(Dual2 x) => x * x * x;

int main(void) {
  Dual x = { 2.0, 1.0 };
  Dual y = x * x * x - 2.0 * x;
  Dual2 z = cube((Dual2) { { 2.0, 1.0 }, { 1.0, 0.0 } });
  return y.tangent == 10.0 && z.tangent.tangent == 12.0 ? 0 : 1;
}
```

The holes are the struct type, the converter name, a fresh `Var` tag, the
scalar type, and the scalar spellings of `sin`, `cos`, `exp`, `log`,
`sqrt`, and `tanh`. Declare every struct of the family before the first
invocation. Each instantiation adopts `protocol Var`, so `+ - * /`, unary
`-`, comparisons, and dotted calls such as `x.sin()`, `x.fabs()`, and
`x.pow(y)` resolve to the generated methods. A `double` beside a dual
operand converts through the generated converter, so `2.0 * x` and
`x > 1.0` read as they would on scalars.

Use a different C type for each level of differentiation. If you
differentiate a function that already takes a derivative, use the next type
in the family for the inner derivative.

Mixing `Dual` and `Dual2` in one expression is a type error. But if you use
`Dual` at both levels, the compiler cannot distinguish the inner
perturbation from the outer one. You can get a wrong result without a
diagnostic. This problem is called *perturbation confusion*. A dynamically
typed implementation that tags each perturbation can distinguish the two
even when they have the same type.

## Forward mode by transformation

`$ad.forward()` decorates a file-scope function that returns `double` and
emits `NAME_dot` beside it. Each `double` parameter is followed by its
tangent. The function returns the directional derivative.

<div class="reading-wide">

<!-- ignore: the macros need the autodiff package source path. -->
```x2c,ignore
~#include <math.h>
#include "autodiff-macros.x"

$ad.forward()
static double scale(double a, int k) => a * (double) k;

$ad.forward()
static double model(double x, double y, int n) {
  double s = 0.0;
  for (int i = 1; i <= n; i++) s += scale(x, i) / y;
  double t = x * y + 3.0;
  if (t > 1.0) t *= t;
  else t = -t;
  return sin(t) / x - 2.0 * y + s;
}

int main(void) {
  double df_dx = model_dot(1.0, 1.0, 2.0, 0.0, 3);
  double df_dy = model_dot(1.0, 0.0, 2.0, 1.0, 3);
  return df_dx > 22.9 && df_dx < 23.0 && df_dy > 6.4 && df_dy < 6.5 ? 0 : 1;
}
```

</div>

The transformation reads the typed AST. `double` parameters and plain
`double` locals carry tangents; other `double` expressions are constants,
and `int` control flow is copied unchanged. Supported statements are
declarations, assignment including compound assignment and increments,
`if`, `while`, `do`, `for`, `break`, `continue`, and `return`. Supported
expressions are literals, identifiers, parentheses, casts, `+ - * /`,
unary `-`, the conditional operator, the primitives listed below, and
calls to functions decorated with `$ad.forward()` earlier in the same
unit, which become calls to their `_dot` siblings. Anything else is a
diagnostic at the invocation that names the statement or expression.

The generated function uses plain scalar C. Tangents and other generated
locals use the compiler's numeric names. The transformation folds zero and
unit factors while generating the derivative. A primitive term tests its
tangent against zero before multiplying, so an infinite partial such as
`sqrt` at 0 does not turn a zero tangent into NaN.

## Reverse mode by transformation

`$ad.reverse()` emits `NAME_grad`. The original parameters are followed by
one `double *` output per `double` parameter, in parameter order. The
function returns the primal value and writes its partials to those outputs.
The unit must include `typed-array.x` because the generated function records
a tape on an `ArrayDbl`.

<!-- ignore: the macros need the autodiff package source path. -->
```x2c,ignore
~#include "typed-array.x"
~#include <math.h>
#include "autodiff-macros.x"

$ad.reverse()
static double model(double x, double y, int n) {
  double s = 0.0;
  for (int i = 0; i < n; i++) {
    if (i == 1) continue;
    if (s > 40.0) break;
    s += x * x * (double) i;
  }
  double t = x * y + 3.0;
  if (t > 100.0) return t * s;
  return sin(t) / x - 2.0 * y + s;
}

int main(void) {
  double x_grad, y_grad;
  double value = model_grad(1.0, 2.0, 6, &x_grad, &y_grad);
  return fabs(value - 9.041076) < 1e-6 && fabs(x_grad - 29.526249) < 1e-6
      && fabs(y_grad + 1.716338) < 1e-6 ? 0 : 1;
}
```

The forward sweep runs the original statements and records what the reverse
sweep will need. Before each assignment, it pushes the old value onto the
tape. If either arm of an `if` has statements to replay in reverse, it
records which arm ran.

Each loop iteration ends by pushing an exit code. Zero means the loop body
ran to completion. A `break` or `continue` has its own code. A `return`
pushes its code and jumps to the reverse sweep.

The reverse sweep pops these records in reverse order. Before accumulating
the adjoints for each assignment, it restores the value the assignment
overwrote. Each partial derivative is then evaluated at the same values as
in the forward sweep. Restoring the values avoids the need to rename
variables into single-assignment form.

For every exit, the statements that ran before it are known at compile
time, and the transformation generates the reverse of exactly that prefix. A loop's
reverse pops the trip count and then, per iteration, the exit code that
selects among those prefixes. Loops nest, `do` becomes a `while` with a
first-iteration flag, and a `return` inside a loop reverses the partial
iteration and then the completed ones. Every local is hoisted to the
function head, so names must be unique within the function. `goto`,
`switch`, and assignment inside a larger expression are diagnostics.

Calls to functions decorated with `$ad.reverse()` earlier in the unit call
their `_grad` siblings, which recompute the callee's primal and return its
partials. `$ad.both()` emits both siblings; two decorators cannot stack when
each produces several items.

## Checkpointing

With `$ad.reverse()`, the tape holds every value overwritten in every
iteration. For a long loop, you can trade a second run of the loop for a
smaller tape.

`$ad.checkpoint(K)` divides each loop into blocks of `K` iterations. Once
per block the forward sweep saves a snapshot of the variables the loop
assigns. It skips the usual recording. During the reverse sweep it restores
each snapshot, replays the block with recording enabled, then reverses that
replay.

Only one block's tape is needed at a time. Snapshot storage still grows with
the number of iterations, at one snapshot per `K` iterations. The replay
preserves `break` and `continue`. A checkpointed loop cannot contain
`return`.

<!-- ignore: the macros need the autodiff package source path. -->
```x2c,ignore
~#include "typed-array.x"
~#include <math.h>
#include "autodiff-macros.x"

$ad.checkpoint(64)
static double relax(double x, double y, int steps) {
  double s = x;
  for (int i = 0; i < steps; i++) s += 0.001 * (y - s) * cos(s * 0.01);
  return s;
}

int main(void) {
  double x_grad, y_grad;
  double value = relax_grad(1.0, 3.0, 100000, &x_grad, &y_grad);
  return fabs(value - 3.0) < 1e-9 && fabs(y_grad - 1.0) < 1e-9 ? 0 : 1;
}
```

We measured a 2,000,000-step relaxation loop on an Apple M4 Max on
2026-12-12. Each variant of
`packages/autodiff/benchmarks/autodiff-checkpoint.x` ran in a fresh process.
The table reports peak resident memory and CPU time for the loop.

| Variant | Peak memory | CPU time |
| --- | --- | --- |
| primal only | 2.2 MiB | 0.028 s |
| `$ad.reverse()` | 49.2 MiB | 0.060 s |
| `$ad.checkpoint(16)` | 5.3 MiB | 0.086 s |
| `$ad.checkpoint(64)` | 2.8 MiB | 0.084 s |
| `$ad.checkpoint(256)` | 2.5 MiB | 0.084 s |
| `$ad.checkpoint(1024)` | 2.4 MiB | 0.088 s |

Full recording stores three doubles per iteration. Checkpointing runs the
loop twice. In this run, it used 2.4 to 5.3 MiB and took 0.084 to 0.088 s.
Snapshots account for most of its memory at small `K`.
The block tape accounts for most of its memory at large `K`.

This is two-level checkpointing with a fixed block size. The
divide-and-conquer schedule of Siskind and Pearlmutter (2018), which needs
no block size and achieves logarithmic growth, is not implemented; a
program whose loops outgrow a fixed block can nest the decorated function
in a caller that is itself decorated.

## A worked example

`packages/autodiff/examples/autodiff-fit.x` fits the rate and capacity of a logistic
growth model to observations. The loss integrates the model with 4,000
Euler steps and accumulates squared residuals at ten sample times inside
the loop, so the gradient runs through a long loop with a branch in it.
The example prints the gradient beside a central finite difference, then
takes gradient-descent steps:

```text
loss 4702.386283
d/drate     -15650.816053  finite difference -15650.816049
d/dcapacity -118.848124  finite difference -118.848118
step 50  loss   2.373136  rate 0.9140  capacity 49.1688
step 100  loss   0.014606  rate 0.9016  capacity 49.9274
...
```

The parameters recover the true values 0.9 and 50 to three digits; the
remaining loss is the Euler discretization error of the model itself.

## Primitives

Both transformations differentiate calls to these `<math.h>` functions,
whose derivatives are closed forms in the same primitives:

| Family | Functions |
| --- | --- |
| Trigonometric | `sin cos tan asin acos atan atan2` |
| Hyperbolic | `sinh cosh tanh asinh acosh atanh` |
| Exponential | `exp exp2 expm1 log log2 log10 log1p pow` |
| Roots and norms | `sqrt cbrt hypot` |
| Piecewise | `fabs fmin fmax` |

`fabs`, `fmin`, and `fmax` differentiate as the branch that was taken;
at a tie the derivative follows the first argument. The dual family
provides the subset its holes name, plus `fabs` and a `pow` computed as
`exp(b log a)`, which unlike C `pow` needs a positive base.

## Runtime tape

When the shape of the computation depends on data in ways the decorators
reject, import the package's runtime tape and record it:

<!-- ignore: an import needs the built autodiff package archive. -->
```x2c,ignore
import "autodiff" with AdTape, AdNode;
int main(void) {
  AdTape tape = AdTape.new();
  AdNode x = tape.input(1.5), y = tape.input(2.0);
  AdNode t = x * y, limit = tape.input(100.0);
  while (t < limit) t = t * t;
  AdNode r = t.log() - y.exp();
  tape.backward(r);
  return x.adjoint > 0.0 && y.adjoint < 0.0 ? 0 : 1;
}
```

Every operation records a closure that propagates its adjoint to its
operands; `AdTape.backward` seeds the result and replays the tape in
reverse, skipping callbacks whose adjoints are zero. An unused singular
operation therefore does not contaminate the requested gradient. Repeating
`backward` clears the previous adjoints before seeding the new result.
Values box through `Var` and each operation allocates a node in
the active `Scope`, so this is the slow path.

Use one tape for a computation, creating constants with that tape's `input` as
well. Binary arithmetic operations reject nodes from different tapes with
`<bad-arg>` before recording anything. `backward` rejects a result from another
tape before clearing or seeding adjoints. Keep the tape and its nodes alive
together; do not change a recorded node's `tape` field.

## Choosing

Use dual numbers for a few derivatives of small functions, or for
higher-order derivatives through nesting. Use `$ad.forward()` when the
generated scalar C should be readable or when the function has few inputs.
Use `$ad.reverse()` for gradients with many inputs, and
`$ad.checkpoint(K)` when its loops run long. Use the tape when the
decorators reject the code. For gradients over tensors rather than
scalars, the [torch package](torch.md) reaches libtorch's autograd
through the same operator protocols.

## Background

Forward-mode accumulation over a program's elementary operations goes
back to Wengert (1964); Baydin et al. (2018) survey the field and its
vocabulary. The transformation route follows the standard formulation of
forward and reverse mode over a program's statements (Griewank and
Walther, 2008): recording overwritten values rather than renaming into
single-assignment form is the classic tape discipline, and the exit-code
treatment of control flow makes the replay exact for `break`, `continue`,
and early `return`. Two-level checkpointing is the simplest member of the
family that Griewank (1992) made logarithmic and that Siskind and
Pearlmutter (2018) freed from user annotation.

Siskind and Pearlmutter (2005) analyzed perturbation confusion. Manzyuk et
al. (2019) studied it for higher-order functions. The dual numbers in this
package have no perturbation tags. You must use a distinct type at each
nesting level.

The runtime uses a Wengert tape. In place of an opcode, each entry holds a
closure that propagates an adjoint to its operands. Pearlmutter and Siskind
(2008) instead return backpropagator functions that compose without a tape.

That work also treats derivative operators as first-class values that can
apply to arbitrary closures. Removing the overhead by program analysis
requires compiler support and is outside the scope of these macros.

- R. E. Wengert. A simple automatic derivative evaluation program.
  *Communications of the ACM* 7(8), 1964.
- A. Griewank. Achieving logarithmic growth of temporal and spatial
  complexity in reverse automatic differentiation. *Optimization Methods
  and Software* 1(1), 1992.
- J. M. Siskind and B. A. Pearlmutter. Perturbation confusion and
  referential transparency: correct functional implementation of
  forward-mode AD. *Implementation and Application of Functional
  Languages*, 2005.
- B. A. Pearlmutter and J. M. Siskind. Reverse-mode AD in a functional
  framework: Lambda the ultimate backpropagator. *ACM Transactions on
  Programming Languages and Systems* 30(2), 2008.
- A. Griewank and A. Walther. *Evaluating Derivatives: Principles and
  Techniques of Algorithmic Differentiation*, 2nd ed. SIAM, 2008.
- A. G. Baydin, B. A. Pearlmutter, A. A. Radul, and J. M. Siskind.
  Automatic differentiation in machine learning: a survey. *Journal of
  Machine Learning Research* 18, 2018.
- J. M. Siskind and B. A. Pearlmutter. Divide-and-conquer checkpointing
  for arbitrary programs with no user annotation. *Optimization Methods
  and Software* 33(4-6), 2018.
- O. Manzyuk, B. A. Pearlmutter, A. A. Radul, D. R. Rush, and
  J. M. Siskind. Perturbation confusion in forward automatic
  differentiation of higher-order functions. *Journal of Functional
  Programming* 29, 2019.
