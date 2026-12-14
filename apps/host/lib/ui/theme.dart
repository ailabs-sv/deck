import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The look of the phone for the controls around it: flat, no outlines, ink on
/// tone. Only keyboard focus draws a line.
ThemeData editorTheme(Brightness brightness, DeckAccent accent) {
  final base = DeckColors.theme(brightness, accent);
  final c = DeckColors.at(brightness, accent);
  final faint = c.ink.withValues(alpha: .38);
  final focus = BorderSide(color: c.ink, width: 1.5);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius));

  ButtonStyle button({Color? fill, required Color hover, double padding = 12}) => ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(32, 32)),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: padding)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(deckText(size: 13, color: c.ink)),
        shape: WidgetStatePropertyAll(shape),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? faint : c.ink),
        iconColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? faint : c.ink),
        iconSize: const WidgetStatePropertyAll(17),
        backgroundColor: WidgetStateProperty.resolveWith((s) =>
            !s.contains(WidgetState.disabled) && (s.contains(WidgetState.hovered) || s.contains(WidgetState.pressed))
                ? hover
                : fill ?? Colors.transparent),
        side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? focus : null),
      );
  final stronger = Color.alphaBlend(c.ink.withValues(alpha: .08), c.raised);

  OutlineInputBorder border(BorderSide side) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(controlRadius), borderSide: side);

  return base.copyWith(
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: TextTheme(
      titleMedium: deckText(size: 16, color: c.ink),
      titleSmall: deckText(size: 13, color: c.muted),
      bodyLarge: deckText(size: 13, color: c.ink), // Text fields.
      bodyMedium: deckText(size: 13, color: c.ink),
      bodySmall: deckText(size: 12, color: c.muted).copyWith(height: 1.35),
      labelLarge: deckText(size: 13, color: c.ink),
    ),
    // Filled on a surface, plain on the ground.
    filledButtonTheme: FilledButtonThemeData(style: button(fill: c.raised, hover: stronger)),
    textButtonTheme: TextButtonThemeData(style: button(hover: c.raised)),
    iconButtonTheme: IconButtonThemeData(style: button(hover: c.raised, padding: 0)),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.raised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius + 5))),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: button(hover: stronger).copyWith(minimumSize: const WidgetStatePropertyAll(Size(120, 30))),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor: c.raised,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      hintStyle: deckText(size: 13, color: c.muted),
      errorStyle: deckText(size: 12, color: c.ink).copyWith(height: 1.35),
      errorMaxLines: 3,
      enabledBorder: border(BorderSide.none),
      focusedBorder: border(focus),
      errorBorder: border(BorderSide.none),
      focusedErrorBorder: border(focus),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.ink, selectionColor: c.ink.withValues(alpha: .18)),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DeckGrid.radius)),
      titleTextStyle: deckText(size: 16, color: c.ink),
      contentTextStyle: deckText(size: 13, color: c.muted),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: deckText(size: 12, color: c.surface),
    ),
  );
}

const controlRadius = 10.0;

/// A choice that is either on or off, such as a tab, a modifier key or a glyph.
class Choice extends StatelessWidget {
  const Choice({super.key, required this.on, required this.onPressed, required this.child, this.tooltip, this.padding = 12});

  final bool on;
  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context);
    final button = Semantics(
      selected: on,
      child: TextButton(
        onPressed: onPressed,
        style: ButtonStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: padding)),
          backgroundColor: on ? WidgetStatePropertyAll(c.raised) : null,
          foregroundColor: onPressed == null ? null : WidgetStatePropertyAll(on ? c.ink : c.muted),
          iconColor: onPressed == null ? null : WidgetStatePropertyAll(on ? c.ink : c.muted),
        ),
        child: child,
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

extension GlyphTitle on DeckGlyph {
  String get title => switch (this) {
        DeckGlyph.camera => 'Video',
        DeckGlyph.volumeUp => 'Volume up',
        DeckGlyph.volumeDown => 'Volume down',
        DeckGlyph.displayOff => 'Display off',
        DeckGlyph.micOff => 'Microphone off',
        DeckGlyph.mic => 'Microphone',
        DeckGlyph.cpu => 'CPU',
        _ => name[0].toUpperCase() + name.substring(1),
      };
}
