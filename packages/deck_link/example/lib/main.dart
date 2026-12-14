import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:deck_link/deck_link.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Checks the link on real hardware: the Mac answers, the phone runs the suite
/// on every connection. Read it on screen, in logcat, or in the Mac's log file.
const macLog = '/tmp/deck_link_example_mac.log';
final lines = ValueNotifier<List<String>>([]);

void log(String m) {
  final line = 'DECKLINK ${DateTime.now().toIso8601String().substring(11, 23)} $m';
  debugPrint(line);
  if (Platform.isMacOS) File(macLog).writeAsStringSync('$line\n', mode: FileMode.append);
  lines.value = [line, ...lines.value.take(200)];
}

Uint8List noise(int size) {
  final r = Random(size);
  return Uint8List.fromList(List.generate(size, (_) => r.nextInt(256)));
}

IconMessage iconOf(int size) {
  final png = noise(size);
  return IconMessage(contentHash(png), png);
}

/// About as large as a layout gets, and not bulk either.
final layoutSized = IconRequestMessage([
  for (var i = 0; i < 120; i++) contentHash([i]),
]);

void main() {
  final link = Platform.isMacOS ? createHostLink() : createPhoneLink();
  runApp(const Harness());
  log('app started, ${link.status.value.name}');
  link.status.addListener(() => log('status ${link.status.value.name}'));
  Platform.isMacOS ? runHost(link) : runPhone(link);
  unawaited(link.start());
}

void runHost(DeckLink link) {
  Future<void> reply(DeckMessage m) => link.send(m).catchError((_) {});
  link.messages.listen((m) {
    switch (m) {
      case HelloMessage():
        reply(layoutSized);
      case PressMessage():
        reply(AckMessage(seq: m.seq, status: PressStatus.ok));
      case IconRequestMessage():
        // Each entry is a size in this harness.
        for (final size in m.hashes) {
          reply(iconOf(int.parse(size)));
        }
      case IconMessage():
        final ok = contentHash(m.png) == m.hash;
        log('icon from phone, ${m.png.length} bytes, intact=$ok');
        reply(AckMessage(seq: -m.png.length, status: ok ? PressStatus.ok : PressStatus.failed));
      default:
        log('unexpected $m');
    }
  });
}

void runPhone(DeckLink link) {
  Future<void> suite = Future.value();
  link.status.addListener(() {
    if (link.status.value != LinkStatus.connected) return;
    suite = suite.then((_) => runSuite(link)).catchError((Object e) => log('suite stopped: $e'));
  });
}

Future<void> runSuite(DeckLink link) async {
  var seq = 0;
  Future<T> ask<T extends DeckMessage>(DeckMessage m, bool Function(T) matches) async {
    final answer = link.messages.where((r) => r is T && matches(r)).cast<T>().first;
    unawaited(answer.then((_) {}, onError: (_) {}));
    await link.send(m);
    return answer.timeout(const Duration(seconds: 10));
  }

  Future<double> press() async {
    final s = seq++;
    final t = Stopwatch()..start();
    await ask<AckMessage>(PressMessage(seq: s, keyId: 1), (a) => a.seq == s);
    return t.elapsedMicroseconds / 1000;
  }

  final t = Stopwatch()..start();
  final layout = await ask<IconRequestMessage>(const HelloMessage(), (_) => true);
  log(
    'layout-sized message, ${layout.encode().length} bytes, in ${t.elapsedMilliseconds} ms, '
    'intact=${listEquals(layout.hashes, layoutSized.hashes)}',
  );
  log('idle press ${stats([for (var i = 0; i < 100; i++) await press()])}');

  // Ten icons, as after a first connect, with presses all the way through.
  const count = 10, size = 75000;
  final during = <double>[];
  var intact = 0;
  var received = 0;
  final done = Completer<void>();
  final icons = link.messages.where((m) => m is IconMessage).cast<IconMessage>().listen((m) {
    if (contentHash(m.png) == m.hash && m.png.length == size) intact++;
    if (++received == count && !done.isCompleted) done.complete();
  });
  t.reset();
  try {
    await link.send(IconRequestMessage(List.filled(count, '$size')));
    while (!done.isCompleted) {
      during.add(await press());
    }
  } finally {
    await icons.cancel();
  }
  log(
    '$intact/$count icons of $size bytes intact in ${t.elapsedMilliseconds} ms, '
    '${(count * size / t.elapsedMilliseconds).toStringAsFixed(1)} KB/s',
  );
  log('press during bulk ${stats(during)}');

  t.reset();
  final up = await ask<AckMessage>(iconOf(size), (a) => a.seq == -size);
  log('$size bytes to the Mac in ${t.elapsedMilliseconds} ms, intact=${up.status == PressStatus.ok}');
  log('SUITE DONE, idle check in 3 minutes');
  await Future<void>.delayed(const Duration(minutes: 3));
  log('after idling, in order: ${[for (var i = 0; i < 8; i++) (await press()).round()]} ms');
}

String stats(List<double> ms) {
  ms.sort();
  String at(double q) => ms[(ms.length * q).floor().clamp(0, ms.length - 1)].toStringAsFixed(0);
  return 'n=${ms.length} p50=${at(.5)} p95=${at(.95)} max=${at(1)} ms';
}

class Harness extends StatelessWidget {
  const Harness({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: lines,
          builder: (_, v, _) => ListView(children: [for (final l in v) Text(l, style: const TextStyle(fontSize: 11))]),
        ),
      ),
    ),
  );
}
