import 'package:flutter/material.dart';

/// A blocking loading indicator shown above the whole app.
///
/// This is an [OverlayEntry] rather than a dialog route on purpose: hiding it
/// removes exactly the entry that was inserted, so it can never pop the page or
/// dialog beneath it (which previously left Android on a blank black screen
/// when checkout finished).
class LoadingOverlay {
  static OverlayEntry? _entry;

  static bool get isVisible => _entry != null;

  static void show(BuildContext context) {
    if (_entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = OverlayEntry(builder: (_) => const _LoadingOverlayView());
    _entry = entry;
    overlay.insert(entry);
  }

  static void hide(BuildContext context) {
    final entry = _entry;
    _entry = null;
    if (entry == null) return;
    try {
      entry.remove();
    } catch (e) {
      debugPrint('LoadingOverlay hide error: $e');
    }
    try {
      entry.dispose();
    } catch (_) {
      // Already disposed by the framework.
    }
  }
}

class _LoadingOverlayView extends StatelessWidget {
  const _LoadingOverlayView();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const ModalBarrier(dismissible: false, color: Colors.black26),
        Center(
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B).withOpacity(0.8),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white10),
            ),
            child: const CircularProgressIndicator(color: Colors.blueAccent),
          ),
        ),
      ],
    );
  }
}
