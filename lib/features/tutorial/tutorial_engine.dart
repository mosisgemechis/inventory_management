import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/constants/colors.dart';

/// Lightweight event bus so dialogs, menus, and buttons anywhere in the widget
/// tree can notify the active [TutorialController] without threading callbacks.
class TutorialBridge {
  TutorialBridge._();

  static final Set<ValueChanged<String>> _listeners = {};

  static void addListener(ValueChanged<String> listener) =>
      _listeners.add(listener);

  static void removeListener(ValueChanged<String> listener) =>
      _listeners.remove(listener);

  static void emit(String event) {
    for (final listener in List<ValueChanged<String>>.from(_listeners)) {
      listener(event);
    }
  }
}

/// How a tutorial step finishes.
enum TutorialAdvance {
  /// Advances by itself when the application reports [TutorialStep.event].
  onEvent,

  /// Advances only when the user presses Continue.
  onContinue,
}

/// One step of an interactive walkthrough.
///
/// A step points at a real control through [targetKey], locks unrelated UI
/// behind the dimmed backdrop while keeping [targetKey] (and [allowedKeys])
/// interactive, and advances either on [event] or explicit Continue.
class TutorialStep {
  const TutorialStep({
    required this.id,
    required this.title,
    required this.body,
    this.targetKey,
    this.allowedKeys = const [],
    this.hint,
    this.event,
    this.openTab,
    this.advance = TutorialAdvance.onEvent,
    this.allowMissingTarget = false,
    this.lockInteraction = false,
    this.center = false,
    this.afterTitle,
    this.afterBody,
  });

  final String id;
  final String title;
  final String body;

  /// `ValueKey` string of the real control this step teaches.
  final String? targetKey;

  /// Additional `ValueKey` strings that remain clickable alongside [targetKey].
  final List<String> allowedKeys;

  final String? hint;

  /// Application event that completes the step, e.g. `tab:inventory`.
  final String? event;

  /// Tab the step belongs to. The dashboard switches to it when the step opens.
  final String? openTab;

  final TutorialAdvance advance;

  /// When true and the control is absent (e.g. an optional cart bar when the
  /// cart is empty), shows the explanation card centered instead of an error.
  final bool allowMissingTarget;

  /// Blocks pointer hits outside the spotlighted target(s) and tutorial card.
  final bool lockInteraction;

  /// Show the card centred without highlighting a single control.
  final bool center;

  /// Explains the result *after* the user performs [event]. The tour holds
  /// here, shows what the action did, and only then offers Continue.
  final String? afterTitle;
  final String? afterBody;
}

/// Holds the flow position and turns application events into progress.
class TutorialController extends ChangeNotifier {
  TutorialController({
    required this.steps,
    required this.onStepChanged,
    required this.onFinished,
    this.onPaused,
    this.moduleId = 'main_tour',
    int startIndex = 0,
  }) : _index = steps.isEmpty ? 0 : startIndex.clamp(0, steps.length - 1);

  final List<TutorialStep> steps;
  final ValueChanged<int> onStepChanged;
  final VoidCallback onFinished;
  final VoidCallback? onPaused;
  final String moduleId;

  int _index;
  bool _active = true;
  bool _showingResult = false;

  TutorialStep get step => steps[_index];
  int get index => _index;
  int get total => steps.length;
  bool get isActive => _active;
  bool get isLast => _index >= steps.length - 1;
  bool get canGoBack => _index > 0;
  bool get isWaiting => step.advance == TutorialAdvance.onEvent;

  /// True while the "what just happened" card for an action is on screen.
  bool get isShowingResult => _showingResult;

  void next() {
    if (!_active) return;
    if (isLast) {
      finish();
      return;
    }
    _index++;
    _changed();
  }

  void back() {
    if (!_active || _index == 0) return;
    _index--;
    _changed();
  }

  /// Skips one step. Skipping the last step finishes the tour.
  void skipStep() {
    if (!_active) return;
    if (isLast) {
      finish();
      return;
    }
    _index++;
    _changed();
  }

  /// The user pressed Continue on a step that cannot detect its action.
  void continueStep() {
    if (!_active) return;
    next();
  }

  /// Only the application can complete a waiting step, and only with the
  /// event the step declared.
  void handleEvent(String event) {
    if (!_active || _showingResult) return;
    // A step may accept several outcomes (export saved or cancelled) so the
    // user is never stranded on a step whose action ended differently.
    final accepted = (step.event ?? '').split('|');
    if (!accepted.contains(event)) return;
    if (step.afterBody != null) {
      // The action really ran: explain its result before moving on.
      _showingResult = true;
      notifyListeners();
      return;
    }
    next();
  }

  /// Dismisses the post-action explanation and continues the tour.
  void closeResult() {
    if (!_active || !_showingResult) return;
    _showingResult = false;
    next();
  }

  void finish() {
    if (!_active) return;
    _active = false;
    notifyListeners();
    onFinished();
  }

  /// Pauses the tour without marking it completed so the user can resume later.
  void pause() {
    if (!_active) return;
    _active = false;
    notifyListeners();
    (onPaused ?? onFinished)();
  }

  void _changed() {
    _showingResult = false;
    notifyListeners();
    onStepChanged(_index);
  }
}

/// Spotlight + interaction-locked backdrop + smart contextual tooltip layered
/// over the running application.
class TutorialOverlay extends StatefulWidget {
  const TutorialOverlay({super.key, required this.controller});

  final TutorialController controller;

  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _overlayKey = GlobalKey();
  Rect? _rect;
  Rect? _fromRect;
  int _rectEpoch = 0;
  List<Rect> _allowedRects = const [];
  List<Rect> _neighbours = const [];
  String? _missingKey;
  Timer? _timer;
  bool _scrolledIntoView = false;
  bool _isScrollingToTarget = false;
  int _missingFrames = 0;
  late final AnimationController _pulseController;

  TutorialController get _controller => widget.controller;
  TutorialStep get _step => _controller.step;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _controller.addListener(_onChanged);
    TutorialBridge.addListener(_onBridgeEvent);
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_isScrollingToTarget) _measure();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _pulseController.dispose();
    TutorialBridge.removeListener(_onBridgeEvent);
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _onBridgeEvent(String event) {
    _controller.handleEvent(event);
  }

  void _onChanged() {
    _scrolledIntoView = false;
    _isScrollingToTarget = false;
    _missingFrames = 0;
    // Remember where the previous highlight was so the next one can move
    // straight to its final position instead of flashing in between.
    _fromRect = _rect;
    if (mounted) {
      setState(() {
        _missingKey = null;
        if (_step.targetKey == null || _step.center) {
          _rect = null;
          _allowedRects = const [];
          _neighbours = const [];
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  bool _isRenderObjectVisible(RenderObject? ro) {
    RenderObject? current = ro;
    while (current != null) {
      if (current is RenderOffstage && current.offstage) return false;
      current = current.parent;
    }
    return true;
  }

  /// Finds the live, visible element for [key] in the widget tree, ignoring
  /// offstage or zero-size elements (e.g. inactive IndexedStack tabs).
  Element? _elementFor(String key) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == ValueKey(key)) {
        final ro = element.renderObject;
        if (ro is RenderBox &&
            ro.attached &&
            ro.hasSize &&
            !ro.size.isEmpty &&
            _isRenderObjectVisible(ro)) {
          found = element;
          return;
        }
      }
      element.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    return found;
  }

  Rect? _rectInOverlay(RenderBox targetBox) {
    if (!targetBox.attached || !targetBox.hasSize || targetBox.size.isEmpty) {
      return null;
    }
    final overlayRo = _overlayKey.currentContext?.findRenderObject();
    if (overlayRo is RenderBox && overlayRo.attached && overlayRo.hasSize) {
      final topLeft =
          overlayRo.globalToLocal(targetBox.localToGlobal(Offset.zero));
      final bottomRight = overlayRo.globalToLocal(
        targetBox.localToGlobal(targetBox.size.bottomRight(Offset.zero)),
      );
      return Rect.fromPoints(topLeft, bottomRight);
    }
    return targetBox.localToGlobal(Offset.zero) & targetBox.size;
  }

  Rect? _rectForKey(String key) {
    final element = _elementFor(key);
    final renderObject = element?.renderObject;
    if (element == null || renderObject is! RenderBox) return null;
    return _rectInOverlay(renderObject);
  }

  Size _overlaySize() {
    final overlayRo = _overlayKey.currentContext?.findRenderObject();
    if (overlayRo is RenderBox && overlayRo.attached && overlayRo.hasSize) {
      return overlayRo.size;
    }
    return MediaQuery.sizeOf(context);
  }

  /// True when the widget is painted at its current position: not offstage and
  /// not inside an inactive [IndexedStack] tab. A plain tree search finds
  /// controls of tabs that are not on screen, which made the tour point at
  /// invisible widgets and report a missing target on the visible tab.
  bool _isPainted(RenderObject box) {
    // Offstage subtrees are already rejected by _elementFor; the remaining
    // ambiguity is IndexedStack, which lays out every tab.
    RenderObject? current = box.parent;
    while (current != null) {
      if (current is RenderIndexedStack) {
        final activeIndex = current.index ?? 0;
        RenderObject? activeChild;
        var i = 0;
        current.visitChildren((child) {
          if (i == activeIndex) activeChild = child;
          i++;
        });
        RenderObject? walker = box;
        while (walker != null && !identical(walker, current)) {
          if (identical(walker, activeChild)) break;
          walker = walker.parent;
        }
        if (walker == null || identical(walker, current)) {
          return false; // It belongs to a tab that is not the visible one.
        }
      }
      current = current.parent;
    }
    return true;
  }

  /// Rects of every painted interactive control on this screen. The card is
  /// placed where it covers none of them, so it can never hide the control it
  /// explains, the tab bar, the notification bell or a dialog's own buttons.
  List<Rect> _controlRects(Rect target) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final size = _overlaySize();
    final rects = <Rect>[];

    void visit(Element element) {
      if (rects.length >= 200) return;
      final ro = element.renderObject;
      if (ro is! RenderBox ||
          !ro.attached ||
          !ro.hasSize ||
          ro.size.isEmpty) {
        element.visitChildElements(visit);
        return;
      }
      if (!_isRenderObjectVisible(ro) || !_isPainted(ro)) return;
      final widget = element.widget;
      final isControl = widget is ButtonStyleButton ||
          widget is IconButton ||
          widget is InkWell ||
          widget is ListTile ||
          widget is TextField ||
          widget is Switch ||
          widget is Checkbox ||
          widget is Radio ||
          widget is Tab ||
          widget is NavigationBar ||
          widget is AppBar;
      if (isControl) {
        final r = _rectInOverlay(ro);
        if (r != null &&
            r.width > 4 &&
            r.height > 4 &&
            r.width * r.height < size.width * size.height * 0.45 &&
            !r.inflate(4).contains(target.center)) {
          rects.add(r);
        }
        if (widget is ButtonStyleButton || widget is IconButton) return;
      }
      element.visitChildElements(visit);
    }

    visit(root);
    return rects;
  }

  /// The visible panel of the dialog the target lives in, if any. The Dialog
  /// element itself is full-screen, so the largest non-full-screen descendant
  /// box is used instead.
  Rect? _dialogPanelRect(Element target) {
    Element? dialog;
    target.visitAncestorElements((ancestor) {
      if (ancestor.widget is Dialog) {
        dialog = ancestor;
        return false;
      }
      return true;
    });
    if (dialog == null) return null;
    final size = _overlaySize();
    Rect? panel;
    void scan(Element element, int depth) {
      if (depth > 4) return;
      final ro = element.renderObject;
      if (ro is RenderBox && ro.hasSize && !ro.size.isEmpty) {
        final r = _rectInOverlay(ro);
        if (r != null &&
            r.width > 140 &&
            r.height > 100 &&
            r.width * r.height < size.width * size.height * 0.92) {
          final area = r.width * r.height;
          if (panel == null || area > panel!.width * panel!.height) panel = r;
        }
      }
      element.visitChildElements((child) => scan(child, depth + 1));
    }

    dialog!.visitChildElements((child) => scan(child, 0));
    return panel;
  }

  void _scrollTo(Element element) {
    _scrolledIntoView = true;
    _isScrollingToTarget = true;
    unawaited(
      Scrollable.ensureVisible(
        element,
        alignment: 0.35,
        duration: const Duration(milliseconds: 220),
      ).catchError((Object _) {}).whenComplete(() {
        _isScrollingToTarget = false;
        if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        }
      }),
    );
  }

  void _measure() {
    if (!mounted || _isScrollingToTarget) return;
    final key = _step.targetKey;
    if (key == null || _step.center) {
      if (_rect != null ||
          _missingKey != null ||
          _allowedRects.isNotEmpty ||
          _neighbours.isNotEmpty) {
        setState(() {
          _rect = null;
          _allowedRects = const [];
          _neighbours = const [];
          _missingKey = null;
        });
      }
      return;
    }

    final element = _elementFor(key);
    final renderObject = element?.renderObject;
    final size = _overlaySize();
    final rect = renderObject is RenderBox ? _rectInOverlay(renderObject) : null;
    final usable = element != null &&
        renderObject is RenderBox &&
        rect != null &&
        rect.width > 0 &&
        rect.height > 0 &&
        _isPainted(renderObject);

    if (!usable) {
      _missingFrames++;
      if (element != null && !_scrolledIntoView) {
        _scrollTo(element);
        return;
      }
      // Let a route/dialog transition settle before declaring the control gone.
      if (_missingFrames < 3) return;
      if (_step.allowMissingTarget) {
        if (_rect != null ||
            _missingKey != null ||
            _allowedRects.isNotEmpty ||
            _neighbours.isNotEmpty) {
          setState(() {
            _rect = null;
            _allowedRects = const [];
            _neighbours = const [];
            _missingKey = null;
          });
        }
        return;
      }
      if (_missingKey != key || _rect != null) {
        setState(() {
          _rect = null;
          _allowedRects = const [];
          _neighbours = const [];
          _missingKey = key;
        });
      }
      return;
    }

    _missingFrames = 0;

    final fullyVisible = rect.top >= 8 &&
        rect.bottom <= size.height - 8 &&
        rect.left >= 0 &&
        rect.right <= size.width;
    if (!fullyVisible && !_scrolledIntoView) {
      _scrollTo(element);
      return;
    }

    final extraRects = <Rect>[];
    for (final k in _step.allowedKeys) {
      final r = _rectForKey(k);
      if (r != null) extraRects.add(r);
    }
    // Every painted control on screen is an obstacle, so the card is placed
    // where it covers none of them (tabs, bell, dialog actions, form fields).
    final neighbours = <Rect>[
      ..._controlRects(rect),
      // A wizard or form inside a dialog is content, not a control: keep the
      // card outside the dialog so its review section stays readable.
      if (_dialogPanelRect(element) case final panel?) panel,
    ];

    if (!_rectClose(_rect, rect) ||
        _missingKey != null ||
        !_rectsEqual(_allowedRects, extraRects)) {
      _fromRect = _rect;
      _rectEpoch++;
      setState(() {
        _rect = rect;
        _allowedRects = extraRects;
        _neighbours = neighbours;
        _missingKey = null;
      });
    } else if (neighbours.length != _neighbours.length) {
      setState(() => _neighbours = neighbours);
    }
  }

  bool _rectClose(Rect? a, Rect? b) {
    if (a == null || b == null) return a == b;
    return (a.left - b.left).abs() < 0.5 &&
        (a.top - b.top).abs() < 0.5 &&
        (a.right - b.right).abs() < 0.5 &&
        (a.bottom - b.bottom).abs() < 0.5;
  }

  bool _rectsEqual(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_rectClose(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final screen = MediaQuery.sizeOf(context);
    final resultMode = _controller.isShowingResult;
    // In result mode the rect is still used to keep the explanation clear of
    // the control that was pressed and the dialog it opened.
    final targetRect = _step.center ? null : _rect;
    final missing = _step.targetKey != null &&
        !_step.allowMissingTarget &&
        _missingKey != null;
    final cardWidth = math.min(350.0, screen.width - 24);
    final dimAlpha = isDark ? 0.90 : 0.80;

    // Locking always uses the resolved rect, never the animating one, so a
    // control can never be clickable at an old position.
    final holeRects = <Rect>[
      if (targetRect != null) targetRect.inflate(8),
      for (final r in _allowedRects) r.inflate(6),
    ];

    Widget buildBackdrop(Rect? paintedRect) {
      final painter = AnimatedBuilder(
        animation: _pulseController,
        builder: (_, __) => CustomPaint(
          painter: _SpotlightPainter(
            rect: paintedRect,
            extraRects: _allowedRects,
            // Unlocked steps only outline the control: the page under the
            // tour is never dimmed, because the user has to read it.
            dim: Colors.black
                .withValues(alpha: _step.lockInteraction ? dimAlpha : 0.0),
            accent: AppColors.secondary,
            pulse: reduceMotion ? 0.0 : _pulseController.value,
          ),
        ),
      );
      return _step.lockInteraction
          ? _SpotlightBarrier(holeRects: holeRects, child: painter)
          : IgnorePointer(child: painter);
    }

    final children = <Widget>[
      Positioned.fill(
        // The "what just happened" card never dims or locks the page: it
        // explains a dialog or screen the user just opened, and that screen
        // must stay fully visible and usable.
        child: resultMode
            ? const SizedBox.shrink()
            : targetRect == null
                ? buildBackdrop(null)
                : TweenAnimationBuilder<Rect?>(
                key: ValueKey<int>(_rectEpoch),
                tween: RectTween(
                  begin: _fromRect ?? targetRect,
                  end: targetRect,
                ),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                    builder: (_, animatedRect, __) =>
                        buildBackdrop(animatedRect),
                  ),
      ),
    ];

    final rawCard = resultMode
        ? _buildResultCard(context, isDark, cardWidth)
        : _buildCard(context, isDark, missing, cardWidth);
    final card = AnimatedSwitcher(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey<String>('${_controller.index}_$resultMode'),
        child: rawCard,
      ),
    );

    if (resultMode) {
      if (targetRect == null) {
        children.add(
          Positioned.fill(
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(width: cardWidth, child: card),
                ),
              ),
            ),
          ),
        );
      } else {
        children.add(
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _SmartTooltipLayoutDelegate(
                target: targetRect,
                allowedRects: const [],
                neighbours: _neighbours,
                topInset: MediaQuery.paddingOf(context).top + 56,
                bottomInset: MediaQuery.paddingOf(context).bottom + 8,
              ),
              child: SizedBox(width: cardWidth, child: card),
            ),
          ),
        );
      }
    } else if (targetRect == null) {
      children.add(
        Positioned.fill(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(width: cardWidth, child: card),
            ),
          ),
        ),
      );
    } else {
      children.add(
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _SmartTooltipLayoutDelegate(
              target: targetRect,
              allowedRects: _allowedRects,
              neighbours: _neighbours,
              topInset: MediaQuery.paddingOf(context).top + 56,
              bottomInset: MediaQuery.paddingOf(context).bottom + 8,
            ),
            child: SizedBox(width: cardWidth, child: card),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Stack(key: _overlayKey, children: children),
    );
  }

  /// Shown right after the user performs the taught action: what it did, in
  /// the application's own terms, before the tour moves on.
  Widget _buildResultCard(BuildContext context, bool isDark, double width) {
    final titleColor = isDark ? AppColors.textPrimary : const Color(0xFF0F172A);
    final bodyColor = isDark ? const Color(0xFFB6C2D2) : const Color(0xFF475569);
    final cardColor = isDark ? const Color(0xFF1B2434) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2C3A4F) : const Color(0xFFE2E8F0);
    final step = _step;

    return Container(
      key: const ValueKey('tutorial.card'),
      width: width,
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.68),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.28),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    size: 18, color: AppColors.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Step ${_controller.index + 1} of ${_controller.total} · done',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.success,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _controller.finish,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: bodyColor,
                  ),
                  child: const Text(
                    'Skip tour',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              step.afterTitle ?? 'What just happened',
              style: TextStyle(
                fontSize: 17.5,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              step.afterBody!,
              style: TextStyle(fontSize: 13.5, height: 1.42, color: bodyColor),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Spacer(),
                FilledButton(
                  onPressed: _controller.closeResult,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    minimumSize: const Size(96, 42),
                  ),
                  child: Text(_controller.isLast ? 'Finish' : 'Continue'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    bool isDark,
    bool missing,
    double width,
  ) {
    final titleColor = isDark ? AppColors.textPrimary : const Color(0xFF0F172A);
    final bodyColor = isDark ? const Color(0xFFB6C2D2) : const Color(0xFF475569);
    final cardColor = isDark ? const Color(0xFF1B2434) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2C3A4F) : const Color(0xFFE2E8F0);
    final step = _step;

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.tab): NextFocusIntent(),
          SingleActivator(LogicalKeyboardKey.tab, shift: true):
              PreviousFocusIntent(),
        },
        child: CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _controller.pause,
        if (!_controller.isWaiting)
          const SingleActivator(LogicalKeyboardKey.enter): _controller.next,
      },
      child: Focus(
          autofocus: true,
        child: Material(
          color: Colors.transparent,
          child: Container(
            key: const ValueKey('tutorial.card'),
            width: width,
            constraints:
                BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.68),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.28),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Step ${_controller.index + 1} of ${_controller.total}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.secondary,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _controller.finish,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(40, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          foregroundColor: bodyColor,
                        ),
                        child: const Text(
                          'Skip tour',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        onPressed: _controller.pause,
                        tooltip: 'Pause & exit',
                        icon: Icon(Icons.close_rounded, size: 18, color: bodyColor),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (_controller.index + 1) / math.max(1, _controller.total),
                      minHeight: 3,
                      backgroundColor: borderColor.withValues(alpha: 0.45),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.secondary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    missing ? 'Not on this screen' : step.title,
                    style: TextStyle(
                      fontSize: 17.5,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                      color: titleColor,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    missing
                        ? 'The control this step needs is not visible right now. Open the page or dialog it belongs to, then retry.'
                        : step.body,
                    style: TextStyle(fontSize: 13.5, height: 1.42, color: bodyColor),
                  ),
                  if (!missing && step.hint != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.touch_app_outlined,
                            size: 16,
                            color: AppColors.secondary.withValues(alpha: 0.9)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            step.hint!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              fontWeight: FontWeight.w500,
                              color: AppColors.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (_controller.canGoBack) ...[
                        TextButton(
                          onPressed: _controller.back,
                          style: TextButton.styleFrom(
                            foregroundColor: bodyColor,
                            minimumSize: const Size(56, 40),
                          ),
                          child: const Text('Back'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (missing) ...[
                              FilledButton(
                                onPressed: _measure,
                                child: const Text('Retry'),
                              ),
                              TextButton(
                                onPressed: _controller.skipStep,
                                child: const Text('Skip step'),
                              ),
                            ] else if (_controller.isWaiting) ...[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.secondary
                                          .withValues(alpha: 0.8),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Waiting for you…',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              if (_step.targetKey != null &&
                                  _step.allowMissingTarget &&
                                  _rect == null)
                                TextButton(
                                  onPressed: _controller.skipStep,
                                  child: const Text('Skip step'),
                                ),
                            ] else
                              FilledButton(
                                onPressed: _controller.next,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.secondary,
                                  minimumSize: const Size(96, 42),
                                ),
                                child: Text(
                                    _controller.isLast ? 'Finish' : 'Continue'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
        ),
      ),
    );
  }
}

/// Absorbs pointer events everywhere outside [holeRects], locking unrelated
/// application controls while letting touches pass straight through to the
/// highlighted target(s).
class _SpotlightBarrier extends SingleChildRenderObjectWidget {
  const _SpotlightBarrier({
    required this.holeRects,
    required super.child,
  });

  final List<Rect> holeRects;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSpotlightBarrier(holeRects);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSpotlightBarrier renderObject,
  ) {
    renderObject.holeRects = holeRects;
  }
}

class _RenderSpotlightBarrier extends RenderProxyBox {
  _RenderSpotlightBarrier(this.holeRects);

  List<Rect> holeRects;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    for (final hole in holeRects) {
      if (hole.contains(position)) {
        return false; // Let the pointer reach the highlighted control.
      }
    }
    if (size.contains(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true; // Block clicks outside the spotlight.
    }
    return false;
  }
}

/// Dims everything except the active control(s) and outlines the spotlight.
class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({
    required this.rect,
    required this.extraRects,
    required this.dim,
    required this.accent,
    required this.pulse,
  });

  final Rect? rect;
  final List<Rect> extraRects;
  final Color dim;
  final Color accent;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final target = rect;
    if (target == null) {
      canvas.drawPath(full, Paint()..color = dim);
      return;
    }
    final hole = RRect.fromRectAndRadius(
      target.inflate(8 + (pulse * 2.5)),
      const Radius.circular(14),
    );
    var cutout = Path()..addRRect(hole);
    for (final extra in extraRects) {
      cutout = Path.combine(
        PathOperation.union,
        cutout,
        Path()
          ..addRRect(
            RRect.fromRectAndRadius(extra.inflate(6), const Radius.circular(10)),
          ),
      );
    }
    final path = Path.combine(PathOperation.difference, full, cutout);
    canvas.drawPath(path, Paint()..color = dim);
    canvas.drawRRect(
      hole,
      Paint()
        ..color = accent.withValues(alpha: 0.85 + (pulse * 0.15))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8 + (pulse * 0.8),
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) =>
      oldDelegate.rect != rect ||
      oldDelegate.dim != dim ||
      oldDelegate.pulse != pulse ||
      oldDelegate.extraRects.length != extraRects.length;
}

/// Places the tutorial card using its actual measured [childSize] so it never
/// overlaps the spotlighted target or clips outside the viewport.
class _SmartTooltipLayoutDelegate extends SingleChildLayoutDelegate {
  _SmartTooltipLayoutDelegate({
    required this.target,
    required this.allowedRects,
    this.neighbours = const [],
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final Rect target;
  final List<Rect> allowedRects;
  final List<Rect> neighbours;
  final double topInset;
  final double bottomInset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.min(350.0, math.max(0.0, constraints.maxWidth - 24)),
      maxHeight: math.max(0.0, constraints.maxHeight * 0.68),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const margin = 12.0;
    const gap = 14.0;
    final maxX = math.max(margin, size.width - childSize.width - margin);
    final maxY =
        math.max(margin, size.height - childSize.height - bottomInset);
    final minY = math.min(math.max(margin, topInset), maxY);

    double clampY(double v) => v.clamp(minY, maxY).toDouble();

    final avoid = <Rect>[
      target.inflate(10),
      for (final r in allowedRects) r.inflate(8),
      for (final r in neighbours) r.inflate(4),
    ];

    final left = Offset(
      (target.left - gap - childSize.width).clamp(margin, maxX).toDouble(),
      target.top.clamp(minY, maxY).toDouble(),
    );
    final right = Offset(
      (target.right + gap).clamp(margin, maxX).toDouble(),
      target.top.clamp(minY, maxY).toDouble(),
    );
    final below = Offset(
      (target.center.dx - childSize.width / 2).clamp(margin, maxX).toDouble(),
      clampY(target.bottom + gap),
    );
    final above = Offset(
      (target.center.dx - childSize.width / 2).clamp(margin, maxX).toDouble(),
      clampY(target.top - gap - childSize.height),
    );

    final spaceLeft = target.left - margin;
    final spaceRight = size.width - target.right - margin;

    final List<Offset> candidates;
    if (spaceRight < 140) {
      candidates = [left, below, above, right];
    } else if (spaceLeft < 140) {
      candidates = [right, below, above, left];
    } else {
      candidates = [below, above, right, left];
    }

    double overlapArea(Offset pos) {
      final cardRect = pos & childSize;
      double total = 0;
      for (final r in avoid) {
        final inter = cardRect.intersect(r);
        if (inter.width > 0 && inter.height > 0) {
          total += inter.width * inter.height;
        }
      }
      return total;
    }

    Offset best = candidates.first;
    double bestOverlap = double.infinity;
    for (final c in candidates) {
      final area = overlapArea(c);
      if (area == 0.0) return c;
      if (area < bestOverlap) {
        bestOverlap = area;
        best = c;
      }
    }
    return best;
  }

  @override
  bool shouldRelayout(covariant _SmartTooltipLayoutDelegate oldDelegate) =>
      oldDelegate.target != target ||
      oldDelegate.topInset != topInset ||
      oldDelegate.bottomInset != bottomInset ||
      !listEquals(oldDelegate.allowedRects, allowedRects) ||
      !listEquals(oldDelegate.neighbours, neighbours);
}
