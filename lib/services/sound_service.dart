import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import '../utils/rate_limiter.dart';
import 'i_sound_service.dart';

/// Manages pre-buffered audio playback for UI interaction sounds.
///
/// Uses [AudioPool] with [PlayerMode.lowLatency] (Android SoundPool) to
/// minimize initialization and playback latency on rapid repeated triggers.
/// Each sound has its own pool with up to 4 concurrent players.
///
/// Must call [dispose] when the owning widget is unmounted.
class SoundService implements ISoundService {
  static const double _volume = 0.55;

  /// Duration of each WAV asset — used to auto-return players to the pool
  /// since [PlayerMode.lowLatency] does not fire [onPlayerComplete].
  static const Duration _soundDuration = Duration(milliseconds: 75);

  /// Minimum spacing between starts on the same pool to prevent SoundPool
  /// saturation while preserving responsiveness on rapid taps.
  static const Duration _minPlayInterval = Duration(milliseconds: 50);

  /// Pre-buffered pool for the increment sound.
  late final Future<AudioPool> _incrementPool;

  /// Pre-buffered pool for the decrement sound.
  late final Future<AudioPool> _decrementPool;

  final RateLimiter _incrementLimiter = RateLimiter(
    minInterval: _minPlayInterval,
  );
  final RateLimiter _decrementLimiter = RateLimiter(
    minInterval: _minPlayInterval,
  );
  final Set<Timer> _stopTimers = <Timer>{};
  bool _isDisposed = false;

  SoundService() {
    _incrementPool = AudioPool.create(
      source: AssetSource('sounds/increment.wav'),
      minPlayers: 1,
      maxPlayers: 4,
      // lowLatency maps to Android SoundPool: audio is loaded into RAM,
      // making resume() near-instantaneous after the first setSource call.
      playerMode: PlayerMode.lowLatency,
    );
    _decrementPool = AudioPool.create(
      source: AssetSource('sounds/decrement.wav'),
      minPlayers: 1,
      maxPlayers: 4,
      playerMode: PlayerMode.lowLatency,
    );
  }

  /// Plays the increment (higher-pitch) sound effect.
  ///
  /// Drops overlapping triggers while a start IPC call is still in flight or
  /// within [_minPlayInterval], failing silently on audio errors.
  @override
  Future<void> playIncrement() =>
      _playFromPool(_incrementPool, _incrementLimiter);

  /// Plays the decrement (lower-pitch) sound effect.
  ///
  /// Drops overlapping triggers while a start IPC call is still in flight or
  /// within [_minPlayInterval], failing silently on audio errors.
  @override
  Future<void> playDecrement() =>
      _playFromPool(_decrementPool, _decrementLimiter);

  Future<void> _playFromPool(
    Future<AudioPool> poolFuture,
    RateLimiter limiter,
  ) async {
    if (_isDisposed) return;

    await limiter.tryRunAsync(() async {
      try {
        final pool = await poolFuture;
        if (_isDisposed) return;

        final stop = await pool.start(volume: _volume);
        if (_isDisposed) {
          await stop();
          return;
        }

        // lowLatency mode does not fire onPlayerComplete, so we manually
        // schedule the stop callback to return the player to the pool.
        late final Timer timer;
        timer = Timer(_soundDuration, () {
          _stopTimers.remove(timer);
          if (!_isDisposed) {
            unawaited(stop().catchError((_) {}));
          }
        });
        _stopTimers.add(timer);
      } catch (_) {}
    });
  }

  /// Releases all audio resources held by this service.
  ///
  /// Must be called inside the owner's [dispose] lifecycle method.
  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;

    for (final timer in _stopTimers) {
      timer.cancel();
    }
    _stopTimers.clear();

    try {
      await (await _incrementPool).dispose();
    } catch (_) {}
    try {
      await (await _decrementPool).dispose();
    } catch (_) {}
  }
}
