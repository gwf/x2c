#pragma once

/*  reader.x -- the gallery's Reader page */

#include "state.x"

static TocItems toc = TocItems.of([
  {title: "Introduction", anchor: "intro"},
  {title: "Install", anchor: "install"},
  {title: "With CMake", anchor: "cmake", level: 1},
  {title: "Without CMake", anchor: "nocmake", level: 1},
  {title: "First window", anchor: "window"},
  {title: "Immediate mode", anchor: "imm"},
  {title: "Layout", anchor: "layout"},
  {title: "Next steps", anchor: "next"}]);

void page_reader(Ui ui) {
  String paragraph =
    "Components are functions. They draw themselves, handle input and "
    "return what happened. Your variables are the source of truth, so "
    "there is nothing to keep in sync, and conditional interface is just "
    "an if statement. ";
  ui.row (gap: 28, align: start, width: fill) {
    ui.scroll (id: "reader", height: 560, width: fill, gap: 14,
               fade_edges: true) {
      ui.each (cui_toc_item *item in toc) {
        ui.toc_anchor(item.anchor);
        ui.heading(item.title, item.level ? 4 : 3);
        for (int p = 0; p < 3; p++)
          ui.id (p) ui.text(paragraph, color: text_secondary);
      }
      ui.gap(200);
    }
    ui.column (width: 200, gap: 10) {
      ui.text("On this page", size: 12, font: medium, color: text_muted);
      ui.toc("reader", toc);
    }
  }
}
