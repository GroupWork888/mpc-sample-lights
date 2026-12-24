#!/bin/bash
# Build the desktop app and run offline checks. Never connects to an MPC.
set -euo pipefail
cd "$(dirname "$0")"
name='MPC Sample Lights.app'
out="${LIGHTS_BUILD_DIR:-$HOME/Library/Caches/MPCSampleLights/Builds}"
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
dest="$tmp/$name/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources" "$dest/Helpers" "$tmp/linux"
docker build --platform linux/arm64 -t mpc-lights-build:bookworm - < Build/Dockerfile
COPYFILE_DISABLE=1 tar --no-xattrs -cf - Device/*.c Device/*.h Tests/*.c Build/device.sh |
    docker run --rm --network none --platform linux/arm64 -i mpc-lights-build:bookworm \
    sh -ec 'mkdir /src && cd /src && tar xf - && sh Build/device.sh' > "$tmp/helpers.tar"
tar xf "$tmp/helpers.tar" -C "$tmp/linux" reader panel.so lcd-reader
cp -X Resources/Info.plist "$dest/"
cp -X Resources/Panel.png Resources/Lights.icns "$dest/Resources/"
python3 -B Build/package.py "$dest/Resources" "$tmp/linux"
for file in "$dest/Resources/"*.sh; do sh -n "$file"; done
python3 -B Tests/test_session.py "$dest/Resources"
swiftc -target arm64-apple-macosx15.2 -O -swift-version 5 Mac/USBPrompt.swift -o "$dest/Helpers/USBPrompt"
codesign --force --sign - "$dest/Helpers/USBPrompt"
"$dest/Helpers/USBPrompt" --check
swiftc -target arm64-apple-macosx15.2 -O -swift-version 5 -D ENHANCED -D PANEL_LIGHTS \
    Mac/main.swift Mac/LCDCrop.swift Mac/HardwareView.swift Mac/PadCalibration.swift \
    Mac/USBLink.swift Mac/DirectLCD.swift Mac/Assistant.swift Mac/SetupChecks.swift \
    Mac/PanelMessages.swift Mac/Trial.swift Tests/Checks.swift -o "$dest/MacOS/Visualizer"
codesign --force --sign - "$tmp/$name"
codesign --verify --strict --deep "$tmp/$name"
for flag in --check --check-panel --check-setup --check-lcd; do
    "$dest/MacOS/Visualizer" "$flag"
done
# Leave previous builds intact.
result=$(mktemp -d "$out/build.XXXXXXXX")
ditto --norsrc "$tmp/$name" "$result/$name"
codesign --verify --deep --strict "$result/$name"
echo "Built $result/$name"
