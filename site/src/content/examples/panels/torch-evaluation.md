---
slug: torch-evaluation
section: packages
title: Check it on unseen handwriting.
codeLabel: Evaluation function / excerpt
---

<!-- ignore: evaluation excerpt; package imports are in the full example. -->
```x2c,ignore
static double _accuracy(Module model, Tensor images, Tensor targets) {
  auto {
    Torch.no_grad();
    model.eval();
    long total = images.size(0), correct = 0;
    for (long start = 0; start < total; start += 1000) auto {
      long span = total - start < 1000 ? total - start : 1000;
      Tensor batch = images.narrow(0, start, span);
      Tensor predicted = model.forward(batch).argmax(1, 0);
      correct += predicted.eq(targets.narrow(0, start, span)).sum()
        .item().integer();
    }
    model.train();
    return (double) correct / (double) total;
  }
}
```

For each of the 10,000 test images, `argmax` picks the digit with the highest score. We compare each prediction with the correct label using `eq`, count the matches with `sum`, and divide by 10,000 to get the accuracy.

We evaluate 1,000 images at a time. Each pass through the loop releases the temporary tensors for that batch. The weights stay fixed throughout the test.

`Torch.no_grad()` turns off gradient recording until the function returns. The calls to `eval()` and `train()` select the module's evaluation and training modes. The distinction matters for layers such as dropout, which behave differently in the two modes.
