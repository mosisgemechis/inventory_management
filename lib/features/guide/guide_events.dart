/// The kinds of meaningful interactions the guide cares about. Low-level input
/// (every keystroke, rebuild or scroll) is deliberately not a separate event.
enum GuideEventKind {
  tap,
  fieldFocus,
  fieldChanged,
  validationError,
  operationSucceeded,
  operationFailed,
  navigation,
  dialogOpened,
  dialogClosed,
  toggle,
}

/// One meaningful thing the user did, already stripped of business values.
class GuideEvent {
  GuideEvent({
    required this.kind,
    required this.id,
    this.label,
    this.fieldId,
    this.filled,
    this.error,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  final GuideEventKind kind;

  /// Stable action / workflow / screen identifier, never a coordinate.
  final String id;

  /// Human label of the control, when known.
  final String? label;

  /// Registered field id for input events.
  final String? fieldId;

  /// Whether a field currently contains something. The text itself is never
  /// recorded, so prices, names and customer details do not leak into the guide.
  final bool? filled;

  /// The application's own validation or failure message.
  final String? error;

  final DateTime at;
}

/// A single, reusable observer for real application interactions.
///
/// Controls report through [report] or the tiny convenience helpers. Reporting
/// is synchronous and never awaits, so it cannot delay or replace the original
/// button callback. Nothing is sent off the device.
class GuideObserver {
  GuideObserver._();

  static final GuideObserver instance = GuideObserver._();

  final Set<void Function(GuideEvent)> _listeners = {};
  final Map<String, bool> _lastFilled = {};
  final List<GuideEvent> _recent = [];

  static const int _maxRecent = 40;

  /// Fields whose contents are never observed or described.
  static final RegExp _sensitive =
      RegExp(r'password|token|secret|pin|otp|card|cvv|email', caseSensitive: false);

  void addListener(void Function(GuideEvent) listener) => _listeners.add(listener);

  void removeListener(void Function(GuideEvent) listener) =>
      _listeners.remove(listener);

  List<GuideEvent> get recent => List.unmodifiable(_recent);

  /// Drops per-session state when a different account starts using the app.
  void clearTransient() {
    _lastFilled.clear();
    _recent.clear();
  }

  void report(GuideEvent event) {
    if (event.fieldId != null && _sensitive.hasMatch(event.fieldId!)) return;
    _recent.add(event);
    if (_recent.length > _maxRecent) _recent.removeAt(0);
    for (final listener in List<void Function(GuideEvent)>.from(_listeners)) {
      listener(event);
    }
  }

  /// Reports a text field's state without recording its value. Duplicate
  /// "still filled" reports from rebuilds are dropped, so the guide is not
  /// flooded by keystrokes.
  void reportField(String fieldId, String text) {
    if (_sensitive.hasMatch(fieldId)) return;
    final filled = text.trim().isNotEmpty;
    if (_lastFilled[fieldId] == filled) return;
    _lastFilled[fieldId] = filled;
    if (!filled) return; // Clearing a field is not progress; no card needed.
    report(GuideEvent(
      kind: GuideEventKind.fieldChanged,
      id: fieldId,
      fieldId: fieldId,
      filled: true,
    ));
  }

  void reportFieldFocus(String fieldId) {
    if (_sensitive.hasMatch(fieldId)) return;
    report(GuideEvent(
      kind: GuideEventKind.fieldFocus,
      id: fieldId,
      fieldId: fieldId,
    ));
  }

  void reportTap(String actionId, {String? label}) {
    report(GuideEvent(
      kind: GuideEventKind.tap,
      id: actionId,
      label: label,
    ));
  }

  void reportValidation(String fieldId, String message) {
    report(GuideEvent(
      kind: GuideEventKind.validationError,
      id: fieldId,
      fieldId: fieldId,
      error: message,
    ));
  }

  /// Translates the app's existing domain event codes into guide events. These
  /// codes were already emitted by the real save/export/navigation callbacks,
  /// so the guide learns the actual result rather than guessing from a tap.
  void reportEvent(String code) {
    if (code.isEmpty) return;
    if (code.startsWith('tab:')) {
      final uid = code.substring(4);
      report(GuideEvent(kind: GuideEventKind.navigation, id: uid));
      return;
    }
    if (code.startsWith('dialog:')) {
      final id = code.substring(7);
      report(GuideEvent(kind: GuideEventKind.dialogOpened, id: id));
      return;
    }
    switch (code) {
      case 'more:open':
        report(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'more'));
        return;
      case 'account:opened':
        report(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'account'));
        return;
      case 'product:dialog':
        report(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'add_product'));
        return;
      case 'product:step1':
      case 'product:step2':
        report(GuideEvent(kind: GuideEventKind.tap, id: code));
        return;
      case 'product:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'add_product'));
        return;
      case 'restock:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'restock'));
        return;
      case 'purchase:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'purchase'));
        return;
      case 'transfer:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'transfer'));
        return;
      case 'staff:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'staff'));
        return;
      case 'branch:saved':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'branch'));
        return;
      case 'sale:completed':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'pos_sale'));
        return;
      case 'debt:payment':
        report(GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'debt_payment'));
        return;
      case 'pos:cart':
        report(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'pos_sale'));
        return;
      case 'dialog:checkout':
        report(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'pos_sale'));
        return;
      case 'report:exported':
        report(GuideEvent(
          kind: GuideEventKind.operationSucceeded,
          id: 'report_export',
        ));
        return;
      case 'report:export:cancelled':
        report(GuideEvent(
          kind: GuideEventKind.operationFailed,
          id: 'report_export',
          error: 'The export was cancelled before a file was saved.',
        ));
        return;
      case 'transactions:exported':
        report(GuideEvent(
          kind: GuideEventKind.operationSucceeded,
          id: 'transactions_export',
        ));
        return;
      case 'transactions:export:cancelled':
        report(GuideEvent(
          kind: GuideEventKind.operationFailed,
          id: 'transactions_export',
          error: 'The export was cancelled before a file was saved.',
        ));
        return;
      case 'password:changed':
        report(GuideEvent(
          kind: GuideEventKind.operationSucceeded,
          id: 'change_password',
        ));
        return;
    }
    // Unknown codes are ignored on purpose: the guide never invents meaning.
  }
}
