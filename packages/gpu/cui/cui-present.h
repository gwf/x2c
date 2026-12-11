#pragma once
#include "cui-gpu.h"
#include <cui/cui_app.h>

/* Draw into the borrowed encoder and drawable. True keeps the scene under
   the CUI overlay. False lets the overlay clear to CUI's background. */
typedef bool (*GpuCuiScene)(void *user, GpuContext *, GpuCui *, GpuFrame);
typedef void (*GpuCuiClose)(void *user);

/* Install once before the first frame of an external CUI app. The app owns
   the presenter after success. Close releases scene resources while the GPU
   and the native window still exist, after CUI releases its own textures.
   Wasm uses the SDL canvas (pass its selector) and requires JSPI. */
bool gpu_cui_install(cui_app *, const char *selector, GpuCuiScene, GpuCuiClose, void *);
