import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/theme/app_motion.dart';
import 'package:inventory_manager/core/widgets/interactive.dart';

Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: appChild ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('AppMotion', () {
    testWidgets('reports the platform reduce-motion preference',
        (tester) async {
      late bool reduced;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(builder: (context) {
              reduced = AppMotion.prefersReducedMotion(context);
              return const SizedBox.shrink();
            }),
          ),
        ),
      );
      expect(reduced, isTrue);
    });

    testWidgets('collapses durations to zero when motion is reduced',
        (tester) async {
      late Duration duration;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(builder: (context) {
              duration = AppMotion.resolve(context, AppMotion.slow);
              return const SizedBox.shrink();
            }),
          ),
        ),
      );
      expect(duration, Duration.zero);
    });

    testWidgets('keeps normal durations otherwise', (tester) async {
      late Duration duration;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(),
            child: Builder(builder: (context) {
              duration = AppMotion.resolve(context, AppMotion.slow);
              return const SizedBox.shrink();
            }),
          ),
        ),
      );
      expect(duration, AppMotion.slow);
    });
  });

  group('AppIconButton', () {
    testWidgets('exposes its explanation as a tooltip', (tester) async {
      await tester.pumpWidget(_host(
        AppIconButton(
          icon: Icons.delete_outline,
          tooltip: 'Permanently delete this item.',
          onPressed: () {},
        ),
      ));
      expect(find.byTooltip('Permanently delete this item.'), findsOneWidget);
    });

    testWidgets('disables the action when no callback is given',
        (tester) async {
      await tester.pumpWidget(_host(
        const AppIconButton(
          icon: Icons.sync,
          tooltip: 'Synchronise your data with other devices.',
        ),
      ));
      final button = tester.widget<IconButton>(find.byType(IconButton));
      expect(button.onPressed, isNull);
    });

    testWidgets('meets the minimum touch target', (tester) async {
      await tester.pumpWidget(_host(
        AppIconButton(
          icon: Icons.delete_outline,
          tooltip: 'Permanently delete this item.',
          onPressed: () {},
        ),
      ));
      final size = tester.getSize(find.byType(IconButton));
      expect(size.width, greaterThanOrEqualTo(kMinTouchTarget));
      expect(size.height, greaterThanOrEqualTo(kMinTouchTarget));
    });
  });

  group('InteractiveCard', () {
    testWidgets('runs the action on tap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(
        SizedBox(
          width: 200,
          height: 100,
          child: InteractiveCard(
            onTap: () => taps++,
            tooltip: 'Open the low-stock report.',
            child: const Center(child: Text('Low stock')),
          ),
        ),
      ));
      await tester.tap(find.text('Low stock'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('announces selection and a screen-reader label',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(
        SizedBox(
          width: 200,
          height: 100,
          child: InteractiveCard(
            onTap: () {},
            isSelected: true,
            semanticLabel: 'Starter plan, currently selected',
            child: const Text('Starter'),
          ),
        ),
      ));
      expect(
        find.bySemanticsLabel('Starter plan, currently selected'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('is reachable by keyboard and shows a focus treatment',
        (tester) async {
      await tester.pumpWidget(_host(
        SizedBox(
          width: 200,
          height: 100,
          child: InteractiveCard(
            onTap: () {},
            tooltip: 'Open the report.',
            child: const Text('Report'),
          ),
        ),
      ));
      final inkWell = tester.widget<InkWell>(find.byType(InkWell));
      expect(inkWell.canRequestFocus, isTrue,
          reason: 'the card must be reachable with Tab');
      expect(inkWell.focusColor, isNotNull,
          reason: 'a focused card must be visibly distinct');
    });
  });
}
