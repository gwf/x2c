// Backpropagation. Gary William Flake, The Computational Beauty of Nature.
// https://github.com/gwf/CBofN/blob/master/src/mlp.c
import "x2cui" with App, Ui;
#include "random.x"
#include <math.h>

enum { XOR, LOGISTIC, HENON, COMPRESS, HIDDEN = 8 };

typedef struct { double x[7], target[7], prediction[7]; } Pattern;
typedef struct { double value, delta; } Weight;

typedef struct {
  Pattern data[500];
  int task, count, inputs, outputs, hidden, updates;
  double rate, momentum, rms;
  bool linear;
  Random rng;
  Weight u[HIDDEN][7], a[HIDDEN], v[7][HIDDEN], b[7];
  double z[HIDDEN];
} Network;

static double sigmoid(double x) => 1 / (1 + exp(-x));

// Hidden layer z = sigmoid(Ux + a). Output y = Vz + b, optionally
// squashed into the interval (0, 1).
static void Network.predict(Network &n, Pattern &p) {
  for (int i = 0; i < n.hidden; i++) {
    double sum = n.a[i].value;
    for (int j = 0; j < n.inputs; j++) sum += n.u[i][j].value * p.x[j];
    n.z[i] = sigmoid(sum);
  }
  for (int i = 0; i < n.outputs; i++) {
    double sum = n.b[i].value;
    for (int j = 0; j < n.hidden; j++) sum += n.v[i][j].value * n.z[j];
    p.prediction[i] = n.linear ? sum : sigmoid(sum);
  }
}

static void Weight.adjust(Weight &w, double gradient, Network &n) {
  w.delta = n.momentum * w.delta - n.rate * gradient;
  w.value += w.delta;
}

// Backpropagate the error through both layers for one random example.
static void Network.train(Network &n, Pattern &p) {
  n.predict(p);
  double gy[7];
  for (int i = 0; i < n.outputs; i++) {
    double y = p.prediction[i];
    gy[i] = y - p.target[i];
    if (!n.linear) gy[i] *= y * (1 - y);
  }
  // Compute all hidden gradients before changing the output weights.
  for (int i = 0; i < n.hidden; i++) {
    double gradient = 0;
    for (int j = 0; j < n.outputs; j++)
      gradient += gy[j] * n.v[j][i].value;
    gradient *= n.z[i] * (1 - n.z[i]);
    n.a[i].adjust(gradient, n);
    for (int j = 0; j < n.inputs; j++)
      n.u[i][j].adjust(gradient * p.x[j], n);
  }
  for (int i = 0; i < n.outputs; i++) {
    n.b[i].adjust(gy[i], n);
    for (int j = 0; j < n.hidden; j++) n.v[i][j].adjust(gy[i] * n.z[j], n);
  }
  n.updates++;
}

static void Network.measure(Network &n) {
  double total = 0;
  for (int k = 0; k < n.count; k++) {
    n.predict(n.data[k]);
    double sum = 0;
    for (int j = 0; j < n.outputs; j++) {
      double error = n.data[k].prediction[j] - n.data[k].target[j];
      sum += error * error;
    }
    total += sum / n.outputs;
  }
  n.rms = sqrt(total / n.count);
}

static Weight initial(Random &rng) => (Weight){0.1 * (2 * rng.double() - 1)};

static void Network.reset(Network &n) {
  n.rng = Random.new(0);
  n.updates = 0;
  for (int i = 0; i < n.hidden; i++) n.a[i] = initial(n.rng);
  for (int i = 0; i < n.outputs; i++) n.b[i] = initial(n.rng);
  for (int i = 0; i < n.hidden; i++)
    for (int j = 0; j < n.inputs; j++) n.u[i][j] = initial(n.rng);
  for (int i = 0; i < n.outputs; i++)
    for (int j = 0; j < n.hidden; j++) n.v[i][j] = initial(n.rng);
  n.measure();
}

// The original data sets use four different network shapes.
static void Network.samples(Network &n) {
  n.linear = n.task == HENON || n.task == LOGISTIC;
  n.rate = n.task == HENON ? 0.05 : n.task == LOGISTIC ? 0.1 : 0.25;
  n.hidden = n.task == HENON ? 8 : n.task == LOGISTIC ? 4 : 2;
  n.inputs = n.task == COMPRESS ? 7 : n.task == LOGISTIC ? 1 : 2;
  n.outputs = n.task == COMPRESS ? 7 : 1;
  if (n.task == XOR) {
    n.count = 4;
    for (int i = 0; i < n.count; i++) {
      n.data[i].x[0] = i / 2;
      n.data[i].x[1] = i % 2;
      n.data[i].target[0] = (i / 2) ^ (i % 2);
    }
  } else if (n.task == COMPRESS) {
    // In compress.dat the first bit is independent noise on each side.
    n.count = 16;
    for (int i = 0; i < n.count; i++) {
      n.data[i].x[0] = i / 8;
      n.data[i].target[0] = i / 4 % 2;
      for (int j = 1; j < 7; j++) {
        int bit = j == 1 + i % 4 || j == 5;
        n.data[i].x[j] = n.data[i].target[j] = bit;
      }
    }
  } else n.series();
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Network *n = *(Network **)data;
  cui_color gold = {255, 188, 73, 255}, blue = {46, 203, 239, 255};
  ui.draw_rect(area, (cui_corners){0}, (cui_color){7, 19, 33, 255});
  double w = area.w - 20, h = area.h - 20;
  if (h < 30 || w < 20) return;
  double x = area.x + 10, y = area.y + 10;
  if (n.task == XOR) {
    String labels[4] = {"0 xor 0", "0 xor 1", "1 xor 0", "1 xor 1"};
    h -= 20;
    double dx = w / 4;
    for (int i = 0; i < 4; i++) {
      double left = x + i * dx, height = n.data[i].prediction[0] * h;
      double goal = y + (1 - n.data[i].target[0]) * h;
      ui.draw_rect((cui_rect){left + 8, y + h - height, dx - 16, height},
        (cui_corners){0}, blue);
      ui.draw_line((cui_vec2){left + 4, goal},
        (cui_vec2){left + dx - 4, goal}, 3, gold);
      ui.draw_text(mono, 12, (cui_vec2){left + dx / 2 - 25, y + h + 6},
        (cui_color){255, 255, 255, 255}, labels[i], -1);
    }
  } else if (n.task == COMPRESS) {
    double dx = w / 7, dy = h / 16;
    for (int j = 0; j < n.outputs; j++) {
      ui.draw_rect((cui_rect){x + j * dx + 1, y, dx - 2, h},
        (cui_corners){0}, (cui_color){14, 40, 61, 255});
      for (int i = 0; i < n.count; i++) {
        double left = x + j * dx + 7, top = y + i * dy;
        double pred = left + n.data[i].prediction[j] * (dx - 14);
        double goal = left + n.data[i].target[j] * (dx - 14);
        ui.draw_line((cui_vec2){goal, top}, (cui_vec2){goal, top + dy - 2},
          3, gold);
        ui.draw_circle((cui_vec2){pred, top + dy / 2}, fmin(4, dy / 3), blue);
      }
    }
  } else {
    // Plot next value against last input. The Henon map has a second lag.
    double lo = n.task == HENON ? -1.75 : 0;
    double range = n.task == HENON ? 3.5 : 1;
    for (int i = 0; i < n.count; i++) {
      double tx = (n.data[i].x[n.inputs - 1] - lo) / range;
      double goal = (n.data[i].target[0] - lo) / range;
      double pred = (n.data[i].prediction[0] - lo) / range;
      ui.draw_circle((cui_vec2){x + tx * w, y + (1 - goal) * h}, 3, gold);
      if (pred >= 0 && pred <= 1)
        ui.draw_circle((cui_vec2){x + tx * w, y + (1 - pred) * h}, 2, blue);
    }
  }
}

int main(void) {
  App app = auto App.open(
    title: "Backpropagation", min_width: 320, min_height: 240);
  Ui ui = app.ui();
  ui.set_theme(CUI_THEME_DARK);
  static Network n = {.momentum = 0.5};
  Network *display = &n;
  double hidden = 2, due = 0;
  bool running = true, options = false;
  n.samples();
  n.reset();
  while (app.frame()) {
    bool step, reset;
    ui.column (width: fill, height: fill, pad_x: 6, gap: 3) {
      ui.row (width: fill, pad_y: 4, gap: 2, align: center, wrap: true) {
        if (ui.button(
          running ? "Pause" : "Play", variant: primary, size: lg, width: 84))
          running = !running;
        step = ui.button("Step", size: lg);
        if (step) running = false;
        reset = ui.button("Reset", size: lg);
        if (ui.icon_button(
          settings, size: lg, selected: options, tooltip: "Settings"))
          options = !options;
      }
      ui.row (align: center, gap: 6) {
        if (ui.select(
          "data", %("XOR" "Logistic" "Henon" "Compress"),
          n.task, width: 112)) {
          n.samples();
          hidden = n.hidden;
          reset = true;
        }
        ui.textf("%d in, %d hidden, %d out", n.inputs, n.hidden, n.outputs);
      }
      if (options) {
        ui.row (width: fill, gap: 4, wrap: true) {
          if (ui.number(
            "hidden", hidden, 1, HIDDEN, label: "Hidden", width: 144)) {
            n.hidden = hidden;
            reset = true;
          }
          ui.number("rate", n.rate, 0.01, n.linear ? 0.15 : 0.5,
            label: "Rate", step: 0.01, decimals: 2, width: 144);
          ui.number("moment", n.momentum, 0, 0.9, label: "Momentum",
            step: 0.05, decimals: 2, width: 144);
        }
      }
      if (reset) n.reset();
      else if (step || (running && ui.time() >= due)) {
        int batch = step ? 1 : 128;
        for (int i = 0; i < batch; i++) n.train(n.data[n.rng.below(n.count)]);
        n.measure();
      }
      if (reset || ui.time() >= due) due = ui.time() + 1.0 / 24;
      // CUI copies each label. Reclaim the temporary strings every frame.
      Pool.open();
      defer Pool.close();
      ui.textf("%d updates    RMS error %.5f", n.updates, n.rms);
      ui.text(n.task == COMPRESS
        ? "Left is 0, right is 1. The first bit is noise."
        : n.linear ? "Next value vs. previous" : "Output for each pair",
        size: 12);
      ui.text("Gold = target    Blue = prediction", size: 12);
      ui.canvas("outputs", fill, fill, paint, &display, sizeof display);
    }
    if (running) ui.request_wakeup(due - ui.time());
  }
  return 0;
}

// Consecutive observations from data/logistic.dat and data/henon.dat.
// Store each observation once. Adjacent training rows overlap.
static void Network.series(Network &n) {
  static double logistic[101] = {
    0.12345, 0.43284, 0.981958, 0.0708646, 0.263371, 0.776027, 0.695236,
    0.847532, 0.516885, 0.99886, 0.00455666, 0.0181436, 0.0712576, 0.26472,
    0.778573, 0.689588, 0.856226, 0.492414, 0.99977, 0.000920662, 0.00367926,
    0.0146629, 0.0577915, 0.217807, 0.681468, 0.868278, 0.457486, 0.99277,
    0.0287104, 0.111545, 0.39641, 0.957076, 0.164326, 0.549291, 0.990281,
    0.0384963, 0.148057, 0.504545, 0.999917, 0.000330519, 0.00132164,
    0.00527958, 0.0210068, 0.0822621, 0.30198, 0.843153, 0.528985, 0.996639,
    0.013397, 0.05287, 0.200299, 0.640718, 0.920794, 0.291729, 0.826493,
    0.573609, 0.978327, 0.0848142, 0.310483, 0.856333, 0.492107, 0.999751,
    0.000996567, 0.00398229, 0.0158657, 0.0624561, 0.234221, 0.717447,
    0.810868, 0.613445, 0.948521, 0.195317, 0.628673, 0.933773, 0.247363,
    0.744698, 0.760492, 0.728576, 0.791013, 0.661247, 0.895998, 0.372742,
    0.935221, 0.242329, 0.734423, 0.780184, 0.685987, 0.861635, 0.476881,
    0.997862, 0.00853353, 0.0338429, 0.13079, 0.454736, 0.991805, 0.0325126,
    0.125822, 0.439963, 0.985582, 0.0568392, 0.214434
  };
  static double henon[502] = {
    1.614148, -1.393026, -0.166278, 0.844444, 0.527032, 1.265571, -0.153560,
    1.646091, -1.465682, -0.364397, 0.717510, 0.665860, 1.061883, 0.362161,
    1.477404, -0.784075, 1.118448, -0.196149, 1.587060, -1.287604, 0.108193,
    0.892013, 0.526771, 1.280116, -0.190667, 1.637681, -1.449200, -0.318875,
    0.753559, 0.626486, 1.123582, 0.215509, 1.580631, -1.143741, 0.456046,
    0.738900, 0.880840, 0.735790, 1.012864, 0.484843, 1.358787, -0.410849,
    1.528839, -1.170604, 0.378338, 0.795679, 0.770396, 0.935193, 0.646532,
    1.152554, 0.155578, 1.611562, -1.260458, 0.184715, 0.877743, 0.574981,
    1.222719, -0.032548, 1.655756, -1.461294, -0.348653, 0.730053, 0.652427,
    1.083355, 0.312069, 1.517619, -0.919547, 0.899719, 0.204642, 1.518037,
    -0.953044, 0.837118, 0.303320, 1.449132, -0.718988, 1.207797, -0.384469,
    1.504523, -1.088929, 0.555590, 0.654641, 1.028122, 0.429358, 1.414088,
    -0.580838, 1.376853, -0.779977, 1.094692, -0.142344, 1.598146, -1.306773,
    0.061787, 0.894150, 0.509031, 1.299132, -0.245035, 1.619697, -1.406930,
    -0.203544, 0.826491, 0.545850, 1.239995, -0.083833, 1.654971, -1.474077,
    -0.386413, 0.698462, 0.686228, 1.028630, 0.437788, 1.406931, -0.558117,
    1.400584, -0.839071, 1.006135, 0.025971, 1.591166, -1.234018, 0.244549,
    0.859990, 0.623782, 1.158894, 0.134100, 1.619685, -1.293151, 0.103667,
    0.891308, 0.526670, 1.280011, -0.190427, 1.637741, -1.449323, -0.319216,
    0.753304, 0.626768, 1.123153, 0.216557, 1.580049, -1.141587, 0.460793,
    0.735194, 0.887728, 0.722497, 1.034316, 0.436939, 1.409379, -0.565267,
    1.393287, -0.820829, 1.034226, -0.025872, 1.599598, -1.276477, 0.140486,
    0.887321, 0.544808, 1.259380, -0.132596, 1.650232, -1.473046, -0.384794,
    0.700020, 0.684534, 1.031420, 0.431534, 1.413205, -0.577687, 1.380239,
    -0.788366, 1.082550, -0.118425, 1.600741, -1.307898, 0.059625, 0.894075,
    0.508517, 1.299634, -0.246492, 1.619132, -1.405535, -0.199789, 0.828424,
    0.543777, 1.242834, -0.091502, 1.654477, -1.474746, -0.388533, 0.696618,
    0.688163, 1.025417, 0.444970, 1.399627, -0.535465, 1.423165, -0.896039,
    0.914064, 0.185676, 1.529743, -0.994412, 0.760067, 0.413974, 1.346646,
    -0.399262, 1.534583, -1.184725, 0.346802, 0.814311, 0.730939, 1.000022,
    0.509237, 1.330684, -0.327949, 1.581655, -1.310016, 0.048354, 0.894657,
    0.504095, 1.304285, -0.259932, 1.613721, -1.392075, -0.163756, 0.845561,
    0.525899, 1.267099, -0.157769, 1.645238, -1.464140, -0.360135, 0.721060,
    0.662031, 1.068033, 0.347915, 1.489365, -0.823833, 1.058109, -0.076744,
    1.601543, -1.297963, 0.085755, 0.893257, 0.517818, 1.289842, -0.218346,
    1.629277, -1.430049, -0.266256, 0.790093, 0.585876, 1.183777, 0.064435,
    1.640981, -1.383489, -0.131748, 0.857596, 0.515005, 1.282048, -0.199146,
    1.634955, -1.442823, -0.301251, 0.766401, 0.612254, 1.145066, 0.162501,
    1.607113, -1.244062, 0.224443, 0.866407, 0.606672, 1.181871, 0.075184,
    1.638909, -1.373466, -0.104737, 0.866990, 0.506907, 1.293142, -0.230145,
    1.624976, -1.419590, -0.237743, 0.807601, 0.566457, 1.211406, -0.007568,
    1.653365, -1.445885, -0.304574, 0.763469, 0.615743, 1.139901, 0.175348,
    1.601224, -1.221313, 0.278763, 0.845898, 0.658086, 1.110692, 0.253789,
    1.558799, -1.063718, 0.626144, 0.578829, 1.142801, 0.157655, 1.607985,
    -1.248319, 0.214095, 0.869668, 0.597907, 1.193408, 0.045150, 1.645984,
    -1.405718, -0.192247, 0.831326, 0.541224, 1.246475, -0.101332, 1.653674,
    -1.475038, -0.389635, 0.695673, 0.689148, 1.023777, 0.448626, 1.395868,
    -0.523858, 1.434333, -0.924467, 0.865660, 0.263293, 1.480375, -0.822521,
    1.057571, -0.075213, 1.601614, -1.297732, 0.086375, 0.893220, 0.518071,
    1.289568, -0.217564, 1.629536, -1.430658, -0.267920, 0.789022, 0.587069,
    1.182056, 0.068863, 1.639875, -1.378530, -0.118384, 0.862426, 0.510706,
    1.287907, -0.215493, 1.629935, -1.431336, -0.269741, 0.787839, 0.588387,
    1.180152, 0.073757, 1.638605, -1.372901, -0.103274, 0.867464, 0.506524,
    1.293673, -0.231633, 1.624448, -1.418321, -0.234301, 0.809607, 0.564247,
    1.214508, -0.015755, 1.654104, -1.450787, -0.318552, 0.753289, 0.626991,
    1.122869, 0.217262, 1.579658, -1.140141, 0.463976, 0.732684, 0.892367,
    0.713487, 1.048646, 0.404387, 1.441065, -0.665353, 1.279625, -0.547045,
    1.374629, -0.763718, 1.119124, -0.191554, 1.589044, -1.292528, 0.096084,
    0.893009, 0.521360, 1.286087, -0.207612, 1.632723, -1.438069, -0.288227,
    0.775505, 0.602125, 1.160097, 0.124812, 1.622451, -1.304905, 0.073959,
    0.893059, 0.514634, 1.293069, -0.227638, 1.626102, -1.422498, -0.245671,
    0.802896, 0.571656, 1.204078, 0.011693, 1.651087, -1.432580, -0.266959,
    0.788959, 0.587456, 1.181583, 0.070097, 1.639561, -1.377132, -0.114625,
    0.863721, 0.509598, 1.289426, -0.219741, 1.628542, -1.428071, -0.260824,
    0.793550, 0.582032, 1.189304, 0.050166, 1.644275, -1.398589, -0.172770,
    0.840574, 0.531605, 1.259569, -0.137031, 1.649093, -1.470617, -0.377986,
    0.705941, 0.678251, 1.041758, 0.408216, 1.435887, -0.649307, 1.299167,
    -0.592626, 1.328545, -0.652819, 1.262391, -0.499477, 1.419240, -0.874085,
    0.951748, 0.121951, 1.560652, -1.109051, 0.528202, 0.678287, 0.988387,
    0.516578, 1.319663, -0.296538, 1.597964, -1.352451, -0.059736, 0.880696,
    0.496453, 1.307743, -0.271255, 1.608743, -1.379432, -0.130210, 0.859216,
    0.512685, 1.284918, -0.207210, 1.632540, -1.437349
  };
  n.count = n.task == HENON ? 500 : 100;
  for (int i = 0; i < n.count; i++) {
    if (n.task == HENON) {
      n.data[i].x[0] = henon[i];
      n.data[i].x[1] = henon[i + 1];
      n.data[i].target[0] = henon[i + 2];
    } else {
      n.data[i].x[0] = logistic[i];
      n.data[i].target[0] = logistic[i + 1];
    }
  }
}
