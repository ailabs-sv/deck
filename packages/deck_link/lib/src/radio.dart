import 'dart:typed_data';

/// The seam over the Bluetooth plugin. Implementations hold no policy.
enum RadioState { unknown, on, off, unauthorized, unsupported }

abstract interface class PhoneRadio {
  /// Asks for the Bluetooth permission if it was not given yet.
  Future<void> requestPermission();
  Future<RadioState> state();

  /// A hint to look at [state] again. Not every change is reported.
  Stream<void> get stateChanges;

  /// Ids of Macs running Deck. Scans while listened to. [fast] costs battery.
  Stream<String> scan({required bool fast});

  /// Returns once frames can flow both ways.
  Future<RadioPipe> connect(String id);
}

abstract interface class RadioPipe {
  int get frameSize;

  /// Buffers until listened to, done when the connection dropped.
  Stream<Uint8List> get frames;

  /// Completes when the platform accepted the frame.
  Future<void> write(Uint8List frame);
  Future<void> close();
}

abstract interface class HostRadio {
  Future<RadioState> state();

  /// Publishes the service and advertises it. Harmless if already done.
  Future<void> serve();
  Stream<({String phone, bool subscribed})> get subscriptions;
  Stream<({String phone, Uint8List frame})> get frames;
  Future<int> frameSize(String phone);

  /// Completes when the platform accepted the frame.
  Future<void> notify(String phone, Uint8List frame);
  Future<void> stop();
}
