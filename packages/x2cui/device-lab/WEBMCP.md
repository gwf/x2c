# From Device Lab to an agent-driven x2c IDE

> The IDE moved to the separate [x2c.build](https://x2c.build/) project on
> 2026-12-22, and its work continues there. The IDE sections below are the
> original proposal. The Device Lab experiment remains in this repository.

**Original goal.** Extend this experiment into the x2c IDE so a
developer and an agent can work in the same open project. The agent should
be able to explain a compiler error, propose an edit, run the revised program
and check its behavior while the developer watches and can intervene.
Keep editing, compilation and execution in the browser. Require no x2c
application server. Device Lab remains a working example.

This is an internal engineering record. Update it as we test actual browser
and agent combinations. No IDE tools ship with this example.

## What ran on the iPhone

A local MCP client on the Mac used the following path.

    MCP client -> stdio via nc -U -> private Mac socket -> MCP server
    MCP server <-> authenticated WebSocket <-> foreground Device Lab page
    page -> experiment handler -> browser API -> result and timeline

The phone opened the outbound WSS connection to the same HTTPS host.
The Mac served the page and translated MCP calls into a private message
containing a request ID, operation name and arguments. The page returned
the ID with a result or error. The socket accepted no inbound network MCP
connections. This exercised real MCP on the Mac and application commands
on iOS. It did not exercise a browser implementation of WebMCP.

- [tools.mjs](gateway/tools.mjs) lists seven queries and six commands.
  [start.mjs](gateway/start.mjs) registers the MCP tools, validates inputs
  and pairs one page. [query.cjs](gateway/query.cjs) is a working SDK client.
- [link.mjs](gateway/link.mjs) checks foreground consent, runs one approved
  list and handles Stop. [host.js](public/host.js) owns browser operations
  and results. [check.cjs](gateway/check.cjs) exercises that path with mocks.
- A remembered key reconnects only to the same gateway session. Each launch
  requires Connect. Hiding the page or losing the connection disables
  control. The private socket trusts processes running as the Mac user.
  A timeout means the requester stopped waiting. Check state before retrying
  a write. A command may already have taken effect.
- Keep the distinction between requested, approved, running, waiting for
  a person, completed, stopped and unavailable. A successful tool reply
  can mean only that the page accepted a request. An agent cannot supply
  trusted user activation or truthfully confirm that a person heard sound.

The Mac gateway is a development fixture with optional SDK dependencies,
a private socket and a locally trusted certificate. Preserve it as a
reference for clients that speak ordinary MCP. Shipping it to IDE users
would defeat the client-only goal. See the [runbook](README.md).

## What WebMCP requires

WebMCP lets a page describe callable tools to a compatible browser agent.
The IDE owns the operations. The browser or another authorized client
must discover and invoke them. Registering tools neither supplies a model
nor opens a network endpoint for a desktop MCP client.

1. Serve the IDE in a secure context. Register imperative tools against the
   live workspace. The editor is drawn on a canvas, so marking up HTML forms
   cannot express the required edits and runs. Give each tool a precise
   description, a small JSON input schema and an asynchronous handler.
   Return structured results and bounded text. Validate arguments and
   enforce access in the IDE even when the client advertises read-only use.
2. Feature-detect registration. The [draft](https://webmachinelearning.github.io/webmcp/)
   uses `window.toolManager.registerTool`. The
   [Chrome preview](https://developer.chrome.com/docs/ai/webmcp/updates)
   also documents releases with `document.modelContext.registerTool`.
   Use the supported surface once. Check the target build, flags or origin
   trial, result format and cancellation semantics before coding against it.
   Tie registration lifetime to the workspace. The draft describes
   `document.modelContext.getTools()` and tool `execute()` for allowed
   discovery and invocation. Page-side discovery alone does not prove that
   an external agent can reach the tools.
3. Test with an actual agent host that exposes the current tab's tools.
   First prove discovery and a read of the selected draft. If the agent
   speaks only [MCP](https://modelcontextprotocol.io/specification/latest/basic/transports),
   it needs a browser integration or a separate bridge. A polyfill alone
   cannot connect an unrelated desktop client. An ordinary page cannot
   listen as a general HTTP MCP server. WebKit recorded
   [opposition to WebMCP](https://github.com/WebKit/standards-positions/issues/670).
   Keep the IDE usable when registration is absent. Do not assume Safari,
   a Home Screen installation or Wasm Memory64 supplies this integration.
4. Keep tool execution local. A remote agent may still transmit source,
   logs or images to its model provider. Explain that boundary before
   sharing. Fully offline inference would also need a local model and client.

## First IDE delivery

This section is historical. These were proposed operations. The source
references below use x2c dev at `d8dd930a4`. The original Device Lab prototype at bc9783d predates this IDE.
The IDE has since moved to the separate x2c.build project, which provides
agent access. This repository no longer holds those paths. The staging
deployment was not inspected for parity.

| Developer task | Where to connect |
| --- | --- |
| Ask for a compact language or x2cui guide | Bundle short, topic-specific excerpts derived from the book at the IDE revision. Return the revision and section links. |
| List programs and inspect source | Read the selected document and editable buffer in `examples/ide.x`. Include unsaved edits, selection and revision. Label generated C and headers read-only. |
| Propose and apply a change | Show a diff against a named document and expected revision. Reuse the editor's undo, change and save paths. Refuse stale edits and preserve concurrent typing. |
| Run, cancel, stop and inspect diagnostics | Follow `play`, `ide_run` and `ide_poll` through `examples/ide/host.c` into `examples/ide/compiler.mjs`. Return an attempt ID, source revision, phase, diagnostics, log and output. |
| Run tests and inspect the running app | Add explicit fixtures and assertions. Start with console input and expected output. Then provide opt-in guest actions and capture a rendered frame from the active program canvas. |

The site mounts the workspace in `site/src/components/Ide.astro`. Register
tools in the trusted IDE host after startup. Use the x2c frame loop to read
or change editor state. Avoid a second JavaScript copy of the draft, direct
Wasm memory edits or a separate compiler pipeline. A failed build can leave
an older program visible. Identify the running build separately from the
latest attempt. For graphics, `openApp` in `compiler.mjs` creates the live
output iframe. Bind screenshots and actions to that instance and build.
The guest must never acquire the IDE's editing authority.

**First acceptance test.** With a real collaborator connected, open a
broken sample, read the relevant guide and draft, show the diagnostic,
approve one undoable fix, run it and verify the expected output. Type
during a proposed edit and confirm that the outdated patch is rejected.
Cancel a build and verify the old app still runs. Demonstrate the workflow
without the Mac gateway or a hosted x2c backend. Record browser, agent,
versions and which steps required user action.

Keep access scoped to the selected project. Start read-only. Make edits,
execution and capture visible and revocable. Treat source, compiler output
and guest text as untrusted data. Exclude arbitrary JavaScript execution,
shell access and unrestricted file or screen capture. Verify the IDE still
works without an agent. Add graphical assertions after the edit/run loop
works end to end.

## Evidence from Device Lab, December 2026

On one physical iPhone reporting Version/27.3, both Safari and Standalone
completed an agent-requested nine-check sequence with human approvals.
The run included an unavailable QR detector. A later stopped sequence
remained stopped. Manual retries were separate observations. Both synthetic
gateway widths also passed with mocked device APIs.

After Safari website settings were configured, Safari reported camera and
microphone granted at page load. Both returned measurements without a
reported prompt. The same HTTPS origin in Standalone reported prompt for
both. The user confirmed both dialogs and both measurements succeeded.
The remembered Mac pairing survived a standalone relaunch independently.
Keep permission state, actual acquisition and user observations separate.
These are observations on one configuration, not platform guarantees.
