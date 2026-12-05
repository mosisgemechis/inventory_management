import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/constants/colors.dart';
import 'control_explanations.dart';
import 'tutorial_engine.dart';

/// What the user just pressed, described in the app's own words.
class GuideTip {
  const GuideTip({
    required this.title,
    required this.section,
    required this.what,
    required this.when,
    required this.impact,
    required this.anchor,
    this.destructive = false,
    this.known = true,
  });

  final String title;
  final String section;
  final String what;
  final String when;
  final String impact;
  final Rect anchor;
  final bool destructive;

  /// True when the text comes from the curated registry rather than inferred
  /// from the control's label, so the card can say so.
  final bool known;
}

/// Explains any control the user presses, without dimming or blocking the app.
/// It follows the user's route instead of a fixed script: whatever they tap is
/// what gets explained, next to the control that was tapped.
class LearningGuideOverlay extends StatefulWidget {
  const LearningGuideOverlay({
    super.key,
    required this.section,
    this.controller,
  });

  /// Current sidebar section label, so inferred explanations can say where the
  /// user is ("Inventory", "Point of Sale", ...).
  final String Function() section;

  /// Running step-by-step guide, if any, so the card can point back to it.
  final TutorialController? controller;

  @override
  State<LearningGuideOverlay> createState() => _LearningGuideOverlayState();
}

class _LearningGuideOverlayState extends State<LearningGuideOverlay> {
  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();

  GuideTip? _tip;
  List<Rect> _obstacles = const [];
  Offset? _downAt;
  bool _resolving = false;

  @override
  void initState() {
    super.initState();
    // A global pointer route sees taps in the page *and* in dialogs and menus,
    // which live in overlay routes the page cannot listen to.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    super.dispose();
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      if (_insideCard(event.position)) return;
      _downAt = event.position;
      if (_tip != null && mounted) setState(() => _tip = null);
      return;
    }
    if (event is PointerUpEvent) {
      final down = _downAt;
      _downAt = null;
      if (down == null) return;
      if ((event.position - down).distance > 14) return; // a drag, not a tap
      if (_insideCard(event.position)) return;
      // Let the tap's own handler open its dialog/menu first.
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted) _resolve(event.position);
      });
    }
  }

  bool _insideCard(Offset globalPosition) {
    final ctx = _cardKey.currentContext;
    final ro = ctx?.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
    return (ro.localToGlobal(Offset.zero) & ro.size).contains(globalPosition);
  }

  Size _rootSize() {
    final ro = _rootKey.currentContext?.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) return ro.size;
    return MediaQuery.sizeOf(context);
  }

  Rect _toRoot(RenderBox box) {
    final rootRo = _rootKey.currentContext?.findRenderObject();
    if (rootRo is RenderBox && rootRo.attached && rootRo.hasSize) {
      return Rect.fromPoints(
        rootRo.globalToLocal(box.localToGlobal(Offset.zero)),
        rootRo.globalToLocal(box.localToGlobal(box.size.bottomRight(Offset.zero))),
      );
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }

  static bool _isVisible(RenderObject? ro) {
    if (ro == null) return false;
    RenderObject? current = ro;
    while (current != null) {
      if (current is RenderOffstage && current.offstage) return false;
      if (current is RenderIndexedStack) {
        final activeIndex = current.index ?? 0;
        RenderObject? activeChild;
        var i = 0;
        current.visitChildren((child) {
          if (i == activeIndex) activeChild = child;
          i++;
        });
        RenderObject? walker = ro;
        while (walker != null && !identical(walker, current)) {
          if (identical(walker, activeChild)) break;
          walker = walker.parent;
        }
        if (walker == null || identical(walker, current)) return false;
      }
      current = current.parent;
    }
    return true;
  }

  /// Finds the control under [globalPosition] and the text that labels it.
  GuideTip? _hitAt(Offset globalPosition) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;

    ControlExplanation? registered;
    String? label;
    String? navUid;
    IconData? iconHint;
    bool hitTourCard = false;
    Rect? anchor;
    bool destructiveHint = false;
    String? tooltip;

    void visit(Element element) {
      final ro = element.renderObject;
      if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
        element.visitChildElements(visit);
        return;
      }
      if (!_isVisible(ro)) return;
      final globalRect = ro.localToGlobal(Offset.zero) & ro.size;
      if (!globalRect.inflate(1).contains(globalPosition)) return;

      final widget = element.widget;
      final key = widget.key;
      if (key is ValueKey<String> && key.value == 'tutorial.card') {
        hitTourCard = true;
      }
      if (key is ValueKey<String>) {
        final value = key.value;
        if (value.startsWith('tour.nav.')) {
          navUid = value.substring('tour.nav.'.length);
        } else if (value.startsWith('tour.more.')) {
          navUid = value.substring('tour.more.'.length);
        }
        final found = TutorialExplainRegistry.lookup(value);
        if (found != null) {
          registered = found;
          anchor = _toRoot(ro);
        }
      }

      final isControl = widget is ButtonStyleButton ||
          widget is IconButton ||
          widget is InkWell ||
          widget is ListTile ||
          widget is Switch ||
          widget is Checkbox ||
          widget is Radio ||
          widget is Tab ||
          widget is Chip ||
          widget is GestureDetector ||
          widget is RawGestureDetector;
      if (isControl) {
        final text = _labelOf(element);
        if (text != null && text.trim().isNotEmpty) {
          label = text.trim();
          anchor = _toRoot(ro);
          final lower = text.toLowerCase();
          destructiveHint = lower.contains('delete') ||
              lower.contains('remove') ||
              lower.contains('log out') ||
              lower.contains('logout');
        } else if (anchor == null) {
          anchor = _toRoot(ro);
        }
        if (label == null) iconHint ??= _iconOf(element);
        tooltip ??= _tooltipOf(element);
      }

      element.visitChildElements(visit);
    }

    visit(root);

    // Never explain the tour's own card: its buttons already say what they do.
    if (hitTourCard) return null;

    final section = widget.section();
    final curated = registered;
    if (curated == null && anchor != null && navUid != null) {
      final purpose = TutorialExplainRegistry.tabPurpose[navUid];
      if (purpose != null) {
        return GuideTip(
          title: 'Open ${label ?? navUid}',
          section: 'Navigation',
          what: 'This switches the app to ${label ?? navUid} $purpose.',
          when:
              'Whenever that part of your shop matters — the sidebar and bottom bar are always available.',
          impact:
              'Read-only: changing tab never changes stock, sales or debts, and the tour keeps your place.',
          anchor: anchor!,
          known: true,
        );
      }
    }
    if (curated != null) {
      return GuideTip(
        title: curated.title,
        section: curated.section,
        what: curated.whatItDoes,
        when: curated.whenToUse,
        impact: curated.dataImpact,
        destructive: curated.isDestructive,
        anchor: anchor ?? Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        known: true,
      );
    }

    // Icon-only buttons still get a real explanation from their glyph.
    final name = label ?? tooltip ?? _iconWord(iconHint);
    if (name == null && anchor == null) return null;
    final inferred = _infer(
      label: name ?? 'This control',
      section: section,
      destructiveHint: destructiveHint,
    );
    return GuideTip(
      title: inferred.title,
      section: section,
      what: inferred.whatItDoes,
      when: inferred.whenToUse,
      impact: inferred.dataImpact,
      destructive: inferred.isDestructive,
      anchor: anchor ?? Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
      known: false,
    );
  }

  String? _labelOf(Element element) {
    String? text;
    void scan(Element node, int depth) {
      if (text != null || depth > 6) return;
      final w = node.widget;
      if (w is Text) {
        final data = w.data ?? w.textSpan?.toPlainText();
        if (data != null && data.trim().isNotEmpty) text = data;
        return;
      }
      if (w is RichText) {
        final data = w.text.toPlainText();
        if (data.trim().isNotEmpty) text = data;
        return;
      }
      node.visitChildElements((child) => scan(child, depth + 1));
    }

    element.visitChildElements((child) => scan(child, 0));
    return text;
  }

  IconData? _iconOf(Element element) {
    IconData? icon;
    void scan(Element node, int depth) {
      if (icon != null || depth > 6) return;
      final w = node.widget;
      if (w is Icon && w.icon != null) {
        icon = w.icon;
        return;
      }
      node.visitChildElements((child) => scan(child, depth + 1));
    }

    element.visitChildElements((child) => scan(child, 0));
    return icon;
  }

  /// Turns a common glyph into the verb its button performs.
  String? _iconWord(IconData? icon) {
    if (icon == null) return null;
    if (icon == Icons.add) return 'Add';
    if (icon == Icons.edit || icon == Icons.edit_note) return 'Edit';
    if (icon == Icons.delete || icon == Icons.delete_outline) return 'Delete';
    if (icon == Icons.search) return 'Search';
    if (icon == Icons.filter_list || icon == Icons.filter_alt) return 'Filter';
    if (icon == Icons.download || icon == Icons.file_download) return 'Export';
    if (icon == Icons.print) return 'Print';
    if (icon == Icons.refresh || icon == Icons.sync) return 'Sync';
    if (icon == Icons.close) return 'Close';
    if (icon == Icons.arrow_back) return 'Back';
    if (icon == Icons.camera_alt || icon == Icons.qr_code_scanner) {
      return 'Scan barcode';
    }
    if (icon == Icons.notifications || icon == Icons.notifications_none) {
      return 'Notifications';
    }
    if (icon == Icons.visibility || icon == Icons.visibility_outlined) {
      return 'View';
    }
    if (icon == Icons.more_vert || icon == Icons.more_horiz) return 'More options';
    if (icon == Icons.shopping_cart) return 'Cart';
    if (icon == Icons.payment || icon == Icons.point_of_sale) return 'Pay';
    if (icon == Icons.person_add || icon == Icons.group_add) return 'Add';
    if (icon == Icons.swap_horiz) return 'Transfer';
    return null;
  }

  String? _tooltipOf(Element element) {
    String? message;
    element.visitAncestorElements((ancestor) {
      final w = ancestor.widget;
      if (w is Tooltip && w.message != null && w.message!.trim().isNotEmpty) {
        message = w.message;
        return false;
      }
      return true;
    });
    return message;
  }

  /// Describes a control the curated registry does not know, from the verb in
  /// its label. Every button therefore gets a real explanation of its effect.
  ControlExplanation _infer({
    required String label,
    required String section,
    required bool destructiveHint,
  }) {
    final l = label.toLowerCase();
    bool has(String pattern) => RegExp(pattern).hasMatch(l);

    if (destructiveHint || has(r'\b(delete|remove|clear|reset|discard|logout|log out)\b')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            'Pressing $label removes or ends something in this shop. The app asks for confirmation first, and whatever it removes cannot be recovered afterwards.',
        whenToUse:
            'Only when you really mean to remove it — this is not part of normal selling or stocking.',
        dataImpact:
            'DESTRUCTIVE: removes saved data for this branch/account and syncs the removal to your other devices.',
        isDestructive: true,
      );
    }
    if (has(r'(export|download|pdf|excel|print|share)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label builds a file from what is currently shown on this screen — the same products, sales or totals, respecting the branch and date filter you have selected — and saves it to this device. A banner tells you where it was written.',
        whenToUse:
            'When you need a copy outside the app: printing, bookkeeping, a bank or a tax office.',
        dataImpact:
            'Read-only: exporting never changes stock, sales or debts.',
      );
    }
    if (has(r'\b(save|add|create|confirm|submit|update|apply|done)\b')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            'Pressing $label saves what you have entered on this screen. The change is written to this device first, so it is never lost when the connection drops, then syncs to your other devices.',
        whenToUse: 'Once the details in the form are exactly what you want stored.',
        dataImpact:
            'Creates or updates a record for this branch; it appears in lists and totals immediately after saving.',
      );
    }
    if (has(r'\b(cancel|close|back|dismiss|no|skip)\b')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label closes this screen without saving anything you typed here.',
        whenToUse: 'When you opened the wrong thing or changed your mind.',
        dataImpact: 'No data is written or changed.',
      );
    }
    if (has(r'(search|filter|scan|sort|camera|barcode)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label narrows what is listed on this screen or reads a barcode into the search box. It only changes what you see, not what is stored.',
        whenToUse: 'To find one product or one sale without scrolling the whole list.',
        dataImpact: 'Read-only: nothing in stock, sales or debts changes.',
      );
    }
    if (has(r'(restock|receive|stock in)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label records new units arriving for an existing product, with the cost and (for perishables) the expiry. A tracked batch is created automatically.',
        whenToUse: 'When a supplier delivery or a transfer arrives at your shop.',
        dataImpact:
            'Raises the product quantity and adds a batch; low-stock alerts clear once the new total is above the threshold.',
      );
    }
    if (has(r'(transfer|move)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label moves units from one branch to another, keeping both branches\u2019 stock and batch history accurate.',
        whenToUse: 'When stock is physically moved between your shops or the warehouse.',
        dataImpact:
            'Deducts from the source branch and adds to the destination in the same local transaction.',
      );
    }
    if (has(r'(refund|return)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label returns chosen quantities of a completed sale back into their original batches and adjusts the sale total.',
        whenToUse: 'When a customer brings goods back.',
        dataImpact:
            'Restores stock and reduces recorded revenue and profit for that sale.',
      );
    }
    if (has(r'(sell|checkout|pay|cart|buy)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label adds the item to the current customer order and takes you to payment.',
        whenToUse: 'At the counter while serving a customer.',
        dataImpact:
            'Stock is only deducted when the sale is completed; the cart itself changes nothing.',
      );
    }
    if (has(r'(sync|refresh|retry|reload)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes:
            '$label retries the connection and pushes any queued local changes to the server, or reloads the current data.',
        whenToUse: 'When the sync blinker shows pending changes or you were offline.',
        dataImpact:
            'Sends changes already saved on this device; nothing local is deleted.',
      );
    }
    if (has(r'(profile|account|avatar|menu|more)')) {
      return ControlExplanation(
        id: 'inferred.$label',
        title: label,
        section: section,
        whatItDoes: '$label opens more options related to $section.',
        whenToUse: 'To reach the actions that do not fit on the screen.',
        dataImpact: 'Read-only: opening a menu never changes your shop data.',
      );
    }
    return ControlExplanation(
      id: 'inferred.$label',
      title: label,
      section: section,
      whatItDoes:
          '$label runs that action on the $section screen. Whatever it opens or changes is written to this device first and then synced, and this card stays out of its way so you can keep using it.',
      whenToUse: 'Whenever you need that action while working in $section.',
      dataImpact:
          'Changes only what this action manages; the card is read-only and closes itself when you press elsewhere.',
    );
  }

  void _resolve(Offset globalPosition) {
    if (_resolving) return;
    _resolving = true;
    try {
      final tip = _hitAt(globalPosition);
      if (!mounted) return;
      // Obstacles must be collected outside build: walking the element tree
      // during build is illegal because children are still being updated.
      final obstacles = tip == null ? const <Rect>[] : _obstacleRects();
      setState(() {
        _tip = tip;
        _obstacles = obstacles;
      });
    } finally {
      _resolving = false;
    }
  }

  /// Every painted control, so the card can be placed where nothing is hidden.
  List<Rect> _obstacleRects() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final size = _rootSize();
    final rects = <Rect>[];
    void visit(Element element) {
      if (rects.length >= 260) return;
      final ro = element.renderObject;
      if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
        element.visitChildElements(visit);
        return;
      }
      if (!_isVisible(ro)) return;
      final w = element.widget;
      final isControl = w is ButtonStyleButton ||
          w is IconButton ||
          w is InkWell ||
          w is ListTile ||
          w is TextField ||
          w is Switch ||
          w is Checkbox ||
          w is Tab ||
          w is NavigationBar ||
          w is AppBar ||
          w is Drawer ||
          // Dialog and card panels count as content: the explanation must not
          // sit on the wizard or review section the user just opened.
          w is AlertDialog ||
          w is Card ||
          w is BottomSheet;
      if (isControl) {
        final r = _toRoot(ro);
        final area = r.width * r.height;
        // Ignore page-sized wrappers; keep real controls and bars.
        if (area < size.width * size.height * 0.45 && r.width > 4 && r.height > 4) {
          rects.add(r);
        }
        if (w is ButtonStyleButton || w is IconButton || w is Tab) return;
      }
      element.visitChildElements(visit);
    }

    visit(root);
    return rects;
  }

  @override
  Widget build(BuildContext context) {
    final tip = _tip;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final screen = _rootSize();
    final width = math.min(352.0, screen.width - 24);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        key: _rootKey,
        fit: StackFit.expand,
        children: [
          if (tip != null)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _GuideTipLayout(
                  target: tip.anchor,
                  obstacles: _obstacles,
                  topInset: MediaQuery.paddingOf(context).top + 64,
                ),
                child: SizedBox(
                  key: _cardKey,
                  width: width,
                  child: _buildCard(context, isDark, tip, width),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    bool isDark,
    GuideTip tip,
    double width,
  ) {
    final cardColor = isDark ? const Color(0xFF1B2434) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2C3A4F) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? AppColors.textPrimary : const Color(0xFF0F172A);
    final bodyColor = isDark ? const Color(0xFFB6C2D2) : const Color(0xFF475569);
    final accent = tip.destructive ? AppColors.danger : AppColors.secondary;
    final controller = widget.controller;

    return Container(
      width: width,
      constraints: BoxConstraints(maxHeight: _rootSize().height * 0.46),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.24),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  tip.destructive
                      ? Icons.warning_amber_rounded
                      : Icons.lightbulb_outline_rounded,
                  size: 16,
                  color: accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tip.section.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _tip = null),
                  icon: Icon(Icons.close_rounded, size: 16, color: bodyColor),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  tooltip: 'Close explanation',
                ),
              ],
            ),
            Text(
              tip.title,
              style: TextStyle(
                fontSize: 16.5,
                height: 1.2,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tip.what,
              style: TextStyle(fontSize: 13, height: 1.4, color: bodyColor),
            ),
            const SizedBox(height: 8),
            Text(
              'When to use: ${tip.when}',
              style: TextStyle(fontSize: 12, height: 1.35, color: bodyColor),
            ),
            const SizedBox(height: 4),
            Text(
              'Effect: ${tip.impact}',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tip.destructive ? AppColors.danger : accent,
              ),
            ),
            if (controller != null && controller.isActive) ...[
              const SizedBox(height: 8),
              Text(
                'Your step-by-step guide is still on \u201c${controller.step.title}\u201d '
                '\u2014 it is highlighted on screen.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  fontStyle: FontStyle.italic,
                  color: bodyColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Chooses the placement with the least overlap against everything painted, so
/// the card never lands on the control it explains, the top bar, the tabs or the
/// navigation rail.
class _GuideTipLayout extends SingleChildLayoutDelegate {
  _GuideTipLayout({
    required this.target,
    required this.obstacles,
    required this.topInset,
  });

  final Rect target;
  final List<Rect> obstacles;
  final double topInset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: math.min(352.0, math.max(0.0, constraints.maxWidth - 24)),
      maxHeight: math.max(120.0, constraints.maxHeight * 0.46),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const margin = 12.0;
    const gap = 14.0;
    final maxX = math.max(margin, size.width - childSize.width - margin);
    final maxY = math.max(margin, size.height - childSize.height - margin);
    final minY = math.min(math.max(margin, topInset), maxY);

    double clampX(double v) => v.clamp(margin, maxX).toDouble();
    double clampY(double v) => v.clamp(minY, maxY).toDouble();

    final candidates = <Offset>[
      Offset(clampX(target.right + gap), clampY(target.top)),
      Offset(clampX(target.left - gap - childSize.width), clampY(target.top)),
      Offset(clampX(target.center.dx - childSize.width / 2),
          clampY(target.bottom + gap)),
      Offset(clampX(target.center.dx - childSize.width / 2),
          clampY(target.top - gap - childSize.height)),
      Offset(margin, clampY(size.height - childSize.height - margin)),
      Offset(maxX, clampY(size.height - childSize.height - margin)),
      Offset(margin, clampY(minY)),
      Offset(maxX, clampY(minY)),
      Offset(clampX(target.center.dx - childSize.width / 2),
          clampY(size.height * 0.5 - childSize.height / 2)),
    ];

    double score(Offset pos) {
      final card = pos & childSize;
      var total = 0.0;
      final interTarget = card.intersect(target.inflate(8));
      if (interTarget.width > 0 && interTarget.height > 0) {
        total += interTarget.width * interTarget.height * 8;
      }
      for (final r in obstacles) {
        final i = card.intersect(r.inflate(3));
        if (i.width > 0 && i.height > 0) {
          total += i.width * i.height;
        }
      }
      // Prefer cards nearer the pressed control once nothing is covered.
      total += (pos - target.center).distance * 2.0;
      return total;
    }

    var best = candidates.first;
    var bestScore = double.infinity;
    for (final c in candidates) {
      final s = score(c);
      if (s < bestScore) {
        bestScore = s;
        best = c;
      }
    }
    return best;
  }

  @override
  bool shouldRelayout(covariant _GuideTipLayout oldDelegate) =>
      oldDelegate.target != target ||
      oldDelegate.obstacles.length != obstacles.length;
}
