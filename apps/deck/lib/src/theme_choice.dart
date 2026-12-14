import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Follows the system until the user picks light or dark, then remembers that.
class ThemeChoice extends ValueNotifier<ThemeMode> {
  ThemeChoice(this._file, super.value);

  static Future<ThemeChoice> load(Directory directory) async {
    final file = File('${directory.path}/theme.txt');
    var mode = ThemeMode.system;
    try {
      if (await file.exists()) mode = ThemeMode.values.asNameMap()[await file.readAsString()] ?? mode;
    } catch (e) {
      debugPrint('ignoring the saved theme: $e');
    }
    return ThemeChoice(file, mode);
  }

  final File _file;

  Future<void> choose(Brightness brightness) async {
    value = brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
    try {
      await _file.parent.create(recursive: true);
      await _file.writeAsString(value.name, flush: true);
    } catch (e) {
      debugPrint('theme not saved: $e');
    }
  }
}
