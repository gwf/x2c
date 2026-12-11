/* A real CUI input. The browser drives its keyboard and reads its published value. */
import "x2cui" with App, AppMenu, Ui, TextField;

static AppMenu commands;
static TextField field;
static int frames, edits;

const char *cut_field(void) => field ? field.buffer : "";
int cut_frames(void) => frames;
int cut_edits(void) => edits;
int cut_selected(void) => commands && commands.enabled(<cut>);
int cut_select_all(void) => commands.invoke(<select-all>);
int cut_from_menu(void) => commands.invoke(<cut>);

int main(void) {
  App app = auto App.open(title: "Clipboard test", width: 400, height: 160);
  auto AppMenu menu = AppMenu.open(app, "Clipboard test", "1", false);
  auto TextField text = TextField.of("[sample]", 64);
  commands = menu;
  field = text;
  while (menu.frame()) {
    Ui ui = app.ui();
    menu.draw();
    if (ui.input("field", text, autofocus: true, width: fill) & CUI_CHANGED) edits++;
    frames++;
    ui.request_wakeup(0.01f);
  }
  field = NULL;
  commands = NULL;
  return 0;
}
