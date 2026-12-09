#pragma once

/*  social.x -- the gallery's Social and media page */

#include "state.x"
import "x2cui" with Colors;

#include <math.h>

// What a reader changes on a comment.
typedef struct Likes {
  int count;
  bool mine;
} Likes;

// The image components' pictures: in gray before, and in color after.
typedef struct Pictures {
  cui_texture before, after;
} Pictures;

enum { PICTURE_WIDTH = 640, PICTURE_HEIGHT = 400 };
static const double picture_aspect = (double) PICTURE_WIDTH / PICTURE_HEIGHT;

static Likes tomas = { 12, true }, priya = { 3 }, maya;
static double revenue = 48210;
static int slide = 1, deck;
static float split = 0.45;
static cui_image_view view;
static cui_rect crop;

// A slide is: title, description, and background color.
static List slides = %(
  ("Faster exports"
   "A 900 file project now exports in 40 seconds, down from four minutes."
   0x1f2a37)
  ("ARM64 runners"
   "Linux and macOS jobs can run on ARM64 machines in every plan."
   0x0f3d3e)
  ("Shortcuts everywhere"
   "Every action in the editor has a key, listed under Help, Shortcuts."
   0x3a2e22)
  ("Smaller downloads"
   "The desktop app is 38 MB lighter after dropping the bundled browser."
   0x2b2f3a));

// A card is: city and background color.
static List cities = %(("Kyoto" 0xc8553d) ("Lisbon" 0x2d3047)
                       ("Reykjavik" 0x5b8e7d) ("Oaxaca" 0xb7791f)
                       ("Hanoi" 0x1f3a5f));

void page_social(Ui ui) {
  ui.row (gap: 24, align: start, width: fill, wrap: true) {
    ui.column (width: grow(1), min_width: 220, gap: 10) chat(ui);
    ui.column (width: grow(1), min_width: 220, gap: 10) comments(ui);
  }
  section(ui, "Presence", "Who is here now. Hover to spread them out.");
  presence(ui);
  section(ui, "Ticker",
          "A continuous strip of figures. It pauses under the pointer.");
  ticker(ui);
  section(ui, "Carousel",
          "Drag, flick, scroll sideways or use the arrows and dots.");
  carousel(ui);
  Pictures pictures = landscape(ui);
  ui.row (gap: 24, align: start, width: fill, wrap: true) {
    ui.column (width: grow(3), min_width: 280, gap: 10)
      viewer(ui, pictures.after);
    ui.column (width: grow(2), min_width: 240, gap: 10)
      cropper(ui, pictures.after);
  }
  ui.row (gap: 24, align: start, width: fill, wrap: true) {
    ui.column (width: grow(1), min_width: 240, gap: 10) compare(ui, pictures);
    ui.column (width: grow(1), min_width: 260, gap: 10, align: center)
      card_stack(ui);
  }
}

static void chat(Ui ui) {
  section(ui, "Chat",
          "Grouped bubbles, read receipts and a typing indicator.");
  ui.card (gap: 0, pad: 16) {
    ui.chat_divider("Today");
    ui.chat_message("Did the data grid make it into 1.1?",
      author: "Jonas Berg", time: "9:41", last_in_group: false);
    ui.chat_message("I need it for the billing page.",
      author: "Jonas Berg", grouped: true, last_in_group: true);
    ui.chat_message("It did. 2,000 rows scroll at 60 fps on my laptop.",
                    mine: true);
    ui.chat_message("Shift and Ctrl clicks select like a spreadsheet.",
      mine: true, grouped: true, last_in_group: true, status: "Read",
      time: "9:43");
    ui.typing_indicator("Jonas");
  }
}

static void comments(Ui ui) {
  section(ui, "Comments", "Threads with replies, likes and badges.");
  ui.card (gap: 4, pad: 14) {
    ui.comment("c1", "Tomas Rivera",
      "The new numbers match the staging run. I would still test the "
      "import on a large file before Friday.",
      time: "2h", likes: &tomas.count, liked: &tomas.mine, badge: "Author");
    ui.comment("c2", "Priya Nair",
      "Agreed. I have a 2 GB export we can use.",
      time: "1h", depth: 1, likes: &priya.count, liked: &priya.mine);
    ui.comment("c3", "Maya Okafor", "Scheduled it for 3 pm.",
      time: "40m", depth: 1, likes: &maya.count, liked: &maya.mine,
      edited: true);
  }
}

static void presence(Ui ui) {
  ui.row (gap: 24, align: center, wrap: true) {
    ui.presence("here", [
      {name: "Maya Okafor", color: 0x7c5cff},
      {name: "Jonas Berg", color: 0x22c58b},
      {name: "Priya Nair", color: 0xf59e0b},
      {name: "Lena Fischer", color: 0x38bdf8, idle: true},
      {name: "Aiko Tanaka", color: 0xec4899},
      {name: "Daniel Mensah", color: 0x10b981},
      {name: "Rosa Delgado", color: 0xa855f7}], 5, 30);
    ui.counter("rev", revenue, format: "$%.0f", size: 34,
               group_thousands: true);
    if (ui.button("Add a sale", size: sm, icon: plus)) revenue += 1287;
  }
}

static void ticker(Ui ui) {
  ui.ticker("tick", [
    {label: "Revenue", value: "$48.2k", delta: 6.9},
    {label: "Active users", value: "12,408", delta: 3.1},
    {label: "Churn", value: "1.7%", delta: -0.6, lower_is_better: true},
    {label: "Latency", value: "182 ms", delta: -8.4, lower_is_better: true},
    {label: "Builds", value: "1,204", delta: 12},
    {label: "Uptime", value: "99.98%"}]);
}

static void carousel(Ui ui) {
  ui.carousel ("tour", slides.len(), slide, height: 200, auto_advance: 6)
  foreach (List row in slides) ui.carousel_slide () {
    (String title, String description, unsigned color) = row;
    ui.box (width: fill, height: fill, bg: color, radius: 16, pad: 28,
            gap: 8, justify: end) {
      ui.text(title, font: display, size: 24, color: 0xffffff);
      ui.text(description, color: CUI_RGBA(0xffffffc0));
    }
  }
}

static void viewer(Ui ui, cui_texture picture) {
  section(ui, "Image viewer",
          "Wheel to zoom around the pointer, drag to pan, double-click "
          "for 100%.");
  ui.image_viewer("viewer", picture, PICTURE_WIDTH, PICTURE_HEIGHT, view,
                  height: 260);
}

static void cropper(Ui ui, cui_texture picture) {
  section(ui, "Cropper", "Drag the corners; the square keeps its shape.");
  ui.cropper("cropper", picture, PICTURE_WIDTH, PICTURE_HEIGHT, crop,
             aspect: 1, height: 260);
}

static void compare(Ui ui, Pictures pictures) {
  section(ui, "Before and after", "Drag the divider.");
  ui.image_compare("cmp", pictures.before, pictures.after, split,
    height: 230, aspect: picture_aspect);
}

static void card_stack(Ui ui) {
  section(ui, "Card stack", "Flick the top card away, left or right.");
  ui.card_stack (swiped, "deck", 3, width: 260, height: 200)
  for (int k = 0; k < 3; k++) {
    (String city, unsigned color) = cities[(deck + k) % cities.len()];
    ui.card_stack_item (k)
    ui.box (width: fill, height: fill, bg: color, radius: 25, pad: 20,
            justify: end, gap: 4) {
      ui.text(city, font: display, size: 22, color: 0xffffff);
      ui.text("Swipe right to save", size: 13, font: medium,
              color: CUI_RGBA(0xfffffff0));
    }
  }
  if (swiped) {
    deck = (deck + 1) % cities.len();
    ui.toast(swiped > 0 ? "Saved" : "Skipped");
  }
}

// the landscape

/* Returns the landscape's pictures in `ui`, made on first use. A texture
   belongs to one Ui, so the pictures live in its state store. The store
   frees them through `free_pictures` a few seconds after the page is left,
   and they are made again on the way back. */
static Pictures landscape(Ui ui) {
  cui_id id = ui.make_id("landscape");
  Pictures *kept = ui.state(id, sizeof(Pictures));
  if (!kept.before) auto {
    Colors color = landscape_pixels(), gray = grayed(color);
    kept.before = ui.image_create(PICTURE_WIDTH, PICTURE_HEIGHT, gray.data());
    kept.after = ui.image_create(PICTURE_WIDTH, PICTURE_HEIGHT, color.data());
    ui.state_on_free(id, free_pictures);
  }
  return *kept;
}

// CUI calls this, so its first parameter is CUI's own `cui_ctx *`.
static void free_pictures(cui_ctx *context, void *data) {
  Ui ui = context;
  Pictures *pictures = data;
  ui.image_destroy(pictures.before);
  ui.image_destroy(pictures.after);
}

// The landscape's RGBA pixels, row by row from the top.
static Colors landscape_pixels(void) {
  Colors pixels = Colors.of([]);
  for (double y = 0; y < PICTURE_HEIGHT; y++)
    for (double x = 0; x < PICTURE_WIDTH; x++)
      pixels.push(landscape_at(x / PICTURE_WIDTH, y / PICTURE_HEIGHT));
  return pixels;
}

/* The landscape's color at (x, y), each from 0 to 1 across the picture:
   near fields under hazy hills, under a daytime sky with a round sun. */
static cui_color landscape_at(double x, double y) {
  double hills = 0.5 + 0.1 * sin(x * 6 + 0.6) + 0.03 * sin(x * 23);
  double fields = 0.68 + 0.06 * sin(x * 4 + 2.1) + 0.02 * sin(x * 31);
  double sun = hypot((x - 0.72) * picture_aspect, y - 0.24);
  if (y > fields)
    return cui_mix(CUI_RGB(0x4d734d), CUI_RGB(0x3c5e4d),
                   (y - fields) / (1 - fields));
  if (y > hills) return CUI_RGB(0x809994);
  if (sun < 0.063) return CUI_RGB(0xfff7db);
  return cui_mix(CUI_RGB(0x8fb8e0), CUI_RGB(0xe6ebf0), y);
}

// `pixels` in a flat gray, as in an old photograph.
static Colors grayed(Colors pixels) {
  Colors gray = Colors.of([]);
  foreach (cui_color *c in pixels) {
    double luma = (0.3 * c.r + 0.59 * c.g + 0.11 * c.b) / 255;
    gray.push(cui_mix(CUI_RGB(0x0d0d0d), CUI_RGB(0xe6e6e6), luma));
  }
  return gray;
}
