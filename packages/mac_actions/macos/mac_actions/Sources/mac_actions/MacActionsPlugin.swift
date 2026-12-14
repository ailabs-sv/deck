import AppKit
import FlutterMacOS

/// Mirrors `MacActionResult` in Dart.
enum ActionResult: String {
  case ok, appNotFound, needsPermission, failed, cannotMove
}

public class MacActionsPlugin: NSObject, FlutterPlugin {
  private let appsQueue = DispatchQueue(label: "mac_actions.apps", qos: .userInitiated)
  private let statsQueue = DispatchQueue(label: "mac_actions.stats", qos: .utility)
  private let switchQueue = DispatchQueue(label: "mac_actions.switches", qos: .userInitiated)
  private let stats = SystemStats()
  private let keepAwake = KeepAwake()
  private let recorder = ComboRecorder()
  private var activity: NSObjectProtocol?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "mac_actions", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(MacActionsPlugin(), channel: channel)
    FlutterEventChannel(name: "mac_actions/open_apps", binaryMessenger: registrar.messenger)
      .setStreamHandler(OpenAppsStream())
    FlutterEventChannel(name: "mac_actions/displays", binaryMessenger: registrar.messenger)
      .setStreamHandler(DisplaysStream())
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let text = call.arguments as? String
    let on = call.arguments as? Bool

    switch call.method {
    case "listApps":
      inBackground(appsQueue, result) {
        Apps.list().map { ["bundleId": $0.bundleId, "name": $0.name, "path": $0.path] }
      }
    case "appIcon":
      guard let bundleId = arguments?["bundleId"] as? String,
        let size = arguments?["size"] as? Int, (1...1024).contains(size)
      else { return result(badArguments(call)) }
      inBackground(appsQueue, result) {
        Apps.icon(bundleId: bundleId, size: size).map(FlutterStandardTypedData.init(bytes:))
      }
    case "siteTile":
      guard let png = arguments?["image"] as? FlutterStandardTypedData,
        let size = arguments?["size"] as? Int, (1...1024).contains(size)
      else { return result(badArguments(call)) }
      inBackground(appsQueue, result) {
        SiteTile.png(from: png.data, size: size).map(FlutterStandardTypedData.init(bytes:))
      }
    case "openApp":
      guard let text else { return result(badArguments(call)) }
      Opener.openApp(bundleId: text) { result($0.rawValue) }
    case "openAppOnDisplay":
      guard let bundleId = arguments?["bundleId"] as? String,
        let number = arguments?["display"] as? Int
      else { return result(badArguments(call)) }
      // -1 is `MacDisplay.other` in Dart.
      let display = CGDirectDisplayID(exactly: number)
      guard display != nil || number == -1 else { return result(badArguments(call)) }
      Opener.openApp(bundleId: bundleId, display: display) { result($0.rawValue) }
    case "openUrl":
      guard let text else { return result(badArguments(call)) }
      Opener.openUrl(text) { result($0.rawValue) }
    case "sendKeys":
      guard let arguments, let combo = KeyCombo(arguments) else {
        return result(badArguments(call))
      }
      result(Keyboard.send(combo).rawValue)
    case "sendKeysTo":
      guard let bundleId = arguments?["bundleId"] as? String,
        let combo = (arguments?["combo"] as? [String: Any]).flatMap(KeyCombo.init)
      else { return result(badArguments(call)) }
      AppKeys.send(combo, to: bundleId, windowTitle: arguments?["windowTitle"] as? String) {
        result($0.rawValue)
      }
    case "audioApps":
      inBackground(statsQueue, result) { AudioApps.now().map(\.asMap) }
    case "systemStats":
      inBackground(statsQueue, result) { [stats] in
        stats.read() ?? FlutterError(code: "no-stats", message: nil, details: nil)
      }
    case "keepAwake":
      guard let on else { return result(badArguments(call)) }
      result(
        keepAwake.set(on) ? nil : FlutterError(code: "keep-awake", message: nil, details: nil))
    case "runCommand":
      guard let command = text.flatMap(SystemCommand.init) else {
        return result(badArguments(call))
      }
      command.run { result($0.rawValue) }
    case "setMicMuted":
      guard let on else { return result(badArguments(call)) }
      inBackground(switchQueue, result) { Microphone.setMuted(on).rawValue }
    case "opensAtLogin":
      inBackground(switchQueue, result) { LoginItem.isOn }
    case "setOpensAtLogin":
      guard let on else { return result(badArguments(call)) }
      inBackground(switchQueue, result) { LoginItem.set(on) }
    case "hasAccessibility":
      result(AXIsProcessTrusted())
    case "requestAccessibility":
      Keyboard.requestAccessibility()
      result(nil)
    case "recordCombo":
      recorder.start { result($0?.asMap) }
    case "cancelRecording":
      recorder.cancel()
      result(nil)
    case "preventAppNap":
      // The plain .userInitiated option would also keep the Mac awake.
      activity = activity ?? ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Answering the phone")
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func inBackground(
    _ queue: DispatchQueue, _ result: @escaping FlutterResult, _ work: @escaping () -> Any?
  ) {
    queue.async {
      let value = work()
      DispatchQueue.main.async { result(value) }
    }
  }

  private func badArguments(_ call: FlutterMethodCall) -> FlutterError {
    FlutterError(
      code: "bad-arguments", message: "\(call.method): \(call.arguments ?? "nil")", details: nil)
  }
}

private final class OpenAppsStream: NSObject, FlutterStreamHandler {
  private let watcher = OpenAppsWatcher()

  func onListen(withArguments _: Any?, eventSink: @escaping FlutterEventSink) -> FlutterError? {
    watcher.start { eventSink(["running": Array($0.running), "active": $0.active as Any]) }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    watcher.stop()
    return nil
  }
}

private final class DisplaysStream: NSObject, FlutterStreamHandler {
  private let watcher = DisplaysWatcher()

  func onListen(withArguments _: Any?, eventSink: @escaping FlutterEventSink) -> FlutterError? {
    watcher.start { eventSink($0.map(\.asMap)) }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    watcher.stop()
    return nil
  }
}
