import 'package:flutter/material.dart';

import '../constants/colors.dart';
import '../models/models.dart';
import '../services/database_service.dart';

/// Same breakpoint the dashboard uses between the phone layout and the
/// desktop layout with the 260px sidebar.
const double _desktopBreakpoint = 900;
const double _desktopSidebarWidth = 260;

// Panel heights as a fraction of the available screen height. They are only
// changed by dragging the top handle; scrolling the list never resizes the
// panel.
const double _mobileInitialSize = 0.5;
const double _mobileMinSize = 0.35;
const double _desktopInitialSize = 0.64;
const double _desktopMinSize = 0.45;
const double _maxSize = 1.0;

/// Opens the notifications panel.
///
/// The panel starts at a readable height; dragging its top handle upward takes
/// it to full screen (the list itself just scrolls). On desktop it spans the
/// content area from the sidebar to the right edge, so the sidebar is never
/// covered.
Future<void> showNotificationsSheet(
  BuildContext context, {
  required AppUser user,
  required List<Map<String, dynamic>> notifications,
  void Function(Map<String, dynamic> notification)? onOpen,
}) {
  final size = MediaQuery.sizeOf(context);
  final desktop = size.width > _desktopBreakpoint;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    // The modal sheet defaults to a 640px-wide centred box; the desktop panel
    // must span the whole content area instead.
    constraints:
        desktop ? const BoxConstraints(maxWidth: double.infinity) : null,
    // No dimmed backdrop on desktop: the sidebar must stay visible.
    barrierColor: desktop ? Colors.transparent : null,
    builder: (sheetCtx) {
      final panel = _NotificationsPanel(
        user: user,
        notifications: notifications,
        onOpen: onOpen,
        desktop: desktop,
      );
      if (!desktop) return panel;
      return Padding(
        padding: const EdgeInsets.only(left: _desktopSidebarWidth),
        child: panel,
      );
    },
  );
}

/// The panel surface. Owns the height so the top handle can resize it without
/// tying the height to a scroll position (which made list scrolling expand the
/// sheet).
class _NotificationsPanel extends StatefulWidget {
  const _NotificationsPanel({
    required this.user,
    required this.notifications,
    required this.desktop,
    this.onOpen,
  });

  final AppUser user;
  final List<Map<String, dynamic>> notifications;
  final bool desktop;
  final void Function(Map<String, dynamic> notification)? onOpen;

  @override
  State<_NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<_NotificationsPanel>
    with SingleTickerProviderStateMixin {
  late final double _initialSize =
      widget.desktop ? _desktopInitialSize : _mobileInitialSize;
  late final double _minSize =
      widget.desktop ? _desktopMinSize : _mobileMinSize;
  late double _factor = _initialSize;

  AnimationController? _snap;
  double _snapFrom = 0;
  double _snapTo = 0;

  void _stopSnap() {
    final snap = _snap;
    _snap = null;
    snap?.dispose();
  }

  void _resizeFromHeader(double dy) {
    _stopSnap();
    final screenHeight = MediaQuery.sizeOf(context).height;
    if (screenHeight <= 0) return;
    setState(() {
      _factor = (_factor - dy / screenHeight).clamp(_minSize, _maxSize);
    });
  }

  void _settleHeaderDrag() {
    final target = _factor >= (_initialSize + _maxSize) / 2
        ? _maxSize
        : _initialSize;
    if ((target - _factor).abs() < 0.01) return;
    _stopSnap();
    _snapFrom = _factor;
    _snapTo = target;
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _snap = controller;
    controller.addListener(() {
      if (!mounted) return;
      setState(() {
        _factor = _snapFrom +
            (_snapTo - _snapFrom) * Curves.easeOut.transform(controller.value);
      });
    });
    controller.forward().whenComplete(() {
      if (identical(_snap, controller)) {
        _snap = null;
        controller.dispose();
      }
    });
  }

  @override
  void dispose() {
    _snap?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return FractionallySizedBox(
      heightFactor: _factor,
      alignment: Alignment.bottomCenter,
      child: Material(
        color: surface,
        elevation: widget.desktop ? 12 : 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(widget.desktop ? 20 : 24)),
        ),
        child: SafeArea(
          top: false,
          child: _NotificationsBody(
            user: widget.user,
            notifications: widget.notifications,
            onOpen: widget.onOpen,
            onHeaderDrag: _resizeFromHeader,
            onHeaderDragEnd: _settleHeaderDrag,
          ),
        ),
      ),
    );
  }
}

class _NotificationsBody extends StatefulWidget {
  const _NotificationsBody({
    required this.user,
    required this.notifications,
    required this.onHeaderDrag,
    required this.onHeaderDragEnd,
    this.onOpen,
  });

  final AppUser user;
  final List<Map<String, dynamic>> notifications;
  final void Function(Map<String, dynamic> notification)? onOpen;

  /// Dragging the top handle (grabber and title) resizes the panel; the list
  /// keeps its own scroll position.
  final void Function(double dy) onHeaderDrag;
  final VoidCallback onHeaderDragEnd;

  @override
  State<_NotificationsBody> createState() => _NotificationsBodyState();
}

class _NotificationsBodyState extends State<_NotificationsBody> {
  final DatabaseService _db = DatabaseService();
  final GlobalKey<AnimatedListState> _listKey =
      GlobalKey<AnimatedListState>();
  late final List<Map<String, dynamic>> _items =
      List<Map<String, dynamic>>.from(widget.notifications);
  late final bool _reduceMotion =
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  late final Duration _removalDuration = _reduceMotion
      ? Duration.zero
      : const Duration(milliseconds: 280);
  bool _busy = false;

  Future<void> _open(Map<String, dynamic> req) async {
    final id = req['id']?.toString() ?? '';
    if (id.isNotEmpty && (req['isRead'] ?? false) != true) {
      try {
        await _db.markNotificationAsRead(id);
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.pop(context);
    widget.onOpen?.call(req);
  }

  /// Swipe-to-read: the row is already visually dismissed, so it has to leave
  /// the list synchronously. Awaiting the database first kept the dismissed
  /// Dismissible in the tree for a frame, which threw the "dismissed
  /// Dismissible widget is still part of the tree" error.
  Future<void> _dismissById(String id) async {
    final index = _items.indexWhere((n) => n['id']?.toString() == id);
    if (index < 0) return;
    setState(() => _items.removeAt(index));
    _listKey.currentState?.removeItem(
      index,
      (c, animation) => const SizedBox.shrink(),
      duration: Duration.zero,
    );
    if (id.isEmpty) return;
    try {
      await _db.markNotificationAsRead(id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not mark the notification as read. Try again.')));
    }
  }

  Future<void> _removeById(String id) async {
    final index = _items.indexWhere((n) => n['id']?.toString() == id);
    if (index < 0) return;
    // Persist first: a read notification must never disappear from the list
    // before the read state has been saved.
    if (id.isNotEmpty) {
      try {
        await _db.markNotificationAsRead(id);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content:
                  Text('Could not mark the notification as read. Try again.')));
        }
        return;
      }
    }
    if (!mounted) return;
    _removeLocal(index);
  }

  void _removeLocal(int index) {
    final removed = _items.removeAt(index);
    _listKey.currentState?.removeItem(
      index,
      (c, animation) => _tile(
        context,
        removed,
        animation,
        removeAt: (id) => _dismissById(id),
        markRead: (id) => _dismissById(id),
        onOpen: () => _open(removed),
      ),
      duration: _removalDuration,
    );
  }

  Future<void> _markAll() async {
    if (_busy || _items.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _db.markAllNotificationsAsRead(widget.user.shopId);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not mark all notifications as read. Try again.')));
      }
      return;
    }
    final total = _items.length;
    for (var i = 0; i < total && _items.isNotEmpty; i++) {
      if (!mounted) return;
      _removeLocal(0);
      if (!_reduceMotion) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All notifications marked as read.')));
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.notifications_off_rounded,
              color: AppColors.textSecondary.withOpacity(0.3), size: 44),
          const SizedBox(height: 12),
          const Text("No pending alerts for today."),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The whole header is the drag surface: pulling the top handle up
          // expands the panel to full screen and pulling it down shrinks it.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) {},
            onVerticalDragUpdate: (d) => widget.onHeaderDrag(d.delta.dy),
            onVerticalDragEnd: (_) => widget.onHeaderDragEnd(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade400,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const Expanded(
                      child: Text("Notifications",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                    if (_items.isNotEmpty)
                      TextButton(
                        onPressed: _busy ? null : _markAll,
                        child: const Text("Mark All Read"),
                      ),
                    IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Close notifications',
                        onPressed: () => Navigator.pop(context)),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 16),
          Flexible(
            child: _items.isEmpty
                ? _buildEmpty()
                : AnimatedList(
                    key: _listKey,
                    // Its own scroll position: scrolling never resizes the
                    // panel, only the top handle does.
                    primary: false,
                    initialItemCount: _items.length,
                    padding: EdgeInsets.zero,
                    itemBuilder: (c, i, animation) {
                      if (i >= _items.length) {
                        return const SizedBox.shrink();
                      }
                      final req = _items[i];
                      return _tile(
                        context,
                        req,
                        animation,
                        removeAt: (id) => _dismissById(id),
                        markRead: (id) => _removeById(id),
                        onOpen: () => _open(req),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// One notification row with the slide-out used when it is marked as read.
///
/// The [animation] is AnimatedList's size animation: it runs forward on insert
/// and in reverse on removal, so the same tween slides the row out while the
/// list closes the gap underneath it.
Widget _tile(
  BuildContext ctx,
  Map<String, dynamic> req,
  Animation<double> animation, {
  required Future<void> Function(String id) removeAt,
  required Future<void> Function(String id) markRead,
  required VoidCallback onOpen,
}) {
  final id = req['id']?.toString() ?? '';
  final isRead = (req['isRead'] ?? false) == true;
  final curved = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  return SizeTransition(
    sizeFactor: curved,
    axisAlignment: -1,
    child: FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.25, 0),
          end: Offset.zero,
        ).animate(curved),
        child: Dismissible(
          key: ValueKey('notif_$id'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: AppColors.success.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Marked as read',
                    style: TextStyle(
                        color: AppColors.success,
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
                SizedBox(width: 8),
                Icon(Icons.check_circle_outline_rounded,
                    color: AppColors.success, size: 20),
              ],
            ),
          ),
          onDismissed: (_) => removeAt(id),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: isRead
                  ? AppColors.border.withOpacity(0.4)
                  : AppColors.secondary.withOpacity(0.15),
              child: Icon(
                Icons.notifications_rounded,
                color: isRead ? AppColors.textSecondary : AppColors.secondary,
                size: 18,
              ),
            ),
            title: Text(req['title']?.toString() ?? 'Notification',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontWeight: isRead ? FontWeight.normal : FontWeight.bold)),
            subtitle: Text(req['message']?.toString() ?? '',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: onOpen,
            trailing: (!isRead && id.isNotEmpty)
                ? IconButton(
                    tooltip: 'Mark as read',
                    icon: const Icon(Icons.done_rounded,
                        color: AppColors.success),
                    onPressed: () => markRead(id),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}
