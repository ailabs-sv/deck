import 'package:deck_protocol/deck_protocol.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../deck_config.dart';
import '../deck_editor.dart';
import 'theme.dart';

extension on BlockSize {
  String get title => switch (this) { BlockSize.big => 'Big', BlockSize.wide => 'Wide', BlockSize.panel => 'Panel' };
}

const _full = 'This page is full.';

/// Adds blocks to the end of the page.
class AddBlocks extends StatelessWidget {
  const AddBlocks({super.key, required this.editor, required this.pageId, required this.onAdded});

  final DeckEditor editor;
  final int pageId;
  final ValueChanged<ConfigBlock> onAdded;

  @override
  Widget build(BuildContext context) {
    final results = {for (final size in BlockSize.values) size: editor.config.addBlock(pageId, size)};
    final blocked = results.values.where((r) => r == null).length;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(
        switch (blocked) { 0 => 'Add', 3 => _full, _ => 'Little room left' },
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(width: 4),
      for (final MapEntry(key: size, value: next) in results.entries)
        Tooltip(
          message: next == null ? 'There is no room for it on this page' : 'Add a ${size.title.toLowerCase()} block',
          child: TextButton(
            onPressed: next == null
                ? null
                : () {
                    editor.edit(next);
                    onAdded(next.pages.firstWhere((p) => p.id == pageId).blocks.last);
                  },
            child: Text(size.title),
          ),
        ),
    ]);
  }
}

/// What can be done to the block of the selected spot.
class BlockControls extends StatelessWidget {
  const BlockControls({super.key, required this.editor, required this.page, required this.spot});

  final DeckEditor editor;
  final ConfigPage page;
  final Spot spot;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final config = editor.config;
    final index = page.blocks.indexWhere((b) => b.id == spot.block);
    final block = page.blocks[index];
    final rows = block.shape.rows;
    VoidCallback? apply(DeckConfig? next) => next == null ? null : () => editor.edit(next);

    final earlier = index == 0 ? null : config.moveBlock(block.id, index - 1);
    final later = index == page.blocks.length - 1 ? null : config.moveBlock(block.id, index + 1);
    final remove = config.removeBlock(block.id);

    final List<Widget> sizing;
    String? reason;
    if (block.size == BlockSize.panel) {
      final added = config.addRow(block.id);
      final removed = config.removeRow(block.id, spot.index ~/ ConfigBlock.panelColumns);
      if (added == null) reason = rows == DeckBlock.maxPanelRows ? 'A panel has at most $rows rows.' : _full;
      sizing = [
        FilledButton(onPressed: apply(added), child: const Text('Add row')),
        if (rows > 1) ...[
          const SizedBox(width: 6),
          FilledButton(onPressed: apply(removed), child: const Text('Remove row')),
        ],
      ];
    } else {
      sizing = [
        for (final size in const [BlockSize.big, BlockSize.wide])
          Choice(
            on: block.size == size,
            onPressed: block.size == size ? () {} : apply(config.resizeBlock(block.id, size)),
            child: Text(size.title),
          ),
      ];
      if (block.size == BlockSize.wide && config.resizeBlock(block.id, BlockSize.big) == null) reason = _full;
    }
    if (reason == null && ((index > 0 && earlier == null) || (index < page.blocks.length - 1 && later == null))) {
      reason = 'The blocks would not fit in another order.';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Block', style: text.titleSmall)),
        IconButton(tooltip: 'Move block back', onPressed: apply(earlier), icon: const Icon(LucideIcons300.arrowLeft)),
        IconButton(tooltip: 'Move block forward', onPressed: apply(later), icon: const Icon(LucideIcons300.arrowRight)),
        IconButton(tooltip: 'Remove block', onPressed: apply(remove), icon: const Icon(LucideIcons300.trash2)),
      ]),
      const SizedBox(height: 4),
      Row(children: sizing),
      // Always there, so that the controls do not jump.
      Padding(padding: const EdgeInsets.only(top: 6), child: Text(reason ?? '', maxLines: 1, style: text.bodySmall)),
    ]);
  }
}
