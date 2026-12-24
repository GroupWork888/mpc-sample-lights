# MPC Sample Lights

**Live hardware mirroring for the Akai MPC Sample on macOS.**

Connect your physical MPC Sample by USB and watch its screen, pad colors, button lights, knobs and slider follow your hands in real time. Capture the transparent Lights window in OBS for tutorials, livestreams and beat-making videos.

**[Download MPC Sample Lights 0.3.6 for Mac](https://github.com/GroupWork888/mpc-sample-lights/releases/download/v0.3.6/MPC-Sample-Lights-0.3.6.dmg)** · [Release notes](https://github.com/GroupWork888/mpc-sample-lights/releases/tag/v0.3.6)

Apple silicon · macOS 15.2 or later · Signed with Developer ID and notarized by Apple

<p align="center">
  <a href="assets/mpc-sample-lights.png"><img src="assets/mpc-sample-lights.png" width="47%" alt="MPC Sample Lights showing sequence A03 at 128 BPM and all 16 pads lit green"></a>
  <a href="assets/mpc-sample-lights.gif"><img src="assets/mpc-sample-lights.gif" width="47%" alt="Live demo of pad hits, knob turns and slider movements as the MPC waveform changes"></a>
</p>

## Before you start

You need a physical MPC Sample. Connect it directly to your Mac with a USB data cable. Lights requires the stock Akai sampler on firmware **1.4.0.8**. Modified sampler software and other firmware versions are unverified and may fail the compatibility check.

Open the DMG, drag **MPC Sample Lights** into **Applications**, eject the disk image and open the app. Lights starts when you open it. You can leave it closed for regular MPC sessions.

## Connect your MPC

**Full setup** connects the screen, pad colors, buttons, knobs and slider together. Lights uses a temporary helper on the MPC. No Terminal commands or separate viewer are needed.

1. Press **SHIFT + pad 8** on the MPC. Open **Dev Enhancements (Beta)** and read the warning. Lights uses administrator access on the MPC over USB. Enable **Developer Mode** only with a Mac you trust.
2. Return to a normal sampler page. Click **Full setup** in Lights. If macOS asks for Local Network access, Lights uses it to reach the MPC over USB.
3. Approve only your own device. If prompted, enter the password shown under **Remote Screen** in the Mac dialog. Leave the password page on the MPC before connecting. **Keep recording and streaming off until the preview is clear of passwords and private project names.**
4. If Full setup asks to restart the sampler app, **save your project, stop playback and recording, and end USB storage sharing first**. Unsaved changes will be lost. Confirm and click **Restart sampler app**. Leave the MPC powered on and connected. If asked to run an autorun script, choose **No** to stay in the stock sampler.
5. When the screen appears, click **Done**. Move each knob and the slider once on an empty pad to show their positions. Switch from **MUTE** to **SAMPLE** to refresh resting pad colors if needed.

You can quit Lights and reconnect while the MPC stays on. Powering off the MPC clears the helper. Lights leaves the firmware and SD card unchanged.

## Shortcuts and troubleshooting

| Shortcut | Action |
| --- | --- |
| ⇧⌘E | Reopen setup |
| ⌘E | Connect or disconnect the whole preview |
| ⌘, | Adjust pad colors |
| ⌘Q | Quit Lights on your Mac |

If you lose the connection, check the cable, return to the sampler page and retry Full setup. If Lights sees your MPC but login fails, check **System Settings → Privacy & Security → Local Network → MPC Sample Lights**, then try again. If setup is interrupted, leave the MPC powered on for a minute so the sampler can recover. If a saved device identity has changed, stop and verify the device before reconnecting.

When finished, save your work and turn off Developer Mode and Remote Screen if you no longer need them. To remove the Mac app, quit Lights and move it from Applications to the Trash.

## Build from source

Browse the [Swift app](Mac/), [C helpers](Device/) and [offline tests](Tests/). See [Building and testing](BUILDING.md) for the development tools and USB mirroring details.

## License

The MPC Sample Lights code and documentation, including version 0.3.6, are available under the [MIT License](LICENSE).

The rendered MPC panel, app icon, screenshot and demo GIF are separate from the code license. Their respective owners retain the rights to the artwork and trademarks.

MPC Sample Lights is an independent project. It is not affiliated with or endorsed by Akai Professional or inMusic.
