<img src="SudoBar/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="SudoBar icon: the letters su on a white tile" width="96">

# SudoBar

A small macOS menu bar app for settings that usually take a trip to System Settings.

<img src="docs/screenshot.png" alt="The SudoBar panel open below its menu bar icon, with switches, Bluetooth devices, sound devices, storage, system stats and a scratch pad" width="320">

**Mac only:** this app runs only on macOS. It does not support Windows, Linux, iPhone or iPad.

**[Download the latest version](https://github.com/akhil-code/sudobar/releases/latest/download/SudoBar.zip)**, then follow the [install steps](#install).

## Features

| Feature | Description |
| --- | --- |
| **Auto-hide Dock** | Turn Dock auto-hide on or off instantly. |
| **Keep screen awake** | Stop the display and the Mac from sleeping when idle, like `caffeinate -d`, for 1, 3 or 6 hours or with no limit. Point at the title to see when a time limit ends. Your choice is saved on this Mac: after a restart it turns back on when the app opens, and a time limit keeps its original end time. It only works while the app is running, so also turn on **Launch at login**. |
| **Bluetooth devices** | One row each for your keyboard, mouse and headphones. Choose a paired device once, then click **Connect** or **Disconnect** whenever you need to. Your choices are saved on this Mac. To pair a new device, choose **Pair new device…** in the menu, which opens System Settings. |
| **Sound output** | Choose the output device. |
| **Sound input** | Choose the input device and check its live input level directly below the picker. Enable the meter once to grant microphone access. It measures peak levels in dBFS while the panel is open. |
| **System** | CPU, memory and GPU use, how full the startup disk is, and current download and upload speed. Updates every 2 seconds while the panel is open, except storage, which updates when you open it. Free space includes what macOS can clear when needed, as in Finder. |
| **Launch at login** | Off until you turn it on. |
| **Scratch pad** | Jot down text or code. It is saved on this Mac as you type, and quotes and dashes stay exactly as typed. |

The device lists update when you plug in or remove a device, or when you change a device elsewhere in macOS. The app lives only in the menu bar and has no Dock icon. The meter processes levels locally and never saves audio. The app makes no network requests.

## Requirements

- macOS 14 or later (tested on macOS 27.3, Apple silicon)
- Xcode 26 or later, only to build from source

## Install

### Download

1. Download [SudoBar.zip](https://github.com/akhil-code/sudobar/releases/latest/download/SudoBar.zip) and open it to unzip the app.
2. Move `SudoBar.app` to your Applications folder.
3. Open it. macOS blocks it the first time, because the app is not notarized by Apple.
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway** next to the SudoBar message.

Click the **su** icon in the menu bar to open the panel. The app does not update itself: to update, quit it and repeat these steps with the new version. macOS may ask for microphone and Bluetooth access again. Older versions are on the [Releases page](https://github.com/akhil-code/sudobar/releases).

### Build from source

```bash
git clone https://github.com/akhil-code/sudobar.git
cd sudobar
./scripts/install.sh
```

The script builds the Release version, copies it to `/Applications` (replacing any earlier copy) and opens it.

The app is signed to run locally, so no Apple Developer account is needed.

### Uninstall

Turn off **Launch at login**, click **Quit**, then delete `/Applications/SudoBar.app`.

## Develop

Open `SudoBar.xcodeproj` in Xcode and run the `SudoBar` scheme.

```
SudoBar/
  SudoBarApp.swift         App entry point and menu bar item
  PanelView.swift          The panel, one section per feature
  Dock/                    Dock auto-hide
  Awake/                   Keep screen awake (IOKit power assertion) and its saved setting
  Bluetooth/               Saved keyboard, mouse and headphones (IOBluetooth and CoreBluetooth)
  Sound/                   Input and output devices (Core Audio)
  Storage/                 Startup disk space
  Stats/                   CPU, memory, GPU and network speed
  Login/                   Launch at login (ServiceManagement)
  Scratchpad/              Scratch pad text and its editor
SudoBarTests/              Unit tests and opt-in live tests
scripts/                   Install script, README screenshot and icon generator
docs/                      README screenshot
```

Each feature has a **service**, which talks to macOS, and a **model**, which holds the state the panel shows. To add a feature, create a folder with those two parts, add a section to `PanelView`, and create the model in `SudoBarApp`. Xcode picks up new files in these folders automatically.

The app icon and the menu bar icon are both drawn by `scripts/make-icon.swift`. To change them, edit it and run `swift scripts/make-icon.swift`.

After any change to the UI, run `./scripts/screenshot.sh` to redraw the screenshot at the top of this page. It shows the real panel with sample data, so nothing from your Mac appears in it. If the panel gets a new model, add sample data for it in `SudoBarTests/ScreenshotTests.swift`.

Every push to `main` builds the app on GitHub and publishes it as a new release, numbered `0.1.` plus the run number. The steps are in `.github/workflows/release.yml`. To push without a release, put `[skip ci]` in the commit message.
