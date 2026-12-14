import 'package:flutter/animation.dart';

/// Every duration and curve in Deck. What each one is for: docs/DESIGN.md.
abstract final class DeckMotion {
  /// A touch of overshoot, for things that arrive somewhere.
  static const spring = Cubic(.3, 1.18, .4, 1);

  /// No overshoot, for everything else.
  static const ease = Cubic(.2, .8, .2, 1);

  static const pressIn = Duration(milliseconds: 80);
  static const pressOut = Duration(milliseconds: 220);
  static const pressScale = .96;

  /// The highlight moving to the app in use.
  static const highlight = Duration(milliseconds: 380);

  /// Tone changes: theme, labels, dots.
  static const fade = Duration(milliseconds: 220);

  /// Bars, sparklines and toggles following a new reading. Shorter than the
  /// second between two readings, so that they are at rest most of the time.
  static const reading = Duration(milliseconds: 260);

  static const checkDraw = Duration(milliseconds: 240);
  static const checkHold = Duration(milliseconds: 780);

  /// The trace on the last action used. Full for the first [traceHold] of it.
  static const trace = Duration(milliseconds: 1800);
  static const traceHold = .35;

  /// No sign of waiting before this: most answers take 30 to 60 ms.
  static const waitingAfter = Duration(milliseconds: 200);

  /// One way; it then goes back.
  static const breath = Duration(milliseconds: 620);
  static const breathLow = .35;

  /// The spot being edited on the Mac, one way. Slow: it never stops.
  static const selection = Duration(milliseconds: 1100);
  static const selectionLow = .35;

  static const shake = Duration(milliseconds: 340);
  static const failureLabel = Duration(seconds: 2);

  /// Buttons lighting up from top to bottom after connecting.
  static const cascade = Duration(milliseconds: 560);
  static const offlineOpacity = .28;

  /// Blocks moving after an edit on the Mac.
  static const travel = Duration(milliseconds: 420);

  static const idleAfter = Duration(minutes: 2);
  static const idleFade = Duration(milliseconds: 1100);
  static const wake = Duration(milliseconds: 160);
  static const idleVeil = .72;
}
