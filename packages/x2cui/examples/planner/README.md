# Project planner

Plan a small magazine issue with the editors, designers and printers.
Every card on the board also appears in **Groups**. Tick **Done** in
either view and watch the counts change.

## Run it

Keep [main.x](main.x), [model.x](model.x) and [view.x](view.x) in one
folder. Run `main.x` as the entry point. Its `module` declaration brings
the other two files into the same program. To customize the starting
project, change the six calls to `add_card` in `sample` in `model.x`
and open a new plan.

For a native build, start in the repository root with x2cui's dependencies
installed.

```sh
make -C packages/x2cui planner
packages/x2cui/builds/planner issue.json
```

## Try a change

1. Open **Groups** and choose **Write feature**. On a phone this opens
   **Details**. On a larger screen use the inspector on the right.
2. In **Connections**, choose **Book press** under **Other card**.
   Type `stock` in **Link label**, then choose **Link cards**.
3. Open **Board** and find the new arrow. Drag the card, then choose
   **Undo** twice to restore the position and remove the link.
4. Try **Add card**, change its group and enter a note. **Fit** shows
   the entire board. **Arrange** lays the cards out again.

You can also drag a handle to another card, drop it on empty space to
create a linked card, or choose a card's pencil to edit it. Pick an
existing connection to rename or remove it. Deleting a card removes its
links in the same undo step. The example holds 48 cards, 96 links and
20 undo steps. Each pair of cards takes one link.

## Files

The app opens `planner.json` in the working directory unless you give
it a different path. Changes save automatically. The app writes a new
copy alongside the old plan with a `.new` suffix before replacing the
plan. If saving fails, check that the directory is writable and look
for a leftover `.new` file. If the original plan cannot be read, the
sample opens with saving disabled.

Treat the browser editor's filesystem as temporary. Saving project source
does not save edits to the running plan. A standalone
[Home Screen web app](../../../../wasm/ui/web-app.md) uses browser
storage for the working directory. Wait for saving to finish before
closing it. Clearing site data can erase those files.

## Check it without a window

```sh
make -C packages/x2cui check-planner
packages/x2cui/builds/planner --shot desktop.png
packages/x2cui/builds/planner --phone phone.png
```

The [test](../../tests/planner.x) checks file handling, undo, touch input,
link editing and dragging. Both image commands render the sample without
reading or writing a plan. For an automated UI check, the board has ID
`plan`. The starting cards **Write feature** and **Book press** have IDs
1 and 3. Connecting them should raise the link count from five to six.
