# MPC Sample Lights

Show your Akai MPC Sample on your Mac as you play. The virtual MPC mirrors the sampler screen, pad colors, button lights, knobs and slider. Capture the window in OBS for a tutorial, livestream or beat-making video.

**[Download MPC Sample Lights 0.3.5 for Mac](https://github.com/GroupWork888/mpc-sample-lights/releases/download/v0.3.5/MPC-Sample-Lights-0.3.5.dmg)** · [Release notes](https://github.com/GroupWork888/mpc-sample-lights/releases/tag/v0.3.5)

Apple silicon · macOS 15.2 or later · Signed with Developer ID and notarized by Apple

## Before you start

Use one MPC Sample connected directly to your Mac with a USB data cable. Live screen and Full setup were tested with the stock Akai sampler on firmware **1.4.0.8**. Modified sampler software and other firmware versions are unverified and may fail the compatibility check.

Open the DMG, drag **MPC Sample Lights** into **Applications**, eject the disk image and open the app. Lights starts when you open it. You can leave it closed for regular MPC sessions.

## Choose what to show

| Mode | In the preview | Developer Mode | Restarts the sampler app |
| --- | --- | --- | --- |
| **Pad flashes** | Pads light up as you hit them over USB MIDI | No | No |
| **Live screen** | The MPC display, plus pad hits if USB MIDI is enabled | Yes | No |
| **Full setup** | Screen, pad colors, buttons, knobs and slider | Yes | Only if needed, after you confirm |

For **Pad flashes**, press **SHIFT + pad 8** on the MPC. Set **MIDI Port** to **USB** and **Pad MIDI Out** to **Always**. Choose **Pad flashes** on the Mac and try a pad.

## Set up the live screen or full preview

1. Press **SHIFT + pad 8** on the MPC. Open **Dev Enhancements (Beta)** and read the warning. Both modes use administrator access on the MPC over USB. Enable **Developer Mode** only with a Mac you trust.
2. Return to a normal sampler page. Choose **Live screen** or **Full setup** in Lights. If macOS asks for Local Network access, Lights uses it to reach the MPC over USB. No separate screen viewer is required.
3. Approve only your own device. If prompted, enter the password shown under **Remote Screen** in the Mac dialog. Leave the password page on the MPC before connecting. **Keep recording and streaming off until the preview is clear of passwords and private project names.**
4. If Full setup asks to restart the sampler app, **save your project, stop playback and recording, and end USB storage sharing first**. Unsaved changes will be lost. Confirm and click **Restart sampler app**. Leave the MPC powered on and connected. If asked to run an autorun script, choose **No** to stay in the stock sampler.
5. When the screen appears, click **Done**. For Full setup, move each knob and the slider once on an empty pad to show their positions. Switch from **MUTE** to **SAMPLE** to refresh resting pad colors if needed.

Full setup runs a temporary helper in memory on your MPC. You can quit Lights and reconnect while the MPC stays on. Powering off the MPC clears the helper. Lights leaves the firmware and SD card unchanged.

## Shortcuts and troubleshooting

| Shortcut | Action |
| --- | --- |
| ⇧⌘E | Reopen setup |
| ⌘E | Connect or stop controls and lights |
| ⌘R | Show or hide the live screen |
| ⌘, | Adjust pad colors |
| ⌘Q | Quit Lights on your Mac |

If Lights sees your MPC but login fails, check **System Settings → Privacy & Security → Local Network → MPC Sample Lights**, then try again. If setup is interrupted, leave the MPC powered on for a minute so the sampler can recover. If a saved device identity has changed, stop and verify the device before reconnecting.

When finished, save your work and turn off Developer Mode and Remote Screen if you no longer need them. To remove the Mac app, quit Lights and move it from Applications to the Trash.

This is an independent project. This repository contains the user guide. The Mac app is distributed through [Releases](https://github.com/GroupWork888/mpc-sample-lights/releases).
