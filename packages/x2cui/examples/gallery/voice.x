#pragma once

/*  voice.x -- the gallery's Voice page

    The page makes up its voice levels and plays no audio.
*/

#include <math.h>

#include "state.x"

// The number of levels in a clip.
enum { CLIP = 120 };

// The session's turns, in the order the segmented control lists them.
enum { LISTENING, THINKING, SPEAKING };

// A clip of loudness, 0 to 1: you speak the first half, the reply the rest.
static ArrayFloat levels = speech();
static ArrayChar owners = halves();

// What the session strip shows while thinking, and while the mic is muted.
static ArrayFloat silence = flat(CUI_VOICE_SILENT), hush = flat(0);

static cui_voice_note note = cui_voice_note.of(
  levels: levels, duration: 12, speed: 1);
static int turn = LISTENING;
static bool mic_muted;
static float progress = 0.3;

void page_voice(Ui ui) {
  play(ui);
  section(ui, "Voice note", "Play, seek, and change speed. This demo "
                            "animates levels without playing audio.");
  ui.voice_note("message", note, width: fill);
  section(ui, "Voice session", "Choose a state, mute the microphone, "
                               "or end the simulated session.");
  ui.segmented("voice-state", %("Listening" "Thinking" "Speaking"), turn);
  int event = ui.voice_session("session", session_state(), heard(),
    transcript: "A preview of a spoken conversation.",
    muted: &mic_muted, you: "You", assistant: "Guide");
  if (event & CUI_VOICE_SESSION_END) {
    turn = LISTENING;
    mic_muted = false;
    ui.toast("Session ended",
             description: "The demo is ready to start again.");
  }
  section(ui, "Waveform",
          "Click or drag to seek. Focus the strip and use arrow keys.");
  ui.voice_wave("clip", levels, progress: &progress, owners: owners);
  ui.muted(%"Position: $((int) (progress * 100))%");
}

// Moves the note's position on while it plays, as an audio player would.
static void play(Ui ui) {
  static double last;
  double now = ui.time();
  if (note.playing) {
    if (last) note.position += (now - last) * note.speed;
    if (note.position >= note.duration) {
      note.position = 0;
      note.playing = false;
    }
    ui.request_wakeup(1 / 30.0);
  }
  last = now;
}

// What the session says it is doing: the turn, unless the mic is muted.
static cui_voice_state session_state(void) {
  if (mic_muted) return CUI_VOICE_MUTED;
  if (turn == THINKING) return CUI_VOICE_THINKING;
  if (turn == SPEAKING) return CUI_VOICE_SPEAKING;
  return CUI_VOICE_LISTENING;
}

// What the strip hears: no sound while thinking, and none from a muted mic.
static ArrayFloat heard(void) {
  if (turn == THINKING) return silence;
  return mic_muted ? hush : levels;
}

// Bursts of loudness, like syllables, between 0.15 and 0.9.
static ArrayFloat speech(void) {
  ArrayFloat clip = [];
  for (int i = 0; i < CLIP; i++)
    clip.push(0.15 + 0.75 * fabs(sin(i * 0.37) * cos(i * 0.13)));
  return clip;
}

static ArrayChar halves(void) {
  ArrayChar voices = [];
  for (int i = 0; i < CLIP; i++)
    voices.push(i < CLIP / 2 ? CUI_VOICE_YOU : CUI_VOICE_REPLY);
  return voices;
}

static ArrayFloat flat(float level) {
  ArrayFloat clip = [];
  for (int i = 0; i < CLIP; i++) clip.push(level);
  return clip;
}
