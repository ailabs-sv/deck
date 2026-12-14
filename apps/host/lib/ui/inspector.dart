import 'dart:async';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:mac_actions/mac_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../deck_config.dart';
import '../app_icons.dart';
import '../deck_editor.dart';
import '../site_icons.dart';
import 'app_picker.dart';
import 'commit_field.dart';
import 'shortcut_form.dart';
import 'theme.dart';
import 'url_form.dart';
import 'widget_picker.dart';

const _padding = EdgeInsets.fromLTRB(18, 18, 18, 8);

enum _Kind { app, shortcut, website, widget }

/// Shown for an empty slot: choose what the new button does.
class AddPanel extends StatefulWidget {
  const AddPanel({super.key, required this.editor, required this.onPicked});

  final DeckEditor editor;
  final ValueChanged<ButtonAction> onPicked;

  @override
  State<AddPanel> createState() => _AddPanelState();
}

class _AddPanelState extends State<AddPanel> {
  var _kind = _Kind.app;

  @override
  Widget build(BuildContext context) => Padding(
        padding: _padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Empty spot', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Row(children: [
            for (final (kind, name) in const [
              (_Kind.app, 'App'),
              (_Kind.shortcut, 'Shortcut'),
              (_Kind.website, 'Link'),
              (_Kind.widget, 'Widget'),
            ])
              Choice(on: _kind == kind, onPressed: () => setState(() => _kind = kind), child: Text(name)),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_kind) {
              _Kind.app => AppPicker(
                  editor: widget.editor,
                  onPicked: (a) => widget.onPicked(OpenApp(a.bundleId, name: a.name)),
                ),
              _Kind.shortcut => SingleChildScrollView(
                  child: ShortcutForm(mac: widget.editor.mac, onPicked: (c) => widget.onPicked(SendShortcut(c))),
                ),
              _Kind.website => SingleChildScrollView(
                  child: UrlForm(onPicked: (url) => widget.onPicked(OpenUrl(url))),
                ),
              _Kind.widget => WidgetPicker(editor: widget.editor, onPicked: widget.onPicked),
            },
          ),
        ]),
      );
}

/// Shown for a button: its name, icon and action.
class ButtonPanel extends StatefulWidget {
  const ButtonPanel({super.key, required this.editor, required this.button, required this.onPicked});

  final DeckEditor editor;
  final DeckButton button;
  final ValueChanged<ButtonAction> onPicked;

  @override
  State<ButtonPanel> createState() => _ButtonPanelState();
}

class _ButtonPanelState extends State<ButtonPanel> {
  var _choosingApp = false;

  void _change(DeckButton Function(DeckButton) f, {bool typing = false}) =>
      widget.editor.edit(widget.editor.config.updateButton(widget.button.id, f), typing: typing);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final button = widget.button;
    final summary = switch (button.action) {
      OpenApp(:final name) => 'Opens $name',
      SendShortcut(:final combo) => 'Presses ${combo.display}',
      OpenUrl(:final url) => 'Opens $url',
      ShowWidget(:final kind, :final label) => switch (kind) {
          WidgetKind.cpu || WidgetKind.memory || WidgetKind.network => 'Opens Activity Monitor',
          WidgetKind.disk => 'Opens the storage settings',
          WidgetKind.battery => 'Opens the battery settings',
          WidgetKind.clock => 'Opens Calendar',
          WidgetKind.caffeine => 'Keeps the Mac awake, or lets it sleep',
          WidgetKind.microphone => 'Mutes the microphone, or turns it on',
          WidgetKind.timer => 'Starts or pauses 25 minutes of focus',
          WidgetKind.agent => 'Asks $label again what is left',
        },
      RunCommand(:final command) => switch (command) {
          SystemCommand.playPause => 'Plays or pauses',
          SystemCommand.next => 'Skips to the next track',
          SystemCommand.previous => 'Goes back a track',
          SystemCommand.volumeUp => 'Turns the volume up',
          SystemCommand.volumeDown => 'Turns the volume down',
          SystemCommand.mute => 'Turns the sound off, or on again',
          SystemCommand.displayOff => 'Turns the screens off',
        },
      ControlMeeting() => '',
    };
    return SingleChildScrollView(
      padding: _padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(button.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        const SizedBox(height: 2),
        Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        _TestButton(key: ValueKey(button.action), editor: widget.editor, action: button.action),
        const _Heading('Name'),
        CommitField(
          value: button.label,
          semanticLabel: 'Name',
          onTyping: (text) => _change((b) => b.copyWith(label: text), typing: true),
          onDone: widget.editor.flush,
        ),
        ...switch (button.action) {
          OpenApp(:final bundleId, :final name) => [
              const _Heading('App'),
              if (widget.editor.icons.isMissing(bundleId))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('$name is not installed on this Mac. Install it again, or choose another app.',
                      style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurface)),
                ),
              if (_choosingApp)
                SizedBox(
                  height: 280,
                  child: AppPicker(
                    editor: widget.editor,
                    onPicked: (a) {
                      setState(() => _choosingApp = false);
                      widget.onPicked(OpenApp(a.bundleId, name: a.name));
                    },
                  ),
                )
              else
                FilledButton(
                  onPressed: () => setState(() => _choosingApp = true),
                  child: const Text('Choose another app'),
                ),
            ],
          SendShortcut(:final combo) => [
              const _Heading('Icon'),
              _glyphs(),
              const _Heading('Shortcut'),
              // The key starts the form again when the shortcut changes.
              ShortcutForm(
                key: ValueKey(combo),
                mac: widget.editor.mac,
                current: combo,
                onPicked: (c) => widget.onPicked(SendShortcut(c)),
              ),
            ],
          OpenUrl(:final url) => [
              const _Heading('Link'),
              UrlForm(current: url, onPicked: (url) => widget.onPicked(OpenUrl(url))),
              const _Heading('Icon'),
              _glyphs(),
            ],
          ShowWidget(kind: WidgetKind.agent, :final agent) => [
              ..._widths(),
              const _Heading('Agent'),
              AgentList(editor: widget.editor, current: agent, onPicked: widget.onPicked),
            ],
          ShowWidget(:final kind) => [..._widths(), if (kind.widget == DeckWidget.toggle) ...[const _Heading('Icon'), _glyphs()]],
          RunCommand() => [const _Heading('Icon'), _glyphs()],
          ControlMeeting() => const [],
        },
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => widget.editor.edit(widget.editor.config.removeButton(button.id)),
          child: const Text('Remove button'),
        ),
      ]),
    );
  }

  /// Only in a panel. A block of its own is made wider as a block.
  List<Widget> _widths() {
    final config = widget.editor.config, id = widget.button.id;
    final spot = config.spotOf(id)!, block = config.block(spot.block)!;
    if (block.size != BlockSize.panel) return const [];
    final now = block.spans[spot.index];
    final options = [for (var w = 1; w <= ConfigBlock.panelColumns; w++) (width: w, config: config.setWidth(id, w))];
    return [
      const _Heading('Width'),
      Row(children: [
        for (final (:width, config: next) in options)
          Choice(
            on: width == now,
            tooltip: next == null ? 'Needs $width free spots next to each other in this row' : null,
            onPressed: next == null
                ? null
                : () {
                    if (width != now) widget.editor.edit(next);
                  },
            child: Text('$width × 1'),
          ),
      ]),
    ];
  }

  /// A website's own icon stands in the place of the link.
  Widget _glyph(DeckGlyph g) {
    if (widget.button.action case OpenUrl(:final url) when g == DeckGlyph.link) {
      final icons = widget.editor.icons, hash = icons.anyHash((bundleId: SiteIcons.originOf(url), pixels: AppIcons.listPixels));
      if (hash != null) return Image.memory(icons.byHash(hash)!, width: 24, height: 24, gaplessPlayback: true);
    }
    return Icon(glyphIcon(g));
  }

  Widget _glyphs() => Wrap(spacing: 2, runSpacing: 2, children: [
        for (final g in DeckGlyph.values)
          Choice(
            on: g == widget.button.glyph,
            tooltip: g.title,
            padding: 0,
            onPressed: () => _change((b) => b.copyWith(glyph: g)),
            child: _glyph(g),
          ),
      ]);
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

/// Runs the action from here. A shortcut goes to the app in front, which is
/// this one, so it waits for the user to switch.
class _TestButton extends StatefulWidget {
  const _TestButton({super.key, required this.editor, required this.action});
  final DeckEditor editor;
  final ButtonAction action;

  @override
  State<_TestButton> createState() => _TestButtonState();
}

class _TestButtonState extends State<_TestButton> {
  Timer? _timer;
  var _left = 0;
  PressStatus? _result;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    if (widget.action is! SendShortcut) {
      unawaited(_run());
      return;
    }
    setState(() {
      _result = null;
      _left = 3;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _left--);
      if (_left > 0) return;
      t.cancel();
      unawaited(_run());
    });
  }

  Future<void> _run() async {
    final result = await widget.editor.run(widget.action);
    if (mounted) setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = _left > 0;
    final (String? text, bool bad) = switch (_result) {
      _ when waiting => ('Switch to the app to try it in. Runs in $_left…', false),
      null => (null, false),
      PressStatus.ok => ('It worked.', false),
      PressStatus.appNotFound => ('That app is not installed.', true),
      PressStatus.needsPermission => ('Deck needs Accessibility access first.', true),
      _ => ('That did not work.', true),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (waiting)
        FilledButton(
          onPressed: () {
            _timer?.cancel();
            setState(() => _left = 0);
          },
          child: const Text('Cancel test'),
        )
      else
        FilledButton.icon(
          onPressed: _start,
          icon: const Icon(LucideIcons300.play),
          label: const Text('Test'),
        ),
      if (text != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall!.copyWith(color: bad ? theme.colorScheme.onSurface : null)),
          ),
        ),
    ]);
  }
}
