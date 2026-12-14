import 'package:deck_protocol/deck_protocol.dart';

import 'deck_editor.dart';

/// Serves the deck to the phone at the other end of [link].
Future<HostSession> serve(DeckEditor editor, DeckLink link, {required String hostName}) async {
  void linkChanged() {
    final connected = link.status.value == LinkStatus.connected;
    editor.readings.phoneConnected = connected;
    editor.live.watching = connected;
  }
  link.status.addListener(linkChanged);
  linkChanged();

  final session = HostSession(
    link: link,
    hostName: hostName,
    layout: editor.layout,
    activity: editor.activity,
    readings: editor.readings.values,
    displays: editor.displays,
    icon: (hash) async => editor.icons.byHash(hash),
    onPress: editor.press,
    onMove: editor.moveFromPhone,
    onAccent: editor.setAccent,
  );
  await session.start();
  return session;
}
