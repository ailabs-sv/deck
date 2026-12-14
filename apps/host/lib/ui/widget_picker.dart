import 'package:deck_ui/deck_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../agent_usage.dart';
import '../deck_config.dart';
import '../deck_editor.dart';
import '../shortcuts.dart';

/// Everything about the Mac itself that can go on a button.
class WidgetPicker extends StatelessWidget {
  const WidgetPicker({super.key, required this.editor, required this.onPicked});

  final DeckEditor editor;
  final ValueChanged<ButtonAction> onPicked;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final kind in WidgetKind.values)
            if (kind != WidgetKind.agent) _Row(action: ShowWidget(kind), onPicked: onPicked),
          AgentList(
            editor: editor,
            onPicked: onPicked,
            heading: const _Heading('Coding agents'),
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Text(
                'Deck asks the agent’s own command line tool and never sees its sign-in.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          const _Heading('Controls'),
          for (final command in const [
            SystemCommand.playPause,
            SystemCommand.next,
            SystemCommand.previous,
            SystemCommand.volumeUp,
            SystemCommand.volumeDown,
            SystemCommand.mute,
            SystemCommand.displayOff,
          ])
            _Row(action: RunCommand(command), onPicked: onPicked),
        ]),
      );
}

/// The coding agents found on this Mac. Takes no room when there are none.
class AgentList extends StatefulWidget {
  const AgentList({super.key, required this.editor, required this.onPicked, this.current, this.heading, this.footer});

  final DeckEditor editor;
  final ValueChanged<ButtonAction> onPicked;

  /// The id of the one in use.
  final String? current;
  final Widget? heading, footer;

  @override
  State<AgentList> createState() => _AgentListState();
}

class _AgentListState extends State<AgentList> {
  late final _agents = widget.editor.agents;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _agents,
        builder: (context, snapshot) {
          final found = snapshot.data ?? const <Agent>[];
          final gone = widget.current != null &&
              snapshot.connectionState == ConnectionState.done &&
              !found.any((a) => a.id == widget.current);
          if (found.isEmpty && !gone) return const SizedBox();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ?widget.heading,
            if (gone)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('This agent is no longer on this Mac.', style: Theme.of(context).textTheme.bodySmall),
              ),
            for (final a in found)
              _Row(
                action: ShowWidget(WidgetKind.agent, agent: a.id, agentName: a.name),
                current: widget.current == null ? null : a.id == widget.current,
                onPicked: widget.onPicked,
              ),
            ?widget.footer,
          ]);
        },
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.action, required this.onPicked, this.current});

  final ButtonAction action;
  final ValueChanged<ButtonAction> onPicked;

  /// Null in a list where nothing is in use.
  final bool? current;

  @override
  Widget build(BuildContext context) {
    final look = defaultLook(action);
    return Semantics(
      selected: current,
      child: SizedBox(
        height: 34,
        child: TextButton(
          onPressed: () {
            if (current != true) onPicked(action);
          },
          style: const ButtonStyle(
            alignment: Alignment.centerLeft,
            padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
          ),
          child: Row(children: [
            Icon(glyphIcon(look.glyph), size: 18),
            const SizedBox(width: 12),
            Expanded(child: Text(look.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (current == true) const Icon(LucideIcons300.check, size: 16),
          ]),
        ),
      ),
    );
  }
}
