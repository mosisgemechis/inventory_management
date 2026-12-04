import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';

import '../constants/colors.dart';
import '../theme/app_motion.dart';

/// Minimum interactive size recommended by WCAG 2.2 (2.5.8) and Material.
const double kMinTouchTarget = 48;

/// How long the pointer must rest on a control before its explanation shows.
///
/// Long enough that sweeping the pointer across a toolbar does not fire a
/// stream of tooltips, short enough that a user who pauses still discovers it.
const Duration kTooltipWait = Duration(milliseconds: 1500);

/// Reusable micro-interaction widgets.
///
/// These exist so hover, press, focus, tooltip and semantics behaviour is
/// defined once and behaves the same on every screen instead of each screen
/// rolling its own animation.

/// Gently scales its child while the pointer is held down.
///
/// Uses [Listener] rather than a gesture detector so it never competes with the
/// real tap target underneath it.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.scale = AppMotion.pressedScale,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: AppMotion.resolve(context, AppMotion.fast),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Lifts and slightly enlarges a surface while hovered on desktop.
///
/// Does nothing on touch devices (no mouse, no hover state).
class HoverLift extends StatefulWidget {
  const HoverLift({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = AppMotion.hoverScale,
  });

  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: widget.enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: widget.enabled ? (_) => setState(() => _hovered = false) : null,
      child: AnimatedScale(
        scale: _hovered && widget.enabled ? widget.scale : 1,
        duration: AppMotion.resolve(context, AppMotion.base),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// A clickable card that communicates its interactivity.
///
/// Handles, in one place:
/// * hover highlight + slight lift on desktop,
/// * press feedback,
/// * a clearly visible keyboard focus ring,
/// * Enter/Space activation (via [InkWell]),
/// * a contextual tooltip,
/// * an optional screen-reader label that does not duplicate the child text,
/// * and a 48x48 minimum target.
class InteractiveCard extends StatefulWidget {
  const InteractiveCard({
    super.key,
    required this.child,
    this.onTap,
    this.tooltip,
    this.semanticLabel,
    this.padding = EdgeInsets.zero,
    this.borderRadius = 20,
    this.color,
    this.borderColor,
    this.isSelected = false,
    this.enabled = true,
    this.liftOnHover = true,
    this.focusBorderColor,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Explains the action. Use a sentence, not the button label.
  final String? tooltip;

  /// Screen-reader label. Only set it when the child's own text is not enough.
  final String? semanticLabel;

  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;
  final Color? borderColor;
  final bool isSelected;
  final bool enabled;
  final bool liftOnHover;
  final Color? focusBorderColor;

  @override
  State<InteractiveCard> createState() => _InteractiveCardState();
}

class _InteractiveCardState extends State<InteractiveCard> {
  bool _hovered = false;
  bool _focused = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(widget.borderRadius);
    final accent = widget.focusBorderColor ?? scheme.primary;

    final baseColor = widget.color ?? scheme.surface;
    final resolvedColor = !_interactive
        ? baseColor
        : widget.isSelected
            ? Color.alphaBlend(accent.withValues(alpha: 0.12), baseColor)
            : _hovered
                ? Color.alphaBlend(
                    scheme.onSurface.withValues(alpha: 0.05), baseColor)
                : baseColor;

    BorderSide borderSide() {
      if (_focused && _interactive) {
        return BorderSide(color: accent, width: 2);
      }
      if (widget.isSelected) {
        return BorderSide(color: accent.withValues(alpha: 0.55), width: 1);
      }
      if (_hovered && _interactive) {
        return BorderSide(color: accent.withValues(alpha: 0.35), width: 1);
      }
      final provided = widget.borderColor;
      return BorderSide(
        color: provided ?? theme.dividerColor.withValues(alpha: 0.7),
        width: 1,
      );
    }

    Widget surface = AnimatedContainer(
      duration: AppMotion.resolve(context, AppMotion.fast),
      curve: Curves.easeOut,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: resolvedColor,
        borderRadius: radius,
        border: Border.fromBorderSide(borderSide()),
        boxShadow: _hovered && _interactive
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.10),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: widget.child,
    );

    surface = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: _interactive ? widget.onTap : null,
        borderRadius: radius,
        canRequestFocus: _interactive,
        autofocus: false,
        mouseCursor:
            _interactive ? SystemMouseCursors.click : MouseCursor.defer,
        hoverColor: scheme.onSurface.withValues(alpha: 0.04),
        focusColor: accent.withValues(alpha: 0.18),
        onHover: _interactive
            ? (value) {
                if (_hovered != value) setState(() => _hovered = value);
              }
            : null,
        onFocusChange: _interactive
            ? (value) {
                if (_focused != value) setState(() => _focused = value);
              }
            : null,
        child: surface,
      ),
    );

    if (widget.liftOnHover && _interactive) {
      surface = AnimatedSlide(
        offset: _hovered ? const Offset(0, -0.012) : Offset.zero,
        duration: AppMotion.resolve(context, AppMotion.base),
        curve: Curves.easeOutCubic,
        child: surface,
      );
    }

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      surface = Tooltip(
        message: widget.tooltip!,
        waitDuration: kTooltipWait,
        child: surface,
      );
    }

    if (widget.semanticLabel != null && widget.semanticLabel!.isNotEmpty) {
      surface = Semantics(
        container: true,
        button: _interactive,
        selected: widget.isSelected ? true : null,
        label: widget.semanticLabel,
        excludeSemantics: true,
        child: surface,
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinTouchTarget),
      child: surface,
    );
  }
}

/// Icon-only button with a real tooltip, generous hit area and a screen-reader
/// label that is announced once (via the tooltip), not twice.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.color,
    this.iconSize = 20,
    this.isDestructive = false,
    this.badge,
  });

  final IconData icon;

  /// Sentence describing the action, e.g. "Permanently delete this item."
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double iconSize;
  final bool isDestructive;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = onPressed == null
        ? scheme.onSurface.withValues(alpha: 0.35)
        : isDestructive
            ? (Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFFF87171)
                : AppColors.danger)
            : (color ?? scheme.onSurfaceVariant);

    final button = IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      iconSize: iconSize,
      style: IconButton.styleFrom(
        foregroundColor: tint,
        minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
        padding: const EdgeInsets.all(12),
        visualDensity: VisualDensity.standard,
        highlightColor: tint.withValues(alpha: 0.16),
      ),
      icon: Icon(icon),
    );

    return badge == null ? button : Badge(label: badge, child: button);
  }
}

/// Wraps a non-button icon (e.g. a table cell glyph) so screen readers get a
/// description instead of an unlabelled image.
class DescriptiveIcon extends StatelessWidget {
  const DescriptiveIcon(
    this.icon, {
    super.key,
    required this.semanticLabel,
    this.color,
    this.size = 20,
  });

  final IconData icon;
  final String semanticLabel;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: Icon(icon, color: color, size: size)),
    );
  }
}

/// Announces a validation error to assistive technology.
///
/// Visual feedback alone (a red border) is not an accessible error: TalkBack
/// and Narrator need the message spoken. Call this next to the inline error
/// text so both channels fire.
void announceFormError(BuildContext context, String message) {
  if (message.isEmpty) return;
  SemanticsService.announce(message, Directionality.of(context));
}
