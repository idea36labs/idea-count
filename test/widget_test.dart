import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:idea_count/pages/counter_page.dart';
import 'package:idea_count/services/i_counter_storage.dart';
import 'package:idea_count/services/i_sound_service.dart';
import 'package:idea_count/theme/app_theme.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// In-memory [ICounterStorage] — no platform plugin, no I/O.
final class _FakeStorage implements ICounterStorage {
  int _value;
  int saveCount = 0;

  _FakeStorage([int initialValue = 0]) : _value = initialValue;

  @override
  Future<int> loadCounter() async => _value;

  @override
  Future<bool> saveCounter(int value) async {
    _value = value;
    saveCount++;
    return true;
  }
}

/// No-op [ISoundService] — prevents native AudioPool initialisation in tests.
final class _FakeSoundService implements ISoundService {
  int incrementCalls = 0;
  int decrementCalls = 0;
  Completer<void>? pendingPlay;

  @override
  Future<void> playIncrement() async {
    incrementCalls++;
    await pendingPlay?.future;
  }

  @override
  Future<void> playDecrement() async {
    decrementCalls++;
    await pendingPlay?.future;
  }

  @override
  Future<void> dispose() async {}
}

// ---------------------------------------------------------------------------
// Helper
// ---------------------------------------------------------------------------

/// Builds a [CounterPage] wrapped in [MaterialApp] with injectable fakes.
Widget _buildCounter({ICounterStorage? storage, ISoundService? sound}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: CounterPage(
      storageService: storage ?? _FakeStorage(),
      soundService: sound ?? _FakeSoundService(),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('CounterPage — initial state', () {
    testWidgets('displays 0 when no value is persisted', (tester) async {
      await tester.pumpWidget(_buildCounter());
      await tester.pump(); // settle async _loadCounter
      expect(find.text('0'), findsOneWidget);
    });

    testWidgets('loads persisted value from storage on init', (tester) async {
      await tester.pumpWidget(_buildCounter(storage: _FakeStorage(42)));
      await tester.pump();
      expect(find.text('42'), findsOneWidget);
    });

    testWidgets('clamps stored value above max to 9999', (tester) async {
      await tester.pumpWidget(_buildCounter(storage: _FakeStorage(99999)));
      await tester.pump();
      expect(find.text('9999'), findsOneWidget);
    });

    testWidgets('clamps stored value below min to 0', (tester) async {
      await tester.pumpWidget(_buildCounter(storage: _FakeStorage(-5)));
      await tester.pump();
      expect(find.text('0'), findsOneWidget);
    });
  });

  group('CounterPage — increment', () {
    testWidgets('increments counter on + tap', (tester) async {
      await tester.pumpWidget(_buildCounter());
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();

      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('does not increment above 9999', (tester) async {
      await tester.pumpWidget(_buildCounter(storage: _FakeStorage(9999)));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();

      expect(find.text('9999'), findsOneWidget);
    });

    testWidgets('persists incremented value to storage', (tester) async {
      final storage = _FakeStorage(0);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();

      expect(storage._value, 1);
    });
  });

  group('CounterPage — decrement', () {
    testWidgets('decrements counter on - tap', (tester) async {
      await tester.pumpWidget(_buildCounter(storage: _FakeStorage(5)));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();

      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('does not decrement below 0', (tester) async {
      await tester.pumpWidget(_buildCounter());
      await tester.pump();

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();

      expect(find.text('0'), findsOneWidget);
    });

    testWidgets('persists decremented value to storage', (tester) async {
      final storage = _FakeStorage(3);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();

      expect(storage._value, 2);
    });
  });

  group('CounterPage — accelerated long press', () {
    testWidgets('accelerates increment while holding + and persists on release', (
      tester,
    ) async {
      final storage = _FakeStorage(0);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add)),
      );

      // Advance past long-press recognition, then hold for 1 second.
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('1'), findsOneWidget);
      expect(storage.saveCount, 0);

      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Accelerated cadence produces more ticks than a flat 220ms interval.
      expect(storage.saveCount, 0);

      await gesture.up();
      await tester.pumpAndSettle();

      final persistedValue = storage._value;
      expect(persistedValue, greaterThan(6));
      expect(find.text('$persistedValue'), findsOneWidget);
      expect(storage.saveCount, 1);

      // Ensure no stray timers fire after release.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('$persistedValue'), findsOneWidget);
      expect(storage.saveCount, 1);
    });

    testWidgets('decrements while holding - and stops automatically at 0', (
      tester,
    ) async {
      final storage = _FakeStorage(3);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.remove)),
      );

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('0'), findsOneWidget);
      expect(storage._value, 0);
      expect(storage.saveCount, 1);

      // Holding longer at the lower bound triggers no extra writes.
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('0'), findsOneWidget);
      expect(storage.saveCount, 1);
    });

    testWidgets('stops automatically at 9999 while holding +', (tester) async {
      final storage = _FakeStorage(9997);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add)),
      );

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('9999'), findsOneWidget);
      expect(storage._value, 9999);
      expect(storage.saveCount, 1);

      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('9999'), findsOneWidget);
      expect(storage.saveCount, 1);
    });

    testWidgets('stops repeat and persists when pointer is canceled', (
      tester,
    ) async {
      final storage = _FakeStorage(0);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add)),
      );

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('2'), findsOneWidget);

      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(storage._value, 2);
      expect(storage.saveCount, 1);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('disposing during long press cancels timers and persists', (
      tester,
    ) async {
      final storage = _FakeStorage(0);
      await tester.pumpWidget(_buildCounter(storage: storage));
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add)),
      );

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 500));

      expect(storage._value, 2);
      expect(storage.saveCount, 1);
    });

    testWidgets(
      'drops overlapping audio and haptic calls during long press without post-release backlog',
      (tester) async {
        final storage = _FakeStorage(0);
        final sound = _FakeSoundService()..pendingPlay = Completer<void>();
        var hapticCalls = 0;

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              hapticCalls++;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        await tester.pumpWidget(_buildCounter(storage: storage, sound: sound));
        await tester.pump();

        final gesture = await tester.startGesture(
          tester.getCenter(find.byIcon(Icons.add)),
        );

        await tester.pump(const Duration(milliseconds: 550));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Visual counting keeps accelerating while in-flight feedback drops overlap.
        expect(sound.incrementCalls, 1);
        expect(hapticCalls, 1);

        await gesture.up();
        sound.pendingPlay!.complete();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 500));

        expect(storage._value, greaterThan(6));
        expect(sound.incrementCalls, 1);
        expect(hapticCalls, 1);
      },
    );
  });
}
