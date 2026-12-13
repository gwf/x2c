---
slug: game-of-life
section: packages
run: |
  (cd packages/termbox2 &&
    make builds/game-of-life && ./builds/game-of-life)
tab: termbox2
title: Terminal velocity.
image: packages/game-of-life.gif
imagePoster: packages/game-of-life-poster.png
imageAlt: A twenty-second recording of green Game of Life cells evolving in a terminal.
imageWidth: 680
imageHeight: 426
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/termbox2/examples/game-of-life.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/termbox2/README.md
---

<!-- ignore: source excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
import "termbox2" with Termbox;

static void _draw(Termbox terminal, ArrayChar cells,
                  int width, int height) {
  terminal.clear();
  for (int y = 0; y < height; y++)
    for (int x = 0; x < width; x++) {
      if (!cells[y * width + x])
        continue;
      int run = 1;
      while (x + run < width && cells[y * width + x + run])
        run++;
      terminal.fill(x, y, run, 1, "#",
                    TB_GREEN | TB_BOLD, TB_DEFAULT);
      x += run - 1;
    }
  terminal.present();
}
```

In this terminal version of Conway's Game of Life, `_draw` scans each row and draws a whole run of live cells with one call to `fill`. The program starts with a random population, advances one generation at a time, and handles window resizing. Run it in an interactive terminal. The live cells appear as green `#` characters. Press any key to quit.
