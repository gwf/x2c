---
slug: torch
section: packages
run: |
  (cd packages/torch &&
    make builds/mlp && ./builds/mlp)
tab: torch
title: Weight for it.
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/torch/examples/mlp.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/torch/README.md
  - label: Performance comparison
    href: docs/guide/torch.html#performance
---

<!-- ignore: adapted excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
import "torch" with Torch, Tensor, Module, Optimizer;

static Module _mlp(void) {
  Module model = Module.composed();
  model.register("l1", Module.linear(4, 8));
  model.register("l2", Module.linear(8, 1));
  return model;
}

// _affine(layer, x) is x.matmul(weight.t()) + bias.
static Tensor _forward(Module model, Tensor x) =>
  _affine(model.child("l2"), _affine(model.child("l1"), x).tanh());

Module model = _mlp();
Optimizer adam = Optimizer.adam(model, 0.05);
for (int step = 0; step < 200; step++) {
  auto {
    Tensor pick = Torch.randperm(64).narrow(0, 0, 16);
    adam.zero_grad();
    Tensor guess = _forward(model, x.index_select(0, pick));
    Tensor error = Tensor.mse_loss(guess, y.index_select(0, pick));
    error.backward();
    adam.step();
  }
}

model.save("builds/mlp.pt");
// torch.load reads it in Python.
```

Register two linear layers, write the forward pass in x2c, and train
with Adam. Each step releases its temporary tensors. Save the named
weights and biases for Python to read with `torch.load`.

The complete example supplies training data and checks that reloading
preserves the result. Look for matching losses. The final digits can vary.

```text
trained  loss 0.024876
reloaded loss 0.024876
```

The checkout build needs a C++17 compiler and downloads the pinned libtorch libraries. Use the CPU or MPS on macOS arm64, or the CPU on Linux x86_64.
