// Importing both packages must supply FileStore's C bridge to UI meta helpers.
// This fixture does not open a window or create files.
import "file_store" with FileStore;
import "x2cui" with Ui;

static void draw_probe(Ui ui) { ui.button("Probe"); }

int main(void) {
  FileStore store = FileStore.new();
  store.close();
  return 0;
}
