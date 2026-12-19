# DeskView for Windows (Flutter) - setup

1. New Flutter project in Android Studio: name `deskview`, type Application, platform **Windows only**.
2. Copy this folder's `lib/`, `tools/`, `pubspec.yaml` over the new project (replace `lib/main.dart`).
3. Copy `BebasNeue-Regular.ttf` (from the Python repo's assets/) into `assets/`.
4. `python tools/prepare_assets.py path\to\deskview.ico`  (makes the PNG and tray icons)
5. Replace `windows\runner\resources\app_icon.ico` with deskview.ico.
6. Terminal commands: see the chat answer (flutter pub get, flutterfire configure, flutter run -d windows).
