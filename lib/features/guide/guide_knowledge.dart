import 'package:flutter/material.dart';

import '../tutorial/control_explanations.dart';

/// One registered, user-facing action the guide can explain.
///
/// Every explanation is grounded in the control's real application behaviour:
/// what it does, why it exists, when it is used, what happens when it is
/// pressed, and whether it changes business data. The guide never invents a
/// feature: an entry exists only for a control that is actually wired up.
class GuideAction {
  const GuideAction({
    required this.id,
    required this.title,
    required this.section,
    required this.summary,
    required this.why,
    required this.when,
    required this.behavior,
    required this.consequences,
    this.destructive = false,
    this.permission,
    this.destination,
    this.workflowId,
    this.anchorKey,
    this.inferred = false,
  });

  final String id;
  final String title;
  final String section;

  /// What the control does, in the app's own terms.
  final String summary;

  /// Why the feature exists / the business problem it solves.
  final String why;

  /// When a user would reach for it.
  final String when;

  /// What happens immediately when it is pressed.
  final String behavior;

  /// What it changes in the shop data (or "read-only").
  final String consequences;

  final bool destructive;
  final String? permission;

  /// Sidebar tab uid this action lives in or leads to.
  final String? destination;

  /// Workflow this control opens, if any.
  final String? workflowId;

  /// Stable widget key used to anchor the compact explanation, when known.
  final String? anchorKey;

  /// True when the text was inferred from the label rather than curated.
  final bool inferred;
}

/// One input the guide can teach. Field order is the form's own order; the
/// engine uses it to suggest the next useful field, but never requires it.
class GuideFieldSpec {
  const GuideFieldSpec({
    required this.id,
    required this.workflowId,
    required this.title,
    required this.explanation,
    required this.why,
    required this.hint,
    this.required = false,
    this.key,
  });

  final String id;
  final String workflowId;
  final String title;
  final String explanation;
  final String why;
  final String hint;
  final bool required;

  /// `ValueKey` string of the real field, when it has one.
  final String? key;
}

/// A real task the user can perform, described as goals rather than steps.
/// Progress is a set of completed fields, so any valid order is accepted.
class GuideWorkflow {
  const GuideWorkflow({
    required this.id,
    required this.title,
    required this.sectionUid,
    required this.purpose,
    required this.fields,
    this.startEvents = const {},
    this.completeEvents = const {},
    this.actionId,
    this.completionSummary,
    this.destructive = false,
  });

  final String id;
  final String title;
  final String sectionUid;
  final String purpose;
  final List<GuideFieldSpec> fields;

  /// Real application events that mean "this task just started".
  final Set<String> startEvents;

  /// Real application events that mean "this task really completed".
  final Set<String> completeEvents;

  final String? actionId;

  /// What actually happened, shown only after a completion event.
  final String? completionSummary;

  final bool destructive;

  bool get hasFields => fields.isNotEmpty;
}

class _ActionMeta {
  const _ActionMeta({
    this.behavior,
    this.permission,
    this.destination,
    this.workflowId,
    this.destructive,
  });

  final String? behavior;
  final String? permission;
  final String? destination;
  final String? workflowId;
  final bool? destructive;
}

/// The guide's local source of truth. It is plain data, kept next to the app so
/// an explanation changes when its feature changes. No network call is needed.
class GuideKnowledge {
  GuideKnowledge._();

  static const Map<String, String> sectionTitles = {
    'overview': 'Dashboard',
    'inventory': 'Inventory',
    'sales': 'Point of Sale',
    'transactions': 'Transactions',
    'purchases': 'Purchases',
    'debt': 'Customer Debt',
    'reports': 'Reports',
    'users': 'Manage Users',
    'branches': 'Manage Branches',
    'audit': 'Audit Log',
    'settings': 'Settings',
  };

  static const Map<String, String> sectionPurposes = {
    'overview':
        'Revenue, net profit, transaction count, low stock and expiry alerts for the period you pick.',
    'inventory':
        'Every product you stock, with quantity, cost, price and batches, plus Add Product, Restock and Transfer.',
    'sales':
        'The till: search or scan a product, build a cart and take payment.',
    'transactions':
        'Every completed sale, its receipt and profit, refunds, and the export of your filtered history.',
    'purchases':
        'Supplier deliveries: what arrived, the unit cost, and whether it was paid or is still owed.',
    'debt':
        'Sales paid on credit, grouped by customer, where you record repayments.',
    'reports':
        'Daily, weekly or monthly business performance with PDF/Excel export.',
    'users':
        'Staff accounts and exactly what each employee may see and do.',
    'branches':
        'Your shop locations, each with its own stock and sales.',
    'audit':
        'A log of who changed what, so you can trace stock and price edits.',
    'settings':
        'Shop profile, language, currency, theme and destructive account actions.',
  };

  static String sectionTitleFor(String uid) =>
      sectionTitles[uid] ?? sectionTitles['overview']!;

  static String sectionPurposeFor(String uid) =>
      sectionPurposes[uid] ?? sectionPurposes['overview']!;

  // ---------------------------------------------------------------------------
  // Fields
  // ---------------------------------------------------------------------------

  static const List<GuideFieldSpec> _productFields = [
    GuideFieldSpec(
      id: 'add_product.name',
      workflowId: 'add_product',
      title: 'Product name',
      explanation:
          'This is the name you and your staff will see in Inventory and at the till. Keep it short and recognisable, for example "Paracetamol 500mg".',
      why:
          'It is how every sale, restock and report identifies this product, so it should be unique enough to spot quickly.',
      hint: 'Required: the product cannot be saved without a name.',
      required: true,
      key: 'tour.product.name',
    ),
    GuideFieldSpec(
      id: 'add_product.buy',
      workflowId: 'add_product',
      title: 'Buying price',
      explanation:
          'That is the buying price: what one unit costs your business. Your profit on every sale is the selling price minus this amount.',
      why:
          'Every profit, margin and report figure is calculated from this cost, so entering it accurately keeps your numbers honest.',
      hint: 'Required. Enter the price your supplier charges for one unit.',
      required: true,
      key: 'tour.product.buy',
    ),
    GuideFieldSpec(
      id: 'add_product.qty',
      workflowId: 'add_product',
      title: 'Opening quantity',
      explanation:
          'Quantity is how many units you physically have right now. Sales take from it and restocks add to it automatically.',
      why:
          'It opens the first stock batch so you can sell this product immediately instead of restocking it first.',
      hint: 'Required. Count what is actually on the shelf, not what you ordered.',
      required: true,
      key: 'tour.product.qty',
    ),
    GuideFieldSpec(
      id: 'add_product.barcode',
      workflowId: 'add_product',
      title: 'Barcode',
      explanation:
          'Optional. Scan or type the barcode and the till can find this product instantly at checkout.',
      why:
          'Barcodes speed up selling and prevent picking the wrong item when two products look alike.',
      hint: 'Optional: leave it empty if the product has no barcode.',
      key: 'tour.product.barcode',
    ),
    GuideFieldSpec(
      id: 'add_product.expiry',
      workflowId: 'add_product',
      title: 'Expiry date',
      explanation:
          'Optional, for food or medicine. The app tracks this as a batch and warns you before it expires.',
      why:
          'Expiry tracking is how GM Inventory prevents selling expired stock and shows expiry alerts on the dashboard.',
      hint: 'Optional: only perishable goods need a date.',
      key: 'tour.product.expiry',
    ),
    GuideFieldSpec(
      id: 'add_product.sell',
      workflowId: 'add_product',
      title: 'Selling price',
      explanation:
          'Optional but recommended: this is what the customer pays. The profit and margin bar updates as you type.',
      why:
          'Without it the till has no price for the product; you can still add it later from the product card.',
      hint: 'Optional: you can set it now or edit the product later.',
      key: 'tour.product.sell',
    ),
    GuideFieldSpec(
      id: 'add_product.threshold',
      workflowId: 'add_product',
      title: 'Low-stock alert level',
      explanation:
          'Optional. When stock falls to this number, the product starts appearing in Low Stock alerts.',
      why:
          'It is the trigger for reordering early instead of discovering an empty shelf at the counter.',
      hint: 'Optional. The default is 5 units.',
      key: 'tour.product.threshold',
    ),
  ];

  static const List<GuideFieldSpec> _restockFields = [
    GuideFieldSpec(
      id: 'restock.quantity',
      workflowId: 'restock',
      title: 'Units received',
      explanation:
          'Enter how many units arrived in this delivery. They are added to the stock you already have, never replacing it.',
      why:
          'A restock creates a tracked batch with its own cost and expiry, so sales later deduct from the correct batch.',
      hint: 'Required. The quantity must be greater than zero.',
      required: true,
      key: 'tour.restock.quantity',
    ),
    GuideFieldSpec(
      id: 'restock.cost',
      workflowId: 'restock',
      title: 'Buying cost',
      explanation:
          'What this delivery cost you per unit. It updates the product buying price used for profit on future sales.',
      why: 'Supplier prices change; recording the new cost keeps profit accurate for this batch.',
      hint: 'Optional: it starts from the product current buying price.',
    ),
    GuideFieldSpec(
      id: 'restock.expiry',
      workflowId: 'restock',
      title: 'Batch expiry',
      explanation:
          'For perishables, set when this delivery expires. The batch is tracked and you get a warning before it does.',
      why: 'Different deliveries expire on different dates, so each batch keeps its own expiry.',
      hint: 'Optional: only for food or medicine.',
    ),
  ];

  static const List<GuideFieldSpec> _purchaseFields = [
    GuideFieldSpec(
      id: 'purchase.product',
      workflowId: 'purchase',
      title: 'Product purchased',
      explanation:
          'Choose the existing product this delivery belongs to. Purchases add stock to products you already stock.',
      why: 'Linking the delivery to a product is what updates inventory quantities.',
      hint: 'Required: pick the product from the list.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'purchase.quantity',
      workflowId: 'purchase',
      title: 'Quantity received',
      explanation: 'How many units the supplier delivered in this purchase.',
      why: 'This quantity is what gets added to your stock when you save.',
      hint: 'Required.',
      required: true,
      key: 'tour.purchase.qty',
    ),
    GuideFieldSpec(
      id: 'purchase.unitCost',
      workflowId: 'purchase',
      title: 'Unit cost',
      explanation:
          'What you paid the supplier per unit. The purchase total is the unit cost times the quantity.',
      why: 'It keeps the recorded purchase value and the product cost correct.',
      hint: 'Required.',
      required: true,
      key: 'tour.purchase.cost',
    ),
    GuideFieldSpec(
      id: 'purchase.supplier',
      workflowId: 'purchase',
      title: 'Supplier name',
      explanation:
          'Who delivered the stock. The supplier name appears in your purchase history and reports.',
      why: 'It makes it possible to trace where stock came from and who to pay.',
      hint: 'Optional, but useful for supplier records.',
    ),
    GuideFieldSpec(
      id: 'purchase.payment',
      workflowId: 'purchase',
      title: 'Paid or credit',
      explanation:
          'Paid means you settled the invoice now; credit means you still owe the supplier and the purchase is recorded as a payable.',
      why: 'It separates money already spent from money you still owe.',
      hint: 'Required: choose the status that matches how you actually paid.',
      required: true,
    ),
  ];

  static const List<GuideFieldSpec> _posFields = [
    GuideFieldSpec(
      id: 'pos.items',
      workflowId: 'pos_sale',
      title: 'Customer items',
      explanation:
          'Add each product the customer is buying. Stock is only deducted when the sale is confirmed, so the cart is safe to change.',
      why: 'A cart lets one customer pay for several products in a single sale.',
      hint: 'Add at least one product before opening the cart.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'pos.payment',
      workflowId: 'pos_sale',
      title: 'Payment method',
      explanation:
          'Cash takes full payment now. Debt records the unpaid balance against the customer so you can collect it later in Customer Debt.',
      why: 'It decides whether the sale is money received now or a customer debt to collect.',
      hint: 'Required: choose Cash or Debt before confirming.',
      required: true,
    ),
  ];

  static const List<GuideFieldSpec> _staffFields = [
    GuideFieldSpec(
      id: 'staff.name',
      workflowId: 'staff',
      title: 'Employee name and login',
      explanation:
          'The name and sign-in details for this employee. They use their own login on their own device.',
      why: 'Every action in the audit log is tied to the account that performed it.',
      hint: 'Required.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'staff.role',
      workflowId: 'staff',
      title: 'Role',
      explanation:
          'The role sets the starting permissions: Cashier for the till, Staff for everyday work, Manager for stock and reports, Admin for everything including staff.',
      why: 'It is the quickest safe way to give someone exactly the access their job needs.',
      hint: 'Required: pick the smallest role that lets them do their job.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'staff.branch',
      workflowId: 'staff',
      title: 'Branch access',
      explanation:
          'Which shop location this employee works in. Their stock and sales views follow this branch.',
      why: 'It stops staff at one shop from changing another shop records.',
      hint: 'Required when you have more than one branch.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'staff.permissions',
      workflowId: 'staff',
      title: 'Permissions',
      explanation:
          'Fine-grained switches for actions like refunds, deleting products or viewing reports. Untick anything the employee does not need.',
      why: 'Permissions shrink what an account can do without needing a second role.',
      hint: 'Optional: the role already provides sensible defaults.',
    ),
  ];

  static const List<GuideFieldSpec> _branchFields = [
    GuideFieldSpec(
      id: 'branch.name',
      workflowId: 'branch',
      title: 'Branch name',
      explanation: 'A clear name for this shop or warehouse location.',
      why: 'The name appears in the branch selector, transfers and every report.',
      hint: 'Required.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'branch.contact',
      workflowId: 'branch',
      title: 'Location and phone',
      explanation:
          'Where the branch is and how to reach it. This is for your records and receipts.',
      why: 'It helps staff and customers tell branches apart.',
      hint: 'Optional.',
    ),
  ];

  static const List<GuideFieldSpec> _transferFields = [
    GuideFieldSpec(
      id: 'transfer.route',
      workflowId: 'transfer',
      title: 'From and to branch',
      explanation:
          'Choose the branch the stock leaves and the branch that receives it. Both sides update in one local transaction.',
      why: 'It keeps each branch stock accurate when goods physically move.',
      hint: 'Required: source and destination must differ.',
      required: true,
    ),
    GuideFieldSpec(
      id: 'transfer.quantity',
      workflowId: 'transfer',
      title: 'Quantity to move',
      explanation:
          'How many units are moving. It cannot be more than the source branch has available.',
      why: 'The limit prevents transferring stock that is not there.',
      hint: 'Required.',
      required: true,
    ),
  ];

  static const List<GuideFieldSpec> _debtFields = [
    GuideFieldSpec(
      id: 'debt.amount',
      workflowId: 'debt_payment',
      title: 'Repayment amount',
      explanation:
          'How much the customer is paying now. It reduces what they still owe and can be partial or the full balance.',
      why: 'Recorded repayments keep the debt total and the sale profit correct.',
      hint: 'Required: it cannot exceed the remaining balance.',
      required: true,
    ),
  ];

  static final List<GuideFieldSpec> allFields = [
    ..._productFields,
    ..._restockFields,
    ..._purchaseFields,
    ..._posFields,
    ..._staffFields,
    ..._branchFields,
    ..._transferFields,
    ..._debtFields,
  ];

  static final Map<String, GuideFieldSpec> fieldById = {
    for (final f in allFields) f.id: f,
  };

  static final Map<String, GuideFieldSpec> fieldByKey = {
    for (final f in allFields)
      if (f.key != null) f.key!: f,
  };

  // ---------------------------------------------------------------------------
  // Workflows
  // ---------------------------------------------------------------------------

  static const List<GuideWorkflow> workflows = [
    GuideWorkflow(
      id: 'add_product',
      title: 'Add a product',
      sectionUid: 'inventory',
      purpose:
          'Register a new product once, with its prices, opening stock and optional barcode or expiry. After saving it appears in Inventory and can be sold or restocked.',
      fields: _productFields,
      startEvents: {'product:dialog'},
      completeEvents: {'product:saved'},
      actionId: 'tour.product.save',
      completionSummary:
          'The product now exists in Inventory for this branch with an opening batch carrying the quantity and expiry you entered. Stock counts, low-stock alerts and profit on future sales all read from it, and the save was written locally first so it survives a lost connection.',
    ),
    GuideWorkflow(
      id: 'restock',
      title: 'Restock inventory',
      sectionUid: 'inventory',
      purpose:
          'Add incoming units to a product you already stock. Each restock creates a tracked batch with its own cost and expiry, so sales later deduct from the right batch.',
      fields: _restockFields,
      startEvents: {'dialog:restock'},
      completeEvents: {'restock:saved'},
      actionId: 'tour.inventory.restock',
      completionSummary:
          'The units were added to the product stock and a new batch was recorded with the cost and expiry you entered. Low-stock alerts clear when the new total is above the threshold.',
    ),
    GuideWorkflow(
      id: 'purchase',
      title: 'Record a purchase',
      sectionUid: 'purchases',
      purpose:
          'Record a supplier delivery: what arrived, the unit cost, and whether it was paid or is still owed.',
      fields: _purchaseFields,
      startEvents: {'dialog:purchase'},
      completeEvents: {'purchase:saved'},
      actionId: 'tour.purchases.newPurchase',
      completionSummary:
          'The purchase was recorded, stock increased by the quantity you entered, and an unpaid purchase was added to what you owe that supplier.',
    ),
    GuideWorkflow(
      id: 'pos_sale',
      title: 'Complete a POS sale',
      sectionUid: 'sales',
      purpose:
          'Build the customer cart, choose Cash or Debt, and confirm. Stock deducts from the correct batch when the sale is confirmed, never while the cart is still open.',
      fields: _posFields,
      startEvents: {'pos:cart', 'dialog:checkout'},
      completeEvents: {'sale:completed'},
      actionId: 'tour.pos.checkout',
      completionSummary:
          'The sale was recorded with its items and payment method. Batch stock was deducted, profit was calculated, and the receipt now appears in Transactions. Anything unpaid is listed in Customer Debt.',
    ),
    GuideWorkflow(
      id: 'staff',
      title: 'Add an employee',
      sectionUid: 'users',
      purpose:
          'Create a staff login with a role, branch access and the exact permissions that person needs.',
      fields: _staffFields,
      startEvents: {'dialog:staff'},
      completeEvents: {'staff:saved'},
      actionId: 'tour.users.add',
      completionSummary:
          'The employee account was created with the role, branch and permissions you chose. They can now sign in on their own device, and their actions appear in the audit log under their name.',
    ),
    GuideWorkflow(
      id: 'branch',
      title: 'Create a branch',
      sectionUid: 'branches',
      purpose:
          'Add another shop or warehouse location. Each branch keeps its own stock, sales and staff access.',
      fields: _branchFields,
      startEvents: {'dialog:branch'},
      completeEvents: {'branch:saved'},
      actionId: 'tour.branches.add',
      completionSummary:
          'The branch was created with its own stock and sales. The branch selector at the top switches the whole app to it, and Transfer Stock moves units between branches.',
    ),
    GuideWorkflow(
      id: 'transfer',
      title: 'Transfer stock',
      sectionUid: 'inventory',
      purpose:
          'Move units from one branch to another while keeping both branches stock and batch history accurate.',
      fields: _transferFields,
      startEvents: {'dialog:transfer'},
      completeEvents: {'transfer:saved'},
      actionId: 'tour.inventory.transfer',
      completionSummary:
          'The units were deducted from the source branch and added to the destination in the same local transaction. Both changes appear in the audit history.',
    ),
    GuideWorkflow(
      id: 'debt_payment',
      title: 'Record a debt repayment',
      sectionUid: 'debt',
      purpose:
          'Record money a customer pays towards a credit sale, either partial or in full.',
      fields: _debtFields,
      completeEvents: {'debt:payment'},
      completionSummary:
          'The repayment was applied to the sale. The remaining balance dropped by the amount paid, and the sale stays in Customer Debt until it reaches zero.',
    ),
    GuideWorkflow(
      id: 'report_export',
      title: 'Export a report',
      sectionUid: 'reports',
      purpose:
          'Save the revenue, profit, top products and debt totals for the selected period as a PDF or Excel file on this device.',
      fields: [],
      completeEvents: {'report:exported', 'report:export:cancelled'},
      actionId: 'tour.reports.export',
      completionSummary:
          'If you saved it, the report contains revenue, net profit, order counts, top-selling products and debt totals for the period you selected. The confirmation banner shows the exact file path.',
    ),
    GuideWorkflow(
      id: 'transactions_export',
      title: 'Export transaction history',
      sectionUid: 'transactions',
      purpose:
          'Save the sales matching your current branch and date filter, including items, quantities, prices, profit and payment status, as a PDF or Excel file.',
      fields: [],
      completeEvents: {'transactions:exported', 'transactions:export:cancelled'},
      actionId: 'tour.transactions.export',
      completionSummary:
          'If you saved it, the file contains the sales matching your current branch and date filter, and the banner shows where it was written. Exporting never changes stock or sales.',
    ),
  ];

  static GuideWorkflow? workflowById(String id) {
    for (final w in workflows) {
      if (w.id == id) return w;
    }
    return null;
  }

  static GuideWorkflow? workflowForStartEvent(String event) {
    for (final w in workflows) {
      if (w.startEvents.contains(event)) return w;
    }
    return null;
  }

  static GuideWorkflow? workflowForCompletionEvent(String event) {
    for (final w in workflows) {
      if (w.completeEvents.contains(event)) return w;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  static const Map<String, _ActionMeta> _meta = {
    'tour.settings.deleteShop': _ActionMeta(
      permission: 'Shop owner or admin only',
      destructive: true,
      behavior:
          'Asks for password or Google verification, then an explicit typed confirmation, before anything is deleted.',
    ),
    'tour.settings.deleteAccount': _ActionMeta(
      permission: 'Any signed-in user, for their own login',
      destructive: true,
      behavior:
          'Verifies your identity and asks you to type DELETE before deactivating the login.',
    ),
    'tour.account.logout': _ActionMeta(
      permission: 'Any signed-in user',
      behavior: 'Ends the session on this device and returns to Sign In.',
      destructive: true,
    ),
    'tour.reports.export': _ActionMeta(
      permission: 'Requires the Advanced Reports plan feature',
      destination: 'reports',
      workflowId: 'report_export',
      behavior: 'Builds the file from the selected period and opens the save dialog.',
    ),
    'tour.transactions.export': _ActionMeta(
      destination: 'transactions',
      workflowId: 'transactions_export',
      behavior: 'Builds the file from the filtered sales and opens the save dialog.',
    ),
    'tour.inventory.newProduct': _ActionMeta(
      destination: 'inventory',
      workflowId: 'add_product',
      behavior: 'Opens the product dialog on the basic details step.',
    ),
    'tour.inventory.restock': _ActionMeta(
      destination: 'inventory',
      workflowId: 'restock',
      behavior: 'Opens product search, then the restock dialog for the product you pick.',
    ),
    'tour.purchases.add': _ActionMeta(
      destination: 'purchases',
      workflowId: 'restock',
      behavior: 'Opens product search, then the restock dialog.',
    ),
    'tour.purchases.newPurchase': _ActionMeta(
      destination: 'purchases',
      workflowId: 'purchase',
      behavior: 'Opens the full purchase form.',
    ),
    'tour.pos.checkout': _ActionMeta(
      destination: 'sales',
      workflowId: 'pos_sale',
      behavior: 'Opens the cart summary, where quantities and payment method are chosen.',
    ),
    'tour.users.add': _ActionMeta(
      destination: 'users',
      workflowId: 'staff',
      behavior: 'Opens the staff account wizard.',
    ),
    'tour.branches.add': _ActionMeta(
      destination: 'branches',
      workflowId: 'branch',
      behavior: 'Opens the new branch form.',
    ),
  };

  /// Extra controls that are not in the curated text registry yet still carry
  /// real behaviour worth explaining.
  static const List<GuideAction> _extras = [
    GuideAction(
      id: 'tour.product.save',
      title: 'Add Product',
      section: 'Inventory',
      summary:
          'Saves the product with its prices, opening quantity and opening batch for this branch.',
      why:
          'It is the only point where the product actually enters Inventory; the earlier form steps store nothing.',
      when: 'Once the details on the review step look right.',
      behavior:
          'Validates the form, then writes the product and its opening batch locally before syncing.',
      consequences:
          'Creates a real product and stock batch. Sales, low-stock alerts and profit reports read from it immediately.',
      destination: 'inventory',
      workflowId: 'add_product',
      anchorKey: 'tour.product.save',
    ),
    GuideAction(
      id: 'tour.product.next',
      title: 'Next Step',
      section: 'Inventory',
      summary:
          'Moves the product wizard forward to the next group of fields after checking the current one.',
      why:
          'It keeps the form short on a phone while still validating each stage before the final save.',
      when: 'When the current step is filled in and you want the next one.',
      behavior:
          'Checks the required fields on this step, then shows the next step or the review.',
      consequences:
          'Nothing is saved yet. The product only exists after Add Product succeeds.',
      destination: 'inventory',
      workflowId: 'add_product',
      anchorKey: 'tour.product.next',
    ),
    GuideAction(
      id: 'guide.changePassword',
      title: 'Change Password',
      section: 'Account',
      summary:
          'Changes the password for your personal sign-in and revokes older sessions on other devices.',
      why:
          'It limits who can open this account if a device is lost or a password is shared.',
      when: 'When you want to secure your login or suspect someone else knows the password.',
      behavior:
          'Asks for your current password and a new one, then updates the credential.',
      consequences:
          'Changes your login only. Inventory, sales and debts are untouched, and offline data stays queued.',
      permission: 'Your own account only',
      anchorKey: 'tour.account.profile',
    ),
    GuideAction(
      id: 'guide.accountMenu',
      title: 'Account menu',
      section: 'Header',
      summary:
          'Opens My Profile, Notifications, Legal & Support, Billing & Subscription, Appearance, Language and Log Out.',
      why: 'It groups the settings that belong to you rather than to the shop.',
      when: 'To manage your own login, plan or sign out.',
      behavior: 'Opens a menu; nothing is changed by opening it.',
      consequences: 'Read-only until you choose an item inside the menu.',
      anchorKey: 'tour.account.dropdown',
    ),
    GuideAction(
      id: 'guide.notifications',
      title: 'Notifications',
      section: 'Header',
      summary:
          'Shows low-stock, expiry and transfer alerts, with a badge for unread items.',
      why: 'Alerts tell you what needs attention before it costs a sale.',
      when: 'Check whenever the badge shows something new.',
      behavior: 'Opens the alert feed. Swiping an item marks it read.',
      consequences: 'Only notification read state changes; stock and sales are untouched.',
      anchorKey: 'tour.bell',
    ),
    GuideAction(
      id: 'guide.more',
      title: 'More menu',
      section: 'Navigation',
      summary:
          'On a phone, the bottom bar keeps the four busiest sections and the rest of the shop lives behind More.',
      why: 'It keeps the most-used tabs one tap away without hiding the rest.',
      when: 'When the section you need is not on the bottom bar.',
      behavior: 'Opens the list of remaining sections, including Settings and Manage Users.',
      consequences: 'Read-only: choosing a section only navigates.',
      anchorKey: 'tour.more',
    ),
    GuideAction(
      id: 'guide.branchSelector',
      title: 'Branch selector',
      section: 'Header',
      summary:
          'Switches the whole app between your shop branches, and can show all branches together where supported.',
      why:
          'Each branch keeps its own stock and sales, so the selector decides which shop you are looking at.',
      when: 'When you work in more than one shop or warehouse.',
      behavior: 'Changes the active branch and reloads the visible stock and sales.',
      consequences: 'Read-only: it changes what you see, never the data itself.',
    ),
    GuideAction(
      id: 'guide.sync',
      title: 'Sync status',
      section: 'Header',
      summary:
          'Shows whether the app is online and synced, actively syncing local changes, or offline.',
      why:
          'GM Inventory saves to the device first, so this tells you whether the server has caught up yet.',
      when: 'Before switching devices or closing the app after working offline.',
      behavior: 'Opens sync details and a manual retry.',
      consequences: 'Retrying pushes changes already saved locally; nothing local is deleted.',
      anchorKey: 'tour.blinker',
    ),
    GuideAction(
      id: 'guide.deleteProduct',
      title: 'Delete product',
      section: 'Inventory',
      summary:
          'Removes a product from the inventory list after confirmation.',
      why:
          'It is for products you will never sell again, not for items that are simply out of stock.',
      when: 'Only when the product is permanently discontinued and has no history you need.',
      behavior: 'Asks for confirmation, then removes the product.',
      consequences:
          'DESTRUCTIVE: the product disappears from inventory and future sales. Past sales records keep their own copy of the item name.',
      destructive: true,
    ),
    GuideAction(
      id: 'guide.quickSell',
      title: 'Quick sell',
      section: 'Point of Sale',
      summary:
          'Sells one unit of a product immediately, opening checkout for that single item.',
      why: 'It is the fastest path for a customer buying only one thing.',
      when: 'At the counter when the customer is buying just that item.',
      behavior: 'Opens the sell dialog with quantity 1; stock changes only when you confirm.',
      consequences: 'Deducts stock and records a sale once you confirm checkout.',
    ),
    GuideAction(
      id: 'guide.addToCart',
      title: 'Add to cart',
      section: 'Point of Sale',
      summary: 'Places one unit of the product in the current customer cart.',
      why: 'It lets one customer pay for several different products in one sale.',
      when: 'When the customer is buying more than one item.',
      behavior: 'Adds the item to the temporary cart and updates the cart total.',
      consequences: 'Stock is untouched until the sale is confirmed.',
    ),
    GuideAction(
      id: 'guide.refund',
      title: 'Refund',
      section: 'Transactions',
      summary:
          'Returns chosen quantities of a completed sale to their original batches and adjusts the sale total.',
      why: 'It keeps stock and revenue honest when a customer brings goods back.',
      when: 'When a customer returns a product from a recorded sale.',
      behavior: 'Opens the refund quantities, then asks for confirmation.',
      consequences:
          'Restores stock and reduces recorded revenue and profit for that sale. It cannot be undone from the sale screen.',
    ),
  ];

  static final Map<String, GuideAction> actions = _buildActions();

  static Map<String, GuideAction> _buildActions() {
    final result = <String, GuideAction>{};
    TutorialExplainRegistry.all.forEach((id, e) {
      final meta = _meta[id];
      result[id] = GuideAction(
        id: id,
        title: e.title,
        section: e.section,
        summary: e.whatItDoes,
        why: _whyFor(id, e),
        when: e.whenToUse,
        behavior: meta?.behavior ?? _behaviorFor(id, e),
        consequences: e.dataImpact,
        destructive: meta?.destructive ?? e.isDestructive,
        permission: meta?.permission,
        destination: meta?.destination,
        workflowId: meta?.workflowId,
        anchorKey: id,
      );
    });
    for (final extra in _extras) {
      result[extra.id] = extra;
    }
    return result;
  }

  static String _whyFor(String id, ControlExplanation e) {
    if (e.isDestructive) {
      return 'It exists so the business can be closed or cleaned up deliberately, with confirmation, rather than by accident.';
    }
    switch (e.section) {
      case 'Inventory':
        return 'It keeps stock counts, costs and batches accurate so sales and profit stay trustworthy.';
      case 'Point of Sale':
        return 'It is part of turning a customer order into a recorded sale without losing stock accuracy.';
      case 'Transactions':
        return 'It is how completed sales are reviewed, corrected or exported for records.';
      case 'Purchases':
        return 'It connects supplier deliveries to the stock they create.';
      case 'Reports':
        return 'It turns the recorded sales and stock into information you can act on or share.';
      case 'Settings':
        return 'It changes how the shop or your account behaves, not what has already been sold.';
      case 'Header':
        return 'It gives fast access to the status and controls that apply across the whole app.';
      default:
        return 'It supports the work this screen is for, without changing anything outside its scope.';
    }
  }

  static String _behaviorFor(String id, ControlExplanation e) {
    if (e.isDestructive) {
      return 'Asks for confirmation and, for account actions, verification before anything is removed.';
    }
    if (e.dataImpact.toLowerCase().startsWith('read-only')) {
      return 'Opens or filters what is shown; it does not write anything.';
    }
    if (e.dataImpact.toLowerCase().startsWith('creates') ||
        e.dataImpact.toLowerCase().startsWith('adds')) {
      return 'Opens the form that records the new entry.';
    }
    return 'Opens the feature it names and applies the change you confirm.';
  }

  static GuideAction? action(String? id) {
    if (id == null) return null;
    return actions[id];
  }

  static GuideAction navigationAction({
    required String uid,
    required String? label,
    String? anchorKey,
  }) {
    final name = label ?? sectionTitleFor(uid);
    final purpose = sectionPurposeFor(uid);
    return GuideAction(
      id: 'guide.nav.$uid',
      title: 'Open $name',
      section: 'Navigation',
      summary: 'Switches the app to $name: $purpose',
      why:
          'The sidebar and bottom bar are always available, so you can move to any permitted section without losing your place.',
      when: 'Whenever that part of the shop matters.',
      behavior: 'Changes the visible section and reloads its data.',
      consequences:
          'Read-only: changing tab never changes stock, sales or debts.',
      destination: uid,
      anchorKey: anchorKey,
    );
  }

  /// Turns a common glyph into the verb its button performs. Used only when a
  /// control has no key, label or tooltip.
  static String? iconWord(IconData? icon) {
    if (icon == null) return null;
    if (icon == Icons.add) return 'Add';
    if (icon == Icons.edit || icon == Icons.edit_note) return 'Edit';
    if (icon == Icons.delete || icon == Icons.delete_outline) return 'Delete';
    if (icon == Icons.search) return 'Search';
    if (icon == Icons.filter_list || icon == Icons.filter_alt) return 'Filter';
    if (icon == Icons.download || icon == Icons.file_download) return 'Export';
    if (icon == Icons.print) return 'Print';
    if (icon == Icons.refresh || icon == Icons.sync) return 'Sync';
    if (icon == Icons.close) return 'Close';
    if (icon == Icons.arrow_back) return 'Back';
    if (icon == Icons.camera_alt || icon == Icons.qr_code_scanner) {
      return 'Scan barcode';
    }
    if (icon == Icons.notifications || icon == Icons.notifications_none) {
      return 'Notifications';
    }
    if (icon == Icons.visibility || icon == Icons.visibility_outlined) {
      return 'View';
    }
    if (icon == Icons.more_vert || icon == Icons.more_horiz) return 'More options';
    if (icon == Icons.shopping_cart) return 'Cart';
    if (icon == Icons.payment || icon == Icons.point_of_sale) return 'Pay';
    if (icon == Icons.person_add || icon == Icons.group_add) return 'Add';
    if (icon == Icons.swap_horiz) return 'Transfer';
    return null;
  }

  /// Explains a control the knowledge base has no entry for, using the verb in
  /// its label. This is the last resort, and its text stays honest about what a
  /// generic control does instead of pretending to know more.
  static GuideAction inferFromLabel({
    required String label,
    required String section,
    bool destructiveHint = false,
  }) {
    final l = label.toLowerCase();
    bool has(String pattern) => RegExp(pattern).hasMatch(l);

    String title = label;
    String summary;
    String why;
    String when;
    String behavior;
    String consequences;
    var destructive = destructiveHint;

    if (destructiveHint ||
        has(r'\b(delete|remove|clear|reset|discard|logout|log out)\b')) {
      destructive = true;
      summary =
          'Pressing $label removes or ends something in this shop. The app asks for confirmation first, and removed data cannot be recovered.';
      why =
          'It exists so data can be removed deliberately rather than by accident.';
      when =
          'Only when you really mean to remove it. It is not part of normal selling or stocking.';
      behavior = 'Shows a confirmation or verification step before removing anything.';
      consequences =
          'DESTRUCTIVE: removes saved data for this branch or account and syncs the removal to your other devices.';
    } else if (has(r'(export|download|pdf|excel|print|share)')) {
      summary =
          '$label builds a file from what is currently shown on this screen, respecting the branch and date filters you selected, and saves it to this device.';
      why =
          'It lets you take the numbers outside the app for printing, bookkeeping or a tax office.';
      when = 'When you need an offline copy of what this screen shows.';
      behavior = 'Builds the file and opens the system save dialog.';
      consequences = 'Read-only: exporting never changes stock, sales or debts.';
    } else if (has(r'\b(save|add|create|confirm|submit|update|apply|done)\b')) {
      summary =
          'Pressing $label saves what you have entered on this screen. The change is written to this device first, then syncs to your other devices.';
      why =
          'It commits the form so the record appears in lists and totals for this branch.';
      when = 'Once the details in the form are exactly what you want stored.';
      behavior = 'Validates the form, then saves the record if it is valid.';
      consequences =
          'Creates or updates a record for this branch; it appears in lists and totals immediately after saving.';
    } else if (has(r'\b(cancel|close|back|dismiss|no|skip)\b')) {
      summary = '$label closes this screen without saving anything you typed here.';
      why = 'It lets you back out of something you opened by mistake.';
      when = 'When you changed your mind or opened the wrong thing.';
      behavior = 'Closes the current screen or dialog.';
      consequences = 'No data is written or changed.';
    } else if (has(r'(search|filter|scan|sort|camera|barcode)')) {
      summary =
          '$label narrows what is listed on this screen or reads a barcode into the search box. It only changes what you see, not what is stored.';
      why = 'It is faster than scrolling when you know what you are looking for.';
      when = 'To find one product, sale or record quickly.';
      behavior = 'Filters or scans; nothing is written.';
      consequences = 'Read-only: nothing in stock, sales or debts changes.';
    } else if (has(r'(restock|receive|stock in)')) {
      summary =
          '$label records new units arriving for an existing product, with the cost and, for perishables, the expiry.';
      why = 'Each delivery becomes a tracked batch so sales deduct from the right stock.';
      when = 'When a supplier delivery or a transfer arrives at your shop.';
      behavior = 'Opens the restock form for a product.';
      consequences =
          'Raises the product quantity and adds a batch; low-stock alerts clear once the total is above the threshold.';
    } else if (has(r'(transfer|move)')) {
      summary =
          '$label moves units from one branch to another, keeping both branches stock and batch history accurate.';
      why = 'It records goods that physically move between your shops.';
      when = 'When stock is moved between shops or the warehouse.';
      behavior = 'Opens the transfer form.';
      consequences =
          'Deducts from the source branch and adds to the destination in the same local transaction.';
    } else if (has(r'(refund|return)')) {
      summary =
          '$label returns chosen quantities of a completed sale to their original batches and adjusts the sale total.';
      why = 'It keeps stock and revenue honest when a customer brings goods back.';
      when = 'When a customer returns a product.';
      behavior = 'Asks for the quantities to return, then confirms.';
      consequences =
          'Restores stock and reduces recorded revenue and profit for that sale.';
    } else if (has(r'(sell|checkout|pay|cart|buy)')) {
      summary =
          '$label adds the item to the current customer order and takes you towards payment.';
      why = 'It is how a customer order becomes a recorded sale.';
      when = 'At the counter while serving a customer.';
      behavior = 'Adds to the cart or opens checkout; stock changes only on confirmation.';
      consequences =
          'Stock is only deducted when the sale is completed; the cart itself changes nothing.';
    } else if (has(r'(sync|refresh|retry|reload)')) {
      summary =
          '$label retries the connection and pushes queued local changes, or reloads what is shown.';
      why = 'Offline-first work is saved locally, and this is how it reaches the server.';
      when = 'When the sync indicator shows pending changes or you were offline.';
      behavior = 'Retries sync or reloads the current data.';
      consequences =
          'Sends changes already saved on this device; nothing local is deleted.';
    } else {
      summary =
          '$label runs its action on the $section screen. Whatever it opens or changes is written to this device first and then synced.';
      why = 'It supports the work this screen is for.';
      when = 'Whenever you need that action while working in $section.';
      behavior = 'Opens the feature it names or applies the action it names.';
      consequences =
          'It changes only what this action manages; the guide never presses it for you.';
    }

    return GuideAction(
      id: 'guide.inferred.$label',
      title: title,
      section: section,
      summary: summary,
      why: why,
      when: when,
      behavior: behavior,
      consequences: consequences,
      destructive: destructive,
      inferred: true,
    );
  }
}
