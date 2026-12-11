#pragma once
import "app_crash" with AppCrash;
import "x2cui" with Ui;

// Draw before the normal content so the notice occupies its own row.
class AppCrashNotice struct {
  AppCrash report;
  char *message, *support;
  bool preview;
} *;

AppCrashNotice AppCrashNotice.new(String id, String executable, String name, String support) {
  AppCrashNotice notice = xcalloc(1, sizeof *notice);
  notice.report = AppCrash.new(id, executable);
  notice.message = strdup(String.format("%s closed unexpectedly.", name));
  if (support && support.startswith("https://")) notice.support = strdup(support);
  return notice;
}

void AppCrashNotice.free(AppCrashNotice notice) {
  if (!notice) return;
  notice.report.free();
  free(notice.message);
  free(notice.support);
  xfree(notice);
}

void AppCrashNotice.draw(AppCrashNotice notice, Ui ui) {
  Symbol phase = notice.report.phase();
  if (phase == <checking>) ui.request_wakeup(0.1);
  if (phase != <available>) return;
  bool show = true;
  ui.column (id: "app-crash-notice", width: fill) {
    if (ui.banner(String.new(notice.message), show, action: "View Report", dismissible: true))
      notice.preview = true;
  }
  if (notice.preview) {
    String text = notice.report.text();
    ui.dialog ("Crash Report", notice.preview, width: 600) {
      ui.scroll (id: "crash-report-text", width: fill, height: 220)
        ui.text(text, width: fill);
      ui.dialog_footer () {
        if (ui.button("Copy Report")) ui.set_clipboard_text(text);
        if (notice.support && ui.button("Open Support Page")) cui_app_open_url(notice.support);
        if (ui.button("Close")) notice.preview = false;
      }
    }
    if (!notice.preview) show = false;
  }
  if (!show) notice.report.dismiss();
}

/** Let the toolkit handle preview input and pointer events over the banner,
    while custom editors/canvases continue to receive ordinary input. */
bool AppCrashNotice.owns_input(AppCrashNotice notice, Ui ui, const cui_input_event *event) {
  if (!notice) return false;
  if (notice.preview) return true;
  if (notice.report.phase() != <available>) return false;
  if (event.kind != CUI_INPUT_MOUSE_MOVE && event.kind != CUI_INPUT_MOUSE_BUTTON &&
      event.kind != CUI_INPUT_SCROLL) return false;
  cui_vec2 p = event.kind == CUI_INPUT_MOUSE_MOVE ? event.position : cui_mouse_pos(ui);
  cui_rect box = cui_get_rect(ui, cui_make_id(ui, "app-crash-notice"));
  return p.x >= box.x && p.x < box.x + box.w && p.y >= box.y && p.y < box.y + box.h;
}
