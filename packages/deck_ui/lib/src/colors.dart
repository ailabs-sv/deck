import 'package:deck_protocol/deck_protocol.dart';
import 'package:material_ui/material_ui.dart';

/// The only colours in Deck. Everything else comes from the app icons. State is
/// shown with tone and movement, apart from two dots: [accent] and [connected].
@immutable
class DeckColors extends ThemeExtension<DeckColors> {
  const DeckColors({
    required this.ground,
    required this.surface,
    required this.raised,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.connected,
  });

  /// Behind the blocks.
  final Color ground;

  /// A block.
  final Color surface;

  /// On a block: the app in use, and a button being pressed.
  final Color raised;
  final Color ink;
  final Color muted;

  /// The dot on the app in use, and nothing else. The user picks it.
  final Color accent;

  /// The status dot while phone and Mac are connected, and nothing else.
  final Color connected;

  static const dark = DeckColors(
    ground: Color(0xFF0B0B0C),
    surface: Color(0xFF19191B),
    raised: Color(0xFF303034),
    ink: Color(0xFFEDEDEE),
    muted: Color(0xFF96969C),
    accent: Color(0xFF8B7CFF),
    connected: Color(0xFF3DD68C),
  );
  static const light = DeckColors(
    ground: Color(0xFFEBEBED),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFE9E9ED),
    ink: Color(0xFF1B1B1D),
    muted: Color(0xFF6C6C72),
    accent: Color(0xFF5B45E0),
    connected: Color(0xFF1E9E5A),
  );

  static DeckColors at(Brightness brightness, [DeckAccent accent = DeckAccent.indigo]) =>
      (brightness == Brightness.dark ? dark : light).copyWith(accent: shade(accent, brightness));

  static Color shade(DeckAccent accent, Brightness brightness) {
    final (onDark, onLight) = switch (accent) {
      DeckAccent.indigo => (0xFF8B7CFF, 0xFF5B45E0),
      DeckAccent.blue => (0xFF5AA9FF, 0xFF1B6FE0),
      DeckAccent.teal => (0xFF3FD0C9, 0xFF0B8C86),
      DeckAccent.lime => (0xFFB4E04A, 0xFF5E8C0A),
      DeckAccent.amber => (0xFFFFC145, 0xFFB57700),
      DeckAccent.orange => (0xFFFF8F4F, 0xFFD9590F),
      DeckAccent.pink => (0xFFFF78B4, 0xFFD32F7D),
      DeckAccent.graphite => (0xFFEDEDEE, 0xFF1B1B1D),
    };
    return Color(brightness == Brightness.dark ? onDark : onLight);
  }

  static DeckColors of(BuildContext context) => Theme.of(context).extension<DeckColors>()!;

  static const fontFamily = 'packages/deck_ui/Figtree';

  /// For `MaterialApp.theme` and `darkTheme`.
  static ThemeData theme(Brightness brightness, [DeckAccent accent = DeckAccent.indigo]) {
    final c = at(brightness, accent);
    return ThemeData(
      brightness: brightness,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: c.ground,
      colorScheme: ColorScheme.fromSeed(seedColor: c.ink, brightness: brightness, dynamicSchemeVariant: DynamicSchemeVariant.monochrome)
          .copyWith(surface: c.surface, onSurface: c.ink, onSurfaceVariant: c.muted, primary: c.ink, onPrimary: c.surface),
      extensions: [c],
    );
  }

  @override
  DeckColors copyWith({Color? ground, Color? surface, Color? raised, Color? ink, Color? muted, Color? accent, Color? connected}) =>
      DeckColors(
        ground: ground ?? this.ground,
        surface: surface ?? this.surface,
        raised: raised ?? this.raised,
        ink: ink ?? this.ink,
        muted: muted ?? this.muted,
        accent: accent ?? this.accent,
        connected: connected ?? this.connected,
      );

  @override
  DeckColors lerp(DeckColors? other, double t) => other == null
      ? this
      : DeckColors(
          ground: Color.lerp(ground, other.ground, t)!,
          surface: Color.lerp(surface, other.surface, t)!,
          raised: Color.lerp(raised, other.raised, t)!,
          ink: Color.lerp(ink, other.ink, t)!,
          muted: Color.lerp(muted, other.muted, t)!,
          accent: Color.lerp(accent, other.accent, t)!,
          connected: Color.lerp(connected, other.connected, t)!,
        );
}
