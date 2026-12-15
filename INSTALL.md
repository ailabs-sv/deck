# Installing Deck

Deck turns an Android phone into a stream deck for your Mac. The phone and the
Mac talk over Bluetooth, so it also works on public Wi-Fi that keeps devices
apart. It has two parts, and you need both:

| Part | Runs on | Folder |
| --- | --- | --- |
| **Deck** | Android phone | `apps/deck` |
| **Deck for Mac** | Mac | `apps/host` |

There are no signed downloads yet, so for now you build both from source. It
takes about ten minutes the first time.

> [!WARNING]
> Pairing and encryption are not done yet. Until they are, anyone within
> Bluetooth range who runs Deck can connect to your Mac and press the buttons you
> set up. Quit Deck for Mac when you are not using it.

## Requirements

- A Mac with Bluetooth, on macOS 12 Monterey or later.
- An Android phone with Bluetooth LE, on Android 7.0 or later.
- [Flutter](https://docs.flutter.dev/get-started/install/macos) on the stable
  channel, with Dart 3.14 or later.
- Xcode, to build the Mac app.
- The Android SDK, from Android Studio or the command-line tools, to build the
  phone app. Run `flutter doctor` and fix anything it reports for Android and
  macOS.
- A USB cable for the phone, or wireless debugging.

## 1. Get the code

```sh
git clone https://github.com/ailabs-sv/Deck.git
cd Deck
```

## 2. Install Deck for Mac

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

### Signing (optional)

The build is signed ad hoc, which is enough to run it on your own Mac. macOS
ties the Accessibility permission to the signature, though, so after every
rebuild you may need to turn Accessibility off and on again for Deck. To avoid
that, sign with your Apple team: create
`apps/host/macos/Runner/Configs/Signing.local.xcconfig` containing

```
DEVELOPMENT_TEAM = YOURTEAMID
```

Git ignores this file, so your team ID stays on your machine.

## 3. Install Deck on the phone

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

## 4. Connect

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

## For developers

Each app runs with fakes as well, without Bluetooth or a phone:

```sh
cd apps/host && flutter run -d macos --dart-define=FAKE=true   # pretend phone and apps
cd apps/deck && flutter run --dart-define=FAKE=true            # pretend Mac
```

How the parts fit is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), and how
the phone looks and moves in [docs/DESIGN.md](docs/DESIGN.md). The app icon is
made by [design/icon/generate.mjs](design/icon/generate.mjs).

## License

[MIT](LICENSE)
