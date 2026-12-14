import 'dart:io';

import 'package:deck_host/agent_usage.dart';
import 'package:deck_host/config_store.dart';
import 'package:deck_host/deck_config.dart';
import 'package:deck_host/shortcuts.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mac_actions/mac_actions.dart';

/// Widget tests run in fake time, where real file access never finishes.
class MemoryStore extends ConfigStore {
  MemoryStore([this.saved]) : super(Directory('unused'));

  DeckConfig? saved;
  int saves = 0;

  @override
  Future<DeckConfig?> load() async {
    canSave = true;
    return saved;
  }

  @override
  Future<void> save(DeckConfig config) async {
    saved = config;
    saves++;
  }
}

const copy = SendShortcut(KeyCombo.copy);
const reload = SendShortcut(KeyCombo(keyCode: 0x0F, keyLabel: 'R', modifiers: {KeyModifier.command}));

extension TestDeck on DeckConfig {
  /// Puts a button in [spot], or in the first free one.
  DeckConfig withButton(ButtonAction action, [Spot? spot]) {
    final look = defaultLook(action);
    return addButton(spot ?? pages.first.firstFreeSpot!, label: look.label, glyph: look.glyph, action: action);
  }
}

/// Without it tests measure with a font twice as wide.
Future<void> loadFont([String family = DeckColors.fontFamily, String path = '../../packages/deck_ui/fonts/Figtree.ttf']) =>
    (FontLoader(family)..addFont(File(path).readAsBytes().then(ByteData.sublistView))).load();

/// The selected spot pulses for as long as it is selected, so pumpAndSettle
/// would never end.
void withoutAnimations(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// A deck with these on it, in panels.
DeckConfig deckOf(List<ButtonAction> actions) {
  var c = const DeckConfig.blank();
  for (final a in actions) {
    if (c.pages.first.firstFreeSpot == null) c = c.addBlock(1, BlockSize.panel)!;
    c = c.withButton(a);
  }
  return c;
}

/// Answers with whatever [answers] has, and fails for anything else.
class FakeAgents implements AgentUsage {
  FakeAgents([this.found = const []]);

  List<Agent> found;
  final answers = <String, Future<DeckReading?> Function()>{};
  final asked = <String>[];

  @override
  Future<List<Agent>> find() async => found;

  @override
  Future<DeckReading?> read(String agentId) async {
    asked.add(agentId);
    return (answers[agentId] ?? (throw StateError('cannot be asked')))();
  }
}

const claude = ShowWidget(WidgetKind.agent, agent: 'claude', agentName: 'Claude');
const codex = ShowWidget(WidgetKind.agent, agent: 'codex', agentName: 'Codex');
