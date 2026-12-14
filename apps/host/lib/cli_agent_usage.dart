import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:deck_protocol/deck_protocol.dart';

import 'agent_usage.dart';
import 'readings.dart' show shortDuration;

typedef RunTool = Future<String> Function(
  String tool,
  List<String> arguments, {
  required Map<String, String> environment,
  List<String> input,
  bool Function(String line)? until,
});

/// Claude Code and Codex, through their command line tools. Those know their
/// own sign-in, so no password or token ever passes through Deck.
class CliAgentUsage implements AgentUsage {
  CliAgentUsage({String? home, this._toolFolders, this.run = runTool, this.now = DateTime.now})
      : _home = home ?? Platform.environment['HOME']!;

  final String _home;
  final List<String>? _toolFolders;
  final RunTool run;
  final DateTime Function() now;

  /// An app started from the Finder has no PATH worth the name.
  List<String> get _folders =>
      _toolFolders ?? ['$_home/.local/bin', '/opt/homebrew/bin', '/usr/local/bin', '$_home/.npm-global/bin', '$_home/.bun/bin'];

  String? _tool(String name) =>
      _folders.map((f) => '$f/$name').where((p) => FileSystemEntity.typeSync(p) == FileSystemEntityType.file).firstOrNull;

  /// Someone with two accounts has a folder for each: `.claude`, `.claude-work`.
  @override
  Future<List<Agent>> find() async {
    final agents = <Agent>[];
    if (_tool('claude') != null) {
      await for (final f in Directory(_home).list(followLinks: false)) {
        final folder = f.path.split('/').last;
        final profile = RegExp(r'^\.claude(?:-([A-Za-z0-9_-]+))?$').firstMatch(folder);
        if (profile == null || !await Directory('${f.path}/projects').exists()) continue;
        final name = profile[1];
        agents.add((id: 'claude:$folder', name: name == null ? 'Claude' : 'Claude ${_title(name)}'));
      }
    }
    agents.sort((a, b) => a.id.compareTo(b.id));
    if (_tool('codex') != null && await Directory('$_home/.codex').exists()) agents.add((id: 'codex', name: 'Codex'));
    return agents;
  }

  static String _title(String s) =>
      [for (final w in s.split(RegExp('[-_]')).where((w) => w.isNotEmpty)) w[0].toUpperCase() + w.substring(1)].join(' ');

  @override
  Future<DeckReading?> read(String agentId) async {
    final rows = switch (agentId.split(':')) {
      ['claude', final folder] when RegExp(r'^\.claude[A-Za-z0-9_-]*$').hasMatch(folder) => await _claude(folder),
      ['codex'] => await _codex(),
      _ => throw ArgumentError('unknown agent $agentId'),
    };
    if (rows.isEmpty) return null;
    final tightest = rows.reduce((a, b) => b.level < a.level ? b : a);
    return DeckReading(
      text: tightest.text,
      detail: tightest.detail == null ? tightest.label : 'resets in ${tightest.detail}',
      level: tightest.level,
      rows: rows.take(DeckReading.maxRows).toList(),
    );
  }

  Map<String, String> get _environment => {
        // Nothing that would point the tool at another account.
        for (final e in Platform.environment.entries)
          if (!e.key.startsWith(RegExp('CLAUDE|ANTHROPIC|CODEX|OPENAI'))) e.key: e.value,
        'HOME': _home,
        'PATH': [..._folders, '/usr/bin', '/bin', '/usr/sbin', '/sbin'].join(':'),
      };

  Future<List<DeckReadingRow>> _claude(String folder) async {
    final out = await run(
      _tool('claude') ?? (throw StateError('Claude Code is gone')),
      // `/usage` is answered by the tool itself: no model is asked, it costs nothing.
      const ['-p', '/usage', '--output-format', 'json', '--no-session-persistence', '--tools', '', '--setting-sources', ''],
      environment: {
        ..._environment,
        // Only for the others: set to the default one, it would not find its sign-in.
        if (folder != '.claude') 'CLAUDE_CONFIG_DIR': '$_home/$folder',
      },
    );
    final answer = jsonDecode(out) as Map;
    if (answer['is_error'] == true) throw StateError('Claude Code could not say');
    return claudeRows(answer['result'] as String, now());
  }

  Future<List<DeckReadingRow>> _codex() async {
    bool isAnswer(String line) {
      try {
        return (jsonDecode(line) as Map)['id'] == 2;
      } catch (_) {
        return false;
      }
    }

    final out = await run(
      _tool('codex') ?? (throw StateError('Codex is gone')),
      const ['app-server'],
      environment: _environment,
      input: [
        jsonEncode({
          'id': 1,
          'method': 'initialize',
          'params': {
            'clientInfo': {'name': 'deck', 'version': '1.0'},
          },
        }),
        jsonEncode({'method': 'initialized'}),
        jsonEncode({'id': 2, 'method': 'account/rateLimits/read'}),
      ],
      until: isAnswer,
    );
    final answer = jsonDecode(const LineSplitter().convert(out).firstWhere(isAnswer)) as Map;
    if (answer['result'] is! Map) throw StateError('Codex could not say');
    return codexRows((answer['result'] as Map).cast(), now());
  }
}

final _claudeLine = RegExp(r'^Current (session|week)(?: \((.+?)\))?: (\d+(?:\.\d+)?)% used(.*)$', multiLine: true);
final _reset = RegExp(r'resets (?:([A-Z][a-z]{2}) (\d{1,2}) at )?(\d{1,2})(?::(\d{2}))?(am|pm)');
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Reads the lines of `/usage` that look like "Current week (Fable): 12% used ·
/// resets Dec 19 at 4pm (Europe/Madrid)". Anything else there is ignored.
List<DeckReadingRow> claudeRows(String text, DateTime now) => [
      for (final m in _claudeLine.allMatches(text))
        _row(
          m[1] == 'session'
              ? 'Session'
              : m[2] == null || m[2] == 'all models'
                  ? 'Week'
                  : m[2]!,
          double.parse(m[3]!),
          _claudeReset(m[4]!, now),
          now,
        ),
    ];

/// Claude Code gives the time in this Mac's own time zone, without a year.
DateTime? _claudeReset(String rest, DateTime now) {
  final m = _reset.firstMatch(rest);
  if (m == null) return null;
  final hour = int.parse(m[3]!) % 12 + (m[5] == 'pm' ? 12 : 0), minute = int.parse(m[4] ?? '0');
  if (m[1] == null) {
    final today = DateTime(now.year, now.month, now.day, hour, minute);
    return today.isAfter(now) ? today : DateTime(now.year, now.month, now.day + 1, hour, minute);
  }
  final month = _months.indexOf(m[1]!) + 1;
  if (month == 0) return null;
  final at = DateTime(now.year, month, int.parse(m[2]!), hour, minute);
  return now.difference(at).inDays > 180 ? DateTime(now.year + 1, month, int.parse(m[2]!), hour, minute) : at;
}

List<DeckReadingRow> codexRows(Map<String, Object?> result, DateTime now) {
  final limits = (result['rateLimitsByLimitId'] as Map?)?.values ?? [result['rateLimits']];
  return [
    for (final limit in limits.whereType<Map>())
      for (final window in [limit['primary'], limit['secondary']].whereType<Map>())
        _row(
          [?limit['limitName'] as String?, _windowName(window['windowDurationMins'] as int?)].join(' '),
          (window['usedPercent'] as num).toDouble(),
          switch (window['resetsAt']) {
            final int at => DateTime.fromMillisecondsSinceEpoch(at * 1000),
            _ => null,
          },
          now,
        ),
  ];
}

String _windowName(int? minutes) => switch (minutes) {
      null => 'Limit',
      < 1440 => 'Session',
      1440 => 'Day',
      10080 => 'Week',
      >= 40320 => 'Month',
      _ => '${(minutes / 1440).round()} days',
    };

DeckReadingRow _row(String label, double used, DateTime? reset, DateTime now) {
  // Full again once the reset is over, whatever the tool remembers.
  final left = reset != null && !reset.isAfter(now) ? 100.0 : (100 - used).clamp(0.0, 100.0);
  return DeckReadingRow(
    label: label,
    level: left / 100,
    text: '${left.round()}%',
    detail: reset == null || !reset.isAfter(now) ? null : shortDuration(reset.difference(now)),
  );
}

/// Runs a tool and returns what it prints. With [until], only up to the line
/// for which that is true, and then stops the tool.
Future<String> runTool(
  String tool,
  List<String> arguments, {
  required Map<String, String> environment,
  List<String> input = const [],
  bool Function(String line)? until,
}) async {
  final process = await Process.start(
    tool,
    arguments,
    environment: environment,
    includeParentEnvironment: false,
    workingDirectory: Directory.systemTemp.path, // Not somebody's project.
  );
  final lines = <String>[], done = Completer<void>();
  final out = process.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(
    (line) {
      lines.add(line);
      if (until != null && until(line) && !done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
  );
  unawaited(process.stderr.drain<void>());
  try {
    // The tool may already be gone, which shows as missing output.
    unawaited(process.stdin.done.catchError((Object _) {}));
    process.stdin.writeAll(input.map((l) => '$l\n'));
    if (until == null) await process.stdin.close();
    await done.future.timeout(const Duration(seconds: 30));
  } finally {
    await out.cancel();
    process.kill();
  }
  return lines.join('\n');
}
