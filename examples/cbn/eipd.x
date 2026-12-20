// Strategy ecology. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/eipd.c
import "x2cui" with App, Ui;
module { "chrome.x" }
#include "random.x"
#include <math.h>

enum { ALLC, TFT, RANDOM, PAVLOV, ALLD, N, HISTORY = 180 };

typedef struct {
  double share[N], history[HISTORY][N];
  int generation;
  Random rng;
  double rounds, noise, cooperation;
} Population;

// Cooperate (0) or defect (1) given the last two moves.
static int Population.move(Population &p, int strategy, int them, int me) {
  if (p.noise > 0 && p.rng.double() < p.noise) return p.rng.double() >= 0.5;
  switch (strategy) {
    case ALLC: return 0;
    case TFT: return them;
    case RANDOM: return p.rng.double() >= p.cooperation;
    case PAVLOV: return them ? !me : me;
    default: return 1;
  }
}

static void Population.record(Population &p) {
  for (int i = 0; i < N; i++)
    p.history[p.generation % HISTORY][i] = p.share[i];
}

static void Population.reset(Population &p) {
  p.rng = Random.new(0);
  p.generation = 0;
  for (int i = 0; i < N; i++) p.share[i] = 1.0 / N;
  p.record();
}

// Try changing the reward for mutual cooperation from 3 to 4.
static void Population.step(Population &p) {
  static int payoff[2][2] = {{3, 0}, {5, 1}};
  double score[N] = {0};
  for (int i = 0; i < N; i++) {
    if (!p.share[i]) continue;
    for (int j = 0; j < N; j++) {
      int me = 0, them = 0, sum = 0;
      for (int k = 0; k < (int)p.rounds; k++) {
        int a = p.move(i, them, me), b = p.move(j, me, them);
        sum += payoff[a][b];
        me = a;
        them = b;
      }
      score[i] += sum * p.share[j];
    }
  }

  double total = 0;
  for (int i = 0; i < N; i++) {
    p.share[i] *= score[i];
    total += p.share[i];
  }
  for (int i = 0; i < N; i++) p.share[i] /= total;
  p.generation++;
  p.record();
}

static cui_color colors[N] = {
  {57, 218, 242, 255}, {133, 228, 145, 255}, {243, 198, 89, 255},
  {193, 147, 250, 255}, {255, 110, 121, 255}
};

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Population *p = *(Population **)data;
  double h = area.h - 48;
  String names[N] = {
    "Always C", "Tit for tat", "Random", "Pavlov", "Always D"
  };
  for (int i = 0; i < N; i++) {
    float x = area.x + i % 2 * area.w / 2, y = area.y + i / 2 * 16;
    ui.draw_text(mono, 12, (cui_vec2){x, y}, colors[i], names[i], -1);
    int percent = round(100 * p.share[i]);
    ui.draw_text(mono, 12, (cui_vec2){x + 88, y}, colors[i], %"$percent%", -1);
  }
  if (h < 1) return;
  int count = p.generation < HISTORY ? p.generation + 1 : HISTORY;
  double dx = area.w / count;
  for (int j = 0; j < count; j++) {
    int slot = (p.generation + 1 - count + j) % HISTORY;
    double y = area.y + 48;
    for (int i = 0; i < N; i++) {
      double size = h * p.history[slot][i];
      if (size > 0) ui.draw_rect(
        (cui_rect){area.x + dx * j, y, dx + 0.5, size},
        (cui_corners){0}, colors[i]);
      y += size;
    }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Strategy ecology", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Population p = {.rounds = 10, .cooperation = 0.5};
  Population *display = &p;
  bool running = true;
  p.reset();
  chrome_rate(5, 5, 1);
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    bool step, reset;
    ui.column (width: fill, height: fill, gap: 0) {
      chrome_bar(ui) {
        chrome_play(ui, running, step, reset);
        chrome_panel(ui, "Strategy ecology") {
          if (chrome_reset) {
            p.rounds = 10;
            p.noise = 0;
            p.cooperation = 0.5;
          }
          chrome_scrub(ui, "Rounds", p.rounds, 1, 100, 1, 0);
          chrome_scrub(ui, "Noise", p.noise, 0, 1, 0.01, 2);
          chrome_scrub(ui, "Random C", p.cooperation, 0, 1, 0.05, 2);
        }
        chrome_more(ui, running, step, reset, "C means cooperate, D means defect. Each band tracks a strategy over time. Try fewer rounds.");
      }
      int steps = chrome_steps(ui, running, step);
      if (reset) p.reset();
      else if (steps) p.step();
      ui.box (width: fill, height: fill, pad: 6)
        ui.canvas("history", fill, fill, paint, &display, sizeof display);
      chrome_footer(ui, String.format("Step %d   Population shares", p.generation));
    }
  }
  return 0;
}
