<p align="center">
  <img src="apps/host/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="128" height="128" alt="Deck icon">
</p>

<h1 align="center">Deck</h1>

<p align="center">Your Android phone as a stream deck for your Mac, over Bluetooth.</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-black" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-12%2B-black" alt="macOS 12 or later">
  <img src="https://img.shields.io/badge/Android-7.0%2B-black" alt="Android 7.0 or later">
  <img src="https://img.shields.io/badge/Flutter-stable-black" alt="Flutter">
</p>

Deck shows a page of buttons on your phone and runs them on your Mac. The two
talk over Bluetooth, not Wi-Fi, so it works in cafés, hotels and offices whose
network keeps devices apart.

<p align="center">
  <img src="docs/screenshots/home-upright-dark.png" width="19%" alt="A page of apps and shortcuts, dark">
  <img src="docs/screenshots/home-upright-light.png" width="19%" alt="The same page, light">
  <img src="docs/screenshots/system-upright-dark.png" width="19%" alt="System widgets: CPU, memory, agent limits, battery, timer">
  <img src="docs/screenshots/menu-big-upright-dark.png" width="19%" alt="Holding an app to pick its monitor">
</p>
<p align="center">
  <img src="docs/screenshots/home-sideways-dark.png" width="78%" alt="The deck sideways">
</p>

## Features

- **Apps.** Open or bring an app to the front, with its real icon. A dot shows
  which apps are open, and the one you are using is highlighted. Hold an app to
  send it to another monitor.
- **Shortcuts.** Copy, paste, screenshot, or any keyboard shortcut.
- **Links.** Open a website, shown with its own icon.
- **Widgets.** CPU, memory, disk, battery, network, a clock, a focus timer,
  keep awake, the microphone, and how much of your Claude Code or Codex usage is
  left.
- **Meetings and media.** While you are in a call or playing something, a page
  with the right controls appears on its own.
- **Your layout.** Pages of big, wide and small buttons, edited on the Mac. Drag
  buttons around on the phone. Light and dark, upright or sideways.

## How it works

| Part | Runs on | Folder |
| --- | --- | --- |
| **Deck** | Android phone | [`apps/deck`](apps/deck) |
| **Deck for Mac** | Mac | [`apps/host`](apps/host) |

The phone only says which button was pressed; the Mac decides what that button
does. Nothing the phone sends can run a command, a path or a URL the Mac did not
already have. More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

> [!WARNING]
> Pairing and encryption are not done yet. Until they are, anyone within
> Bluetooth range who runs Deck can connect to your Mac and press the buttons you
> set up. Quit Deck for Mac when you are not using it.

## Installation

There are no signed downloads yet, so for now you build both apps from source.
It takes about ten minutes the first time.

### Requirements
- A Mac with Bluetooth, on macOS 12 Monterey or later.
- An Android phone with Bluetooth LE, on Android 7.0 or later.
- [Flutter](https://docs.flutter.dev/get-started/install/macos) on the stable
  channel, with Dart 3.14 or later.
- Xcode, to build the Mac app.
- The Android SDK, from Android Studio or the command-line tools, to build the
  phone app. Run `flutter doctor` and fix anything it reports for Android and
  macOS.
- A USB cable for the phone, or wireless debugging.

### 1. Get the code

```sh
git clone https://github.com/ailabs-sv/Deck.git
cd Deck
```

### 2. Install Deck for Mac

```sh
cd apps/host
flutter build macos --release
cp -R build/macos/Build/Products/Release/Deck.app /Applications/
open /Applications/Deck.app
```

The first time it opens:

1. **Bluetooth.** macOS asks whether Deck may use Bluetooth. Allow it. If you
   said no, go to System Settings › Privacy & Security › Bluetooth.
2. **Accessibility.** Shortcuts, copy and paste, moving windows and some meeting
   controls need it. When a button needs it, Deck asks. You can also turn it on
   in System Settings › Privacy & Security › Accessibility. Until then those
   buttons show "Not allowed" on the phone.

#### Signing (optional)

The build is signed ad hoc, which is enough to run it on your own Mac. macOS
ties the Accessibility permission to the signature, though, so after every
rebuild you may need to turn Accessibility off and on again for Deck. To avoid
that, sign with your Apple team: create
`apps/host/macos/Runner/Configs/Signing.local.xcconfig` containing

```
DEVELOPMENT_TEAM = YOURTEAMID
```

Git ignores this file, so your team ID stays on your machine.

### 3. Install Deck on the phone

1. Turn on Developer options on the phone (tap *Build number* seven times in
   *About phone*), then turn on **USB debugging**. On Xiaomi phones also turn on
   **Install via USB**.
2. Connect the phone and check that Flutter sees it:

   ```sh
   flutter devices
   ```

3. Build and install:

   ```sh
   cd apps/deck
   flutter build apk --release
   flutter install --release
   ```

   With more than one device connected, add `-d <device id>` to
   `flutter install`.

   You can also copy `build/app/outputs/flutter-apk/app-release.apk` to the
   phone and open it there. Android then asks you to allow installs from that
   app.

> [!NOTE]
> The release build is signed with the debug key, which is fine for your own
> phone. To publish it, set up
> [your own key](https://docs.flutter.dev/deployment/android#sign-the-app).

> [!IMPORTANT]
> `flutter install` uninstalls the old version first, so the phone forgets its
> theme and accent colour. Its buttons come back from the Mac. To keep
> everything, use `adb install -r build/app/outputs/flutter-apk/app-release.apk`.

### 4. Connect

1. Open Deck for Mac and keep it running.
2. Open Deck on the phone and allow **Nearby devices** (on Android 11 and older
   it asks for **Location** instead, which Android needs for any Bluetooth
   scan). There is no pairing step: the phone finds the Mac by itself.
3. Once the dot at the top turns green, the phone shows the buttons. Set them up
   in the window of Deck for Mac. Changes show up on the phone right away.

Only one phone is connected at a time. A second phone waits until the first one
leaves.

## Updating

```sh
git pull
```

Then repeat steps 2 and 3. Your buttons are kept in
`~/Library/Application Support/Deck/deck.json`, not in the app, so they survive
updates.

## Uninstalling

- **Mac:** quit Deck, delete `/Applications/Deck.app`, and if you want your
  buttons gone too, `~/Library/Application Support/Deck`. Then remove Deck from
  Accessibility and Bluetooth in System Settings › Privacy & Security.
- **Phone:** uninstall it like any other app.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| The phone says "Turn on Bluetooth" | Turn on Bluetooth on the phone. |
| The phone says "Allow Nearby devices…" | Settings › Apps › Deck › Permissions. |
| The dot never turns green | Check that Deck for Mac is open and that Bluetooth is on and allowed on the Mac. Close Deck on any other phone. |
| A button shows "Not allowed" | Give Deck Accessibility on the Mac. If it is already on, turn it off and on again (see Signing). |
| `flutter install` finds no device | Check the cable and USB debugging, then run `adb devices` and accept the prompt on the phone. |
| macOS says the app "cannot be opened" | You copied a build made on another Mac. Build it on yours, or right-click it, choose Open, and confirm. |

## Development

Both apps also run with fakes, without Bluetooth or a second device:

```sh
cd apps/host && flutter run -d macos --dart-define=FAKE=true   # pretend phone and apps
cd apps/deck && flutter run --dart-define=FAKE=true            # pretend Mac
```

The fake Mac keeps its own deck in `~/Library/Application Support/Deck (fake)`.
The real one keeps the light or dark choice in `settings.json`, next to
`deck.json`. To see the Mac window without running it,
`flutter test test/pictures_test.dart --dart-define=OUT=<folder>` in `apps/host`
writes pictures of it in light and dark.

| Folder | What is in it |
| --- | --- |
| `packages/deck_protocol` | Shared models and messages |
| `packages/deck_ui` | How a page looks and moves |
| `packages/deck_link` | Bluetooth for both sides |
| `packages/mac_actions` | The macOS side of every action |
| `design/icon` | The app icon and the script that draws it |
| `docs/screenshots` | Made by `apps/deck/test/pictures_test.dart` with `ICONS` set |

How the phone looks and moves is described in [docs/DESIGN.md](docs/DESIGN.md).
Issues and pull requests are welcome; for anything large, open an issue first.

## License

[MIT](LICENSE) © 2026 Ai Labs
