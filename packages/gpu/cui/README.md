# Use gpu.x with x2cui

Stage `gpu` and `x2cui` from the same x2c revision, then install the optional
presenter into that prefix.

```sh
make -C packages/gpu/cui stage PREFIX=/path/to/x2c
```

Use `native-stage` for a native-only prefix or `wasm-stage` to update only the
browser adapter. The target embeds the WGSL in `libgpu-cui.a`. Applications
include `cui-present.h` from `packages/gpu/cui` and link the adapter before
the `gpu` and `x2cui` archives. The native adapter is under
`packages/gpu/builds` and the browser adapter is under
`packages/gpu/wasm/builds`. Use the CUI headers from the corresponding profile.

Open the app with `CUI_RENDERER_EXTERNAL`, then call `gpu_cui_install` before
the first frame. On native use a null selector. In a browser pass the selector
of the canvas SDL uses, usually `#canvas`. The app owns event handling and
CUI layout through its ordinary frame loop. The presenter calls the scene
callback first, then draws CUI on the same drawable. A scene callback that
returns true supplies the background. Returning false clears to CUI's
background before drawing the controls. This clear uses premultiplied alpha,
as in CUI 1.6's software and OpenGL renderers. The adapter redraws the full
frame and can ignore the optional scroll hints.

The native presenter supports Cocoa and X11. On Linux, `gpu_cui_install`
returns false for Wayland and SDL3. Use a renderer built into those profiles
or reopen the application with the software renderer.

The scene callback borrows its context, renderer, command encoder, and
drawable. Encode the scene before returning. Application-owned resources can
be released through the close callback while the device and window still
exist. The renderer uses CUI's draw data during that frame and keeps the
normal presentation path on the GPU. Read back application images explicitly
when exporting.

For Wasm64, use the installed `packages/gpu/tools/wasm-cc` to link the pinned
Emdawnwebgpu port. Link the matching CUI and x2c runtime with the SDL2 and JSPI
flags from the x2cui browser profile:

```text
-sDEFAULT_TO_CXX -sUSE_SDL=2 -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1
```

JSPI lets the presenter return control to the browser after submission, even
when a busy frame leaves no time for the SDL event wait.
