#pragma once

/*  viz.x -- the gallery's More charts page

    The page makes up its data once, from a seeded generator.
*/

#include <math.h>

#include "random.x"
#include "state.x"

static Random dice = Random.new(7);

// Requests in each hour of a working day: a midday peak and an evening one.
static ArrayFloat workday = [
  0, 0, 0, 0, 1, 1, 4, 8, 16, 29, 45, 63, 79, 89, 89, 79, 63, 47, 36, 36, 41,
  37, 21, 8];

// A weekend hour has under half the midday load and the same evening.
static ArrayFloat weekend = [
  0, 0, 0, 0, 0, 1, 2, 4, 7, 13, 20, 28, 36, 40, 40, 36, 29, 22, 20, 27, 37,
  35, 21, 8];

static ArrayFloat traffic = requests_by_hour();

// The first of the 364 days that end today, counted from 1970-01-01.
static int first_day = cui_date_to_days(cui_date_today()) - 363;
static ArrayFloat contributions = contributions_by_day();

// Frame time against node count for two renderers, sized by draw calls.
static ScatterSeries frames = renderers();

static Candles prices = periods(2000);

static VizItems pages = VizItems.of([
  {label: "/docs", value: 4820}, {label: "/", value: 3920},
  {label: "/gallery", value: 2410}, {label: "/blog/fast-ui-in-c", value: 1830},
  {label: "/download", value: 1210}, {label: "/pricing", value: 640}]);

void page_viz(Ui ui) {
  ui.column (width: fill, gap: 10) {
    section(ui, "Heatmap", "Requests by weekday and hour.");
    ui.card (pad: 18, width: fill)
      ui.heatmap("traffic", traffic, 7, 24,
        row_labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
        col_labels: ["0h", NULL, NULL, "3h", NULL, NULL, "6h", NULL, NULL,
                     "9h", NULL, NULL, "12h", NULL, NULL, "15h", NULL, NULL,
                     "18h", NULL, NULL, "21h", NULL, NULL],
        format: "%.0f req");
  }
  section(ui, "Calendar heatmap", "A year of activity, one square a day.");
  ui.card (pad: 18)
    ui.calendar_heatmap("activity", cui_date_from_days(first_day),
                        contributions, unit: "contributions");
  ui.row (gap: 24, align: start, width: fill) {
    ui.column (width: grow(1.3), gap: 10) {
      section(ui, "Treemap", "Bundle size by module.");
      ui.treemap("bundle", [
        {label: "Layout", value: 55}, {label: "Text", value: 42},
        {label: "Draw", value: 35}, {label: "Controls", value: 31},
        {label: "Charts", value: 23}, {label: "Overlays", value: 19},
        {label: "Platform", value: 16}, {label: "Theme", value: 9},
        {label: "Icons", value: 7}, {label: "Grid", value: 6}],
        height: 280, format: "%.0f KB");
    }
    ui.column (width: grow(1), gap: 10, align: center) {
      section(ui, "Radar", "Two releases across six qualities.");
      ui.radar_chart("radar", [
        {name: "1.0", values: [82, 64, 90, 58, 75, 88]},
        {name: "1.1", values: [70, 85, 72, 80, 60, 79]}],
        %("Speed" "Size" "Polish" "Docs" "Platforms" "Tests"),
        size: 220, max: 100);
    }
  }
  ui.row (gap: 24, align: start, width: fill) {
    ui.column (width: grow(1), gap: 10) {
      section(ui, "Funnel", "Sign up conversion.");
      ui.funnel("funnel", [
        {label: "Visited", value: 12840}, {label: "Signed up", value: 4210},
        {label: "Activated", value: 2380}, {label: "Subscribed", value: 860}]);
    }
    ui.column (width: grow(1), gap: 10) {
      section(ui, "Split bar", "Where the time goes.");
      ui.split_bar("split", [
        {label: "Layout", value: 38}, {label: "Text", value: 24},
        {label: "Paint", value: 21}, {label: "Input", value: 9},
        {label: "Other", value: 8}],
        format: "%.0f ms");
      ui.gap(18);
      section(ui, "Waffle", "Platforms of the last 100 installs.");
      ui.waffle("waffle", [
        {label: "Windows", value: 46}, {label: "macOS", value: 31},
        {label: "Linux", value: 23}],
        cell: 14);
    }
  }
  section(ui, "Sankey", "Where sign ups come from and where they end up.");
  ui.card (pad: 18, width: fill)
    ui.sankey("flow", %("Search" "Social" "Referral" "Sign up" "Bounced"
                        "Trial" "Paid" "Churned"), [
      {from: 0, to: 3, value: 420}, {from: 1, to: 3, value: 260},
      {from: 2, to: 3, value: 180}, {from: 0, to: 4, value: 300},
      {from: 1, to: 4, value: 220}, {from: 3, to: 5, value: 860},
      {from: 5, to: 6, value: 580}, {from: 5, to: 7, value: 280}],
      height: 280);
  ui.row (gap: 24, align: start, width: fill) {
    ui.column (width: grow(1.4), gap: 10) {
      section(ui, "Bar list", "Ranked, keyed by label: press Shuffle and "
                              "the rows slide to their new rank.");
      ui.bar_list("pages", pages);
      if (ui.button("Shuffle", size: sm, icon: shuffle, variant: outline))
        foreach (cui_viz_item *page in pages)
          page.value = 500 + dice.below(5000);
    }
    ui.column (width: grow(1), gap: 10, align: center) {
      section(ui, "Activity rings", "Past one, a ring keeps winding.");
      ui.activity_rings("rings", [
        {label: "Move", value: 0.82}, {label: "Exercise", value: 1.24},
        {label: "Stand", value: 0.58}],
        size: 170, center: "82%", caption: "of goal");
    }
  }
  section(ui, "Scatter",
          "Frame time against node count, sized by draw calls.");
  ui.card (pad: 18, width: fill)
    ui.scatter_chart("scatter", frames, height: 300, x_label: "Nodes",
                     y_label: "Frame time (ms)", y_format: "%.2f");
  ui.card (pad: 18, width: fill, dir: row, wrap: true, gap: 24,
           align: center) {
    ui.radial_gauge("cpu", 64, 0, 100,
      unit: "%", label: "CPU", size: 180, bands: [
        {to: 60, tone: success}, {to: 85, tone: warning},
        {to: 100, tone: danger}]);
    ui.radial_gauge("temp", 71, 20, 100,
      unit: "C", label: "GPU temperature", show_target: true,
      target: 85, size: 180);
    ui.radial_gauge("mem", 0.62 * 32, 0, 32,
      format: "%.1f", unit: "GB", label: "Memory", no_needle: true,
      ticks: -1, size: 150);
  }
  ui.card (pad: 18, width: fill, gap: 10) {
    ui.label("Price, 2,000 periods");
    ui.candlestick("price", prices, height: 280);
  }
}

// Requests by weekday and hour, Monday first, with a little noise.
static ArrayFloat requests_by_hour(void) {
  ArrayFloat hours = [];
  for (int day = 0; day < 7; day++) {
    ArrayFloat profile = day < 5 ? workday : weekend;
    foreach (float requests in profile) hours.push(requests + dice.below(11));
  }
  return hours;
}

/* Contributions on each day of the past year: none on about one day in
   five, and few on a weekend. Day 0, 1970-01-01, was a Thursday. */
static ArrayFloat contributions_by_day(void) {
  ArrayFloat days = [];
  for (int day = first_day; day < first_day + 364; day++) {
    int most = (day + 3) % 7 >= 5 ? 2 : 12;
    days.push(dice.double() < 0.18 ? 0 : dice.below(most));
  }
  return days;
}

static ScatterSeries renderers(void) {
  ScatterSeries series = ScatterSeries.of([]);
  series.push(renderer("Software", 0.08, 0.00006, 0.05));
  series.push(renderer("OpenGL", 0.13, 0.00012, 0.1));
  return series;
}

/* One renderer's frame times, in ms, over 40 runs of 200 nodes and up:
   a cost per frame, a cost per node, and up to `jitter` more. A run makes
   10 to 60 draw calls. */
static cui_scatter_series renderer(
  String name, float per_frame, float per_node, float jitter) {
  Vec2s points = Vec2s.of([]);
  ArrayFloat sizes = [];
  for (int run = 0; run < 40; run++) {
    float nodes = 200 + run * 95;
    float ms = per_frame + nodes * per_node + jitter * dice.double();
    points.push(cui_vec2.of(x: nodes, y: ms));
    sizes.push(10 + dice.below(50));
  }
  return cui_scatter_series.of(name: name, points: points, sizes: sizes);
}

/* A price that rises and falls in slow waves, about a percent a period,
   with a random volume. */
static Candles periods(int count) {
  Candles candles = Candles.of([]);
  float open = 64;
  for (int k = 0; k < count; k++) {
    float close = open * (1 + sin(k * 0.37) * 0.012 + cos(k * 0.043) * 0.008);
    candles.push(cui_candle.of(
      open: open, high: fmax(open, close) * 1.006,
      low: fmin(open, close) * 0.994, close: close,
      volume: 2000 + dice.below(9000)));
    open = close;
  }
  return candles;
}
