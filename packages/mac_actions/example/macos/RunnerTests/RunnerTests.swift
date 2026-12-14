import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem
import IOKit.pwr_mgt
import Testing

@testable import mac_actions

@Suite(.serialized) @MainActor struct RunnerTests {
  // MARK: Apps

  @Test func listsEachAppOnceInNameOrder() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func addApp(_ path: String, id: String) throws {
      let contents = root.appendingPathComponent("\(path).app/Contents")
      try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
      let info = ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"]
      try PropertyListEncoder().encode(info).write(to: contents.appendingPathComponent("Info.plist"))
    }
    try addApp("one/zebra", id: "test.zebra")
    try addApp("one/Apple", id: "test.apple")
    try addApp("one/Utilities/mango", id: "test.mango")
    try addApp("one/Driver.bundle/Helper", id: "test.helper")
    try addApp("two/Apple copy", id: "test.apple")

    let apps = Apps.list(in: ["one", "two"].map(root.appendingPathComponent))
      .filter { $0.bundleId.hasPrefix("test.") }
    #expect(apps.map(\.name) == ["Apple", "mango", "zebra"])
  }

  @Test func listsSafariAndFinder() {
    let ids = Apps.list().map(\.bundleId)
    #expect(ids.contains("com.apple.Safari"))
    #expect(ids.contains("com.apple.finder"))
  }

  @Test(arguments: [64, 128]) func iconIsExactlyTheSizeAskedForAndStable(size: Int) throws {
    let icon = try #require(Apps.icon(bundleId: "com.apple.calculator", size: size))
    let image = try #require(NSBitmapImageRep(data: icon))
    #expect(image.pixelsWide == size)
    #expect(image.pixelsHigh == size)
    #expect(Apps.icon(bundleId: "com.apple.calculator", size: size) == icon)
  }

  @Test func missingAppHasNoIcon() {
    #expect(Apps.icon(bundleId: "no.such.app", size: 128) == nil)
  }

  // MARK: Open apps

  /// The test host stands in for any app: it gains and loses its own Dock icon.
  @Test func followsAnAppThatBecomesRegularLater() async throws {
    let me = try #require(Bundle.main.bundleIdentifier)
    let watcher = OpenAppsWatcher()
    var states: [OpenApps] = []
    watcher.start { states.append($0) }
    defer {
      watcher.stop()
      NSApp.setActivationPolicy(.regular)
    }
    #expect(states.count == 1, "the current state comes at once")
    #expect(states[0].running.contains(me))
    #expect(states[0].running.contains("com.apple.finder"))

    NSApp.setActivationPolicy(.accessory)
    #expect(await eventually { states.last?.running.contains(me) == false })
    NSApp.setActivationPolicy(.regular)
    #expect(await eventually { states.last?.running.contains(me) == true })
    #expect(zip(states, states.dropFirst()).allSatisfy { $0 != $1 }, "no repeats")

    watcher.stop()
    let count = states.count
    NSApp.setActivationPolicy(.accessory)
    #expect(await eventually { !OpenApps.now().running.contains(me) })
    #expect(states.count == count, "nothing after stopping")

    watcher.start { states.append($0) }
    #expect(states.count == count + 1, "and it can start again")
  }

  private func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<40 where !condition() { try? await Task.sleep(nanoseconds: 50_000_000) }
    return condition()
  }

  // MARK: Opening

  @Test(arguments: ["file:///etc/hosts", "javascript:alert(1)", "example.com", "https://", "ssh://host", ""])
  func refusesAnythingButWebUrls(url: String) {
    #expect(Opener.webUrl(url) == nil)
  }

  @Test(arguments: ["https://example.com/a?b=c", "HTTP://example.com"])
  func acceptsWebUrls(url: String) {
    #expect(Opener.webUrl(url) != nil)
  }

  @Test func slowLaunchIsAnsweredOnceAsOk() async throws {
    var replies: [ActionResult] = []
    let once = Opener.replyOnce(patience: 0.05) { replies.append($0) }
    try await Task.sleep(nanoseconds: 200_000_000)
    once(.failed)
    try await Task.sleep(nanoseconds: 50_000_000)
    #expect(replies == [.ok])
  }

  // MARK: Displays

  @Test func listsDisplaysMainFirstAndOnlyOnce() throws {
    let displays = Display.now()
    let main = try #require(displays.first)
    #expect(main.id == CGMainDisplayID())
    #expect(main.frame.origin == .zero)
    #expect(Set(displays.map(\.id)).count == displays.count)
    #expect(Set(displays.map(\.name)).count == displays.count)
    for display in displays {
      #expect(display.frame == CGDisplayBounds(display.id), "the same space as the window server")
    }
  }

  @Test func numbersDisplaysOfTheSameModel() {
    #expect(Display.numbered(["LG", "Dell", "LG", "LG"]) == ["LG", "Dell", "LG 2", "LG 3"])
  }

  @Test func reportsDisplaysOnlyWhenTheyChange() {
    let watcher = DisplaysWatcher()
    var reports = 0
    watcher.start { _ in reports += 1 }
    #expect(reports == 1, "the current state comes at once")
    NotificationCenter.default.post(
      name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    #expect(reports == 1)
    watcher.stop()
  }

  // MARK: Moving windows

  private let large = CGRect(x: 0, y: 25, width: 2000, height: 1100)
  private let small = CGRect(x: -1000, y: 300, width: 1000, height: 600)

  @Test func flipsFromAppKitToYDown() {
    let above = CGRect(x: 10, y: 1152, width: 100, height: 50)
    #expect(
      WindowGeometry.flipped(above, mainHeight: 1152)
        == CGRect(x: 10, y: -50, width: 100, height: 50))
  }

  @Test func centredWindowStaysCentredAndKeepsItsSize() {
    let window = CGRect(x: 800, y: 375, width: 400, height: 400)
    #expect(
      WindowGeometry.moved(window, from: large, to: small)
        == CGRect(x: -700, y: 400, width: 400, height: 400))
  }

  @Test func windowAgainstTheEdgesStaysAgainstThem() {
    let window = CGRect(x: 1600, y: 725, width: 400, height: 400)
    let moved = WindowGeometry.moved(window, from: large, to: small)
    #expect(moved.maxX == small.maxX)
    #expect(moved.maxY == small.maxY)
  }

  @Test func shrinksOnlyTheSideThatDoesNotFit() {
    let window = CGRect(x: 100, y: 25, width: 1500, height: 500)
    let moved = WindowGeometry.moved(window, from: large, to: small)
    #expect(moved.width == 1000)
    #expect(moved.height == 500)
    #expect(moved.minX == small.minX)
    #expect(WindowGeometry.moved(small, from: small, to: large).size == small.size)
  }

  @Test(arguments: [
    CGRect(x: -500, y: -90, width: 300, height: 300),
    CGRect(x: 1900, y: 1090, width: 300, height: 300),
    CGRect(x: 0, y: 0, width: 5000, height: 5000),
  ])
  func alwaysEndsInsideTheTarget(window: CGRect) {
    #expect(small.contains(WindowGeometry.moved(window, from: large, to: small)))
  }

  @Test func windowIsOnTheDisplayThatHasItsCentre() {
    let window = CGRect(x: -100, y: 400, width: 300, height: 200)
    #expect(WindowGeometry.isOn(large, window: window))
    #expect(!WindowGeometry.isOn(small, window: window))
  }

  @Test func displayThatIsGoneHasNoMover() {
    #expect(WindowMover(display: 0xFFFF_FFF0) == nil)
  }

  @Test func ourOwnWindowsCannotBeMoved() throws {
    let mover = try #require(WindowMover(display: CGMainDisplayID()))
    #expect(mover.moveFrontWindow(of: getpid(), until: .distantFuture) == .cannotMove)
  }

  private func moveToSmall(patience: TimeInterval = 2, _ find: () -> FrontWindow) -> ActionResult {
    let areas = [large, small].map { WindowMover.Area(frame: $0, visible: $0) }
    return WindowMover(target: areas[1], areas: areas)
      .moveWindow(until: Date(timeIntervalSinceNow: patience), find: find)
  }

  @Test func movesAWindowThatTakesAWhileToAppear() {
    let window = FakeWindow(CGRect(x: 800, y: 375, width: 400, height: 400))
    var asked = 0
    let result = moveToSmall {
      asked += 1
      return asked == 1 ? .noAnswer : asked == 2 ? .none : .found(window)
    }
    #expect(result == .ok)
    #expect(window.frame == CGRect(x: -700, y: 400, width: 400, height: 400))
    #expect(window.placed == 1)
  }

  @Test func movesAgainWhenTheAppPutsItsWindowBack() {
    let window = FakeWindow(CGRect(x: 800, y: 375, width: 400, height: 400))
    window.ignores = 2
    #expect(moveToSmall { .found(window) } == .ok)
    #expect(window.placed == 3)
  }

  @Test func theNextDisplayStaysTheSameHoweverOftenItTries() {
    let areas = [large, small].map { WindowMover.Area(frame: $0, visible: $0) }
    func toNext(_ window: FakeWindow) -> ActionResult {
      WindowMover(target: nil, areas: areas)
        .moveWindow(until: Date(timeIntervalSinceNow: 2)) { .found(window) }
    }
    let window = FakeWindow(CGRect(x: 800, y: 375, width: 400, height: 400))
    window.ignores = 2
    #expect(toNext(window) == .ok)
    #expect(WindowGeometry.isOn(small, window: window.frame!))
    #expect(toNext(window) == .ok)
    #expect(WindowGeometry.isOn(large, window: window.frame!))
  }

  @Test func givesUpOnAWindowThatStays() {
    let window = FakeWindow(CGRect(x: 800, y: 375, width: 400, height: 400))
    window.ignores = .max
    #expect(moveToSmall { .found(window) } == .cannotMove)
    #expect(window.placed == 5)
  }

  @Test func leavesFullScreenAndFixedWindowsAlone() {
    let fullScreen = FakeWindow(large)
    fullScreen.isFullScreen = true
    let fixed = FakeWindow(large)
    fixed.canMove = false
    for window in [fullScreen, fixed] {
      #expect(moveToSmall { .found(window) } == .cannotMove)
      #expect(window.placed == 0)
    }
  }

  @Test func windowAlreadyThereStaysAsItIs() {
    let window = FakeWindow(small)
    window.isFullScreen = true
    #expect(moveToSmall { .found(window) } == .ok)
    #expect(window.placed == 0)
  }

  @Test func appWithoutWindowsIsFineButOneThatHangsIsNot() {
    #expect(moveToSmall(patience: 0.3) { .none } == .ok)
    #expect(moveToSmall(patience: 0.3) { .noAnswer } == .cannotMove)
  }

  // MARK: Stats

  @Test func statsMakeSense() throws {
    let stats = SystemStats()
    let first = try #require(stats.read())
    Thread.sleep(forTimeInterval: 0.2)
    let second = try #require(stats.read())
    for read in [first, second] {
      let cpu = try #require(read["cpu"] as? Double)
      #expect((0...1).contains(cpu))
      let used = try #require(read["memoryUsed"] as? Int)
      let total = try #require(read["memoryTotal"] as? Int)
      #expect(used > 1 << 30 && used < total)
      let free = try #require(read["diskFree"] as? Int)
      let disk = try #require(read["diskTotal"] as? Int)
      #expect(free > 0 && free < disk)
      #expect((0...1).contains(read["volume"] as? Double ?? 0))
      #expect((0...1).contains(read["battery"] as? Double ?? 0))
    }
    #expect(second["networkIn"] as! Int >= first["networkIn"] as! Int)
  }

  @Test func cpuCountersMayStartAgainFromZero() {
    // In the order user, system, idle, nice.
    let ticks = CpuMeter.ticks(
      from: [[UInt32.max - 9, 0, 100, 0], [0, 0, 0, 0]], to: [[10, 20, 160, 0], [0, 0, 100, 0]])
    #expect(ticks.busy == 40)
    #expect(ticks.total == 200)
  }

  @Test func readsTheBatteryInEachState() {
    func state(_ source: String, charging: Bool, empty: Int, full: Int) -> Battery.State? {
      Battery.state(of: [
        "Type": "InternalBattery", "Current Capacity": 80, "Max Capacity": 100,
        "Power Source State": source, "Is Charging": charging,
        "Time to Empty": empty, "Time to Full Charge": full,
      ])
    }
    func expected(onPower: Bool, _ minutes: Int?) -> Battery.State {
      Battery.State(level: 0.8, onPower: onPower, minutesLeft: minutes)
    }
    let ac = "AC Power"
    let battery = "Battery Power"
    #expect(state(ac, charging: true, empty: 0, full: 42) == expected(onPower: true, 42))
    #expect(state(ac, charging: true, empty: 0, full: -1) == expected(onPower: true, nil))
    #expect(state(ac, charging: false, empty: 0, full: 42) == expected(onPower: true, nil))
    #expect(state(battery, charging: false, empty: 300, full: 0) == expected(onPower: false, 300))
    #expect(state(battery, charging: false, empty: -1, full: 0) == expected(onPower: false, nil))
    #expect(Battery.state(of: ["Type": "UPS", "Current Capacity": 80, "Max Capacity": 100]) == nil)
  }

  // MARK: Keeping awake

  @Test func keepsAwakeOnceHoweverOftenItIsAsked() {
    let before = ownAssertions()
    var awake: KeepAwake? = KeepAwake()
    for _ in 0..<2 { #expect(awake!.set(true)) }
    #expect(ownAssertions() == before + 2, "the display and the system")
    for _ in 0..<2 { #expect(awake!.set(false)) }
    #expect(ownAssertions() == before)
    awake!.set(true)
    awake = nil
    #expect(ownAssertions() == before, "lets go when it is freed")
  }

  private func ownAssertions() -> Int {
    var all: Unmanaged<CFDictionary>?
    IOPMCopyAssertionsByProcess(&all)
    let byProcess = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
    return byProcess?[NSNumber(value: getpid())]?
      .filter { $0["AssertName"] as? String == "Kept awake by the user" }.count ?? 0
  }

  // MARK: Media keys

  /// Only made, never posted: this would start the music.
  @Test func mediaKeysCarryTheirCodeAndState() throws {
    let events = try #require(MediaKey.events(for: NX_KEYTYPE_NEXT)).compactMap(NSEvent.init)
    #expect(events.map(\.subtype.rawValue) == [8, 8])
    #expect(events.map(\.data1) == [17 << 16 | 0xA00, 17 << 16 | 0xB00])
  }

  // MARK: Sending

  @Test func eventsCarryKeyCodeAndOnlyTheAskedModifiers() throws {
    let combo = KeyCombo(keyCode: 0x15, keyLabel: "4", modifiers: ["command", "shift"])
    let events = try #require(Keyboard.events(for: combo))
    #expect(events.map(\.type) == [.keyDown, .keyUp])
    for event in events {
      #expect(event.getIntegerValueField(.keyboardEventKeycode) == 0x15)
      #expect(event.flags.intersection(allModifiers) == [.maskCommand, .maskShift])
    }
  }

  @Test func arrowsKeepTheFlagsSystemShortcutsNeed() throws {
    let combo = KeyCombo(keyCode: CGKeyCode(kVK_LeftArrow), keyLabel: "←", modifiers: ["control"])
    let event = try #require(Keyboard.events(for: combo)?.first)
    #expect(event.flags.isSuperset(of: [.maskControl, .maskSecondaryFn, .maskNumericPad]))
  }

  @Test func refusesMapsItWouldMisread() {
    #expect(KeyCombo(["keyCode": 70000, "keyLabel": "A", "modifiers": []]) == nil)
    #expect(KeyCombo(["keyCode": 0, "keyLabel": "A", "modifiers": ["cmd"]]) == nil)
  }

  // MARK: Labels

  @Test func namesKeysWithoutAPrintableCharacter() {
    #expect(Keyboard.label(for: CGKeyCode(kVK_Return)) == "Return")
    #expect(Keyboard.label(for: CGKeyCode(kVK_LeftArrow)) == "←")
    #expect(Keyboard.label(for: CGKeyCode(kVK_F5)) == "F5")
    #expect(Keyboard.label(for: 0x7F) == "Key 127")
  }

  @Test func readsLettersFromTheLayoutInUpperCase() {
    let label = Keyboard.label(for: CGKeyCode(kVK_ANSI_A))
    #expect(label.count == 1)
    #expect(label == label.uppercased())
  }

  // MARK: Recording

  @Test func keepsTheShortcutFromTheMenusEvenWhenHeld() async {
    let menu = MenuSpy(key: "y")
    defer { menu.remove() }
    await press(kVK_ANSI_Y, .command)
    #expect(menu.count == 1, "the spy must work for the rest to mean anything")

    let recorder = ComboRecorder()
    var recorded: [KeyCombo?] = []
    recorder.start { recorded.append($0) }
    await press(kVK_ANSI_Y, .command)
    await press(kVK_ANSI_Y, .command, isRepeat: true)
    await press(kVK_ANSI_Y, .command, type: .keyUp)
    #expect(recorded.map(\.?.keyCode) == [CGKeyCode(kVK_ANSI_Y)])
    #expect(recorded.first??.modifiers == ["command"])
    #expect(menu.count == 1)

    await press(kVK_ANSI_Y, .command)
    #expect(menu.count == 2, "keys work again once it is released")
  }

  @Test func escapeCancelsButEscapeWithModifiersIsRecorded() async {
    let recorder = ComboRecorder()
    var recorded: [KeyCombo?] = []
    recorder.start { recorded.append($0) }
    await press(kVK_Escape)
    recorder.start { recorded.append($0) }
    await press(kVK_Escape, [.command, .option])
    recorder.cancel()

    #expect(recorded.count == 2)
    #expect(recorded.first == .some(nil))
    #expect(recorded.last??.modifiers == ["command", "option"])
  }

  @Test func secondRecordingAndCancelEndTheFirstWithNil() {
    let recorder = ComboRecorder()
    var first: [KeyCombo?] = []
    var second: [KeyCombo?] = []
    recorder.start { first.append($0) }
    recorder.start { second.append($0) }
    #expect(first == [nil])
    #expect(second.isEmpty)
    recorder.cancel()
    recorder.cancel()
    #expect(first == [nil])
    #expect(second == [nil])
  }

  private let allModifiers: CGEventFlags = [
    .maskCommand, .maskShift, .maskAlternate, .maskControl, .maskAlphaShift,
  ]

  /// Puts a key event in this app's own queue and lets the app handle it.
  private func press(
    _ keyCode: Int, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false,
    type: NSEvent.EventType = .keyDown
  ) async {
    let event = NSEvent.keyEvent(
      with: type, location: .zero, modifierFlags: flags, timestamp: 0,
      windowNumber: NSApp.windows.first?.windowNumber ?? 0, context: nil,
      characters: "y", charactersIgnoringModifiers: "y", isARepeat: isRepeat,
      keyCode: UInt16(keyCode))!
    NSApp.postEvent(event, atStart: false)
    try? await Task.sleep(nanoseconds: 50_000_000)
  }
}

private final class FakeWindow: MovableWindow {
  private(set) var frame: CGRect?
  private(set) var placed = 0
  var isFullScreen = false
  var canMove = true
  /// How many moves it undoes before it gives in.
  var ignores = 0

  init(_ frame: CGRect) { self.frame = frame }

  func unminimise() {}

  func place(_ frame: CGRect) {
    placed += 1
    if placed > ignores { self.frame = frame }
  }
}

/// A menu item that counts how often its Cmd shortcut gets through.
@MainActor private final class MenuSpy: NSObject {
  private(set) var count = 0
  private let item = NSMenuItem(title: "Spy", action: nil, keyEquivalent: "")

  init(key: String) {
    super.init()
    let submenu = NSMenu(title: "Spy")
    let entry = NSMenuItem(title: "Spy", action: #selector(hit), keyEquivalent: key)
    entry.target = self
    submenu.addItem(entry)
    item.submenu = submenu
    NSApp.mainMenu?.addItem(item)
  }

  @objc private func hit() { count += 1 }

  func remove() { NSApp.mainMenu?.removeItem(item) }
}
