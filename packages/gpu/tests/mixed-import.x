import "gpu" with Gpu, Frame;
import "x2cui" with Offscreen, Ui;

static void setup(Gpu gpu) {
  (void)gpu;
}

static void draw(Gpu gpu, Frame frame) {
  (void)frame;
  gpu.close();
}

// Keep a GPU runtime reference in the linked fixture. The test runs main.
int run_gpu(void) {
  return Gpu.run("GPU link fixture", setup, draw);
}

int main(int argc, char **argv) {
  if (argc != 2) return 1;
  Offscreen screen = auto Offscreen.open(128, 64);
  screen.begin();
  Ui ui = screen.ui();
  ui.heading("Both imports", 1);
  screen.end();
  screen.write_png(argv[1]);
  return 0;
}
