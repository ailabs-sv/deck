# mac_actions

Lists apps and their icons, follows which are open, opens apps (on a chosen
display, or on the next one) and URLs, sends and records keyboard shortcuts, also
to an app that is not in front, says which apps use sound, follows the displays,
reads how the Mac is doing, keeps it awake, and does what the keyboard's top row
does. macOS only. `lib/src/api.dart` is the contract; `FakeMacActions`
stands in for it in tests.

- The app using this must not be sandboxed, and needs the Accessibility
  permission for `sendKeys` and `sendKeysTo`, for `openApp` with a `display`, and for the
  playPause, next and previous commands. Volume and microphone need none.
- `recordCombo` cannot see shortcuts that macOS itself takes first, such as
  Cmd+Tab, Cmd+Space or Cmd+Shift+4.
- A microphone without a mute switch is turned down to 0 instead, and its
  earlier volume is kept in the app's preferences until it is unmuted.
- `audioApps` needs macOS 14.2. It finds the app behind a helper process with a
  function that is in no public header.
- `setOpensAtLogin` needs macOS 13. Before that it does nothing and gives false.

## Test bench

`example` has a button for every method. It also runs commands given as arguments
and prints the results, so it can be used without touching its window:

    cd example && flutter build macos --debug
    open -g --stdout /tmp/bench.log build/macos/Build/Products/Debug/mac_actions_example.app \
      --args listApps appIcon=com.apple.Notes wait=2 openApp=com.apple.calculator

Some take a value: `openAppOnDisplay=com.apple.calculator@2` (an id from
`watchDisplays`), `keepAwake=true`, `setMicMuted=false`, `runCommand=volumeUp`.
Beware of `runCommand=displayOff` and `setOpensAtLogin=true`, which do just that.

## Tests

    flutter test
    cd example/macos && xcodebuild test -workspace Runner.xcworkspace -scheme Runner
