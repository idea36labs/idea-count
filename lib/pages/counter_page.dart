import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../widgets/counter_button.dart';
import '../widgets/counter_display.dart';
import '../widgets/reset_confirmation_dialog.dart';
import '../services/i_counter_storage.dart';
import '../services/i_sound_service.dart';
import '../utils/accelerated_repeat_controller.dart';
import '../utils/rate_limiter.dart';

/// Main screen of Idea Count.
///
/// Responsible for:
/// - displaying the current counter value;
/// - controlling the counter state;
/// - organizing the visual elements of the screen.
///
/// Since the application is simple, state management will be handled
/// using StatefulWidget + setState().
class CounterPage extends StatefulWidget {
  /// The shared [ISoundService] instance injected from [main].
  final ISoundService soundService;

  /// The storage backend injected from [main].
  ///
  /// Accepts any [ICounterStorage] implementation, enabling in-memory
  /// fakes to be used in tests without touching widget code.
  final ICounterStorage storageService;

  /// Default constructor for the screen.
  const CounterPage({super.key, required this.soundService, required this.storageService});

  @override
  State<CounterPage> createState() => _CounterPageState();
}

/// Internal state of CounterPage.
///
/// Holds the current counter value and updates the interface
/// whenever this value changes.
///
/// The counter is bounded to the interval [_kMinCount, _kMaxCount].
/// Mutations that would exceed either bound are silently ignored —
/// no state update, persistence, or audio is triggered in those cases.
class _CounterPageState extends State<CounterPage> {
  static const int _kMinCount = 0;
  static const int _kMaxCount = 9999;
  static const Duration _kRepeatFeedbackInterval = Duration(milliseconds: 90);

  final AcceleratedRepeatController _repeatController =
      AcceleratedRepeatController();
  final RateLimiter _repeatFeedbackLimiter = RateLimiter(
    minInterval: _kRepeatFeedbackInterval,
  );

  int _count = 0;
  bool _hasUnsavedRepeatChanges = false;

  @override
  void initState() {
    super.initState();
    _loadCounter();
  }

  @override
  void dispose() {
    _stopRepeat();
    _repeatController.dispose();
    widget.soundService.dispose();
    super.dispose();
  }

  Future<void> _loadCounter() async {
    final value = await widget.storageService.loadCounter();
    if (!mounted) return;
    setState(() {
      // Clamp guards against corrupted or out-of-range persisted data.
      _count = value.clamp(_kMinCount, _kMaxCount);
    });
  }

  Future<void> _saveCounter(int value) async {
    await widget.storageService.saveCounter(value);
  }

  bool _stepCounter(
    int delta, {
    required bool persist,
    required bool playFeedback,
  }) {
    if (!mounted) return false;
    final newCount = (_count + delta).clamp(_kMinCount, _kMaxCount);
    if (newCount == _count) return false;

    setState(() => _count = newCount);
    if (persist) {
      _saveCounter(newCount);
    }
    if (playFeedback) {
      if (delta > 0) {
        widget.soundService.playIncrement();
      } else {
        widget.soundService.playDecrement();
      }
    }
    return true;
  }

  void _increment() => _stepCounter(1, persist: true, playFeedback: true);

  void _decrement() => _stepCounter(-1, persist: true, playFeedback: true);

  void _startIncrementRepeat() => _startRepeat(1);

  void _startDecrementRepeat() => _startRepeat(-1);

  void _startRepeat(int delta) {
    _repeatFeedbackLimiter.reset();
    _repeatController.start(() {
      final didChange = _stepCounter(delta, persist: false, playFeedback: false);
      if (!didChange) {
        _stopRepeat();
        return;
      }

      _hasUnsavedRepeatChanges = true;
      _triggerRepeatFeedback(delta);

      final hitBound =
          (delta > 0 && _count >= _kMaxCount) ||
          (delta < 0 && _count <= _kMinCount);
      if (hitBound) {
        _stopRepeat();
      }
    });
  }

  void _triggerRepeatFeedback(int delta) {
    unawaited(
      _repeatFeedbackLimiter.tryRunAsync(() async {
        final soundFuture = delta > 0
            ? widget.soundService.playIncrement()
            : widget.soundService.playDecrement();
        await Future.wait<void>([
          _safeRun(HapticFeedback.selectionClick),
          _safeRun(() => soundFuture),
        ]);
      }),
    );
  }

  Future<void> _safeRun(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  void _stopRepeat() {
    _repeatController.stop();
    _repeatFeedbackLimiter.reset();
    if (_hasUnsavedRepeatChanges) {
      _hasUnsavedRepeatChanges = false;
      _saveCounter(_count);
    }
  }

  void _showResetConfirmationDialog() {
    _stopRepeat();
    showDialog<void>(
      context: context,
      builder: (_) => ResetConfirmationDialog(onConfirm: _reset),
    );
  }

  void _reset() {
    _repeatController.stop();
    _hasUnsavedRepeatChanges = false;
    setState(() => _count = 0);
    _saveCounter(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                'IDEA COUNT',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: Color(0xFF1A1A1A),
                ),
              ),
            ),
            Expanded(
              child: Center(child: CounterDisplay(count: _count)),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 40, left: 24, right: 24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CounterButton(
                        icon: Icons.remove,
                        onPressed: _decrement,
                        onLongPressStart: _startDecrementRepeat,
                        onLongPressEnd: _stopRepeat,
                      ),
                      const SizedBox(width: 32),
                      CounterButton(
                        icon: Icons.add,
                        onPressed: _increment,
                        onLongPressStart: _startIncrementRepeat,
                        onLongPressEnd: _stopRepeat,
                        isPrimary: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _showResetConfirmationDialog,
                    style: OutlinedButton.styleFrom(
                      fixedSize: const Size(120, 30),
                      side: const BorderSide(
                        color: Color(0xFFE0E0E0),
                        width: 1,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text(
                      'RESET COUNT',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: Color(0xFF5B4300),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
