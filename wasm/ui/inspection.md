# Inspect a running x2cui app

An IDE can request inspection when compiling an interruptible app with
[the browser toolchain](toolchain.mjs). The [host](display.mjs) installs
[the inspection functions](inspect.mjs) on the app's window. They publish
a copy of each completed frame. Keep the app instance and source revision
with each request. Pass an `active` function that returns false when either
changes.

`inspectUI()` returns `{frame, nodes}`. Use the exact `id` and one of the
node's advertised `actions` in `await interactUI({id, action, value}, active)`.
A disabled node has no actions. A response with `delivered: true` means
the control received the action. The app may decline the change. Check
`retained` and read the next snapshot for the result. An unchanged value
returns `unchanged: true`. After an error, inspect again before retrying.

## Repeated parameter editors

Use `ui.id` with a persistent model key around each repeated editor.
`inspectParameters()` lists the visible parameters with their scoped
IDs. These IDs follow CUI's ID stack, including inspector groups. In
`ui.parameters`, the field key is the struct member name and survives
a change to its display label.

```js
const rows = app.inspectParameters().parameters;
const speed = rows.filter(r => r.inspector === "controls" && r.field === "speed");
const result = await app.setParameter({id: speed[1].id, value: 9}, active);
```

Save the ID of the chosen model before reordering. A legacy request with
`inspector` and `field` alone must match exactly one visible parameter.
If two rows share a scoped ID, give their models distinct CUI keys.

## Table sorting

For a `table`, read the child `table_column` nodes. `press` starts with
`descendingFirst` on a new column and reverses an existing sort.
`set_value` accepts a boolean, true for descending. An unsorted sortable
column has `value: null`. A column without a sort target has no actions.
The app still owns the row order and selection. In
[Orders](../../packages/x2cui/examples/orders.x), sort Amount and verify
that the selected order ID stays highlighted. Date cannot be sorted.

## Board links

Call `connect` on the `board` with `[fromItemId, toItemId]`, or
`disconnect` with a numeric `linkId`. Use the model IDs on `board_item`
and `board_link`. The app must poll the corresponding creation or removal
event inside the Board as in [the gallery](../../packages/x2cui/examples/gallery/board.x).

The inspector checks the visible items and links in a fresh frame before
delivering one event at the next poll. It rejects locked or missing
endpoints, self-links and duplicate connections in either direction.
Read-only Boards still allow navigation. `no_connect` prevents new links.
Validate the event against the current model in the application handler.
Inspect the redrawn links after the app accepts or rejects the event.
