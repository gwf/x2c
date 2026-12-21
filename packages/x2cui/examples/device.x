/* Device Lab. The host owns each browser operation and its lifetime. */
import "x2cui" with App, Ui;
#include "device-host.h"

int main(void) {
  App app = auto App.open(title: "Device Lab", width: 620, height: 300);
  int index = 0, total = device_select(0);
  while (app.frame()) {
    Ui ui = app.ui();
    int next = device_jump();
    if (next < 0) next = index;
    int step = index + 1;
    ui.column (width: fill, height: fill, pad: 18, gap: 12) {
      ui.row (width: fill, align: center, gap: 8) {
        ui.heading(String.new(device_field(1)), 2);
        ui.spacer();
        if (index < total) ui.text(%"$step of $total", color: text_muted);
      }
      if (index < total) ui.progress((float) step / total);
      ui.text(String.new(device_field(2)), width: fill);
      ui.card (width: fill, gap: 5, pad: 12) {
        ui.badge(String.new(device_field(3)));
        ui.text(String.new(device_field(4)), width: fill);
      }
      ui.spacer();
      ui.row (gap: 8, width: fill, align: center) {
        if (index < total) {
          if (ui.button("Back", disabled: index == 0)) next = index - 1;
          if (ui.button("Skip")) {
            device_skip();
            next = (index + 1) % total;
          }
          ui.spacer();
          if (ui.button(step == total ? "Review" : "Next", variant: primary)) {
            if (step == total) device_review();
            else next = index + 1;
          }
        } else {
          if (ui.button("Main checks")) next = 0;
          if (ui.button("Skip")) device_skip();
          ui.spacer();
          if (ui.button("Review", variant: primary)) device_review();
        }
      }
    }
    if (next != index) {
      index = next;
      device_select(index);
    }
    ui.request_wakeup(0.1);
  }
  return 0;
}
