// Boids. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/boids.c
import "x2cui" with App, Ui, Vec2s;
#include <math.h>

class Vec { double x, y; };

static inline Vec Vec.add(Vec a, Vec b) => Vec.new(a.x + b.x, a.y + b.y);
static inline Vec Vec.sub(Vec a, Vec b) => Vec.new(a.x - b.x, a.y - b.y);
static inline Vec Vec.scale(Vec a, double s) => Vec.new(a.x * s, a.y * s);
static inline double Vec.dot(Vec a, Vec b) => a.x * b.x + a.y * b.y;
static inline double Vec.length(Vec a) => sqrt(a.dot(a));
static inline Vec Vec.limit(Vec a) => a.scale(1 / fmax(1, a.length()));

typedef struct { Vec position, velocity; } Bird;
typedef struct { double center, copy, avoid, clear; } Weights;
enum { MAX_BIRDS = 200, HISTORY = 16 };
typedef struct {
  Bird birds[MAX_BIRDS];
  int count, step;
  double width, height;
} Flock;

// Look through the opposite edge for the closest copy of a neighbor.
static double nearest(double d, double size) {
  if (d > size / 2) return d - size;
  if (d < -size / 2) return d + size;
  return d;
}

// Pick the perpendicular closest to the current heading. Keep the original
// convention for birds directly above, below or beside each other.
static Vec sidestep(Vec d, Vec v) {
  if (!d.x) return Vec.new(0, v.y < 0 ? -1 : 1);
  if (!d.y) return Vec.new(v.x < 0 ? -1 : 1, 0);
  Vec side = Vec.new(d.y, -d.x);
  if (side.x < 0) side = side.scale(-1);
  return side.scale((side.dot(v) < 0 ? -1 : 1) / side.length());
}

// Try turning off one rule at a time. Which rule keeps the view clear?
static Vec heading(const Flock &flock, int i, Weights w) {
  Bird me = flock.birds[i];
  Vec v = me.velocity;
  Vec center = {0}, copy = {0}, avoid = {0}, clear = {0};
  int nearby = 0;
  double speed = v.length();
  for (int j = 0; j < flock.count; j++) {
    if (i == j) continue;
    Bird other = flock.birds[j];
    Vec d = other.position - me.position;
    d.x = nearest(d.x, flock.width);
    d.y = nearest(d.y, flock.height);
    double r = d.length();
    if (r > 80 || r == 0) continue;
    double cosine = v.dot(d) / (speed * r);
    if (cosine < -sqrt(0.5)) continue; // 270 degree field of view
    if (r <= 15) avoid = avoid - d.scale(1 / r);
    else {
      copy = copy + other.velocity;
      if (r <= 30) {
        center = center + d;
        nearby++;
      }
    }
    if (r <= 40 && cosine > sqrt(0.5))
      clear = clear + (sidestep(d, v) - d).scale(1 / r);
  }
  if (nearby < 2) center = Vec.new(0, 0);
  Vec turn = center.limit().scale(w.center) + copy.limit().scale(w.copy)
           + avoid.limit().scale(w.avoid) + clear.limit().scale(w.clear);
  double momentum = 0.95;
  Vec next = v.scale(momentum) + turn.scale(1 - momentum);
  double length = next.length();
  if (!length) return v;
  return length < 0.5 ? next.scale(0.5 / length) : next;
}

// Every bird chooses its heading before any bird moves.
static void Flock.advance(Flock &flock, Weights weights) {
  Vec next[MAX_BIRDS];
  for (int i = 0; i < flock.count; i++) next[i] = heading(flock, i, weights);
  for (int i = 0; i < flock.count; i++) {
    Vec p = flock.birds[i].position + next[i].scale(3);
    if (p.x < 0) p.x += flock.width;
    else if (p.x >= flock.width) p.x -= flock.width;
    if (p.y < 0) p.y += flock.height;
    // The book program wraps y one unit earlier than x.
    else if (p.y >= flock.height - 1) p.y -= flock.height;
    flock.birds[i] = (Bird){p, next[i]};
  }
  flock.step++;
}

// Hold density constant across aspect ratios. Replay the same starting flock.
static void Flock.seed(Flock &flock, int count, double aspect) {
  flock.count = count;
  flock.step = 0;
  flock.width = sqrt(640 * 480 * aspect);
  flock.height = flock.width / aspect;
  unsigned seed = 73;
  for (int i = 0; i < count; i++) {
    seed = 1664525 * seed + 1013904223;
    double x = (seed >> 8) / 16777216.0 * flock.width;
    seed = 1664525 * seed + 1013904223;
    double y = (seed >> 8) / 16777216.0 * flock.height;
    seed = 1664525 * seed + 1013904223;
    double angle = (seed >> 8) / 16777216.0 * 2 * acos(-1);
    flock.birds[i] = (Bird){Vec.new(x, y), Vec.new(cos(angle), sin(angle))};
  }
}

typedef struct {
  Flock flock;
  Vec trail[MAX_BIRDS][HISTORY];
  bool trails;
} Scene;

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Scene *scene = *(Scene **)data;
  Flock *flock = &scene.flock;
  bool rotate = (area.w < area.h) != (flock.width < flock.height);
  double sx = (rotate ? area.h : area.w) / flock.width;
  double sy = (rotate ? area.w : area.h) / flock.height;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){7, 19, 33, 255});
  static Vec2s points = Vec2s.of([]);
  for (int i = 0; i < flock.count; i++) {
    Bird bird = flock.birds[i];
    Vec v = bird.velocity;
    double speed = v.length();
    // Birds flying in the same direction share a color.
    double t = 0.5 + 0.5 * v.y / speed;
    cui_color color = {
      48 + 203 * t, 209 + 38 * t - 66 * t * t, 255 - 168 * t, 255
    };
    if (scene.trails && flock.step) {
      points.clear();
      Vec last = bird.position;
      for (int k = 0; k < HISTORY && k <= flock.step; k++) {
        Vec p = scene.trail[i][(flock.step - k) % HISTORY];
        if ((p - last).length() > 40) break;
        last = p;
        double x = p.x * sx, y = p.y * sy;
        points.push((cui_vec2){
          area.x + (rotate ? area.w - y : x), area.y + (rotate ? x : y)
        });
      }
      ui.draw_polyline(points, 1.3, cui_alpha(color, 0.32), false);
    }
    double x = bird.position.x * sx, y = bird.position.y * sy;
    double cx = area.x + (rotate ? area.w - y : x);
    double cy = area.y + (rotate ? x : y);
    double dx = (rotate ? -v.y : v.x) / speed;
    double dy = (rotate ? v.x : v.y) / speed;
    points.clear();
    points.push((cui_vec2){cx + 6 * dx, cy + 6 * dy});
    points.push((cui_vec2){cx - 6 * dx + 4 * dy, cy - 6 * dy - 4 * dx});
    points.push((cui_vec2){cx - 6 * dx - 4 * dy, cy - 6 * dy + 4 * dx});
    ui.draw_polygon(points, color);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Boids", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Scene scene = {.trails = true};
  // The canvas copies its argument. Keep the flock and trails in one place.
  Scene *display = &scene;
  Weights weights = {0.4, 0.2, 1, 0.8};
  double count = 128, due = 0;
  bool running = true, options = false;
  while (app.frame()) {
    bool reset, step;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad_y: 4, gap: 1, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !scene.flock.count;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) {
        ui.row (width: fill, pad: 4, gap: 8, align: center) {
          if (ui.number(
            "n", count, 4, MAX_BIRDS, step: 4, label: "Birds", width: 120))
            reset = true;
          ui.checkbox("Trails", scene.trails);
          Pool.open();
          defer Pool.close();
          ui.text(%"Step $(scene.flock.step)");
        }
        ui.row (width: fill, gap: 6, pad: 4) {
          ui.number(
            "center", weights.center, 0, 2, label: "Center", width: fill,
            step: 0.1, decimals: 1);
          ui.number(
            "copy", weights.copy, 0, 2, label: "Copy", width: fill,
            step: 0.1, decimals: 1);
        }
        ui.row (width: fill, gap: 6, pad: 4) {
          ui.number(
            "avoid", weights.avoid, 0, 2, label: "Avoid", width: fill,
            step: 0.1, decimals: 1);
          ui.number(
            "clear", weights.clear, 0, 2, label: "Clear view", width: fill,
            step: 0.1, decimals: 1);
        }
      }
      bool advance = step || (running && ui.time() >= due);
      if (reset) {
        cui_vec2 size = ui.viewport_size();
        scene.flock.seed(count, fmax(1, size.x) / fmax(1, size.y - 52));
      }
      else if (advance) scene.flock.advance(weights);
      if (reset || advance) due = fmax(due + 1.0 / 60, ui.time());
      int slot = scene.flock.step % HISTORY;
      for (int i = 0; i < scene.flock.count; i++)
        scene.trail[i][slot] = scene.flock.birds[i].position;
      ui.canvas("flock", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_redraw();
  }
  return 0;
}
