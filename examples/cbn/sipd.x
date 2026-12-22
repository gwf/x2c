// Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/sipd.c
import "x2cui" with App, Ui;
module { "chrome.x" }
#include <math.h>
#include <string.h>

enum { ALL_C, TIT_FOR_TAT, RANDOM, PAVLOV, ALL_D, STRATEGIES };
enum { CAPACITY = 6400 };
typedef struct { int strategy, next, moves, score; } Player;
typedef struct {
  int width, height;
  Player players[CAPACITY];
  unsigned stream;
  int counts[STRATEGIES], scores[STRATEGIES];
} World;

// Repeat the same random stream on reset, in the browser and natively.
static inline unsigned draw(unsigned &seed) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static inline double sample(unsigned &seed) => draw(seed) / 2147483648.0;

// Cooperate = 0, defect = 1. A noisy action becomes the remembered move.
static int action(
  int strategy, int me, int them, double noise, unsigned &seed) {
  if (noise > 0 && sample(seed) < noise) return draw(seed) % 2;
  switch (strategy) {
    case ALL_C: return 0;
    case TIT_FOR_TAT: return them;
    case RANDOM: return sample(seed) >= 0.5;
    case PAVLOV: return them ? !me : me;
    default: return 1;
  }
}

// Each pair meets once per round. Each player remembers a separate
// move for each neighbor, so only the two bits for this pair change.
static void play(
  Player &a, Player &b, int d, double noise, unsigned &seed) {
  static int pay[2][2] = {{3, 0}, {5, 1}};
  int mask = 1 << d, opposite = 1 << (d + 4);
  int prev = (a.moves & mask) != 0, other = (b.moves & opposite) != 0;
  int x = action(a.strategy, prev, other, noise, seed);
  int y = action(b.strategy, other, prev, noise, seed);
  a.score += pay[x][y];
  b.score += pay[y][x];
  a.moves = x ? a.moves | mask : a.moves & ~mask;
  b.moves = y ? b.moves | opposite : b.moves & ~opposite;
}

static int World.at(const World &w, int x, int y) =>
  ((y + w.height) % w.height) * w.width + (x + w.width) % w.width;

// Copy the best strategy in a 3 by 3 neighborhood. In a tie, keep
// the current strategy if any of the winners uses it.
static int World.best(const World &w, int x, int y) {
  int current = w.players[y * w.width + x].strategy;
  int best = -1, winner = current;
  for (int dx = -1; dx <= 1; dx++)
    for (int dy = -1; dy <= 1; dy++) {
      Player p = w.players[w.at(x + dx, y + dy)];
      if (p.score > best || (p.score == best && p.strategy == current)) {
        best = p.score;
        winner = p.strategy;
      }
    }
  return winner;
}

static void World.step(World &w, int rounds, double noise, double mutation) {
  static int dx[] = {-1, -1, 0, 1}, dy[] = {0, 1, 1, 1};
  for (int i = 0; i < w.width * w.height; i++)
    w.players[i].moves = w.players[i].score = 0;
  for (int r = 0; r < rounds; r++)
    for (int x = 0; x < w.width; x++)
      for (int y = 0; y < w.height; y++)
        for (int d = 0; d < 4; d++) {
          int i = y * w.width + x, j = w.at(x + dx[d], y + dy[d]);
          play(w.players[i], w.players[j], d, noise, w.stream);
        }

  memset(w.counts, 0, sizeof w.counts);
  memset(w.scores, 0, sizeof w.scores);
  for (int y = 0; y < w.height; y++)
    for (int x = 0; x < w.width; x++) {
      Player *p = &w.players[y * w.width + x];
      w.counts[p.strategy]++;
      w.scores[p.strategy] += p.score;
      p.next = mutation && sample(w.stream) <= mutation
        ? draw(w.stream) % STRATEGIES : w.best(x, y);
    }
  for (int i = 0; i < w.width * w.height; i++)
    w.players[i].strategy = w.players[i].next;
}

static void World.seed(World &w, int width, int height) {
  static int order[] = {ALL_C, ALL_D, TIT_FOR_TAT, RANDOM, PAVLOV};
  w.width = width;
  w.height = height;
  w.stream = 73;
  memset(w.counts, 0, sizeof w.counts);
  for (int x = 0; x < width; x++)
    for (int y = 0; y < height; y++) {
      int index = sample(w.stream) * STRATEGIES;
      w.players[y * width + x].strategy = order[index];
    }
}

static cui_color colors[] = {
  {66, 223, 220, 255}, {70, 125, 246, 255}, {196, 105, 235, 255},
  {254, 202, 85, 255}, {228, 54, 92, 255}
};

// Enlarge the cells before filtering to keep their edges sharp.
enum { SCALE = 5 };

static void paint(
  const World &w, bool rotate, cui_color *pixels) {
  int width = w.width, height = w.height;
  int stride = SCALE * (rotate ? height : width);
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      int i = y * width + x;
      int row = rotate ? x : y, col = rotate ? height - 1 - y : x;
      int p = SCALE * (row * stride + col);
      for (int j = 0; j < SCALE; j++)
        for (int k = 0; k < SCALE; k++)
          pixels[p + j * stride + k] = colors[w.players[i].strategy];
    }
}

int main(void) {
  App app = auto App.open(
    title: "Spatial Prisoner's Dilemma", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static World world;
  cui_color *pixels = xcalloc(CAPACITY * SCALE * SCALE, sizeof *pixels);
  cui_image_view view = {0};
  cui_texture image = 0;
  bool running = true, rotated = false;
  double rounds = 5, noise = 0, mutation = 0;
  int last = 0;
  int generation = 0;
  chrome_rate(8, 8, 1);
  bool zoom_controls = false;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Contests") {
          if (chrome_reset) {
            zoom_controls = false;
            rounds = 5;
            noise = mutation = 0;
          }
          chrome_scrub(ui, "Rounds", rounds, 1, 8, 1, 0);
          chrome_scrub(ui, "Noise", noise, 0, 1, 0.01, 2);
          chrome_scrub(ui, "Mutation", mutation, 0, 1, 0.01, 2);
          if (last) {
            List names = %("All C" "Tit for tat" "Random" "Pavlov" "All D");
            ui.separator();
            ui.label("Players and mean score");
            for (int i = 0; i < STRATEGIES; i++) {
              int n = world.counts[i];
              double mean = n ? world.scores[i] / (8.0 * last * n) : 0;
              ui.row (width: fill, gap: 6, align: center) {
                ui.box (width: 12, height: 12, radius: 3, bg: colors[i]) {}
                ui.text(names[i]);
                ui.spacer();
                ui.text(String.format("%d   %.2f", n, mean), font: mono);
              }
            }
          }
          ui.checkbox("Show zoom controls", zoom_controls);
        }
        chrome_more(ui, running, step, reset, "Players copy a winning neighbor. Raise noise and watch the territories shift. See scores in Parameters.");
      }
      int steps = chrome_steps(ui, running, step);
      cui_vec2 screen = ui.viewport_size();
      double w = fmax(1, screen.x), h = fmax(1, screen.y - 2 * chrome_bar_height);
      if (reset || !image) {
        double aspect = fmin(3, fmax(1.0 / 3, w / h));
        int width = sqrt(CAPACITY * aspect);
        generation = 0;
        world.seed(width, CAPACITY / width);
        last = 0;
      }
      else if (steps) {
        generation += steps;
        world.step(rounds, noise, mutation);
        last = rounds;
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
      if (!image || steps) {
        paint(world, rotate, pixels);
        if (!image) image = ui.image_create(cols, rows, pixels);
        else cui_image_update(ui, image, 0, 0, cols, rows, pixels, 0);
      }
      ui.image_viewer(
        "world", image, cols, rows, view, width: fill, height: fill,
        no_toolbar: !zoom_controls);
      chrome_footer(ui, String.format("Generation %d", generation));
    }
  }
  if (image) ui.image_destroy(image);
  return 0;
}
