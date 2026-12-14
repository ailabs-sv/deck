import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Arguments are commands to run in order, each `name` or `name=value`.
void main(List<String> arguments) => runApp(MaterialApp(home: Bench(script: arguments)));

class Bench extends StatefulWidget {
  const Bench({super.key, required this.script});

  final List<String> script;

  @override
  State<Bench> createState() => _BenchState();
}

class _BenchState extends State<Bench> {
  final _mac = createMacActions();
  final _bundleId = TextEditingController(text: 'com.apple.calculator');
  final _url = TextEditingController(text: 'https://example.com');
  final _target = TextEditingController(text: 'sendKeys types here');
  final _targetFocus = FocusNode();
  final _log = <String>[];
  StreamSubscription<OpenApps>? _watching;
  StreamSubscription<List<MacDisplay>>? _watchingDisplays;
  Uint8List? _icon;
  var _combo = const KeyCombo(keyCode: 0x00, keyLabel: 'A', modifiers: {KeyModifier.command});

  late final _commands = <String, Future<Object?> Function(String? value)>{
    'listApps': (_) async {
      final apps = await _mac.listApps();
      return [for (final app in apps) '\n  ${app.name} | ${app.bundleId} | ${app.path}', '\n${apps.length} apps'].join();
    },
    'appIcon': (value) async {
      final icon = await _mac.appIcon(value ?? _bundleId.text);
      setState(() => _icon = icon);
      return icon == null ? null : '${icon.length} bytes, hash ${Object.hashAll(icon)}';
    },
    'watchOpenApps': (_) async {
      if (_watching case final watching?) {
        _watching = null;
        await watching.cancel();
        return 'stopped';
      }
      _watching = _mac.watchOpenApps().listen((apps) => _print(
          '${DateTime.now().microsecondsSinceEpoch} open: ${apps.running.length}, front: ${apps.active}'));
      return 'started';
    },
    'openApp': (value) => _mac.openApp(value ?? _bundleId.text),
    'openAppOnDisplay': (value) async {
      // The display is an id from watchDisplays, or the last one without.
      final [bundleId, ...rest] = (value ?? _bundleId.text).split('@');
      final display = rest.isEmpty ? (await _mac.watchDisplays().first).last.id : int.parse(rest.single);
      return _mac.openApp(bundleId, display: display);
    },
    'audioApps': (_) async => [
          for (final a in await _mac.audioApps())
            '${a.bundleId} | playing ${a.playing} | recording ${a.recording} | ${a.windowTitles}',
        ].join('\n  '),
    'watchDisplays': (_) async {
      if (_watchingDisplays case final watching?) {
        _watchingDisplays = null;
        await watching.cancel();
        return 'stopped';
      }
      _watchingDisplays = _mac.watchDisplays().listen((displays) => _print(
          ['displays: ${displays.length}', for (final d in displays) '${d.id} | ${d.name} | ${d.frame}'].join('\n  ')));
      return 'started';
    },
    'systemStats': (_) async {
      final s = await _mac.systemStats();
      return 'cpu ${s.cpu.toStringAsFixed(3)} of ${s.cores} cores, memory ${s.memoryUsed}/${s.memoryTotal}, '
          'disk free ${s.diskFree}/${s.diskTotal}, network in ${s.networkIn} out ${s.networkOut}, '
          'battery ${s.battery} charging ${s.charging} minutes ${s.minutesLeft}, '
          'volume ${s.volume} muted ${s.muted} mic muted ${s.micMuted}';
    },
    'keepAwake': (value) => _mac.keepAwake(bool.parse(value!)),
    'runCommand': (value) => _mac.runCommand(SystemCommand.values.byName(value!)),
    'setMicMuted': (value) => _mac.setMicMuted(bool.parse(value!)),
    'opensAtLogin': (_) => _mac.opensAtLogin(),
    'setOpensAtLogin': (value) => _mac.setOpensAtLogin(bool.parse(value!)),
    'openUrl': (value) => _mac.openUrl(value ?? _url.text),
    'sendKeys': (_) async {
      _targetFocus.requestFocus();
      await WidgetsBinding.instance.endOfFrame;
      // Without the permission nothing is typed, so the check can still run.
      final inFront = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (!inFront && await _mac.hasAccessibility()) return 'skipped: this window is not in front';
      final result = await _mac.sendKeys(_combo);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return '${_combo.display} $result, selection ${_target.selection}';
    },
    'hasAccessibility': (_) => _mac.hasAccessibility(),
    'requestAccessibility': (_) => _mac.requestAccessibility(),
    'recordCombo': (_) async {
      final combo = await _mac.recordCombo();
      if (combo != null) setState(() => _combo = combo);
      return combo?.toJson();
    },
    'cancelRecording': (_) => _mac.cancelRecording(),
    'preventAppNap': (_) => _mac.preventAppNap(),
  };

  /// Commands that need a value get one button for each.
  static final _choices = {
    for (final name in ['keepAwake', 'setMicMuted', 'setOpensAtLogin']) name: ['true', 'false'],
    'runCommand': [for (final command in SystemCommand.values) command.name],
  };

  @override
  void initState() {
    super.initState();
    unawaited(_runScript());
  }

  Future<void> _runScript() async {
    for (final entry in widget.script) {
      final [name, ...rest] = entry.split('=');
      final value = rest.isEmpty ? null : rest.join('=');
      if (name == 'wait') {
        await Future<void>.delayed(Duration(seconds: int.parse(value!)));
      } else if (_commands.containsKey(name)) {
        await _run(name, value);
      }
    }
  }

  Future<void> _run(String name, [String? value]) async {
    final watch = Stopwatch()..start();
    Object? result;
    try {
      result = await _commands[name]!(value);
    } catch (error) {
      result = 'threw $error';
    }
    _print('$name${value == null ? '' : '=$value'} (${watch.elapsedMilliseconds} ms): $result');
  }

  void _print(String line) {
    debugPrint(line);
    if (mounted) setState(() => _log.insert(0, line));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            TextField(
              controller: _bundleId,
              decoration: const InputDecoration(labelText: 'Bundle id'),
            ),
            TextField(
              controller: _url,
              decoration: const InputDecoration(labelText: 'URL'),
            ),
            TextField(
              controller: _target,
              focusNode: _targetFocus,
              decoration: InputDecoration(labelText: 'Target for ${_combo.display}'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in _commands.keys)
                  for (final value in _choices[name] ?? [null])
                    OutlinedButton(
                      onPressed: () => _run(name, value),
                      child: Text(value == null ? name : '$name=$value'),
                    ),
                if (_icon != null) Image.memory(_icon!, width: 64),
              ],
            ),
            Expanded(
              child: ListView(children: [for (final line in _log) SelectableText(line)]),
            ),
          ],
        ),
      ),
    );
  }
}
