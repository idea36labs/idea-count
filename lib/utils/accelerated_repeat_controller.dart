import 'dart:async';

/// Manages a repeating callback whose interval accelerates over time.
///
/// Designed to decouple long-press repeat scheduling from UI widgets.
/// Each tick multiplies the active interval by [accelerationFactor] until
/// reaching [minInterval].
///
/// Owners must call [dispose] when the controller is no longer needed to
/// prevent active timer leaks.
class AcceleratedRepeatController {
  /// Initial delay between the first and second repeat ticks.
  final Duration initialInterval;

  /// Lower bound for the interval between consecutive ticks.
  final Duration minInterval;

  /// Multiplier applied to the current interval after each tick.
  ///
  /// Must be in the range `(0.0, 1.0]`. Smaller values accelerate faster.
  final double accelerationFactor;

  Timer? _timer;
  Duration _currentInterval;
  bool _isActive = false;
  bool _isDisposed = false;
  int _sessionId = 0;

  /// Creates an [AcceleratedRepeatController] with validated timing bounds.
  AcceleratedRepeatController({
    this.initialInterval = const Duration(milliseconds: 220),
    this.minInterval = const Duration(milliseconds: 50),
    this.accelerationFactor = 0.85,
  }) : assert(initialInterval > Duration.zero, 'initialInterval must be > 0'),
       assert(minInterval > Duration.zero, 'minInterval must be > 0'),
       assert(
         minInterval <= initialInterval,
         'minInterval must be <= initialInterval',
       ),
       assert(
         accelerationFactor > 0.0 && accelerationFactor <= 1.0,
         'accelerationFactor must be in (0.0, 1.0]',
       ),
       _currentInterval = initialInterval;

  /// Whether a repeat sequence is currently running.
  bool get isActive => _isActive;

  /// The interval scheduled for the next tick.
  Duration get currentInterval => _currentInterval;

  /// Starts repeating [onTick], invoking it immediately and then on an
  /// accelerating schedule until [stop] or [dispose] is called.
  ///
  /// Calling [start] while already active cancels the previous sequence.
  /// Calling [start] after [dispose] is a safe no-op.
  void start(void Function() onTick) {
    if (_isDisposed) return;

    stop();
    final session = ++_sessionId;
    _isActive = true;
    _currentInterval = initialInterval;

    onTick();

    if (!_isActive || _isDisposed || session != _sessionId) return;
    _scheduleNext(onTick, session);
  }

  /// Stops the active repeat sequence and cancels any pending timer.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _isActive = false;
    _sessionId++;
  }

  /// Permanently cancels any active timer and prevents future [start] calls.
  void dispose() {
    _isDisposed = true;
    stop();
  }

  void _scheduleNext(void Function() onTick, int session) {
    _timer = Timer(_currentInterval, () {
      if (!_isActive || _isDisposed || session != _sessionId) return;

      _currentInterval = _computeNextInterval(_currentInterval);
      onTick();

      if (!_isActive || _isDisposed || session != _sessionId) return;
      _scheduleNext(onTick, session);
    });
  }

  Duration _computeNextInterval(Duration current) {
    final nextMicros = (current.inMicroseconds * accelerationFactor).round();
    final minMicros = minInterval.inMicroseconds;
    return Duration(
      microseconds: nextMicros < minMicros ? minMicros : nextMicros,
    );
  }
}
