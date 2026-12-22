/* Disposable IDE fixture. The labels show the app's own event results. */
import "x2cui" with App, Ui, Series, DotSeries, Candles, Vec2s, ScatterSeries;

int main(void) {
  App app = auto App.open(title: "Signals", width: 680, height: 760);
  ArrayFloat alpha = [4, 9, 2], beta = [1, 3, 5];
  Series lines = Series.of([]);
  lines.push(cui_series.of("Desktop", alpha));
  lines.push(cui_series.of("Mobile", beta));
  DotSeries dots = DotSeries.of([]);
  dots.push(cui_dot_series.of(values: alpha, name: "Load", accent: true));
  Candles prices = Candles.of([]);
  prices.push(cui_candle.of(open: 10, high: 15, low: 9, close: 12, volume: 40));
  prices.push(cui_candle.of(open: 12, high: 14, low: 8, close: 11, volume: 32));
  Vec2s points = Vec2s.of([]);
  points.push(cui_vec2.of(x: 3, y: 7));
  points.push(cui_vec2.of(x: 6, y: 4));
  ScatterSeries samples = ScatterSeries.of([]);
  samples.push(cui_scatter_series.of(name: "Batch", points: points, sizes: [2, 3]));
  static float traffic[] = { 1, 2, 3, 4, 5, 6 };
  static float levels[] = { 0.25f, 0.75f };
  static float days[] = { 1, 0.5f, 1 };
  static float history[70];
  static float progress = 0.25f, lo = 10, hi = 80;
  static double start = 1200, end = 1260;
  static int selected = -1, events;
  static String last = "None";
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "charts", width: fill, height: fill) {
      ui.label(%"Events $events");
      ui.label(last);
      ui.line_chart("Revenue", lines, %("Jan" "Feb" "Mar"));
      ui.bar_chart("Visits", lines, %("Jan" "Feb" "Mar"));
      ui.donut_chart("Share", alpha, %("Web" "App" "Other"));
      ui.dot_chart("Load", dots, 3, x_min: 8, x_max: 10);
      ui.candlestick("Prices", prices);
      ui.scatter_chart("Samples", samples);
      ui.radar_chart("Skills", [{name: "Team", values: [4, 9, 2]}],
                     %("Speed" "Quality" "Size"), max: 10);
      int hit = ui.heatmap("Traffic", traffic, 2, 3,
                           row_labels: ["North", "South"], col_labels: ["A", "B", "C"]);
      if (hit >= 0) { last = %"Traffic $hit"; events++; }
      hit = ui.calendar_heatmap("History", (cui_date){2026, 1, 1}, history);
      if (hit >= 0) { last = %"History $hit"; events++; }
      hit = ui.sankey("Flow", %("Source" "Sink"), [{from: 0, to: 1, value: 8}]);
      if (hit >= 0) { last = %"Flow $hit"; events++; }
      hit = ui.treemap("Disk", [{label: "Source", value: 8}, {label: "Docs", value: 2}], selected: &selected);
      if (hit >= 0) { last = %"Disk $hit"; events++; }
      hit = ui.waffle("Mix", [{label: "Red", value: 60}, {label: "Blue", value: 40}]);
      if (hit >= 0) { last = %"Mix $hit"; events++; }
      hit = ui.bar_list("Ranks", [{label: "East", value: 12}, {label: "West", value: 8}]);
      if (hit >= 0) { last = %"Ranks $hit"; events++; }
      hit = ui.funnel("Sales", [{label: "Leads", value: 17}, {label: "Deals", value: 5}]);
      if (hit >= 0) { last = %"Sales $hit"; events++; }
      hit = ui.split_bar("Budget", [{label: "Rent", value: 55}, {label: "Food", value: 45}]);
      if (hit >= 0) { last = %"Budget $hit"; events++; }
      hit = ui.activity_rings("Goals", [{label: "Move", value: 0.75f}, {label: "Rest", value: 0.5f}]);
      if (hit >= 0) { last = %"Goals $hit"; events++; }
      if (ui.waveform("Track", levels, progress)) { last = "Seek"; events++; }
      ui.level_meter("Master", levels);
      if (ui.histogram_slider("Price", [1, 3, 4, 2], lo, hi, 0, 100)) {
        last = "Price range"; events++;
      }
      cui_time_histogram_result result = ui.time_histogram("Logs", 1200, 60, 3,
        [{name: "Requests", counts: days, tone: info}], start, end, utc: true);
      if (result.selection_changed) { last = "Time range"; events++; }
      ui.uptime("Health", [{name: "API", days: days}], last_day: (cui_date){2026, 1, 3});
      ui.ticker("Markets", [{label: "Orders", value: "420", delta: 2}]);
      ui.radial_gauge("CPU", 36, 0, 100, unit: "%", label: "Load");
    }
  }
  return 0;
}
