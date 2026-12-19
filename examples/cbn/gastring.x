// Breed a sentence. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/gastring.c
import "x2cui" with App, Ui, TextField;
#include "random.x"
#include <math.h>

enum { LENGTH = 40, LIMIT = 500 };
typedef struct { char gene[LENGTH]; } DNA;
typedef struct {
  DNA pool[LIMIT];
  double score[LIMIT], chance[LIMIT], average;
  int size, generation, best;
  Random rng;
  String target;
  int length;
  double base, history[60][LENGTH];
} Population;

// A single extra match multiplies the chance of reproducing by base.
static int matches(Population &p, DNA d) {
  int correct = 0;
  for (int i = 0; i < p.length; i++) correct += d.gene[i] == p.target[i];
  return correct;
}

static void Population.evaluate(Population &p) {
  p.best = 0;
  p.average = 0;
  for (int i = 0; i < p.size; i++) {
    p.score[i] = matches(p, p.pool[i]);
    p.average += p.score[i];
    if (p.score[i] > p.score[p.best]) p.best = i;
  }
  p.average /= p.size;
  double total = 0;
  for (int i = 0; i < p.size; i++) {
    p.chance[i] = pow(p.base, p.score[i] - p.length);
    total += p.chance[i];
  }
  for (int i = 0; i < p.size; i++) p.chance[i] /= total;

  // Record the fraction correct at each position, one row per generation.
  for (int j = 0; j < p.length; j++) {
    int n = 0;
    for (int i = 0; i < p.size; i++) n += p.pool[i].gene[j] == p.target[j];
    p.history[p.generation % 60][j] = n / (double)p.size;
  }
}

static char letter(Random &rng) =>
  "abcdefghijklmnopqrstuvwxyz "[rng.below(27)];

static void Population.reset(Population &p, int size) {
  p.rng = Random.new(0);
  p.size = size + size % 2;
  p.generation = 0;
  p.length = p.target.len();
  for (int i = 0; i < p.size; i++)
    for (int j = 0; j < p.length; j++) p.pool[i].gene[j] = letter(p.rng);
  p.evaluate();
}

// Roulette selection. A parent can be chosen more than once.
static DNA Population.pick(Population &p) {
  double draw = p.rng.double(), sum = 0;
  for (int i = 0; i < p.size; i++) {
    sum += p.chance[i];
    if (draw <= sum) return p.pool[i];
  }
  return p.pool[p.size - 1];
}

static void Population.step(Population &p, double crossover, double mutation) {
  DNA children[LIMIT];
  for (int i = 0; i < p.size; i += 2) {
    DNA a = p.pick(), b = p.pick();
    // Trade the tails, then mutate both children independently.
    if (p.rng.double() < crossover) {
      int cut = 1 + p.rng.below(p.length - 1);
      for (int j = cut; j < p.length; j++) {
        char held = a.gene[j];
        a.gene[j] = b.gene[j];
        b.gene[j] = held;
      }
    }
    for (int j = 0; j < p.length; j++) {
      if (p.rng.double() < mutation) a.gene[j] = letter(p.rng);
      if (p.rng.double() < mutation) b.gene[j] = letter(p.rng);
    }
    children[i] = a;
    children[i + 1] = b;
  }
  for (int i = 0; i < p.size; i++) p.pool[i] = children[i];
  p.generation++;
  p.evaluate();
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Population *p = *(Population **)data;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){8, 17, 32, 255});
  int rows = p.generation < 60 ? p.generation + 1 : 60;
  double dx = area.w / p.length, dy = area.h / rows;
  for (int i = 0; i < rows; i++) {
    int slot = (p.generation + 1 - rows + i) % 60;
    for (int j = 0; j < p.length; j++) {
      double t = p.history[slot][j];
      cui_color color = {
        12 + 235 * t * t, 32 + 205 * t, 63 + 155 * sin(3 * t), 255
      };
      ui.draw_rect(
        (cui_rect){area.x + dx * j, area.y + dy * i, dx - 1, dy + 0.5},
        (cui_corners){0}, color);
    }
  }
}

static bool valid(String text) {
  if (text.len() < 2 || text.len() > LENGTH) return false;
  foreach (int c in text)
    if (c != ' ' && (c < 'a' || c > 'z')) return false;
  return true;
}

int main(void) {
  App app = auto App.open(
    title: "Breed a sentence", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {.base = 2};
  Population *display = &p;
  double count = 500, crossover = 0.75, mutation = 0.01, due = 0;
  bool running = true, options = false, solved = false;
  p.target = "furious green ideas sweat profusely";
  TextField field = TextField.of(p.target, LENGTH + 1);
  while (app.frame()) {
    bool step, reset;
    ui.column (width: fill, height: fill, pad_x: 6, gap: 3) {
      ui.row (width: fill, pad_y: 4, gap: 2, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg) || !p.size;
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      if (options) {
        ui.row (align: center, gap: 4, width: fill) {
          ui.input("target", field, width: fill);
          String goal = field.text().lower();
          if (ui.button("Apply", disabled: !valid(goal))) {
            p.target = goal;
            reset = true;
          }
        }
        ui.text("Use 2-40 letters or spaces.", size: 12);
        ui.row (width: fill, gap: 4, wrap: true) {
          if (ui.number(
            "n", count, 2, LIMIT, label: "Population", step: 2, width: 144))
            reset = true;
          ui.number(
            "cross", crossover, 0, 1, label: "Crossover", width: 144,
            step: 0.05, decimals: 2);
          ui.number(
            "mut", mutation, 0, 1, label: "Mutation", width: 144,
            step: 0.01, decimals: 2);
        }
      }
      if (reset) {
        p.reset(count);
        solved = false;
      } else if (step || (running && ui.time() >= due)) {
        p.step(crossover, mutation);
        if (!solved && p.score[p.best] == p.length) {
          solved = true;
          running = false;
        }
      }
      if (reset || ui.time() >= due) due = ui.time() + 1.0 / 6;

      // CUI copies each label. Reclaim the temporary strings every frame.
      Pool.open();
      defer Pool.close();
      char best[LENGTH + 1] = {0};
      for (int i = 0; i < p.length; i++) best[i] = p.pool[p.best].gene[i];
      ui.textf("Gen %d    Best %.1f%%    Mean %.1f%%", p.generation,
        100 * p.score[p.best] / p.length, 100 * p.average / p.length);
      ui.text(p.target, font: mono, size: 12);
      ui.text(String.new(best), font: mono, size: 12, color: success);
      ui.text(solved && !running && p.score[p.best] == p.length
        ? "Exact match! Play to keep evolving."
        : "Gold means most strings match here.", size: 12);
      ui.canvas("population", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  return 0;
}
