/*  autodiff.x -- reverse-mode differentiation recorded on a runtime tape

    Copyright (c) 2026 Gary William Flake.

    Import `"autodiff"` to use runtime tapes. Each arithmetic operation
    records a closure that propagates an adjoint back to its operands,
    so a data-dependent computation that `$ad.reverse()` cannot
    transform statically still yields a gradient. Each operation allocates
    a node, so the static decorators in `autodiff-macros.x` remain the
    fast path.
*/

#include "x2c.x"
#include "typed-array.x"
#include <math.h>
#include "autodiff-macros.x"

/** A recording of `AdNode` operations; see the struct below.
    The [Automatic Differentiation guide](../../../docs/src/guide/autodiff.md) explains
    runtime tapes and the compile-time alternatives.
*/
typedef struct AdTape *AdTape;

/** One recorded value: its primal, its accumulated adjoint, and the closure
    that pushes that adjoint to the operands it came from.
*/
typedef struct AdNode {
  double value, adjoint;
  Func back;
  AdTape tape;
} *AdNode;

$array.of(AdNodes, AdNode);

/** Records nodes in creation order so `AdTape.backward` can replay them in
    reverse. A computation uses one tape; binary arithmetic operands and the
    backward result must belong to it. The tape and its nodes belong to the active
    `Scope`; callers must not change a recorded node's tape.
*/
struct AdTape {
  AdNodes nodes;
};

/** Boxes a node for `Var` participation. */
meta native Var AdNode.var(AdNode node) => Var.new($var.tag(AdNode), node);
$region.effect(AdNode.var, %(wrap));

/** Unboxes a node from a `Var` produced by `AdNode.var`. */
meta native AdNode Var.adnode(Var value) => (AdNode) value.pointer();
$region.effect(Var.adnode, %(wrap));

/** Creates an empty tape in the active `Scope`. */
AdTape AdTape.new(void) {
  AdTape tape = xmalloc(sizeof(struct AdTape));
  tape.nodes = AdNodes.new();
  return tape;
}
$region.effect(AdTape.new, %(alloc));

static AdNode _record(AdTape tape, double value, Func back) {
  AdNode node = xmalloc(sizeof(struct AdNode));
  *node = (struct AdNode) {
    .value = value, .adjoint = 0.0, .back = back, .tape = tape};
  tape.nodes.push(node);
  return node;
}

/** Records an input or constant. Read `adjoint` after `AdTape.backward`. */
AdNode AdTape.input(AdTape tape, double value) =>
  _record(tape, value, NULL);
$region.effect(AdTape.input, %(summary 1 ((0 result))));

static void _require_tape(AdTape tape, AdNode node) {
  if (node.tape != tape)
    raise %(bad-arg (library "autodiff")
            (reason "nodes must belong to one tape"));
}

/** Seeds `result` with adjoint 1 and propagates active adjoints to its
    operands. Zero adjoints do not invoke reverse callbacks. Earlier adjoints
    on the tape are cleared first, so repeated calls do not accumulate.
*/
void AdTape.backward(AdTape tape, AdNode result) {
  _require_tape(tape, result);
  for (int i = 0; i < tape.nodes.len(); i++) {
    AdNode node = tape.nodes[i];
    node.adjoint = 0.0;
  }
  result.adjoint = 1.0;
  for (int i = tape.nodes.len() - 1; i >= 0; i--) {
    AdNode node = tape.nodes[i];
    if (node.adjoint != 0.0 && node.back) (node.back)();
  }
}

/** Sum. */
AdNode AdNode.add(AdNode a, AdNode b) {
  _require_tape(a.tape, b);
  AdNode node = _record(a.tape, a.value + b.value, NULL);
  node.back = %!() => {
    a.adjoint += node.adjoint;
    b.adjoint += node.adjoint;
  };
  return node;
}
$region.effect(AdNode.add, %(summary 1 ((0 result) (1 result))));

/** Difference. */
AdNode AdNode.sub(AdNode a, AdNode b) {
  _require_tape(a.tape, b);
  AdNode node = _record(a.tape, a.value - b.value, NULL);
  node.back = %!() => {
    a.adjoint += node.adjoint;
    b.adjoint -= node.adjoint;
  };
  return node;
}
$region.effect(AdNode.sub, %(summary 1 ((0 result) (1 result))));

/** Product. */
AdNode AdNode.mul(AdNode a, AdNode b) {
  _require_tape(a.tape, b);
  AdNode node = _record(a.tape, a.value * b.value, NULL);
  node.back = %!() => {
    a.adjoint += node.adjoint * b.value;
    b.adjoint += node.adjoint * a.value;
  };
  return node;
}
$region.effect(AdNode.mul, %(summary 1 ((0 result) (1 result))));

/** Quotient. */
AdNode AdNode.div(AdNode a, AdNode b) {
  _require_tape(a.tape, b);
  AdNode node = _record(a.tape, a.value / b.value, NULL);
  node.back = %!() => {
    a.adjoint += node.adjoint / b.value;
    b.adjoint -= node.adjoint * a.value / (b.value * b.value);
  };
  return node;
}
$region.effect(AdNode.div, %(summary 1 ((0 result) (1 result))));

/** Negation. */
AdNode AdNode.neg(AdNode a) {
  AdNode node = _record(a.tape, -a.value, NULL);
  node.back = %!() => { a.adjoint -= node.adjoint; };
  return node;
}
$region.effect(AdNode.neg, %(summary 1 ((0 result))));

/** Orders nodes by primal value, so `<` and `>` compare values. */
int AdNode.compare(AdNode a, AdNode b) =>
  a.value < b.value ? -1 : a.value > b.value;

static AdNode _unary(AdNode a, double value, double slope) {
  AdNode node = _record(a.tape, value, NULL);
  node.back = %!() => { a.adjoint += node.adjoint * slope; };
  return node;
}

/** Sine. */
AdNode AdNode.sin(AdNode a) => _unary(a, sin(a.value), cos(a.value));
$region.effect(AdNode.sin, %(summary 1 ((0 result))));

/** Cosine. */
AdNode AdNode.cos(AdNode a) => _unary(a, cos(a.value), -sin(a.value));
$region.effect(AdNode.cos, %(summary 1 ((0 result))));

/** Exponential. */
AdNode AdNode.exp(AdNode a) {
  double value = exp(a.value);
  return _unary(a, value, value);
}
$region.effect(AdNode.exp, %(summary 1 ((0 result))));

/** Natural logarithm. */
AdNode AdNode.log(AdNode a) => _unary(a, log(a.value), 1.0 / a.value);
$region.effect(AdNode.log, %(summary 1 ((0 result))));

/** Square root. */
AdNode AdNode.sqrt(AdNode a) {
  double value = sqrt(a.value);
  return _unary(a, value, 0.5 / value);
}
$region.effect(AdNode.sqrt, %(summary 1 ((0 result))));

/** Hyperbolic tangent. */
AdNode AdNode.tanh(AdNode a) {
  double value = tanh(a.value);
  return _unary(a, value, 1.0 - value * value);
}
$region.effect(AdNode.tanh, %(summary 1 ((0 result))));

protocol Var(AdNode);
