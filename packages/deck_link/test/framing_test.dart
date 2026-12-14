import 'dart:math';
import 'dart:typed_data';

import 'package:deck_link/src/framing.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List bytes(int n, [int seed = 1]) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

Uint8List frame(int header, [List<int> rest = const []]) => Uint8List.fromList([header, ...rest]);

/// Sends everything queued and returns what comes out, with the frame count.
(List<Uint8List>, int) transfer(Outbox out, int size, {void Function(int sent)? onFrame}) {
  final inbox = Reassembler();
  final got = <Uint8List>[];
  var n = 0;
  for (var f = out.next(size); f != null; f = out.next(size)) {
    expect(f.bytes.length, lessThanOrEqualTo(size));
    final m = inbox.add(f.bytes);
    if (m != null) got.add(m);
    f.sent();
    onFrame?.call(++n);
  }
  return (got, n);
}

void main() {
  test('messages survive any size and any frame size', () {
    for (final size in [20, 182, 512]) {
      for (final n in [1, size - 5, size - 4, size, 40000]) {
        final (got, _) = transfer(Outbox()..add(bytes(n), bulk: n.isEven), size);
        expect(got, [bytes(n)], reason: '$n bytes in frames of $size');
      }
    }
  });

  test('a non-bulk message overtakes a bulk one, order within a class stays', () {
    final icons = [bytes(5000, 2), bytes(5000, 3)];
    final acks = [bytes(30, 4), bytes(30, 5)];
    final out = Outbox();
    for (final i in icons) {
      out.add(i, bulk: true);
    }
    final (got, _) = transfer(
      out,
      100,
      onFrame: (n) {
        if (n == 10) {
          for (final a in acks) {
            out.add(a, bulk: false);
          }
        }
      },
    );
    expect(got, [...acks, ...icons]);
  });

  test('a lost frame loses its message and nothing else', () {
    final out = Outbox()
      ..add(bytes(300), bulk: false)
      ..add(bytes(300, 2), bulk: false);
    final inbox = Reassembler();
    final got = <Uint8List>[];
    var n = 0;
    for (var f = out.next(100); f != null; f = out.next(100)) {
      final m = n++ == 1 ? null : inbox.add(f.bytes);
      if (m != null) got.add(m);
      f.sent();
    }
    expect(got, [bytes(300, 2)]);
  });

  test('hostile frames yield nothing and break nothing', () {
    final inbox = Reassembler();
    final r = Random(7);
    for (var i = 0; i < 20000; i++) {
      inbox.add(bytes(r.nextInt(30), i));
    }
    for (final f in [
      Uint8List(0),
      frame(2), // start without a length
      frame(0, [1, 2]), // continuation of nothing
      frame(6, [0xff, 0xff, 0xff, 0xff, 1]), // 4 GB
      frame(6, [0, 0, 0, 1, 1, 2]), // longer than it said
      frame(6, [0, 0, 0, 9, 1]), // shorter than it said
      frame(0x7e, [0, 0, 0, 1, 1]), // unknown flags
    ]) {
      expect(inbox.add(f), isNull);
    }
    expect(inbox.add(frame(6, [0, 0, 0, 1, 42])), [42]);
  });

  test('a message that runs past its length is dropped before it ends', () {
    final inbox = Reassembler()..add(frame(2, [0, 0, 0, 4, 1]));
    expect(inbox.add(frame(0, [1, 2, 3, 4])), isNull);
    expect(inbox.add(frame(4, [5])), isNull);
  });

  test('refuses to queue what the other side would drop', () {
    expect(() => Outbox().add(Uint8List(maxMessageBytes + 1), bulk: true), throwsArgumentError);
  });
}
