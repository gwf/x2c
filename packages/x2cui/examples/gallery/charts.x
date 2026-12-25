#pragma once

/*  charts.x -- the gallery's Charts page */

#include "state.x"

static List months = %("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep"
                       "Oct" "Nov" "Dec");
static ArrayFloat platform_shares = [46, 27, 17, 10];

void page_charts(Ui ui) {
  section(ui, "Line chart", "Hover to inspect values. The crosshair glides "
                            "between points.");
  ui.card ()
  ui.line_chart("revenue", [
      {name: "Revenue",
       values: [18, 22, 21, 27, 31, 29, 36, 41, 39, 46, 52, 58]},
      {name: "Costs",
       values: [12, 13, 15, 14, 18, 19, 21, 22, 24, 25, 27, 29]}],
    months, area: true, smooth: true, height: 240, format: "$%.0fk",
    x_min: 1, x_max: 12,
    annotations: [{kind: y, y: 50, label: "TARGET $50k", color: success},
                  {kind: x, x: 7, label: "JULY LAUNCH", color: info}]);
  ui.box (dir: grid, columns: 2, min_column_width: 260, gap: 16) {
    ui.column (gap: 12) {
      section(ui, "Bar chart", NULL);
      ui.card ()
      ui.bar_chart("visits", [
          {name: "Desktop", values: [42, 51, 38, 64, 58, 71]},
          {name: "Mobile", values: [28, 33, 30, 41, 46, 49]}],
        %("Jan" "Feb" "Mar" "Apr" "May" "Jun"), height: 200,
        x_min: 1, x_max: 6,
        annotations: [{kind: point, x: 6, y: 71, label: "PEAK",
                       color: success}]);
    }
    ui.column (gap: 12) {
      section(ui, "Donut chart", NULL);
      ui.card (align: center)
      ui.donut_chart("platforms", platform_shares,
                     %("Windows" "macOS" "Linux" "Other"),
                     height: 180, format: "%.0f%%");
    }
  }
  section(ui, "Stacked bars and gauges", NULL);
  ui.box (dir: grid, columns: 2, min_column_width: 260, gap: 16) {
    // Test runs each week.
    ui.card ()
    ui.bar_chart("runs", [
        {name: "Passed", values: [112, 124, 131, 128, 140, 152, 149, 161]},
        {name: "Retried", values: [9, 11, 8, 12, 10, 9, 13, 8]},
        {name: "Failed", values: [4, 6, 3, 5, 7, 4, 6, 3]}],
      %("W1" "W2" "W3" "W4" "W5" "W6" "W7" "W8"),
      stacked: true, height: 200);
    ui.card (dir: row, gap: 24, align: center) {
      ui.gauge("CPU", 0.42, 130);
      ui.gauge("Memory", 0.81, 130);
    }
  }
}
