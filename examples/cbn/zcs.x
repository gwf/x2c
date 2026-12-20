// ZCS Woods. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/zcs.c
import "x2cui" with App, Ui;
#include <math.h>
#include <string.h>
module { "chrome.x" }

// A classifier predicts an action for a pattern of sensors. # matches
// either bit. Strength measures how much credit the rule has earned.
enum { BITS = 16, SIZE = 400, WINDOW = 50, TRIALS = 5000 };
typedef struct {
  char condition[BITS + 1], action[4];
  double strength;
} Rule;
static Rule rules[SIZE];

// Store indices. Breeding can replace a rule in yesterday's action set.
typedef struct { int id[SIZE + 1], count; } Set;
static Set previous;
static unsigned seed;
static int trial, moves, recent[WINDOW], total;
static double average;

static unsigned draw(void) {
  seed = 1664525 * seed + 1013904223;
  return (seed >> 1) ^ (seed >> 16);
}

static double sample(void) => draw() / 2147483648.0;

// The original periodic terrains from woods1.txt and woods7.txt.
static const char *woods[] = {
  "....." ".OOF." ".OOO." ".OOO." ".....",
  "...........O.........................OO.........O........."
  ".OFO.......F........F.........O.......F.........FO........"
  "...........O........OO.......F............................"
  "............................O......O.........F......O....."
  "...F.......OFO........OFO..........F.........OO......F...."
  "...OO..............................O..................O..."
  "..........OO.......O........OO....................O......."
  ".OFO.......F.......OF........F.........OFO........F......."
  "..................................................O......."
  "...OO.......O.................O........OO.......O........."
  "...F.......F.......O.........FO........F........OF....OFO."
  "...........O.......OF....................................."
  "..O......................O............O......O.......O...."
  "..F.......F...............F..........FO.......F......OF..."
  "..O.......OO...............O...................O.........."
  ".....................O.....................O.............."
  "...F........OFO......F..........F.........F......OF......."
  "...OO................O..........OO.......O.......O........"
};
static int x, y, width, height, terrain;
static const char *world;

static void restart(void) {
  do {
    y = draw() % height;
    x = draw() % width;
  } while (world[y * width + x] != '.');
}

// Read clockwise from north. Empty, rock and food encode as 00, 10 and 11.
static int dx[] = {0, 1, 1, 1, 0, -1, -1, -1};
static int dy[] = {-1, -1, 0, 1, 1, 1, 0, -1};

static void sense(char *bits) {
  for (int i = 0; i < 8; i++) {
    int col = (x + dx[i] + width) % width;
    int row = (y + dy[i] + height) % height;
    char cell = world[row * width + col];
    bits[2 * i] = '0' + (cell != '.');
    bits[2 * i + 1] = '0' + (cell == 'F');
  }
}

static int move(const char *action) {
  int i = 0;
  for (int j = 0; j < 3; j++) i = 2 * i + action[j] - '0';
  int col = (x + dx[i] + width) % width;
  int row = (y + dy[i] + height) % height;
  char cell = world[row * width + col];
  if (cell == 'O') return 0;
  x = col;
  y = row;
  return cell == 'F' ? 1000 : 0;
}

static void reset(void) {
  trial = moves = total = previous.count = 0;
  average = 0;
  seed = 0;
  world = woods[terrain];
  width = terrain ? 58 : 5;
  height = terrain ? 18 : 5;
  restart();
  for (int i = 0; i < SIZE; i++) {
    rules[i].strength = 20;
    for (int j = 0; j < BITS; j++) rules[i].condition[j] = "01#"[draw() % 3];
    for (int j = 0; j < 3; j++) rules[i].action[j] = '0' + draw() % 2;
  }
}

static bool matches(const Rule &rule, const char *bits) {
  for (int j = 0; j < BITS; j++)
    if (rule.condition[j] != '#' && rule.condition[j] != bits[j])
      return false;
  return true;
}

// Strong rules are likely parents. Weak rules are likely replacements.
static int pick(bool weak, int skip) {
  double sum = 0, weight[SIZE];
  for (int i = 0; i < SIZE; i++) {
    if (i == skip) continue;
    double s = rules[i].strength;
    weight[i] = weak ? 1 / fmax(s, 1e-100) : s;
    sum += weight[i];
  }
  double target = sample(), running = 0;
  for (int i = 0; i < SIZE; i++) {
    if (i == skip) continue;
    running += weight[i] / sum;
    if (running >= target) return i;
  }
  return skip == SIZE - 1 ? 0 : SIZE - 1;
}

// Cover a new situation with a partly generalized rule.
static void cover(Set &matchers, const char *bits) {
  double sum = 0, mean = 0;
  for (int i = 0; i < SIZE; i++) mean += rules[i].strength;
  mean /= SIZE;
  for (int i = matchers.count - 1; i >= 0; i--)
    sum += rules[matchers.id[i]].strength;
  if (sum > 0.5 * mean) return;
  int id = pick(true, -1);
  Rule *r = &rules[id];
  for (int j = 0; j < BITS; j++)
    r.condition[j] = sample() < 0.33 ? '#' : bits[j];
  for (int j = 0; j < 3; j++) r.action[j] = '0' + draw() % 2;
  r.strength = mean;
  matchers.id[matchers.count++] = id;
}

// The C program pushes matches onto a list, so sample in reverse order.
static int choose(const Set &matchers) {
  double sum = 0, running = 0, target = sample();
  for (int i = matchers.count - 1; i >= 0; i--)
    sum += rules[matchers.id[i]].strength;
  for (int i = matchers.count - 1; i >= 0; i--) {
    int id = matchers.id[i];
    running += rules[id].strength / sum;
    if (running >= target) return id;
  }
  return matchers.id[matchers.count - 1];
}

// Pay for the action, share the reward, then pass credit back one turn.
static void learn(const Set &matchers, const Set &actors, int reward) {
  double held = 0;
  for (int i = 0; i < actors.count; i++) {
    Rule *r = &rules[actors.id[i]];
    held += 0.2 * r.strength;
    r.strength -= 0.2 * r.strength;
  }
  for (int i = 0; i < actors.count; i++)
    rules[actors.id[i]].strength += 0.2 * reward / actors.count;
  for (int i = 0; i < previous.count; i++)
    rules[previous.id[i]].strength += 0.71 * held / previous.count;
  for (int i = 0; i < matchers.count; i++) {
    Rule *r = &rules[matchers.id[i]];
    if (strcmp(r.action, rules[actors.id[0]].action))
      r.strength -= 0.1 * r.strength;
  }
}

static void cross(char *a, char *b, int n) {
  int end = 1 + draw() % n;
  for (int i = 0; i < end; i++) {
    char t = a[i];
    a[i] = b[i];
    b[i] = t;
  }
}

static void breed(void) {
  int i = pick(false, -1), j = pick(false, i);
  int p = pick(true, -1), q = pick(true, p);
  Rule *a = &rules[p], *b = &rules[q];
  rules[i].strength /= 2;
  *a = rules[i];
  rules[j].strength /= 2;
  *b = rules[j];
  if (sample() < 0.5) {
    if (draw() % (BITS + 3) < BITS) cross(a.condition, b.condition, BITS);
    else cross(a.action, b.action, 3);
    a.strength = b.strength = (a.strength + b.strength) / 2;
  }
  for (int k = 0; k < BITS; k++) {
    if (sample() < 0.002) a.condition[k] = "01#"[draw() % 3];
    if (sample() < 0.002) b.condition[k] = "01#"[draw() % 3];
  }
  for (int k = 0; k < 3; k++) {
    if (sample() < 0.002) a.action[k] = '0' + draw() % 2;
    if (sample() < 0.002) b.action[k] = '0' + draw() % 2;
  }
}

// One decision per call. A trial can take arbitrarily many decisions.
static void step(void) {
  char bits[BITS];
  sense(bits);
  Set matchers = {0}, actors = {0};
  for (int i = 0; i < SIZE; i++)
    if (matches(rules[i], bits)) matchers.id[matchers.count++] = i;
  cover(matchers, bits);
  Rule *chosen = &rules[choose(matchers)];
  for (int i = 0; i < matchers.count; i++) {
    int id = matchers.id[i];
    if (!strcmp(chosen.action, rules[id].action))
      actors.id[actors.count++] = id;
  }
  int reward = move(chosen.action);
  learn(matchers, actors, reward);
  if (sample() < 0.25) breed();
  previous = actors;
  moves++;
  total++;
  if (!reward) return;

  recent[trial++ % WINDOW] = moves;
  int n = trial < WINDOW ? trial : WINDOW;
  average = 0;
  for (int i = 0; i < n; i++) average += recent[i];
  average /= n;
  moves = previous.count = 0;
  restart();
}


// Scale the board and the last 50 trial lengths independently.
static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){9, 20, 30, 255});
  double unit = fmin(area.w / width, area.h * 0.73 / height);
  double top = area.y + (area.h * 0.75 - unit * height) / 2;
  double start = area.x + (area.w - unit * width) / 2;
  for (int row = 0; row < height; row++) {
    for (int col = 0; col < width; col++) {
      char item = world[row * width + col];
      double a = start + unit * col, b = top + unit * row;
      cui_color tile = item == 'O' ? (cui_color){89, 108, 133, 255}
                                  : (cui_color){24, 45, 60, 255};
      ui.draw_rect((cui_rect){a, b, unit - 1, unit - 1},
                   (cui_corners){0}, tile);
      cui_vec2 center = {a + unit / 2, b + unit / 2};
      if (item == 'F')
        ui.draw_circle(center, unit * 0.46, (cui_color){66, 221, 162, 255});
      if (col == x && row == y)
        ui.draw_circle(center, unit * 0.31, (cui_color){255, 184, 65, 255});
    }
  }
  int peak = 1;
  for (int i = 0; i < WINDOW && i < trial; i++)
    if (recent[i] > peak) peak = recent[i];
  double bar = area.w / WINDOW;
  for (int i = 0; i < WINDOW && i < trial; i++) {
    double h = area.h * 0.22 * recent[(trial - i - 1) % WINDOW] / peak;
    double a = area.x + area.w - (i + 1) * bar;
    ui.draw_rect((cui_rect){a, area.y + area.h - h, bar - 1, h},
                 (cui_corners){0}, (cui_color){66, 190, 213, 255});
  }
}

// Inspect the learned rules without changing the order used for sampling.
static int order[SIZE];

static void rank(void) {
  for (int i = 0; i < SIZE; i++) {
    int j = i;
    while (j && rules[order[j - 1]].strength < rules[i].strength) {
      order[j] = order[j - 1];
      j--;
    }
    order[j] = i;
  }
}

int main(void) {
  App app = auto App.open(
    title: "ZCS Woods", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  bool running = true, fast = false, inspect = false;
  bool large = false;
  reset();
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool single, again;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_transport(ui, running, single, again);
        if (chrome_action(ui, inspect ? CUI_ICON_GRID_3X3 : CUI_ICON_LIST,
                          inspect ? "Board" : "Rules")) {
          inspect = !inspect;
          running = false;
          if (inspect) rank();
        }
        chrome_panel(ui, "Training") {
          if (chrome_reset) {
            fast = false;
            if (large) {
              large = false;
              terrain = 0;
              again = true;
            }
          }
          ui.checkbox("Fast (32 moves per frame)", fast);
          if (ui.checkbox("Woods 7", large)) {
            terrain = large;
            again = true;
          }
        }
        chrome_help(ui, "The orange agent learns to reach green food. Bars show moves "
                         "per trial. Inspect Rules to see which have earned the most credit.");
      }
      if (running || single || again) inspect = false;
      if (again || (trial == TRIALS && (single || running))) reset();
      else if (single || running) {
        int count = fast && !single ? 32 : 1;
        while (count-- && trial < TRIALS) step();
        if (trial == TRIALS) running = false;
      }
      if (inspect) {
        ui.box (width: fill, pad_x: 6, pad_y: 4)
          ui.text("Condition    /    Action    /    Strength", size: 12, color: text_secondary);
        ui.scroll (id: "rules", height: fill, width: fill, gap: 4, pad: 6) {
          for (int i = 0; i < SIZE; i++) {
            Rule *r = &rules[order[i]];
            ui.text(String.format("%s   %s   %.3f", r.condition, r.action, r.strength),
                    font: mono, size: 12);
          }
        }
      }
      else {
        ui.box (width: fill, pad_x: 6, pad_y: 4)
          ui.text(String.format("Trial %d/%d    Moves %d", trial, TRIALS, moves),
                  size: 12, color: text_secondary);
        ui.canvas("world", fill, fill, paint, NULL, 0);
      }
      chrome_footer(ui, String.format("Mean moves    Last 50 %.1f    All %.1f",
                                     average, trial ? (double)(total - moves) / trial : 0));
    }
    if (running) ui.request_redraw();
  }
  return 0;
}
