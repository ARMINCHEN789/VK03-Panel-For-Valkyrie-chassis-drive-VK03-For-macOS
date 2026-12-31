#!/usr/bin/env python3
"""Build a self-contained app from source without using an installed bundle."""
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
BUILD = Path(os.environ.get("VK03_BUILD_DIR", str(ROOT / "build"))).resolve()
APP = BUILD / "VK03 Panel.app"


def run(*args):
    subprocess.run([str(arg) for arg in args], check=True)


def libusb_prefix():
    override = os.environ.get("VK03_LIBUSB_PREFIX")
    candidates = [Path(override)] if override else []
    if not override and shutil.which("brew"):
        result = subprocess.run(["brew", "--prefix", "libusb"], capture_output=True, text=True)
        if result.returncode == 0:
            candidates.append(Path(result.stdout.strip()))
    if not override:
        candidates += [Path("/opt/homebrew/opt/libusb"), Path("/usr/local/opt/libusb")]
    for prefix in candidates:
        if (prefix / "include/libusb-1.0/libusb.h").is_file() and (prefix / "lib/libusb-1.0.0.dylib").is_file():
            return prefix.resolve()
    raise RuntimeError("Install libusb with `brew install libusb`, or set VK03_LIBUSB_PREFIX.")


def write_plist(path, values):
    path.write_bytes(plistlib.dumps(values))


def main():
    if sys.platform != "darwin":
        raise RuntimeError("VK03 Panel must be built on macOS with the macOS 26 SDK.")
    usb = libusb_prefix()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    if not BUILD.exists():
        BUILD.mkdir(parents=True)
    # Only replace our generated bundle, never /Applications or a running app.
    if APP.exists():
        shutil.rmtree(APP)
    contents = APP / "Contents"
    for name in ["MacOS", "Resources", "Frameworks"]:
        (contents / name).mkdir(parents=True)

    source = ROOT / "src"
    modules = BUILD / "CUSB"
    if not modules.exists():
        modules.mkdir()
    (modules / "module.modulemap").write_text(
        'module CUSB [system] {\n  header "shim.h"\n  export *\n}\n')
    (modules / "shim.h").write_text('#include <libusb.h>\n')
    run("xcrun", "clang", "-O2", "-fobjc-arc", "-isysroot", sdk,
        "-mmacosx-version-min=26.0", "-c", source / "SystemBridge.m", "-o", BUILD / "SystemBridge.o")
    swift_sources = [
        "Transport.swift", "Metrics.swift", "SystemState.swift", "Artwork.swift",
        "MediaBridge.swift", "AudirvanaBridge.swift", "AudirvanaUPnP.swift", "RawTouch.swift", "Touch.swift", "LoginStartup.swift",
        "Renderer.swift", "Application.swift", "main.swift",
    ]
    executable = contents / "MacOS/VK03Panel"
    run("xcrun", "swiftc", "-O", "-sdk", sdk, "-I", modules,
        "-Xcc", "-I" + str(usb / "include/libusb-1.0"), "-L", usb / "lib", "-lusb-1.0",
        "-framework", "IOKit", "-framework", "AppKit", "-framework", "CoreText",
        "-framework", "ImageIO", "-framework", "CoreAudio", "-framework", "CoreGraphics",
        "-import-objc-header", source / "SystemBridge.h",
        *[source / name for name in swift_sources], BUILD / "SystemBridge.o", "-o", executable)

    bundled_usb = contents / "Frameworks/libusb-1.0.0.dylib"
    shutil.copy2(usb / "lib/libusb-1.0.0.dylib", bundled_usb)
    deps = subprocess.check_output(["otool", "-L", str(executable)], text=True).splitlines()[1:]
    usb_deps = [line.strip().split(" (", 1)[0] for line in deps if "libusb-1.0" in line]
    if len(usb_deps) != 1:
        raise RuntimeError("Expected exactly one libusb dependency in the executable.")
    run("install_name_tool", "-change", usb_deps[0],
        "@executable_path/../Frameworks/libusb-1.0.0.dylib", executable)
    run("install_name_tool", "-id", "@rpath/libusb-1.0.0.dylib", bundled_usb)

    adapter = ROOT / "vendor/mediaremote-adapter"
    framework = contents / "Frameworks/MediaRemoteAdapter.framework"
    version = framework / "Versions/A"
    resources = version / "Resources"
    resources.mkdir(parents=True)
    (framework / "Versions/Current").symlink_to("A")
    (framework / "MediaRemoteAdapter").symlink_to("Versions/Current/MediaRemoteAdapter")
    (framework / "Resources").symlink_to("Versions/Current/Resources")
    adapter_sources = sorted((adapter / "src/adapter").glob("*.m"))
    adapter_sources += sorted((adapter / "src/private").glob("*.m"))
    adapter_sources += sorted((adapter / "src/utility").glob("*.m"))
    run("xcrun", "clang", "-O2", "-dynamiclib", "-fobjc-arc", "-fblocks",
        "-isysroot", sdk, "-mmacosx-version-min=26.0",
        "-I", adapter / "include", "-I", adapter / "src",
        "-framework", "Foundation", "-framework", "AppKit", "-framework", "UniformTypeIdentifiers",
        "-install_name", "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter",
        *adapter_sources, source / "ParentWatch.m", "-o", version / "MediaRemoteAdapter")
    write_plist(resources / "Info.plist", {
        "CFBundleIdentifier": "com.vandenbe.MediaRemoteAdapter",
        "CFBundleExecutable": "MediaRemoteAdapter", "CFBundlePackageType": "FMWK",
        "CFBundleVersion": "0.1.0", "CFBundleShortVersionString": "0.1.0",
    })
    shutil.copy2(adapter / "bin/mediaremote-adapter.pl", contents / "Resources")
    # Hand-drawn starry-sky theme backgrounds (dark / light follow system appearance).
    for bg in ("vk03-dark-bg-960.png", "vk03-light-bg-960.png", "vk03-animated-bg.gif", "vk03-rog-bg.gif", "vk03-rog-pulse.gif", "vk03-rog-silver.gif", "vk03-rog-eye.gif"):
        shutil.copy2(ROOT / "assets" / bg, contents / "Resources")
    shutil.copy2(ROOT / "licenses/MediaRemoteAdapter-BSD-3-Clause.txt", contents / "Resources")
    shutil.copy2(ROOT / "licenses/libusb-LGPL-2.1.txt", contents / "Resources")
    shutil.copy2(ROOT / "LICENSE", contents / "Resources/VK03Panel-MIT.txt")

    # Bundle the local metrics exporter so the app can start it without a
    # separate daemon install. User-space only: IOKit, sysctl and mach.
    run("xcrun", "swiftc", "-O", "-swift-version", "5", "-sdk", sdk, "-framework", "IOKit",
        ROOT / "tools/VK03MetricsExporter.swift", "-o", contents / "Resources/VK03MetricsExporter")

    iconset = BUILD / "VK03Panel.iconset"
    if not iconset.exists():
        iconset.mkdir()
    run("xcrun", "swiftc", "-O", source / "Icon.swift", "-o", BUILD / "make-icon")
    run(BUILD / "make-icon", iconset)
    run("iconutil", "-c", "icns", iconset, "-o", contents / "Resources/VK03Panel.icns")
    write_plist(contents / "Info.plist", {
        "CFBundleDisplayName": "VK03 副屏监控", "CFBundleExecutable": "VK03Panel",
        "CFBundleIconFile": "VK03Panel", "CFBundleIdentifier": "local.codex.VK03Panel",
        "CFBundleName": "VK03 Panel", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.3.4", "CFBundleVersion": "9",
        "LSMinimumSystemVersion": "26.0", "LSUIElement": True,
        "NSHighResolutionCapable": True, "NSPrincipalClass": "NSApplication",
        "NSAppleEventsUsageDescription": "VK03 副屏需要读取和控制 Audirvana Studio 的播放状态，以便在机箱小屏上显示曲目并响应播放、上一曲、下一曲触摸操作。",
        "NSRemovableVolumesUsageDescription": "VK03 副屏会读取正在播放曲目所在文件夹中的专辑封面，用于机箱小屏显示。",
        # Audirvana's local UPnP volume service is plain HTTP on a LAN address.
        "NSAppTransportSecurity": {"NSAllowsArbitraryLoads": True},
    })
    run("codesign", "--force", "--sign", "-", bundled_usb)
    run("codesign", "--force", "--sign", "-", framework)
    run("codesign", "--force", "--deep", "--sign", "-", APP)
    run("codesign", "--verify", "--deep", "--strict", APP)
    print("Built:", APP)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
