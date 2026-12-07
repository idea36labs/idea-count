/// Drops excessive synchronous or asynchronous calls without queuing them.
///
/// Enforces a minimum [minInterval] between accepted executions and blocks
/// concurrent re-entry while an asynchronous call from [tryRunAsync] is still
/// in flight. This prevents platform-channel or hardware-service backlogs
/// during high-frequency UI interactions.
class RateLimiter {
  /// Minimum time that must elapse between two accepted executions.
  final Duration minInterval;

  final DateTime Function() _now;
  DateTime? _lastTriggeredAt;
  bool _isInFlight = false;

  /// Creates a [RateLimiter] with a non-negative [minInterval].
  ///
  /// An optional [now] clock provider can be injected for deterministic tests.
  RateLimiter({
    required this.minInterval,
    DateTime Function()? now,
  }) : assert(!minInterval.isNegative, 'minInterval must be >= 0'),
       _now = now ?? DateTime.now;

  /// Whether an asynchronous action started via [tryRunAsync] is still running.
  bool get isInFlight => _isInFlight;

  /// Executes [action] if not in flight and outside [minInterval].
  ///
  /// Returns `true` when [action] was executed, or `false` when dropped.
  bool tryRun(void Function() action) {
    final now = _now();
    if (_isInFlight || _isCoolingDown(now)) {
      return false;
    }

    _lastTriggeredAt = now;
    action();
    return true;
  }

  /// Executes [action] if not in flight and outside [minInterval].
  ///
  /// Calls arriving while [action] is still running are dropped immediately
  /// instead of queued. Returns `true` if [action] ran, or `false` if dropped.
  Future<bool> tryRunAsync(Future<void> Function() action) async {
    final now = _now();
    if (_isInFlight || _isCoolingDown(now)) {
      return false;
    }

    _isInFlight = true;
    _lastTriggeredAt = now;
    try {
      await action();
    } finally {
      _isInFlight = false;
    }
    return true;
  }

  /// Clears the cooldown timestamp so the next eligible call runs immediately.
  void reset() {
    _lastTriggeredAt = null;
  }

  bool _isCoolingDown(DateTime now) {
    final last = _lastTriggeredAt;
    if (last == null || minInterval == Duration.zero) {
      return false;
    }

    final elapsed = now.difference(last);
    // Treat negative elapsed times (system clock adjustments) as expired.
    return !elapsed.isNegative && elapsed < minInterval;
  }
}
