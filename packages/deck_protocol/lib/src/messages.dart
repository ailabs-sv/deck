import 'dart:convert';
import 'dart:typed_data';

import 'layout.dart';
import 'reading.dart';

const protocolVersion = 1;

enum PressStatus { ok, unknownKey, appNotFound, needsPermission, failed, timeout, offline, cannotMove }

/// A complete message. The link layer splits it into Bluetooth-sized frames.
///
/// Wire format: one type byte, then UTF-8 JSON, except [IconMessage] which is
/// 16 ASCII hash bytes followed by the raw PNG.
sealed class DeckMessage {
  const DeckMessage();

  /// Bulk messages must never delay the others (see the link layer).
  bool get isBulk => false;

  int get _type;
  Object? _json();

  Uint8List encode() => Uint8List.fromList([_type, ...utf8.encode(jsonEncode(_json()))]);

  /// Throws [FormatException] for anything malformed. Input is untrusted.
  static DeckMessage decode(Uint8List bytes) {
    if (bytes.isEmpty) throw const FormatException('empty message');
    final body = Uint8List.sublistView(bytes, 1);
    try {
      if (bytes[0] == 5) {
        if (body.length < 17) throw const FormatException('short icon');
        return IconMessage(ascii.decode(body.sublist(0, 16)), body.sublist(16));
      }
      final j = (jsonDecode(utf8.decode(body)) as Map).cast<String, Object?>();
      return switch (bytes[0]) {
        1 => HelloMessage(version: j['v']! as int, layoutHash: j['h'] as String?),
        2 => WelcomeMessage(version: j['v']! as int, hostName: j['n']! as String),
        3 => LayoutMessage(DeckLayout.fromJson(j)),
        4 => IconRequestMessage((j['h']! as List).cast<String>().toList()),
        6 => PressMessage(seq: j['s']! as int, keyId: j['k']! as int, display: j['d'] as int?),
        7 => AckMessage(seq: j['s']! as int, status: PressStatus.values.byName(j['r']! as String)),
        8 => ActivityMessage(DeckActivity.fromJson(j)),
        9 => ReadingsMessage({
            for (final MapEntry(:key, :value) in j.entries) int.parse(key): DeckReading.fromJson((value as Map).cast()),
          }),
        10 => DisplaysMessage([
            for (final d in (j['d']! as List).take(DeckDisplay.maxDisplays)) DeckDisplay.fromJson((d as Map).cast()),
          ]),
        11 => MoveMessage(seq: j['s']! as int, keyId: j['k']! as int, block: j['b']! as int, index: j['i']! as int),
        12 => AccentMessage(DeckAccent.values.byName(j['c']! as String)),
        _ => throw FormatException('unknown message type ${bytes[0]}'),
      };
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('malformed message: $e');
    }
  }
}

/// Phone to Mac, first message after connecting. [layoutHash] is what it has cached.
class HelloMessage extends DeckMessage {
  const HelloMessage({this.version = protocolVersion, this.layoutHash});
  final int version;
  final String? layoutHash;
  @override
  int get _type => 1;
  @override
  Object? _json() => {'v': version, 'h': layoutHash};
}

/// Mac to phone, the reply to [HelloMessage].
class WelcomeMessage extends DeckMessage {
  const WelcomeMessage({this.version = protocolVersion, required this.hostName});
  final int version;
  final String hostName;
  @override
  int get _type => 2;
  @override
  Object? _json() => {'v': version, 'n': hostName};
}

/// Mac to phone, when the phone's cached layout is out of date or was edited.
class LayoutMessage extends DeckMessage {
  const LayoutMessage(this.layout);
  final DeckLayout layout;
  @override
  int get _type => 3;
  @override
  Object? _json() => layout.toJson();
}

/// Phone to Mac: send me these icons.
class IconRequestMessage extends DeckMessage {
  const IconRequestMessage(this.hashes);
  final List<String> hashes;
  @override
  int get _type => 4;
  @override
  Object? _json() => {'h': hashes};
}

/// Mac to phone: one PNG.
class IconMessage extends DeckMessage {
  const IconMessage(this.hash, this.png);
  final String hash;
  final Uint8List png;
  @override
  bool get isBulk => true;
  @override
  int get _type => 5;
  @override
  Object? _json() => null;
  @override
  Uint8List encode() => Uint8List.fromList([_type, ...ascii.encode(hash), ...png]);
}

/// Phone to Mac: a button was pressed. With [display], an app should also come
/// to that monitor: one of those in [DisplaysMessage], or [DeckDisplay.other].
class PressMessage extends DeckMessage {
  const PressMessage({required this.seq, required this.keyId, this.display});
  final int seq;
  final int keyId;
  final int? display;
  @override
  int get _type => 6;
  @override
  Object? _json() => {'s': seq, 'k': keyId, if (display != null) 'd': display};
}

/// Mac to phone: what happened to the [PressMessage] or [MoveMessage] [seq].
class AckMessage extends DeckMessage {
  const AckMessage({required this.seq, required this.status});
  final int seq;
  final PressStatus status;
  @override
  int get _type => 7;
  @override
  Object? _json() => {'s': seq, 'r': status.name};
}

/// Mac to phone: which apps are open and which one is in front. Sent after
/// [WelcomeMessage] and any [LayoutMessage], then on every change.
class ActivityMessage extends DeckMessage {
  const ActivityMessage(this.activity);
  final DeckActivity activity;
  @override
  int get _type => 8;
  @override
  Object? _json() => activity.toJson();
}

/// Mac to phone: what widgets show, by key id. Only those that changed, all of
/// them after [WelcomeMessage] and any [LayoutMessage].
class ReadingsMessage extends DeckMessage {
  const ReadingsMessage(this.readings);
  final Map<int, DeckReading> readings;
  @override
  int get _type => 9;
  @override
  Object? _json() => {for (final e in readings.entries) '${e.key}': e.value.toJson()};
}

/// Mac to phone: the monitors. After [WelcomeMessage], then on every change.
class DisplaysMessage extends DeckMessage {
  const DisplaysMessage(this.displays);
  final List<DeckDisplay> displays;
  @override
  int get _type => 10;
  @override
  Object? _json() => {'d': [for (final d in displays) d.toJson()]};
}

/// Phone to Mac: a button was dragged to another spot. It swaps with what is
/// there. Answered by [AckMessage], after the new [LayoutMessage].
class MoveMessage extends DeckMessage {
  const MoveMessage({required this.seq, required this.keyId, required this.block, required this.index});
  final int seq, keyId, block, index;
  @override
  int get _type => 11;
  @override
  Object? _json() => {'s': seq, 'k': keyId, 'b': block, 'i': index};
}

/// Phone to Mac: another accent was chosen. Answered by a [LayoutMessage].
class AccentMessage extends DeckMessage {
  const AccentMessage(this.accent);
  final DeckAccent accent;
  @override
  int get _type => 12;
  @override
  Object? _json() => {'c': accent.name};
}
