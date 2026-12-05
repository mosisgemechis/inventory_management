import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';

/// Accurate, implementation-grounded explanation for an interactive control.
class ControlExplanation {
  const ControlExplanation({
    required this.id,
    required this.title,
    required this.section,
    required this.whatItDoes,
    required this.whenToUse,
    required this.dataImpact,
    this.isDestructive = false,
  });

  final String id;
  final String title;
  final String section;
  final String whatItDoes;
  final String whenToUse;
  final String dataImpact;
  final bool isDestructive;
}

/// Central registry of contextual explanations for controls across GM Inventory.
class TutorialExplainRegistry {
  TutorialExplainRegistry._();

  static const Map<String, ControlExplanation> all = {
    'tour.home.kpis': ControlExplanation(
      id: 'tour.home.kpis',
      title: 'Dashboard Overview Cards',
      section: 'Dashboard',
      whatItDoes:
          'Displays live Revenue, Net Profit, Transactions count, Low Stock count, and Expiry Alerts for the selected branch and date range. Tapping a card navigates directly to that section.',
      whenToUse: 'Use at the start or end of the day to check shop health.',
      dataImpact: 'Read-only. Does not modify any shop data.',
    ),
    'tour.bell': ControlExplanation(
      id: 'tour.bell',
      title: 'Notifications Bell',
      section: 'Dashboard',
      whatItDoes:
          'Opens your alert feed for low stock, expiring batches, and stock transfers. Swiping an item marks it as read.',
      whenToUse: 'Check whenever the unread badge shows new alerts.',
      dataImpact: 'Marking notifications read updates notification state only.',
    ),
    'tour.blinker': ControlExplanation(
      id: 'tour.blinker',
      title: 'Sync Status Blinker',
      section: 'Header',
      whatItDoes:
          'Shows whether the app is online & synced (green), actively syncing pending local changes (pulsing amber), or offline. Tapping opens sync diagnostics and retry.',
      whenToUse: 'Check before switching devices or closing after offline work.',
      dataImpact: 'Read-only status; tapping can trigger a manual sync retry.',
    ),
    'tour.help': ControlExplanation(
      id: 'tour.help',
      title: 'Interactive Tutorials Hub',
      section: 'Header',
      whatItDoes:
          'Opens the Tutorials Hub where you can resume, replay, or launch step-by-step guides for any section, or toggle Explore & Explain Learning Mode.',
      whenToUse: 'Anytime you want guidance on a workflow.',
      dataImpact: 'Saves tutorial progress locally on this device only.',
    ),
    'tour.inventory.search': ControlExplanation(
      id: 'tour.inventory.search',
      title: 'Search & Filter Inventory',
      section: 'Inventory',
      whatItDoes:
          'Filters products in real time by name or barcode, with a camera barcode scanner button and a stock-health dropdown (All, Healthy, Low Stock, Out of Stock, Expiring Soon, Expired).',
      whenToUse: 'When locating a specific item or checking items needing reorder.',
      dataImpact: 'Read-only filter; does not alter stock.',
    ),
    'tour.inventory.newProduct': ControlExplanation(
      id: 'tour.inventory.newProduct',
      title: 'New Product Wizard',
      section: 'Inventory',
      whatItDoes:
          'Opens the 3-step product creation wizard (Basic Details, Pricing & Stock, Review) and automatically creates the opening batch.',
      whenToUse: 'When registering a brand-new product your shop has never stocked.',
      dataImpact:
          'Creates a new product and opening stock batch when you press Add Product.',
    ),
    'tour.inventory.restock': ControlExplanation(
      id: 'tour.inventory.restock',
      title: 'Quick Restock',
      section: 'Inventory',
      whatItDoes:
          'Lets you pick an existing product and add incoming units, unit cost, and optional expiry date. A new tracked batch is created automatically.',
      whenToUse: 'When new stock arrives for a product already in Inventory.',
      dataImpact: 'Increases product quantity and records a new batch.',
    ),
    'tour.inventory.transfer': ControlExplanation(
      id: 'tour.inventory.transfer',
      title: 'Transfer Stock',
      section: 'Inventory',
      whatItDoes:
          'Moves stock quantities from one branch to another while keeping batch tracking and branch totals accurate.',
      whenToUse: 'When moving goods between two store or warehouse branches.',
      dataImpact: 'Deducts stock from source branch and adds it to destination.',
    ),
    'tour.inventory.list': ControlExplanation(
      id: 'tour.inventory.list',
      title: 'Product List & Edit',
      section: 'Inventory',
      whatItDoes:
          'Displays each product with current stock, prices, and expiry badges. Tapping an item opens its details and edit form.',
      whenToUse: 'To inspect batches or update name, barcode, prices, or alert threshold.',
      dataImpact: 'Saving edits updates product metadata and prices.',
    ),
    'tour.pos.search': ControlExplanation(
      id: 'tour.pos.search',
      title: 'POS Search & Barcode Scanner',
      section: 'Point of Sale',
      whatItDoes:
          'Filters sellable (in-stock, non-expired) products by name or barcode, or launches the camera scanner.',
      whenToUse: 'At the counter to find items quickly during a sale.',
      dataImpact: 'Read-only search.',
    ),
    'tour.pos.addCart': ControlExplanation(
      id: 'tour.pos.addCart',
      title: 'Add to Cart',
      section: 'Point of Sale',
      whatItDoes:
          'Adds 1 unit of the product to the active POS cart so you can ring up multiple different items in one customer order.',
      whenToUse: 'When a customer is buying more than one item.',
      dataImpact: 'Holds items in the temporary cart; stock drops only at checkout.',
    ),
    'tour.pos.quickSell': ControlExplanation(
      id: 'tour.pos.quickSell',
      title: 'Quick Sell',
      section: 'Point of Sale',
      whatItDoes:
          'Adds the product and opens checkout immediately for a fast single-item sale.',
      whenToUse: 'When a customer is buying just that one item.',
      dataImpact: 'Deducts stock and records a sale once you confirm checkout.',
    ),
    'tour.pos.checkout': ControlExplanation(
      id: 'tour.pos.checkout',
      title: 'View Cart & Checkout',
      section: 'Point of Sale',
      whatItDoes:
          'Opens the cart summary where you adjust quantities, choose Cash or Credit (Debt), enter optional customer details, and complete the sale.',
      whenToUse: 'After adding all customer items to the cart.',
      dataImpact:
          'Records the sale offline-first, deducts batch stock (FIFO/FEFO), and queues sync.',
    ),
    'tour.transactions.list': ControlExplanation(
      id: 'tour.transactions.list',
      title: 'Sales History & Refunds',
      section: 'Transactions',
      whatItDoes:
          'Lists completed sales. Tapping a sale opens its receipt details and the Refund button, which returns chosen quantities back to their original batch.',
      whenToUse: 'To verify receipts, check profit per sale, or process a customer refund.',
      dataImpact:
          'Viewing is read-only; confirming a Refund restores stock and adjusts revenue/profit.',
    ),
    'tour.transactions.export': ControlExplanation(
      id: 'tour.transactions.export',
      title: 'Export Transaction History',
      section: 'Transactions',
      whatItDoes:
          'Exports your filtered sales history (item, quantity, total price, profit, payment status, timestamp) into PDF or Excel (.xlsx) and saves it to device storage.',
      whenToUse: 'When you need an offline spreadsheet or PDF copy of sales.',
      dataImpact: 'Read-only export; creates a local file and shows its path.',
    ),
    'tour.purchases.search': ControlExplanation(
      id: 'tour.purchases.search',
      title: 'Search Purchases',
      section: 'Purchases',
      whatItDoes:
          'Filters recorded supplier purchases by product name or barcode.',
      whenToUse: 'To check past supplier deliveries and unit costs.',
      dataImpact: 'Read-only filter.',
    ),
    'tour.purchases.add': ControlExplanation(
      id: 'tour.purchases.add',
      title: 'Restock from Purchases',
      section: 'Purchases',
      whatItDoes:
          'Opens product search to restock an existing item and log it as a supplier purchase.',
      whenToUse: 'When restocking an existing SKU from a supplier delivery.',
      dataImpact: 'Increases stock, creates a batch, and records a purchase.',
    ),
    'tour.purchases.newPurchase': ControlExplanation(
      id: 'tour.purchases.newPurchase',
      title: 'Add Purchase',
      section: 'Purchases',
      whatItDoes:
          'Opens the full Purchase form to record supplier name, item, quantity, unit cost, and paid or credit status.',
      whenToUse: 'When logging a full supplier invoice.',
      dataImpact: 'Increases inventory stock and records supplier payable if unpaid.',
    ),
    'tour.debt.list': ControlExplanation(
      id: 'tour.debt.list',
      title: 'Customer Debts',
      section: 'Debts',
      whatItDoes:
          'Groups unpaid Credit (Debt) sales by customer/order and lets you record partial or full repayments.',
      whenToUse: 'When a customer returns to pay down their credit balance.',
      dataImpact: 'Recording a payment reduces debtRemaining on the sale.',
    ),
    'tour.reports.filters': ControlExplanation(
      id: 'tour.reports.filters',
      title: 'Report Period Filters',
      section: 'Reports',
      whatItDoes:
          'Switches analytics between Daily, Weekly, Monthly, or Custom date ranges.',
      whenToUse: 'To compare performance across different time windows.',
      dataImpact: 'Read-only view filter.',
    ),
    'tour.reports.export': ControlExplanation(
      id: 'tour.reports.export',
      title: 'Export Report',
      section: 'Reports',
      whatItDoes:
          'Exports Revenue, Net Profit, Order counts, Top-selling products, and Debt totals for the selected period to PDF or Excel (.xlsx) on your device (requires Advanced Reports).',
      whenToUse: 'For accounting, tax filing, or sharing business summaries.',
      dataImpact: 'Read-only export; saves a file to device storage and shows its path.',
    ),
    'tour.users.add': ControlExplanation(
      id: 'tour.users.add',
      title: 'Add Employee Account',
      section: 'Manage Users',
      whatItDoes:
          'Creates a staff login (Cashier, Staff, Manager, or Admin) with branch assignment and granular permissions.',
      whenToUse: 'When onboarding a new employee to use GM Inventory.',
      dataImpact: 'Creates a new user account in this business.',
    ),
    'tour.branches.add': ControlExplanation(
      id: 'tour.branches.add',
      title: 'New Branch',
      section: 'Manage Branches',
      whatItDoes:
          'Creates another store or warehouse location with independent stock and sales tracking.',
      whenToUse: 'When expanding to another physical shop or storage site.',
      dataImpact: 'Adds a new branch to your business.',
    ),
    'tour.settings.profile': ControlExplanation(
      id: 'tour.settings.profile',
      title: 'Shop Profile',
      section: 'Settings',
      whatItDoes:
          'Updates your business name, contact details, and shop logo printed on receipts and reports.',
      whenToUse: 'During initial setup or when rebranding your shop.',
      dataImpact: 'Updates business profile details and syncs across devices.',
    ),
    'tour.settings.language': ControlExplanation(
      id: 'tour.settings.language',
      title: 'Language Selection',
      section: 'Settings',
      whatItDoes:
          'Changes the interface language (English, Amharic, Arabic, French, Spanish, Hindi, etc.).',
      whenToUse: 'To match the preferred language of the person using this device.',
      dataImpact: 'Updates UI language preference.',
    ),
    'tour.settings.currency': ControlExplanation(
      id: 'tour.settings.currency',
      title: 'Currency Selection',
      section: 'Settings',
      whatItDoes:
          'Updates the currency symbol formatted across prices and reports for this account.',
      whenToUse: 'When setting your shop’s local currency.',
      dataImpact: 'Changes formatting only; stored numeric amounts are not converted.',
    ),
    'tour.settings.theme': ControlExplanation(
      id: 'tour.settings.theme',
      title: 'Theme Mode',
      section: 'Settings',
      whatItDoes: 'Switches between Light Mode and Dark Mode.',
      whenToUse: 'For comfort in bright shops or low-light counters.',
      dataImpact: 'Local display preference only.',
    ),
    'tour.settings.deleteShop': ControlExplanation(
      id: 'tour.settings.deleteShop',
      title: 'Delete Shop (Destructive)',
      section: 'Settings',
      whatItDoes:
          'Permanently deletes the entire business, deactivates all member accounts, and clears local unsynced records after password or Google verification and explicit confirmation.',
      whenToUse: 'Only when permanently closing and removing the business.',
      dataImpact:
          'DESTRUCTIVE: Permanent data loss and member deactivation. Cannot be undone.',
      isDestructive: true,
    ),
    'tour.settings.deleteAccount': ControlExplanation(
      id: 'tour.settings.deleteAccount',
      title: 'Delete Account (Destructive)',
      section: 'Settings',
      whatItDoes:
          'Permanently deactivates your personal sign-in account after verification and typing DELETE.',
      whenToUse: 'Only if you want to permanently close your personal login.',
      dataImpact:
          'DESTRUCTIVE: Deactivates your user login; owners with active staff must transfer ownership first.',
      isDestructive: true,
    ),
    'tour.account.dropdown': ControlExplanation(
      id: 'tour.account.dropdown',
      title: 'Account Menu',
      section: 'Header',
      whatItDoes:
          'Opens My Profile, Notifications, Legal & Support, Billing & Subscription, Appearance, Language, and Log Out.',
      whenToUse: 'To manage your personal login, subscription, or sign out.',
      dataImpact: 'Read-only menu.',
    ),
    'tour.account.profile': ControlExplanation(
      id: 'tour.account.profile',
      title: 'My Profile & Change Password',
      section: 'Account Menu',
      whatItDoes:
          'Opens your profile dialog where you can update your name or Change Password (requires current password and new password).',
      whenToUse: 'When updating your personal details or rotating your password.',
      dataImpact:
          'Updates your login credential and revokes older sessions; shop inventory & sales are untouched.',
    ),
    'tour.account.subscription': ControlExplanation(
      id: 'tour.account.subscription',
      title: 'Billing & Subscription',
      section: 'Account Menu',
      whatItDoes:
          'Opens the Subscription screen showing your active plan, feature limits, and upgrade options.',
      whenToUse: 'To check plan limits or upgrade to unlock Pro features.',
      dataImpact: 'Read-only until you confirm a plan change.',
    ),
    'tour.account.logout': ControlExplanation(
      id: 'tour.account.logout',
      title: 'Log Out',
      section: 'Account Menu',
      whatItDoes:
          'Ends your authenticated session on this device and returns to the Sign In screen.',
      whenToUse: 'When ending your shift or switching to another user account.',
      dataImpact:
          'Does NOT delete your account or shop data. Any pending offline sales or stock changes stay safely queued locally.',
      isDestructive: true,
    ),
  };

  /// One-line purpose of each sidebar section. Pressing any navigation item
  /// explains where it takes the user, on every tab.
  static const Map<String, String> tabPurpose = {
    'overview': 'the dashboard: revenue, net profit, transaction count, low stock and expiry alerts for the period you pick',
    'inventory': 'every product you stock, with its quantity, cost, price and batches, plus Add Product, Restock and Transfer',
    'sales': 'the till (Point of Sale): search or scan a product, build a cart and take payment',
    'transactions': 'every completed sale, its receipt, profit and refunds, and the export of your filtered history',
    'purchases': 'supplier deliveries: what arrived, the unit cost, and whether it was paid or is still owed',
    'debt': 'sales paid on credit, grouped by customer, where you record repayments',
    'reports': 'daily, weekly or monthly business performance with PDF/Excel export',
    'users': 'staff accounts and exactly what each employee may see and do',
    'branches': 'your shop locations, each with its own stock and sales',
    'audit': 'a log of who changed what, so you can trace stock and price edits',
    'settings': 'shop profile, language, currency, theme and destructive account actions',
  };

  static ControlExplanation? lookup(String? key) {
    if (key == null) return null;
    return all[key];
  }
}

/// Manages application-wide Learning Mode ("Explore & Explain") so users can
/// inspect any control and see event-aware explanations outside the tour.
class LearningModeService extends ChangeNotifier {
  LearningModeService._();

  static final LearningModeService instance = LearningModeService._();

  bool _active = false;
  bool get isActive => _active;

  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    notifyListeners();
  }

  void toggle() => setActive(!_active);

  /// Shows a compact, non-blocking contextual explanation card for [key]
  /// (and optional [outcome] after an async action completes).
  Future<void> explain(
    BuildContext context,
    String key, {
    String? outcome,
    bool outcomeIsError = false,
  }) async {
    final info = TutorialExplainRegistry.lookup(key);
    if (info == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          title: Row(
            children: [
              Icon(
                info.isDestructive
                    ? Icons.warning_amber_rounded
                    : Icons.lightbulb_outline_rounded,
                color:
                    info.isDestructive ? AppColors.danger : AppColors.secondary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.section.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                        letterSpacing: 0.6,
                      ),
                    ),
                    Text(
                      info.title,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(info.whatItDoes, style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 10),
              Text(
                'When to use: ${info.whenToUse}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark
                      ? const Color(0xFFB6C2D2)
                      : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Data impact: ${info.dataImpact}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: info.isDestructive
                      ? AppColors.danger
                      : AppColors.secondary,
                ),
              ),
              if (outcome != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (outcomeIsError
                            ? AppColors.danger
                            : AppColors.success)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    outcome,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: outcomeIsError
                          ? AppColors.danger
                          : AppColors.success,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }
}

