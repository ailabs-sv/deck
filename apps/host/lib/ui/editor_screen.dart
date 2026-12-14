import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../deck_config.dart';
import '../deck_editor.dart';
import '../settings.dart';
import 'block_controls.dart';
import 'inspector.dart';
import 'page_tabs.dart';
import 'preview.dart';
import 'settings_menu.dart';
import 'status.dart';

/// The whole window: the page as the phone shows it, with the page names above
/// it and the selected spot next to it.
class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.editor,
    required this.linkStatus,
    required this.settings,
  });

  final DeckEditor editor;
  final ValueListenable<LinkStatus> linkStatus;
  final Settings settings;

  /// The window's title bar is see-through and lies over the content.
  static const titleBar = 28.0;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late int _pageId = widget.editor.config.pages.first.id;
  var _pageIndex = 0;
  Spot? _spot;

  /// What was in [_spot] when it was last drawn there.
  ({Spot spot, int button})? _last;
  var _blockIndex = 0;
  var _sideways = false;
  final _previewFocus = FocusNode(debugLabel: 'preview');

  @override
  void dispose() {
    _previewFocus.dispose();
    super.dispose();
  }

  void _selectPage(int id) => setState(() {
        if (id != _pageId) _spot = null;
        _pageId = id;
      });

  void _setAction(ButtonAction action) {
    widget.editor.setAction(_spot!, action);
    _previewFocus.requestFocus();
  }

  /// Keeps the page and spot valid after any edit, undo included. What was
  /// selected may be gone; then whatever took its place is.
  ConfigPage _settleSelection() {
    final pages = widget.editor.config.pages;
    final found = pages.indexWhere((p) => p.id == _pageId);
    _pageIndex = found >= 0 ? found : _pageIndex.clamp(0, pages.length - 1);
    final page = pages[_pageIndex];
    _pageId = page.id;

    // Moved by the phone or by undo: stay with the button, above all while its
    // name is being typed.
    if (_last case final last? when last.spot == _spot && widget.editor.config.button(last.button) != null) {
      final now = widget.editor.config.spotOf(last.button)!;
      if (page.blocks.any((b) => b.id == now.block)) _spot = now;
    }
    _last = null;

    if (page.blocks.isEmpty) {
      _spot = null;
      return page;
    }
    final block = _spot == null ? 0 : page.blocks.indexWhere((b) => b.id == _spot!.block);
    _blockIndex = block >= 0 ? block : _blockIndex.clamp(0, page.blocks.length - 1);
    final current = page.blocks[_blockIndex];
    final index = block >= 0 && _spot != null ? _spot!.index : 0;
    _spot = (block: current.id, index: current.ownerOf(index.clamp(0, current.buttons.length - 1)));
    if (current.buttons[_spot!.index] case final button?) _last = (spot: _spot!, button: button.id);
    return page;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        // Reached from here by Cmd+Z, unless a text field with its own undo has
        // the focus.
        body: Actions(
          actions: {
            UndoTextIntent: CallbackAction<UndoTextIntent>(onInvoke: (_) => widget.editor.undo()),
            RedoTextIntent: CallbackAction<RedoTextIntent>(onInvoke: (_) => widget.editor.redo()),
          },
          child: FocusScope(
            autofocus: true,
            child: ListenableBuilder(listenable: widget.editor, builder: (context, _) => _body(context)),
          ),
        ),
      );

  Widget _body(BuildContext context) {
    final editor = widget.editor;
    final page = _settleSelection();
    final spot = _spot;
    final button = spot == null ? null : editor.config.buttonAt(spot);

    return Padding(
      padding: const EdgeInsets.fromLTRB(DeckGrid.gap, EditorScreen.titleBar, DeckGrid.gap, DeckGrid.gap),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: PageTabs(editor: editor, selectedId: page.id, onSelect: _selectPage)),
              ..._tools(context),
            ]),
            const SizedBox(height: 6),
            if (editor.needsAccessibility)
              Notice(
                title: editor.config.hasShortcuts ? 'Shortcut buttons need your permission' : 'Deck needs your permission',
                text: 'Turn on Deck under Accessibility in System Settings, so it can press keys and move windows for you.',
                button: 'Allow access',
                onPressed: editor.mac.requestAccessibility,
              ),
            if (editor.notice case final notice?)
              Notice(title: 'Saved deck', text: notice, button: 'OK', onPressed: editor.dismissNotice),
            Expanded(
              child: DeckPreview(
                editor: editor,
                page: page,
                sideways: _sideways,
                selected: spot,
                onSelect: (spot) => setState(() {
                  _spot = spot;
                  _last = null;
                }),
                focusNode: _previewFocus,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: Row(children: [
                const SizedBox(width: 12),
                Expanded(child: LinkStatusView(status: widget.linkStatus, openSettings: widget.editor.openSettings)),
                const SizedBox(width: 12),
                AddBlocks(
                  editor: editor,
                  pageId: page.id,
                  onAdded: (block) {
                    setState(() => _spot = (block: block.id, index: 0));
                    _previewFocus.requestFocus();
                  },
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(width: DeckGrid.gap),
        if (spot != null)
          Container(
            width: 300,
            decoration: BoxDecoration(
              color: DeckColors.of(context).surface,
              borderRadius: BorderRadius.circular(DeckGrid.radius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: button == null
                    ? AddPanel(key: ValueKey(spot), editor: editor, onPicked: _setAction)
                    : ButtonPanel(key: ValueKey(button.id), editor: editor, button: button, onPicked: _setAction),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                child: BlockControls(editor: editor, page: page, spot: spot),
              ),
            ]),
          ),
      ]),
    );
  }

  List<Widget> _tools(BuildContext context) {
    final editor = widget.editor;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return [
      IconButton(tooltip: 'Undo', onPressed: editor.canUndo ? editor.undo : null, icon: const Icon(LucideIcons300.undo2)),
      IconButton(tooltip: 'Redo', onPressed: editor.canRedo ? editor.redo : null, icon: const Icon(LucideIcons300.redo2)),
      const SizedBox(width: 8),
      IconButton(
        tooltip: _sideways ? 'Show the phone upright' : 'Show the phone on its side',
        onPressed: () => setState(() => _sideways = !_sideways),
        icon: Icon(_sideways ? LucideIcons300.rectangleVertical : LucideIcons300.rectangleHorizontal),
      ),
      IconButton(
        tooltip: dark ? 'Light' : 'Dark',
        onPressed: () => widget.settings.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
        icon: Icon(dark ? ThemeGlyphs.toLight : ThemeGlyphs.toDark),
      ),
      SettingsMenu(editor: editor, settings: widget.settings),
    ];
  }
}
