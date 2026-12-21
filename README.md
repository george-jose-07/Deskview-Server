# DeskView Server

The Windows side of DeskView: a Flutter desktop app that lets your phone view and control your PC, and keeps an eye on its health. It is a Flutter rewrite of the earlier Python app.

The phone app is a separate client and is not part of this repository.

## Features

**Remote access** (phone to PC, over WebRTC)
- Live screen streaming with multi-monitor support and quality presets (low to ultra, or auto)
- Mouse, keyboard, text input and shortcuts, with an optional view-only mode
- File browsing, download and upload (up to 2 GB per upload), limited to the folders you share, once **Allow shared folders** is on
- Optional text clipboard sync and an **Allow this phone?** prompt for each connection
- Delete devices and their data from your account
- Live system stats, PC details, Wi-Fi scan, LAN scan, connection check and speed test

**Monitoring** (works without the phone)
- Live CPU, GPU, memory, disk and network graphs, plus battery and busiest programs
- Alerts when CPU, GPU or memory stays above your limit for 10 seconds, with optional Windows notifications
- Usage history in CSV, with manual or automatic clean-up
- Network outage and data-use history

**Desktop**
- Runs in the system tray, optionally starting with Windows
- Light, dark and auto themes with colour families

## Requirements

- Windows 10 or 11
- Flutter 3.41 or newer (Dart 3.11 or newer)
- Visual Studio with the **Desktop development with C++** workload
- Windows Developer Mode switched on (Flutter plugins need it)
- A Firebase project with **Email/Password** sign-in and **Cloud Firestore**
- GPU readings need an NVIDIA graphics card

## Setup

```powershell
git clone https://github.com/george-jose-07/Deskview-Server.git
cd Deskview-Server
flutter pub get

dart pub global activate flutterfire_cli
flutterfire configure --platforms=windows   # creates lib/firebase_options.dart

flutter run -d windows
```

`flutterfire configure` needs the Firebase CLI, signed in with `firebase login`. `lib/firebase_options.dart` is git-ignored, so every developer has to generate it. The phone app must use the same Firebase project.

Firestore security rules are not included in this repository. Before using DeskView, add rules so that each user can only reach their own profile, devices and calls.

## Build

```powershell
flutter build windows --release
```

The app is written to `build\windows\x64\runner\Release\`. Copy the whole folder, not only the `.exe`. Put it somewhere your user can write to (not `Program Files`), because DeskView saves its data next to the executable.

## Usage

1. Sign in or create an account.
2. Open **Device permission** and press **Grant access**. Shared folders, clipboard sync and connection approval are separate switches, all off by default.
3. Sign in to the phone app with the same account and connect.

Closing the window keeps DeskView running in the tray. Use the tray menu to quit.

| Page | What it shows |
|---|---|
| Home | Live graphs, busiest programs, drives, per-thread load |
| Device permission | Access on/off, view-only switches, devices, shared folders |
| Network | Live speed, adapter details, uptime, data used, speed test |
| Profile | Name, date of birth, password reset, sign out |
| Settings | Theme, startup, device name, alerts, data, activity log |
| About | Full hardware details |

## How it works

1. The phone writes a WebRTC offer and its login token to `calls/<deviceId>` in Firestore.
2. The PC verifies that the token belongs to the account that owns it.
3. The PC writes back an answer, and the two connect using a public STUN server.
4. Data channels carry `stats`, `screen`, `control`, `files`, `info` and `clipboard`.

The screen is sent as JPEG frames captured with GDI and encoded on a separate isolate.

## Data

Stored in `MonitorData\` next to the executable:

| File | Contents |
|---|---|
| `prefs.json` | Settings |
| `device_id.txt` | This PC's ID |
| `shared_folders.json` | Folders the phone can open |
| `usage-YYYY-MM.csv` | Usage history, one row every 10 seconds |
| `alert.csv` | Alerts |
| `network_history.json` | Outages and data use |
| `deskview.log` | Activity log |

On first run, DeskView creates and shares `%USERPROFILE%\DeskView Share`.

## Project layout

```
lib/
  main.dart         startup and single-instance check
  app_state.dart    app state, sign-in, tray
  core/             preferences, logging, theme, Win32 bindings
  services/         WebRTC server, screen, input, files, monitoring, Firebase
  ui/               pages and widgets
test/               monitoring and alert tests
tools/              icon preparation script
windows/            Windows runner
```

## Tests

```powershell
flutter test
```

## Security notes

- Remote access stays on until you revoke it. Grant it only on an account with a strong password.
- View-only mode blocks mouse, keyboard, file uploads and phone-to-PC clipboard.
- With clipboard sync on, anything you copy (including passwords) is sent to the phone.
- Anyone with control access can do what you can do on this PC.

## Known limitations

- Windows only.
- No TURN server, so connections can fail on restrictive networks.
- No audio. Clipboard sync is text only, and the phone app must be open in front.
