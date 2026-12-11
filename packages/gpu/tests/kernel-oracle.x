#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "kernel-oracle-shader.h"

import "gpu" with Gpu, GpuBuffer, Compute, Shader, Frame;

enum { COUNT = 128 };

typedef struct Params {
  float scale, bias, limit;
  uint32_t count;
} Params;

static Gpu device;
static GpuBuffer values;
static Compute kernel;
static float input[COUNT];
static Params params = { 1.3f, -0.125f, 0.25f, COUNT };
static int started, completed, planted;

static float oracle(float value, Params p) {
  if (value < p.limit) return value * p.scale + p.bias;
  return value - p.bias;
}

static void checked(const void *data, size_t bytes) {
  if (!data || bytes != sizeof input) {
    puts("ORACLE FAIL: readback");
    completed = 1;
    return;
  }
  const float *actual = data;
  int mismatches = 0;
  float largest_error = 0;
  for (int i = 0; i < COUNT; i++) {
    float expected = oracle(input[i], params);
    if (planted && i == 7) expected += 0.01f;
    float error = fabsf(actual[i] - expected);
    if (error > largest_error) largest_error = error;
    if (!(error <= 0.0000005f)) mismatches++;
  }
  printf("ORACLE %s: %d values, %d mismatches, max error %.9g, tolerance 5e-7\n",
         mismatches ? "FAIL" : "PASS", COUNT, mismatches, largest_error);
  fflush(stdout);
  completed = 1;
}

static void setup(Gpu gpu) {
  device = gpu;
  Shader shader = gpu.shader(kernel_oracle_shader);
  kernel = gpu.compute(shader, "oracle");
  values = gpu.buffer(sizeof input);
  for (int i = 0; i < COUNT; i++) input[i] = ((i * 37) % 97 - 48) / 31.0f;
  gpu.write(values, 0, input, sizeof input);
}

static void frame(Gpu gpu, Frame frame) {
  if (completed) {
    gpu.close();
    return;
  }
  if (started) return;
  started = 1;
  gpu.uniforms(&params, sizeof params);
  gpu.dispatch(kernel, values, (COUNT + 63) / 64);
  gpu.read(values, checked);
}

int main(int argc, char **argv) {
  planted = argc == 2 && strcmp(argv[1], "--plant") == 0;
  return Gpu.run("GPU kernel oracle", setup, frame);
}
