/*  gallery.x -- CUI's component gallery, in x2c.

    This is a port of CUI's own gallery (examples/gallery_ui.c and
    examples/gallery_more.c in CUI's source). Each page has its own file
    under gallery/. The Board page shows how to keep cards and links
    in x2c maps.

      gallery              browse the pages in a window
      gallery --page NAME [--dark]
                           show only the page NAME, as the browser does
      gallery --shots DIR  draw every page off screen to DIR/NN-NAME.png
      gallery --time NAME N
                           time N frames of the page NAME off screen

    The window follows CUI's: Ctrl or Command K opens the command palette,
    and J switches between light and dark.

    A page shown alone prints "height N" whenever its height changes, and
    "wheel N" for the wheel no component uses, so a web page can show the
    page whole in a frame and scroll around it.
*/

#include "path.x"
#include "time.x"
#include "gallery/state.x"
#include "gallery/overview.x"
#include "gallery/buttons.x"
#include "gallery/inputs.x"
#include "gallery/selection.x"
#include "gallery/navigation.x"
#include "gallery/overlays.x"
#include "gallery/feedback.x"
#include "gallery/data.x"
#include "gallery/charts.x"
#include "gallery/actions.x"
#include "gallery/smart_inputs.x"
#include "gallery/pickers.x"
#include "gallery/capture.x"
#include "gallery/disclosure.x"
#include "gallery/reader.x"
#include "gallery/grid.x"
#include "gallery/social.x"
#include "gallery/planning.x"
#include "gallery/board.x"
#include "gallery/viz.x"
#include "gallery/motion.x"
#include "gallery/ai.x"
#include "gallery/audio.x"
#include "gallery/devtools.x"
#include "gallery/instruments.x"
#include "gallery/creative.x"
#include "gallery/voice.x"
#include "gallery/loading.x"

// The first nine are in the order of the PAGE_ constants.
static Page pages[] = {
  { "Overview", CUI_ICON_LAYOUT_DASHBOARD, page_overview },
  { "Buttons", CUI_ICON_ZAP, page_buttons },
  { "Inputs", CUI_ICON_TYPE, page_inputs },
  { "Selection", CUI_ICON_SLIDERS_HORIZONTAL, page_selection },
  { "Navigation", CUI_ICON_COMPASS, page_navigation },
  { "Overlays", CUI_ICON_LAYERS, page_overlays },
  { "Feedback", CUI_ICON_BELL, page_feedback },
  { "Data display", CUI_ICON_DATABASE, page_data },
  { "Charts", CUI_ICON_CHART_LINE, page_charts },
  // The extended pages.
  { "Actions", CUI_ICON_COMMAND, page_actions },
  { "Smart inputs", CUI_ICON_SQUARE_PEN, page_smart_inputs },
  { "Pickers", CUI_ICON_CALENDAR, page_pickers },
  { "Capture", CUI_ICON_UPLOAD, page_capture },
  { "Disclosure", CUI_ICON_LAYERS, page_disclosure },
  { "Reader", CUI_ICON_FILE_TEXT, page_reader },
  { "Data grid", CUI_ICON_GRID_3X3, page_grid },
  { "Social and media", CUI_ICON_MESSAGE_SQUARE, page_social },
  { "Planning", CUI_ICON_LIST_CHECKS, page_planning },
  { "Board", CUI_ICON_GIT_BRANCH, page_board },
  { "More charts", CUI_ICON_CHART_PIE, page_viz },
  { "Motion", CUI_ICON_ACTIVITY, page_motion },
  { "AI", CUI_ICON_MESSAGE_SQUARE, page_ai },
  { "Audio", CUI_ICON_AUDIO_LINES, page_audio },
  { "Developer tools", CUI_ICON_SQUARE_TERMINAL, page_devtools },
  { "Instruments", CUI_ICON_CHART_LINE, page_instruments },
  { "Creative controls", CUI_ICON_PALETTE, page_creative },
  { "Voice", CUI_ICON_MIC, page_voice },
  { "Loading and patterns", CUI_ICON_LOADER_CIRCLE, page_loading },
};

static int page_total(void) => sizeof pages / sizeof *pages;

// The window's state: the page it shows, its theme and accent, and the
// drawer and palette it opens. `alone` shows one page without the sidebar.
static int current = PAGE_OVERVIEW, accent_index;
static bool dark, drawer, palette_open, alone;

void show_page(int page) {
  current = page;
  drawer = false;
}

void open_palette(void) {
  palette_open = true;
}

// The page's name as a file or URL names it: "Data grid" is data-grid.
static String slug(int page) => pages[page].name.lower().replace(" ", "-");

static void set_theme(Ui ui, bool dark_theme) {
  dark = dark_theme;
  ui.set_theme(dark ? CUI_THEME_DARK : light);
}

static void go_to(Ui ui, int page) {
  show_page(page);
  ui.scroll_to("main", 0);
}

// One accent swatch: a ring when it is the chosen one.
typedef struct Swatch {
  cui_color color;
  bool selected;
} Swatch;

static void paint_swatch(Ui ui, cui_rect area, void *user) {
  Swatch *swatch = user;
  cui_vec2 centre = { area.x + area.w / 2, area.y + area.h / 2 };
  if (swatch.selected)
    ui.draw_circle(centre, area.w / 2, ui.color_of(foreground));
  ui.draw_circle(centre, area.w / 2 - (swatch.selected ? 2.0f : 0.0f),
                 ui.color_of(surface_muted));
  ui.draw_circle(centre, area.w / 2 - 4, swatch.color);
}

static void accent_row(Ui ui) {
  // CUI's accents, in the order `cui_accent` declares them.
  List colors = %(0x555555 0x7747ff 0x0562ef 0x00864b 0xf3ad20 0xc25300
                  0xd1403a 0xd23286);
  ui.row (justify: between) {
    for (int accent = 0; accent < colors.len(); accent++) {
      unsigned hex = colors[accent];
      Swatch swatch = { CUI_RGB(hex), accent_index == accent };
      // The canvas copies the swatch, because it paints when the frame ends.
      cui_canvas_result result = ui.canvas(
        %"accent-$accent", 22, 22, paint_swatch, &swatch,
        sizeof swatch);
      ui.tooltip(cui_accent_name((cui_accent) accent));
      if (result.clicked) {
        accent_index = accent;
        ui.set_accent((cui_accent) accent);
      }
    }
  }
}

// The page list: a column beside the page, or the body of a drawer.
static void sidebar(Ui ui, bool in_drawer) {
  ui.column (
    width: in_drawer ? fill : 240, height: fill,
    bg: in_drawer ? CUI_TRANSPARENT : surface_muted,
    pad: in_drawer ? 0 : 12, gap: 2) {
    if (!in_drawer) ui.row (gap: 10, pad_x: 8, pad_top: 6,
                         pad_bottom: 18) {
      ui.box (width: 28, height: 28, radius: 9,
              bg: foreground, dir: stack,
              align: center,
              justify: center)
        ui.text("C", font: display, size: 16,
                     color: background, line_height: 1.0f);
      ui.text("CUI", font: medium, size: 15, nowrap: true);
      ui.spacer();
      ui.badge(CUI_VERSION_STRING, size: sm);
      ui.tooltip("CUI version");
    }
    ui.scroll (id: "nav", height: fill, gap: 2) {
      ui.nav_section("Components");
      for (int page = 0; page < page_total(); page++) {
        if (page == PAGE_COUNT) {
          ui.gap(10);
          ui.nav_section("Extended");
        }
        if (ui.nav_item(pages[page].name,
              icon: pages[page].icon, selected: current == page,
              group: "pages"))
          go_to(ui, page);
      }
    }
    ui.column (gap: 12, pad: 8) {
      int mode = dark;
      if (ui.segmented("theme", %("Light" "Dark"), mode,
            full_width: true, icons: [sun, moon], size: sm))
        set_theme(ui, mode == 1);
      accent_row(ui);
    }
  }
}

// The command palette that Ctrl K opens: pages and preferences.
static void page_palette(Ui ui) {
  switch (ui.command_palette(palette_open, [
    {title: "Go to Overview", icon: layout_dashboard, group: "Navigation"},
    {title: "Go to Buttons", icon: zap, group: "Navigation"},
    {title: "Go to Inputs", icon: type, group: "Navigation"},
    {title: "Go to Charts", icon: chart_line, group: "Navigation"},
    {title: "Toggle dark mode", icon: moon, group: "Preferences",
     shortcut: "Ctrl J"},
    {title: "Change accent color", icon: palette, group: "Preferences"}])) {
    case 0: go_to(ui, PAGE_OVERVIEW); break;
    case 1: go_to(ui, PAGE_BUTTONS); break;
    case 2: go_to(ui, PAGE_INPUTS); break;
    case 3: go_to(ui, PAGE_CHARTS); break;
    case 4: set_theme(ui, !dark); break;
    case 5:
      accent_index = (accent_index + 1) % CUI_ACCENT_COUNT;
      ui.set_accent((cui_accent) accent_index);
      break;
    default: break;
  }
}

static void draw_page(Ui ui) {
  if (!alone && current != PAGE_OVERVIEW)
    ui.column (gap: 6, pad_bottom: 8)
      ui.heading(pages[current].name, 2);
  // The page's name scopes its ids, so ids on different pages never meet.
  ui.id (pages[current].name) pages[current].draw(ui);
}

// The page with its margins, at most 920 points wide.
static void page_column(Ui ui, bool narrow) {
  ui.column (id: "page", width: fill, max_width: 920,
             pad_x: narrow ? 16 : 40, pad_top: narrow || alone ? 12 : 36,
             pad_bottom: alone ? 24 : 64, gap: 20) {
    if (narrow && !alone) ui.row (gap: 8, width: fill) {
      if (ui.icon_button(menu, tooltip: "Components"))
        drawer = true;
      ui.text("CUI", font: medium, size: 15);
    }
    draw_page(ui);
  }
}

// A page shown alone sits in a frame as tall as the page, inside a web
// page. The program prints the page's height, and the wheel that no
// component uses, in pixels down, for the web page to scroll by.
static cui_id unused_wheel;

static void paint_backdrop(Ui ui, cui_rect area, void *user) =>
  ui.wheel_region(unused_wheel, area);

static void report(String what, int value) {
  printf("%s %d\n", what, value);
  fflush(stdout);
}

static void draw_alone(Ui ui, bool narrow) {
  static int height;
  ui.box (width: fill, height: fill, dir: stack, bg: background) {
    // Behind the page, the backdrop takes the wheel only where nothing
    // in front of it can use it.
    unused_wheel = ui.make_id("unused-wheel");
    ui.canvas("backdrop", fill, fill, paint_backdrop, NULL, 0);
    cui_vec2 wheel;
    if (ui.wheel_take(unused_wheel, wheel))
      report("wheel", round(-wheel.y * 100));
    ui.scroll (id: "main", width: fill, height: fill)
    ui.row (width: fill, justify: center, align: start)
      page_column(ui, narrow);
  }
  int page = ceil(ui.get_rect(ui.make_id("page")).h);
  if (page != height) report("height", height = page);
}

static void draw(Ui ui) {
  if (!ui.wants_keyboard()) {
    if (!alone && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_K))
      palette_open = !palette_open;
    if (ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_J)) set_theme(ui, !dark);
  }
  // Below 760 points the page list moves into a drawer behind a button.
  bool narrow = ui.viewport_size().x < 760;
  if (!narrow) drawer = false;
  if (alone) draw_alone(ui, narrow);
  else ui.row (width: fill, height: fill, align: stretch, bg: background) {
    if (!narrow) {
      sidebar(ui, false);
      ui.separator();
    }
    ui.scroll (id: "main", width: fill, fade_edges: true)
    ui.row (justify: center, align: start)
      page_column(ui, narrow);
  }
  ui.sheet ("CUI", drawer, side: left, size: 280)
    sidebar(ui, true);
  page_palette(ui);
}

// The index of the page that `slug` names, or -1.
static int page_named(String name) {
  for (int page = 0; page < page_total(); page++)
    if (slug(page) == name) return page;
  return -1;
}

/* Draws every page off screen, on a surface tall enough to show a whole
   page. A few frames settle layout, fonts, and opening animations before
   each page is written. */
static int shoot(Path directory) {
  directory.make_dirs();
  int empty = 0;
  for (int page = 0; page < page_total(); page++) {
    Offscreen screen = auto Offscreen.open(1240, 4800);
    current = page;
    for (int frame = 0; frame < 6; frame++) {
      screen.begin();
      draw(screen.ui());
      screen.end();
    }
    screen.write_png(directory.join(String.format("%02d-%s.png", page + 1,
                                                  slug(page))));
    if (!screen.commands()) empty++;
  }
  printf("%d pages drawn to %s, %d empty\n", page_total(), directory, empty);
  return empty ? 1 : 0;
}

static double seconds(void) => Time.monotonic().total_seconds();

/* Prints the mean time to describe a frame of the page `name`, as its
   image is named, and the mean time of a whole frame, over `count` frames
   off screen after 30 that settle layout and animations. */
static int time_page(String name, int count) {
  current = page_named(name);
  if (current < 0) return fprintf(stderr, "no page %s\n", name), 2;
  Offscreen screen = auto Offscreen.open(1240, 4800);
  for (int i = 0; i < 30; i++) {
    screen.begin();
    draw(screen.ui());
    screen.end();
  }
  double describing = 0, start = seconds();
  for (int i = 0; i < count; i++) {
    double before = seconds();
    screen.begin();
    draw(screen.ui());
    describing += seconds() - before;
    screen.end();
  }
  double whole = seconds() - start;
  printf("%s, %d frames\n", name, count);
  printf("  describing a frame  %8.3f ms\n", describing * 1000 / count);
  printf("  whole frame         %8.3f ms\n", whole * 1000 / count);
  return 0;
}

int main(int argc, char **argv) {
  if (argc == 3 && !strcmp(argv[1], "--shots")) return shoot(argv[2]);
  if (argc == 4 && !strcmp(argv[1], "--time"))
    return time_page(argv[2], atoi(argv[3]));
  if (argc >= 3 && !strcmp(argv[1], "--page")) {
    current = page_named(argv[2]);
    if (current < 0) return fprintf(stderr, "no page %s\n", argv[2]), 2;
    alone = true;
    dark = argc == 4 && !strcmp(argv[3], "--dark");
  }

  // One page alone may be as narrow as a phone; the sidebar needs room.
  App app = auto App.open(title: "CUI Gallery", width: 1240, height: 820,
                          min_width: alone ? 320 : 720,
                          min_height: alone ? 320 : 480);
  set_theme(app.ui(), dark);
  while (app.frame()) draw(app.ui());
  return 0;
}
