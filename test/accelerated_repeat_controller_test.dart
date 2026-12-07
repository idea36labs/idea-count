import 'package:flutter_test/flutter_test.dart';

import 'package:idea_count/utils/accelerated_repeat_controller.dart';

void main() {
  group('AcceleratedRepeatController', () {
    testWidgets(
      'invokes onTick immediately and accelerates until minInterval',
      (tester) async {
        final controller = AcceleratedRepeatController(
          initialInterval: const Duration(milliseconds: 200),
          minInterval: const Duration(milliseconds: 50),
          accelerationFactor: 0.5,
        );
        var ticks = 0;

        controller.start(() => ticks++);
        expect(ticks, 1);
        expect(controller.isActive, isTrue);

        await tester.pump(const Duration(milliseconds: 199));
        expect(ticks, 1);

        await tester.pump(const Duration(milliseconds: 1));
        expect(ticks, 2);
        expect(controller.currentInterval, const Duration(milliseconds: 100));

        await tester.pump(const Duration(milliseconds: 100));
        expect(ticks, 3);
        expect(controller.currentInterval, const Duration(milliseconds: 50));

        await tester.pump(const Duration(milliseconds: 50));
        expect(ticks, 4);
        expect(controller.currentInterval, const Duration(milliseconds: 50));

        await tester.pump(const Duration(milliseconds: 50));
        expect(ticks, 5);

        controller.dispose();
      },
    );

    testWidgets('stop cancels pending ticks and resets interval on restart', (
      tester,
    ) async {
      final controller = AcceleratedRepeatController(
        initialInterval: const Duration(milliseconds: 200),
        minInterval: const Duration(milliseconds: 50),
        accelerationFactor: 0.5,
      );
      var ticks = 0;

      controller.start(() => ticks++);
      await tester.pump(const Duration(milliseconds: 200));
      expect(ticks, 2);
      expect(controller.currentInterval, const Duration(milliseconds: 100));

      controller.stop();
      expect(controller.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 500));
      expect(ticks, 2);

      controller.start(() => ticks++);
      expect(ticks, 3);
      expect(controller.currentInterval, const Duration(milliseconds: 200));

      await tester.pump(const Duration(milliseconds: 200));
      expect(ticks, 4);

      controller.dispose();
    });

    testWidgets('restarting while active cancels the previous sequence', (
      tester,
    ) async {
      final controller = AcceleratedRepeatController(
        initialInterval: const Duration(milliseconds: 200),
        minInterval: const Duration(milliseconds: 50),
        accelerationFactor: 0.5,
      );
      var firstTicks = 0;
      var secondTicks = 0;

      controller.start(() => firstTicks++);
      expect(firstTicks, 1);

      await tester.pump(const Duration(milliseconds: 100));
      controller.start(() => secondTicks++);
      expect(secondTicks, 1);

      await tester.pump(const Duration(milliseconds: 200));
      expect(firstTicks, 1);
      expect(secondTicks, 2);

      controller.dispose();
    });

    testWidgets('stopping inside onTick prevents scheduling further timers', (
      tester,
    ) async {
      final controller = AcceleratedRepeatController(
        initialInterval: const Duration(milliseconds: 100),
        minInterval: const Duration(milliseconds: 50),
        accelerationFactor: 0.5,
      );
      var ticks = 0;

      controller.start(() {
        ticks++;
        if (ticks == 2) {
          controller.stop();
        }
      });
      expect(ticks, 1);
      expect(controller.isActive, isTrue);

      await tester.pump(const Duration(milliseconds: 100));
      expect(ticks, 2);
      expect(controller.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 500));
      expect(ticks, 2);

      controller.dispose();
    });

    testWidgets('dispose cancels timers and ignores subsequent start calls', (
      tester,
    ) async {
      final controller = AcceleratedRepeatController(
        initialInterval: const Duration(milliseconds: 100),
        minInterval: const Duration(milliseconds: 50),
        accelerationFactor: 0.5,
      );
      var ticks = 0;

      controller.start(() => ticks++);
      expect(ticks, 1);

      controller.dispose();
      expect(controller.isActive, isFalse);

      await tester.pump(const Duration(milliseconds: 500));
      expect(ticks, 1);

      controller.start(() => ticks++);
      expect(ticks, 1);
      expect(controller.isActive, isFalse);
    });

    test('constructor enforces valid timing bounds', () {
      expect(
        () => AcceleratedRepeatController(initialInterval: Duration.zero),
        throwsAssertionError,
      );
      expect(
        () => AcceleratedRepeatController(minInterval: Duration.zero),
        throwsAssertionError,
      );
      expect(
        () => AcceleratedRepeatController(
          initialInterval: const Duration(milliseconds: 100),
          minInterval: const Duration(milliseconds: 200),
        ),
        throwsAssertionError,
      );
      expect(
        () => AcceleratedRepeatController(accelerationFactor: 0.0),
        throwsAssertionError,
      );
      expect(
        () => AcceleratedRepeatController(accelerationFactor: 1.1),
        throwsAssertionError,
      );
    });
  });
}
