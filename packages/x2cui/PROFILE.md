# CUI 1.6.0 experimental profile

All builds use [yappologistic/CUI v1.6.0](https://github.com/yappologistic/CUI/releases/tag/v1.6.0)
at commit `29d34e4ba6194511325eec8626993536b2118cc8`.
Each manifest pins the [source archive](https://github.com/yappologistic/CUI/archive/29d34e4ba6194511325eec8626993536b2118cc8.tar.gz)
by SHA-256 `f75c382b4aab59711530836c40476d387d67f91bf74c262b3d1239131f9f080b`
and records the hashes and order of its patches. After patching,
`headers.sha256` pins `cui/cui.h`, `cui/cui_app.h`, `cui/cui_icons.h` and
`cui/cui_render.h`. All builds publish the same four headers.
`LICENSES/cui-1.6.0-MIT.txt` reproduces the upstream MIT license verbatim.
`licenses.sha256` pins every file under `LICENSES/`.

Rebuild x2cui and its consumers together. CUI 1.6 adds fields to public
records. It also assigns renderer value 3 to `CUI_RENDERER_GPU`, so the
package's `CUI_RENDERER_EXTERNAL` now has value 4. Use the named constants
and initialize optional fields to zero. The public shim `src/cui-1.6.h`
checks the header version.

## Local patches

All builds share six patches.

| Patch in `patches/` | Purpose |
| --- | --- |
| `table-row-state.patch` | Report hover and press for the current data or group row, using CUI's own interaction result. |
| `slanted-text.patch` | Keep `cui_draw_text_slanted` for custom text sheared around its baseline. |
| `hover-help.patch` | Suppress bubbles immediately with `cui_set_tooltips_enabled` while `cui_hover_hint` still reports active and passive hover help. Both use CUI's limit of 255 bytes ending on a UTF-8 boundary. |
| `edit-commands.patch` | Publish enabled Edit commands for the focused control, open a menu by label and keep focus on the target of a command. |
| `cut-transfer.patch` | Leave selected text in place when there is no clipboard writer or the browser refuses the transfer. |
| `external-present.patch` | Let an application install its own texture, presentation, capture and shutdown callbacks. CUI still owns the window and event loop. |

The [optional x2c GPU presenter](../gpu/cui/README.md) uses
`CUI_RENDERER_EXTERNAL` and CUI 1.6's `cui_app_native_display`. The display
belongs to CUI. The presenter borrows draw data only during the callback
and may request another frame by returning false. CUI releases its textures
before calling the presenter's shutdown function while the window is alive.

The browser build also applies `web-log-knob.patch`. An idle logarithmic
knob keeps its exact in-range float when no step is configured. Converting
to dial position and back can otherwise change the value without input.

## Build profile

For the default builds, CUI's release tool, `tools/amalgamate.py`, writes the library as one
file, `cui.c`. The dependency recipe compiles it once into `libcui.a` with
`-O2` on native hosts or `-Os` in the browser. Preparation needs Python 3.

The default builds include every component in `cui.h`, the host window layer,
software and OpenGL 3.3 / ES 3.0 rendering, embedded fonts and icons, PNG
and JPEG loading from files and memory, and PNG writing. The OpenGL renderer
loads its entry points at runtime. The software renderer can keep worker
threads and reuse pixels when scrolling. Other renderers can ignore the
optional scroll hints in `cui_draw_data`.

System CJK font fallback is opt-in through `load_system_cjk` or
`cui_font_add_system_fallback` and depends on the fonts installed on the
host. The default builds leave experimental Arabic-script shaping and
bidirectional text (`CUI_TEXT_SHAPING`) disabled. They use X11, Cocoa or
SDL2 and exclude native Wayland, SDL3 and the optional Direct3D 12, Vulkan
and Metal renderers. The `cui_gpu_*` declarations in `cui_render.h` require
the matching native renderer sources for linking. Native title-bar buttons
and window backdrops are Windows features. The default profiles retain the
system title bar and an opaque window unless x2cui changes the frame itself.

## macOS

`dependency-darwin.json`. The window layer is Cocoa and is Objective-C, so
`cui.c` is compiled with `-x objective-c -fobjc-arc -D_DARWIN_C_SOURCE`.
A program links `libcui.a` with the Cocoa, QuartzCore, and OpenGL
frameworks. Apple's frameworks are part of the system and are not
redistributed. A private window subclass in `patches/frameless-cocoa.patch`
lets a borderless window take focus and forwards Close to its delegate.
The patch sequence and header hashes were checked against 1.6.0 on Linux.
Building and running the Cocoa profile still requires a Mac.

## Linux

`dependency.json`. The window layer is X11. `cui.c` is compiled as C with
`-std=gnu99`, and a program links `libcui.a` with `-lX11 -ldl -lm
-lpthread`. Building needs the X11 development headers on the host,
`libx11-dev` on Ubuntu. CUI loads OpenGL when a window opens, so linking
needs no OpenGL package. Emoji draw only when the host has an emoji font.

On Debian 13 x86_64, the patched archive passed CUI's core, component
input and canvas tests. Xvfb checks covered close interception, worker
wakeups, software thread limits, screenshot capture, keypad input and
fullscreen transitions. An external presenter probe covered retry, capture,
borrowed X11 display access and texture release before shutdown.

## Optional native profiles

Pass the same options to each Make invocation for a profile, including
`bundle`. Run the commands below from the repository root. Use just the
command for the profile you need.

```sh
make -C packages/x2cui CUI_PLATFORM=wayland check
make -C packages/x2cui CUI_PLATFORM=sdl3 check
make -C packages/x2cui CUI_VULKAN=1 check
make -C packages/x2cui CUI_PLATFORM=wayland CUI_VULKAN=1 CUI_TEXT_SHAPING=1 bundle
make -C packages/x2cui CUI_METAL=1 check
make -C packages/x2cui CUI_TEXT_SHAPING=1 check
```

| Option | Host | Requirements and behavior |
| --- | --- | --- |
| `CUI_PLATFORM=wayland` | Linux | Native Wayland. Install the Wayland client, EGL and cursor development libraries, xkbcommon, wayland-protocols 1.31 or later, pkg-config and wayland-scanner. This backend lacks IME, file drops and window positioning. |
| `CUI_PLATFORM=sdl3` | Linux | SDL 3.2 or later with its CMake configuration and shared library. SDL chooses the display server. |
| `CUI_VULKAN=1` | Linux | Add Vulkan to X11 or native Wayland. Install Vulkan headers and the loader. |
| `CUI_METAL=1` | macOS | Add the system Metal framework to the Cocoa build. |
| `CUI_TEXT_SHAPING=1` | Linux, macOS | Enable experimental Arabic-script shaping and bidirectional layout for static text and single-line fields. Load a font covering the script. This option combines with any native profile. |

Adding Vulkan or Metal makes the upstream `cui_gpu_*` operations available.
Request that renderer with `renderer: CUI_RENDERER_GPU` at app creation or
set `CUI_RENDERER=gpu` when running a program. CUI can fall back to OpenGL
or software if it cannot open the GPU. The separate external presenter
continues to use `CUI_RENDERER_EXTERNAL`.

These options require CMake 3.14 or later (3.16 or later for Objective-C).
`tools/native-profile.py`
derives a recipe under `builds/` from the host manifest, retaining the
source and patch pins. The dependency cache builds CUI's static Release
target in an isolated directory per recipe. The package response file and
native bundle use the selected archive and system libraries. Install those
system libraries on the target host as well. Omit the options on the next
build to return to the default profile. The browser build always uses the
separate SDL2 recipe.

On Debian 13 x86_64, software rendering produced nonempty captures on
Wayland under Weston and on SDL3 and X11 under Xvfb. X11 and Wayland also
rendered and captured frames through Mesa's software Vulkan driver. The
shaping build passed CUI's bidirectional, layout and single-line editing
tests. The Metal profile requires testing on macOS.

## Browser

`dependency-wasm.json`, prepared with `CC=emcc AR=emar`. Emscripten
compiles `cui.c` with `-m64 -Os -fsigned-char -sSUPPORT_LONGJMP=emscripten
-sUSE_SDL=2 -DCUI_PLATFORM_SDL2`. The first four flags are those of x2c's
browser runtime. `CUI_PLATFORM_SDL2` selects CUI's SDL2 window layer, and
`-sUSE_SDL=2` supplies Emscripten's SDL2 port, which Emscripten downloads
and builds on first use. SDL2 is under the zlib license, reproduced in
`LICENSES/sdl2-zlib.txt`. The SDL2 version is the one the installed
Emscripten ships. The package does not pin it.

The browser-specific `patches/web-opengl-es.patch` is applied to
`src/platform/cui_app_sdl2.c`. CUI's SDL2 layer asks for a desktop OpenGL
3.3 core context, which a browser does not offer. Under `__EMSCRIPTEN__`
the patch asks for OpenGL ES 3.0, which is WebGL 2. CUI's OpenGL renderer
already writes ES 3.0 shaders when it sees an ES context. Without the
patch CUI falls back to its software renderer, which on a high-density
display draws into one quarter of the canvas.

The browser applies `patches/web-keyboard.patch` to mark writable text
fields in the clipped hit list. A touch can then focus a native textarea
during the user gesture. The SDK checks the target against CUI focus after
each frame and removes the textarea when the field disappears.

The browser applies `patches/web-clipboard.patch` to forward SDL clipboard
writes to an attached host bridge and associate a Cut keystroke with the
control focused at keydown. It also applies `patches/web-zero-size.patch`.
When a zero-size surface skips presentation, the frame loop yields to the
browser so timers and resize events can restore it.

`patches/web-touch.patch` maps SDL2 finger IDs to CUI touch slots and
scales the normalized positions to window points. The first slot drives
the usual left-button interaction. SDL2's own mouse emulation can stay
pressed when a page hides before a finger lifts, so the backend turns it
off and releases the pointer with the touches on hide or focus loss.

A program links with `-sJSPI -sASYNCIFY_IGNORE_INDIRECT=1`, so that waiting
for input returns control to the browser without marking synchronous
`invoke_*` exception wrappers as suspending. Nested wrappers otherwise
raise `SuspendError: trying to suspend JS frames` in Emscripten 6.0.13,
including the gallery's table sort. Gallery and stress callbacks are
synchronous. Their frame loops call the asynchronous waits outside those
callbacks. Explicit async imports retain their JSPI marking.
The programs also link with `-sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2
-sGL_ENABLE_GET_PROC_ADDRESS=1`. They need a browser with 64-bit
WebAssembly memory, JavaScript Promise Integration, and WebGL 2.

`make web web-check` builds the gallery and stress examples and renders the
gallery pages off screen under Node. Browser clipboard and exit checks need
a browser with the relevant host integrations.

## Component input

Native and browser profiles share CUI's component input contract. Capture
preserves input-call order and borrowed text lifetime. Dispatch accepts key,
committed-text and focus events before component submission. Callbacks are
synchronous and must leave UI building and further input injection to the
host. The host must reconcile draw-time focus and layer changes before the
next event. CUI 1.6 filters ASCII control characters from text events.
Use key events for Enter, Tab, Backspace, Escape and Delete. Committed text
arrives separately from physical keys. Input method composition remains
outside the widget.

## Bundled third-party content

The pinned archive contains the following third-party works. The bidi and
joining tables are used only with text shaping enabled.

| Component | License | Notice |
| --- | --- | --- |
| Inter font, subset | SIL Open Font License 1.1 | `LICENSES/inter-OFL-1.1.txt` |
| Geist and Geist Mono fonts, subset | SIL Open Font License 1.1 | `LICENSES/geist-OFL-1.1.txt` |
| Lucide icon font | ISC | `LICENSES/lucide-ISC.txt` |
| Unicode 17 emoji, bidi, and joining data | Unicode License V3 | `LICENSES/unicode-V3.txt` |
| stb_truetype, stb_image, stb_image_write, stb_rect_pack | public domain or MIT | in the upstream sources |

The fonts are embedded as data and are not distributed as separate font
files. The project admitted the SIL Open Font License 1.1 and the Unicode
License V3 for this profile on 2026-11-10. `packages/LICENSE-POLICY.md` does
not list either by name.

## Foreign-declaration limits

- x2c does not expand CUI's lowercase `cui_name(...)` macros, which supply
  named arguments and block scopes in C. The package's methods and their
  method forms, such as `ui.button("Add", variant: primary)` and
  `ui.row (gap: 8) { ... }`, replace them.
- x2c does not check C macro constants such as `CUI_COLOR_ACCENT`. A
  misspelled one is reported by the C compiler, not by x2c.
- A header string macro such as `CUI_ICON_CHECK` is a value. It cannot be
  written next to a string literal for C to join.
- A variadic function, such as `cui_textf`, has no generated method. The
  four that format text have hand-written methods that take x2c values,
  such as `ui.textf("%d items", n)`. The C functions remain callable as
  C.
