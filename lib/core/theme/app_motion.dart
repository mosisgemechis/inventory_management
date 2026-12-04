import 'package:flutter/widgets.dart';

/// Central motion vocabulary for GM Inventory.
///
/// Every interactive widget should take its duration from here so the whole
/// app animates at the same speed, and so the operating system's
/// "reduce motion" / "remove animations" accessibility setting is honoured in
/// one place instead of per widget.
abstract final class AppMotion {
  /// Micro feedback: hover tints, ripples, small colour changes.
  static const Duration fast = Duration(milliseconds: 150);

  /// Default: button/press feedback, list highlights.
  static const Duration base = Duration(milliseconds: 200);

  /// Larger surfaces: sheets, expanding panels.
  static const Duration slow = Duration(milliseconds: 250);

  /// How far a clickable card lifts (in logical pixels) on hover.
  static const double hoverLift = 2;

  /// Scale applied while a pressable element is held down.
  static const double pressedScale = 0.98;

  /// Scale applied to a hovered, clickable card.
  static const double hoverScale = 1.008;

  /// True when the user asked the operating system to remove animations.
  ///
  /// Read through [MediaQuery] so a change in system settings is picked up on
  /// the next frame without any app restart.
  static bool prefersReducedMotion(BuildContext context) {
    final mq = MediaQuery.maybeOf(context);
    if (mq == null) return false;
    return mq.disableAnimations;
  }

  /// The duration to actually use: zero when animations are disabled.
  static Duration resolve(BuildContext context, [Duration duration = base]) =>
      prefersReducedMotion(context) ? Duration.zero : duration;
}
