---
slug: torch
section: packages
title: Teach it what a digit looks like.
image: examples/torch-predictions.svg
imageAlt: Handwritten MNIST test digits with the x2c model's predictions and their actual labels.
imageWidth: 880
imageHeight: 420
---

<!-- ignore: model and training excerpts; dataset loading is in the full example. -->
```x2c,ignore
import "torch" with Torch, Tensor, Module, Optimizer, Scheduler;

static Module _model(void) {
  Module model = Module.sequential();
  model.push(Module.conv2d(1, 8, 3));
  model.push(Module.relu());
  model.push(Module.max_pool2d(2));
  model.push(Module.flatten());
  model.push(Module.linear(8 * 13 * 13, 10));
  return model;
}

Torch.manual_seed(0);
Module model = _model();
Optimizer adam = Optimizer.adam(model, 0.001);
Scheduler anneal = Scheduler.cosine(adam, batches * epochs, 0.0001);

// ... for each epoch:
Tensor order = Torch.randperm(rows).to_device(device, XT_INT64, 0, 0);
for (long batch = 0; batch < batches; batch++) auto {
  Tensor pick = order.narrow(0, batch * BATCH, BATCH);
  adam.zero_grad();
  Tensor loss = Tensor.cross_entropy(
    model.forward(images.index_select(0, pick)),
    targets.index_select(0, pick));
  loss.backward();
  adam.step();
  anneal.step();
}
```

We start with random weights. Eight convolution filters extract features from the image. Pooling shrinks the resulting feature maps, and a linear layer assigns a score to each of the ten digits.

<section class="code-note" data-code-line="19">

### Train on labeled images.

For each batch, we compare the scores with the correct labels. The call to `backward()` computes the gradients that Adam uses to update the weights. The x2c loop selects the images and adjusts the learning rate.

Look at the first twelve predictions. The model mistook a 5 for a 6. After one training pass, the x2c program classified 93.23% of the 10,000 test images correctly. We kept all the test images out of training. Results can vary across machines.


</section>
