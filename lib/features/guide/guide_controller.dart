import 'dart:async';

import 'package:flutter/foundation.dart';

import 'guide_events.dart';
import 'guide_knowledge.dart';
import 'guide_tour.dart';
import 'guide_topics.dart';

export 'guide_events.dart';
export 'guide_knowledge.dart';
export 'guide_tour.dart';
export 'guide_topics.dart';

enum GuideTone { info, success, warning, error, question }

enum GuidePriority {
  /// Background suggestion: shown as a small hint, never pushes a card.
  passive,

  /// A real workflow milestone: safe to show the compact panel immediately.
  workflow,

  /// The user asked, so never throttle or hide it.
  onDemand,
}

/// One concise assistant message. Only one is ever current.
class GuideMessage {
  const GuideMessage({
    required this.id,
    required this.title,
    required this.body,
    this.tone = GuideTone.info,
    this.priority = GuidePriority.onDemand,
    this.anchorKey,
    this.anchorActionId,
    this.canExplainWhy = false,
  });

  final String id;
  final String title;
  final String body;
  final GuideTone tone;
  final GuidePriority priority;

  /// Widget key of the control this message is about, used for a subtle,
  /// accurate highlight and for placement.
  final String? anchorKey;

  final String? anchorActionId;
  final bool canExplainWhy;
}

/// Local reasoning layer. It knows the current section, the active real
/// workflow, which of that workflow's fields the user has actually completed,
/// and the last real validation or operation result. It never assumes a fixed
/// order and never advances on a tap alone.
class GuideEngine {
  String sectionUid = 'overview';
  String? activeDialog;

  GuideWorkflow? workflow;

  final Map<String, Set<String>> _completed = {};
  final Map<String, String> _lastFieldUsed = {};

  /// Unfinished work per section, so changing direction loses nothing.
  final Map<String, String> _unfinished = {};

  GuideEvent? lastError;
  GuideMessage? lastMessage;

  String get sectionTitle => GuideKnowledge.sectionTitleFor(sectionUid);

  Set<String> completedFor(String workflowId) =>
      _completed.putIfAbsent(workflowId, () => <String>{});

  Map<String, String> get unfinished => Map.unmodifiable(_unfinished);

  bool isDone(String workflowId, String fieldId) =>
      completedFor(workflowId).contains(fieldId);

  void reset() {
    sectionUid = 'overview';
    activeDialog = null;
    workflow = null;
    _completed.clear();
    _lastFieldUsed.clear();
    _unfinished.clear();
    lastError = null;
    lastMessage = null;
  }

  String get _actionTitle {
    final id = workflow?.actionId;
    final action = GuideKnowledge.action(id);
    return action?.title ?? 'the save button';
  }

  /// The next useful field. It looks forward from the field the user just used,
  /// then wraps around for any still-missing required field. Optional fields
  /// are never insisted on.
  GuideFieldSpec? nextField({String? after}) {
    final w = workflow;
    if (w == null || w.fields.isEmpty) return null;
    final done = completedFor(w.id);
    final lastId = after ?? _lastFieldUsed[w.id];
    var startIndex = 0;
    if (lastId != null) {
      final idx = w.fields.indexWhere((f) => f.id == lastId);
      if (idx >= 0) startIndex = idx + 1;
    }
    for (var i = startIndex; i < w.fields.length; i++) {
      final f = w.fields[i];
      if (f.required && !done.contains(f.id)) return f;
    }
    for (var i = 0; i < startIndex && i < w.fields.length; i++) {
      final f = w.fields[i];
      if (f.required && !done.contains(f.id)) return f;
    }
    return null;
  }

  List<GuideFieldSpec> missingRequired() {
    final w = workflow;
    if (w == null) return const [];
    final done = completedFor(w.id);
    return w.fields.where((f) => f.required && !done.contains(f.id)).toList();
  }

  GuideMessage _message(
    String id,
    String title,
    String body, {
    GuideTone tone = GuideTone.info,
    GuidePriority priority = GuidePriority.workflow,
    String? anchorKey,
    String? anchorActionId,
    bool canExplainWhy = false,
  }) {
    final m = GuideMessage(
      id: id,
      title: title,
      body: body,
      tone: tone,
      priority: priority,
      anchorKey: anchorKey,
      anchorActionId: anchorActionId,
      canExplainWhy: canExplainWhy,
    );
    lastMessage = m;
    return m;
  }

  // ---------------------------------------------------------------------------
  // Observation
  // ---------------------------------------------------------------------------

  /// Interprets one observed interaction. Returns a message when the guide has
  /// something useful to say, or null when the event should stay quiet.
  GuideMessage? handle(GuideEvent e) {
    switch (e.kind) {
      case GuideEventKind.navigation:
        return _onNavigation(e.id);
      case GuideEventKind.dialogOpened:
        return _onDialogOpened(e);
      case GuideEventKind.dialogClosed:
        return _onDialogClosed(e.id);
      case GuideEventKind.fieldChanged:
        return _onFieldChanged(e);
      case GuideEventKind.fieldFocus:
        final field = GuideKnowledge.fieldById[e.fieldId ?? e.id];
        if (field == null) return null;
        if (workflow?.id != field.workflowId) _startWorkflow(field.workflowId);
        return _message(
          'field.focus.${field.id}',
          field.title,
          '${field.explanation} ${field.hint}',
          priority: GuidePriority.passive,
          anchorKey: field.key,
        );
      case GuideEventKind.validationError:
        return _onValidationError(e);
      case GuideEventKind.operationSucceeded:
        return _onSuccess(e);
      case GuideEventKind.operationFailed:
        return _onFailure(e);
      case GuideEventKind.tap:
        return _onTap(e);
      case GuideEventKind.toggle:
        return _onTap(e);
    }
  }

  GuideMessage? _onNavigation(String uid) {
    if (uid == sectionUid) return null;
    final leaving = workflow;
    if (leaving != null) _unfinished[leaving.sectionUid] = leaving.id;
    workflow = null;
    activeDialog = null;
    sectionUid = uid;

    final title = GuideKnowledge.sectionTitleFor(uid);
    final purpose = GuideKnowledge.sectionPurposeFor(uid);
    final resumeId = _unfinished[uid];
    final resume = resumeId == null ? null : GuideKnowledge.workflowById(resumeId);

    if (resume != null) {
      workflow = resume;
      _unfinished.remove(uid);
      final next = nextField();
      final nextText = next == null
          ? 'Everything required is entered, so you can save when ready.'
          : 'Next: ${next.title} — ${next.hint}';
      return _message(
        'nav.return.${resume.id}',
        'Back to $title',
        'You are in $title: $purpose You had not finished ${resume.title}. Nothing was lost. $nextText',
      );
    }

    final leavingText = leaving == null
        ? ''
        : ' Your unfinished ${leaving.title.toLowerCase()} is kept for when you return.';
    return _message(
      'nav.$uid',
      'You are in $title',
      '$purpose$leavingText',
      priority: GuidePriority.workflow,
    );
  }

  GuideMessage? _onDialogOpened(GuideEvent e) {
    final id = e.id;
    activeDialog = id;

    final w = GuideKnowledge.workflowById(id) ??
        GuideKnowledge.workflowForStartEvent('dialog:$id') ??
        GuideKnowledge.workflowForStartEvent(id);
    if (w != null) return _startWorkflow(w.id);

    if (id == 'delete_shop' || id == 'delete_account') {
      final action = GuideKnowledge.action('tour.settings.deleteShop');
      if (action != null) return _destructiveMessage(action);
    }
    if (id == 'account') {
      final action = GuideKnowledge.action('guide.accountMenu');
      if (action != null) return _actionMessage(action);
    }
    if (id == 'more') {
      final action = GuideKnowledge.action('guide.more');
      if (action != null) return _actionMessage(action);
    }
    final action =
        GuideKnowledge.action('tour.$id') ?? GuideKnowledge.action(id);
    if (action != null) return _actionMessage(action);
    return null;
  }

  GuideMessage? _onDialogClosed(String id) {
    if (activeDialog == id) activeDialog = null;
    return null;
  }

  GuideMessage _startWorkflow(String id) {
    final w = GuideKnowledge.workflowById(id);
    if (w == null) {
      return _message(
        'workflow.unknown.$id',
        'Unrecognised task',
        'The guide does not have a registered explanation for "$id", so it will stay quiet rather than guess.',
        tone: GuideTone.warning,
      );
    }
    workflow = w;
    sectionUid = w.sectionUid;
    _unfinished.remove(w.sectionUid);
    _completed.putIfAbsent(w.id, () => <String>{});
    _lastFieldUsed.remove(w.id);

    if (w.destructive) {
      return _message(
        'workflow.start.${w.id}',
        w.title,
        '${w.purpose} This action is destructive: it asks for confirmation and cannot be undone.',
        tone: GuideTone.warning,
        anchorActionId: w.actionId,
      );
    }

    final next = nextField();
    final body = StringBuffer(w.purpose);
    if (next != null) {
      body.write(' First, ${next.title.toLowerCase()}: ${next.explanation}');
    } else if (w.hasFields) {
      body.write(' Everything required is entered, so you can save when ready.');
    } else {
      body.write(' Press the action when you are ready, and the guide will explain the real result.');
    }
    return _message(
      'workflow.start.${w.id}',
      w.title,
      body.toString(),
      anchorActionId: w.actionId,
      anchorKey: next?.key,
    );
  }

  GuideMessage? _onFieldChanged(GuideEvent e) {
    final fieldId = e.fieldId ?? e.id;
    final field = GuideKnowledge.fieldById[fieldId];
    if (field == null) return null;

    if (workflow?.id != field.workflowId) {
      _startWorkflow(field.workflowId);
    }
    final w = workflow;
    if (w == null) return null;

    completedFor(w.id).add(field.id);
    _lastFieldUsed[w.id] = field.id;
    lastError = null;

    final next = nextField(after: field.id);
    final missing = missingRequired()..removeWhere((f) => f.id == field.id);
    final buffer = StringBuffer(field.explanation);

    if (!field.required) {
      buffer.write(' It is optional, so you can skip it.');
    }

    if (next != null) {
      buffer.write(' Next: ${next.title} — ${next.hint}');
      final others = missing.where((f) => f.id != next.id).toList();
      if (others.isNotEmpty) {
        buffer.write(
          ' The form also still needs ${others.map((f) => f.title).join(', ')} before it can save; you can fill these in any order.',
        );
      }
    } else {
      buffer.write(
        ' Everything required is filled. Press $_actionTitle when the details look right.',
      );
      final optionalLeft = w.fields
          .where((f) => !f.required && !completedFor(w.id).contains(f.id))
          .toList();
      if (optionalLeft.isNotEmpty) {
        buffer.write(
          ' Optional: ${optionalLeft.map((f) => f.title).join(', ')} — skipping is fine.',
        );
      }
    }

    return _message(
      'field.${field.id}',
      field.title,
      buffer.toString(),
      tone: GuideTone.info,
      anchorKey: next?.key ?? field.key,
    );
  }

  GuideMessage? _onValidationError(GuideEvent e) {
    lastError = e;
    final fieldId = e.fieldId ?? e.id;
    final field = GuideKnowledge.fieldById[fieldId];
    if (field != null && workflow?.id != field.workflowId) {
      _startWorkflow(field.workflowId);
    }
    if (field == null) {
      return _message(
        'error.generic',
        'That did not save',
        '${e.error ?? 'The app rejected that value.'} Nothing was saved and nothing on this device was changed. Correct the value the app points at and try the action again.',
        tone: GuideTone.error,
        canExplainWhy: true,
      );
    }
    return _message(
      'error.${field.id}',
      '${field.title}: needs a correction',
      '${e.error ?? 'The app rejected that value.'} ${field.hint} Your input is still there — correct it and press the action again. The guide never submits the form for you.',
      tone: GuideTone.error,
      anchorKey: field.key,
      canExplainWhy: true,
    );
  }

  GuideMessage? _onSuccess(GuideEvent e) {
    final w = GuideKnowledge.workflowById(e.id) ??
        GuideKnowledge.workflowForCompletionEvent('workflow:${e.id}');
    final active = workflow;
    final matched = w ?? (active?.id == e.id ? active : null);

    if (matched != null) {
      completedFor(matched.id).addAll(matched.fields.map((f) => f.id));
      _unfinished.remove(matched.sectionUid);
      if (workflow?.id == matched.id) {
        workflow = null;
        activeDialog = null;
      }
      lastError = null;
      final summary = matched.completionSummary ??
          '${matched.title} completed. The change was written to this device first and then synced.';
      return _message(
        'done.${matched.id}',
        '${matched.title} completed',
        summary,
        tone: GuideTone.success,
      );
    }

    final action = GuideKnowledge.action('tour.${e.id}') ??
        GuideKnowledge.action(e.id);
    if (action != null) {
      return _message(
        'done.${action.id}',
        '${action.title} completed',
        action.consequences,
        tone: GuideTone.success,
      );
    }
    return _message(
      'done.${e.id}',
      'Completed',
      'The operation completed. ${e.label ?? ''}'.trim(),
      tone: GuideTone.success,
    );
  }

  GuideMessage? _onFailure(GuideEvent e) {
    lastError = e;
    final w = GuideKnowledge.workflowById(e.id);
    final reason = e.error ??
        'The operation did not complete, so nothing was saved or changed.';
    return _message(
      'failed.${e.id}',
      '${w?.title ?? 'That action'} did not complete',
      '$reason Nothing was saved. Your data is unchanged; fix the cause and try again when ready.',
      tone: GuideTone.warning,
      canExplainWhy: true,
    );
  }

  GuideMessage? _onTap(GuideEvent e) {
    final id = e.id;
    final w = workflow;
    if (w != null) {
      if (id == 'product:step1') {
        completedFor(w.id).add('add_product.name');
        _lastFieldUsed[w.id] = 'add_product.name';
        final next = nextField(after: 'add_product.name');
        return _message(
          'wizard.step1',
          'Pricing and stock',
          'The app accepted the product name and moved on. ${next == null ? '' : 'Next: ${next.title} — ${next.hint}'} You can enter the required fields in any order; nothing is saved until you press $_actionTitle.',
          anchorKey: next?.key,
        );
      }
      if (id == 'product:step2') {
        completedFor(w.id).addAll(['add_product.buy', 'add_product.qty']);
        _lastFieldUsed[w.id] = 'add_product.qty';
        final action = GuideKnowledge.action('tour.product.save');
        return _message(
          'wizard.step2',
          'Review before saving',
          'Buying price and quantity passed the app check, so you are on the review step. Nothing is in your stock yet. Press ${action?.title ?? 'Add Product'} to create the product and its opening batch.',
          anchorKey: 'tour.product.save',
          anchorActionId: 'tour.product.save',
        );
      }
    }

    final field = GuideKnowledge.fieldById[id];
    if (field != null) {
      if (w?.id != field.workflowId) _startWorkflow(field.workflowId);
      return _message(
        'field.tap.${field.id}',
        field.title,
        '${field.explanation} ${field.hint}',
        anchorKey: field.key,
      );
    }

    final action = GuideKnowledge.action(id);
    if (action != null) return _actionMessage(action);
    return null;
  }

  // ---------------------------------------------------------------------------
  // Explicit user questions
  // ---------------------------------------------------------------------------

  GuideMessage explainAction(
    String id, {
    String? outcome,
    bool isError = false,
    String? label,
  }) {
    final action = GuideKnowledge.action(id) ??
        (id.startsWith('tour.nav.')
            ? GuideKnowledge.navigationAction(
                uid: id.substring('tour.nav.'.length),
                label: label,
              )
            : null) ??
        GuideKnowledge.inferFromLabel(
          label: label ?? 'This control',
          section: sectionTitle,
        );
    final buffer = StringBuffer(action.summary);
    buffer.write(' ${action.behavior}');
    if (action.destructive) {
      buffer.write(' Careful: ${action.consequences}');
    } else {
      buffer.write(' ${action.consequences}');
    }
    if (action.permission != null) {
      buffer.write(' Available to ${action.permission}.');
    }
    if (outcome != null && outcome.trim().isNotEmpty) {
      buffer.write('\n\n$outcome');
    }
    return _message(
      'explain.${action.id}',
      action.title,
      buffer.toString(),
      tone: isError
          ? GuideTone.error
          : action.destructive
              ? GuideTone.warning
              : outcome != null
                  ? GuideTone.success
                  : GuideTone.info,
      priority: GuidePriority.onDemand,
      anchorKey: action.anchorKey,
      anchorActionId: action.id,
      canExplainWhy: true,
    );
  }

  GuideMessage explainField(String fieldId) {
    final field = GuideKnowledge.fieldById[fieldId];
    if (field == null) {
      return _message(
        'explain.field.unknown',
        'Field',
        'This input has no registered explanation yet, so the guide will not guess what it stores. Its label and the form it belongs to are the reliable description.',
        priority: GuidePriority.onDemand,
      );
    }
    if (workflow?.id != field.workflowId) _startWorkflow(field.workflowId);
    return _message(
      'explain.${field.id}',
      field.title,
      '${field.explanation} ${field.why} ${field.hint}',
      priority: GuidePriority.onDemand,
      anchorKey: field.key,
      canExplainWhy: true,
    );
  }

  GuideMessage whatNext() {
    final w = workflow;
    if (w != null) {
      final next = nextField();
      if (next != null) {
        return _message(
          'whatnext.${w.id}.${next.id}',
          'Next: ${next.title}',
          '${next.explanation} ${next.hint} You can still do other fields first; the guide follows what you actually do.',
          priority: GuidePriority.onDemand,
          anchorKey: next.key,
        );
      }
      final action = GuideKnowledge.action(w.actionId);
      return _message(
        'whatnext.${w.id}.save',
        'Ready to finish',
        'Everything required for ${w.title.toLowerCase()} is filled. Press ${action?.title ?? 'the save button'} when the details look right. ${w.completionSummary ?? ''}',
        priority: GuidePriority.onDemand,
        anchorKey: w.actionId,
        anchorActionId: w.actionId,
      );
    }

    final error = lastError;
    if (error != null) return whyError();

    final relevant = GuideKnowledge.actions.values
        .where((a) => a.destination == sectionUid)
        .map((a) => a.title)
        .toSet()
        .take(4)
        .join(', ');
    return _message(
      'whatnext.section.$sectionUid',
      'What you can do in $sectionTitle',
      '${GuideKnowledge.sectionPurposeFor(sectionUid)} ${relevant.isEmpty ? 'Tap any control and the guide will explain it.' : 'Useful controls here: $relevant.'}',
      priority: GuidePriority.onDemand,
    );
  }

  GuideMessage whyError() {
    final error = lastError;
    if (error == null) {
      return _message(
        'why.none',
        'No error right now',
        'Nothing has failed since you started this task. If the app shows a red message, the guide will explain what it means and how to correct it without changing your input.',
        priority: GuidePriority.onDemand,
      );
    }
    final field = GuideKnowledge.fieldById[error.fieldId ?? error.id];
    return _message(
      'why.${error.id}',
      'Why it failed',
      '${error.error ?? 'The app rejected the value.'} ${field?.why ?? ''} Correct the value and try again; your other entries are kept.',
      tone: GuideTone.error,
      priority: GuidePriority.onDemand,
      anchorKey: field?.key,
    );
  }

  GuideMessage welcome() => _message(
        'welcome',
        'GM Inventory Guide',
        'I sit beside the app and explain what you do. Open a form and I will point at the next useful field, accept any order you like, and explain mistakes when the app reports them. You can also tap any control and ask me what it does. I never dim, block or press anything for you.',
        priority: GuidePriority.onDemand,
      );

  GuideMessage _actionMessage(
    GuideAction action, {
    GuidePriority priority = GuidePriority.passive,
  }) {
    final buffer = StringBuffer(action.summary);
    buffer.write(' ${action.behavior}');
    if (action.destructive) {
      buffer.write(' Careful: ${action.consequences}');
    } else {
      buffer.write(' ${action.consequences}');
    }
    if (action.permission != null) {
      buffer.write(' Available to ${action.permission}.');
    }
    return _message(
      'explain.${action.id}',
      action.title,
      buffer.toString(),
      tone: action.destructive ? GuideTone.warning : GuideTone.info,
      priority: priority,
      anchorKey: action.anchorKey,
      anchorActionId: action.id,
      canExplainWhy: true,
    );
  }

  GuideMessage _destructiveMessage(GuideAction action) => _message(
        'explain.${action.id}',
        action.title,
        '${action.summary} ${action.behavior} This is destructive and the guide will not perform it. If you continue, the app asks you to verify and confirm. ${action.consequences}',
        tone: GuideTone.warning,
        priority: GuidePriority.workflow,
        anchorKey: action.anchorKey,
        anchorActionId: action.id,
        canExplainWhy: true,
      );
}

/// The single authoritative guide state and lifecycle.
class GuideController extends ChangeNotifier {
  GuideController({GuideEngine? engine}) : engine = engine ?? GuideEngine();

  static final GuideController instance = GuideController();

  final GuideEngine engine;

  GuideMessage? current;
  bool welcomeSeen = false;

  /// Increments when the assistant must move above a newly opened route.
  int raiseTick = 0;

  /// The interactive tour currently running, if any. A tour never dims or
  /// locks the app: it anchors a compact card to the real control and listens
  /// for the real interaction that finishes each step.
  GuideTour? tour;
  int tourIndex = 0;
  bool _tourShowingStep = false;
  final Set<String> _tourStepDone = <String>{};
  final Set<String> _savedTourSteps = <String>{};
  final Set<String> _doneModules = <String>{};
  int _savedTourIndex = 0;
  bool _fullTourDone = false;

  /// Guidance is part of the application, not a user preference.
  bool get autoGuidanceEnabled => true;
  bool get learningModeActive => true;
  bool get autoGuidanceOn => true;

  bool get tourActive => tour != null;
  bool get tourAtStep => tour != null && _tourShowingStep;
  int get tourTotal => tour?.steps.length ?? 0;
  int get tourCompletedCount => _tourStepDone.length;
  bool get hasTourProgress => _savedTourSteps.isNotEmpty && !_fullTourDone;
  bool get fullTourDone => _fullTourDone;
  bool get canTourBack => tour != null && tourIndex > 0 && tourAtStep;
  bool get tourCurrentManual =>
      tour != null && tourIndex < tourTotal && tour!.steps[tourIndex].manual;
  bool isTourStepDone(String id) => _tourStepDone.contains(id);
  bool isModuleDone(String id) => _doneModules.contains(id);

  bool get isShowingMessage => current != null;
  bool get hasHint => false;

  String? _userId;
  Future<void> Function(String key, String value)? _saveSetting;

  /// Wires the guide to local settings. Only two boolean preferences are
  /// stored; no business data, input values or messages leave the device.
  Future<void> attachPersistence({
    required String userId,
    required Future<String?> Function(String key) load,
    required Future<void> Function(String key, String value) save,
  }) async {
    _userId = userId;
    _saveSetting = save;
    GuideObserver.instance.clearTransient();
    try {
      final seen = await load('guide_welcomed_$userId') ??
          await load('onboarding_tour_done_$userId');
      welcomeSeen = seen == '1';
      _fullTourDone = (await load('guide_tour_done_$userId')) == '1';
      final savedSteps = await load('guide_tour_steps_$userId');
      _savedTourSteps
        ..clear()
        ..addAll(
          (savedSteps ?? '')
              .split(',')
              .where((id) => id.trim().isNotEmpty)
              .map((id) => id.trim()),
        );
      _savedTourIndex =
          int.tryParse(await load('guide_tour_index_$userId') ?? '') ?? 0;
      final modules = await load('guide_module_done_$userId');
      _doneModules
        ..clear()
        ..addAll((modules ?? '')
            .split(',')
            .where((id) => id.trim().isNotEmpty)
            .map((id) => id.trim()));
    } catch (_) {
      // Settings are a convenience; a read failure must not break the guide.
    }
    notifyListeners();
  }

  void _persist(String key, String value) {
    final uid = _userId;
    if (uid == null) return;
    final save = _saveSetting;
    if (save == null) return;
    unawaited(save(key, value));
  }

  /// Feeds one real interaction to the reasoning layer. Automatic messages are
  /// rate limited so ordinary use is not interrupted.
  GuideMessage? observe(GuideEvent event) {
    final tourMessage = _observeTour(event);
    if (tourMessage != null) {
      _publish(tourMessage, automatic: true);
      return tourMessage;
    }
    final message = engine.handle(event);
    if (message == null) return null;
    // A contextual explanation replaced the step card; keep the tour alive but
    // let the panel offer Resume instead of claiming to be the current step.
    if (tour != null) _tourShowingStep = false;
    _publish(message, automatic: true);
    return message;
  }

  void _publish(GuideMessage message, {required bool automatic}) {
    // Interactivity is switched off for now. The card opens only when the
    // user picks a Help topic, so taps, navigation, field edits, validation
    // errors and save results never interrupt what they are doing.
    if (automatic || !message.id.startsWith('help.')) return;
    if (current?.id == message.id) return;
    current = message;
    notifyListeners();
  }

  void showWelcome() {
    current = engine.welcome();
    notifyListeners();
  }

  /// Shows the step-by-step help card for [topic]. While interactivity is
  /// disabled this is the only way a card appears.
  GuideMessage showTopic(GuideTopic topic) {
    final buffer = StringBuffer(topic.summary);
    for (var i = 0; i < topic.steps.length; i++) {
      buffer.write('\n\n${i + 1}. ${topic.steps[i]}');
    }
    final message = GuideMessage(
      id: 'help.${topic.id}',
      title: topic.title,
      body: buffer.toString(),
      tone: GuideTone.info,
      priority: GuidePriority.onDemand,
    );
    _publish(message, automatic: false);
    return message;
  }

  void markWelcomeSeen() {
    if (welcomeSeen) return;
    welcomeSeen = true;
    final uid = _userId;
    if (uid != null) {
      _persist('guide_welcomed_$uid', '1');
      // Keep the old key accurate so an upgrade does not restart onboarding.
      _persist('onboarding_tour_done_$uid', '1');
    }
    notifyListeners();
  }

  GuideMessage explainAction(
    String id, {
    String? outcome,
    bool isError = false,
    String? label,
  }) {
    final message = engine.explainAction(
      id,
      outcome: outcome,
      isError: isError,
      label: label,
    );
    _publish(message, automatic: false);
    return message;
  }

  /// Fire-and-forget variant for existing async call sites.
  Future<void> announceAction(
    String id, {
    String? outcome,
    bool isError = false,
    String? label,
  }) async {
    explainAction(id, outcome: outcome, isError: isError, label: label);
  }

  GuideMessage explainField(String fieldId) {
    final message = engine.explainField(fieldId);
    _publish(message, automatic: false);
    return message;
  }

  GuideMessage explainTapped({
    required GuideAction action,
  }) {
    final message = engine.explainAction(action.id, label: action.title);
    _publish(message, automatic: false);
    return message;
  }

  GuideMessage whatNext() {
    final message = engine.whatNext();
    _publish(message, automatic: false);
    return message;
  }

  GuideMessage whyError() {
    final message = engine.whyError();
    _publish(message, automatic: false);
    return message;
  }

  GuideMessage startWorkflow(String workflowId) {
    final message = engine.handle(
      GuideEvent(kind: GuideEventKind.dialogOpened, id: workflowId),
    );
    if (message != null) _publish(message, automatic: false);
    return message ?? engine.whatNext();
  }

  void dismiss() {
    if (current == null) return;
    if (current!.id == 'welcome') markWelcomeSeen();
    current = null;
    notifyListeners();
  }

  /// Asks the host to re-insert the single overlay above a new route.
  void requestRaise() {
    raiseTick++;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Interactive tour
  // ---------------------------------------------------------------------------

  /// Starts [next] from its first step. With [resume], previously saved step
  /// progress is restored, so closing the app never loses the tour.
  void startTour(GuideTour next, {bool resume = false}) {
    tour = next;
    _tourStepDone.clear();
    _tourShowingStep = true;
    if (resume && next.isFullTour && _savedTourSteps.isNotEmpty) {
      _tourStepDone.addAll(
        _savedTourSteps.where((id) => next.steps.any((s) => s.id == id)),
      );
      tourIndex = _firstIncomplete() ??
          _savedTourIndex.clamp(0, next.steps.length - 1);
    } else {
      tourIndex = 0;
    }
    if (next.isFullTour) _fullTourDone = false;
    current = _tourMessage();
    notifyListeners();
    _persistTourProgress();
  }

  void resumeSavedTour(GuideTour next) => startTour(next, resume: true);

  /// Restarts a tour from step one, even after it was completed.
  void replayTour(GuideTour next) {
    _savedTourSteps.clear();
    _savedTourIndex = 0;
    if (next.isFullTour) {
      _fullTourDone = false;
      _persist('guide_tour_done_${_userId ?? ''}', '0');
    }
    startTour(next);
  }

  /// Continue on an informational or manual step. Only an explicit press of
  /// this button marks it done; no tap is ever treated as success.
  void nextTourStep() {
    final t = tour;
    if (t == null) return;
    _tourStepDone.add(t.steps[tourIndex].id);
    final next = _firstIncomplete(after: tourIndex);
    _persistTourProgress();
    if (next == null) {
      _finishTour();
      return;
    }
    tourIndex = next;
    _tourShowingStep = true;
    current = _tourMessage();
    notifyListeners();
  }

  void skipTourStep() {
    final t = tour;
    if (t == null) return;
    if (tourIndex >= t.steps.length - 1) {
      _finishTour(markDone: false);
      return;
    }
    tourIndex++;
    _tourShowingStep = true;
    current = _tourMessage();
    notifyListeners();
    _persistTourProgress();
  }

  void backTourStep() {
    if (tour == null || tourIndex == 0) return;
    tourIndex--;
    _tourShowingStep = true;
    current = _tourMessage();
    notifyListeners();
    _persistTourProgress();
  }

  /// Re-shows the current step after a contextual explanation replaced it.
  void resumeTour() {
    final t = tour;
    if (t == null) return;
    _tourShowingStep = true;
    current = _tourMessage();
    notifyListeners();
  }

  /// Leaves the tour but keeps its progress for a later resume.
  void exitTour() {
    if (tour == null) return;
    _persistTourProgress();
    tour = null;
    _tourShowingStep = false;
    current = null;
    notifyListeners();
  }

  void _finishTour({bool markDone = true}) {
    final t = tour;
    if (t == null) return;
    _tourStepDone.addAll(t.steps.map((s) => s.id));
    if (markDone) {
      if (t.isFullTour) {
        _fullTourDone = true;
        _savedTourSteps.clear();
        _persist('guide_tour_done_${_userId ?? ''}', '1');
        _persist('guide_tour_steps_${_userId ?? ''}', '');
        _persist('guide_tour_index_${_userId ?? ''}', '0');
        // Keep the old key accurate so an upgrade never restarts onboarding.
        _persist('onboarding_tour_done_${_userId ?? ''}', '1');
      } else {
        _doneModules.add(t.id);
        _persist(
          'guide_module_done_${_userId ?? ''}',
          _doneModules.join(','),
        );
      }
    }
    _persistTourProgress();
    tour = null;
    _tourShowingStep = false;
    current = GuideMessage(
      id: 'tour.complete.${t.id}',
      title: 'Tour complete',
      body:
          '${t.description} Replay it any time from the help button, or keep working normally and the guide will explain what you touch.',
      tone: GuideTone.success,
      priority: GuidePriority.workflow,
    );
    notifyListeners();
  }

  int? _firstIncomplete({int after = -1}) {
    final t = tour;
    if (t == null) return null;
    for (var i = after + 1; i < t.steps.length; i++) {
      if (!_tourStepDone.contains(t.steps[i].id)) return i;
    }
    for (var i = 0; i <= after && i < t.steps.length; i++) {
      if (!_tourStepDone.contains(t.steps[i].id)) return i;
    }
    return null;
  }

  GuideMessage _tourMessage() {
    final t = tour!;
    final step = t.steps[tourIndex.clamp(0, t.steps.length - 1)];
    final section = step.sectionUid == null
        ? ''
        : 'In ${GuideKnowledge.sectionTitleFor(step.sectionUid!)}. ';
    return GuideMessage(
      id: 'tour.${t.id}.${step.id}',
      title: step.title,
      body: '$section${step.body}',
      priority: GuidePriority.workflow,
      anchorKey: step.targetKey,
    );
  }

  GuideMessage? _observeTour(GuideEvent event) {
    final t = tour;
    if (t == null) return null;

    final key = _advanceKey(event);
    if (key != null) {
      final matches = <int>[];
      for (var i = 0; i < t.steps.length; i++) {
        if (t.steps[i].advanceOn.contains(key)) matches.add(i);
      }
      if (matches.isNotEmpty) {
        final wasCurrent = matches.contains(tourIndex) && _tourShowingStep;
        for (final i in matches) {
          _tourStepDone.add(t.steps[i].id);
        }
        _persistTourProgress();
        if (wasCurrent) {
          final next = _firstIncomplete(after: tourIndex);
          if (next == null) {
            _finishTour();
            return current;
          }
          tourIndex = next;
          _tourShowingStep = true;
          current = _tourMessage();
          notifyListeners();
          return current;
        }
        // A valid action happened out of order. Explain what the user actually
        // did, keep that progress, then point at the next incomplete step
        // instead of snapping them back to the previous instruction.
        final used = t.steps[matches.first];
        final nextIdx = _firstIncomplete(after: matches.first);
        if (nextIdx == null) {
          _finishTour();
          return current;
        }
        tourIndex = nextIdx;
        _tourShowingStep = true;
        final nextStep = t.steps[nextIdx];
        current = GuideMessage(
          id: 'tour.${t.id}.adapted.${used.id}',
          title: used.title,
          body:
              '${used.body}${used.doneBody == null ? '' : ' ${used.doneBody}'} '
              'Noted - that step is done and your progress is kept. '
              'Next: ${nextStep.title}. ${nextStep.hint ?? nextStep.body}',
          priority: GuidePriority.workflow,
          anchorKey: nextStep.targetKey,
        );
        notifyListeners();
        return current;
      }
    }

    if (event.kind == GuideEventKind.navigation) {
      final idx = t.steps.indexWhere(
        (s) => s.sectionUid == event.id && !_tourStepDone.contains(s.id),
      );
      if (idx >= 0) {
        tourIndex = idx;
        _tourShowingStep = true;
        current = _tourMessage();
        notifyListeners();
        return current;
      }
    }

    if (event.kind == GuideEventKind.fieldFocus) {
      final focusKey = 'field:${event.fieldId ?? event.id}';
      final idx = t.steps.indexWhere((s) => s.advanceOn.contains(focusKey));
      if (idx >= 0) {
        _tourShowingStep = true;
        current = GuideMessage(
          id: 'tour.${t.id}.focus.${t.steps[idx].id}',
          title: t.steps[idx].title,
          body: t.steps[idx].body,
          priority: GuidePriority.workflow,
          anchorKey: t.steps[idx].targetKey,
        );
        notifyListeners();
        return current;
      }
    }
    return null;
  }

  static String? _advanceKey(GuideEvent e) {
    switch (e.kind) {
      case GuideEventKind.fieldChanged:
        return 'field:${e.fieldId ?? e.id}';
      case GuideEventKind.operationSucceeded:
        return 'done:${e.id}';
      case GuideEventKind.operationFailed:
        return 'failed:${e.id}';
      case GuideEventKind.navigation:
        return 'nav:${e.id}';
      case GuideEventKind.dialogOpened:
        return 'dialog:${e.id}';
      case GuideEventKind.tap:
      case GuideEventKind.toggle:
        return 'tap:${e.id}';
      case GuideEventKind.fieldFocus:
      case GuideEventKind.validationError:
      case GuideEventKind.dialogClosed:
        return null;
    }
  }

  void _persistTourProgress() {
    final t = tour;
    if (t == null || !t.isFullTour) return;
    final uid = _userId;
    if (uid == null) return;
    _savedTourSteps
      ..clear()
      ..addAll(_tourStepDone);
    _savedTourIndex = tourIndex;
    _persist('guide_tour_steps_$uid', _tourStepDone.join(','));
    _persist('guide_tour_index_$uid', '$tourIndex');
  }

  @visibleForTesting
  void resetForTest() {
    engine.reset();
    current = null;
    welcomeSeen = false;
    raiseTick = 0;
    tour = null;
    tourIndex = 0;
    _tourShowingStep = false;
    _tourStepDone.clear();
    _savedTourSteps.clear();
    _doneModules.clear();
    _savedTourIndex = 0;
    _fullTourDone = false;
    _userId = null;
    _saveSetting = null;
  }
}
