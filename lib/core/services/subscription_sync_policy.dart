/// Decision used when reconciling the local subscription cache with the
/// authoritative backend record.
///
/// The backend (`GET /sync/subscription`) is the source of truth. A local cache
/// is only ever *sent* to the backend once, to seed a shop that has no record
/// yet (first device / first ever pull). After that, sync is pull-only, so a
/// modified or stale local cache can never overwrite the server and can never
/// keep an old plan alive after a downgrade, cancellation or expiry.
class SubscriptionSyncDecision {
  /// Replace the local cache with the server record.
  final bool adoptRemote;

  /// Send the local record to the server to seed a missing server record.
  final bool pushLocal;

  const SubscriptionSyncDecision({
    required this.adoptRemote,
    required this.pushLocal,
  });
}

/// Pure decision function, kept free of I/O so it can be unit tested.
SubscriptionSyncDecision decideSubscriptionSync({
  required bool remotePresent,
  required bool localPresent,
  required bool serverSeeded,
}) {
  if (remotePresent) {
    return const SubscriptionSyncDecision(adoptRemote: true, pushLocal: false);
  }
  if (localPresent && !serverSeeded) {
    return const SubscriptionSyncDecision(adoptRemote: false, pushLocal: true);
  }
  return const SubscriptionSyncDecision(adoptRemote: false, pushLocal: false);
}
