#pragma once

/*  overlays.x -- the gallery's Overlays page */

#include "state.x"

static bool editing, notifying, deleting, searching;
static TextField name = TextField.of("Maya Okafor", 64);
static TextField email = TextField.of("maya@fieldwork.studio", 96);
static bool public_profile = true, comments = true, mentions = true, digest;
static bool only_active = true, archived;
static float minimum_score = 40;

// The dialogs, the sheet and the palette that the first card's buttons open.
static void windows(Ui ui) {
  ui.dialog ("Edit profile", editing,
      description: "Changes are visible to your team.") {
    ui.input("dlg-name", name, label: "Name");
    ui.input("dlg-email", email, label: "Email", icon: mail);
    ui.switch("Public profile", public_profile);
    ui.dialog_footer () {
      if (ui.button("Cancel")) editing = false;
      if (ui.button("Save changes", variant: primary)) {
        editing = false;
        ui.toast("Profile updated", tone: success);
      }
    }
  }
  ui.dialog ("Delete this project?", deleting,
      description: "This removes the project and its history for "
                   "everyone. You cannot undo this.",
      width: 400)
  ui.dialog_footer () {
    if (ui.button("Cancel##confirm")) deleting = false;
    if (ui.button("Delete project", variant: danger)) {
      deleting = false;
      ui.toast("Project deleted", tone: danger, action: "Undo");
    }
  }
  ui.sheet ("Notifications", notifying,
      description: "Choose what we tell you about.") {
    ui.switch("Comments", comments,
      description: "When someone replies to you.");
    ui.switch("Mentions", mentions,
      description: "When someone mentions you.");
    ui.switch("Weekly digest", digest,
      description: "A summary every Monday.");
    ui.separator();
    ui.label("Recent");
    ui.list_item("Jonas commented on Release 1.0",
      avatar: "Jonas Berg", subtitle: "2 minutes ago");
    ui.list_item("Priya invited you to Engines",
      avatar: "Priya Nair", subtitle: "1 hour ago");
  }
  int chosen = ui.command_palette(searching, [
    {title: "New project", icon: plus, group: "Actions", shortcut: "Ctrl N"},
    {title: "Invite teammate", icon: user_plus, group: "Actions"},
    {title: "Open settings", icon: settings, group: "Actions",
     shortcut: "Ctrl ,"},
    {title: "Toggle dark mode", icon: moon, group: "Preferences"}]);
  if (chosen >= 0) {
    String query = ui.command_palette_query();
    ui.toast("Command chosen", description: query.len() ? %"Search for $query"
                                                        : NULL);
  }
}

void page_overlays(Ui ui) {
  section(ui, "Dialogs and sheets",
          "Esc or a click outside closes them. Focus stays inside.");
  ui.card ()
  ui.row (gap: 8, wrap: true) {
    if (ui.button("Edit profile", icon: pencil))
      editing = true;
    if (ui.button("Open sheet", icon: panel_left))
      notifying = true;
    if (ui.button("Delete project", variant: danger,
                                    icon: trash_2))
      deleting = true;
    if (ui.button("Command palette",
          variant: outline, icon: command,
          tooltip: "Search everything", shortcut: "Ctrl K"))
      searching = true;
  }
  section(ui, "Popover and context menu", NULL);
  ui.card (gap: 16) {
    ui.row (gap: 8, wrap: true) {
      if (ui.button("Filters", icon: filter))
        ui.popover_toggle("filters");
      ui.popover ("filters", width: 280) {
        ui.label("Filter results");
        ui.checkbox("Only active", only_active);
        ui.checkbox("Include archived", archived);
        ui.slider("Minimum score", minimum_score, 0, 100,
                  show_value: true);
        ui.row (gap: 8, justify: end) {
          if (ui.button("Apply", variant: primary,
                                 size: sm))
            ui.popover_close("filters");
        }
      }
    }
    ui.card (muted: true, id: "ctx-area", pad: 28,
             align: center, hoverable: true) {
      ui.icon(ellipsis, 18, text_muted);
      ui.text("Right click this area",
        color: text_secondary, align: center);
    }
    ui.context_menu ("ctx") {
      ui.menu_item("Cut", icon: scissors,
                          shortcut: "Ctrl X");
      ui.menu_item("Copy", icon: copy, shortcut: "Ctrl C");
      ui.menu_item("Paste", icon: clipboard,
                            shortcut: "Ctrl V");
      ui.menu_separator();
      ui.menu_item("Delete", icon: trash_2, danger: true);
    }
  }
  section(ui, "Toasts", "They stack, expand on hover and pause while you "
                        "read.");
  ui.card ()
  ui.row (gap: 8, wrap: true) {
    if (ui.button("Save profile"))
      ui.toast("Changes saved",
        description: "Your profile is up to date.",
        tone: success);
    if (ui.button("Upload a 30 MB file"))
      ui.toast("Upload failed",
        description: "The file is larger than 25 MB.",
        tone: danger);
    if (ui.button("Archive a message"))
      ui.toast("Message archived", action: "Undo");
    if (ui.button("Check for updates"))
      ui.toast("Update available",
        description: "Version 1.1 is ready to install.",
        tone: info);
  }
  section(ui, "Tooltips", NULL);
  ui.card ()
  ui.row (gap: 4, wrap: true) {
    ui.icon_button(bold, tooltip: "Bold",
                                  shortcut: "Ctrl B");
    ui.icon_button(italic, tooltip: "Italic",
                                    shortcut: "Ctrl I");
    ui.icon_button(underline, tooltip: "Underline",
                                       shortcut: "Ctrl U");
    ui.separator();
    ui.icon_button(align_left, tooltip: "Align left");
    ui.icon_button(list, tooltip: "Bulleted list");
    ui.icon_button(link, tooltip: "Insert link");
  }
  windows(ui);
}
