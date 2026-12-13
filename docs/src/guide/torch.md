# Training and Inference with torch

For package setup and supported operations, see the
[Torch package README](https://github.com/gwf/x2c/blob/main/packages/torch/README.md).
This chapter belongs to [Advanced Topics](../library/advanced-topics.md).

The `torch` package provides x2c types and methods for PyTorch's C++ library,
libtorch. It wraps tensors, autograd, layers, optimizers, schedules,
checkpoints, TorchScript inference, and the MNIST reader. The entry unit,
`packages/torch/src/torch.x`, calls the C ABI declared in `src/torch-2.10.h`.
`src/torch-shim.cpp` implements that ABI. libtorch has no C API or stable C++
ABI, so the shim is the package's only C++ code and is tied to the pinned
version, 2.10.0.

A program links the pinned libtorch shared libraries dynamically through an
rpath into the prepared prefix, so it depends on that prefix at run time.
`torch.compile` and TorchScript capture work on
Python code and are not available here; x2c runs a TorchScript model but
cannot produce one.

The release bundle supports macOS arm64 and Linux x86_64. On Linux, install
the GNU OpenMP runtime (`libgomp.so.1`) on each machine that builds or runs
the program. On Ubuntu and Debian the package is `libgomp1`. The macOS
bundle includes its OpenMP runtime.

Install the bundle with the released compiler.

```sh
x2c install torch
```

For a checkout build, install `patchelf` on Linux. The preparation step
uses it to select the host's OpenMP runtime. Then run the package tests
and examples.

```sh
make -C packages/torch prepare build test run
```

`prepare` downloads the pinned platform's libtorch archive into the shared
dependency cache; `run-mnist` and `verify-jit` are the commands for the
two examples that need the MNIST files and a Python-scripted model.

## Tensors

Use `Tensor.of` to copy a List of numbers or a nested List of rows into a
tensor with the shape and dtype you specify. To create a tensor without
supplying the values, use `zeros`, `ones`, `full`, `rand`, `randn`, or
`arange`. For a zero-dimensional tensor, use `Tensor.scalar` or
`Tensor.scalar_integer`.

The dtype constants are `XT_UINT8`, `XT_INT8`, `XT_INT16`, `XT_INT32`,
`XT_INT64`, `XT_FLOAT16`, `XT_FLOAT32`, `XT_FLOAT64`, and `XT_BOOL`. Inspect
the tensor with `rank`, `size`, `shape`, `numel`, and `dtype`. The method
`Tensor.str` returns libtorch's printed representation.

For a tensor with one element, `Tensor.item` returns that element as a
`Var`. An integer or bool tensor gives you a `<long>`, and a floating-point
tensor gives you an `<f64>`. Use `t.item().integer()` or `t.item().double()`
to read the value. To read all the elements, call `Tensor.to_values`. It
returns an Array of the same Vars in row-major order.

An integer dtype never passes through a double, so
`Tensor.of(%(9007199254740993), %(1), XT_INT64)` round-trips exactly and
so does doubling it. A shape or index List holds numbers. A bare name
inside `%()` is an `Atom`, stored as a compact `Symbol` when it fits, so
`%(rows 2)` raises `<no-convert>`.

## Operators

`Tensor` adopts a protocol carrying `add`, `sub`, `mul`, `div`, `neg`,
and `matmul`, so `+ - * /` are elementwise, unary `-` negates, and
`left.matmul(right)` multiplies matrices. A `double` beside a `Tensor`
converts to a float64 scalar tensor and an `int` or `long` to an int64
one, which is why `2 * t` stays exact on an integer tensor. A `Tensor`
also boxes into a `Var`, and the operators work on the boxed form.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
Tensor a = Tensor.of(%(1 2 3 4), %(2 2), XT_FLOAT64);
Tensor b = Tensor.of(%(1 0 0 1), %(2 2), XT_FLOAT64);
assert((a * b).equal(Tensor.of(%(1 0 0 4), %(2 2), XT_FLOAT64)));
assert((a.matmul(b)).equal(a));
assert(fabs((2.0 * a).sum().item().double() - 20.0) < 1e-12);
```

## Indexing

The type of `key` determines what `t[key]` selects. An integer selects along
the first dimension. A List of integers selects each dimension in turn, so
`t[%(1 2)]` means `t.select(0, 1).select(0, 2)`. A bool `Tensor` acts as a
mask.

If you change the source tensor, its views change too. The methods `select`,
`narrow`, `slice`, `transpose`, `t`, `squeeze`, and `unsqueeze` always
return views. The source layout determines whether `reshape` and `flatten`
return a view or a copy. The operations `index_select`, `masked_select`,
`cat`, and `stack` always allocate separate storage for the result.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
Tensor m = Tensor.of(%((1 2) (3 4)), %(2 2), XT_FLOAT64);
assert(fabs(m[%(1 0)].item().double() - 3.0) < 1e-12);
Tensor mask = m.gt(Tensor.scalar(2.0, XT_FLOAT64));
assert(mask.dtype() == XT_BOOL);
assert(fabs(m[mask].sum().item().double() - 7.0) < 1e-12);
```

## Lifetimes

Keep the model and optimizer in an enclosing scope. For each training step,
put the forward pass, backward pass, and update together in one `auto { ...
}` block. Leaving the block releases the step's temporary handles.

Each `Tensor`, `Module`, `Optimizer`, `Scheduler`, and `JitModule` record
owns one libtorch handle. A finalizer releases it when the `Scope` that
allocated the record ends. To release a handle early, call `free`. It
returns NULL.

List results such as `parameters`, `named_parameters`, and generated tuples
intern their wrapper references in the current List pool. Scope release does
not reclaim those canonical cells. Long-running loops can bracket each
request with `Pool.open` and `Pool.close`, releasing the
request Scope before its List pool. Keep stable parameter handles outside that
bracket when useful. Surviving values still need their ordinary Scope and
pool ownership; a pool bracket does not extend a Tensor wrapper's lifetime.

In `a * b + c`, the compiler releases the temporary product as soon as the
addition finishes. This works because `Tensor` declares the `discard` member
described in the [protocol chapter](protocols.md). Even a long chain of
operators keeps only its inputs and result alive.

The compiler never discards a value bound to a name. If you reassign a loop
variable on every iteration, the old values accumulate until the scope ends.
For long chains, free the old value before assigning the new one or give
each iteration its own scope.

## Autograd

Call `requires_grad_` on a leaf to accumulate its gradient. Run the backward
pass with `backward`, then read the gradient with `grad`. If no gradient has
been computed, `grad` raises an error. Use `zero_grad` to clear the
gradient. For a hand-written update, `a.add_(b, alpha)` performs
`a += alpha * b` in place.

Both `Torch.no_grad` and `Torch.inference_mode` install a guard in the
active scope. Releasing the scope restores the previous mode, even if an
`Error` transfers control out of the scope and `defer` releases it. Results
computed in `inference_mode` carry no autograd metadata. Check the current
mode with `Torch.grad_enabled`.

Here is the update from `examples/fit-line.x`.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
Tensor x = Tensor.arange(0.0, 8.0, 1.0, XT_FLOAT64).reshape(%(8 1));
Tensor y = 3.0 * x - 1.0;
Tensor w = Tensor.randn(%(1 1), XT_FLOAT64).requires_grad_(1);
for (int step = 0; step < 200; step++) auto {
  Tensor error = Tensor.mse_loss(x.matmul(w), y);
  error.backward();
  Torch.no_grad();
  w.add_(w.grad(), -0.02);
  w.zero_grad();
}
```

## Composing a model

Create a root with `Module.composed()` and register its children by name.
Write the root's forward pass in ordinary x2c. The forward pass itself stays
in x2c, while libtorch stores the module tree. You can still enumerate
parameters, call `zero_grad`, use optimizers, and serialize the model. The
names match Python's `state_dict()`.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
static Module _mlp(void) {
  Module model = Module.composed();
  model.register("l1", Module.linear(4, 8));
  model.register("l2", Module.linear(8, 1));
  return model;
}

static Tensor _forward(Module model, Tensor x) {
  Tensor hidden = model.child("l1").forward(x).tanh();
  return model.child("l2").forward(hidden);
}
```

A child's parameters are tensors, so
`x.matmul(layer.parameters()[0].tensor().t()) + layer.parameters()[1].tensor()`
is that affine step written out, as `examples/mlp.x` writes it.
`Module.forward` runs a native forward where libtorch has one; a composed
root has none and raises. `parameters`, `buffers`, `named_parameters`,
and `named_buffers` are recursive, and a child's names are qualified by
its registered name, so the model above enumerates
`l1.weight l1.bias l2.weight l2.bias`. `train`, `eval`, and `is_training`
carry the mode down the tree, so dropout and the normalizations read it;
`to_dtype` converts parameters and buffers together.

The native layers are `linear`, `conv1d`, `conv2d`, `batch_norm1d`,
`batch_norm2d`, `layer_norm`, `dropout`, `embedding`, `lstm`, `gru`,
`max_pool2d`, `avg_pool2d`, `flatten`, `relu`, `tanh`, `sigmoid`, and
`sequential`. Each takes PyTorch's arguments in PyTorch's order and its
defaults, and produces the names Python's `state_dict()` uses; beside
each one with more options is a `_with` form taking every one of them,
such as `conv2d_with(in, out, kernel, stride, padding, dilation, groups,
bias)`. `packages/torch/README.md` carries the full table.

`Module.sequential()` forwards its children in the order `Module.push`
appended them, naming each by its position, so `model.forward(images)` is
one call. The recurrent layers produce a state as well as a sequence and
run through `Module.forward_state`: `(output hidden)` for a GRU and
`(output hidden cell)` for an LSTM. `Tensor.mse_loss`, `.cross_entropy`
(int64 class targets), `.nll_loss`, and `.bce_with_logits` are the losses
`torch.x` spells; `.l1_loss` and `.huber_loss` come from the generated
tier with the schema's own reduction argument, where 1 is the mean.

## Training

`Optimizer.sgd`, `.sgd_momentum`, `.adam`, `.adamw`, `.rmsprop`, and
`.adagrad` build over a module's parameters, and `Optimizer.over` takes a
List of loose tensors with one of `XT_SGD .. XT_ADAGRAD`. `lr` and
`set_lr` read and write every parameter group. libtorch's `DataLoader` is
a template over a compile-time dataset and cannot cross a C ABI, so
mini-batching is x2c: a permutation and an `index_select`.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
Optimizer adam = Optimizer.adam(model, 0.05);
for (int step = 0; step < 200; step++) auto {
  Tensor pick = Torch.randperm(64).narrow(0, 0, 16);
  adam.zero_grad();
  Tensor error = Tensor.mse_loss(_forward(model, x.index_select(0, pick)),
                                 y.index_select(0, pick));
  error.backward();
  adam.step();
}
```

The package exposes two native libtorch schedules. Advance `Scheduler.step_lr`
with `step` and `Scheduler.reduce_on_plateau` with `step_metric`. The three
x2c schedules below use `Optimizer.lr` and `set_lr`. Each sets the rate for
the number of completed `step` calls, starting at zero when constructed:

- `Scheduler.cosine(o, t_max, eta_min)` anneals along a half cosine:
  after `t` steps the rate is
  `eta_min + (lr - eta_min) * (1 + cos(pi * t / t_max)) / 2`, and it
  stays at `eta_min` past `t_max`.
- `Scheduler.linear_warmup(o, steps, base_lr)` raises the rate from
  `base_lr / steps` to `base_lr`: `base_lr * min(1, (t + 1) / steps)`.
- `Scheduler.multistep(o, milestones, gamma)` multiplies the rate by
  `gamma` once for each milestone step count reached, as PyTorch's
  `MultiStepLR` does.

`Scheduler.steps` reports how many steps an x2c schedule has taken, and
`step_metric` on one raises: it advances without a metric.

## Checkpoints and Python

`Module.save` writes a pickled dict of name to tensor and `Module.load`
reads one, requiring every parameter and buffer name to be present.
`Checkpoint.save` and `Checkpoint.load` are the same format over a Map.
Python code must follow two rules:

- Python must save a plain dict:
  `torch.save(dict(model.state_dict()), path)`. The `OrderedDict` that
  `state_dict()` returns does not unpickle in C++.
- Python must read with `weights_only=False`, or allow the tag the C++
  pickler writes:
  `torch.serialization.add_safe_globals([torch.jit._pickle.restore_type_tag])`.

`Module.save_archive` and `load_archive` use libtorch's own archive
instead; Python reads that only through `torch.jit.load`. Optimizer state
saves and loads through the C++ archive for resuming in x2c or C++.
Adam additionally supports explicit Python state-dict exchange through
`Optimizer.save_python` and `load_python`, described below.

## TorchScript inference

Use `JitModule.load` to read a model you scripted or traced in Python. If
the file is not a TorchScript model, the call raises `<bad-state>`. Set the
mode with `train` or `eval`.

Pass a List of tensors to `forward`. The result is also a List. For a single
tensor it contains one entry. For a tuple of tensors it contains one entry
per element. Here is an example from `examples/jit-infer.x`.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
JitModule model = JitModule.load(path);
model.eval();
Torch.inference_mode();
List results = model.forward($(x));
Tensor logits = results[0].tensor();
```

`make -C packages/torch verify-jit` scripts a 2-layer MLP in the pinned
Python torch, runs the example over a fixed batch, and compares every
number with Python's: `verify-jit: agreed on 8 values`.

## MNIST

`Torch.mnist(root, train)` reads the four IDX files under `root` through
libtorch's own reader and returns `(images targets)`: an N x 1 x 28 x 28
float32 tensor scaled to [0, 1] and N int64 classes. The reader checks
the published row counts, 60,000 and 10,000. `examples/mnist.x` trains a
sequential convolutional model for one epoch with Adam and a cosine
anneal, then reports accuracy on the test set. It takes the data
directory as an argument or from `TORCH_MNIST`, and prints where to
obtain the files when they are absent:

```sh
make -C packages/torch run-mnist TORCH_MNIST=/path/to/mnist
```

```text
mnist /path/to/mnist  train 60000  test 10000
device cpu
epoch 1 of 1
batch    0  loss 2.335118  lr 0.001000
batch  900  loss 0.337217  lr 0.000103
test accuracy 0.9323; checkpoint reload 0.9323
```

On an Apple M4 Max with PyTorch 2.10.0, the CPU example took 3.93 seconds
including startup, one epoch on the published files and the checkpoint
check. The package tests build a 10,000-row synthetic IDX set, so
`make -C packages/torch test` exercises the reader without the download.

## The generated operator tier

Using the pinned schema in `schema/`, `tools/gen-ops.py` generates
`src/torch-ops.x` alongside `src/torch.x`. The generated file defines
`Tensor` methods for 1182 of the 1193 selected operators. If a name already
exists in `torch.x`, that method keeps its name and the generated overload
takes a suffix. For example, `sum.dim_IntList` becomes `Tensor.sum_dim`.

The methods keep the argument structure from the schema. An `int` becomes a
`long`, a `float` becomes a `double`, and a `Scalar` becomes a `Var` that
distinguishes integers from floating-point values. An absent optional
argument is `Var.null()` or a NULL `Tensor`. For `int[]` pass a `List`, and
for `Tensor[]` pass a `List` of tensors. Tuple results come back as a
`List`.

`packages/torch/schema/README.md` records the pinned schema file and its
checksum, then a table of counts measured by `make gen-ops`: 2666 entries
parsed, 1193 selected, and each rejection reason with its count. Below
the table it names what this tier leaves out, including every `out=`
form, named tensors, `Dimname` overloads, the `_foreach_*` family, custom
autograd functions, and everything the private `_`-prefixed operators
reach.

## Errors

A failure inside libtorch raises `<bad-state>` with `(library "torch")`,
the operation name, and the first line of libtorch's text under
`(message ...)`. The raw API function `xt_last_error_full` returns the full
text. The shim catches C++ exceptions at every entry point in `torch-2.10.h`
before they cross the ABI. This arm in `examples/mlp.x` prints `caught matmul:
mat1 and mat2 shapes cannot be multiplied (3x5 and 4x8)`.

<!-- ignore: an import needs the built torch package archive. -->
```x2c,ignore
try { (void) _forward(model, Tensor.randn(%(3 5), XT_FLOAT32)); }
catch %(bad-state (library "torch") *detail): {
  String operation = detail.assoc(<operation>).string();
  String message = detail.assoc(<message>).string();
  printf("%s", %"caught $operation: $message\n");
}
```

## Devices, optimizer exchange, custom gradients, and Lisp

The macOS arm64 profile supports CPU and MPS. The Linux x86_64 profile
uses the pinned CPU archive and the system C++ runtime. GPU support on Linux
and CUDA are outside these profiles. Device names are ordinary strings;
`Tensor.to_device(device, dtype, non_blocking, copy)` is part of the
generated operator tier. `Module.to_device(device)` moves parameters and
buffers; call it before constructing an optimizer. Tensor constructors create
CPU tensors. MPS tensors use float32 or a supported integer dtype;
MPS cannot represent float64. `to_values` explicitly copies to CPU before
reading values. `Torch.mps_available()` reports availability, and
`Torch.mps_synchronize()` waits for queued kernels when measuring execution.

```sh
TORCH_MNIST=/path/to/mnist TORCH_EPOCHS=2 TORCH_DEVICE=mps \
  make -C packages/torch run-mnist
```

The MNIST example defaults to one epoch. It writes a model checkpoint and
compares held-out accuracy after reload. On the development MPS device,
two epochs reached 95.23% and the reloaded model reached the same accuracy.
Generated operators still depend on MPS kernel coverage. With fallback disabled,
`make -C packages/torch verify-mps` records that `Tensor.linalg_eig` raises the
native error because `aten::linalg_eig` is unavailable on MPS in 2.10.0.
Other generated operators can also lack MPS kernels.

`Optimizer.save_python(path)` and `load_python(path)` exchange Adam's
`state_dict()` layout, including parameter groups, moments, exact step counts,
and AMSGrad state. Parameter IDs match the destination's parameters by order;
use the same parameter order when constructing both optimizers. Import parses
all groups and states before replacing the optimizer. Numeric options import
by value, including integers and scalar tensors. Unsupported semantic options
such as `maximize`, `capturable`, `differentiable`, and decoupled
weight decay are rejected. Backend execution flags become the ordinary scalar
implementation. `save` and `load` use the C++ archive format. Other
optimizer algorithms use that archive format.

Python reads the file with `torch.load(path, weights_only=False)` and passes
its dictionary to `optimizer.load_state_dict`. Python model checkpoints must
use `dict(model.state_dict())`, as described in the checkpoint section.
`make -C packages/torch verify-interchange` checks every parameter, moment
and option through both
resume directions, multiple groups and an uninitialized optimizer. Its
`LibtorchAdam` reference uses libtorch's operation order. Stock Python Adam
remains a separately measured comparison; the package does not promise
bit-identical long training against its different floating-point order.

`Tensor.custom(forward, backward, inputs)` creates one differentiable output.
The forward Func receives an `AutogradContext` and a List of inputs; backward
receives that context and the output gradient, and returns one Tensor or Null
per input. `save_for_backward`, `saved_tensors`, and `needs_input_grad` expose
native autograd's saved values and input-gradient requirements. Saved native
tensors outlive callback wrappers. Funcs and their captured referents remain
borrowed and must outlive the graph on its creating thread.

Use `output.backward_callbacks()` for custom graphs. It temporarily disables
autograd's worker scheduling, executes CPU or MPS callbacks on the invoking
thread and restores the prior scheduling state. It does not change native
kernel thread counts. Callback Errors are caught before returning to C++ and
re-raised after the native call returns. Custom functions have one
output and first-order gradients; in-place input changes, nested custom
callbacks, reentrant backward and higher-order differentiation are unsupported.
Callback contexts cannot escape. Custom graphs are not serializable.
Custom forward also runs under `Torch.inference_mode`. Inputs must still not
be mutated; inference tensors have no version counters to diagnose mutation.

`packages/torch/examples/custom-activation.x` trains a network through an
x2c swish derivative:

```sh
make -C packages/torch run-custom
TORCH_DEVICE=mps make -C packages/torch run-custom
make -C packages/torch verify-custom
```

`TorchLisp.install(lisp)` installs tensor construction, arithmetic, readers,
linear models, optimizers, training, model checkpoints and `torch-free`.
`torch-values` returns an ordinary Lisp List; `torch-item` preserves integer
values. Native values created during evaluation belong to the Lisp
session. Values that the caller injects keep the caller's ownership.
`packages/torch/examples/inline-lisp.x` builds and trains a persistent model
through these
ordinary operations, with no native training-loop binding.

```sh
make -C packages/torch run-lisp
make -C packages/torch verify-lifetimes
```

Release the prediction and loss tensors after each training step. Calling
`torch-free` releases the native resources immediately and invalidates every
alias of that object. The wrappers stay in the session Scope until
`Lisp.destroy`. The Lisp bindings omit bare no-grad and inference guards
because those guards would remain active until the session ended.

The optional lifetime check uses the handle hooks to instrument a separate
set of objects. Over 128 Lisp steps the native handle count held at four,
while Scope allocations grew from 355 to 2159. Destroying the session
returned the handle count to its initial value. In a separate check of 64
custom graphs, the count returned to its initial value after each graph.

## Performance

x2c and PyTorch use the same libtorch backend. In the measured CPU workloads,
x2c took less time for small-model training and prediction; convolutional
training and tensor chains took roughly the same time. The chain results use
explicit releases or a scope per iteration, as described under
[Lifetimes](#lifetimes).

The table gives median seconds from five fresh-process pairs on an Apple M4
Max, using PyTorch 2.10 and the same native libraries. The one- and four-thread
columns set the native intra-op workers; inter-op threads stay at one. Each
row measures a different amount of work, so compare languages within a row.

| Workload | x2c, 1 thread | Python, 1 | x2c, 4 threads | Python, 4 |
| --- | --- | --- | --- | --- |
| Tabular training, native model | 10.62 | 14.24 | 12.54 | 17.09 |
| Tabular training, explicit operations* | 11.38 | 14.73 | 13.40 | 17.57 |
| Prediction, batch 1 | 6.77 | 12.81 | 6.73 | 12.82 |
| Prediction, batch 32 | 8.55 | 12.26 | 8.76 | 12.68 |
| Prediction, batch 256 | 11.71 | 13.07 | 15.86 | 17.89 |
| MNIST convolutional training | 11.87 | 11.85 | 8.11 | 8.65 |
| Sequence training, window 32 | 11.40 | 14.27 | 10.90 | 13.65 |
| Tensor chain, explicit release | 2.53 | 2.70 | 6.48 | 6.34 |
| Tensor chain, scope per iteration | 2.53 | 2.63 | 5.96 | 6.67 |

With one thread, x2c took about 47% less time for batch-one prediction.
At batch 256 the difference fell to about 10%. The MNIST timings varied
widely across runs. Increasing the thread count reduced median MNIST
training time and increased median time for both tensor chains.

We ran these tests on 12 December 2026. MNIST used 50 warmup batches.
We measured the two chain lifetimes separately. The
[benchmark harness](https://github.com/gwf/x2c/blob/main/packages/torch/benchmarks/README.md)
describes the workloads, their counts, and how to reproduce them.

\*Explicit tabular training failed the stock PyTorch numerical check.
Validation loss was 0.032155268 in x2c and 0.032100752 in Python.
The relative difference of 0.170% exceeded the 0.1% tolerance. The other
training configurations passed. All three applications passed a separate
correctness check using libtorch's Adam operation order on both sides.
The tensor chain results agreed to 12 significant digits.

The startup and checkpoint tests used three samples per configuration.
The ranges below cover the median times across applications in milliseconds.

| Operation | x2c | Python |
| --- | --- | --- |
| Fresh-process startup | 95-103 | 526-555 |
| Save checkpoint | 0.59-2.20 | 1.00-3.20 |
| Reload checkpoint | 5.30-7.25 | 0.66-1.26 |

Startup includes imports and native initialization. Each application uses
its own checkpoint format.

Peak process memory during 400,000 training steps was 147 MB for x2c
and 248 MB for Python. The sequence-window sweep peaked at 99 MB and
228 MB respectively. With a List pool per request, the x2c process grew
from 60.3 MB to 147.0 MB over 400,000 requests. Python grew from 155.2 MB
to 180.5 MB. Peak growth above the initial footprint was 3.43 times as
large for x2c. Native handle counts and canonical pool storage stayed
bounded. The cause of the extra growth remains unresolved.

All measurements used one active desktop CPU system. They do not cover GPU
performance, `torch.compile`, or workloads beyond these comparisons.

## Limits

- macOS arm64 CPU/MPS and Linux x86_64 CPU; no CUDA profile.
- No distributed training.
- Python optimizer interchange covers Adam; other optimizers retain the
  C++ archive format. Module state works in both directions.
- The generated tier binds 1182 of the 1193 selected operators;
  `packages/torch/schema/README.md` lists the families it leaves out.
- Custom autograd supports only one output and first-order gradients.
- `torch.compile` and TorchScript capture of x2c code are not possible:
  they capture Python. x2c runs a TorchScript model but cannot produce
  one. Results agree with Python within float32 tolerance.
