import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:idea_count/utils/rate_limiter.dart';

void main() {
  group('RateLimiter', () {
    test('drops synchronous calls inside minInterval and allows after cooldown', () {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final limiter = RateLimiter(
        minInterval: const Duration(milliseconds: 90),
        now: () => now,
      );
      var runs = 0;

      expect(limiter.tryRun(() => runs++), isTrue);
      expect(runs, 1);

      now = now.add(const Duration(milliseconds: 89));
      expect(limiter.tryRun(() => runs++), isFalse);
      expect(runs, 1);

      now = now.add(const Duration(milliseconds: 1));
      expect(limiter.tryRun(() => runs++), isTrue);
      expect(runs, 2);
    });

    test('drops concurrent calls while tryRunAsync is in flight', () async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final limiter = RateLimiter(
        minInterval: const Duration(milliseconds: 50),
        now: () => now,
      );
      final completer = Completer<void>();
      var runs = 0;

      final first = limiter.tryRunAsync(() {
        runs++;
        return completer.future;
      });
      expect(limiter.isInFlight, isTrue);
      expect(runs, 1);

      // Even after minInterval elapses, overlapping calls must be dropped.
      now = now.add(const Duration(milliseconds: 500));
      expect(await limiter.tryRunAsync(() async => runs++), isFalse);
      expect(limiter.tryRun(() => runs++), isFalse);
      expect(runs, 1);

      completer.complete();
      expect(await first, isTrue);
      expect(limiter.isInFlight, isFalse);

      expect(await limiter.tryRunAsync(() async => runs++), isTrue);
      expect(runs, 2);
    });

    test('clears in-flight state when tryRunAsync throws', () async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final limiter = RateLimiter(
        minInterval: Duration.zero,
        now: () => now,
      );
      var runs = 0;

      await expectLater(
        limiter.tryRunAsync(() async {
          runs++;
          throw StateError('ipc failure');
        }),
        throwsStateError,
      );

      expect(limiter.isInFlight, isFalse);
      expect(runs, 1);

      expect(await limiter.tryRunAsync(() async => runs++), isTrue);
      expect(runs, 2);
    });

    test('reset clears cooldown so the next call runs immediately', () {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final limiter = RateLimiter(
        minInterval: const Duration(milliseconds: 100),
        now: () => now,
      );
      var runs = 0;

      expect(limiter.tryRun(() => runs++), isTrue);
      now = now.add(const Duration(milliseconds: 20));
      expect(limiter.tryRun(() => runs++), isFalse);

      limiter.reset();
      expect(limiter.tryRun(() => runs++), isTrue);
      expect(runs, 2);
    });

    test('handles backward clock adjustments without getting stuck', () {
      var now = DateTime(2026, 1, 1, 12, 0, 10);
      final limiter = RateLimiter(
        minInterval: const Duration(milliseconds: 100),
        now: () => now,
      );
      var runs = 0;

      expect(limiter.tryRun(() => runs++), isTrue);
      now = now.subtract(const Duration(seconds: 5));
      expect(limiter.tryRun(() => runs++), isTrue);
      expect(runs, 2);
    });

    test('constructor rejects negative minInterval', () {
      expect(
        () => RateLimiter(minInterval: const Duration(milliseconds: -1)),
        throwsAssertionError,
      );
    });
  });
}
