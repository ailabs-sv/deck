# Deck: architecture

A phone acts as a stream deck for a Mac over Bluetooth Low Energy, so it works
where public Wi-Fi blocks devices from reaching each other. Android first, iOS
later, macOS is the only host.

```
apps/deck               phone app: the deck
apps/host               Mac app: editor, saved settings, runs presses
packages/deck_protocol  shared models, messages, sessions, interfaces, fakes
packages/deck_ui        how a page looks: block layout, colours, icons, motion
packages/deck_link      Bluetooth: the real DeckLink for both ends
packages/mac_actions    macOS plugin: apps, icons, shortcuts, URLs, monitors,
                        system stats, sound, keeping awake
```

## Rules

- **The phone never says what to do, only which button.** It sends a key id and
  the Mac looks up the action. No command, path or URL comes from the phone.
  Where a press needs more (a monitor, another spot), it picks from what the Mac
  sent, and the Mac checks it.
- **Mac is the BLE peripheral, phone is the central.** Measured on an M-series
  Mac and a Xiaomi 13: 31 ms median round trip, 53 ms p95, 44 KB/s to the phone.
- **Nothing Android-only on a required path.** iOS must be able to follow.
- **Data from the other side is untrusted.** Malformed input is dropped.
- UI code depends on `DeckController`, `DeckLink` and `MacActions`, never on
  Bluetooth or Swift directly. Each has a fake.

## Flow

1. Phone finds the service UUID, connects, subscribes, sends `Hello` with the
   hash of its cached layout.
2. Mac replies `Welcome`, plus `Layout` if the hash is different.
3. Phone asks for icons it has not cached. Mac sends each PNG once.
4. `Press` is answered by `Ack` with a `PressStatus`.
5. Edits on the Mac push a new `Layout` straight away.
6. `Activity` says which apps are open and which is in front, as key ids: after
   `Welcome` and `Layout`, then on every change.
7. `Readings` says what widgets show, by key id, only those that changed and
   never faster than the link takes them. Not part of `Layout`, whose hash would
   otherwise change every two seconds.
8. `Displays` lists the monitors. A `Press` may name one of them, or say "the
   other one" (`DeckDisplay.other`): only the Mac knows where a window is.
9. `Move` (a button to another spot, swapping) and `Accent` are edits made on
   the phone. The Mac applies them like its own, so they can be undone there.

## Layout

A page is a list of blocks (big, wide, panel) in reading order. Their place is
computed on each screen by `DeckGrid.arrange`, so the Mac's editor and the phone
always agree and nothing about the phone's screen has to be sent. How it looks
and moves: `docs/DESIGN.md`.

A widget in a panel can ask for up to four columns. It gets as many as are empty
to its right (`DeckBlock.spans`), so no combination of buttons is invalid.

## Meetings and media

`apps/host/lib/live.dart` asks Core Audio every 2 s, while a phone is connected,
which apps use the microphone and which make sound. That needs no permission. A
known call app or a browser with the microphone is a meeting; other sound is
media. The Mac then adds one page of its own at the end of the layout, with
negative ids, which is never saved. The phone needs to know nothing about it.

Shortcuts go to the meeting's app, which comes to the front for a moment. Meet is
told apart by the title of its window, which needs Accessibility, and nothing is
typed unless that window has the focus. Titles never leave the Mac. Whether the
call itself is muted is unknown; the Microphone switch is the Mac's own.

## Websites

A link shows the icon of its site, unless the user picks another one. The Mac
gets it from the site itself, keeps it for 30 days in `site-icons`, and draws it
in the shape of an app icon.

## Widgets

A widget is a button with a live reading, so it can sit in any spot and be moved
like any other. `apps/host/lib/readings.dart` makes the readings, words included:
a new widget of a known kind needs no new phone app. It samples every 2 s, and
only while a phone is connected or the window is visible.

The limits of coding agents come from their own command line tools
(`claude -p /usage`, which asks no model, and `codex app-server`), every 5
minutes. Deck never reads a token, and sends only percentages and reset times.
`~/.claude` and each `~/.claude-*` count as one account each. Cursor has no
command for this, so it is not supported.

## macOS actions

`packages/mac_actions` does everything on the Mac: lists apps and their icons,
follows which are open, opens apps (on a chosen display, or on the next one) and
URLs, sends and records keyboard shortcuts, also to an app that is not in front,
says which apps use sound, follows the displays, reads how the Mac is doing,
keeps it awake, and does what the keyboard's top row does. `lib/src/api.dart` is
the contract; `FakeMacActions` stands in for it in tests.

- The app using it must not be sandboxed, and needs the Accessibility
  permission for `sendKeys` and `sendKeysTo`, for `openApp` with a `display`, and
  for the playPause, next and previous commands. Volume and microphone need none.
- `recordCombo` cannot see shortcuts that macOS itself takes first, such as
  Cmd+Tab, Cmd+Space or Cmd+Shift+4.
- A microphone without a mute switch is turned down to 0 instead, and its
  earlier volume is kept in the app's preferences until it is unmuted.
- `audioApps` needs macOS 14.2. It finds the app behind a helper process with a
  function that is in no public header.
- `setOpensAtLogin` needs macOS 13. Before that it does nothing and gives false.

`packages/mac_actions/example` is a test bench with a button for every method. It
also runs commands given as arguments and prints the results, so it can be used
without touching its window:

```sh
cd packages/mac_actions/example && flutter build macos --debug
open -g --stdout /tmp/bench.log build/macos/Build/Products/Debug/mac_actions_example.app \
  --args listApps appIcon=com.apple.Notes wait=2 openApp=com.apple.calculator
```

Some take a value: `openAppOnDisplay=com.apple.calculator@2` (an id from
`watchDisplays`), `keepAwake=true`, `setMicMuted=false`, `runCommand=volumeUp`.
Beware of `runCommand=displayOff` and `setOpensAtLogin=true`, which do just that.

Besides `flutter test`, the Swift side has its own tests:

```sh
cd packages/mac_actions/example/macos && xcodebuild test -workspace Runner.xcworkspace -scheme Runner
```

## Bluetooth

- Service `7d9f0001-5a3c-4e1b-9c41-2f6b8a0d1e10`
- Phone to Mac (write, write without response) `7d9f0002-...`
- Mac to phone (notify) `7d9f0003-...`

## Not done yet

Pairing and encryption. Until then anyone in Bluetooth range could connect and
press the configured buttons.
