# Deck: notes for agents

Deck turns an Android phone into a stream deck for a Mac, over Bluetooth LE.
Flutter on both sides. The folder map is at the top of `docs/ARCHITECTURE.md`.
Read:

- `docs/ARCHITECTURE.md` before touching messages, Bluetooth, the host's
  actions, widgets or the meeting page.
- `docs/DESIGN.md` before changing anything the user sees on the phone or in
  the Mac editor.

## Checks

There is no CI and no workspace tool. Each of the six folders is its own
package, so run both commands in every folder you changed and in every folder
that depends on it:

- `deck_protocol` ← `deck_ui`, `deck_link`, both apps
- `deck_ui`, `deck_link` ← both apps
- `mac_actions` ← `apps/host` only

```sh
flutter analyze
flutter test
```

Folders: `packages/deck_protocol`, `packages/deck_ui`, `packages/deck_link`,
`packages/mac_actions`, `apps/deck`, `apps/host`. Lines such
as `request failed: boom` or `dropped a malformed message` in the test output
are expected: tests feed in bad input on purpose.

Skipped tests are opt-in, through `--dart-define`:

- Picture tests write PNGs to look at, given `OUT=/some/folder`: in
  `apps/*/test/pictures_test.dart` and `packages/deck_ui/test/key_face_test.dart`.
  Some also want `ICONS` (a folder of app icons) or `LUCIDE` (the font file);
  the defines are at the top of each test.
- `REAL=true` makes `cli_agent_usage_test.dart` ask the coding agents on this Mac.

To try a change without Bluetooth or a second device, run either app with fakes:
`flutter run --dart-define=FAKE=true` (add `-d macos` in `apps/host`).

## Rules

- **The phone sends only which button.** A key id, or a choice among options the
  Mac already sent. Commands, paths and URLs live on the Mac alone.
- **Data from the other side is untrusted.** Drop malformed input.
- **Keep required paths free of Android-only calls**, so iOS can follow.
- **UI code talks to `DeckController`, `DeckLink` and `MacActions`**, never to
  Bluetooth or Swift directly. Each has a fake, and tests use it.
- **Design numbers live in `packages/deck_ui`** (`DeckColors`, `DeckGrid`,
  `DeckMotion`, `KeyFace`). Use them; add new ones there.
- **Monochrome.** Colour comes from app icons, the green connected dot and the
  accent dot of the app in use. New UI stays ink on ground.
- **Animate transforms, opacity and paint**, so one button repaints alone (a test
  checks this). With "remove animations" on, only fades.
- **The app icon comes from `design/icon/generate.mjs`**
  (`node design/icon/generate.mjs`, needs `rsvg-convert`). Edit the script and
  regenerate; it writes every platform's files.

## Gotchas

- The meeting and media page is added by the Mac with negative ids and is never
  saved to `deck.json`.
- `flutter install` uninstalls first, wiping the phone's theme and accent. To
  keep them, run `adb install -r build/app/outputs/flutter-apk/app-release.apk`
  from `apps/deck`.
- `apps/host/macos/Runner/Configs/Signing.local.xcconfig` holds a personal team
  ID and is ignored by git. Keep it that way.
- Pairing and encryption are not done. Do not describe the link as secure.

## Docs

These are the only Markdown files. Keep to them: put new material in the one
whose purpose fits, and ask before adding another `.md` file.

| File | Purpose |
| --- | --- |
| `README.md` | What Deck is, install, update, uninstall, troubleshooting, development. |
| `AGENTS.md` | This file: how agents work in this repo. |
| `CLAUDE.md` | Loads `AGENTS.md` for Claude Code. Holds nothing else. |
| `docs/ARCHITECTURE.md` | Folder map, rules, message flow, Bluetooth, widgets, meetings. |
| `docs/DESIGN.md` | How the phone and the Mac editor look and move. |
| `apps/host/README.md` | Running Deck for Mac, its fake mode and its pictures. |
| `packages/mac_actions/README.md` | What the macOS plugin does and where its contract is. |
| `apps/deck/README.md` | Flutter template, not maintained. |
| `packages/deck_protocol/README.md`, `CHANGELOG.md` | Flutter templates, not maintained. |
| `apps/deck/ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md` | Flutter template, not maintained. |

## Writing

Docs, UI copy and commit messages use short, plain sentences. Commits: a short
subject, then a body saying what changed and why.

Commits name only their human author. Leave out `Co-Authored-By` and any other
trailer that credits Claude or another agent or tool.
