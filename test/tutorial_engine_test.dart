import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/features/tutorial/learning_guide.dart';
import 'package:inventory_manager/features/tutorial/tutorial_engine.dart';
import 'package:inventory_manager/features/tutorial/tutorial_flows.dart';

void main() {
  TutorialController controllerFor(
    List<TutorialStep> steps, {
    VoidCallback? finished,
  }) =>
      TutorialController(
        steps: steps,
        onStepChanged: (_) {},
        onFinished: finished ?? () {},
      );

  Future<void> pumpFrames(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Widget lockedApp(TutorialController controller, {
    required VoidCallback onTarget,
    required VoidCallback onOther,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  const SizedBox(height: 80),
                  ElevatedButton(
                    key: const ValueKey('target'),
                    onPressed: onTarget,
                    child: const Text('Target'),
                  ),
                  const SizedBox(height: 40),
                  ElevatedButton(
                    onPressed: onOther,
                    child: const Text('Other'),
                  ),
                ],
              ),
            ),
            Positioned.fill(child: TutorialOverlay(controller: controller)),
          ],
        ),
      ),
    );
  }

  testWidgets('locks unrelated controls but keeps the target usable',
      (tester) async {
    var targetTaps = 0;
    var otherTaps = 0;
    final controller = controllerFor(const [
      TutorialStep(
        id: 'lock',
        title: 'Press the target',
        body: 'only the highlighted control should react',
        targetKey: 'target',
        advance: TutorialAdvance.onContinue,
        lockInteraction: true,
      ),
    ]);
    await tester.pumpWidget(lockedApp(controller,
        onTarget: () => targetTaps++, onOther: () => otherTaps++));
    await pumpFrames(tester);

    await tester.tap(find.text('Other'), warnIfMissed: false);
    await pumpFrames(tester);
    expect(otherTaps, 0, reason: 'dimmed controls must be blocked');

    await tester.tap(find.text('Target'), warnIfMissed: false);
    await pumpFrames(tester);
    expect(targetTaps, 1, reason: 'the highlighted control stays interactive');
  });

  testWidgets('default guide never blocks or dims the page it sits on',
      (tester) async {
    var otherTaps = 0;
    final controller = controllerFor(const [
      TutorialStep(
        id: 'open',
        title: 'Press the target',
        body: 'the page stays usable while the guide waits',
        targetKey: 'target',
        advance: TutorialAdvance.onContinue,
      ),
    ]);
    await tester.pumpWidget(lockedApp(controller,
        onTarget: () {}, onOther: () => otherTaps++));
    await pumpFrames(tester);

    await tester.tap(find.text('Other'), warnIfMissed: false);
    await pumpFrames(tester);
    expect(otherTaps, 1,
        reason: 'an unlocked guide must leave the rest of the app usable');
  });

  testWidgets('card never covers the highlighted target', (tester) async {
    final controller = controllerFor(const [
      TutorialStep(
        id: 'place',
        title: 'Placed card',
        body: 'this explanation must not hide the control it explains',
        targetKey: 'target',
        advance: TutorialAdvance.onContinue,
      ),
    ]);
    await tester.pumpWidget(lockedApp(controller,
        onTarget: () {}, onOther: () {}));
    await pumpFrames(tester);

    final target = tester.getRect(find.byKey(const ValueKey('target')));
    final body = tester.getRect(find.text(
        'this explanation must not hide the control it explains'));
    expect(target.overlaps(body), isFalse);
  });

  testWidgets('explains the result after the action, then continues',
      (tester) async {
    final controller = controllerFor(const [
      TutorialStep(
        id: 'action',
        title: 'Export report',
        body: 'press Export',
        event: 'report:exported',
        afterTitle: 'Exported',
        afterBody: 'A PDF snapshot was written to your device storage.',
      ),
      TutorialStep(
        id: 'next',
        title: 'Next step',
        body: 'after the explanation',
        advance: TutorialAdvance.onContinue,
        center: true,
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TutorialOverlay(controller: controller)),
    ));
    await pumpFrames(tester);
    expect(find.text('Export report'), findsOneWidget);

    controller.handleEvent('report:exported');
    await pumpFrames(tester);
    expect(find.text('Exported'), findsOneWidget);
    expect(find.text('A PDF snapshot was written to your device storage.'),
        findsOneWidget);
    expect(find.text('Next step'), findsNothing,
        reason: 'the tour must not skip the explanation');

    await tester.tap(find.text('Continue'));
    await pumpFrames(tester);
    expect(find.text('Next step'), findsOneWidget);
  });

  testWidgets('missing target offers a retry instead of advancing',
      (tester) async {
    var finished = 0;
    final controller = controllerFor(
      const [
        TutorialStep(
          id: 'gone',
          title: 'Gone control',
          body: 'body',
          targetKey: 'tour.does.not.exist',
          advance: TutorialAdvance.onContinue,
        ),
        TutorialStep(
          id: 'later',
          title: 'Should not show',
          body: 'body',
          advance: TutorialAdvance.onContinue,
          center: true,
        ),
      ],
      finished: () => finished++,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TutorialOverlay(controller: controller)),
    ));
    await pumpFrames(tester);
    await pumpFrames(tester);

    expect(find.text('Not on this screen'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Should not show'), findsNothing);
    expect(finished, 0);
  });

  test('every tutorial target key exists in the application', () {
    final declared = <String>{};
    final dir = Directory('lib');
    expect(dir.existsSync(), isTrue);
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      for (final match
          in RegExp(r"ValueKey\('([^']+)'\)").allMatches(text)) {
        declared.add(match.group(1)!);
      }
    }

    final flows = File('lib/features/tutorial/tutorial_flows.dart')
        .readAsStringSync();
    final targets = <String>{
      for (final m
          in RegExp(r"targetKey: '([^']+)'").allMatches(flows))
        m.group(1)!,
    };
    for (final m in RegExp(r"allowedKeys: \[([^\]]*)\]").allMatches(flows)) {
      for (final k in RegExp(r"'([^']+)'").allMatches(m.group(1)!)) {
        targets.add(k.group(1)!);
      }
    }

    final missing = targets
        .where((t) => !t.contains(r'$') && !declared.contains(t))
        .toList();
    expect(missing, isEmpty,
        reason: 'tutorial steps point at keys no widget declares');
  });

  test('mobile flows route tabs behind More through the More menu', () {
    final steps = buildMainTutorialSteps(
      tabUids: {'overview', 'inventory', 'sales', 'reports', 'settings'},
      isDesktop: false,
    );
    final keys = steps.map((s) => s.targetKey).whereType<String>().toList();
    expect(keys, contains('tour.more'));
    expect(keys, contains('tour.more.reports'));
    expect(steps.map((s) => s.event), contains('more:open'));
  });

  testWidgets('keyboard traversal cannot reach controls behind the dim',
      (tester) async {
    var otherTaps = 0;
    final backgroundFocus = FocusNode();
    final controller = controllerFor(const [
      TutorialStep(
        id: 'lock',
        title: 'Press the target',
        body: 'keyboard must stay inside the tutorial',
        targetKey: 'target',
        advance: TutorialAdvance.onContinue,
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  const SizedBox(height: 80),
                  ElevatedButton(
                    key: const ValueKey('target'),
                    onPressed: () {},
                    child: const Text('Target'),
                  ),
                  ElevatedButton(
                    focusNode: backgroundFocus,
                    onPressed: () => otherTaps++,
                    child: const Text('Other'),
                  ),
                ],
              ),
            ),
            Positioned.fill(child: TutorialOverlay(controller: controller)),
          ],
        ),
      ),
    ));
    await pumpFrames(tester);

    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(backgroundFocus.hasFocus, isFalse,
        reason: 'Tab must not move focus out of the tutorial');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pumpFrames(tester);
    expect(otherTaps, 0);
  });

  testWidgets('result explanation leaves the screen it explains usable',
      (tester) async {
    var otherTaps = 0;
    final controller = controllerFor(const [
      TutorialStep(
        id: 'action',
        title: 'Restock',
        body: 'press Restock',
        event: 'dialog:restock',
        afterTitle: 'Restock dialog',
        afterBody: 'This is what the dialog you opened does.',
      ),
      TutorialStep(
        id: 'later',
        title: 'Later',
        body: 'body',
        advance: TutorialAdvance.onContinue,
        center: true,
      ),
    ]);
    await tester.pumpWidget(lockedApp(controller,
        onTarget: () {}, onOther: () => otherTaps++));
    await pumpFrames(tester);
    controller.handleEvent('dialog:restock');
    await pumpFrames(tester);

    expect(find.text('Restock dialog'), findsOneWidget);
    await tester.tap(find.text('Other'), warnIfMissed: false);
    await pumpFrames(tester);
    expect(otherTaps, 1,
        reason: 'the opened dialog must not be dimmed or blocked');
  });

  testWidgets('compound pipe-delimited events advance on either outcome',
      (tester) async {
    final controller = controllerFor(const [
      TutorialStep(
        id: 'export',
        title: 'Export',
        body: 'tap export',
        event: 'report:exported|report:export:cancelled',
        afterTitle: 'Export result',
        afterBody: 'Handled.',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TutorialOverlay(controller: controller)),
    ));
    await pumpFrames(tester);

    controller.handleEvent('report:export:cancelled');
    await pumpFrames(tester);
    expect(find.text('Export result'), findsOneWidget);
  });

  testWidgets('optional waiting step with missing target offers Skip step',
      (tester) async {
    final controller = controllerFor(const [
      TutorialStep(
        id: 'opt',
        title: 'Optional button',
        body: 'tap if present',
        targetKey: 'tour.absent.optional',
        allowMissingTarget: true,
        event: 'opt:done',
      ),
      TutorialStep(
        id: 'after',
        title: 'After skip',
        body: 'reached',
        advance: TutorialAdvance.onContinue,
        center: true,
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TutorialOverlay(controller: controller)),
    ));
    await pumpFrames(tester);
    await pumpFrames(tester);

    expect(find.text('Skip step'), findsOneWidget);
    await tester.tap(find.text('Skip step'));
    await pumpFrames(tester);
    expect(find.text('After skip'), findsOneWidget);
  });

  test('subscriptions module opens account menu then highlights billing', () {
    final modules = buildTutorialModules(
      tabUids: {'overview', 'settings'},
      isDesktop: false,
    );
    final sub = modules.firstWhere((m) => m.id == 'subscriptions');
    expect(sub.steps.length, 2);
    expect(sub.steps.first.targetKey, 'tour.account.dropdown');
    expect(sub.steps.first.event, 'account:opened');
    expect(sub.steps.last.targetKey, 'tour.account.subscription');
  });

  testWidgets('pressing any control explains it and the card stays clear of it',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Center(
                child: FilledButton(
                  onPressed: () {},
                  child: const Text('Restock'),
                ),
              ),
              Positioned.fill(
                child: LearningGuideOverlay(section: () => 'Inventory'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restock'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.textContaining('When to use'), findsOneWidget,
        reason: 'pressing a control must explain it');
    expect(find.textContaining('Raises the product quantity'), findsOneWidget,
        reason: 'the explanation must describe what Restock really does');

    final button = tester.getRect(find.byType(FilledButton));
    final card = tester.getRect(find.ancestor(
      of: find.textContaining('When to use'),
      matching: find.byType(Container),
    ).first);
    expect(card.overlaps(button.inflate(2)), isFalse,
        reason: 'the explanation card must not cover the pressed control');
  });

}
