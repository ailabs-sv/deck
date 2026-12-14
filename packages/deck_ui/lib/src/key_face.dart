import 'dart:math' as math;
import 'dart:typed_data';

import 'package:deck_protocol/deck_protocol.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'motion.dart';
import 'text.dart';
import 'widget_face.dart';

export 'text.dart' show deckText;

extension DeckBlockApps on DeckBlock {
  bool get hasApps => keys.any((k) => k != null && (k.isApp || k.iconHash != null));
}

/// What is drawn inside one spot: picture, name, and a dot when the app is
/// open. A widget shows its reading instead, see [WidgetFace]. The surface and the highlight behind it belong to the page.
class KeyFace extends StatelessWidget {
  const KeyFace({
    super.key,
    required this.deckKey,
    required this.size,
    this.icon,
    this.label,
    this.running = false,
    this.active = false,
    this.besideApps = false,
    this.wrapArt,
    this.reading,
  });

  final DeckKey deckKey;

  /// The size of the block it sits in.
  final BlockSize size;

  /// The PNG behind [DeckKey.iconHash]. Until it is here an empty tile is shown.
  final Uint8List? icon;

  /// Replaces the name for a moment, in full ink.
  final String? label;
  final bool running, active;

  /// Whether its panel has app icons, see [DeckBlockApps.hasApps]. A glyph then
  /// takes as much room as an icon, so that names line up.
  final bool besideApps;

  /// For effects on the picture alone.
  final Widget Function(Widget art)? wrapArt;

  /// What a widget ([DeckKey.widget]) shows, null while unknown.
  final DeckReading? reading;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: LayoutBuilder(builder: (context, box) {
          final spot = box.biggest;
          // A tile squeezed by a full page reads better stacked.
          final small = size == BlockSize.panel || (size == BlockSize.wide && spot.width < 150);
          final appExtent = math.max(math.min(spot.width * .74, spot.height - 33), 16.0);
          final glyphExtent = math.max(math.min(27.0, spot.height * .32), 16.0);
          if (deckKey.widget != null) {
            final stacked = small || (size == BlockSize.wide && spot.height < WidgetFace.minWideHeight);
            final face = WidgetFace(
              deckKey: deckKey,
              reading: reading,
              size: stacked ? BlockSize.panel : size,
              spot: spot,
              slot: besideApps ? appExtent : glyphExtent,
              glyph: glyphExtent,
              label: label,
              wrapArt: wrapArt,
            );
            // A new number must not repaint its neighbours.
            return RepaintBoundary(child: stacked ? _stacked(face, besideApps ? appExtent : null) : face);
          }
          // True from the start for an icon that is still on its way.
          final hasIcon = icon != null || deckKey.iconHash != null;
          final extent = switch (size) {
            _ when small => hasIcon ? appExtent : glyphExtent,
            BlockSize.big => hasIcon ? math.min(spot.width * .74, spot.height - 63) : 44.0,
            _ => hasIcon ? math.min(spot.height - 36, 56.0) : 30.0,
          };
          final art = KeyArt(deckKey: deckKey, icon: icon, extent: math.max(extent, 16));
          final picture = wrapArt?.call(art) ?? art;
          if (small) return _stacked(picture, hasIcon || besideApps ? appExtent : null);
          return size == BlockSize.big ? _big(picture, extent, hasIcon) : _wide(picture, spot.width);
        }),
      );

  Widget _stacked(Widget art, double? appExtent) => Stack(children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, appExtent == null ? 0 : 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // App icons need no gap, they come with an empty margin.
                SizedBox(height: appExtent, child: Center(heightFactor: 1, child: art)),
                if (appExtent == null) const SizedBox(height: 8),
                KeyName(text: label ?? deckKey.label, sizes: const [13, 12, 11], quiet: !active && label == null, center: true),
              ],
            ),
          ),
        ),
        if (deckKey.isApp)
          Positioned(left: 0, right: 0, bottom: 8, child: Center(child: _Dot(on: running, lit: active, size: 4))),
      ]);

  Widget _big(Widget art, double extent, bool hasIcon) => Stack(children: [
        // An app icon's empty margin would otherwise push the icon out of line with the name.
        Positioned(left: 17 - (hasIcon ? extent * .09 : 0), top: 17 - (hasIcon ? extent * .09 : 0), child: art),
        Positioned(
          left: 17,
          right: 16,
          bottom: 14,
          child: Row(children: [
            Expanded(child: KeyName(text: label ?? deckKey.label, sizes: const [20, 18, 16])),
            if (deckKey.isApp) ...[const SizedBox(width: 8), _Dot(on: running, lit: active, size: 5)],
          ]),
        ),
      ]);

  Widget _wide(Widget art, double width) => Padding(
        padding: const EdgeInsets.only(left: 16, right: 12),
        child: Row(children: [
          // One slot width, so that names line up between tiles.
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: 56, maxWidth: math.max(56, width * .42)),
            child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: art),
          ),
          const SizedBox(width: 8),
          Expanded(child: KeyName(text: label ?? deckKey.label, sizes: const [16, 14.5, 13], lines: 2)),
          if (deckKey.isApp) ...[const SizedBox(width: 8), _Dot(on: running, lit: active, size: 5)],
        ]),
      );
}

/// The app icon, the shortcut or the glyph of a button, [extent] high.
class KeyArt extends StatelessWidget {
  const KeyArt({super.key, required this.deckKey, required this.icon, required this.extent});

  final DeckKey deckKey;
  final Uint8List? icon;
  final double extent;

  @override
  Widget build(BuildContext context) {
    final ink = DeckColors.of(context).ink;
    final glyph = deckKey.combo == null
        ? Icon(glyphIcon(deckKey.glyph), size: extent, color: ink)
        : SizedBox(height: extent, child: FittedBox(fit: BoxFit.scaleDown, child: ComboText(deckKey.combo!, size: 17)));
    final png = icon;
    if (png == null) return deckKey.iconHash == null ? glyph : _Tile(extent);
    return Image.memory(
      png,
      width: extent,
      height: extent,
      cacheWidth: (extent * MediaQuery.devicePixelRatioOf(context)).round(),
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => glyph, // It came over the air, so it can be anything.
    );
  }
}

/// Holds the place of an icon that is still on its way, in its shape.
class _Tile extends StatelessWidget {
  const _Tile(this.extent);

  final double extent;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: extent,
        child: Padding(
          padding: EdgeInsets.all(extent * .098),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: DeckColors.of(context).ink.withValues(alpha: .07),
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(extent * .2)),
            ),
          ),
        ),
      );
}

/// A shortcut such as "⇧⌘P". The symbols are drawn, because Android's fonts do
/// not have all of them.
class ComboText extends StatelessWidget {
  const ComboText(this.combo, {super.key, required this.size, this.color});

  final String combo;
  final double size;
  final Color? color;

  static const _symbols = {
    '⌘': LucideIcons300.command,
    '⇧': LucideIcons300.arrowBigUp,
    '⌥': LucideIcons300.option,
    '⌃': LucideIcons300.chevronUp,
    '←': LucideIcons300.arrowLeft,
    '→': LucideIcons300.arrowRight,
    '↑': LucideIcons300.arrowUp,
    '↓': LucideIcons300.arrowDown,
  };

  @override
  Widget build(BuildContext context) {
    final ink = color ?? DeckColors.of(context).ink;
    final characters = combo.characters.toList();
    final plain = characters.skipWhile(_symbols.containsKey).join();
    return Semantics(
      label: combo,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final c in characters.takeWhile(_symbols.containsKey))
          Padding(padding: const EdgeInsets.only(right: 1.5), child: Icon(_symbols[c], size: size * .94, color: ink)),
        if (plain.isNotEmpty) Text(plain, style: deckText(size: size, color: ink)),
      ]),
    );
  }
}

/// Says that the app is open, like the Dock does.
class _Dot extends StatelessWidget {
  const _Dot({required this.on, required this.lit, required this.size});

  final bool on, lit;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    return AnimatedOpacity(
      opacity: on ? 1 : 0,
      duration: DeckMotion.fade,
      child: AnimatedContainer(
        duration: DeckMotion.fade,
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: lit ? c.accent : c.muted),
      ),
    );
  }
}

IconData glyphIcon(DeckGlyph glyph) => switch (glyph) {
      DeckGlyph.app => LucideIcons300.appWindow,
      DeckGlyph.link => LucideIcons300.link,
      DeckGlyph.keyboard => LucideIcons300.keyboard,
      DeckGlyph.copy => LucideIcons300.copy,
      DeckGlyph.paste => LucideIcons300.clipboard,
      DeckGlyph.cut => LucideIcons300.scissors,
      DeckGlyph.undo => LucideIcons300.undo2,
      DeckGlyph.redo => LucideIcons300.redo2,
      DeckGlyph.screenshot => LucideIcons300.focus,
      DeckGlyph.search => LucideIcons300.search,
      DeckGlyph.save => LucideIcons300.save,
      DeckGlyph.close => LucideIcons300.x,
      DeckGlyph.lock => LucideIcons300.lock,
      DeckGlyph.mic => LucideIcons300.mic,
      DeckGlyph.camera => LucideIcons300.video,
      DeckGlyph.play => LucideIcons300.play,
      DeckGlyph.volumeUp => LucideIcons300.volume2,
      DeckGlyph.volumeDown => LucideIcons300.volume1,
      DeckGlyph.mute => LucideIcons300.volumeX,
      DeckGlyph.star => LucideIcons300.star,
      DeckGlyph.next => LucideIcons300.skipForward,
      DeckGlyph.previous => LucideIcons300.skipBack,
      DeckGlyph.displayOff => LucideIcons300.monitorOff,
      DeckGlyph.coffee => LucideIcons300.coffee,
      DeckGlyph.cpu => LucideIcons300.cpu,
      DeckGlyph.memory => LucideIcons300.memoryStick,
      DeckGlyph.disk => LucideIcons300.hardDrive,
      DeckGlyph.network => LucideIcons300.arrowDownUp,
      DeckGlyph.battery => LucideIcons300.batteryMedium,
      DeckGlyph.clock => LucideIcons300.clock,
      DeckGlyph.timer => LucideIcons300.timer,
      DeckGlyph.gauge => LucideIcons300.gauge,
      DeckGlyph.micOff => LucideIcons300.micOff,
      DeckGlyph.hand => LucideIcons300.hand,
      DeckGlyph.leave => LucideIcons300.phoneOff,
    };

/// For the theme switch: what you get by tapping it.
abstract final class ThemeGlyphs {
  static const toLight = LucideIcons300.sun;
  static const toDark = LucideIcons300.moon;
}
