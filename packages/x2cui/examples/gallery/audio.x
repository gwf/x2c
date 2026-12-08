#pragma once

/*  audio.x -- the gallery's Audio page */

#include <math.h>

#include "state.x"

static float cutoff = 1800, resonance = 0.3, attack = 12, pan = 0.15;
static List tracks = %("Kick" "Snare" "Bass" "Keys" "Vocals" "FX");
// A fader writes its gain through a reference, and an element of a packed
// ArrayFloat is not addressable, so the gains are a C array.
static float gains[] = { -4, -9, 0, -15, -6, -2 };
static ArrayFloat master = [0, 0], stereo = [0, 0];
static int tour = -1;
static TourSteps tour_steps = TourSteps.of([
  {title: "Turn a knob", placement: bottom_start,
   body: "Drag up and down. Hold Shift for fine steps, double-click to "
         "reset."},
  {title: "Watch the levels", placement: top_start,
   body: "Bars fall back after each peak; the mark above them holds the peak "
         "a moment."},
  {title: "Ride the faders", placement: left_start,
   body: "Click a fader, then use the wheel or the arrow keys."}]);

void page_audio(Ui ui) {
  if (ui.button("Take the tour", icon: sparkles, variant: outline)) tour = 0;
  double now = ui.time();
  ui.row (gap: 16, wrap: true, align: start) {
    synth(ui, now);
    mixer(ui, now);
  }
  if (tour >= 0) ui.tour("audio-tour", tour_steps, tour);
}

// Four knobs over the master bus meter: the kick left, the vocals right.
static void synth(Ui ui, double now) {
  ui.card (gap: 16, min_width: 280) {
    ui.heading("Synth", 4);
    ui.row (gap: 14, wrap: true) {
      ui.knob("Cutoff", cutoff, 20, 20000, unit: "Hz", log_scale: true,
              reset: 1000);
      tour_steps[0].target = ui.last_id();
      ui.knob("Resonance", resonance, 0, 1, format: "%.2f");
      ui.knob("Attack", attack, 1, 2000, unit: "ms", log_scale: true,
              reset: 10);
      ui.knob("Pan", pan, -1, 1, bipolar: true, format: "%+.2f");
    }
    master[0] = 1.4 * track_level(0, now);
    master[1] = 1.3 * track_level(4, now);
    // The page ignores the result, so the method stands in for the macro.
    ui.level_meter("master", master, horizontal: true, length: 240,
                   scale: true, segmented: true);
    tour_steps[1].target = ui.last_id();
  }
}

// A fader for each track, with the track's meter beside it.
static void mixer(Ui ui, double now) {
  ui.card (dir: row, gap: 8, wrap: true)
  for (int k = 0; k < tracks.len(); k++) ui.id (k) {
    String name = tracks[k];
    ui.fader(name, gains[k], -48, 6, unit: "dB", length: 180,
             ticks: k == 0 ? [6, 0, -6, -12, -24, -48] : NULL,
             meter: track_meter(k, now), meter_channels: 2);
    if (k == 2) tour_steps[2].target = ui.last_id();
  }
}

/* Track `track`'s left and right levels at `time`, as linear sample
   peaks. They are written into `stereo`, which CUI copies during the call
   that reads it. The right channel runs a twelfth of a second ahead. */
static ArrayFloat track_meter(int track, double time) {
  stereo[0] = track_level(track, time);
  stereo[1] = track_level(track, time + 1.0 / 12);
  return stereo;
}

/* A hit on each beat that decays until the next. Each track has its own
   tempo, phase, and loudness; later tracks are louder and decay faster. */
static float track_level(int track, double time) {
  double tempo = 1.8 + 0.2 * track;
  double beat = fmod(time * tempo + 0.31 * track, 1);
  return (0.3 + 0.1 * track) * (0.2 + 0.8 * exp(-beat * (2.5 + track)));
}
