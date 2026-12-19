// Mackey-Glass. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/mg.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>
#include <stdbool.h>

class Vec3 { double x, y, z; };

typedef struct { double a, b, dt, tau, delay; } Feedback;

// The two estimates use the same sample of the past. Try a lower power.
static double Feedback.step(Feedback p, double x, double past) {
  double source = p.a * past / (1 + pow(past, 10));
  double first = source - p.b * x;
  double second = source - p.b * (p.dt * first + x);
  return x + 0.5 * p.dt * (first + second);
}

enum { SKIP = 2000, POINTS = 10000, MAX_LAG = 320 };
typedef struct {
  Vec3 path[POINTS + MAX_LAG + 1];
  int count;
} Trace;

static void draw(Trace &trace, Feedback p) {
  double history[MAX_LAG + 1];
  int tau = 1 / p.dt * p.tau + 0.5;
  int lag = 1 / p.dt * p.delay + 0.5;
  int size = 1 + fmax(tau, 2 * lag);
  for (int i = 0; i < size; i++) history[i] = 1.23456789;
  int h = 0;
  trace.count = 0;
  for (int i = 0; i <= SKIP + POINTS + lag; i++) {
    double x = history[(h + size - 1) % size];
    double past = history[(h + size - tau - 1) % size];
    x = p.step(x, past);
    history[h] = x;
    h = (h + 1) % size;

    // The book starts the plot after the unscaled delay. Its y value
    // uses the scaled lag, measured from the next write position.
    if (i < SKIP + p.delay) continue;
    double y = history[(h + size - lag) % size];
    double z = history[(h + size - 2 * lag) % size];
    trace.path[trace.count++] = Vec3.new(x, y, z);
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
  static Vec3 points[POINTS + MAX_LAG + 1];
  double left = 1e10, right = -1e10, top = -1e10, bottom = 1e10;
  for (int i = 0; i < trace.count; i++) {
    Vec3 p = trace.path[i];
    double z = p.z;
    double depth = p.x * sy + p.y * cy;
    double x = p.x * cy - p.y * sy, y = z * cp - depth * sp;
    double light = 0.5 + 0.15 * (depth * cp + z * sp);
    if (camera.plane == 0 && area.h > area.w) {
      double tmp = x;
      x = -y;
      y = tmp;
    }
    points[i] = Vec3.new(x, y, light);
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
  for (int i = 0; i < trace.count; i += stride) {
    Vec3 p = points[i];
    cui_vec2 at = {cx + p.x * scale, cy_screen - p.y * scale};
    line.push(at);
    if (line.len() == 17 || i + stride >= trace.count) {
      double t = i / (double)trace.count, light = p.z;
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
    title: "Mackey-Glass", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Feedback flow = {0.2, 0.1, 0.1, 17, 6};
  static Trace trace;
  draw(trace, flow);
  double quarter = acos(0);
  Camera home = {&trace, 0.72, 0.49, 1, 0}, view = home;
  bool options = false;
  cui_vec2 last = {0};

  while (app.frame()) {
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad: 4, gap: 2, align: center, wrap: true) {
        if (ui.select(
          "view", %("3D" "XY" "XZ" "YZ"), view.plane, width: 96)) {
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
          "tau", flow.tau, 10, 30, label: "Feedback lag", width: fill))
          draw(trace, flow);
        if (ui.number(
          "lag", flow.delay, 1, 16, label: "Plot lag", width: fill))
          draw(trace, flow);
      }
      cui_canvas_result hit = ui.canvas(
        "orbit", fill, fill, paint, &view, sizeof view);
      bool dragging = hit.pressed;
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
    }
  }
  return 0;
}
