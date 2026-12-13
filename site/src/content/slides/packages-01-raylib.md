---
slug: raylib
section: packages
run: |
  (cd packages/raylib &&
    make builds/climate-trends && ./builds/climate-trends)
tab: raylib
title: Plot twist.
image: packages/climate-trends.png
imageAlt: Line chart of Seattle daily high temperatures from Monday to Sunday.
imageWidth: 1440
imageHeight: 640
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/raylib/examples/climate-trends.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/raylib/README.md
---

<!-- ignore: source excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
import "raylib";

auto chart = Image.new(2160, 960, paper);
// ... draw the title and the temperature grid ...
Vector2 origin = { 84, 252 }, previous = { 0 };
int index = 0;
foreach (int high, highs) {
  Vector2 offset = { index * 94, -(high - 60) * 6 };
  Vector2 point = origin + offset;
  if (index) {
    // ... fill the area below the segment ...
    chart.draw_line(previous.scale(3), point.scale(3), 9, teal);
  }
  previous = point;
  index++;
}

// ... draw labels with the bundled TrueType font ...
chart.resize(1440, 640);
chart.export(output);
```

Plot a week's high temperatures and save the chart as a PNG. The program joins the seven points with lines, shades the area underneath, and labels each day and its high. The checkout build renders the chart in memory. There is no release bundle for raylib.

The last line gives the output path relative to `packages/raylib`.

```text
wrote builds/climate-trends.png from 7 daily highs
```
