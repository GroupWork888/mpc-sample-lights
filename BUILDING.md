# Build MPC Sample Lights for macOS

For the signed app, use the [0.3.6 installer](https://github.com/GroupWork888/mpc-sample-lights/releases/download/v0.3.6/MPC-Sample-Lights-0.3.6.dmg). The following instructions build a local development copy. You can run the build and tests with no MPC attached.

## Requirements

- An Apple silicon Mac running macOS 15.2 or later
- Xcode or Command Line Tools with Swift and the macOS SDK
- Python 3 and a running Docker engine that can run Linux ARM64 containers

The release source was tested with Swift 6.1.2 in Swift 5 mode, Python 3.13 and Docker on Apple silicon. The Docker build downloads the Debian Bookworm toolchain. The helper compilation and fixture tests run in a container with networking disabled.

## Build and test

From a terminal on your Mac, run

```sh
git clone --branch v0.3.6 https://github.com/GroupWork888/mpc-sample-lights.git
cd mpc-sample-lights
./build.sh
```

The last line prints the app path. Each build creates its own directory under `~/Library/Caches/MPCSampleLights/Builds`. Set `LIGHTS_BUILD_DIR` to use another local directory. Cloud-synced folders can add Finder metadata that interferes with code signing.

The build signs the development copy ad hoc, verifies the signature, and runs the offline checks. It leaves Applications and your sampler alone. Quit any other copy of Lights before opening the development build. If you test on hardware, follow the [setup instructions](README.md#connect-your-mpc) and save your work first.

## How mirroring works

- **Mac/** contains the Swift app, connection assistant and password prompt. Lights checks the USB interface and uses the macOS OpenSSH client over the USB network. It verifies the device identity and checks for a compatible stock sampler before starting a session.
- **Device/** contains the C helpers and session scripts. During setup Lights can restart the sampler app with a temporary control-surface monitor after confirmation. The monitor observes ALSA raw MIDI events for pad hits, pressure, controls and LED feedback. A separate reader sends compressed 320 × 240 display frames. The Mac renders them inside the panel. The device helpers run from RAM.
- **Resources/** contains the app metadata, rendered panel and icon. **assets/** contains the README previews.
- **Tests/** covers panel detection, simulated hardware, USB setup, event parsing and rendering. The app also checks the LCD decoder, USB prompt, menu and setup state.
- **Build/** contains the ARM64 toolchain recipe, fixture runner and packaging script. The Mac build selects the Lights paths with `ENHANCED` and `PANEL_LIGHTS`.

## Helper integrity

The 0.3.6 sources pin the SHA-256 values of the tested device binaries and scripts. A different toolchain or a change to a helper can produce a different digest. A failed integrity check stops the build or connection. Check the toolchain and review the changed input before updating the corresponding pins. Keep the device identity and firmware checks separate from any changes to your own helpers.

The verified ARM64 build used Debian Bookworm, GCC 12.2.0, binutils 2.40, ALSA 1.2.8, libdrm 2.4.114 and zlib 1.2.13. The tests use simulated events and cannot establish compatibility with other firmware.
