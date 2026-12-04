import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';

/// A tab the tour can walk the user through. Mirrors a sidebar entry so the
/// tour always talks about tabs this account can actually open.
class OnboardingTab {
  final String uid;
  final String label;
  final IconData icon;

  const OnboardingTab({
    required this.uid,
    required this.label,
    required this.icon,
  });
}

/// First-run interactive walkthrough.
///
/// Every step advances through its own button, and the button for a tab step
/// really switches the dashboard to that tab behind the card, so the user
/// learns by doing rather than by reading a static list.
class OnboardingTour extends StatefulWidget {
  final String userName;
  final String shopName;
  final bool isDesktop;
  final List<OnboardingTab> tabs;
  final ValueChanged<String> onOpenTab;
  final VoidCallback? onAddFirstProduct;
  final VoidCallback onFinished;

  const OnboardingTour({
    super.key,
    required this.userName,
    required this.shopName,
    required this.isDesktop,
    required this.tabs,
    required this.onOpenTab,
    required this.onFinished,
    this.onAddFirstProduct,
  });

  @override
  State<OnboardingTour> createState() => _OnboardingTourState();
}

class _TourStep {
  final String title;
  final String body;
  final String cta;
  final IconData icon;
  final String? tabUid;
  final String? hint;

  const _TourStep({
    required this.title,
    required this.body,
    required this.cta,
    required this.icon,
    this.tabUid,
    this.hint,
  });
}

class _OnboardingTourState extends State<OnboardingTour> {
  late final List<_TourStep> _steps;
  int _index = 0;

  /// Tour order and copy for the tabs this app can show. A tab without copy
  /// (a role-specific extra) is skipped instead of being described vaguely.
  static const List<String> _order = [
    'overview',
    'inventory',
    'sales',
    'transactions',
    'purchases',
    'debt',
    'reports',
    'users',
    'branches',
    'audit',
    'settings',
  ];

  static const Map<String, String> _titles = {
    'overview': 'Your dashboard',
    'inventory': 'Products & stock',
    'sales': 'Point of Sale',
    'transactions': 'Transactions',
    'purchases': 'Purchases',
    'debt': 'Customers & debt',
    'reports': 'Reports',
    'users': 'Manage Users',
    'branches': 'Manage Branches',
    'audit': 'Audit history',
    'settings': 'Settings',
  };

  static const Map<String, String> _bodies = {
    'overview':
        'Command central. Stock value, today\'s sales, profit and low-stock alerts update as you work. Tap a card to jump straight to the details.',
    'inventory':
        'Every product lives here with its quantity, buying and selling price and expiry date. Use New Product to add one and Restock when a delivery arrives.',
    'sales':
        'Ring up a sale here: tap products into the cart, adjust the quantity, then take payment. Stock and the dashboard update the moment you finish.',
    'transactions':
        'Every sale, refund and receipt in one list. Tap a row to see what was sold and to reprint the receipt.',
    'purchases':
        'Record the stock you buy from suppliers. This keeps your costs and quantities in sync without editing products one by one.',
    'debt':
        'Track customers who owe you money, add new debts and settle a balance once they pay.',
    'reports':
        'Sales, profit and stock reports for any date range, ready to export as PDF or Excel.',
    'users':
        'Invite your staff and choose exactly what each person can see or change.',
    'branches':
        'Run several shop locations: stock and sales stay separate per branch, and you can transfer items between them.',
    'audit':
        'Every change is logged here, so you can always see who did what and when.',
    'settings':
        'Shop profile, currency, theme, receipts, notifications and account security all live in Settings.',
  };

  static IconData _iconFor(String uid) {
    switch (uid) {
      case 'overview':
        return Icons.grid_view_rounded;
      case 'inventory':
        return Icons.inventory_2_outlined;
      case 'sales':
        return Icons.point_of_sale_rounded;
      case 'transactions':
        return Icons.receipt_long_rounded;
      case 'purchases':
        return Icons.receipt_long_outlined;
      case 'debt':
        return Icons.payments_rounded;
      case 'reports':
        return Icons.analytics_outlined;
      case 'users':
        return Icons.group_outlined;
      case 'branches':
        return Icons.lan_outlined;
      case 'audit':
        return Icons.history_rounded;
      default:
        return Icons.settings_outlined;
    }
  }

  @override
  void initState() {
    super.initState();
    _steps = _buildSteps();
  }

  String get _firstName {
    final name = widget.userName.trim();
    if (name.isEmpty) return 'there';
    return name.split(RegExp(r'\s+')).first;
  }

  List<_TourStep> _buildSteps() {
    final byUid = <String, int>{
      for (var i = 0; i < widget.tabs.length; i++) widget.tabs[i].uid: i,
    };
    final steps = <_TourStep>[
      _TourStep(
        title: 'Welcome, $_firstName',
        body:
            'You are signed in to ${widget.shopName.isEmpty ? 'your shop' : widget.shopName}. '
            'This quick tour shows what each tab does, and you learn it by tapping the same buttons you will use every day.',
        cta: 'Start the tour',
        icon: Icons.rocket_launch_rounded,
      ),
    ];

    for (final uid in _order) {
      final position = byUid[uid];
      if (position == null) continue;
      final label = widget.tabs[position].label;
      steps.add(_TourStep(
        title: _titles[uid]!,
        body: _bodies[uid]!,
        cta: position == 0 && uid == 'overview'
            ? 'Show me the dashboard'
            : 'Open $label',
        icon: _iconFor(uid),
        tabUid: uid,
        hint: widget.isDesktop
            ? 'It is the "${widget.tabs[position].label}" item in the left sidebar.'
            : (position < 4
                ? 'It is in the bottom bar.'
                : 'It is under More in the bottom bar.'),
      ));
    }

    steps.add(const _TourStep(
      title: 'Never miss an alert',
      body:
          'Low stock, expiring batches and stock transfers arrive in the bell at the top right. '
          'The badge shows how many are waiting, and you can swipe one to the left to mark it read.',
      cta: 'Got it',
      icon: Icons.notifications_active_outlined,
      hint: 'Tap the bell any time to open the notifications panel.',
    ));

    steps.add(_TourStep(
      title: 'You are ready to go',
      body: widget.onAddFirstProduct != null
          ? 'The fastest way to see the app work: add your first product. You can also look around on your own — this tour will not appear again.'
          : 'You are all set. Explore any tab whenever you like — this tour will not appear again.',
      cta: widget.onAddFirstProduct != null
          ? 'Add my first product'
          : 'Finish',
      icon: Icons.check_circle_outline_rounded,
    ));

    return steps;
  }

  bool get _isLast => _index >= _steps.length - 1;

  void _next() {
    if (_isLast) {
      _finish();
      return;
    }
    setState(() => _index++);
  }

  void _back() {
    if (_index == 0) return;
    setState(() => _index--);
  }

  void _finish() {
    widget.onFinished();
  }

  void _handlePrimary() {
    final step = _steps[_index];
    if (step.tabUid != null) {
      widget.onOpenTab(step.tabUid!);
      _next();
      return;
    }
    if (_isLast && widget.onAddFirstProduct != null) {
      widget.onFinished();
      widget.onAddFirstProduct!.call();
      return;
    }
    _next();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final step = _steps[_index];
    final cardColor = isDark ? const Color(0xFF1B2434) : Colors.white;
    final titleColor = isDark ? AppColors.textPrimary : const Color(0xFF0F172A);
    final bodyColor = isDark ? const Color(0xFFB6C2D2) : const Color(0xFF475569);
    final borderColor = isDark ? const Color(0xFF2C3A4F) : const Color(0xFFE2E8F0);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: ModalBarrier(
              dismissible: false,
              color: Colors.black.withOpacity(isDark ? 0.78 : 0.5),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: borderColor, width: 0.8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.5 : 0.18),
                          blurRadius: 32,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (_index > 0)
                              IconButton(
                                onPressed: _back,
                                icon: Icon(Icons.arrow_back_rounded,
                                    size: 20, color: bodyColor),
                                tooltip: 'Previous step',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 34, minHeight: 34),
                              ),
                            const Spacer(),
                            Text(
                              'Step ${_index + 1} of ${_steps.length}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: bodyColor,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(width: 4),
                            TextButton(
                              onPressed: _finish,
                              style: TextButton.styleFrom(
                                foregroundColor: bodyColor,
                                minimumSize: const Size(48, 34),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: const Text(
                                'Skip',
                                style: TextStyle(
                                    fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, animation) {
                            final fade = CurvedAnimation(
                                parent: animation, curve: Curves.easeOut);
                            return FadeTransition(
                              opacity: fade,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                        begin: const Offset(0.04, 0),
                                        end: Offset.zero)
                                    .animate(fade),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            key: ValueKey<int>(_index),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: AppColors.secondary.withOpacity(0.14),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(step.icon,
                                    size: 30, color: AppColors.secondary),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                step.title,
                                style: TextStyle(
                                  fontSize: 22,
                                  height: 1.2,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                step.body,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  height: 1.45,
                                  color: bodyColor,
                                ),
                              ),
                              if (step.hint != null) ...[
                                const SizedBox(height: 12),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.touch_app_outlined,
                                        size: 16,
                                        color: AppColors.secondary
                                            .withOpacity(0.9)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        step.hint!,
                                        style: TextStyle(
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
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: FilledButton.icon(
                            onPressed: _handlePrimary,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.secondary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                              textStyle: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            icon: Icon(
                              step.tabUid != null
                                  ? Icons.arrow_forward_rounded
                                  : (_isLast && widget.onAddFirstProduct != null
                                      ? Icons.add_rounded
                                      : Icons.check_rounded),
                              size: 20,
                            ),
                            label: Text(step.cta),
                          ),
                        ),
                        if (_isLast && widget.onAddFirstProduct != null) ...[
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            height: 44,
                            child: TextButton(
                              onPressed: _finish,
                              style: TextButton.styleFrom(
                                foregroundColor: bodyColor,
                                textStyle: const TextStyle(
                                    fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                              child: const Text('Explore on my own'),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        _buildProgress(isDark, bodyColor),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgress(bool isDark, Color muted) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_steps.length, (i) {
        final active = i == _index;
        final done = i < _index;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 20 : 7,
          height: 7,
          decoration: BoxDecoration(
            color: active
                ? AppColors.secondary
                : (done
                    ? AppColors.secondary.withOpacity(0.5)
                    : muted.withOpacity(isDark ? 0.35 : 0.25)),
            borderRadius: BorderRadius.circular(99),
          ),
        );
      }),
    );
  }
}
