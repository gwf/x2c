---
slug: torch
navTitle: Recognize digits
order: 2
slide: torch
title: Recognize handwritten digits.
description: Train a digit classifier with Torch, then test it on unseen handwriting.
source: packages/torch/examples/mnist.x
codeLabel: Model and training loop from mnist.x
extraPanels:
  - torch-evaluation
runIntro: This example uses the Torch package and the MNIST dataset. It runs on Apple Silicon with CPU or MPS tensors, or Linux x86_64 with CPU tensors, and links dynamically to libtorch.
run: |
  ./configure --packages torch
  make -C packages/torch builds/mnist
  mkdir -p data/mnist
  for name in train-images-idx3-ubyte train-labels-idx1-ubyte \
              t10k-images-idx3-ubyte t10k-labels-idx1-ubyte; do
    curl -fL "https://ossci-datasets.s3.amazonaws.com/mnist/$name.gz" | gunzip > "data/mnist/$name"
  done
  ./packages/torch/builds/mnist data/mnist
guide: docs/guide/torch.html
---

## A complete training program.

In the complete program, `Torch.mnist` loads the training and test sets. You can follow the code from the first batch of training images through the final accuracy check. The source also includes the progress reports omitted above.

MNIST contains 60,000 training images and 10,000 test images, each 28 by 28
pixels. This program makes one pass through 937 complete batches of 64,
leaving the final 32 training images out. Training shuffles the image order
and reduces the learning rate from 0.001 toward 0.0001 with a cosine schedule.

## The package behind the program.

The <a href="https://github.com/gwf/x2c/blob/main/packages/torch/README.md" data-example-action="guide">Torch package</a>
provides tensors, automatic differentiation, layers, optimizers,
checkpoints, and TorchScript inference over PyTorch's C++ library.
Tensor operations run in libtorch. The model definition, batching, training
loop, and evaluation here are x2c.

## How it compares with PyTorch.

We timed x2c and PyTorch on an Apple M4 Max CPU. Both used libtorch 2.10.0. The MNIST training times were similar. Training and prediction took less time in x2c for the small model. Chains of tensor operations took about the same time when we released the tensors we replaced on each iteration, either explicitly or by closing a scope.

The [performance comparison](../../docs/guide/torch.html#performance) includes repeated timings, correctness checks, memory limits, and instructions for reproducing the tests. These measurements cover specific CPU workloads on one desktop. They tell us little about other workloads or GPU performance.

## Run with the native backend.

The package pins libtorch 2.10.0 for macOS arm64 and Linux x86_64. On Apple
Silicon, set `TORCH_DEVICE=mps` to train on the GPU with float32 tensors.
CUDA is not supported. The shared libraries are required at runtime. The
preparation step downloads the pinned library; the recipe below separately
downloads the four MNIST files.

Try adding another convolution, increasing the number of channels, or training for another pass. Use the separate test set to see whether the model gets better at recognizing handwriting it hasn't seen.
