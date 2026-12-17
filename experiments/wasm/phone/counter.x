import "x2cui" with App, TextField, Ui;

int main(void) {
  int step = 7;
  int count = 0;
  TextField code = TextField.new(32);
  String status = "Waiting for text";
  App app = auto App.open(title: "Counter", width: 340, height: 270);

  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (pad: 18, gap: 12) {
      ui.heading(%"Count $count", 2);
      if (ui.button(%"Add $step", variant: primary)) {
        count += step;
        printf("Count %d\n", count);
      }
      int edit = ui.input("code", code, placeholder: "Tap here first", width: 260);
      if (edit & CUI_SUBMITTED) {
        status = code.take() == "x2c" ? "Matched" : "Try again";
        puts(status);
      }
      ui.text(status);
    }
  }
  return 0;
}
