/* Run with the x2cui browser SDK. The chart uses only file metadata. */
import "x2cui" with App, DeviceFile, DevicePicker, Series, Ui;

typedef struct Summary {
  int count;
  uint64_t largest;
  float bins[4];
} Summary;

static void add(Summary &summary, DeviceFile file) {
  uint64_t size = file.size;
  int bin = size < 1000 ? 0 : size < 100000 ? 1 : size < 1000000 ? 2 : 3;
  summary.bins[bin]++;
  summary.count++;
  if (size > summary.largest) summary.largest = size;
}

static void chart(Ui ui, Summary &shown, Series series) {
  ui.heading(%"$(shown.count) files", 3);
  ui.bar_chart("sizes", series, %("<1 KB" "1-99 KB" "100-999 KB" "1 MB+"),
               height: 180, no_legend: true);
  ui.text(%"Largest file: $(shown.largest) bytes");
}

int main(void) {
  App app = auto App.open(title: "File sizes", width: 540, height: 480);
  DevicePicker picker = DevicePicker.new();
  Summary shown = {}, next = {};
  Series series = Series.of([]);
  series.push((cui_series){.name = "Files", .values = shown.bins, .count = 4});
  Symbol state = <idle>;
  while (app.frame()) {
    Pool.open();
    defer Pool.close();
    Ui ui = app.ui();
    if (state == <pending> || state == <batch>) {
      state = picker.poll();
      if (state == <batch>) {
        foreach (DeviceFile file in picker) add(next, file);
        ui.request_redraw();
      }
      if (state == <done>) shown = next;
    }
    bool reading = state == <pending> || state == <batch>;
    ui.column (pad: 16, gap: 12, width: fill) {
      ui.heading("File sizes", 2);
      ui.text("Choose files or a folder to count files by size.");
      ui.row (gap: 8, wrap: true) {
        if (ui.button("Choose files", variant: primary, disabled: reading))
          state = picker.pick_files();
        if (ui.button("Choose folder", disabled: reading))
          state = picker.pick_folder();
      }
      if (!reading && state == <pending>) next = (Summary){};
      if (shown.count) chart(ui, shown, series);
      switch (state) {
        case <pending>: ui.request_wakeup(0.1); break;
        case <batch>: ui.muted(%"Counted $(next.count) files..."); break;
        case <cancelled>: ui.muted("Selection cancelled."); break;
        case <no-folder>: ui.text("Choose files in this browser."); break;
        case <unavail>: ui.text("Run this app in x2c.build."); break;
        case <busy>: ui.text("A selection is already open."); break;
        case <rejected>: ui.text("Could not read the selection."); break;
      }
    }
  }
  return 0;
}
