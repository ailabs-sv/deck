import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// What is not part of the deck. The look follows the system until the switch
/// is used.
class Settings {
  Settings(Directory directory) : _file = File('${directory.path}/settings.json') {
    try {
      final saved = jsonDecode(_file.readAsStringSync()) as Map;
      theme.value = ThemeMode.values.byName(saved['theme'] as String);
      live.value = saved['live'] as bool? ?? true;
    } catch (_) {
      // Not there yet, or damaged: only a preference, so start again.
    }
  }

  final File _file;
  final theme = ValueNotifier(ThemeMode.system);

  /// Whether the phone gets a page for meetings and media when there are any.
  final live = ValueNotifier(true);

  void setTheme(ThemeMode mode) {
    theme.value = mode;
    _save();
  }

  void setLive(bool on) {
    live.value = on;
    _save();
  }

  void _save() {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode({'theme': theme.value.name, 'live': live.value}));
    } catch (e) {
      debugPrint('settings not saved: $e');
    }
  }
}
