"""Derive an optional native dependency from the host's pinned CUI recipe."""
import json
from pathlib import Path
import sys


def enabled(name, value):
    if value.lower() not in ("", "0", "1", "off", "on"):
        sys.exit(f"{name} expects 0 or 1")
    return value.lower() in ("1", "on")


def main(platform, vulkan, metal, shaping):
    vulkan = enabled("CUI_VULKAN", vulkan)
    metal = enabled("CUI_METAL", metal)
    shaping = enabled("CUI_TEXT_SHAPING", shaping)
    darwin = sys.platform == "darwin"
    default = "cocoa" if darwin else "x11"
    platform = platform or default
    if darwin:
        if platform != "cocoa" or vulkan:
            sys.exit("macOS supports CUI_PLATFORM=cocoa and optional CUI_METAL=1")
        libraries = ["Cocoa", "QuartzCore", "OpenGL"]
    else:
        if sys.platform != "linux" or metal:
            sys.exit("CUI_METAL requires macOS. Other optional profiles require Linux")
        if vulkan and platform == "sdl3":
            sys.exit("CUI_VULKAN requires CUI_PLATFORM=x11 or wayland")
        windows = {
            "x11": ["X11"],
            "wayland": ["wayland-client", "wayland-egl", "wayland-cursor", "xkbcommon"],
            "sdl3": ["SDL3"],
        }
        if platform not in windows:
            sys.exit("Linux CUI_PLATFORM must be x11, wayland or sdl3")
        libraries = windows[platform] + ["dl", "m", "pthread"]

    base = Path("dependency-darwin.json" if darwin else "dependency.json")
    manifest = json.loads(base.read_text())
    features = {"VULKAN": vulkan, "METAL": metal, "TEXT_SHAPING": shaping}
    options = [name for name, on in features.items() if on]
    if metal:
        libraries.append("Metal")
    if vulkan:
        libraries.append("vulkan")
    link = "-Wl,-framework," if darwin else "-l"
    flags = [link + name for name in libraries]
    if platform == default and not options:
        print(base, *flags)
        return

    # The recipe lives one level below the checked-in patches. Keep their
    # order and hashes, replacing only the single-file build with CMake.
    profile = "-".join(["static-app", platform, "fonts"] + [s.lower() for s in options])
    manifest["profile"] = profile
    for item in manifest["inputs"]:
        item["path"] = "../" + item["path"]
    steps = [s for s in manifest["steps"] if s["argv"][0] == "patch"]
    for step in steps:
        step["argv"][-1] = step["argv"][-1].replace("{package}/", "{package}/../")
    steps.append({"argv": [
        "cmake", "-S", "{source_cui}", "-B", "{work}",
        "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_C_COMPILER={cc}", "-DCMAKE_AR={ar}",
        "-DCMAKE_ARCHIVE_OUTPUT_DIRECTORY_RELEASE={prefix}/lib",
        "-DCUI_BUILD_EXAMPLES=OFF", "-DCUI_BUILD_TESTS=OFF", f"-DCUI_PLATFORM={platform}",
        *[f"-DCUI_{name}=ON" for name in options],
    ]})
    steps.append({"argv": [
        "cmake", "--build", "{work}", "--config", "Release", "--target", "cui", "--parallel", "{jobs}",
    ]})
    manifest["steps"] = steps
    args = manifest["distribution"]["native_args"]
    args[args.index("{package}/native/lib/libcui.a") + 1:] = flags
    path = Path("builds") / f"dependency-{profile}.json"
    path.parent.mkdir(exist_ok=True)
    data = json.dumps(manifest, indent=2) + "\n"
    if not path.exists() or path.read_text() != data:
        path.write_text(data)
    print(path, *flags)


if __name__ == "__main__":
    main(*sys.argv[1:])
