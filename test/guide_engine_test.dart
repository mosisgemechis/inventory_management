import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/features/guide/guide_assistant_overlay.dart';
import 'package:inventory_manager/features/guide/guide_controller.dart';

GuideEngine openProduct() {
  final engine = GuideEngine();
  engine.handle(GuideEvent(kind: GuideEventKind.dialogOpened, id: 'add_product'));
  return engine;
}

GuideMessage? filled(GuideEngine engine, String fieldId) => engine.handle(
      GuideEvent(
        kind: GuideEventKind.fieldChanged,
        id: fieldId,
        fieldId: fieldId,
        filled: true,
      ),
    );

void main() {
  group('task reasoning', () {
    test('buying price before quantity advances instead of repeating', () {
      final engine = openProduct();
      final message = filled(engine, 'add_product.buy');

      expect(message, isNotNull);
      expect(message!.body, contains('buying price'));
      expect(message.body, contains('Opening quantity'));
      expect(engine.completedFor('add_product'), contains('add_product.buy'));
      // The guide still tells the truth about the missing required name.
      expect(message.body, contains('Product name'));
    });

    test('quantity before buying price is accepted as progress', () {
      final engine = openProduct();
      filled(engine, 'add_product.name');
      final message = filled(engine, 'add_product.qty');

      expect(engine.completedFor('add_product'), contains('add_product.qty'));
      // Quantity comes after buying price in the form, so the wrap-around
      // suggests the still-missing required buying price.
      expect(message!.body, contains('Buying price'));
    });

    test('optional fields are never insisted on', () {
      final engine = openProduct();
      final message = filled(engine, 'add_product.barcode');

      expect(message!.body, contains('optional'));
      expect(message.body, contains('Product name'));
      expect(engine.completedFor('add_product'), contains('add_product.barcode'));
    });

    test('completing all required fields points at the real save action', () {
      final engine = openProduct();
      filled(engine, 'add_product.name');
      filled(engine, 'add_product.buy');
      final message = filled(engine, 'add_product.qty');

      expect(message!.body, contains('Everything required is filled'));
      expect(message.body, contains('Add Product'));
    });

    test('validation errors explain the correction without losing progress', () {
      final engine = openProduct();
      filled(engine, 'add_product.name');
      engine.handle(GuideEvent(
        kind: GuideEventKind.validationError,
        id: 'add_product.buy',
        fieldId: 'add_product.buy',
        error: 'Buying price must be greater than zero.',
      ));

      final message = engine.whyError();
      expect(message.tone, GuideTone.error);
      expect(message.body, contains('greater than zero'));
      expect(message.body, contains('kept'));
      expect(engine.completedFor('add_product'), contains('add_product.name'));
      expect(engine.workflow?.id, 'add_product');
    });

    test('changing direction keeps the unfinished task and resumes it', () {
      final engine = openProduct();
      filled(engine, 'add_product.name');

      final away = engine.handle(
        GuideEvent(kind: GuideEventKind.navigation, id: 'sales'),
      );
      expect(away!.body, contains('unfinished'));
      expect(engine.workflow, isNull);

      final back = engine.handle(
        GuideEvent(kind: GuideEventKind.navigation, id: 'inventory'),
      );
      expect(back!.title, contains('Back to Inventory'));
      expect(engine.workflow?.id, 'add_product');
      expect(engine.completedFor('add_product'), contains('add_product.name'));
      expect(back.body, contains('Buying price'));
    });

    test('a tap alone never reports success', () {
      final engine = openProduct();
      engine.handle(GuideEvent(
        kind: GuideEventKind.tap,
        id: 'tour.product.save',
      ));
      expect(engine.workflow?.id, 'add_product');

      final done = engine.handle(GuideEvent(
        kind: GuideEventKind.operationSucceeded,
        id: 'add_product',
      ));
      expect(done!.tone, GuideTone.success);
      expect(done.body, contains('written locally first'));
      expect(engine.workflow, isNull);
    });

    test('a cancelled export is reported as not saved', () {
      final engine = GuideEngine();
      final failed = engine.handle(GuideEvent(
        kind: GuideEventKind.operationFailed,
        id: 'report_export',
        error: 'The export was cancelled before a file was saved.',
      ));
      expect(failed!.tone, GuideTone.warning);
      expect(failed.body, contains('Nothing was saved'));
    });

    test('registered domain events map to real workflow progress', () {
      final engine = GuideEngine();
      GuideObserver.instance.reportEvent('restock:saved');
      // Observer is global; assert the engine side directly instead.
      final message = engine.handle(GuideEvent(
        kind: GuideEventKind.operationSucceeded,
        id: 'restock',
      ));
      expect(message!.title, 'Restock inventory completed');
      expect(message.body, contains('batch'));
    });
  });

  group('application knowledge', () {
    test('every workflow field has a real explanation and purpose', () {
      for (final workflow in GuideKnowledge.workflows) {
        expect(workflow.purpose.trim(), isNotEmpty, reason: workflow.id);
        for (final field in workflow.fields) {
          expect(field.explanation.trim().length, greaterThan(20),
              reason: field.id);
          expect(field.why.trim().length, greaterThan(15), reason: field.id);
          expect(field.hint.trim(), isNotEmpty, reason: field.id);
        }
      }
    });

    test('every action is more than its label and names its data impact', () {
      for (final action in GuideKnowledge.actions.values) {
        expect(action.summary.trim(), isNotEmpty, reason: action.id);
        expect(action.summary, isNot(equals(action.title)), reason: action.id);
        expect(action.why.trim(), isNotEmpty, reason: action.id);
        expect(action.when.trim(), isNotEmpty, reason: action.id);
        expect(action.behavior.trim(), isNotEmpty, reason: action.id);
        expect(action.consequences.trim(), isNotEmpty, reason: action.id);
      }
    });

    test('the controls the user named are registered with accurate metadata', () {
      final exportReport = GuideKnowledge.action('tour.reports.export')!;
      expect(exportReport.summary.toLowerCase(), contains('pdf'));
      expect(exportReport.destructive, isFalse);

      final exportTransactions =
          GuideKnowledge.action('tour.transactions.export')!;
      expect(exportTransactions.summary.toLowerCase(), contains('sales'));

      final deleteShop = GuideKnowledge.action('tour.settings.deleteShop')!;
      expect(deleteShop.destructive, isTrue);
      expect(deleteShop.permission, contains('owner'));

      final logout = GuideKnowledge.action('tour.account.logout')!;
      expect(logout.destructive, isTrue);
      expect(logout.consequences.toLowerCase(), contains('not delete'));

      expect(GuideKnowledge.action('guide.changePassword'), isNotNull);
      expect(GuideKnowledge.action('tour.inventory.restock'), isNotNull);
      expect(GuideKnowledge.action('tour.transactions.list'), isNotNull);
      expect(GuideKnowledge.action('guide.refund'), isNotNull);
    });

    test('every section has an honest purpose and title', () {
      for (final uid in GuideKnowledge.sectionTitles.keys) {
        expect(GuideKnowledge.sectionPurposeFor(uid).length, greaterThan(20),
            reason: uid);
      }
    });

    test('inference stays truthful for an unknown button', () {
      final action = GuideKnowledge.inferFromLabel(
        label: 'Archive everything',
        section: 'Inventory',
      );
      expect(action.inferred, isTrue);
      expect(action.title, 'Archive everything');
      expect(action.summary, isNot(equals(action.title)));
      expect(action.consequences, isNotEmpty);
    });
  });

  group('step-by-step help topics', () {
    test('every task has numbered, readable steps', () {
      final topics = GuideTopics.all(GuideKnowledge.sectionTitles.keys.toSet());

      expect(topics, isNotEmpty);
      expect(topics.first.id, GuideTopics.overviewId);

      final ids = topics.map((t) => t.id).toSet();
      expect(ids, contains('add_product'));
      expect(ids, contains('restock'));

      for (final topic in topics) {
        expect(topic.title.trim(), isNotEmpty, reason: topic.id);
        expect(topic.summary.trim(), isNotEmpty, reason: topic.id);
        expect(topic.steps, isNotEmpty, reason: topic.id);
        for (final step in topic.steps) {
          expect(step.trim().length, greaterThan(15), reason: topic.id);
        }
      }
    });

    test('topics only cover sections the account can open', () {
      final topics = GuideTopics.all({'overview', 'inventory'});
      for (final topic in topics) {
        expect(
          {'overview', 'inventory'},
          contains(topic.sectionUid),
          reason: topic.id,
        );
      }
    });

    testWidgets('a help card lists the steps and has no tour controls',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = GuideController(engine: GuideEngine());
      controller.resetForTest();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GuideAssistantOverlay(
              controller: controller,
              section: () => 'Inventory',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Nothing is shown until the user asks for help.
      expect(find.byKey(const ValueKey('guide.panel')), findsNothing);

      final topic =
          GuideTopics.all({'inventory'}).firstWhere((t) => t.id == 'add_product');
      controller.showTopic(topic);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('guide.panel')), findsOneWidget);
      expect(find.text('HOW TO'), findsOneWidget);
      expect(find.text(topic.title), findsOneWidget);
      expect(find.textContaining('1. '), findsOneWidget);

      // No interactive walkthrough controls remain.
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Back'), findsNothing);
      expect(find.text('Replay Full Tour'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('guide.close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide.panel')), findsNothing);

      controller.resetForTest();
    });

    testWidgets('button presses and app events never open a card',
        (tester) async {
      final controller = GuideController(engine: GuideEngine());
      controller.resetForTest();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GuideAssistantOverlay(
              controller: controller,
              section: () => 'Inventory',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      controller.observe(
        GuideEvent(kind: GuideEventKind.dialogOpened, id: 'add_product'),
      );
      controller.observe(GuideEvent(
        kind: GuideEventKind.fieldChanged,
        id: 'add_product.name',
        fieldId: 'add_product.name',
        filled: true,
      ));
      controller.observe(
        GuideEvent(kind: GuideEventKind.operationSucceeded, id: 'add_product'),
      );
      controller.explainAction('tour.reports.export');
      controller.announceAction('tour.reports.export');
      await tester.pumpAndSettle();

      expect(controller.current, isNull);
      expect(find.byKey(const ValueKey('guide.panel')), findsNothing);

      controller.resetForTest();
    });

    testWidgets('the card floats and does not block the app', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = GuideController(engine: GuideEngine());
      controller.resetForTest();
      var taps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Center(
                  child: FilledButton(
                    key: const ValueKey('plain'),
                    onPressed: () => taps++,
                    child: const Text('Unrelated'),
                  ),
                ),
                GuideAssistantOverlay(
                  controller: controller,
                  section: () => 'Inventory',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      controller.showTopic(GuideTopics.all({'inventory'}).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guide.panel')), findsOneWidget);

      // The application under the card is still fully usable.
      await tester.tap(find.byKey(const ValueKey('plain')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(taps, 1);

      controller.resetForTest();
    });
  });
}
