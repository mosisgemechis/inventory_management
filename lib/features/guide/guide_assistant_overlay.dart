import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';
import 'guide_controller.dart';

/// A plain, non-interactive help card.
///
/// Interactivity is switched off for now: this widget never highlights a
/// control, never tracks taps, never re-opens itself when a button is pressed,
/// and never dims or blocks the app. It shows one card, and only after the user
/// opens Help and picks a topic.
class GuideAssistantOverlay extends StatefulWidget {
  const GuideAssistantOverlay({
    super.key,
    required this.section,
    this.controller,
  });

  /// Current sidebar section label. Kept for the host's convenience.
  final String Function() section;

  /// Overridable for tests; production uses the single shared controller.
  final GuideController? controller;

  @override
  State<GuideAssistantOverlay> createState() => _GuideAssistantOverlayState();
}

class _GuideAssistantOverlayState extends State<GuideAssistantOverlay> {
  late GuideController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? GuideController.instance;
    _controller.addListener(_onGuideChanged);
  }

  @override
  void didUpdateWidget(covariant GuideAssistantOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.controller ?? GuideController.instance;
    if (!identical(next, _controller)) {
      _controller.removeListener(_onGuideChanged);
      _controller = next;
      _controller.addListener(_onGuideChanged);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onGuideChanged);
    super.dispose();
  }

  void _onGuideChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final message = _controller.current;
    if (message == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final width = math.min(360.0, math.max(240.0, media.size.width - 24));
    // Keep clear of the phone bottom bar so the card never covers navigation.
    final narrow = media.size.width < 900;
    final bottomInset = media.padding.bottom + (narrow ? 84 : 16);
    final cardColor = isDark ? const Color(0xFF1B2434) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF2C3A4F) : const Color(0xFFE2E8F0);
    final titleColor =
        isDark ? AppColors.textPrimary : const Color(0xFF0F172A);
    final bodyColor =
        isDark ? const Color(0xFFB6C2D2) : const Color(0xFF475569);

    return Stack(
      // Only the card's own rectangle is interactive; the rest of the screen
      // stays completely free for the app underneath.
      children: [
        Positioned(
          right: 12,
          bottom: bottomInset,
          width: width,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const ValueKey('guide.panel'),
              constraints: BoxConstraints(maxHeight: media.size.height * 0.62),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.18),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                    decoration: BoxDecoration(
                      color: AppColors.secondary.withValues(alpha: 0.08),
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(13)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.menu_book_rounded,
                            size: 14, color: AppColors.secondary),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'HOW TO',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.secondary,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('guide.close'),
                          onPressed: _controller.dismiss,
                          tooltip: 'Close',
                          icon: Icon(Icons.close_rounded,
                              size: 15, color: bodyColor),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 28, minHeight: 28),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            message.title,
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                              color: titleColor,
                              letterSpacing: -0.15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            message.body,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: bodyColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
