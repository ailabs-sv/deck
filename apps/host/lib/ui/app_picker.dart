import 'package:mac_actions/mac_actions.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../app_icons.dart';
import '../deck_editor.dart';

/// Searchable list of the apps on this Mac. Return picks the first match.
class AppPicker extends StatefulWidget {
  const AppPicker({super.key, required this.editor, required this.onPicked});

  final DeckEditor editor;
  final ValueChanged<MacApp> onPicked;

  @override
  State<AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<AppPicker> {
  late final _apps = widget.editor.apps;
  var _query = '';

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _apps,
        builder: (context, snapshot) {
          final matches = [
            for (final a in snapshot.data ?? const <MacApp>[])
              if (a.name.toLowerCase().contains(_query.trim().toLowerCase())) a,
          ];
          final String? message;
          if (snapshot.hasError) {
            message = 'The list of apps could not be read.';
          } else if (!snapshot.hasData) {
            message = 'Looking for apps…';
          } else {
            message = matches.isEmpty ? 'No app matches “$_query”.' : null;
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Search apps',
                prefixIcon: Icon(LucideIcons300.search, size: 17),
                prefixIconConstraints: BoxConstraints(minWidth: 34),
              ),
              onChanged: (q) => setState(() => _query = q),
              onSubmitted: (_) {
                if (_query.trim().isNotEmpty && matches.isNotEmpty) widget.onPicked(matches.first);
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: message != null
                  ? Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(message, style: Theme.of(context).textTheme.bodySmall),
                    )
                  : ListView.builder(
                      itemExtent: 38,
                      itemCount: matches.length,
                      itemBuilder: (context, i) => TextButton(
                        key: ValueKey(matches[i].bundleId),
                        onPressed: () => widget.onPicked(matches[i]),
                        style: const ButtonStyle(
                          alignment: Alignment.centerLeft,
                          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
                        ),
                        child: Row(children: [
                          _AppIcon(editor: widget.editor, bundleId: matches[i].bundleId),
                          const SizedBox(width: 10),
                          Expanded(child: Text(matches[i].name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ]),
                      ),
                    ),
            ),
          ]);
        },
      );
}

/// Loads its icon when it scrolls into view.
class _AppIcon extends StatefulWidget {
  const _AppIcon({required this.editor, required this.bundleId});
  final DeckEditor editor;
  final String bundleId;

  @override
  State<_AppIcon> createState() => _AppIconState();
}

class _AppIconState extends State<_AppIcon> {
  late final _picture = (bundleId: widget.bundleId, pixels: AppIcons.listPixels);
  late final _loaded = widget.editor.icons.load([_picture]);

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 26,
        child: FutureBuilder(
          future: _loaded,
          builder: (context, _) => switch (widget.editor.icons.png(_picture)) {
            final png? => Image.memory(png, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
            null => const SizedBox(),
          },
        ),
      );
}
