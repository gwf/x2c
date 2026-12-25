/* Optional public-API probe, shared by native and WebAssembly builds. */
#include <cui/cui.h>
#include <cui/cui_render.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

static cui_id button;
static const char *button_help = "Perform action";
static const char *long_label = "A long truncated label whose complete text is hover help";

static void widgets(cui_ctx *ui) {
    cui_column_begin(ui, &(cui_box){ .pad = 10, .gap = 12 });
    cui_button_ex(ui, "Action", NULL);
    button = cui_last_id(ui);
    if (button_help) cui_tooltip(ui, button_help);
    cui_text_ex(ui, long_label, &(cui_text_opts){ .nowrap = true, .width = CUI_PX(70) });
    cui_box_end(ui);
}

static void frame(cui_ctx *ui, float dt) {
    cui_begin_frame(ui, dt);
    widgets(ui);
    cui_end_frame(ui);
}

static void hover(cui_ctx *ui, cui_id id) {
    cui_rect r = cui_get_rect(ui, id);
    assert(r.w > 0 && r.h > 0);
    cui_input_mouse_move(ui, r.x + r.w / 2, r.y + r.h / 2);
}

/* Read the same footer before or after widgets, as embedding applications do. */
static void footer_frame(cui_ctx *ui, bool early, char *shown) {
    cui_begin_frame(ui, 0.1f);
    if (early) snprintf(shown, 256, "%s", cui_hover_hint(ui));
    widgets(ui);
    if (!early) snprintf(shown, 256, "%s", cui_hover_hint(ui));
    cui_end_frame(ui);
}

static void removed_help(cui_ctx *ui, bool early, const char *replacement) {
    char shown[256];
    button_help = "Perform action";
    for (int i = 0; i < 10; i++) footer_frame(ui, early, shown);
    assert(!strcmp(shown, "Perform action"));
    assert(!cui_needs_redraw(ui));
    button_help = replacement;
    footer_frame(ui, early, shown);
    if (early || !replacement) assert(!strcmp(shown, "Perform action"));
    else assert(!*shown);
    if (early || !replacement) assert(cui_needs_redraw(ui));
    int followups = 0;
    while (cui_needs_redraw(ui) && followups++ < 6) footer_frame(ui, early, shown);
    if (early || !replacement) assert(followups > 0);
    assert(followups < 6 && !*shown);
    assert(!cui_needs_redraw(ui) && cui_next_wakeup(ui) < 0);
    footer_frame(ui, early, shown);
    assert(!*shown && !cui_needs_redraw(ui) && cui_next_wakeup(ui) < 0);
}

int main(void) {
    cui_sw_renderer *renderer = cui_sw_create();
    cui_ctx *ui = cui_create(&(cui_ctx_desc){ .renderer = cui_sw_iface(renderer) });
    cui_set_viewport(ui, 400, 240, 1);
    cui_set_reduced_motion(ui, true);
    frame(ui, 0.016f);
    hover(ui, button);
    cui_begin_frame(ui, 0.016f);
    assert(!*cui_hover_hint(ui));
    widgets(ui);
    assert(!strcmp(cui_hover_hint(ui), "Perform action"));
    cui_end_frame(ui);
    int cold_vertices = cui_get_draw_data(ui)->vertex_count;
    for (int i = 0; i < 8; i++) frame(ui, 0.1f);
    assert(cui_get_draw_data(ui)->vertex_count > cold_vertices);

    /* Switching off removes an already visible bubble in the next draw. */
    cui_set_tooltips_enabled(ui, false);
    frame(ui, 0.016f);
    assert(cui_get_draw_data(ui)->vertex_count == cold_vertices);
    assert(!strcmp(cui_hover_hint(ui), "Perform action"));
    cui_set_tooltips_enabled(ui, false);
    cui_begin_frame(ui, 0.016f);
    assert(!strcmp(cui_hover_hint(ui), "Perform action"));
    widgets(ui);
    cui_end_frame(ui);

    /* A footer before a late label gets one redraw when that help changes. */
    cui_rect r = cui_get_rect(ui, button);
    cui_input_mouse_move(ui, r.x + 15, r.y + r.h + 18);
    cui_begin_frame(ui, 0.016f);
    assert(!*cui_hover_hint(ui));
    widgets(ui);
    assert(!strcmp(cui_hover_hint(ui), long_label));
    cui_end_frame(ui);
    assert(cui_needs_redraw(ui));
    cui_begin_frame(ui, 0.016f);
    assert(!strcmp(cui_hover_hint(ui), long_label));
    widgets(ui);
    cui_end_frame(ui);
    for (int i = 0; i < 6; i++) frame(ui, 0.2f);
    assert(!cui_needs_redraw(ui));
    assert(cui_next_wakeup(ui) < 0);

    cui_input_mouse_button(ui, 0, true);
    cui_begin_frame(ui, 0.016f);
    assert(!*cui_hover_hint(ui));
    widgets(ui);
    cui_end_frame(ui);
    cui_input_mouse_button(ui, 0, false);
    cui_input_mouse_leave(ui);
    cui_begin_frame(ui, 0.016f);
    assert(!*cui_hover_hint(ui));
    widgets(ui);
    assert(!*cui_hover_hint(ui));
    cui_end_frame(ui);
    cui_input_mouse_move(ui, 390, 230);
    frame(ui, 0.016f);
    assert(!*cui_hover_hint(ui));

    cui_set_tooltips_enabled(ui, true);
    hover(ui, button);
    for (int i = 0; i < 8; i++) frame(ui, 0.1f);
    assert(cui_get_draw_data(ui)->vertex_count > cold_vertices);
    cui_set_tooltips_enabled(ui, false);
    /* Keep a complete character on the boundary, or omit all of it. A
     * stable truncated hint read before submission must let the app sleep. */
    char label[257], shown[256];
    memset(label, 'A', 254);
    strcpy(label + 254, "\xc3\xa9");
    button_help = label;
    for (int i = 0; i < 10; i++) footer_frame(ui, true, shown);
    assert(strlen(shown) == 254 && !memcmp(shown, label, 254));
    assert(!cui_needs_redraw(ui));
    strcpy(label + 253, "\xc3\xa9");
    footer_frame(ui, true, shown);
    assert(cui_needs_redraw(ui));
    footer_frame(ui, true, shown);
    assert(!strcmp(shown, label));
    assert(!cui_needs_redraw(ui));

    removed_help(ui, true, NULL);
    removed_help(ui, false, NULL);
    removed_help(ui, true, "");
    removed_help(ui, false, "");
    cui_destroy(ui);
    cui_sw_destroy(renderer);
    puts("hover help: default bubbles, immediate hide, active/passive hints, late redraw, removal/empty expiry, idle, departure passed");
    return 0;
}
