import AppKit

struct OpenApps: Equatable {
  let running: Set<String>
  let active: String?

  static func now() -> OpenApps {
    let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    return OpenApps(
      running: Set(apps.compactMap(\.bundleIdentifier)),
      active: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
  }
}

/// Reports the open apps at once, then on every change. Main thread only.
final class OpenAppsWatcher {
  private var workspace: [NSKeyValueObservation] = []
  private var policies: [NSRunningApplication: NSKeyValueObservation] = [:]
  private var last: OpenApps?
  private var onChange: ((OpenApps) -> Void)?

  deinit { stop() }

  func start(_ onChange: @escaping (OpenApps) -> Void) {
    stop()
    self.onChange = onChange
    // Properties rather than launch notifications, which are not sent for an
    // app that starts as a helper and gets its Dock icon later.
    workspace = [
      NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
        self?.watchPolicies()
        self?.report()
      },
      NSWorkspace.shared.observe(\.frontmostApplication) { [weak self] _, _ in self?.report() },
    ]
    watchPolicies()
    report()
  }

  func stop() {
    workspace = []
    watchPolicies(of: [])
    last = nil
    onChange = nil
  }

  private func watchPolicies(
    of apps: [NSRunningApplication] = NSWorkspace.shared.runningApplications
  ) {
    let gone = Set(policies.keys).subtracting(apps)
    for app in gone {
      // Explicitly, while the app object is still alive: AppKit crashes if it
      // is freed with an observer left on it.
      policies[app]?.invalidate()
      policies[app] = nil
    }
    for app in apps where policies[app] == nil {
      policies[app] = app.observe(\.activationPolicy) { [weak self] _, _ in self?.report() }
    }
  }

  private func report() {
    let now = OpenApps.now()
    guard now != last else { return }
    last = now
    onChange?(now)
  }
}
