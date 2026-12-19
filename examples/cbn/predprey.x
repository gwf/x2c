// Predator and prey. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/predprey.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>
#include <stdbool.h>

class Vec3 { double x, y, z; };

static inline Vec3 Vec3.add(Vec3 a, Vec3 b) =>
  Vec3.new(a.x + b.x, a.y + b.y, a.z + b.z);

static inline Vec3 Vec3.advance(Vec3 v, Vec3 slope, double dt) =>
  Vec3.new(v.x + dt * slope.x, v.y + dt * slope.y, v.z + dt * slope.z);

typedef struct { double alpha, dt; } Ecology;

// Change these three equations to explore a different flow.
static Vec3 Ecology.slope(Ecology p, Vec3 v) =>
  Vec3.new(
    v.x * (1.1 - v.x / 2 - v.y / 2 - v.z / 10),
    v.y * (-0.5 + v.x / 2 + v.y / 10 - v.z / 10),
    v.z * (p.alpha + 0.2 - p.alpha * v.x - v.y / 10 - v.z / 10));

// Predict the next position, then average the two slopes (Heun's method).
static void Ecology.step(Ecology p, Vec3 &v) {
  Vec3 first = p.slope(v);
  Vec3 second = p.slope(v.advance(first, p.dt));
  v = v.advance(first + second, p.dt / 2);
}

enum { SKIP = 2000, POINTS = 5000, DELAY = 20 };
typedef struct {
  Vec3 path[DELAY + POINTS + 1];
  double radius;
} Trace;

// Discard the transient. Keep a short history for the time-delay plot.
static void draw(Trace &trace, Ecology p) {
  Vec3 v = Vec3.new(0.5, 0.5, 0.5);
  for (int i = 0; i < SKIP; i++) p.step(v);
  trace.radius = 1;
  for (int i = 0; i <= DELAY + POINTS; i++) {
    p.step(v);
    trace.path[i] = v;
    double r = sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (r > trace.radius) trace.radius = r;
  }
}

// Rotating the camera only projects the saved points.
typedef struct {
  Trace *trace;
  double yaw, pitch;
  float zoom;
  int plane;
  bool dragging;
} Camera;

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Camera *camera = data;
  Trace *trace = camera.trace;
  double cy = cos(camera.yaw), sy = sin(camera.yaw);
  double cp = cos(camera.pitch), sp = sin(camera.pitch);
  ui.draw_rect(area, (cui_corners){0}, (cui_color){9, 20, 30, 255});

  // Fit the projected trace. Only the free 3D view turns with the screen.
  static Vec3 points[POINTS + 1];
  double left = 1e10, right = -1e10, top = -1e10, bottom = 1e10;
  for (int i = DELAY; i <= DELAY + POINTS; i++) {
    Vec3 p = trace.path[i];
    double z = p.z;
    double depth = p.x * sy + p.y * cy;
    double x = p.x * cy - p.y * sy, y = z * cp - depth * sp;
    double light = 0.5 + 0.5 * (depth * cp + z * sp) / trace.radius;
    if (camera.plane == 4) {
      x = p.x;
      y = trace.path[i - DELAY].x;
      light = (i - DELAY) / (double)POINTS;
    }
    else if (camera.plane == 0 && area.h > area.w) {
      double tmp = x;
      x = -y;
      y = tmp;
    }
    points[i - DELAY] = Vec3.new(x, y, light);
    left = fmin(left, x);
    right = fmax(right, x);
    top = fmax(top, y);
    bottom = fmin(bottom, y);
  }
  double scale = 0.94 * camera.zoom * fmin(
    area.w / fmax(1e-9, right - left), area.h / fmax(1e-9, top - bottom));
  double cx = area.x + (area.w - (left + right) * scale) / 2;
  double cy_screen = area.y + (area.h + (top + bottom) * scale) / 2;

  // Share the endpoint between successive polylines.
  static Vec2s line = Vec2s.of([]);
  line.clear();
  // Show a lighter preview while dragging. Restore every point on release.
  int stride = camera.dragging ? 4 : 1;
  for (int i = 0; i <= POINTS; i += stride) {
    Vec3 p = points[i];
    cui_vec2 at = {cx + p.x * scale, cy_screen - p.y * scale};
    line.push(at);
    if (line.len() == 17 || i == POINTS) {
      double t = i / (double)POINTS, light = p.z;
      cui_color color = {
        39 + 202 * t * t, 146 + 93 * light, 244 - 147 * t, 110 + 143 * light
      };
      ui.draw_polyline(line, 0.7 + 1.1 * light, color, false);
      line.clear();
      line.push(at);
    }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Predator and prey", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Ecology flow = {1.5, 0.1};
  static Trace trace;
  draw(trace, flow);
  double quarter = acos(0);
  Camera home = {&trace, 0.61, -0.35, 1, 0}, view = home;
  bool options = false;
  cui_vec2 last = {0};

  while (app.frame()) {
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.select(
          "view", %("3D" "XY" "XZ" "YZ" "Delay"), view.plane, width: 96)) {
          view.zoom = 1;
          view.yaw = view.plane == 3 ? -quarter : 0;
          view.pitch = view.plane == 1 ? -quarter : 0;
          if (!view.plane) view = home;
        }
        if (ui.button("Reset", size: lg)) view = home;
        if (ui.icon_button(minus, size: lg, tooltip: "Zoom out"))
          view.zoom = fmax(0.5, view.zoom / 1.25);
        if (ui.icon_button(plus, size: lg, tooltip: "Zoom in"))
          view.zoom = fmin(3, view.zoom * 1.25);
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.row (width: fill, pad: 6, gap: 12, align: center) {
        if (ui.number(
          "alpha", flow.alpha, 1.2, 1.8, step: 0.01, decimals: 2,
          label: "Alpha", width: 128))
          draw(trace, flow);
        ui.slider(
          "Zoom", view.zoom, 0.5f, 3, show_value: true, format: "%.1fx");
      }
      cui_canvas_result hit = ui.canvas(
        "orbit", fill, fill, paint, &view, sizeof view);
      bool dragging = hit.pressed && view.plane != 4;
      if (dragging && view.dragging) {
        double dx = hit.mouse.x - last.x, dy = hit.mouse.y - last.y;
        bool tall = hit.rect.h > hit.rect.w;
        if (dx || dy) view.plane = 0;
        view.yaw += (tall ? -dy : dx) * 0.01;
        view.pitch += (tall ? dx : dy) * 0.01;
        ui.request_redraw();
      }
      if (view.dragging != dragging) ui.request_redraw();
      view.dragging = dragging;
      last = hit.mouse;
      if (view.plane == 4) ui.text(%"x(t) against x(t - $DELAY steps)");
    }
  }
  return 0;
}
