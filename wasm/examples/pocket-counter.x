/* A web app keeps files in its working directory across launches. */
import "x2cui" with App, Ui;

#include "path.x"

int main(void) {
  Path file = "count.txt";
  int count = file.exists() ? atoi(file.read_text()) : 0;
  App app = auto App.open(title: "Pocket Counter", width: 360, height: 252);

  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (pad: 24, gap: 18) {
      ui.heading("Pocket Counter", 2);
      ui.text(%"$count", size: 48);
      int before = count;
      ui.row (gap: 10) {
        if (ui.button("Add one", size: lg, variant: primary, icon: plus)) count++;
        if (ui.button("Undo", size: lg, disabled: count == 0)) count--;
        if (ui.button("Reset", size: lg, variant: ghost)) count = 0;
      }
      if (count != before) file.write_text(%"$count");
    }
  }
  return 0;
}
