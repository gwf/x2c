/* Disposable editor fixture. Ordinary app labels report CUI results. */
import "x2cui" with App, Ui, CurveKeys, GradientStops, TimelineTracks;

int main(void) {
  App app = auto App.open(title: "Motion", width: 740, height: 780);
  static CurveKeys keys = CurveKeys.of([
    {x: 0, y: 0}, {x: 1, y: 0.5f}, {x: 2, y: 1}]);
  static GradientStops stops = GradientStops.of([
    {pos: 0, color: {r: 0, g: 0, b: 0, a: 255}},
    {pos: 0.5f, color: {r: 255, g: 128, b: 0, a: 255}},
    {pos: 1, color: {r: 255, g: 255, b: 255, a: 0}}]);
  static ArrayDbl events = [1, 3, 6];
  static int key = 1, stop = 1, event = 0;
  static cui_curve_key slide[5] = {
    cui_curve_key.of(x: 0, y: 0), cui_curve_key.of(x: 2, y: 80),
    cui_curve_key.of(x: 6, y: 100) };
  static bool chosen[5];
  static cui_timeline_clip audio[2] = {
    cui_timeline_clip.of(start: 0.5f, end: 2, name: "Intro"),
    cui_timeline_clip.of(start: 3, end: 5, offset: 0.5f, name: "Theme") };
  static TimelineTracks tracks = TimelineTracks.of([
    {name: "Scene"},
    {name: "Position", depth: 1, keys: slide, key_count: 3,
     key_capacity: 5, key_selected: chosen},
    {name: "Audio", depth: 1, clips: audio, clip_count: 2}]);
  static float time = 1, from = 0, to = 6;
  static int curves, colors, jobs, moves, selections, seeks, plays;
  static String last = "Ready";
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "motion", width: fill, height: fill) {
      ui.label(%"Curve $curves Gradient $colors Events $jobs Timeline $moves");
      ui.label(%"Selections $selections Seeks $seeks Plays $plays");
      ui.label(last);
      cui_curve_result c = ui.curve_editor("Ease", keys, x_max: 2,
        y_min: -1, y_max: 1, selected: &key);
      if (c.changed) {
        curves++;
        last = %"Curve added $(c.added) removed $(c.removed)";
      }
      cui_gradient_result g = ui.gradient_editor("Sunset", stops, selected: &stop);
      if (g.changed) {
        colors++;
        last = %"Gradient added $(g.added) removed $(g.removed)";
      }
      cui_event_track_result e = ui.event_track("Cues", events, 0, 8,
        step: 0.25, selected: &event);
      if (e.changed) {
        jobs++;
        last = %"Event added $(e.added) removed $(e.removed)";
      }
      cui_timeline_editor_result t = ui.timeline_editor("Shot", tracks, time,
        end: 6, fps: 24, toggles: true, in: &from, out: &to);
      if (t.changed) {
        moves++;
        last = %"Key $(t.added_key) removed $(t.removed_keys) clip $(t.clip) removed $(t.removed_clips) toggled $(t.toggled)";
      }
      if (t.selection_changed) selections++;
      if (t.time_changed) seeks++;
      if (t.play_toggled) plays++;
      ui.label(%"Playhead $time Range $from to $to");
      ui.timeline_item("Exported", time: "12:30", description: "Draft preview", last: true);
    }
  }
  return 0;
}
