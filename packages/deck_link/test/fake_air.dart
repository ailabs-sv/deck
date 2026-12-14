import 'dart:async';
import 'dart:typed_data';

import 'package:deck_link/src/radio.dart';

/// A Mac and any number of phones within radio range of each other.
class FakeAir {
  late final host = FakeHostRadio(this);
  final phones = <FakePhoneRadio>[];
  bool inRange = true;
  Duration frameTime = const Duration(milliseconds: 10);

  FakePhoneRadio phone(String id) {
    final p = FakePhoneRadio(this, id);
    phones.add(p);
    return p;
  }
}

class FakePhoneRadio implements PhoneRadio {
  FakePhoneRadio(this.air, this.id);
  final FakeAir air;
  final String id;
  final changes = StreamController<void>.broadcast();
  RadioState current = RadioState.on;
  FakePipe? pipe;
  int connects = 0;
  final scans = <bool>[];

  void setState(RadioState s) {
    current = s;
    if (s != RadioState.on) pipe?.drop();
    changes.add(null);
  }

  @override
  Future<void> requestPermission() async {}
  @override
  Future<RadioState> state() async => current;
  @override
  Stream<void> get stateChanges => changes.stream;

  @override
  Stream<String> scan({required bool fast}) {
    scans.add(fast);
    late final Timer timer;
    // An onCancel of our own, because the default cancel future escapes fakeAsync.
    final out = StreamController<String>(onCancel: () async => timer.cancel());
    timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (air.inRange && air.host.advertising && current == RadioState.on) out.add('mac');
    });
    return out.stream;
  }

  @override
  Future<RadioPipe> connect(String mac) async {
    connects++;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!air.inRange || !air.host.advertising) throw StateError('connect failed');
    air.host.subs.add((phone: id, subscribed: true));
    return pipe = FakePipe(this);
  }
}

class FakePipe implements RadioPipe {
  FakePipe(this.radio);
  final FakePhoneRadio radio;
  final _frames = StreamController<Uint8List>();

  @override
  int get frameSize => 182;
  @override
  Stream<Uint8List> get frames => _frames.stream;
  void deliver(Uint8List f) {
    if (!_frames.isClosed) _frames.add(f);
  }

  /// Both sides notice.
  void drop() {
    if (_frames.isClosed) return;
    unawaited(_frames.close());
    radio.air.host.subs.add((phone: radio.id, subscribed: false));
  }

  @override
  Future<void> write(Uint8List f) async {
    await Future<void>.delayed(radio.air.frameTime);
    if (_frames.isClosed) throw StateError('gone');
    if (radio.air.inRange) radio.air.host.incoming.add((phone: radio.id, frame: f));
  }

  @override
  Future<void> close() async => drop();
}

class FakeHostRadio implements HostRadio {
  FakeHostRadio(this.air);
  final FakeAir air;
  final subs = StreamController<({String phone, bool subscribed})>.broadcast();
  final incoming = StreamController<({String phone, Uint8List frame})>.broadcast();
  RadioState current = RadioState.on;
  bool advertising = false;

  @override
  Future<RadioState> state() async => current;
  @override
  Future<void> serve() async => advertising = true;
  @override
  Stream<({String phone, bool subscribed})> get subscriptions => subs.stream;
  @override
  Stream<({String phone, Uint8List frame})> get frames => incoming.stream;
  @override
  Future<int> frameSize(String phone) async => 512;
  @override
  Future<void> stop() async => advertising = false;

  /// Like macOS: accepts up to 20 frames at once, the radio works them off.
  final _accepted = <Future<void>>[];
  Future<void> _air = Future.value();

  @override
  Future<void> notify(String phone, Uint8List frame) async {
    final turn = _air = _air.then((_) => Future.delayed(air.frameTime)).then((_) => _arrive(phone, frame));
    _accepted.add(turn);
    if (_accepted.length > 20) await _accepted.removeAt(0);
  }

  void _arrive(String phone, Uint8List frame) {
    if (air.inRange) air.phones.firstWhere((p) => p.id == phone).pipe?.deliver(frame);
  }
}
