import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/subscription_models.dart';
import 'database_service.dart';
import 'identity_service.dart';
import 'sync/api_auth_client.dart';
import 'sync/connection_service.dart';
import 'subscription_change.dart';
import 'subscription_sync_policy.dart';

class SubscriptionService extends ChangeNotifier {
  static final SubscriptionService _instance = SubscriptionService._internal();
  factory SubscriptionService() => _instance;
  SubscriptionService._internal();

  final _db = DatabaseService();
  ActiveSubscription? _current;
  Timer? _expirationTimer;

  ActiveSubscription? get current => _current;
  String? _shopId;

  bool _isInitializing = false;
  bool get isInitializing => _isInitializing;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  PendingPlanChange? _pendingChange;
  PendingPlanChange? get pendingChange => _pendingChange;

  String _pendingKey(String shopId) => 'subscription_pending_$shopId';

  /// True once [initialize] has finished, so callers can tell "no plan" apart
  /// from "the plan has not loaded yet".
  bool _isReady = false;
  bool get isReady => _isReady;

  /// Short durations are useful for exercising expiry, but production-length
  /// plans are the default so a plan bought for testing stays active.
  bool _testMode = false;
  void setTestMode(bool val) {
    _testMode = val;
    notifyListeners();
  }

  bool get testMode => _testMode;

  /// Test-only hook to control the loaded plan without touching the database.
  @visibleForTesting
  void debugSetState({ActiveSubscription? current, bool ready = true}) {
    _current = current;
    _isReady = ready;
    _isInitializing = false;
    notifyListeners();
  }

  /// Loads the local subscription, starts a trial when there is none, and
  /// reconciles with the backend. Safe to call more than once.
  Future<void> initialize(String shopId) async {
    if (_isInitializing) return;
    if (_shopId != null && _shopId != shopId) {
      // A different shop on the same install must never inherit the old plan.
      _current = null;
      _pendingChange = null;
      _isReady = false;
    }
    if (_current != null && _shopId == shopId && _isReady) {
      // Already loaded. Still reconcile with the backend so a long-running or
      // restarted session never displays outdated plan data.
      await _syncWithServer(shopId);
      _startExpirationTimer();
      return;
    }

    _isInitializing = true;
    _shopId = shopId;
    notifyListeners();
    try {
      await _loadSubscription(shopId);
      await _loadPendingChange(shopId);
      await _applyDuePendingChange(shopId);

      // 1. Reconcile with the authoritative backend record (or seed the backend
      // from this device when the shop has no record yet).
      await _syncWithServer(shopId);

      // 2. Only start a trial when neither side knows about a plan.
      if (_current == null) {
        await startTrial(shopId);
        final trial = _current;
        if (trial != null) {
          await _pushRemote(shopId, _remotePayload(trial));
        }
      } else {
        _startExpirationTimer();
      }
    } finally {
      _isInitializing = false;
      _isReady = true;
      notifyListeners();
    }
  }

  Future<void> _loadSubscription(String shopId) async {
    final results = await _db.query('subscriptions',
        where: 'shopId = ?',
        orderBy: 'activationDate DESC',
        limit: 1,
        whereArgs: [shopId]);
    if (results.isNotEmpty) {
      _current = ActiveSubscription.fromMap(results.first);
      notifyListeners();
    } else if (_current != null) {
      // The row was removed (cancellation pulled from the backend). Do not keep
      // serving the old in-memory plan.
      _current = null;
      notifyListeners();
    }
  }

  Future<void> startTrial(String shopId) async {
    final now = DateTime.now();
    // 5 minutes in test mode, 7 days otherwise.
    final expiry = now
        .add(_testMode ? const Duration(minutes: 5) : const Duration(days: 7));

    final data = {
      'shopId': shopId,
      'plan': SubscriptionPlan.trial.name.toLowerCase(),
      'activationDate': now.toIso8601String(),
      'expiryDate': expiry.toIso8601String(),
      'addOns': '[]',
      'isTrial': 1,
      'userLimit': 3,
      'branchLimit': 1,
    };

    await _db.saveSubscription(data);
    _current = ActiveSubscription.fromMap(data);
    _shopId = shopId;
    _isReady = true;
    _startExpirationTimer();
    notifyListeners();
  }

  Future<void> activateSubscription(String shopId, SubscriptionPlan plan,
      {List<SubscriptionAddOn> addOns = const [],
      BillingCycle cycle = BillingCycle.monthly}) async {
    final now = DateTime.now();
    // 5 minutes for payment testing, otherwise the purchased term.
    final termDays = cycle.isYearly ? 365 : 30;
    final expiry = now.add(_testMode
        ? const Duration(minutes: 5)
        : Duration(days: termDays));

    final uLimit = userLimitFor(plan, addOns);
    final bLimit = branchLimitFor(plan, addOns);

    final data = {
      'shopId': shopId,
      'plan': plan.name.toLowerCase(),
      'activationDate': now.toIso8601String(),
      'expiryDate': expiry.toIso8601String(),
      'addOns': jsonEncode(addOns.map((e) => e.name).toList()),
      'isTrial': 0,
      'userLimit': uLimit,
      'branchLimit': bLimit,
    };

    await _db.saveSubscription(data);
    _current = ActiveSubscription.fromMap(data);
    _shopId = shopId;
    _isReady = true;
    _startExpirationTimer();
    notifyListeners();

    // Share the new plan with the backend/other devices without making the
    // checkout wait on the network.
    unawaited(_syncWithServer(shopId));
  }

  /// Quotes a change without applying it.
  PlanChangeQuote quoteChange({
    required SubscriptionPlan plan,
    List<SubscriptionAddOn> addOns = const [],
  }) {
    return quotePlanChange(
      current: _current,
      targetPlan: plan,
      targetAddOns: addOns,
    );
  }

  /// Applies a plan change.
  ///
  /// Every change takes effect immediately: upgrades charge the full new price
  /// today, downgrades cost nothing today. A downgrade is blocked when the shop
  /// already has more users or branches than the lower plan allows. The renewal
  /// date never moves.
  Future<PlanChangeQuote> changePlan({
    required String shopId,
    required SubscriptionPlan plan,
    List<SubscriptionAddOn> addOns = const [],
    BillingCycle cycle = BillingCycle.monthly,
  }) async {
    final quote = quoteChange(plan: plan, addOns: addOns);

    // Downgrades apply right away too, as long as the shop already fits the
    // smaller plan's seat and branch limits.
    if (quote.kind == PlanChangeKind.downgrade) {
      await _assertUsageFits(shopId, quote);
    }

    final now = DateTime.now();
    final current = _current;
    final keepExpiry = current != null && current.expiryDate.isAfter(now);
    final termStart = keepExpiry ? current.expiryDate : now;
    await _persistPlan(
      shopId: shopId,
      plan: plan,
      addOns: addOns,
      expiry: cycle.isYearly
          ? termStart.add(const Duration(days: 365))
          : (keepExpiry ? current.expiryDate : now.add(const Duration(days: 30))),
    );
    return quote;
  }

  /// Kept for callers that only ever buy or raise a plan.
  Future<void> upgrade(
      {required String shopId,
      required SubscriptionPlan plan,
      List<SubscriptionAddOn> addOns = const []}) async {
    await changePlan(shopId: shopId, plan: plan, addOns: addOns);
  }

  Future<void> cancelPendingChange(String shopId) async {
    _pendingChange = null;
    await _savePending(shopId);
    notifyListeners();
    final current = _current;
    if (current != null) {
      unawaited(_pushRemote(shopId, _remotePayload(current)));
    }
  }

  Future<void> _savePending(String shopId) async {
    final pending = _pendingChange;
    await _db.saveSetting(
        _pendingKey(shopId), pending == null ? '' : jsonEncode(pending.toJson()));
  }

  Future<void> _loadPendingChange(String shopId) async {
    try {
      final rows = await _db.query('settings',
          where: 'key = ?', whereArgs: [_pendingKey(shopId)], limit: 1);
      if (rows.isNotEmpty) {
        _pendingChange =
            PendingPlanChange.fromJson(rows.first['value']?.toString());
        notifyListeners();
      }
    } catch (_) {
      // A missing settings row simply means there is no scheduled change.
    }
  }

  Future<void> _applyDuePendingChange(String shopId) async {
    final pending = _pendingChange;
    if (pending == null) return;
    final now = DateTime.now();
    if (pending.effectiveDate.isAfter(now)) return;
    await _persistPlan(
      shopId: shopId,
      plan: pending.plan,
      addOns: pending.addOns,
      expiry: now.add(const Duration(days: 30)),
    );
  }

  Future<void> _persistPlan({
    required String shopId,
    required SubscriptionPlan plan,
    required List<SubscriptionAddOn> addOns,
    required DateTime expiry,
  }) async {
    final now = DateTime.now();
    final data = {
      'shopId': shopId,
      'plan': plan.name.toLowerCase(),
      'activationDate': now.toIso8601String(),
      'expiryDate': expiry.toIso8601String(),
      'addOns': jsonEncode(addOns.map((e) => e.name).toList()),
      'isTrial': 0,
      'userLimit': userLimitFor(plan, addOns),
      'branchLimit': branchLimitFor(plan, addOns),
    };
    await _db.saveSubscription(data);
    _current = ActiveSubscription.fromMap(data);
    _shopId = shopId;
    _isReady = true;
    _pendingChange = null;
    await _savePending(shopId);
    _startExpirationTimer();
    notifyListeners();
    // Explicit plan change: push it now; a failed push is queued and retried.
    final changed = _current;
    if (changed != null) {
      unawaited(_pushRemote(shopId, _remotePayload(changed)));
    }
  }

  Future<void> _assertUsageFits(String shopId, PlanChangeQuote quote) async {
    try {
      final users =
          await _db.query('users', where: 'shopId = ?', whereArgs: [shopId]);
      final branches =
          await _db.query('branches', where: 'shopId = ?', whereArgs: [shopId]);
      if (users.length > quote.userLimit) {
        throw PlanChangeException(
            'This shop has ${users.length} users but the '
            '${quote.targetPlan.name} plan allows ${quote.userLimit}. '
            'Remove users before downgrading.');
      }
      if (branches.length > quote.branchLimit) {
        throw PlanChangeException(
            'This shop has ${branches.length} branches but the '
            '${quote.targetPlan.name} plan allows ${quote.branchLimit}. '
            'Remove branches before downgrading.');
      }
    } on PlanChangeException {
      rethrow;
    } catch (_) {
      // If usage cannot be counted, do not block the change.
    }
  }

  /// Pulls the backend copy and keeps whichever side expires later.
  Future<void> refresh() async {
    final shopId = _shopId;
    if (shopId == null) return;
    await _applyDuePendingChange(shopId);
    await _syncWithServer(shopId);
  }

  ApiAuthClient _client() => ApiAuthClient(
        baseUrl: ConnectionService().baseUrl,
        identityService: IdentityService(_db),
      );

  String _seededKey(String shopId) => 'subscription_server_seeded_$shopId';
  String _pendingPushKey(String shopId) => 'subscription_push_pending_$shopId';

  /// Sends an explicit, device-authored plan change (upgrade, downgrade,
  /// add-on change or cancellation). The backend applies it even when the new
  /// term ends earlier. A failed push is queued and retried by the next pull,
  /// so offline plan changes still reach the server.
  Future<bool> _pushRemote(
      String shopId, Map<String, dynamic> payload) async {
    try {
      await _client().saveSubscriptionRemote(payload, replace: true);
      await _db.saveSetting(_pendingPushKey(shopId), '');
      await _db.saveSetting(_seededKey(shopId), 'true');
      return true;
    } catch (e) {
      debugPrint('[SUBSCRIPTION SYNC] push failed (queued for retry): $e');
      try {
        await _db.saveSetting(_pendingPushKey(shopId), jsonEncode(payload));
      } catch (_) {}
      return false;
    }
  }

  Future<void> _flushPendingPush(String shopId) async {
    try {
      final raw = await _db.getSetting(_pendingPushKey(shopId));
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        await _pushRemote(shopId, Map<String, dynamic>.from(decoded));
      }
    } catch (e) {
      debugPrint('[SUBSCRIPTION SYNC] pending push flush failed: $e');
    }
  }

  /// Pulls the authoritative subscription and updates the local cache.
  ///
  /// * Server record present -> always adopted (upgrades, downgrades, add-ons,
  ///   expiries and cancellations all replace the local copy).
  /// * Server record missing and never seeded -> this device seeds it once.
  /// * Server record missing after seeding -> keep the cached non-trial plan
  ///   (display/offline continuity); only an explicit server answer may
  ///   downgrade it.
  /// * Backend unreachable -> cache preserved untouched.
  Future<void> _syncWithServer(String shopId) async {
    if (_isSyncing) return;
    _isSyncing = true;
    notifyListeners();
    try {
      await _flushPendingPush(shopId);

      final client = _client();
      Map<String, dynamic> response;
      try {
        response = await client.getSubscriptionRemote();
      } catch (e) {
        // Temporary backend unavailability must not corrupt local records.
        debugPrint('[SUBSCRIPTION SYNC] pull failed (cache preserved): $e');
        return;
      }

      final remoteRaw = response['subscription'];
      final remote = remoteRaw is Map
          ? Map<String, dynamic>.from(remoteRaw)
          : null;
      final seeded = (await _db.getSetting(_seededKey(shopId))) == 'true';

      final decision = decideSubscriptionSync(
        remotePresent: remote != null,
        localPresent: _current != null,
        serverSeeded: seeded,
      );

      if (decision.pushLocal) {
        final local = _current;
        if (local != null) {
          await _pushRemote(shopId, _remotePayload(local));
        }
        return;
      }

      if (remote != null) {
        await _applyRemote(shopId, remote);
        await _db.saveSetting(_seededKey(shopId), 'true');
        return;
      }

      if (_current != null && !_current!.isTrial) {
        // The backend answered, but it has no subscription record for this
        // business. That is *not* proof that the account is on a trial: a
        // partially migrated row, a business-scoped read that came back empty
        // or a cancelled record all look the same from here. Wiping a paid
        // plan to Trial on that silence is what made Enterprise/Business shops
        // revert after a restart. Keep the cached plan (display + offline
        // continuity) and let the next successful pull carry the truth.
        debugPrint(
            '[SUBSCRIPTION SYNC] backend reported no plan for $shopId — keeping cached ${_current!.plan.name}');
        if (!seeded) {
          // This device has never seeded the backend: publish the plan it
          // already holds so the other devices can pull it.
          await _pushRemote(shopId, _remotePayload(_current!));
        }
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> _applyRemote(
      String shopId, Map<String, dynamic> remote) async {
    final remoteExpiry =
        DateTime.tryParse(remote['expiryDate']?.toString() ?? '');
    if (remoteExpiry == null) {
      // An incomplete record must never wipe a usable local plan.
      return;
    }

    final remotePlan = (remote['plan'] ?? '').toString().toLowerCase();
    final remoteUserLimit = (remote['userLimit'] as num?)?.toInt() ?? 3;
    final remoteBranchLimit = (remote['branchLimit'] as num?)?.toInt() ?? 1;
    final remoteAddOns = _addOnSignatureFromRemote(remote['addOns']);
    final local = _current;

    final unchanged = local != null &&
        local.plan.name.toLowerCase() == remotePlan &&
        local.expiryDate.toUtc().isAtSameMomentAs(remoteExpiry.toUtc()) &&
        local.userLimit == remoteUserLimit &&
        local.branchLimit == remoteBranchLimit &&
        _addOnSignature(local.addOns) == remoteAddOns;

    if (!unchanged) {
      final data = _localRowFromRemote(shopId, remote);
      await _db.saveSubscription(data);
      await _loadSubscription(shopId);
      _startExpirationTimer();
      notifyListeners();
      debugPrint(
          '[SUBSCRIPTION SYNC] adopted backend plan=$remotePlan expiry=${remoteExpiry.toIso8601String()}');
    }

    // Scheduled changes are part of the authoritative record as well.
    final remotePending = _pendingFromRemote(remote);
    if (remotePending != null &&
        (_pendingChange == null ||
            !_pendingChange!.effectiveDate
                .isAtSameMomentAs(remotePending.effectiveDate))) {
      _pendingChange = remotePending;
      await _savePending(shopId);
      notifyListeners();
    }
  }

  String _addOnSignature(Iterable<SubscriptionAddOn> addOns) {
    final names = addOns.map((e) => e.name).toList()..sort();
    return names.join(',');
  }

  String _addOnSignatureFromRemote(Object? raw) {
    Iterable<dynamic> names = const [];
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        names = (jsonDecode(raw) as List?) ?? const [];
      } catch (_) {
        names = const [];
      }
    } else if (raw is List) {
      names = raw;
    }
    final list = names.map((e) => e.toString()).toList()..sort();
    return list.join(',');
  }

  Map<String, dynamic> _remotePayload(ActiveSubscription sub) => {
        'plan': sub.plan.name.toLowerCase(),
        'activationDate': sub.activationDate.toUtc().toIso8601String(),
        'expiryDate': sub.expiryDate.toUtc().toIso8601String(),
        'addOns': jsonEncode(sub.addOns.map((e) => e.name).toList()),
        'isTrial': sub.isTrial,
        'userLimit': sub.userLimit,
        'branchLimit': sub.branchLimit,
        'pendingPlan': _pendingChange?.plan.name.toLowerCase(),
        'pendingAddOns': _pendingChange == null
            ? null
            : jsonEncode(
                _pendingChange!.addOns.map((a) => a.name).toList()),
        'pendingEffectiveDate':
            _pendingChange?.effectiveDate.toUtc().toIso8601String(),
        'pendingPrice': _pendingChange?.monthlyPrice,
      };

  PendingPlanChange? _pendingFromRemote(Object? remote) {
    if (remote is! Map) return null;
    final planName = remote['pendingPlan']?.toString();
    final effective =
        DateTime.tryParse(remote['pendingEffectiveDate']?.toString() ?? '');
    if (planName == null || planName.isEmpty || effective == null) return null;
    final plan = SubscriptionPlan.values.firstWhere(
      (p) => p.name.toLowerCase() == planName.toLowerCase(),
      orElse: () => SubscriptionPlan.none,
    );
    if (plan == SubscriptionPlan.none) return null;
    final addOns = <SubscriptionAddOn>[];
    final rawAddOns = remote['pendingAddOns'];
    Iterable<dynamic> names = const [];
    if (rawAddOns is String && rawAddOns.trim().isNotEmpty) {
      try {
        names = (jsonDecode(rawAddOns) as List?) ?? const [];
      } catch (_) {
        names = const [];
      }
    } else if (rawAddOns is List) {
      names = rawAddOns;
    }
    for (final name in names) {
      for (final candidate in SubscriptionAddOn.values) {
        if (candidate.name == name) addOns.add(candidate);
      }
    }
    return PendingPlanChange(
      plan: plan,
      addOns: addOns,
      effectiveDate: effective,
      monthlyPrice: (remote['pendingPrice'] as num?)?.toDouble() ??
          monthlyPriceFor(plan, addOns),
    );
  }

  Map<String, dynamic> _localRowFromRemote(
      String shopId, Map<String, dynamic> remote) {
    final rawAddOns = remote['addOns'] ?? '[]';
    final addOns = rawAddOns is List ? jsonEncode(rawAddOns) : rawAddOns.toString();
    final activation =
        DateTime.tryParse(remote['activationDate']?.toString() ?? '') ??
            DateTime.now();
    return {
      'shopId': shopId,
      'plan': (remote['plan'] ?? 'trial').toString().toLowerCase(),
      'activationDate': activation.toIso8601String(),
      'expiryDate': remote['expiryDate'].toString(),
      'addOns': addOns,
      'isTrial': remote['isTrial'] == true || remote['isTrial'] == 1,
      'userLimit': remote['userLimit'] ?? 3,
      'branchLimit': remote['branchLimit'] ?? 1,
    };
  }

  String _lastRemainingSignature = '';

  /// Countdown ticker.
  ///
  /// This used to call notifyListeners() every second for the whole app
  /// lifetime, waking every subscription listener once per second. It now only
  /// notifies when the value a user can actually see changes (seconds while
  /// under five minutes, minutes otherwise) and only while something listens.
  void _startExpirationTimer() {
    _expirationTimer?.cancel();
    _lastRemainingSignature = '';
    if (_current == null || _current!.isExpired) return;

    _expirationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final sub = _current;
      if (sub == null) {
        timer.cancel();
        return;
      }

      final remaining = sub.remainingTime;
      final signature = remaining.inMinutes < 5
          ? 's${remaining.inSeconds}'
          : 'm${remaining.inMinutes}';

      if (signature != _lastRemainingSignature) {
        _lastRemainingSignature = signature;
        if (hasListeners) notifyListeners();
      }

      if (sub.isExpired) timer.cancel();
    });
  }

  /// Cancels the plan locally and on the backend so it does not come back
  /// on the next sync.
  Future<void> cancelSubscription(String shopId) async {
    clear();
    try {
      await _client().cancelSubscriptionRemote();
    } catch (e) {
      debugPrint('[SUBSCRIPTION SYNC] cancel failed: $e');
    }
    await startTrial(shopId);
    final trial = _current;
    if (trial != null) {
      unawaited(_pushRemote(shopId, _remotePayload(trial)));
    }
  }

  void clear() {
    _current = null;
    _shopId = null;
    _pendingChange = null;
    _isReady = false;
    _expirationTimer?.cancel();
    _expirationTimer = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _expirationTimer?.cancel();
    super.dispose();
  }
}

// Global instance for easier access in UI
final subscriptionService = SubscriptionService();
