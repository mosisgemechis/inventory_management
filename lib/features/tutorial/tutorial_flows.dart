import 'package:flutter/material.dart';

import 'tutorial_engine.dart';

/// Metadata + builder for an individual interactive workflow tutorial
/// accessible from the Learning & Tutorials Hub.
class TutorialModule {
  const TutorialModule({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.requiredTabUid,
    required this.steps,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String requiredTabUid;
  final List<TutorialStep> steps;
}

/// Sidebar order, used to know whether a tab is behind More on a phone.
const List<String> _tabOrder = [
  'overview',
  'inventory',
  'sales',
  'transactions',
  'purchases',
  'debt',
  'reports',
  'users',
  'branches',
  'audit',
  'settings',
];

List<TutorialStep> _navSteps({
  required String uid,
  required String label,
  required String body,
  required Set<String> tabUids,
  required bool isDesktop,
}) {
  final itemIndex = _tabOrder.indexOf(uid);
  final needsMore = !isDesktop && itemIndex >= 4 && tabUids.contains(uid);
  if (needsMore) {
    return [
      TutorialStep(
        id: 'more_$uid',
        title: 'Everything else is in More',
        body:
            'The bottom bar keeps the four busiest sections. "$label" and the rest of the shop live behind More.',
        targetKey: 'tour.more',
        hint: 'Tap More to open the menu.',
        event: 'more:open',
      ),
      TutorialStep(
        id: 'nav_$uid',
        title: 'Open $label',
        body: body,
        targetKey: 'tour.more.$uid',
        hint: 'Pick "$label" from this menu.',
        event: 'tab:$uid',
      ),
    ];
  }
  return [
    TutorialStep(
      id: 'nav_$uid',
      title: 'Open $label',
      body: body,
      targetKey: 'tour.nav.$uid',
      hint: isDesktop
          ? 'Tap "$label" in the left sidebar.'
          : 'Tap "$label" in the bottom bar.',
      event: 'tab:$uid',
    ),
  ];
}

List<TutorialStep> _blinkerSteps() => const [
      TutorialStep(
        id: 'sync_blinker',
        title: 'Live sync status blinker',
        body:
            'This blinking dot shows your connection & sync state. Green means online and synced, pulsing amber means changes are syncing, and offline means your sales & stock are saved safely on this device until you reconnect.',
        targetKey: 'tour.blinker',
        hint: 'Tap the blinker anytime to see sync details or retry.',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _dashboardSteps() => [
      const TutorialStep(
        id: 'dashboard_overview',
        title: 'Your shop at a glance',
        body:
            'These cards show live Revenue, Net Profit, Transactions, Low Stock, and Expiry Alerts for the selected period. Tap any card to jump straight to that section.',
        targetKey: 'tour.home.kpis',
        openTab: 'overview',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'notifications',
        title: 'Your alerts live here',
        body:
            'Low stock, expiring batches and stock transfers arrive in this bell. The badge counts what is unread, and swiping an item marks it read.',
        targetKey: 'tour.bell',
        openTab: 'overview',
        hint: 'Open it once to see the panel, then continue.',
        advance: TutorialAdvance.onContinue,
      ),
      ..._blinkerSteps(),
    ];

List<TutorialStep> _inventoryBrowseSteps(
        Set<String> tabUids, bool isDesktop) =>
    [
      ..._navSteps(
        uid: 'inventory',
        label: 'Inventory',
        body:
            'Inventory holds every product you sell, with its stock, cost, price and expiry. Open it to search, add, edit, restock, or transfer items.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'inventory_search',
        title: 'Find anything fast',
        body:
            'Type a name or barcode here to filter the list, or use the dropdown beside it to filter by Healthy, Low Stock, Out of Stock, or Expiring.',
        targetKey: 'tour.inventory.search',
        openTab: 'inventory',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'inventory_list',
        title: 'Manage your products',
        body:
            'Every product card shows current stock, prices, and expiry status. Tap any product to view details, edit prices, or check its batches.',
        targetKey: 'tour.inventory.list',
        openTab: 'inventory',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _addProductSteps(Set<String> tabUids, bool isDesktop,
        {bool includeNav = true}) =>
    [
      if (includeNav)
        ..._navSteps(
          uid: 'inventory',
          label: 'Inventory',
          body:
              'First, open Inventory where all products are registered and managed.',
          tabUids: tabUids,
          isDesktop: isDesktop,
        ),
      const TutorialStep(
        id: 'inventory_new',
        title: 'Register your first product',
        body:
            'This button opens the product wizard. Press it now — the next steps walk through the real form.',
        targetKey: 'tour.inventory.newProduct',
        openTab: 'inventory',
        hint: 'The tour continues by itself once the wizard opens.',
        event: 'product:dialog',
      ),
      const TutorialStep(
        id: 'product_name',
        title: 'Name the product',
        body:
            'Enter what you call it at the counter. Keep it short and recognisable so you and your staff can find it fast.',
        targetKey: 'tour.product.name',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_barcode',
        title: 'Barcode (optional)',
        body:
            'Scan or type the barcode here. With a barcode saved, the scanner at the till finds the product instantly.',
        targetKey: 'tour.product.barcode',
        hint: 'Leave it empty if the product has no barcode.',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_expiry',
        title: 'Expiry date, where it applies',
        body:
            'For medicine or food, set the expiry here. The app creates and tracks batches automatically—you never need to enter batch numbers manually.',
        targetKey: 'tour.product.expiry',
        hint: 'Perishable goods only — otherwise leave it blank.',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_next_1',
        title: 'Next: pricing and stock',
        body:
            'Press Next Step when basic details are ready. The wizard moves to buying cost, selling price, and opening stock.',
        targetKey: 'tour.product.next',
        hint: 'Tap Next Step in the dialog.',
        event: 'product:step1',
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_buy',
        title: 'What you paid per unit',
        body:
            'Buying Cost is what the supplier charged you. GM Inventory uses it to calculate profit on every sale.',
        targetKey: 'tour.product.buy',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_sell',
        title: 'What you charge',
        body:
            'Selling Price is what the customer pays. The profit & margin bar below updates live as you type.',
        targetKey: 'tour.product.sell',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_qty',
        title: 'Opening stock',
        body:
            'Initial Quantity is the stock you have right now. Sales deduct from it and restocks add to it automatically.',
        targetKey: 'tour.product.qty',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_threshold',
        title: 'Low-stock warning level',
        body:
            'Below this quantity, the product appears in Low Stock alerts on your Dashboard.',
        targetKey: 'tour.product.threshold',
        advance: TutorialAdvance.onContinue,
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_next_2',
        title: 'Review before saving',
        body:
            'Press Next Step to review everything. Nothing is saved to your stock until you confirm on the summary.',
        targetKey: 'tour.product.next',
        hint: 'Tap Next Step in the dialog.',
        event: 'product:step2',
        allowMissingTarget: true,
      ),
      const TutorialStep(
        id: 'product_save',
        title: 'Add it to your inventory',
        body:
            'Press Add Product. This performs a real save: your product and its opening batch are created immediately.',
        targetKey: 'tour.product.save',
        hint: 'The tour continues automatically once the product is saved.',
        event: 'product:saved',
        afterTitle: 'Product saved',
        afterBody:
            'The product now exists in Inventory for this branch, with an opening batch carrying the quantity and expiry you entered. Stock counts, low-stock alerts and profit on future sales all read from it, and the save is written locally first so it survives a lost connection.',
      ),
      const TutorialStep(
        id: 'product_saved',
        title: 'Product added!',
        body:
            'Your product now appears in the Inventory list with its stock and prices. Tap it anytime to edit details or restock.',
        targetKey: 'tour.inventory.list',
        openTab: 'inventory',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _editProductSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'inventory',
        label: 'Inventory',
        body: 'Open Inventory to pick a product you want to update.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'edit_find',
        title: 'Find the product to edit',
        body:
            'Search by name or barcode to locate the item you want to update.',
        targetKey: 'tour.inventory.search',
        openTab: 'inventory',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'edit_tap_card',
        title: 'Open & edit the product',
        body:
            'Tap any product card in the list (or its edit icon) to update its name, barcode, prices, or low-stock alert threshold, then save.',
        targetKey: 'tour.inventory.list',
        openTab: 'inventory',
        hint:
            'Stock quantities are changed via Restock or Sales to keep batch history accurate.',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _restockSteps(Set<String> tabUids, bool isDesktop,
        {bool includeNav = true}) =>
    [
      if (includeNav)
        ..._navSteps(
          uid: 'inventory',
          label: 'Inventory',
          body: 'Open Inventory to add new stock to an existing product.',
          tabUids: tabUids,
          isDesktop: isDesktop,
        ),
      const TutorialStep(
        id: 'restock_btn',
        title: 'Quick Restock',
        body:
            'Tap Restock to add incoming units to any product. Each restock automatically creates a tracked batch with its own cost and expiry date.',
        targetKey: 'tour.inventory.restock',
        openTab: 'inventory',
        allowMissingTarget: true,
        event: 'dialog:restock',
        afterTitle: 'Restock dialog',
        afterBody:
            'Enter the units received, what they cost and (for perishables) the expiry, then save. The app adds a tracked batch and raises the product stock immediately; low-stock alerts clear when the new total is above the threshold.',
      ),
    ];

List<TutorialStep> _transferStockSteps(Set<String> tabUids, bool isDesktop,
        {bool includeNav = true}) =>
    [
      if (includeNav)
        ..._navSteps(
          uid: 'inventory',
          label: 'Inventory',
          body: 'Open Inventory to move stock between your shop branches.',
          tabUids: tabUids,
          isDesktop: isDesktop,
        ),
      const TutorialStep(
        id: 'transfer_btn',
        title: 'Transfer Stock between branches',
        body:
            'Tap Transfer to move units from one branch to another. Both branches update their stock levels and batch records automatically.',
        targetKey: 'tour.inventory.transfer',
        openTab: 'inventory',
        allowMissingTarget: true,
        event: 'dialog:transfer',
        afterTitle: 'Transfer dialog',
        afterBody:
            'Choose the source and destination branch, the product and the units. Saving deducts from the source and adds to the destination in the same local transaction, and both appear in the audit history.',
      ),
    ];

List<TutorialStep> _purchasesSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'purchases',
        label: 'Purchases',
        body:
            'Purchases records supplier deliveries, updates inventory stock automatically, and tracks supplier payments or payables.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'purchases_search',
        title: 'Search purchase history',
        body:
            'Search by product name or barcode to review past supplier deliveries and costs.',
        targetKey: 'tour.purchases.search',
        openTab: 'purchases',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'purchases_restock',
        title: 'Restock existing stock',
        body:
            'Use Restock here to quickly add units from a supplier to an existing product and record the supplier invoice.',
        targetKey: 'tour.purchases.add',
        openTab: 'purchases',
        event: 'dialog:restock',
        afterTitle: 'Restock from here',
        afterBody:
            'This opens the same restock dialog on the purchase screen: choose the product, units and supplier cost. The stock and batch history update exactly as they do from Inventory.',
      ),
      const TutorialStep(
        id: 'purchases_new',
        title: 'Add a full Purchase record',
        body:
            'Tap Add Purchase to record a supplier purchase with unit cost, supplier name, and paid or credit status.',
        targetKey: 'tour.purchases.newPurchase',
        openTab: 'purchases',
        event: 'dialog:purchase',
        afterTitle: 'Purchase record',
        afterBody:
            'The purchase form records what the supplier delivered: product, quantity, unit cost, and whether it was paid or on credit. Saving increases your stock and, for credit, adds the amount to what you owe that supplier.',
      ),
    ];

List<TutorialStep> _posSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'sales',
        label: 'Point of Sale',
        body:
            'The till. Build a customer cart, take payment, and stock deducts automatically when the sale completes.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'pos_search',
        title: 'Find the product to sell',
        body:
            'Search by name or tap the camera icon to scan a barcode straight into the till.',
        targetKey: 'tour.pos.search',
        openTab: 'sales',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'pos_add_cart',
        title: 'Add items to the cart',
        body:
            'Tap Add on a product card to place 1 unit in the cart. Use this when a customer is buying multiple products together.',
        targetKey: 'tour.pos.addCart',
        openTab: 'sales',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'pos_quick_sell',
        title: 'Or quick-sell 1 item',
        body:
            'Tap Sell on a product card to jump straight to checkout for a single-item sale.',
        targetKey: 'tour.pos.quickSell',
        openTab: 'sales',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'pos_checkout',
        title: 'Review cart & complete sale',
        body:
            'Once items are in the cart, the View Cart bar appears at the bottom. Open it to adjust quantities, pick Cash or Credit (Debt), and confirm the sale.',
        targetKey: 'tour.pos.checkout',
        openTab: 'sales',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _transactionsSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'transactions',
        label: 'Transactions',
        body:
            'Sales History shows every completed sale, payment method, profit, and receipt.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'tx_list',
        title: 'Inspect receipts & process refunds',
        body:
            'Tap any transaction in the list to view sold items, customer details, or tap Refund to return units and restore batch stock.',
        targetKey: 'tour.transactions.list',
        openTab: 'transactions',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'tx_export',
        title: 'Export Transaction History',
        body:
            'Exports your filtered sales history (items, quantities, prices, profit, payment status, and timestamps) to PDF or Excel (.xlsx). The file is saved to your device storage and its path is shown in a confirmation banner.',
        targetKey: 'tour.transactions.export',
        openTab: 'transactions',
        event: 'transactions:exported|transactions:export:cancelled',
        afterTitle: 'Transaction history export',
        afterBody:
            'If you saved it, the file contains the sales matching your current branch and date filter: items, quantities, prices, profit, payment status and timestamps. It is saved as PDF or Excel to your device storage and the banner shows where it was written.',
      ),
    ];

List<TutorialStep> _refundSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'transactions',
        label: 'Transactions',
        body: 'Refunds are processed from completed sales in Transactions.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'refund_select',
        title: 'Open the sale to refund',
        body:
            'Tap any completed transaction to open its details, then press the red Refund button, choose the quantity to return, and confirm. Returned units are restored to their original batch.',
        targetKey: 'tour.transactions.list',
        openTab: 'transactions',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _employeesSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'users',
        label: 'Manage Users',
        body:
            'Add staff accounts and control what each employee can view or do.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'users_add',
        title: 'Add an employee account',
        body:
            'Tap Add Account to create a Cashier, Staff, Manager, or Admin login and assign branch access & permissions.',
        targetKey: 'tour.users.add',
        openTab: 'users',
        event: 'dialog:staff',
        afterTitle: 'Employee wizard',
        afterBody:
            'The wizard creates the login, sets the role (Cashier, Staff, Manager or Admin), assigns branch access and ticks the permissions that role may use. The person can sign in on their own device; nothing is shared until you save.',
      ),
    ];

List<TutorialStep> _branchesSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'branches',
        label: 'Manage Branches',
        body:
            'Create and manage multiple shop locations, each with its own stock and sales.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'branches_add',
        title: 'Create a new branch',
        body:
            'Tap New Branch to add another store or warehouse location. You can switch branches from the top bar or transfer stock between them.',
        targetKey: 'tour.branches.add',
        openTab: 'branches',
        event: 'dialog:branch',
        afterTitle: 'New branch',
        afterBody:
            'The branch is created with its own stock and sales, and the branch selector at the top switches the whole app to it. Use Transfer Stock to move units between branches afterwards.',
      ),
    ];

List<TutorialStep> _reportsSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'reports',
        label: 'Reports',
        body: 'Sales, profit, and stock performance across any period.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'reports_filters',
        title: 'Switch reporting periods',
        body:
            'Use Daily, Weekly, Monthly, or Custom date filters to inspect revenue, net profit, and top-selling products.',
        targetKey: 'tour.reports.filters',
        openTab: 'reports',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'reports_export',
        title: 'Export Report (PDF & Excel)',
        body:
            'Exports Revenue, Net Profit, Order counts, Top-selling products, and Debt totals for the selected period into PDF or Excel (.xlsx). The file is saved to your device storage and the path appears on screen (requires Advanced Reports).',
        targetKey: 'tour.reports.export',
        openTab: 'reports',
        allowMissingTarget: true,
        event: 'report:exported|report:export:cancelled',
        afterTitle: 'Report export',
        afterBody:
            'If you saved it, the report contains revenue, net profit, order counts, top-selling products and debt totals for the period you selected. It was written as PDF or Excel (.xlsx) to your device storage, and the confirmation banner shows the exact file path.',
      ),
    ];

List<TutorialStep> _debtsSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'debt',
        label: 'Customer Debt',
        body:
            'Track unpaid credit sales and record partial or full customer repayments.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'debt_list',
        title: 'Collect & track balances',
        body:
            'Sales completed on Credit (Debt) in POS appear here automatically. Tap a customer entry to record a payment and reduce their balance.',
        targetKey: 'tour.debt.list',
        openTab: 'debt',
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _settingsSteps(Set<String> tabUids, bool isDesktop) => [
      ..._navSteps(
        uid: 'settings',
        label: 'Settings',
        body:
            'Shop profile, language, currency, theme, and account tools live here.',
        tabUids: tabUids,
        isDesktop: isDesktop,
      ),
      const TutorialStep(
        id: 'settings_profile',
        title: 'Shop Profile',
        body:
            'Set your shop name, contact details, and logo used on customer receipts.',
        targetKey: 'tour.settings.profile',
        openTab: 'settings',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'settings_language',
        title: 'Language Selection',
        body:
            'Switch the app language (English, Amharic, Arabic, French, Spanish, and more) at any time.',
        targetKey: 'tour.settings.language',
        openTab: 'settings',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'settings_currency',
        title: 'Currency Selection',
        body:
            'Choose your display currency. Formatting updates across your whole shop.',
        targetKey: 'tour.settings.currency',
        openTab: 'settings',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'settings_theme',
        title: 'Light & Dark Theme',
        body:
            'Toggle between Light and Dark mode to match your counter lighting.',
        targetKey: 'tour.settings.theme',
        openTab: 'settings',
        advance: TutorialAdvance.onContinue,
      ),
      const TutorialStep(
        id: 'settings_delete_shop',
        title: 'Delete Shop (Destructive)',
        body:
            'Permanently deletes this shop, deactivates all member accounts, and removes local data that has not synced. It requires password or Google verification and explicit confirmation — never tap this unless you truly intend to close the shop.',
        targetKey: 'tour.settings.deleteShop',
        openTab: 'settings',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _accountAndLogoutSteps() => const [
      TutorialStep(
        id: 'account_menu_open',
        title: 'Open your Account Menu',
        body:
            'Tap your profile avatar here to access My Profile, Change Password, Billing & Subscription, Appearance, Language, and Log Out.',
        targetKey: 'tour.account.dropdown',
        hint: 'Tap the account button, or press Continue to read about it.',
        event: 'account:opened',
        advance: TutorialAdvance.onContinue,
        afterTitle: 'Your account menu',
        afterBody:
            'From here you can open My Profile, change your password, check Billing & Subscription, switch appearance or language, and log out. Nothing on this menu changes shop data except ending this device session.',
      ),
      TutorialStep(
        id: 'account_profile_password',
        title: 'My Profile & Change Password',
        body:
            'Inside My Profile you can update your display name and Change Password. Changing your password updates your login credential and ends other sessions without affecting any shop inventory or sales.',
        targetKey: 'tour.account.profile',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
      TutorialStep(
        id: 'settings_subscription',
        title: 'Plans & Subscription',
        body:
            'Open Billing & Subscription from the Account Menu to check your active plan, limits, and Pro features like Advanced Reports and multi-branch tools.',
        targetKey: 'tour.account.subscription',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
      TutorialStep(
        id: 'account_logout',
        title: 'Log Out safely',
        body:
            'Log Out ends your authenticated session on this device. It does NOT delete your account or shop data, and any unsynchronized offline sales or stock changes stay safely queued locally until you sign back in.',
        targetKey: 'tour.account.logout',
        hint: 'Press Continue — the tutorial will never log you out automatically.',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
    ];

List<TutorialStep> _subscriptionSteps() => const [
      TutorialStep(
        id: 'sub_open_account',
        title: 'Open your Account Menu',
        body:
            'Your active plan, limits, and Pro features live inside your Account Menu. Tap your profile avatar to open it.',
        targetKey: 'tour.account.dropdown',
        hint: 'Tap your profile avatar.',
        event: 'account:opened',
      ),
      TutorialStep(
        id: 'settings_subscription',
        title: 'Plans & Subscription',
        body:
            'Choose Billing & Subscription to view your current plan, branch/staff limits, and upgrade options like Advanced Reports.',
        targetKey: 'tour.account.subscription',
        allowMissingTarget: true,
        advance: TutorialAdvance.onContinue,
      ),
    ];

/// Returns all individual workflow tutorials available to this user's permissions.
List<TutorialModule> buildTutorialModules({
  required Set<String> tabUids,
  required bool isDesktop,
}) {
  final all = <TutorialModule>[
    TutorialModule(
      id: 'dashboard',
      title: 'Dashboard Overview',
      subtitle: 'KPI cards, alerts bell, and sync blinker',
      icon: Icons.dashboard_rounded,
      requiredTabUid: 'overview',
      steps: _dashboardSteps(),
    ),
    TutorialModule(
      id: 'blinker',
      title: 'Sync Status Blinker',
      subtitle: 'Understand online, syncing, and offline indicators',
      icon: Icons.sync_rounded,
      requiredTabUid: 'overview',
      steps: _blinkerSteps(),
    ),
    TutorialModule(
      id: 'inventory',
      title: 'Browse & Search Inventory',
      subtitle: 'Search, barcode filter, and stock health',
      icon: Icons.inventory_2_rounded,
      requiredTabUid: 'inventory',
      steps: _inventoryBrowseSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'add_product',
      title: 'Add Your First Product',
      subtitle: 'Guided wizard from name & expiry to saving',
      icon: Icons.add_box_rounded,
      requiredTabUid: 'inventory',
      steps: _addProductSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'edit_product',
      title: 'Edit Product Details',
      subtitle: 'Update prices, barcodes, and alert thresholds',
      icon: Icons.edit_note_rounded,
      requiredTabUid: 'inventory',
      steps: _editProductSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'restock',
      title: 'Restock Inventory',
      subtitle: 'Add new stock with automatic batch tracking',
      icon: Icons.add_to_photos_rounded,
      requiredTabUid: 'inventory',
      steps: _restockSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'transfer_stock',
      title: 'Transfer Stock',
      subtitle: 'Move stock between your shop branches',
      icon: Icons.swap_horiz_rounded,
      requiredTabUid: 'inventory',
      steps: _transferStockSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'purchases',
      title: 'Purchases & Suppliers',
      subtitle: 'Record supplier deliveries and stock intake',
      icon: Icons.local_shipping_rounded,
      requiredTabUid: 'purchases',
      steps: _purchasesSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'pos',
      title: 'Point of Sale (POS)',
      subtitle: 'Search, add to cart, quick-sell, and checkout',
      icon: Icons.point_of_sale_rounded,
      requiredTabUid: 'sales',
      steps: _posSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'transactions',
      title: 'Sales History',
      subtitle: 'Review receipts, profit, and export sales',
      icon: Icons.receipt_long_rounded,
      requiredTabUid: 'transactions',
      steps: _transactionsSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'refunds',
      title: 'Process a Refund',
      subtitle: 'Return items and restore batch stock',
      icon: Icons.assignment_return_rounded,
      requiredTabUid: 'transactions',
      steps: _refundSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'employees',
      title: 'Employees & Roles',
      subtitle: 'Create staff accounts and set permissions',
      icon: Icons.people_alt_rounded,
      requiredTabUid: 'users',
      steps: _employeesSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'branches',
      title: 'Manage Branches',
      subtitle: 'Add store locations and manage multi-branch stock',
      icon: Icons.store_mall_directory_rounded,
      requiredTabUid: 'branches',
      steps: _branchesSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'reports',
      title: 'Business Reports',
      subtitle: 'Daily/weekly/monthly metrics & PDF/Excel export',
      icon: Icons.bar_chart_rounded,
      requiredTabUid: 'reports',
      steps: _reportsSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'debts',
      title: 'Customer Debts',
      subtitle: 'Track credit sales and collect repayments',
      icon: Icons.account_balance_wallet_rounded,
      requiredTabUid: 'debt',
      steps: _debtsSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'settings',
      title: 'Shop Settings',
      subtitle: 'Shop profile, language, currency, and theme',
      icon: Icons.settings_rounded,
      requiredTabUid: 'settings',
      steps: _settingsSteps(tabUids, isDesktop),
    ),
    TutorialModule(
      id: 'subscriptions',
      title: 'Plans & Subscriptions',
      subtitle: 'Check your plan and Pro features',
      icon: Icons.workspace_premium_rounded,
      requiredTabUid: 'settings',
      steps: _subscriptionSteps(),
    ),
    TutorialModule(
      id: 'account_logout',
      title: 'Account, Password & Log Out',
      subtitle: 'Profile, changing password, and safe logout',
      icon: Icons.logout_rounded,
      requiredTabUid: 'overview',
      steps: _accountAndLogoutSteps(),
    ),
  ];

  return all.where((m) => tabUids.contains(m.requiredTabUid)).toList();
}

/// Builds the complete first-run walkthrough across every permitted tab and
/// core workflow. Every step points at a real control (by widget key) and
/// waits for the real interaction where supported.
List<TutorialStep> buildMainTutorialSteps({
  required Set<String> tabUids,
  required bool isDesktop,
}) {
  final steps = <TutorialStep>[
    const TutorialStep(
      id: 'welcome',
      title: 'Welcome to your shop',
      body:
          'This is an interactive guide: you will press the same buttons you use every day, and the tour moves on when you do it. '
          'You can go back, pause, skip a step, or open any individual topic later from the Help button.',
      hint: 'The whole tour lives on top of the real app.',
      advance: TutorialAdvance.onContinue,
      center: true,
    ),
  ];

  if (tabUids.contains('overview')) {
    steps.addAll(_dashboardSteps());
  }
  if (tabUids.contains('inventory')) {
    steps.addAll(_addProductSteps(tabUids, isDesktop));
    steps.addAll(_restockSteps(tabUids, isDesktop, includeNav: false));
    steps.addAll(_transferStockSteps(tabUids, isDesktop, includeNav: false));
  }
  if (tabUids.contains('sales')) {
    steps.addAll(_posSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('transactions')) {
    steps.addAll(_transactionsSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('purchases')) {
    steps.addAll(_purchasesSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('debt')) {
    steps.addAll(_debtsSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('reports')) {
    steps.addAll(_reportsSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('users')) {
    steps.addAll(_employeesSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('branches')) {
    steps.addAll(_branchesSteps(tabUids, isDesktop));
  }
  if (tabUids.contains('settings')) {
    steps.addAll(_settingsSteps(tabUids, isDesktop));
  }
  steps.addAll(_accountAndLogoutSteps());

  steps.add(const TutorialStep(
    id: 'finish',
    title: 'You are ready to run your shop',
    body:
        'You walked through the full app — from adding and restocking products to POS, purchases, transactions, reports, staff, branches, and settings. '
        'Open the Help button anytime to replay any individual guide.',
    hint: 'Everything works offline first and syncs automatically.',
    advance: TutorialAdvance.onContinue,
    center: true,
  ));

  return steps;
}
