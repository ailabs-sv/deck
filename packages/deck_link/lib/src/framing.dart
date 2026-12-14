import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

/// Frame: one header byte, then for the first frame of a message its length as
/// a big-endian uint32, then payload. Each lane carries one message at a time,
/// so a receiver never holds more than two half-finished messages.
const _bulk = 1, _first = 2, _last = 4;

const maxMessageBytes = 1 << 20;

/// Every link carries at least this much: the smallest MTU allowed, less 3.
const minFrameBytes = 20;

/// Link-level frames, one byte long. They never surface as messages.
enum Control {
  /// Phone to Mac, every couple of seconds.
  ping(0x80),

  /// Mac to phone: you are the phone I serve.
  pong(0x81),

  /// Mac to phone: I do not serve you. Disconnect and try again later.
  busy(0x82);

  const Control(this.byte);
  final int byte;

  static Control? of(Uint8List frame) => frame.length == 1 ? values.where((c) => c.byte == frame[0]).firstOrNull : null;

  Uint8List get frame => Uint8List.fromList([byte]);
}

/// Link-level frame of two bytes: the receiver got this many more bulk frames.
const _receipt = 0x83;

Uint8List receiptFrame(int count) => Uint8List.fromList([_receipt, count]);

int? receiptIn(Uint8List frame) => frame.length == 2 && frame[0] == _receipt ? frame[1] : null;

bool isBulkFrame(Uint8List frame) => frame.isNotEmpty && frame[0] & ~(_first | _last) == _bulk;

class _Outgoing {
  _Outgoing(this.bytes);
  final Uint8List bytes;
  final done = Completer<void>();
  int offset = 0;
}

/// Messages waiting to be sent. Frames are cut one at a time, so a non-bulk
/// message overtakes a bulk one that is already under way.
class Outbox {
  final _lanes = [Queue<_Outgoing>(), Queue<_Outgoing>()];

  /// Completes when the last frame was sent.
  Future<void> add(Uint8List message, {required bool bulk}) {
    if (message.isEmpty || message.length > maxMessageBytes) {
      throw ArgumentError('message of ${message.length} bytes');
    }
    final out = _Outgoing(message);
    _lanes[bulk ? 1 : 0].add(out);
    return out.done.future;
  }

  /// The next frame of at most [size] bytes, or null when there is nothing to
  /// send. Call `sent` once the platform accepted it, before asking for more.
  ({Uint8List bytes, void Function() sent})? next(int size, {bool allowBulk = true}) {
    final lane = _lanes[0].isNotEmpty ? 0 : 1;
    if (lane == 1 && !allowBulk) return null;
    final out = _lanes[lane].firstOrNull;
    if (out == null) return null;
    final first = out.offset == 0;
    final head = first ? 5 : 1;
    final end = min(out.offset + size - head, out.bytes.length);
    final last = end == out.bytes.length;
    final frame = Uint8List(head + end - out.offset);
    frame[0] = (lane == 1 ? _bulk : 0) | (first ? _first : 0) | (last ? _last : 0);
    if (first) ByteData.sublistView(frame).setUint32(1, out.bytes.length);
    frame.setRange(head, frame.length, out.bytes, out.offset);
    out.offset = end;
    return (
      bytes: frame,
      sent: () {
        if (!last) return;
        _lanes[lane].removeFirst();
        out.done.complete();
      },
    );
  }

  /// Drops everything that was not sent completely.
  void fail(Object error) {
    for (final lane in _lanes) {
      for (final out in lane) {
        out.done.completeError(error);
      }
      lane.clear();
    }
  }
}

/// Puts frames from the other side back together. Anything malformed is dropped.
class Reassembler {
  final _partial = <int, ({int length, BytesBuilder bytes})>{};

  /// Returns a message when [frame] completes one.
  Uint8List? add(Uint8List frame) {
    if (frame.isEmpty || frame[0] & ~(_bulk | _first | _last) != 0) return null;
    final lane = frame[0] & _bulk;
    var head = 1;
    if (frame[0] & _first != 0) {
      _partial.remove(lane);
      if (frame.length < 6) return null;
      final length = ByteData.sublistView(frame).getUint32(1);
      if (length > maxMessageBytes) return null;
      _partial[lane] = (length: length, bytes: BytesBuilder());
      head = 5;
    }
    final partial = _partial[lane];
    if (partial == null) return null;
    partial.bytes.add(Uint8List.sublistView(frame, head));
    final last = frame[0] & _last != 0;
    // A lost frame shows up as a length that does not add up.
    final tooLong = partial.bytes.length > partial.length;
    if (last || tooLong) _partial.remove(lane);
    return last && partial.bytes.length == partial.length ? partial.bytes.takeBytes() : null;
  }
}
