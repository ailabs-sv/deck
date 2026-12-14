import 'dart:convert';
import 'dart:io';

import 'package:deck_host/cli_agent_usage.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// What Claude Code 2.1.346 really answered, without the tips below it.
const claudeFull = '''
You are currently using your subscription to power your Claude Code usage

Current session: 35% used · 3h 22m of 5h · resets Dec 14 at 3:30am (America/El_Salvador)
Current week (all models): 7% used · day 2 of 7 · resets Dec 19 at 4pm (America/El_Salvador)
Current week (Fable): 0% used · resets Dec 19 at 4pm (America/El_Salvador)

What's contributing to your usage?
  73%  Start fresh when you switch tasks · run /clear
''';
const claudeFresh = '''
Current session: 0% used
Current week (all models): 5% used · day 4 of 7 · resets Dec 17 at 2am (America/El_Salvador)
''';
const claudeNone = 'You are currently using your subscription to power your Claude Code usage';

Map<String, Object?> codexResult(int resetsAt) => {
      'rateLimits': <String, Object?>{},
      'rateLimitsByLimitId': {
        'codex': {
          'limitName': null,
          'primary': {'usedPercent': 3, 'windowDurationMins': 10080, 'resetsAt': resetsAt},
          'secondary': null,
          'credits': {'balance': '59137.28'},
        },
      },
      'accountId': 'secret-account',
    };

void main() {
  final now = DateTime(2026, 12, 14, 1, 51);
  List<(String, String, String?)> short(List<DeckReadingRow> rows) => [for (final r in rows) (r.label, r.text, r.detail)];

  test('reads what is left and when it resets from Claude Code', () {
    expect(short(claudeRows(claudeFull, now)), [
      ('Session', '65%', '1h 39m'),
      ('Week', '93%', '5d 14h'),
      ('Fable', '100%', '5d 14h'),
    ]);
    expect(short(claudeRows(claudeFresh, now)), [('Session', '100%', null), ('Week', '95%', '3d 0h')]);
    expect(claudeRows(claudeNone, now), isEmpty);
    expect(claudeRows('', now), isEmpty);
  });

  test('a reset without a date, over new year, and one that is already over', () {
    expect(short(claudeRows('Current session: 10% used · resets 1am (X)', now)), [('Session', '90%', '23h 9m')]);
    expect(short(claudeRows('Current week: 10% used · resets Jan 2 at 12am (X)', DateTime(2026, 12, 30))), [
      ('Week', '90%', '3d 0h'),
    ]);
    expect(short(claudeRows('Current session: 80% used · resets Dec 14 at 1:30am (X)', now)), [('Session', '100%', null)]);
  });

  test('reads Codex, with one or two windows', () {
    final at = now.add(const Duration(days: 2, hours: 3)).millisecondsSinceEpoch ~/ 1000;
    expect(short(codexRows(codexResult(at), now)), [('Week', '97%', '2d 3h')]);
    expect(
      short(codexRows({
        'rateLimits': {
          'limitName': null,
          'primary': {'usedPercent': 40.4, 'windowDurationMins': 300, 'resetsAt': null},
          'secondary': {'usedPercent': 101, 'windowDurationMins': 43200, 'resetsAt': at},
        },
      }, now)),
      [('Session', '60%', null), ('Month', '0%', '2d 3h')],
    );
    expect(codexRows({'rateLimits': null}, now), isEmpty);
  });

  group('with a home folder', () {
    late Directory home;
    late CliAgentUsage usage;
    final calls = <({String tool, List<String> arguments, Map<String, String> environment})>[];
    var answer = '';

    setUp(() async {
      calls.clear();
      home = await Directory.systemTemp.createTemp('agents');
      for (final f in ['.claude', '.claude-work_two', '.codex']) {
        await Directory('${home.path}/$f/projects').create(recursive: true);
      }
      await Directory('${home.path}/.claude-empty').create();
      await File('${home.path}/.claude.json').create();
      await File('${home.path}/bin/claude').create(recursive: true);
      await File('${home.path}/bin/codex').create();
      usage = CliAgentUsage(
        home: home.path,
        toolFolders: ['${home.path}/bin'],
        now: () => now,
        run: (tool, arguments, {required environment, input = const [], until}) async {
          calls.add((tool: tool, arguments: arguments, environment: environment));
          return answer;
        },
      );
    });
    tearDown(() => home.delete(recursive: true));

    test('finds each account, and nothing without the tool', () async {
      expect(await usage.find(), [
        (id: 'claude:.claude', name: 'Claude'),
        (id: 'claude:.claude-work_two', name: 'Claude Work Two'),
        (id: 'codex', name: 'Codex'),
      ]);
      await File('${home.path}/bin/claude').delete();
      expect([for (final a in await usage.find()) a.id], ['codex']);
    });

    test('asks the right account and shows the tightest limit', () async {
      answer = jsonEncode({'is_error': false, 'result': claudeFull});
      final reading = (await usage.read('claude:.claude'))!;
      expect((reading.text, reading.detail, reading.level, reading.rows.length), ('65%', 'resets in 1h 39m', .65, 3));
      expect(calls.last.environment.containsKey('CLAUDE_CONFIG_DIR'), isFalse);
      await usage.read('claude:.claude-work_two');
      expect(calls.last.environment['CLAUDE_CONFIG_DIR'], '${home.path}/.claude-work_two');
      expect(calls.last.environment.keys.where((k) => k.startsWith('ANTHROPIC')), isEmpty);
      answer = jsonEncode({'is_error': false, 'result': claudeNone});
      expect(await usage.read('claude:.claude'), isNull);
    });

    test('nothing about the account goes to the phone', () async {
      answer = jsonEncode({'id': 2, 'result': codexResult(now.millisecondsSinceEpoch ~/ 1000 + 60)});
      final sent = jsonEncode((await usage.read('codex'))!.toJson());
      expect(sent, isNot(anyOf(contains('secret'), contains('59137'))));
    });

    test('trouble throws, and a made up agent is never run', () async {
      answer = jsonEncode({'is_error': true, 'result': 'Not logged in'});
      await expectLater(usage.read('claude:.claude'), throwsStateError);
      answer = 'not json';
      await expectLater(usage.read('claude:.claude'), throwsFormatException);
      answer = jsonEncode({'id': 2, 'error': <String, Object?>{}});
      await expectLater(usage.read('codex'), throwsStateError);
      calls.clear();
      for (final id in ['claude:../x', 'claude:.claude/../y', 'nope', '']) {
        await expectLater(usage.read(id), throwsArgumentError);
      }
      expect(calls, isEmpty);
    });
  });

  test('runTool stops a tool that would go on forever', () async {
    final out = await runTool('/bin/sh', ['-c', 'read x; echo "got \$x"; sleep 60'],
        environment: const {}, input: ['hi'], until: (l) => l.startsWith('got'));
    expect(out, 'got hi');
  });

  // --dart-define=REAL=true asks the agents on this Mac.
  test('the real ones', skip: !const bool.fromEnvironment('REAL'), () async {
    final usage = CliAgentUsage();
    for (final a in await usage.find()) {
      final r = await usage.read(a.id);
      // ignore: avoid_print
      print('${a.name}: ${r?.text} ${r?.detail} ${[for (final x in r?.rows ?? const <DeckReadingRow>[]) '${x.label} ${x.text} ${x.detail}']}');
    }
  });
}
