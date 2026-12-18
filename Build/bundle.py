"""Build the plist and reject incomplete or non-portable iPhone bundles."""
import os
import plistlib
import subprocess
import sys
from pathlib import Path


def main(mode, path, identifier, title, icons):
    app = Path(path)
    ios = "26.0" if mode == "game" else "18.0"
    orientations = ["UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"]
    if mode == "prepare":
        orientations.insert(0, "UIInterfaceOrientationPortrait")
    with open(icons, "rb") as stream:
        info = plistlib.load(stream)
    info.update(
        CFBundleIdentifier=identifier, CFBundleName=title, CFBundleDisplayName=title,
        CFBundleDevelopmentRegion="ru", CFBundleExecutable="Crssiphn",
        CFBundleVersion=os.environ.get("GITHUB_RUN_NUMBER", "1"),
        CFBundleShortVersionString="0.1.0", CFBundlePackageType="APPL",
        CFBundleSupportedPlatforms=["iPhoneOS"], LSRequiresIPhoneOS=True,
        UIDeviceFamily=[1], MinimumOSVersion=ios, UILaunchScreen={},
        UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True,
        UISupportedInterfaceOrientations=orientations,
        UIRequiredDeviceCapabilities=["arm64","metal"], UIUserInterfaceStyle="Dark",
    )
    if mode == "prepare":
        info["UIApplicationSceneManifest"] = {"UIApplicationSupportsMultipleScenes": False}
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    if not (app / "Assets.car").is_file() or not (app / "Crssiphn").stat().st_size:
        raise SystemExit("Missing assets or executable")
    fw = app / "Frameworks"
    for file in app.rglob("*"):
        if file.suffix.lower() in {".iso", ".xex", ".p12", ".mobileprovision"} or file.is_symlink():
            raise SystemExit(f"Unwanted payload file {file.name}")
    for file in [app / "Crssiphn", *fw.glob("*.dylib")]:
        links = subprocess.check_output(["xcrun", "otool", "-L", file], text=True)
        for line in links.splitlines()[1:]:
            lib = line.strip().split(" (compatibility")[0]
            if lib.startswith(("/usr/lib/", "/System/Library/", "@rpath/libswift")):
                continue
            if lib.startswith(("@rpath/", "@loader_path/", "@executable_path/Frameworks/")) and (fw / Path(lib).name).is_file():
                continue
            raise SystemExit(f"Unresolved dependency for {file.name}: {lib}")


if __name__ == "__main__":
    main(*sys.argv[1:])
