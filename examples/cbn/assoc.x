// Associative memory. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/assoc.c
import "x2cui" with App, Ui;
#include <math.h>
#include <stdlib.h>

enum { SIDE = 20, COUNT = SIDE * SIDE };
typedef struct {
  int cue[COUNT], recall[COUNT];
  double bias[COUNT], weight[COUNT][COUNT];
  unsigned stream;
} Network;

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

// The training and test images appear below, one bit per pixel.
static int pixel(int letter, int index);

// Store an outer product for each training image, then prune the links.
static void Network.train(
  Network &net, int letter, bool alphabet, double noise, int radius,
  double cutoff, double prune) {
  net.stream = 73;
  for (int i = 0; i < COUNT; i++) {
    int bit = pixel(letter + 4, i);
    if (noise > 0 && sample(net.stream) < noise)
      bit = draw(net.stream) % 2;
    net.cue[i] = net.recall[i] = 2 * bit - 1;
  }
  for (int i = 0; i < COUNT; i++) {
    double sum = 0;
    for (int j = 0; j < COUNT; j++) {
      double w = 0;
      for (int k = 0; k < 4; k++)
        if (alphabet || k == letter)
          w += (2 * pixel(k, i) - 1) * (2 * pixel(k, j) - 1);
      w /= COUNT;
      if (radius && (abs(i / SIDE - j / SIDE) > radius ||
                     abs(i % SIDE - j % SIDE) > radius))
        w = 0;
      else if (fabs(w) < cutoff || (prune > 0 && sample(net.stream) < prune))
        w = 0;
      net.weight[i][j] = w;
      sum += w;
    }
    net.bias[i] = -0.5 * sum;
  }
}

// Update just one randomly chosen neuron at a time.
static void Network.step(Network &net) {
  int y = draw(net.stream) % SIDE;
  int x = draw(net.stream) % SIDE;
  int i = y * SIDE + x;
  double sum = 0;
  for (int j = 0; j < COUNT; j++)
    sum += net.recall[j] * net.weight[i][j];
  net.recall[i] = sum - net.bias[i] > 0 ? 1 : -1;
}

// From data/{a,b,c,d}.pbm and their damaged -bad.pbm variants.
static int pixel(int letter, int index) {
  static String images[] = {
    // a.pbm
    "000000000000000000000000000000000011000000000000000001110000"
    "000000000000011100000000000000001011000000000000000110110000"
    "000000000001001100000000000000110011000000000000011000110000"
    "000000000100001100000000000011000011000000000001100000110000"
    "000000011111111100000000001100000011000000000010000000110000"
    "000001100000001100000000110000000011000000011100000000110000"
    "0011111000001111110000000000000000000000",
    // b.pbm
    "000000000000000000000000000000000000000000000011111111000000"
    "000000001100011100000000000011000011000000000001110000111000"
    "000000011000001110000000000110000011000000000011100000110000"
    "000000110000111000000000001111111000000000000011000011100000"
    "000001110000011000000000011000000111000000000110000001110000"
    "000011100000111100000000110000001110000000001100001111000000"
    "0011111111110000000000000000000000000000",
    // c.pbm
    "000000000000000000000000000000000000000000000000001111100100"
    "000000011100001111000000000110000001100000000111000000001000"
    "000001100000000010000000110000000000000000001100000000000000"
    "000111000000000000000001100000000000000000111000000000000000"
    "001110000000000000000011100000000000000000111000000000000000"
    "000110000000001100000001110000000110000000001110000111000000"
    "0000001111110000000000000000000000000000",
    // d.pbm
    "000000000000000000000000000000000000000000000111111111100000"
    "000000011000011110000000000110000001110000000011100000001100"
    "000000110000000011100000001100000000111000000111000000001110"
    "000001100000000011000000011000000000110000000110000000011100"
    "000011100000000110000000110000000011100000001100000000110000"
    "000111000000011100000001100000001100000000011000001110000000"
    "0111111111100000000000000000000000000000",
    // a-bad.pbm
    "000000001001000000000010000000010011000000000010001001111000"
    "010110000000011100000100001000001011000000010001000110110000"
    "000000001001001100000010000010110011001000000000011000110000"
    "000010100100101100000110001011100011000000000011100000110100"
    "001101011011111100000101001100000011000001010010001000110000"
    "000101100110101100100000110000100011100001011100101000110000"
    "0011111000001111111000000000000000000000",
    // b-bad.pbm
    "111100000000000000001111000000000000000011110011111111000000"
    "111100001100011100000000000011000011000000000001110000111000"
    "000000011000001110001111111111111111111111111111111111111111"
    "000000110000111000000000001111111000000000000011000011100000"
    "000001110000011000000000011000000111000000000110000001110000"
    "000011100000111100000000110000001111111100001100001111111111"
    "0011111111110011111100000000000000111111",
    // c-bad.pbm
    "000000000000000000000000000000000000000000000000001010100000"
    "000000010100000101000000000010000000100000000101000000000000"
    "000000100000000010000000100000000000000000000100000000000000"
    "000101000000000000000000100000000000000000101000000000000000"
    "000100000000000000000010100000000000000000010000000000000000"
    "000010000000001000000001010000000100000000001010000010000000"
    "0000000101010000000000000000000000000000",
    // d-bad.pbm
    "000000000000000000000000000000000000000000000101010101000000"
    "000000001000001010000000000100000001010000000010100000001000"
    "000000010000000001000000001000000000101000000101000000000100"
    "000000100000000010000000001000000000010000000100000000001000"
    "000010100000000100000000010000000010100000001000000000010000"
    "000010000000001000000001000000000100000000001000001010000000"
    "0101010101000000000000000000000000000000",
  };
  return images[letter][index] - '0';
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Network *net = *(Network **)data;
  bool tall = area.h > area.w;
  double w = area.w / (tall ? 1 : 2), h = area.h / (tall ? 2 : 1);
  double side = fmax(1, fmin(w - 8, h - 26));
  double cell = side / SIDE;
  for (int p = 0; p < 2; p++) {
    double x = area.x + (w - side) / 2 + (tall ? 0 : p * w);
    double y = area.y + (h - side + 20) / 2 + (tall ? p * h : 0);
    cui_color color = p ? (cui_color){54, 238, 195, 255}
                        : (cui_color){231, 168, 91, 255};
    cui_vec2 at = {x, y - 21};
    ui.draw_text(CUI_FONT_MEDIUM, 14, at, color, p ? "Recall" : "Cue", -1);
    cui_rect box = {x, y, side, side};
    ui.draw_rect(box, (cui_corners){0}, (cui_color){11, 26, 42, 255});
    for (int i = 0; i < COUNT; i++)
      if ((p ? net.recall[i] : net.cue[i]) > 0) {
        cui_rect tile = {x + i % SIDE * cell, y + i / SIDE * cell,
                         cell, cell};
        ui.draw_rect(tile, (cui_corners){0}, color);
      }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Associative memory", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Network net;
  Network *view = &net;
  bool running = true, started = false, options = false, alphabet = true;
  int t = 0, limit = 3000, letter = 0;
  double noise = 0.16, radius = 0;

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
      if (options) {
        ui.row (width: fill, pad: 4, gap: 8, align: center) {
          ui.text("Cue");
          if (ui.select("letter", %("A" "B" "C" "D"), letter, width: 72))
            reset = true;
          if (ui.checkbox("Store all four", alphabet)) reset = true;
        }
        ui.row (width: fill, pad: 4, gap: 8) {
          if (ui.number(
            "n", noise, 0, 0.9, label: "Noise", step: 0.04, decimals: 2,
            width: fill))
            reset = true;
          if (ui.number(
            "r", radius, 0, 19, label: "Radius (0 = all)", width: fill))
            reset = true;
        }
      }
      if (reset || (t == limit && (running || step))) {
        net.train(letter, alphabet, noise, radius, 0, 0);
        started = true;
        t = 0;
      }
      else if (running || step) {
        for (int i = 0; i < (step ? 1 : 10) && t < limit; i++, t++)
          net.step();
        if (t == limit) running = false;
      }
      if (running) ui.request_redraw();
      ui.canvas("patterns", fill, fill, paint, &view, sizeof view);
      int errors = 0;
      for (int i = 0; i < COUNT; i++)
        if (net.recall[i] != 2 * pixel(letter, i) - 1) errors++;
      Pool.open();
      defer Pool.close();
      ui.textf("Updates %d    Different pixels %d", t, errors);
    }
  }
  return 0;
}
