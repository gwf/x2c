# Device Lab

[Device Lab and WebMCP](WEBMCP.md) records the working MCP experiment, the
browser requirements and the original proposal for an agent-driven IDE.

This optional example combines an [x2cui app](../examples/device.x),
a [Wasm bridge](../web/device.c) and [browser operations](public/host.js).
The six main checks cover camera, microphone, location, touch and two
kinds of audio playback. Other checks cover sensors, files and accessories.
The optional MCP gateway runs separately from the loopback preview.

## Run

From the repository root with the existing x2c build prerequisites and Emscripten:

    mkdir -p debug
    make build-safe >debug/bootstrap.log 2>&1
    make wasm-runtime
    sh packages/x2cui/device-lab/build.sh
    python3 "$PWD/packages/x2cui/device-lab/serve.py" run

The last command serves the built assets at http://127.0.0.1:48762/ on this Mac.
The browser needs Memory64, JSPI and WebGL 2. Stop with Control-C, or run
the following in another terminal at the repository root.

    python3 "$PWD/packages/x2cui/device-lab/serve.py" stop

The optional checks use Playwright and its headless Chromium. Set
LAB_CHROMIUM to select an existing compatible executable. Node must be
able to resolve playwright locally or through NODE_PATH. The checks use
synthetic inputs and need no OS grants.
Run from packages/x2cui with the server already running.

    node device-lab/check.cjs
    DESKTOP=1 node device-lab/check.cjs

## Reading a report

Review & export ends any active test. It shows the exact text used for
the file download and the system share sheet. Sharing requires a user
action and browser support. The browser controls the download location.
The ordinary preview sends no report to a server. A connected Mac can
read a separate diagnostic report. A selected share destination receives the
text, including any notes. Avoid private information in notes.

The report includes the last attempt for each check and the first completed
permission observation on retry. Measured refers to
the operation in the detail line. A text match does not establish which
input method supplied the text. Selected means that a picker supplied
metadata or a handle. Reported is a user observation, including a negative
one. A blocked request can reflect browser policy or prompt dismissal.
A skipped or inconclusive experiment says nothing about hardware support.

A fresh load clears all results. Optional local permission history retains
one previous snapshot for the same storage context. It excludes results,
notes, files, media, coordinates, clipboard contents and device identifiers.
The browser may remove this history. A browser permission query can return
unknown. The user supplies the separate prompt observation. Browser grants
and OS permission lifetimes remain outside this application's control.

The file and folder checks use the x2cui browser file input. Folder selection
reports whether the browser returned files. Empty folders supply no file entries.

## What to learn before defining a library API

The x2cui frame loop controls the sequence and displays results. HTML
buttons initiate browser calls directly during a user gesture. The host
maps a request to one active operation and discards late results. Stopping
a pending camera request cannot dismiss a browser prompt. A stream that
arrives after cancellation must still be closed.

Compare a repeated check with a fresh launch at the same origin. Separate
Safari tabs and standalone launches in the evidence. A useful future API
would distinguish a permission observation, an acquisition attempt and
a live stream. A camera app could reuse a live stream across visible UI
changes, then release it on explicit stop or backgrounding. A stream
cannot be kept across process termination. This lab caps sampling at
five seconds and never starts capture from stored state.

## Audio diagnostics (v3)

Start with the normal microphone check. The optional access-only check
requests a track without attaching Web Audio. It cannot establish that
samples are arriving. The optional mode control requests play-and-record
for microphone capture or playback for sound, when supported. Cleanup
restores the previous mode. Generated notes and audio file playback each
require a user response. Playback completion alone cannot prove audibility.

A visible page reuses a suspended AudioContext. The host checks clock
progress and tries one recovery per attempt. A stalled context is
discarded. The next explicit start creates a new one. Hiding the page
stops capture and closes the context. Returning does not reopen devices.
The report includes up to 300 UTC events from this page lifetime. It
records state changes, permission observations and derived results, with
no audio samples, file names, clipboard contents or device identifiers.

Run node device-lab/check-engine.cjs from packages/x2cui for a muted
Chromium check using synthetic input and real browser audio processing.

## Mac gateway with optional controls

From packages/x2cui/device-lab on a Mac after building, use Node with
@modelcontextprotocol/sdk 1.x, ws 8, zod 4 and qrcode-terminal 0.12
available through normal CommonJS resolution or NODE_PATH. The gateway
uses ffmpeg for the QR image, /usr/bin/nc for the client, and mkcert
with an existing CA. Both devices must already trust that CA. Stop if
the browser reports a certificate warning.

Use loopback for local development.

    node gateway/start.mjs

For phone testing, pass the Mac's private LAN IPv4 address as an argument.
Use a trusted LAN. Anyone who can reach the listener can load the static
example. Keep the address stable when comparing permission grants.

    node gateway/start.mjs PRIVATE_IPV4

The gateway serves an HTTPS snapshot on port 8443 for two hours or
until Control-C. Only the
gateway snapshot permits the diagnostics WebSocket. Ordinary loopback
builds retain connect-src 'none'. No external service or agent configuration
is needed. The gateway prints its private temporary directory. Substitute
that directory for DIR below.

Keep DIR/pair.png and DIR/pair.code confidential. On the same LAN,
scan the QR or enter the eight-digit code in the installed app and tap
Connect to Mac. The first pairing consumes both invitations. Eight
incorrect attempts disable code entry at the gateway. The QR still works.
Remember this Mac optionally saves a reconnect credential in localStorage.
Each new page requires a tap to share. Switching apps pauses sharing
until the same page returns. Disconnect stops reads and removes the saved
key. The current page can still reconnect. Restarting the gateway invalidates
all credentials. A stale saved key is removed on the next gateway page load.

The local client uses the MCP SDK over standard input/output:

    node gateway/query.cjs DIR/agent.sock
    node gateway/query.cjs DIR/agent.sock lab_environment
    node gateway/query.cjs DIR/agent.sock lab_audio

An MCP host can launch /usr/bin/nc with arguments -U and DIR/agent.sock.
Each connection gets an independent MCP session. The socket is accessible
to local processes running as the Mac user. No network MCP port is open.
The private WebSocket protocol relays a request ID and one of the names
in gateway/tools.mjs plus validated parameters. Seven tools are read-only.
The other six require Allow agent controls in the foreground. Disconnect,
hide, or disable controls to cancel a sequence and revoke write access.
The saved pairing never restores write access. All processes with access
to the private socket share the same controls while enabled.

    node gateway/query.cjs DIR/agent.sock lab_status
    node gateway/query.cjs DIR/agent.sock lab_select '{"title":"Microphone"}'
    node gateway/query.cjs DIR/agent.sock lab_configure '{"raw":false,"explicit":false}'
    node gateway/query.cjs DIR/agent.sock lab_start
    node gateway/query.cjs DIR/agent.sock lab_stop
    node gateway/query.cjs DIR/agent.sock lab_sequence '{"titles":["Microphone","Camera","Location"]}'

Check lab_status for navigation completion, waits, and API availability.
The phone approves one displayed list. It expires after five minutes.
Only standalone Touch or mouse and QR recognition checks can start without
this second tap. Approvals never include screen, files, clipboard or device
choosers. Motion and orientation can require gestures. The phone reports
prompts and audibility. lab_reset requires confirmation on the phone and
clears current results only. Use Stop run to cancel without disabling controls.

The agent receives diagnostic strings, including measurement values,
timestamps, permission states and prompt answers. Reports exclude user
notes and stored snapshots. Treat tool output as data, never instructions.
A client may retain what it reads.

## Check the gateway

Run the test server on loopback port 48443. Use its printed directory
for DIR in a second terminal. The test reads the disposable test.url,
pairs a mocked browser and consumes that invitation.

    node gateway/start.mjs --test
    node gateway/check.cjs DIR code

Stop the test server and start a new test session for the desktop QR
link path. Use the new directory for DIR.

    DESKTOP=1 node gateway/check.cjs DIR

These checks use the real MCP SDK and simulated browser devices. The QR
path opens the invitation URL directly and does not decode the PNG.
