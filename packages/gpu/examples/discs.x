#include <stdbool.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "discs-shader.h"

import "gpu" with Gpu, GpuBuffer, Compute, Pipeline, Shader, Frame, View2D;

enum { DISC_COUNT = 300000, CAPACITY = 1000000, GROUP_SIZE = 64 };

typedef struct Params {
  float width_px, height_px, dt;
  uint32_t first_frame, count;
  float radius_px;
  uint32_t colors, padding;
} Params;

typedef struct Particle {
  float x, y, vx, vy;
} Particle;

static GpuBuffer particles, styles;
static Compute advance, style;
static Pipeline discs;
static Gpu device;
static int step, styled_count, styled_colors, styled_diameter;
static int count = DISC_COUNT, diameter = 4, colors = 6, speed = 100;
static bool verify, verify_resize, waiting, benchmark;
static float intervals[1200];
static int interval_count;
static float elapsed;
static float last_width, last_height;
static Frame first_frame;
static Particle *initial;
static bool verification_failed;
static int stats_frames;
static float stats_seconds;

static float wrapped(float position) => position - floorf(position);

static void finish_verification(bool success) {
  verification_failed = !success;
  free(initial);
  initial = NULL;
  device.close();
}

static void verify_positions(const void *data, size_t bytes) {
  if (!data || bytes != CAPACITY * sizeof(Particle)) {
    fprintf(stderr, "Particle readback failed\n");
    finish_verification(false);
    return;
  }
  if (step == 1) {
    memcpy(initial, data, DISC_COUNT * sizeof(Particle));
    waiting = false;
    if (verify_resize) {
      puts("Ready to verify resize");
      fflush(stdout);
    }
    return;
  }
  const Particle *after = data;
  int moved = 0;
  for (int i = 0; i < DISC_COUNT; i++) {
    Particle a = initial[i], b = after[i];
    float x = wrapped(a.x + a.vx * (1.0f / 60)), y = wrapped(a.y + a.vy * (1.0f / 60));
    if (!(fabsf(b.x - x) <= 0.0000002f && fabsf(b.y - y) <= 0.0000002f &&
          a.vx == b.vx && a.vy == b.vy)) {
      fprintf(stderr, "Unexpected position at particle %d\n", i);
      finish_verification(false);
      return;
    }
    moved += a.x != b.x || a.y != b.y;
  }
  if (moved != DISC_COUNT)
    fprintf(stderr, "Only %d particles advanced\n", moved);
  else {
    printf("Verified %d particle positions%s\n", moved,
           verify_resize ? " across resize" : "");
    fflush(stdout);
  }
  finish_verification(moved == DISC_COUNT);
}

static void setup(Gpu gpu) {
  device = gpu;
  Shader shader = gpu.shader((const char *)discs_shader);
  particles = gpu.buffer(CAPACITY * sizeof(Particle));
  styles = gpu.buffer(CAPACITY * 4 * sizeof(float));
  advance = gpu.compute(shader, "advance");
  style = gpu.compute(shader, "style");
  discs = gpu.shapes(GPU_DISC, GPU_ADDITIVE);
  if (!verify) {
    gpu.slider("Discs", &count, 10000, CAPACITY, 5000);
    gpu.slider("Diameter", &diameter, 1, 12, 1);
    gpu.slider("Colors", &colors, 1, 6, 1);
    gpu.slider("Speed %", &speed, 0, 400, 5);
  }
}

static int compare_interval(const void *first, const void *second) {
  float a = *(const float *)first, b = *(const float *)second;
  return (a > b) - (a < b);
}

static void measure(Frame f) {
  if (f.width_px != last_width || f.height_px != last_height) {
    last_width = f.width_px;
    last_height = f.height_px;
    elapsed = 0;
    interval_count = 0;
    printf("Framebuffer %.0f x %.0f\n", last_width, last_height);
    fflush(stdout);
  }
  elapsed += f.dt;
  if (elapsed < 1 || elapsed - f.dt >= 6 || interval_count == 1200) return;
  intervals[interval_count++] = 1000 * f.dt;
  if (elapsed < 6 && interval_count < 1200) return;
  qsort(intervals, interval_count, sizeof(float), compare_interval);
  printf("Frame intervals after 1 s warmup, %d samples: median %.2f ms, p95 %.2f ms\n",
         interval_count, intervals[interval_count / 2], intervals[(interval_count - 1) * 95 / 100]);
  fflush(stdout);
}

static void update_stats(Gpu gpu, Frame f) {
  if (f.dt <= 0) return;
  stats_frames++;
  stats_seconds += f.dt;
  if (stats_seconds < 0.5f) return;

  float seconds_per_frame = stats_seconds / stats_frames;
  char count_text[16];
  if (count >= 1000000)
    snprintf(count_text, sizeof count_text, "%d,%03d,%03d",
             count / 1000000, count / 1000 % 1000, count % 1000);
  else
    snprintf(count_text, sizeof count_text, "%d,%03d", count / 1000, count % 1000);
  char text[96];
  snprintf(text, sizeof text, "%s particles  |  %.0f FPS  |  %.1f ms  |  %.0f x %.0f px",
           count_text, 1 / seconds_per_frame,
           1000 * seconds_per_frame, f.width_px, f.height_px);
  gpu.overlay(text);
  stats_frames = 0;
  stats_seconds = 0;
}

static void draw_particles(Gpu gpu, Frame f) {
  gpu.draw_shapes(discs, particles, styles, count,
                  (View2D){ .y = f.height_px, .sx = f.width_px, .sy = -f.height_px, .opacity = 0.24f });
}

static void frame(Gpu gpu, Frame f) {
  update_stats(gpu, f);
  if (benchmark) measure(f);
  bool resized = f.width_px != first_frame.width_px || f.height_px != first_frame.height_px;
  if (waiting || (verify_resize && step == 1 && !resized)) {
    draw_particles(gpu, f);
    return;
  }
  if (step == 0) first_frame = f;
  Params params = {
    .width_px = f.width_px, .height_px = f.height_px,
    .dt = verify ? 1.0f / 60 : f.dt * (speed / 100.0f),
    .first_frame = step == 0, .count = count, .radius_px = 0.5f * diameter, .colors = colors
  };
  gpu.uniforms(&params, sizeof params);
  unsigned active = step == 0 ? CAPACITY : count;
  if (step == 0 || params.dt > 0)
    gpu.dispatch(advance, particles, (active + GROUP_SIZE - 1) / GROUP_SIZE);
  if (count > styled_count || colors != styled_colors || diameter != styled_diameter) {
    gpu.dispatch(style, styles, (count + GROUP_SIZE - 1) / GROUP_SIZE);
    styled_count = count;
    styled_colors = colors;
    styled_diameter = diameter;
  }
  draw_particles(gpu, f);
  if (!step || verify) step++;
  if (verify) {
    waiting = true;
    gpu.read(particles, verify_positions);
  }
}

int main(int argc, char **argv) {
  verify_resize = argc == 2 && strcmp(argv[1], "--verify-resize") == 0;
  verify = verify_resize || (argc == 2 && strcmp(argv[1], "--verify") == 0);
  if (verify) {
    initial = malloc(DISC_COUNT * sizeof(Particle));
    if (!initial) return 1;
  }
  benchmark = argc == 2 && strcmp(argv[1], "--bench") == 0;
  int result = Gpu.run("300,000 discs", setup, frame);
  free(initial);
  return result || verification_failed;
}
