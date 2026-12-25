// The x2cui gallery pages the site shows, in reading order. A page's slug
// is the name `gallery --page` accepts, and `file` is its source under
// packages/x2cui/examples/gallery/.
export type GalleryPage = {
  slug: string;
  title: string;
  file: string;
  description: string;
};

export type GalleryGroup = { name: string; pages: GalleryPage[] };

const page = (slug: string, title: string, file: string,
              description: string): GalleryPage =>
  ({ slug, title, file, description });

export const galleryGroups: GalleryGroup[] = [
  { name: "Basics", pages: [
    page("buttons", "Buttons", "buttons.x",
      "Variants, sizes, loading states, button groups, segmented controls and a dropdown menu."),
    page("inputs", "Inputs", "inputs.x",
      "Text fields with hints and errors, tags, verification codes, selects, a date picker and a color picker."),
    page("selection", "Selection", "selection.x",
      "Checkboxes, switches, radio groups and cards, sliders, chips and a rating."),
    page("navigation", "Navigation", "navigation.x",
      "Tabs, a breadcrumb, pagination and a stepper."),
    page("overlays", "Overlays", "overlays.x",
      "Dialogs, a sheet, a command palette, popovers, a context menu, toasts and tooltips."),
    page("feedback", "Feedback", "feedback.x",
      "Alerts, badges and avatars."),
  ] },
  { name: "Data", pages: [
    page("data-display", "Data display", "data.x",
      "A sortable table, groups you can fold, a tree, a list you can reorder and a virtual list of ten thousand rows."),
    page("data-grid", "Data grid", "grid.x",
      "A filter bar, a sortable data grid and a tree table with drag and drop."),
    page("charts", "Charts", "charts.x",
      "Line, bar, donut and stacked bar charts, with gauges."),
    page("more-charts", "More charts", "viz.x",
      "Heatmaps, a treemap, radar, funnel, waffle and sankey charts, activity rings and a scatter plot."),
    page("instruments", "Instruments", "instruments.x",
      "Readouts, dot-matrix charts and displays, and an event track."),
  ] },
  { name: "Workflows", pages: [
    page("actions", "Actions", "actions.x",
      "Split buttons, toggle groups, reactions, a user menu, swipe actions and a speed dial."),
    page("smart-inputs", "Smart inputs", "smart_inputs.x",
      "Inline editing, scrub fields, money and affixed fields, a shortcut recorder and an emoji picker."),
    page("pickers", "Pickers", "pickers.x",
      "Multi-select, a date range, time, wheels, a dial, a ruler and a histogram."),
    page("capture", "Capture", "capture.x",
      "A drop zone, an avatar upload and a signature pad."),
    page("disclosure", "Disclosure", "disclosure.x",
      "Hover cards, confirm popovers, expandable text and cards, a countdown and a checklist."),
    page("reader", "Reader", "reader.x",
      "A long document with a table of contents that follows the reader."),
    page("planning", "Planning", "planning.x",
      "A kanban board, week and month calendars and a Gantt chart."),
    page("board", "Board", "board.x",
      "A publishing plan with movable cards, editable arrows and context menus."),
    page("developer-tools", "Developer tools", "devtools.x",
      "A trace viewer, a network waterfall, dependency and commit graphs, JSON selection and a key map."),
  ] },
  { name: "Media and motion", pages: [
    page("ai", "AI", "ai.x",
      "A conversation, an agent plan, a voice orb and prompt suggestions."),
    page("social-and-media", "Social and media", "social.x",
      "Chat, comments, presence, a carousel, an image viewer and cropper, and a before and after slider."),
    page("motion", "Motion", "motion.x",
      "Text effects, spotlight cards, loaders, a dock, control tiles and a waveform."),
    page("audio", "Audio", "audio.x",
      "Knobs, a fader and a level meter."),
    page("voice", "Voice", "voice.x",
      "A voice note, a voice session and a waveform."),
    page("creative-controls", "Creative controls", "creative.x",
      "Status tags, ratios, gradient sliders and a palette."),
    page("loading-and-patterns", "Loading and patterns", "loading.x",
      "Spinners, job status, progress, placeholders and a veil."),
  ] },
];

export const galleryPages = galleryGroups.flatMap(group => group.pages);
