// Lorenz attractor. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/lorenz.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>
#include <stdbool.h>

class Vec3 { double x, y, z; };

static inline Vec3 Vec3.add(Vec3 a, Vec3 b) =>
  Vec3.new(a.x + b.x, a.y + b.y, a.z + b.z);

static inline Vec3 Vec3.advance(Vec3 v, Vec3 slope, double dt) =>
  Vec3.new(v.x + dt * slope.x, v.y + dt * slope.y, v.z + dt * slope.z);

typedef struct { double a, b, c, dt; } Lorenz;

// Change these three equations to explore a different flow.
static Vec3 Lorenz.slope(Lorenz p, Vec3 v) =>
  Vec3.new(
    -p.a * v.x + p.a * v.y,
    p.b * v.x - v.y - v.z * v.x,
    -p.c * v.z + v.x * v.y);

// Predict the next position, then average the two slopes (Heun's method).
static void Lorenz.step(Lorenz p, Vec3 &v) {
  Vec3 first = p.slope(v);
  Vec3 second = p.slope(v.advance(first, p.dt));
  v = v.advance(first + second, p.dt / 2);
}

enum { SKIP = 2000, POINTS = 5000, DELAY = 20 };
typedef struct {
  Vec3 path[DELAY + POINTS + 1];
  double center_z, radius;
} Trace;

// Discard the transient. Keep a short history for the time-delay plot.
static void draw(Trace &trace, Lorenz p) {
  Vec3 v = Vec3.new(1, 1, 1);
  for (int i = 0; i < SKIP; i++) p.step(v);
  trace.center_z = p.b - 1;
  trace.radius = 1;
  for (int i = 0; i <= DELAY + POINTS; i++) {
    p.step(v);
    trace.path[i] = v;
    double z = v.z - trace.center_z;
    double r = sqrt(v.x * v.x + v.y * v.y + z * z);
    if (r > trace.radius) trace.radius = r;
  }
}

// Rotating the camera only projects the saved points.
typedef struct {
  Trace *trace;
  double yaw, pitch;
  float zoom;
  bool delay;
} Camera;

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Camera *camera = data;
  Trace *trace = camera.trace;
  double cy = cos(camera.yaw), sy = sin(camera.yaw);
  double cp = cos(camera.pitch), sp = sin(camera.pitch);
  double scale = 0.47 * fmin(area.w, area.h) * camera.zoom / trace.radius;
  double mid_x = area.x + area.w / 2, mid_y = area.y + area.h / 2;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){9, 20, 30, 255});

  // Draw eight segments at a time, sharing the endpoint between runs.
  static Vec2s line = Vec2s.of([]);
  line.clear();
  for (int i = DELAY; i <= DELAY + POINTS; i++) {
    Vec3 p = trace.path[i];
    double z = p.z - trace.center_z;
    double depth = p.x * sy + p.y * cy;
    double x = p.x * cy - p.y * sy, y = z * cp - depth * sp;
    double light = 0.5 + 0.5 * (depth * cp + z * sp) / trace.radius;
    double t = (i - DELAY) / (double)POINTS;
    if (camera.delay) {
      x = p.x;
      y = trace.path[i - DELAY].x;
      light = t;
    }
    cui_vec2 at = {mid_x + x * scale, mid_y - y * scale};
    line.push(at);
    if (line.len() == 9 || i == DELAY + POINTS) {
      cui_color color = {
        39 + 202 * t * t, 146 + 93 * light, 244 - 147 * t, 110 + 143 * light
      };
      ui.draw_polyline(line, 0.85 + 1.35 * light, color, false);
      line.clear();
      line.push(at);
    }
  }
}

int main(void) {
  App app = auto App.open(title: "Lorenz attractor", width: 760, height: 600);
  Ui ui = app.ui();
  Lorenz flow = {5, 15, 1, 0.02};
  static Trace trace;
  draw(trace, flow);
  Camera home = {&trace, -0.37, 0.215, 1, false};
  Camera view = home;
  double quarter = acos(0);
  bool dragging = false;
  cui_vec2 last = {0};

  while (app.frame()) {
    ui.column (width: fill, height: fill, pad: 12, gap: 10) {
      ui.row (gap: 8, width: fill, wrap: true, align: center) {
        if (ui.button("3D", variant: primary)) view = home;
        if (ui.button("XY")) view = (Camera){&trace, 0, -quarter, 1, false};
        if (ui.button("XZ")) view = (Camera){&trace, 0, 0, 1, false};
        if (ui.button("YZ")) view = (Camera){&trace, -quarter, 0, 1, false};
        if (ui.button("Delay")) view = (Camera){&trace, 0, 0, 1, true};
      }
      ui.row (gap: 16, width: fill, align: center) {
        if (ui.number(
          "b", flow.b, 14, 32, step: 0.5, decimals: 1,
          label: "Parameter b", width: 124))
          draw(trace, flow);
        ui.slider(
          "Zoom", view.zoom, 0.5f, 3, show_value: true, format: "%.1fx");
      }
      cui_canvas_result hit = ui.canvas(
        "orbit", fill, fill, paint, &view, sizeof view);
      if (hit.pressed && dragging && !view.delay) {
        view.yaw += (hit.mouse.x - last.x) * 0.01;
        view.pitch += (hit.mouse.y - last.y) * 0.01;
        ui.request_redraw();
      }
      dragging = hit.pressed;
      last = hit.mouse;
      if (view.delay) ui.text(%"x(t) against x(t - $DELAY steps)");
      else ui.text("Drag to rotate. Select 3D to reset.");
    }
  }
  return 0;
}
