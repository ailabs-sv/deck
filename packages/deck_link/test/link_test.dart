import 'dart:async';
import 'dart:typed_data';

import 'package:deck_link/src/host_link.dart';
import 'package:deck_link/src/phone_link.dart';
import 'package:deck_link/src/radio.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_air.dart';

IconMessage icon(int size) => IconMessage('0123456789abcdef', Uint8List(size)..[0] = 9);
const ack = AckMessage(seq: 1, status: PressStatus.ok);
const second = Duration(seconds: 1);

void main() {
  late FakeAir air;
  late HostLink host;
  late FakePhoneRadio radio;
  late PhoneLink phone;

  void run(void Function(FakeAsync t) body) => fakeAsync((t) {
    air = FakeAir();
    host = HostLink(air.host);
    radio = air.phone('a');
    phone = PhoneLink(radio);
    body(t);
    unawaited(phone.dispose());
    unawaited(host.dispose());
    t.elapse(const Duration(minutes: 6));
  });

  void connect(FakeAsync t) {
    unawaited(host.start());
    unawaited(phone.start());
    t.elapse(second);
    expect((host.status.value, phone.status.value), (LinkStatus.connected, LinkStatus.connected));
  }

  test('connects, and sending works from inside the status change', () {
    run((t) {
      final got = <DeckMessage>[];
      host.messages.listen(got.add);
      phone.status.addListener(() {
        if (phone.status.value == LinkStatus.connected) unawaited(phone.send(const HelloMessage()));
      });
      connect(t);
      expect(got.single, isA<HelloMessage>());
    });
  });

  test('an ack does not wait for the icon in flight', () {
    run((t) {
      connect(t);
      final got = <Type>[];
      phone.messages.listen((m) => got.add(m.runtimeType));
      unawaited(host.send(icon(40000)));
      t.elapse(const Duration(milliseconds: 200));
      unawaited(host.send(ack));
      t.elapse(const Duration(milliseconds: 80));
      expect(got, [AckMessage]);
      t.elapse(second * 2);
      expect(got, [AckMessage, IconMessage]);
    });
  });

  test('a drop fails every pending send, and the link comes back by itself', () {
    run((t) {
      connect(t);
      final errors = <Object>[];
      unawaited(host.send(icon(40000)).catchError(errors.add));
      t.elapse(const Duration(milliseconds: 1));
      unawaited(host.send(icon(40000)).catchError(errors.add));
      radio.pipe!.drop();
      t.elapse(const Duration(milliseconds: 5));
      expect(errors, [isStateError, isStateError]);
      expect(host.status.value, LinkStatus.searching);
      expect(phone.status.value, LinkStatus.searching);
      expect(host.send(ack), throwsStateError);
      t.elapse(second);
      expect(phone.status.value, LinkStatus.connected);
      expect(host.status.value, LinkStatus.connected);
    });
  });

  test('half a message from before a drop is not completed after it', () {
    run((t) {
      connect(t);
      final got = <DeckMessage>[];
      phone.messages.listen(got.add);
      unawaited(host.send(icon(40000)).catchError((_) {}));
      t.elapse(const Duration(milliseconds: 100));
      radio.pipe!.drop();
      t.elapse(second * 3);
      unawaited(host.send(icon(600)));
      t.elapse(second);
      expect(got.map((m) => (m as IconMessage).png.length), [600]);
    });
  });

  test('silence without a disconnect event is noticed on both sides', () {
    run((t) {
      connect(t);
      air.inRange = false;
      t.elapse(second * 6);
      expect(phone.status.value, LinkStatus.searching);
      expect(host.status.value, LinkStatus.searching);
      t.elapse(const Duration(minutes: 10));
      air.inRange = true;
      t.elapse(second);
      expect(phone.status.value, LinkStatus.connected);
      expect(radio.scans.where((fast) => fast).length, 2, reason: 'slow scans while nothing is there');
    });
  });

  test('an idle link stays up', () {
    run((t) {
      connect(t);
      t.elapse(const Duration(hours: 1));
      expect(phone.status.value, LinkStatus.connected);
      expect(radio.connects, 1);
    });
  });

  test('a second phone waits its turn and leaves the first alone', () {
    run((t) {
      connect(t);
      final other = PhoneLink(air.phone('b'));
      final seen = <LinkStatus>{};
      other.status.addListener(() => seen.add(other.status.value));
      unawaited(other.start());
      t.elapse(second * 30);
      expect(seen, isNot(contains(LinkStatus.connected)));
      expect(radio.connects, 1);
      expect(air.phones[1].connects, lessThan(8));
      radio.setState(RadioState.off);
      t.elapse(second * 10);
      expect(other.status.value, LinkStatus.connected);
      unawaited(other.dispose());
    });
  });

  test('a phone the Mac gave up on reconnects as a new session', () {
    run((t) {
      connect(t);
      air.host.subs.add((phone: 'a', subscribed: false));
      t.elapse(second * 4);
      expect(radio.connects, 2);
      expect(host.status.value, LinkStatus.connected);
    });
  });

  test('problems the user has to fix are reported on both ends and recover', () {
    run((t) {
      const cases = {
        RadioState.unauthorized: LinkStatus.unauthorized,
        RadioState.off: LinkStatus.bluetoothOff,
        RadioState.unsupported: LinkStatus.unsupported,
      };
      connect(t);
      for (final MapEntry(key: state, value: status) in cases.entries) {
        radio.setState(state);
        air.host.current = state;
        t.elapse(second * 3);
        expect((phone.status.value, host.status.value), (status, status));
        // No event on the way back: nothing reports a granted permission.
        radio.current = RadioState.on;
        air.host.current = RadioState.on;
        t.elapse(second * 5);
        expect((phone.status.value, host.status.value), (LinkStatus.connected, LinkStatus.connected));
      }
    });
  });

  test('garbage from the other side reaches nobody and drops nothing', () {
    run((t) {
      connect(t);
      final got = <DeckMessage>[];
      host.messages.listen(got.add, onError: (Object e) => fail('$e'));
      for (final f in [
        <int>[],
        [6, 0, 0, 0, 1, 99],
        [6, 0, 0, 0, 3, 6, 0xff, 0xfe],
        [0xff],
      ]) {
        air.host.incoming.add((phone: 'a', frame: Uint8List.fromList(f)));
        air.host.incoming.add((phone: 'stranger', frame: Uint8List.fromList(f)));
      }
      unawaited(phone.send(const PressMessage(seq: 1, keyId: 2)));
      t.elapse(second);
      expect(got.single, isA<PressMessage>());
      expect(host.status.value, LinkStatus.connected);
    });
  });
}
