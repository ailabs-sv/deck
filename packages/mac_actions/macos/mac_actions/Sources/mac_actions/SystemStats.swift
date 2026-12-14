import Foundation
import IOKit.ps

/// Keeps the last CPU counters, so use one instance from one queue, not the main one.
final class SystemStats {
  private let cpu = CpuMeter()
  private var disk: (read: Date, free: Int, total: Int)?

  /// As `SystemStats` in Dart, without the values this Mac does not have. Nil
  /// only if the kernel refuses to answer.
  func read() -> [String: Any]? {
    guard let cpu = cpu.read(), let memoryUsed = Memory.used(), let disk = readDisk(),
      let network = Network.read()
    else { return nil }
    var stats: [String: Any] = [
      "cpu": cpu,
      "cores": ProcessInfo.processInfo.processorCount,
      "memoryUsed": memoryUsed,
      "memoryTotal": Int(clamping: ProcessInfo.processInfo.physicalMemory),
      "diskFree": disk.free,
      "diskTotal": disk.total,
      "networkIn": Int(clamping: network.received),
      "networkOut": Int(clamping: network.sent),
    ]
    if let battery = Battery.read() {
      stats["battery"] = battery.level
      stats["charging"] = battery.onPower
      stats["minutesLeft"] = battery.minutesLeft
    }
    let output = AudioDevice.output
    stats["volume"] = output?.volume.map { Double($0) }
    stats["muted"] = output?.isMuted ?? false
    stats["micMuted"] = Microphone.isMuted
    return stats
  }

  /// Every 30 s: it changes slowly, and takes longer than all the rest.
  private func readDisk() -> (free: Int, total: Int)? {
    if let disk, abs(disk.read.timeIntervalSinceNow) < 30 { return (disk.free, disk.total) }
    guard let now = Disk.read() else { return nil }
    disk = (Date(), now.free, now.total)
    return now
  }
}

/// `mach_host_self` hands out a new reference each time, which would leak.
private let host = mach_host_self()

final class CpuMeter {
  struct Ticks {
    let busy: UInt64
    let total: UInt64
  }

  private var last: [[UInt32]]?
  private var load = 0.0

  /// 0 to 1 over all cores since the last call. The first takes 0.2 s.
  func read() -> Double? {
    if last == nil {
      last = Self.counters()
      Thread.sleep(forTimeInterval: 0.2)
    }
    guard let before = last, let now = Self.counters() else { return nil }
    let ticks = Self.ticks(from: before, to: now)
    // The counters move 100 times a second: too soon means nothing new.
    guard ticks.total > 0 else { return load }
    last = now
    load = Double(ticks.busy) / Double(ticks.total)
    return load
  }

  static func ticks(from before: [[UInt32]], to now: [[UInt32]]) -> Ticks {
    var idle: UInt64 = 0
    var total: UInt64 = 0
    for (old, new) in zip(before, now) {
      for state in new.indices {
        // They start again from 0 after about 500 days.
        let spent = UInt64(new[state] &- old[state])
        total += spent
        if state == Int(CPU_STATE_IDLE) { idle += spent }
      }
    }
    return Ticks(busy: total - idle, total: total)
  }

  /// For each core, the ticks in each state since the start.
  private static func counters() -> [[UInt32]]? {
    var cores: natural_t = 0
    var info: processor_info_array_t?
    var count: mach_msg_type_number_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &info, &count) == KERN_SUCCESS,
      let info
    else { return nil }
    defer {
      vm_deallocate(
        mach_task_self_, vm_address_t(bitPattern: info),
        vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride))
    }
    let states = Int(CPU_STATE_MAX)
    return (0..<Int(cores)).map { core in
      (0..<states).map { UInt32(bitPattern: info[core * states + $0]) }
    }
  }
}

enum Memory {
  /// "Memory Used" in Activity Monitor: app memory, wired and compressed.
  static func used() -> Int? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let status = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &count)
      }
    }
    guard status == KERN_SUCCESS else { return nil }
    let pages = Int(stats.internal_page_count) - Int(stats.purgeable_count)
      + Int(stats.wire_count) + Int(stats.compressor_page_count)
    return pages * Int(vm_kernel_page_size)
  }
}

enum Disk {
  static func read() -> (free: Int, total: Int)? {
    // A new URL each time, because a URL remembers the values it has read.
    let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
    ])
    guard let free = values?.volumeAvailableCapacityForImportantUsage,
      let total = values?.volumeTotalCapacity
    else { return nil }
    return (Int(free), total)
  }
}

enum Network {
  /// Bytes since the start, over Ethernet and Wi-Fi. Traffic through a VPN
  /// passes one of these too, so its own interface would count it twice.
  static func read() -> (received: UInt64, sent: UInt64)? {
    // Neither getifaddrs nor NET_RT_IFLIST2: macOS gives an ordinary app only
    // the low 32 bits of those, which start again from 0 every 4 GB.
    var last: Int32 = 0
    guard query([IFMIB_SYSTEM, IFMIB_IFCOUNT], into: &last), last > 0 else { return nil }

    var received: UInt64 = 0
    var sent: UInt64 = 0
    for index in 1...last {
      var interface = ifmibdata()
      // Numbers are skipped where an interface has gone.
      guard query([IFMIB_IFDATA, index, IFDATA_GENERAL], into: &interface),
        interface.ifmd_flags & UInt32(IFF_UP) != 0,
        withUnsafeBytes(of: interface.ifmd_name, { $0.starts(with: "en".utf8) })
      else { continue }
      received += interface.ifmd_data.ifi_ibytes
      sent += interface.ifmd_data.ifi_obytes
    }
    return (received, sent)
  }

  private static func query<T: BitwiseCopyable>(_ name: [Int32], into value: inout T) -> Bool {
    var name = [CTL_NET, PF_LINK, NETLINK_GENERIC] + name
    var size = MemoryLayout<T>.size
    return sysctl(&name, UInt32(name.count), &value, &size, nil, 0) == 0
  }
}

enum Battery {
  struct State: Equatable {
    let level: Double
    let onPower: Bool
    let minutesLeft: Int?
  }

  static func read() -> State? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
    else { return nil }
    return sources.lazy.compactMap { source in
      (IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any])
        .flatMap(state)
    }.first
  }

  /// Nil for anything but the Mac's own battery, such as a UPS.
  static func state(of source: [String: Any]) -> State? {
    guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
      let now = source[kIOPSCurrentCapacityKey] as? Int,
      let full = source[kIOPSMaxCapacityKey] as? Int, full > 0
    else { return nil }
    let onPower = source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
    let minutes = source[onPower ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
    // On power it can also be full, or held at 80%: then there is no time to give.
    let isCounting = !onPower || source[kIOPSIsChargingKey] as? Bool == true
    return State(
      level: min(Double(now) / Double(full), 1), onPower: onPower,
      minutesLeft: isCounting ? minutes.flatMap { $0 > 0 ? $0 : nil } : nil)  // -1 is "guessing"
  }
}
