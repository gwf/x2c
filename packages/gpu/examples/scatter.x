#include <math.h>
#include <stddef.h>
#include <stdint.h>

import "gpu" with Gpu, Frame, GpuBuffer, Pipeline, Texture, View2D;

enum { POINTS = 10000, BANDS = 5 };

static GpuBuffer centers, colors, endpoints, vertices, indices;
static Pipeline discs, segments, mesh, image;
static Texture grid;
static int zoom = 100, pan = 0;

static void setup(Gpu gpu) {
  static float points[POINTS][4], styles[POINTS][4];
  static uint32_t edges[POINTS - BANDS][2];
  static const float border[][6] = {
    { -1, -1, .028f, .037f, .054f, 1 }, { 1, -1, .028f, .037f, .054f, 1 },
    { 1, 1, .028f, .037f, .054f, 1 }, { -1, 1, .028f, .037f, .054f, 1 }
  };
  static const uint32_t triangles[] = { 0, 1, 2, 0, 2, 3 };

  int edge = 0;
  for (int i = 0; i < POINTS; i++) {
    int band = i % BANDS;
    float angle = i * 2.39996323f;
    float radius = .17f + .15f * band + .10f * sinf(3 * angle);
    points[i][0] = radius * cosf(angle);
    points[i][1] = radius * sinf(angle);
    styles[i][0] = .18f + .18f * band;
    styles[i][1] = .85f - .13f * band;
    styles[i][2] = 1 - .12f * band;
    styles[i][3] = 2 + (i % 11) * .28f;
    if (i >= BANDS) {
      edges[edge][0] = i - BANDS;
      edges[edge++][1] = i;
    }
  }
  centers = gpu.buffer(sizeof points);
  colors = gpu.buffer(sizeof styles);
  endpoints = gpu.buffer(sizeof edges);
  vertices = gpu.buffer(sizeof border);
  indices = gpu.buffer(sizeof triangles);
  gpu.write(centers, 0, points, sizeof points);
  gpu.write(colors, 0, styles, sizeof styles);
  gpu.write(endpoints, 0, edges, sizeof edges);
  gpu.write(vertices, 0, border, sizeof border);
  gpu.write(indices, 0, triangles, sizeof triangles);
  static const uint32_t grid_rgba[] = { 0xff150e0a, 0xff1d130e, 0xff1d130e, 0xff150e0a };
  grid = gpu.texture(2, 2, true);
  gpu.write_image(grid, 0, 0, 2, 2, grid_rgba, 8);
  image = gpu.shapes(GPU_IMAGE, GPU_OPAQUE);
  discs = gpu.shapes(GPU_DISC, GPU_OVER);
  segments = gpu.shapes(GPU_SEGMENT, GPU_OVER);
  mesh = gpu.shapes(GPU_MESH, GPU_OPAQUE);
  gpu.slider("Zoom %", &zoom, 50, 300, 5);
  gpu.slider("Pan", &pan, -50, 50, 1);
  gpu.overlay("10,000 translucent discs | 9,995 segments | 2 indexed triangles");
}

static void frame(Gpu gpu, Frame f) {
  if (f.width_px <= 32 || f.height_px <= 32) return;
  gpu.draw_shapes(mesh, vertices, indices, 6,
                  (View2D){ .x = f.width_px / 2, .y = f.height_px / 2,
                            .sx = f.width_px / 2 - 12, .sy = f.height_px / 2 - 12, .opacity = 1 });
  float mid = f.width_px / 2;
  View2D panel = { .x = 16, .y = 16, .sx = mid - 16, .sy = f.height_px - 32,
                   .opacity = 1, .color = {1, 1, 1, 1} };
  gpu.draw_image(image, grid, panel);
  panel.x = mid;
  gpu.draw_image(image, grid, panel);
  float scale = fminf(f.width_px, f.height_px) * .0045f * zoom;
  View2D camera = {
    .x = f.width_px * (.5f + .01f * pan), .y = f.height_px / 2,
    .sx = scale, .sy = scale, .opacity = .3f, .width_px = 1,
    .color = { .35f, .58f, .89f, .5f },
    .clip_x = 12, .clip_y = 12, .clip_width = (uint32_t)f.width_px - 24,
    .clip_height = (uint32_t)f.height_px - 24
  };
  gpu.draw_shapes(segments, centers, endpoints, POINTS - BANDS, camera);
  gpu.draw_shapes(discs, centers, colors, POINTS, camera);
}

int main(void) {
  return Gpu.run("gpu.x scatterplot", setup, frame);
}
