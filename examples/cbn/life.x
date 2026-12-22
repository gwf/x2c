// Life. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/life.c
import "x2cui" with App, Ui;
module { "chrome.x" }
#include <math.h>
#include <string.h>

enum { CAPACITY = 12000 };
typedef struct {
  int width, height;
  unsigned char cells[CAPACITY], neighbors[CAPACITY], next[CAPACITY];
} World;

// A cell that changes adds or removes one neighbor at eight locations.
static void World.count(World &w, int x, int y, bool wrap, int change) {
  for (int dy = -1; dy <= 1; dy++)
    for (int dx = -1; dx <= 1; dx++) {
      if (!dx && !dy) continue;
      int col = x + dx, row = y + dy;
      if (wrap) {
        col = (col + w.width) % w.width;
        row = (row + w.height) % w.height;
      }
      else if (col < 0 || col >= w.width || row < 0 || row >= w.height)
        continue;
      w.next[row * w.width + col] += change;
    }
}

// Try allowing birth at six neighbors as well as three.
static void World.step(World &w, bool wrap) {
  for (int y = 0; y < w.height; y++)
    for (int x = 0; x < w.width; x++) {
      int i = y * w.width + x, n = w.neighbors[i];
      bool alive = n == 3 || (n == 2 && w.cells[i]);
      if (alive != w.cells[i]) {
        w.cells[i] = alive;
        w.count(x, y, wrap, alive ? 1 : -1);
      }
    }
  memcpy(w.neighbors, w.next, w.width * w.height);
}

// The book's plain PBM patterns, one digit per cell.
typedef struct { int width, height; String rows; } Pattern;
static Pattern patterns[] = {
  {28, 19, // p8.pbm
   "0000000000100000000000000000"
   "0000000011010000000000000000"
   "0000000011010000000000000000"
   "0000000001100000000000000000"
   "0000000000000000000000000000"
   "0000001100000000000011000000"
   "0000001100000000000011000000"
   "0000000000000000000000000000"
   "0000000000000000000000000000"
   "0000000100000000000010000000"
   "0011010001011001101000101100"
   "0010000000001001000000000100"
   "0001100000110000110000011000"
   "1110011111001111001111100111"
   "1001000000010000100000001001"
   "0110000000001111000000000110"
   "0000000000000000000000000000"
   "0000000000001100000000000000"
   "0000000000001100000000000000"},
  {3, 3, // glider.pbm
   "001"
   "101"
   "011"},
  {3, 3, // rpentomino.pbm
   "011"
   "110"
   "010"},
  {9, 5, // 12gliders.pbm
   "001101100"
   "010101010"
   "100101001"
   "010101010"
   "001101100"},
  {34, 34, // glidergun2.pbm
   "1100000000000000111000000000000000"
   "1100000000000010001000000000000000"
   "0000000000000100001000000000000000"
   "0000000000000100010000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000100010000000000000110"
   "0000000000000100001000000000000110"
   "1100000000000010001000000000000000"
   "1100000000000000111000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000100000100"
   "0000000000000000000000001110001110"
   "0000000000000000000000011010001011"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000010001000"
   "0000000000000000000000000010001000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000000000000000"
   "0000000000000000000000001100000110"
   "0000000000000000000000001100000110"}
};

static void World.seed(World &w, int width, int height, Pattern p, bool wrap) {
  w.width = fmax(width, p.width + 10);
  w.height = fmax(height, p.height + 10);
  memset(w.cells, 0, sizeof w.cells);
  memset(w.next, 0, sizeof w.next);
  for (int y = 0; y < p.height; y++)
    for (int x = 0; x < p.width; x++) {
      if (p.rows[y * p.width + x] == '0') continue;
      int col = x + (w.width - p.width) / 2;
      int row = y + (w.height - p.height) / 2;
      w.cells[row * w.width + col] = 1;
      w.count(col, row, wrap, 1);
    }
  memcpy(w.neighbors, w.next, w.width * w.height);
}

// Enlarge the cells before filtering to keep their edges sharp.
enum { SCALE = 6 };

static void paint(
  const World &w, bool rotate, cui_color *pixels) {
  cui_color colors[] = {
    chrome_index == 1 ? (cui_color){7, 18, 30, 255}
                      : chrome_color(0, (cui_color){7, 18, 30, 255}),
    chrome_index == 1 ? (cui_color){251, 128, 184, 255}
                      : chrome_color(1, (cui_color){67, 230, 202, 255})
  };
  for (int i = 0; i < 100; i++) chrome_palette.colors[i] = colors[i >= 50];
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      int p = SCALE * (row * stride + col);
      for (int j = 0; j < SCALE; j++)
        for (int k = 0; k < SCALE; k++)
          pixels[p + j * stride + k] = colors[w.cells[i]];
    }
}

int main(void) {
  App app = auto App.open(
    title: "Life", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  cui_color *pixels = xcalloc(CAPACITY * SCALE * SCALE, sizeof *pixels);
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false;
  int index = 0, generation = 0;
  bool wrap = true;
  List names = %("P8" "Glider" "R-pentomino" "12 gliders" "Glider gun");
  int population = 0;
  chrome_colors();
  chrome_generations = true;
  chrome_rate(15, 15, 1);
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Life patterns") {
          if (chrome_reset) {
            zoom_controls = false;
            index = 0;
            wrap = true;
            reset = true;
          }
          if (ui.select("pattern", names, index, width: fill, label: "Pattern")) reset = true;
          if (ui.checkbox("Wrap edges", wrap)) reset = true;
          ui.checkbox("Show zoom controls", zoom_controls);
        }
        chrome_more(ui, running, step, reset, "Three neighbors bring a cell to life. Two or three keep it alive. Try a glider with Wrap off.");
      }
      int steps = chrome_steps(ui, running, step);
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * chrome_bar_height);
      if (reset || !image) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int area = index == 0 ? 2900 : 7000;
        int width = sqrt(area * aspect);
        world.seed(width, area / width, patterns[index], wrap);
        generation = 0;
      }
      else if (steps) {
        world.step(wrap);
        generation++;
      }
      if (reset || !image || steps) {
        population = 0;
        for (int i = 0; i < world.width * world.height; i++) population += world.cells[i];
      }
      // Rotate the image without changing the simulation.
      bool rotate = (w < h) != (world.width < world.height);
      if (reset || rotate != rotated) {
        rotated = rotate;
        if (image) ui.image_destroy(image);
        image = 0;
        view = (cui_image_view){0};
      }
      int cols = SCALE * (rotate ? world.height : world.width);
      int rows = SCALE * (rotate ? world.width : world.height);
      if (!image || steps || chrome_recolor) {
        paint(world, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, chrome_width < 500 ? String.format("Gen %d", generation)
        : String.format("Gen %d   %d alive", generation, population));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
