#pragma once

/*  motion.x -- the gallery's Motion page */

#include <math.h>

#include "state.x"

static int replays, selected_tab;
static bool wifi_on = true, hotspot_on, focus_on = true, airshare_on;
static bool dark_appearance = true;
static cui_now_playing song = cui_now_playing.of(
  title: "Low Tide", artist: "Marlow Avenue", art_color: 0xc8553d,
  position: 76, duration: 222, playing: true);
static ArrayFloat clip = clip_peaks(96);
static float played = 0.36;  // the part of the clip played, 0 to 1

void page_motion(Ui ui) {
  section(ui, "Text effects", "A shimmer for pending work, a typewriter for "
                              "streamed text, words that settle into place.");
  text_effects(ui);
  section(ui, "Gradient text and spotlight cards",
          "A light follows the pointer across a card and along its edge. "
          "A beam marks the one card that is live.");
  spotlights(ui);
  section(ui, "Loaders", "Dots, bars, pulse, orbit and grid.");
  ui.row (gap: 36, align: center) {
    ui.loader(style: dots, size: 28);
    ui.loader(style: bars, size: 28);
    ui.loader(style: pulse, size: 28);
    ui.loader(style: orbit, size: 28);
    ui.loader(style: grid, size: 28);
  }
  section(ui, "Dock", "Icons grow as the pointer passes.");
  app_dock(ui);
  ui.row (gap: 28, align: start, width: fill, wrap: true) {
    ui.column (width: grow(1), min_width: 300, gap: 10) control_tiles(ui);
    ui.column (width: grow(1), min_width: 360, gap: 10) media(ui);
  }
}

/* The loudness of a recorded clip, one peak per bar: two slow waves that
   beat against each other, over a floor so that no bar is empty. */
static ArrayFloat clip_peaks(int bars) {
  ArrayFloat peaks = [];
  for (int bar = 0; bar < bars; bar++)
    peaks.push(0.18 + 0.8 * fabs(sin(bar * 0.37) * sin(bar * 0.11 + 1.3)));
  return peaks;
}

// Replay starts the typewriter and the reveal again under a new id.
static void text_effects(Ui ui) {
  ui.card (gap: 18, pad: 20, width: fill) {
    ui.row (gap: 10, align: center) {
      ui.loader(style: dots, size: 22);
      ui.shimmer_text("Thinking about your question\xe2\x80\xa6", size: 15);
    }
    ui.id (replays) {
      ui.typewriter("tw", "CUI draws a full frame in a fraction of a "
                          "millisecond, so text can stream in as fast as it "
                          "arrives.", caret: true, size: 15);
      ui.text_reveal("rv", "The release build finished in 3 minutes 42 "
                           "seconds.", size: 20, font: display);
    }
    ui.row (gap: 8, align: center) {
      ui.text("Deploying to", font: display, size: 26);
      ui.word_rotate("rot", %("staging." "eu-west." "us-east." "all regions."),
                     2.2, font: display, size: 26);
    }
    if (ui.button("Replay", size: sm, icon: rotate_ccw, variant: outline))
      replays++;
  }
}

// Three rendering backends; the beam marks the one deploying now.
static void spotlights(Ui ui) {
  ui.gradient_text("Kiln 2.4", font: display, size: 34, animate: true);
  List backends = %(
    ("Software" "Plain C into a pixel buffer. No GPU needed.")
    ("OpenGL 3.3" "The default on desktop. Deploying now.")
    ("Your own" "The core emits triangles; bring any GPU API."));
  ui.row (gap: 14, align: stretch, width: fill)
  ui.each (List backend in backends) {
    (String title, String blurb) = backend;
    ui.spotlight ("spot", width: grow(1), beam: title == "OpenGL 3.3") {
      ui.text(title, font: medium, size: 15);
      ui.text(blurb, size: 13, color: text_secondary);
    }
  }
}

static void app_dock(Ui ui) {
  ui.row (width: fill, justify: center, height: 110, align: end)
  ui.dock ("dock") {
    if (ui.dock_item(folder, "Files", color: 0x3b82f6, running: true))
      ui.toast("Files");
    ui.dock_item(mail, "Mail", color: 0x0ea5e9, badge: 3, running: true);
    ui.dock_item(calendar, "Calendar", color: 0xef4444);
    ui.dock_item(music, "Music", color: 0xec4899, running: true);
    ui.dock_item(square_terminal, "Terminal", color: 0x27272a);
    ui.dock_item(palette, "Design", color: 0x8b5cf6);
    ui.dock_separator();
    ui.dock_item(settings, "Settings");
    ui.dock_item(trash_2, "Trash");
  }
}

static void control_tiles(Ui ui) {
  section(ui, "Control tiles", "Big toggles for quick settings.");
  ui.box (dir: grid, columns: 2, gap: 10, width: 300) {
    ui.control_tile("Wi-Fi", wifi_on, icon: wifi,
                    detail: wifi_on ? "Home" : "Off");
    ui.control_tile("Hotspot", hotspot_on, icon: radio);
    ui.control_tile("Focus", focus_on, icon: moon,
                    detail: focus_on ? "Until 6 pm" : "Off");
    ui.control_tile("AirShare", airshare_on, icon: share_2,
                    detail: airshare_on ? "Everyone" : "Contacts only");
  }
  ui.control_tile("Dark appearance", dark_appearance, icon: sun, wide: true,
                  width: 300);
}

// The now playing card, a waveform to seek in, and a compact tab bar.
static void media(Ui ui) {
  section(ui, "Now playing", "Artwork, a scrubber and transport.");
  // The card reports its buttons as CUI's player flags, which have no
  // short names.
  if (ui.now_playing("np", song) & CUI_PLAYER_NEXT) ui.toast("Next track");
  if (song.playing)
    song.position = fmod(song.position + ui.delta_time(), song.duration);
  section(ui, "Waveform", "Click or drag to seek.");
  ui.card (pad: 14, gap: 8, width: 360)
  ui.row (gap: 12, align: center, width: fill) {
    ui.icon_button(play, size: sm, variant: secondary);
    ui.box (width: fill) ui.waveform("wave", clip, played, height: 34);
    ui.text("0:42", size: 12, tabular: true, color: text_muted);
  }
  section(ui, "Tab bar", "For compact layouts.");
  ui.tab_bar("tabs", [
    {icon: house, label: "Home"}, {icon: search, label: "Search"},
    {icon: inbox, label: "Inbox", badge: 4}, {icon: user, label: "Profile"}],
    selected_tab, width: 360);
}
