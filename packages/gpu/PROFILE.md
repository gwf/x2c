# gpu.x dependency profiles

All three profiles use Dawn release [v20260423.175430](https://github.com/google/dawn/releases/tag/v20260423.175430)
from upstream revision `31e25af254ab572c77054edec4946d2244e184dd`.
The [macOS](dependency-darwin.json), [Linux](dependency.json), and
[Wasm64](dependency-wasm.json) dependency manifests pin the release
archives. The package tools verify and extract them in the dependency cache.

| Profile | Input | Public WebGPU C header SHA-256 |
| --- | --- | --- |
| macOS arm64 | Dawn macOS release static library, Metal through Cocoa and QuartzCore | `6d632738597019d062a5a24b30cecb8f83811dd72bc204c321081d46843b0257` (`dawn/webgpu.h`); `5316d9fd241e604b3260fa8d4398a458a3dc88ee69c540ac959260b444bdfae3` (`webgpu/webgpu.h`) |
| Linux x86-64 | Dawn Ubuntu release static library, Vulkan through X11 | Same Dawn C headers as macOS |
| Browser Memory64 | Emdawnwebgpu release port, C API, Emscripten `-m64 -fsigned-char -sSUPPORT_LONGJMP=emscripten` | `40e7ecd9647dc922e69d17d888d7038fbd5eb10277621eb414c8ffc278e353be` (`webgpu/webgpu.h`) |

macOS links the platform frameworks, the C++ runtime and the pinned static
archive. Linux links Xlib and the C++ runtime. Xvfb and Mesa lavapipe are
sufficient to exercise the Linux profile without a physical GPU. Web links the Emdawnwebgpu port and the separately built x2c
Memory64 runtime. The runtime module relies on the browser's WebGPU
implementation. The native and browser headers differ, so each target
compiles the shared GPU C code against its actual header.

The [Dawn license](LICENSES/dawn-BSD-3-Clause.txt) and the
[Emdawnwebgpu port notice](LICENSES/emdawnwebgpu.txt) cover the admitted
source interfaces. Review transitive notices before distributing a package
bundle containing Dawn's static library.
