// Task assignment. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/hopfield.c
import "x2cui" with App, Ui;
#include <math.h>

// One neuron per task-worker pairing, as in data/hop1.dat.
enum { SIDE = 6, COUNT = SIDE * SIDE };
static int cost[COUNT] = {
  10, 5, 4, 6, 5, 1,
   6, 4, 9, 7, 3, 2,
   1, 8, 3, 6, 4, 6,
   5, 3, 7, 2, 1, 4,
   3, 2, 5, 6, 8, 7,
   7, 6, 4, 1, 3, 2
};
typedef struct {
  double voltage[COUNT], output[COUNT], input[COUNT];
} Network;

static double sigmoid(double voltage, double gain) =>
  1 / (1 + exp(-gain * voltage));

// Neurons that share a row or column inhibit each other.
// Evaluate all outputs before changing any of the voltages.
static void Network.step(Network &net, double gain) {
  double dt = 0.1, tau = 10;
  for (int i = 0; i < COUNT; i++)
    net.output[i] = sigmoid(net.voltage[i], gain);
  for (int i = 0; i < COUNT; i++) {
    double sum = 0;
    for (int j = 0; j < COUNT; j++)
      if (i != j && (i / SIDE == j / SIDE || i % SIDE == j % SIDE))
        sum -= 2 * net.output[j];
    net.voltage[i] += dt * (sum + net.input[i] - net.voltage[i] / tau);
  }
}

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

static void Network.seed(Network &net, double scale, double gain) {
  unsigned seed = 73;
  double low = cost[0], high = cost[0], mean = 0;
  for (int i = 0; i < COUNT; i++) {
    low = fmin(low, cost[i]);
    high = fmax(high, cost[i]);
    mean += cost[i];
  }
  mean /= COUNT;
  double range = high == low ? 1 : high - low;
  for (int i = 0; i < COUNT; i++) {
    net.input[i] = 2 + scale * (cost[i] - mean) / range;
    net.voltage[i] = 2 * sample(seed) - 1;
    net.output[i] = sigmoid(net.voltage[i], gain);
  }
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Network *net = data;
  double side = fmin(area.w, area.h) / SIDE;
  double size = fmin(38, side * 0.42);
  double left = area.x + (area.w - side * SIDE) / 2;
  double top = area.y + (area.h - side * SIDE) / 2;
  for (int i = 0; i < COUNT; i++) {
    double v = net.output[i];
    double x = left + i % SIDE * side, y = top + i / SIDE * side;
    cui_color fill = {21 + 25 * v, 38 + 202 * v, 66 + 135 * v, 255};
    cui_color ink = v > 0.5 ? (cui_color){4, 18, 29, 255}
                            : (cui_color){229, 248, 255, 255};
    cui_rect tile = {x + 2, y + 2, side - 4, side - 4};
    ui.draw_rect(tile, (cui_corners){5, 5, 5, 5}, fill);
    String label = "%d".format(cost[i]);
    cui_text_metrics m = ui.measure_text(CUI_FONT_MEDIUM, size, label, -1);
    cui_vec2 at = {x + (side - m.width) / 2, y + (side - m.height) / 2};
    ui.draw_text(CUI_FONT_MEDIUM, size, at, ink, label, -1);
  }
}

int main(void) {
  App app = auto App.open(
    title: "Hopfield assignment", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  Network net;
  double gain = 0.5, scale = 0.5;
  bool running = true, started = false, options = false;
  int t = 0, limit = 1000;

  while (app.frame()) {
    bool step, reset;
    ui.column (width: fill, height: fill) {
      ui.row (width: fill, pad_y: 4, gap: 1, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !started;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) ui.row (width: fill, pad: 4, gap: 5) {
        ui.number(
          "g", gain, 0.1, 2, label: "Gain", width: fill,
          step: 0.1, decimals: 1);
        if (ui.number(
          "s", scale, 0, 4, label: "Scale", width: fill,
          step: 0.1, decimals: 1))
          reset = true;
      }
      if (reset || (t == limit && (running || step))) {
        net.seed(scale, gain);
        started = true;
        t = 0;
      }
      else if (running || step) {
        for (int i = 0; i < (step ? 1 : 4) && t < limit; i++, t++)
          net.step(gain);
        if (t == limit) running = false;
      }
      if (running) ui.request_redraw();

      int total = 0, rows[SIDE] = {0}, cols[SIDE] = {0};
      for (int i = 0; i < COUNT; i++)
        if (net.output[i] > 0.5) {
          total += cost[i];
          rows[i / SIDE]++;
          cols[i % SIDE]++;
        }
      bool valid = true;
      for (int i = 0; i < SIDE; i++)
        if (rows[i] != 1 || cols[i] != 1) valid = false;
      ui.canvas("matrix", fill, fill, paint, &net, sizeof net);
      Pool.open();
      defer Pool.close();
      ui.textf("Step %d    Cost %d    %s", t, total,
        valid ? "One per row and column" : "Unassigned or conflicting");
    }
  }
  return 0;
}
