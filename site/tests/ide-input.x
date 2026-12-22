import "x2cui" with App, Ui, TextField;

int main(void) {
  App app = auto App.open(title: "Input checks", width: 420, height: 540);
  TextField name = TextField.new(64), secret = TextField.new(24);
  TextField query = TextField.new(24), notes = TextField.new(32);
  double price = 12.50;
  int changes = 0, submits = 0, hits = 0;
  String last = "none";
  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (pad: 12, gap: 6) {
      int flags = ui.input("name", name, placeholder: "Type here", width: fill);
      if (flags & CUI_SUBMITTED) {
        submits++;
        last = name.take();
      }
      ui.text(%"Submitted $submits: $last");
      if (ui.money_input("price", price, label: "Price", code: "USD")) changes++;
      ui.text(%"Changes $changes / cents $((int)(price * 100))");
      ui.input("secret", secret, password: true);
      ui.button("Locked", disabled: true);
      if (ui.icon_button(plus, tooltip: "Increment")) hits++;
      ui.text(%"Hits $hits");
      ui.scroll (id: "rows", height: 130, gap: 5) {
        for (int i = 0; i < 20; i++)
          if (ui.button(%"Row $i")) hits++;
      }
      if (ui.search("query", query) & CUI_SUBMITTED) {
        submits++;
        last = query.take();
      }
      ui.textarea("notes", notes, height: 80);
    }
  }
  return 0;
}
