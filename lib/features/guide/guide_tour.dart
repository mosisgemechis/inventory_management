import 'guide_knowledge.dart';

/// One stop on an interactive tour.
///
/// A step points at a real widget through [targetKey] and finishes only when
/// the application reports the matching real interaction in [advanceOn]. The
/// keys are canonical: `field:<fieldId>`, `done:<workflowId>`,
/// `failed:<workflowId>`, `nav:<sectionUid>`, `dialog:<dialogId>`,
/// `tap:<actionId>`.
///
/// The order of [GuideTour.steps] is a suggestion, never a requirement: the
/// controller completes any step whose own action really happened, so filling
/// the buying price before the name still counts.
class GuideTourStep {
  const GuideTourStep({
    required this.id,
    required this.title,
    required this.body,
    this.sectionUid,
    this.targetKey,
    this.advanceOn = const <String>{},
    this.manual = false,
    this.hint,
    this.doneBody,
  });

  final String id;
  final String title;
  final String body;

  /// Sidebar section this step lives in, so the guide can follow navigation.
  final String? sectionUid;

  /// `ValueKey` of the real control the highlight and card follow.
  final String? targetKey;

  /// Real interactions that finish this step. Empty means it is informational
  /// and the card offers Next.
  final Set<String> advanceOn;

  /// Shows a Next button even when the step can also finish on its own.
  final bool manual;

  /// A short "where to look" line shown with the previous step.
  final String? hint;

  /// Shown after the real application confirmed the action.
  final String? doneBody;

  bool get waitsForAction => advanceOn.isNotEmpty && !manual;
}

/// A complete interactive walkthrough: the full tour or one focused module.
class GuideTour {
  const GuideTour({
    required this.id,
    required this.title,
    required this.description,
    required this.steps,
  });

  final String id;
  final String title;
  final String description;
  final List<GuideTourStep> steps;

  bool get isFullTour => id == fullTourId;

  static const String fullTourId = 'full';
}

/// Builds the tours from the same knowledge base the adaptive guide uses.
class GuideTours {
  GuideTours._();

  /// The full walkthrough, limited to the sections this account can open.
  static GuideTour fullTour(Set<String> availableSections) {
    bool has(String uid) => availableSections.contains(uid);
    final steps = <GuideTourStep>[
      const GuideTourStep(
        id: 'full.welcome',
        title: 'Welcome to GM Inventory',
        body:
            'This is a hands-on tour of the real application. Nothing is locked: tap, scroll and type as you normally would, and the guide will follow what you do. You can skip a step, go back, or leave at any time and resume later.',
        manual: true,
        hint: 'The tour starts on your dashboard.',
      ),
      if (has('overview'))
        const GuideTourStep(
          id: 'full.kpis',
          title: 'Your shop at a glance',
          body:
              'These cards show the money side of the period you pick: revenue, net profit, how many sales were completed, and the products that need attention. Tap a period to change it; the cards recalculate from real sales.',
          sectionUid: 'overview',
          targetKey: 'tour.home.kpis',
          manual: true,
        ),
      if (has('overview'))
        const GuideTourStep(
          id: 'full.alerts',
          title: 'Your alerts live here',
          body:
              'The bell collects low stock and expiring batches. Open it to see exactly which product and batch triggered the warning, then act on it from Inventory.',
          sectionUid: 'overview',
          targetKey: 'tour.bell',
          manual: true,
        ),
      if (has('inventory'))
        const GuideTourStep(
          id: 'full.nav.inventory',
          title: 'Open Inventory',
          body:
              'Inventory is where every product lives. Open it from the sidebar on a computer, or from the More menu on a phone.',
          sectionUid: 'inventory',
          targetKey: 'tour.nav.inventory',
          advanceOn: {'nav:inventory'},
          manual: true,
          hint: 'Use the real navigation, not this card.',
        ),
      if (has('inventory'))
        const GuideTourStep(
          id: 'full.inventory.list',
          title: 'Manage every product',
          body:
              'Each row is a product with its stock, buying price, selling price and batch health. Tap a row to edit it, or use the search box to find one by name or barcode.',
          sectionUid: 'inventory',
          targetKey: 'tour.inventory.list',
          manual: true,
        ),
      if (has('inventory')) ..._addProductSteps(),
      if (has('sales'))
        const GuideTourStep(
          id: 'full.nav.sales',
          title: 'Open the Point of Sale',
          body:
              'The till is a separate section so a sale can be built without changing stock until the customer actually pays.',
          sectionUid: 'sales',
          targetKey: 'tour.nav.sales',
          advanceOn: {'nav:sales'},
          manual: true,
        ),
      if (has('sales'))
        const GuideTourStep(
          id: 'full.pos.cart',
          title: 'Build the cart',
          body:
              'Search or scan a product and add it. The cart is safe to change: stock is only deducted when you confirm the sale, not while it is open.',
          sectionUid: 'sales',
          targetKey: 'tour.pos.addCart',
          advanceOn: {'dialog:pos_sale'},
          manual: true,
        ),
      if (has('sales'))
        const GuideTourStep(
          id: 'full.pos.checkout',
          title: 'Take payment',
          body:
              'Open the cart, choose Cash or Debt, then confirm. A cash sale is complete now; a debt sale is recorded against the customer and appears in Customer Debt.',
          sectionUid: 'sales',
          targetKey: 'tour.pos.checkout',
          advanceOn: {'done:pos_sale'},
          manual: true,
          doneBody:
              'The sale was recorded, batch stock was deducted and the receipt is now in Transactions.',
        ),
      if (has('inventory'))
        const GuideTourStep(
          id: 'full.restock',
          title: 'Restock what you sold',
          body:
              'Quick Restock adds incoming units to a product you already stock. Each restock creates its own batch with a cost and expiry, so profit and expiry warnings stay accurate.',
          sectionUid: 'inventory',
          targetKey: 'tour.inventory.restock',
          advanceOn: {'dialog:restock'},
          manual: true,
        ),
      if (has('reports'))
        const GuideTourStep(
          id: 'full.reports',
          title: 'See how the business is doing',
          body:
              'Reports summarise daily, weekly or monthly performance. Export saves the selected period as a PDF or Excel file on this device.',
          sectionUid: 'reports',
          targetKey: 'tour.reports.export',
          advanceOn: {'done:report_export', 'failed:report_export'},
          manual: true,
          doneBody:
              'The export finished. If you saved it, the confirmation banner shows the exact file path; nothing in your stock or sales changed.',
        ),
      if (has('transactions'))
        const GuideTourStep(
          id: 'full.transactions',
          title: 'Find any sale again',
          body:
              'Transactions lists completed sales with their receipt, profit and refund controls. Use the filters to narrow by branch or date, then open a sale to inspect or refund it.',
          sectionUid: 'transactions',
          targetKey: 'tour.transactions.list',
          manual: true,
        ),
      if (has('users'))
        const GuideTourStep(
          id: 'full.users',
          title: 'Give your team the right access',
          body:
              'Add an employee with a role, a branch and only the permissions their job needs. Every action they take is recorded against their account.',
          sectionUid: 'users',
          targetKey: 'tour.users.add',
          manual: true,
        ),
      if (has('settings'))
        const GuideTourStep(
          id: 'full.more',
          title: 'Everything else is in More',
          body:
              'More opens the remaining sections and housekeeping tools. Open it whenever you need a feature that is not in the main navigation.',
          sectionUid: 'settings',
          targetKey: 'tour.more',
          advanceOn: {'dialog:more'},
          manual: true,
        ),
      const GuideTourStep(
        id: 'full.done',
        title: 'That is the whole shop',
        body:
            'You have seen how products, stock, sales, reports and staff fit together. The guide stays available from the help button: replay this tour, restart one topic, or just work normally and it will explain what you touch and any real mistake.',
        manual: true,
      ),
    ];
    return GuideTour(
      id: GuideTour.fullTourId,
      title: 'Full interactive tour',
      description:
          'A complete hands-on walkthrough of GM Inventory, from the dashboard to a sale, a restock and a report.',
      steps: steps,
    );
  }

  /// One focused module per workflow, limited to the account's sections.
  static List<GuideTour> modulesFor(Set<String> availableSections) {
    return GuideKnowledge.workflows
        .where((w) => availableSections.contains(w.sectionUid))
        .map(fromWorkflow)
        .toList();
  }

  static GuideTour? byId(String id, Set<String> availableSections) {
    if (id == GuideTour.fullTourId) return fullTour(availableSections);
    for (final tour in modulesFor(availableSections)) {
      if (tour.id == id) return tour;
    }
    return null;
  }

  /// A module built from a workflow: open it, fill the required fields in the
  /// form's own order, then save. Each step can also be finished early by its
  /// own real event, so any order of entry still works.
  static GuideTour fromWorkflow(GuideWorkflow w) {
    final action = GuideKnowledge.action(w.actionId);
    final steps = <GuideTourStep>[
      GuideTourStep(
        id: '${w.id}.open',
        title: w.title,
        body:
            '${w.purpose} ${action == null ? '' : 'Press ${action.title} when you are ready; the guide will explain each field as you reach it, and nothing is saved until you confirm.'}'
                .trim(),
        sectionUid: w.sectionUid,
        targetKey: action?.anchorKey,
        advanceOn: w.startEvents.isEmpty ? const {} : {'dialog:${w.id}'},
        manual: w.startEvents.isEmpty,
        hint: 'The form opens over this screen and stays fully usable.',
      ),
    ];

    for (final field in w.fields.where((f) => f.required)) {
      steps.add(
        GuideTourStep(
          id: '${w.id}.field.${field.id}',
          title: field.title,
          body: '${field.explanation} ${field.hint}',
          sectionUid: w.sectionUid,
          targetKey: field.key,
          advanceOn: {'field:${field.id}'},
          manual: field.key == null,
          hint: field.hint,
        ),
      );
      if (w.id == 'add_product' && field.id == 'add_product.name') {
        steps.add(
          const GuideTourStep(
            id: 'add_product.continue',
            title: 'Continue to pricing and stock',
            body:
                'When the name is in, press Next. It only moves to the pricing step; nothing is saved yet.',
            sectionUid: 'inventory',
            targetKey: 'tour.product.next',
            advanceOn: {'tap:product:step1'},
            manual: true,
          ),
        );
      }
      if (w.id == 'add_product' && field.id == 'add_product.qty') {
        steps.add(
          const GuideTourStep(
            id: 'add_product.review',
            title: 'Review before saving',
            body:
                'The required prices and quantity are in. Press Next to review the summary; the product still does not exist until you save it.',
            sectionUid: 'inventory',
            targetKey: 'tour.product.next',
            advanceOn: {'tap:product:step2'},
            manual: true,
          ),
        );
      }
    }

    steps.add(
      GuideTourStep(
        id: '${w.id}.save',
        title: 'Confirm and save',
        body:
            '${action?.summary ?? 'This confirms the task.'} ${action == null ? '' : action.consequences} The guide reports the real result only after the application confirms it.'
                .trim(),
        sectionUid: w.sectionUid,
        targetKey: action?.anchorKey,
        advanceOn: w.completeEvents.isEmpty
            ? const {}
            : {'done:${w.id}', 'failed:${w.id}'},
        // Waits for the real save/export result; never skipped into "done".
        manual: false,
        doneBody: w.completionSummary,
      ),
    );

    return GuideTour(
      id: w.id,
      title: w.title,
      description: w.purpose,
      steps: steps,
    );
  }

  static List<GuideTourStep> _addProductSteps() {
    return fromWorkflow(GuideKnowledge.workflowById('add_product')!).steps;
  }

}
