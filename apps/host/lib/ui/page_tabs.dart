import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../agent_usage.dart';
import '../deck_config.dart';
import '../deck_editor.dart';
import '../shortcuts.dart';
import 'commit_field.dart';
import 'preview.dart';

/// The page names, as in the strip on the phone. Drag to reorder; a button or
/// block dropped on a name moves to that page.
class PageTabs extends StatefulWidget {
  const PageTabs({super.key, required this.editor, required this.selectedId, required this.onSelect});

  final DeckEditor editor;
  final int selectedId;
  final ValueChanged<int> onSelect;

  @override
  State<PageTabs> createState() => _PageTabsState();
}

class _PageTabsState extends State<PageTabs> {
  DeckEditor get _editor => widget.editor;
  int? _renaming;
  final _nameFocus = FocusNode(debugLabel: 'page name');

  @override
  void dispose() {
    _nameFocus.dispose();
    super.dispose();
  }

  DeckConfig? get _withNewPage {
    final names = {for (final p in _editor.config.pages) p.name};
    var n = _editor.config.pages.length + 1;
    while (names.contains('Page $n')) {
      n++;
    }
    return _editor.config.addPage('Page $n');
  }

  void _add(DeckConfig? next) {
    if (next == null || !mounted) return;
    _editor.edit(next);
    widget.onSelect(next.pages.last.id);
  }

  Future<void> _addSystemPage() async {
    var agents = const <Agent>[];
    try {
      agents = await _editor.agents;
    } catch (e) {
      debugPrint('agents unknown: $e');
    }
    _add(withSystemPage(_editor.config, agents));
  }

  void _rename(int id) {
    setState(() => _renaming = id);
    // After the menu has closed and handed the focus back.
    WidgetsBinding.instance.addPostFrameCallback((_) => _nameFocus.requestFocus());
  }

  Future<void> _delete(ConfigPage page) async {
    final count = page.buttons.length;
    if (count > 0) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Delete “${page.name}”?', maxLines: 2, overflow: TextOverflow.ellipsis),
          content: Text(count == 1 ? 'The button on this page is deleted too.' : 'The $count buttons on this page are deleted too.'),
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete page')),
          ],
        ),
      );
      if (yes != true) return;
    }
    _editor.edit(_editor.config.removePage(page.id));
  }

  /// The deck after dropping [drag] on [page], or null if it can't go there.
  DeckConfig? _dropped(DeckDrag drag, ConfigPage page) {
    switch (drag) {
      case ButtonDrag(:final buttonId):
        final free = page.firstFreeSpot;
        return free == null || page.buttons.any((b) => b.id == buttonId) ? null : _editor.config.moveButton(buttonId, free);
      case BlockDrag(:final blockId):
        return page.blocks.any((b) => b.id == blockId) ? null : _editor.config.moveBlockToPage(blockId, page.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = _editor.config.pages;
    final full = pages.length >= DeckLayout.maxPages;
    return Row(children: [
      Flexible(
        child: SizedBox(
          height: 32,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            itemCount: pages.length,
            onReorderItem: (from, to) => _editor.edit(_editor.config.movePage(from, to)),
            proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
            itemBuilder: (context, i) => ReorderableDragStartListener(
              key: ValueKey(pages[i].id),
              index: i,
              enabled: pages[i].id != _renaming,
              child: _tab(context, pages, i),
            ),
          ),
        ),
      ),
      MenuAnchor(
        menuChildren: [
          MenuItemButton(onPressed: () => _add(_withNewPage), child: const Text('Empty page')),
          MenuItemButton(onPressed: _addSystemPage, child: const Text('System page')),
        ],
        builder: (context, controller, _) => IconButton(
          tooltip: full ? 'A deck has at most ${DeckLayout.maxPages} pages' : 'Add page',
          onPressed: full ? null : () => controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons300.plus),
        ),
      ),
    ]);
  }

  Widget _tab(BuildContext context, List<ConfigPage> pages, int i) {
    final page = pages[i];
    final c = DeckColors.of(context);
    final current = page.id == widget.selectedId;
    if (page.id == _renaming) {
      return SizedBox(
        width: 160,
        child: CommitField(
          value: page.name,
          semanticLabel: 'Page name',
          focusNode: _nameFocus,
          onTyping: (name) => _editor.edit(_editor.config.renamePage(page.id, name), typing: true),
          onDone: () {
            _editor.flush();
            setState(() => _renaming = null);
          },
        ),
      );
    }
    return DragTarget<DeckDrag>(
      onWillAcceptWithDetails: (d) => _dropped(d.data, page) != null,
      onAcceptWithDetails: (d) {
        _editor.edit(_dropped(d.data, page)!);
        widget.onSelect(page.id);
      },
      builder: (context, incoming, _) => Row(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          selected: current,
          child: TextButton(
            onPressed: () => widget.onSelect(page.id),
            style: ButtonStyle(
              backgroundColor: incoming.isEmpty ? null : WidgetStatePropertyAll(c.raised),
              foregroundColor: WidgetStatePropertyAll(current ? c.ink : c.muted),
              textStyle: WidgetStatePropertyAll(deckText(size: 14, color: c.ink)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(page.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
        if (current)
          MenuAnchor(
            menuChildren: [
              MenuItemButton(onPressed: () => _rename(page.id), child: const Text('Rename')),
              MenuItemButton(
                onPressed: i == 0 ? null : () => _editor.edit(_editor.config.movePage(i, i - 1)),
                child: const Text('Move left'),
              ),
              MenuItemButton(
                onPressed: i == pages.length - 1 ? null : () => _editor.edit(_editor.config.movePage(i, i + 1)),
                child: const Text('Move right'),
              ),
              MenuItemButton(
                onPressed: pages.length == 1 ? null : () => _delete(page),
                child: const Text('Delete'),
              ),
            ],
            builder: (context, controller, _) => IconButton(
              tooltip: 'Options for ${page.name}',
              onPressed: () => controller.isOpen ? controller.close() : controller.open(),
              icon: const Icon(LucideIcons300.ellipsis),
            ),
          ),
      ]),
    );
  }
}
