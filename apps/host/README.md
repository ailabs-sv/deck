# Deck for Mac

Edits the buttons shown on the phone and runs them when they are pressed. The
deck is saved in `~/Library/Application Support/Deck/deck.json`, and the light or
dark choice next to it in `settings.json`.

```
flutter run -d macos                          # real Bluetooth and actions
flutter run -d macos --dart-define=FAKE=true  # pretend phone and apps
```

The fake mode keeps its own deck in `Application Support/Deck (fake)`.

To see the window without running it, `flutter test test/pictures_test.dart
--dart-define=OUT=<folder>` writes pictures of it in light and dark.
