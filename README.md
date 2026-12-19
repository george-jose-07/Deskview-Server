# deskview_server

Deskview Server

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## New layout (side panel)

The signed-in app now has a side panel with six pages:

| Page | What it shows |
|---|---|
| Home | Live graphs (last 60 s) of CPU, GPU, memory, disk (usage + read/write speed) and network (down/up speed), busiest programs, drives, per-thread load |
| Device permission | Remote access on/off, view-only switches, what is allowed right now, devices on the account, shared folders |
| Network | Live speed, Wi-Fi/adapter details, internet uptime and data used, speed test, connection check |
| Profile | Name, date of birth, password reset, sign out |
| Settings | Theme (sun / moon / auto, colour families), start with Windows, device name, activity log |
| About | Full hardware details of this computer (system, processor, graphics, memory, storage, board and BIOS), Rescan and Copy |

Themes: pick Light (sun), Dark (moon) or Auto, then a colour. Each colour is a soft tint in light mode
(light blue, light green...) and a deep shade in dark mode. `Default` is white in light mode and black in dark mode.
Old `prefs.json` theme names (midnight, ocean...) are converted automatically.
