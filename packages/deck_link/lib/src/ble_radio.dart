import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:universal_ble/universal_ble.dart';

import 'framing.dart';
import 'radio.dart';

const _service = '7d9f0001-5a3c-4e1b-9c41-2f6b8a0d1e10';
const _toMac = '7d9f0002-5a3c-4e1b-9c41-2f6b8a0d1e10';
const _toPhone = '7d9f0003-5a3c-4e1b-9c41-2f6b8a0d1e10';

/// The longest value a characteristic can have, whatever the MTU.
const _maxValue = 512;

class BlePhoneRadio implements PhoneRadio {
  @override
  Future<void> requestPermission() => UniversalBle.requestPermissions();

  @override
  Future<RadioState> state() async {
    if (!await UniversalBle.hasPermissions()) return RadioState.unauthorized;
    return switch (await UniversalBle.getBluetoothAvailabilityState()) {
      AvailabilityState.poweredOn => RadioState.on,
      AvailabilityState.poweredOff => RadioState.off,
      AvailabilityState.unauthorized => RadioState.unauthorized,
      AvailabilityState.unsupported => RadioState.unsupported,
      // Android says "unknown" only when there is no Bluetooth adapter.
      AvailabilityState.unknown when defaultTargetPlatform == TargetPlatform.android => RadioState.unsupported,
      AvailabilityState.unknown || AvailabilityState.resetting => RadioState.unknown,
    };
  }

  /// Coming back on screen counts as a change: Xiaomi refuses a scan started
  /// in the background without telling the app, so it has to be started again.
  @override
  Stream<void> get stateChanges {
    final changes = StreamController<void>();
    final power = UniversalBle.availabilityStream.listen(changes.add);
    final screen = AppLifecycleListener(onResume: () => changes.add(null));
    changes.onCancel = () {
      screen.dispose();
      return power.cancel();
    };
    return changes.stream;
  }

  @override
  Stream<String> scan({required bool fast}) {
    late final StreamSubscription<BleDevice> results;
    late final StreamController<String> out;
    out = StreamController(
      onListen: () async {
        results = UniversalBle.scanStream.listen((d) {
          if (!out.isClosed && d.services.contains(_service)) out.add(d.deviceId);
        });
        try {
          await UniversalBle.startScan(
            scanFilter: ScanFilter(withServices: [_service]),
            platformConfig: PlatformConfig(
              android: AndroidOptions(scanMode: fast ? AndroidScanMode.lowLatency : AndroidScanMode.balanced),
            ),
          );
        } catch (e) {
          if (!out.isClosed) out.addError(e);
        }
      },
      onCancel: () async {
        await results.cancel();
        await UniversalBle.stopScan().catchError((Object e) => debugPrint('stop scan: $e'));
      },
    );
    return out.stream;
  }

  @override
  Future<RadioPipe> connect(String id) async {
    final pipe = _BlePipe(id);
    try {
      await pipe.open();
      return pipe;
    } catch (_) {
      await pipe.close();
      rethrow;
    }
  }
}

class _BlePipe implements RadioPipe {
  _BlePipe(this.id);

  final String id;
  final _frames = StreamController<Uint8List>();
  final _subs = <StreamSubscription<void>>[];

  @override
  int frameSize = minFrameBytes;
  @override
  Stream<Uint8List> get frames => _frames.stream;

  Future<void> open() async {
    await UniversalBle.connect(id, timeout: const Duration(seconds: 10));
    _subs.addAll([
      UniversalBle.connectionStream(id).listen((connected) {
        if (!connected) unawaited(_frames.close());
      }),
      UniversalBle.characteristicValueStream(id, _toPhone, serviceId: _service).listen((v) {
        if (!_frames.isClosed) _frames.add(v);
      }),
    ]);
    final android = BleCapabilities.supportsConnectionPriorityApi;
    if (android) {
      try {
        await UniversalBle.requestConnectionPriority(id, BleConnectionPriority.highPerformance);
      } catch (e) {
        debugPrint('connection priority: $e');
      }
    }
    await UniversalBle.discoverServices(id);
    // The phone and the Mac both switch a new link to the faster 2M radio mode
    // and their requests collide. Data sent before the second try is through
    // can leave the link dead for 5 s. Android has no event here for "done".
    if (android) await Future<void>.delayed(const Duration(seconds: 1));
    final mtu = await UniversalBle.requestMtu(id, 517);
    frameSize = (mtu - 3).clamp(minFrameBytes, _maxValue);
    await UniversalBle.subscribeNotifications(id, _service, _toPhone);
  }

  @override
  Future<void> write(Uint8List frame) => UniversalBle.write(id, _service, _toMac, frame, withoutResponse: true);

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    unawaited(_frames.close());
    // Also needed after a failed connect, or Android keeps trying.
    await UniversalBle.disconnect(id, timeout: const Duration(seconds: 3));
  }
}

class BleHostRadio implements HostRadio {
  final _frames = StreamController<({String phone, Uint8List frame})>.broadcast();

  @override
  Future<RadioState> state() async => switch (await UniversalBlePeripheral.getAvailabilityState()) {
    PeripheralReadinessState.ready => RadioState.on,
    PeripheralReadinessState.bluetoothOff => RadioState.off,
    PeripheralReadinessState.unauthorized => RadioState.unauthorized,
    PeripheralReadinessState.unsupported => RadioState.unsupported,
    PeripheralReadinessState.unknown => RadioState.unknown,
  };

  @override
  Future<void> serve() async {
    UniversalBlePeripheral.setWriteRequestHandlers((phone, characteristic, offset, value) {
      if (value != null && characteristic == _toMac) _frames.add((phone: phone, frame: value));
      return PeripheralWriteRequestResult();
    });
    if ((await UniversalBlePeripheral.getServices()).isEmpty) {
      await UniversalBlePeripheral.addService(
        BlePeripheralService(
          uuid: _service,
          characteristics: [
            BlePeripheralCharacteristic(
              uuid: _toMac,
              properties: [CharacteristicProperty.write, CharacteristicProperty.writeWithoutResponse],
              permissions: [PeripheralAttributePermission.writeable],
            ),
            BlePeripheralCharacteristic(
              uuid: _toPhone,
              properties: [CharacteristicProperty.notify],
              permissions: [PeripheralAttributePermission.readable],
            ),
          ],
        ),
      );
    }
    final advertising = await UniversalBlePeripheral.getAdvertisingState();
    if (advertising == PeripheralAdvertisingState.idle || advertising == PeripheralAdvertisingState.error) {
      await UniversalBlePeripheral.startAdvertising(services: [_service]);
    }
  }

  @override
  Stream<({String phone, bool subscribed})> get subscriptions => UniversalBlePeripheral.characteristicSubscriptionStream
      .where((e) => e.characteristicId == _toPhone)
      .map((e) => (phone: e.deviceId, subscribed: e.isSubscribed));

  @override
  Stream<({String phone, Uint8List frame})> get frames => _frames.stream;

  @override
  Future<int> frameSize(String phone) async =>
      min(await UniversalBlePeripheral.getMaximumNotifyLength(phone) ?? minFrameBytes, _maxValue);

  @override
  Future<void> notify(String phone, Uint8List frame) =>
      UniversalBlePeripheral.updateCharacteristicValue(characteristicId: _toPhone, value: frame, deviceId: phone);

  @override
  Future<void> stop() async {
    UniversalBlePeripheral.setWriteRequestHandlers(null);
    await UniversalBlePeripheral.stopAdvertising();
    await UniversalBlePeripheral.clearServices();
  }
}
