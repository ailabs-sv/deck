import 'package:deck_host/deck_editor.dart';
import 'package:deck_host/live.dart';
import 'package:deck_host/readings.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

import 'support.dart';

const _dia = 'company.thebrowser.dia', _music = 'com.apple.Music';
AudioApp app(String id, {bool playing = false, bool recording = false, List<String> titles = const []}) =>
    AudioApp(bundleId: id, name: id.split('.').last, playing: playing, recording: recording, windowTitles: titles);

void main() {
  late FakeMacActions mac;
  late DeckEditor editor;

  Future<void> start(WidgetTester tester) async {
    mac = FakeMacActions()..openApps = const OpenApps(running: {_dia, _music, 'us.zoom.xos'});
    editor = await DeckEditor.open(
      mac,
      MemoryStore(deckOf(const [copy])),
      readings: Readings(mac, now: tester.binding.clock.now),
    );
    editor.live.watching = true;
    await tester.pump();
  }

  Future<void> hear(WidgetTester tester, List<AudioApp> apps, {int rounds = 2}) async {
    mac.audio = apps;
    for (var i = 0; i < rounds; i++) {
      await tester.pump(LiveControls.pause);
      await tester.pump();
    }
  }

  List<String> pages() => [for (final p in editor.layout.value.pages) p.name];
  int id(String label) => editor.layout.value.pages.last.keys.firstWhere((k) => k.label == label).id;

  testWidgets('a meeting gets a page at the end, and its keys go to the meeting', (tester) async {
    await start(tester);
    final call = [app(_dia, recording: true, titles: ['Inbox', 'Meet - abc-defg-hij'])];
    await hear(tester, call, rounds: 1);
    expect(pages(), ['Main'], reason: 'a short use of the microphone is no meeting');
    await hear(tester, call);
    expect(pages(), ['Main', 'Meeting']);
    expect(editor.config.pages, hasLength(1), reason: 'never part of the saved deck');

    mac.calls.clear();
    expect(await editor.press(id('Mute')), PressStatus.ok);
    expect(await editor.press(id('Leave')), PressStatus.ok);
    expect(mac.calls, ['sendKeysTo $_dia ⌘D', 'sendKeysTo $_dia ⌘W']);
    expect(await editor.moveFromPhone(id('Mute'), -10, 0), PressStatus.failed);

    // Another tab in front hides the title. It is still the same meeting.
    await hear(tester, [app(_dia, recording: true, titles: ['Inbox'])]);
    expect(editor.live.meeting!.kind, MeetingKind.meet);
    await hear(tester, [app(_dia, playing: true)], rounds: 1);
    expect(pages(), ['Main', 'Meeting'], reason: 'a hiccup');
    await hear(tester, const []);
    expect(pages(), ['Main']);
    editor.dispose();
  });

  testWidgets('other uses of the microphone are no meeting', (tester) async {
    await start(tester);
    await hear(tester, [app('com.granola.app', recording: true, playing: true)], rounds: 3);
    expect(pages(), ['Main']);
    await hear(tester, [app('us.zoom.xos', recording: true)]);
    final panel = editor.layout.value.pages.last.blocks.last;
    expect([for (final k in panel.keys) k?.label], ['Mute', 'Camera', 'Hand', null]);
    await hear(tester, [app('us.zoom.xos', playing: true)], rounds: 4);
    expect(pages(), ['Main', 'Meeting'], reason: 'muted, but still there');
    editor.dispose();
  });

  testWidgets('media stays for a while after a pause, and can be switched off', (tester) async {
    await start(tester);
    await hear(tester, [app(_music, playing: true)]);
    expect(pages(), ['Main', 'Media']);
    await hear(tester, const [], rounds: 5);
    expect(pages(), ['Main', 'Media']);
    mac.calls.clear();
    await editor.press(id('Play/Pause'));
    expect(mac.calls, ['runCommand playPause']);

    await hear(tester, [app(_music, playing: true), app(_dia, recording: true)]);
    expect(pages(), ['Main', 'Meeting']);
    expect(editor.layout.value.pages.last.keys.map((k) => k.label), containsAll(['dia', 'Music', 'Microphone']));

    await hear(tester, const [], rounds: LiveControls.keepMedia.inSeconds ~/ 2 + 1);
    expect(pages(), ['Main']);
    await hear(tester, [app(_music, playing: true)]);
    editor.live.enabled = false;
    await tester.pump();
    expect(pages(), ['Main']);
    editor.dispose();
  });

  test('every key that can be sent is one the Mac has', () {
    for (final kind in MeetingKind.values) {
      for (final control in MeetingControl.values) {
        expect(() => meetingKeys(kind, control), returnsNormally);
      }
    }
  });
}
