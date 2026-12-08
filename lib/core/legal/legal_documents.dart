import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Structured legal content for GM Inventory Everywhere.
///
/// The text here is written to match what the shipped app and the sync API
/// actually do. Before adding a claim (encryption, anonymity, deletion
/// periods, certification) verify it in code first — an inaccurate privacy
/// statement is worse than a vague one.

class LegalSection {
  const LegalSection({
    required this.title,
    this.paragraphs = const [],
    this.points = const [],
  });

  final String title;
  final List<String> paragraphs;
  final List<String> points;

  String get plainText {
    final buffer = StringBuffer(title);
    for (final p in paragraphs) {
      buffer
        ..writeln()
        ..writeln()
        ..write(p);
    }
    for (final point in points) {
      buffer
        ..writeln()
        ..write('• $point');
    }
    return buffer.toString();
  }
}

class LegalDocument {
  const LegalDocument({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.version,
    required this.lastUpdated,
    required this.summary,
    required this.sections,
  });

  final String id;
  final String title;
  final String subtitle;
  final String version;
  final String lastUpdated;
  final String summary;
  final List<LegalSection> sections;

  String get plainText {
    final buffer = StringBuffer()
      ..writeln(title)
      ..writeln(subtitle)
      ..writeln('Version $version · Last updated $lastUpdated')
      ..writeln()
      ..writeln(summary);
    for (final section in sections) {
      buffer
        ..writeln()
        ..write(section.plainText);
    }
    return buffer.toString();
  }
}

/// Contact details shown on the legal pages.
///
/// These are read from the build's `.env` file so the operator can supply a
/// real, monitored mailbox without touching code. When the mailbox is not
/// configured the app says so instead of displaying an address that nobody
/// reads.
abstract final class SupportContacts {
  static String? _read(String key) {
    try {
      final value = dotenv.env[key];
      if (value == null) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// General product support and legal/privacy requests.
  static String? get email => _read('SUPPORT_EMAIL');

  /// Optional dedicated address for data-protection requests.
  static String? get privacyEmail => _read('PRIVACY_EMAIL') ?? email;

  /// Public web page for support, if the operator publishes one.
  static String? get supportUrl => _read('SUPPORT_URL');

  /// Optional phone number for support.
  static String? get phone => _read('SUPPORT_PHONE');

  static bool get isConfigured => email != null;
}

abstract final class LegalDocuments {
  static const String _lastUpdated = '21 November 2026';
  static const String _version = '1.1';

  // ── Privacy Policy ───────────────────────────────────────────────────────

  static const LegalDocument privacyPolicy = LegalDocument(
    id: 'privacy',
    title: 'Privacy Policy',
    subtitle: 'GM Inventory Everywhere',
    version: _version,
    lastUpdated: _lastUpdated,
    summary:
        'This policy explains what GM Inventory Everywhere stores, what it '
        'sends to the sync server, and what stays on your device. It describes '
        'the software as it actually behaves today.',
    sections: [
      LegalSection(
        title: '1. Who is responsible for your data',
        paragraphs: [
          'GM Inventory Everywhere is offline-first inventory, point-of-sale '
              'and business-management software for Windows and Android. It '
              'keeps a complete database on the device and, when a sync server '
              'is configured, exchanges records with that server.',
          'The organisation that operates the sync server you connect to is the '
              'data controller for the records held on that server. In most '
              'installations that is the business that supplied the app to you '
              '— usually your own shop or its IT provider. If you run the '
              'server yourself, you are the controller for that data.',
          'The app developer is not able to read your business records unless '
              'you send them, because they are not uploaded anywhere except '
              'the server address you configure.',
        ],
      ),
      LegalSection(
        title: '2. Information you provide',
        points: [
          'Account details: your name, email address, username, role, branch, '
              'and — only if you choose to add them — a recovery email address.',
          'Sign-in credentials: if you set a password, the server stores a '
              'bcrypt password hash, never the password itself. If you sign in '
              'with Google, the server stores the Google account identifier and '
              'the email address returned by Google.',
          'Business profile: business name, phone number, currency, business '
              'type and country, and a logo if you add one.',
          'Business records: products, batches and expiry dates, stock '
              'movements, sales, purchases, suppliers, customer details you '
              'enter, debts, staff accounts and permissions, and audit-log '
              'entries describing who changed what.',
        ],
      ),
      LegalSection(
        title: '3. Information created as you use the app',
        points: [
          'A randomly generated device identifier, a device name and the '
              'platform (Windows or Android).',
          'Sign-in session records: when a device signed in, when it was last '
              'seen, and whether its session was revoked.',
          'Synchronisation metadata: event identifiers, timestamps, and '
              'conflict records used to reconcile edits made on several '
              'devices.',
        ],
      ),
      LegalSection(
        title: '4. What stays only on your device',
        points: [
          'The full business database (inventory, sales, purchases, suppliers, '
              'customers, debts, staff, audit log) in the app\'s private '
              'storage folder.',
          'Automatic database snapshots taken before a schema upgrade, kept in '
              'the app\'s private storage (the five most recent are retained).',
          'App preferences: language, currency, theme, and the update check '
              'timestamp.',
          'Session tokens, described in section 6.',
        ],
        paragraphs: [
          'This local data is only sent to the server when you are signed in '
              'and a sync connection is available.',
        ],
      ),
      LegalSection(
        title: '5. What is synchronised with the server',
        paragraphs: [
          'When a sync server is reachable, the app uploads the business '
              'records you create or change, together with the identity '
              'information that ties each change to your business, user, branch '
              'and device. It also downloads changes made by other devices in '
              'the same business.',
          'Changes are queued in a local outbox first, so the app is fully '
              'usable with no connection and unsynchronised changes wait on '
              'your device until a connection returns.',
          'Plan information (plan name, activation and expiry dates, seat and '
              'branch limits) is also stored on the server so every device in '
              'the business sees the same plan.',
        ],
      ),
      LegalSection(
        title: '6. Sign-in and session security',
        points: [
          'The server issues a short-lived access token (about 30 minutes) and '
              'a longer-lived refresh token (about 30 days).',
          'On the device, tokens are kept in the app\'s own private storage, '
              'inside the app database. The app does not add a separate layer '
              'of token encryption; the tokens are protected by the operating '
              'system user account and app sandbox.',
          'The server keeps records of issued refresh tokens so they can be '
              'revoked when you sign out, change your password, or delete your '
              'account.',
          'Passwords are never stored in plaintext. New and changed passwords '
              'use bcrypt hashes. Accounts created by early builds may still '
              'carry a legacy SHA-256 hash until the password is next changed.',
        ],
      ),
      LegalSection(
        title: '7. How information is used',
        points: [
          'To run the app: showing stock, sales, reports and dashboards.',
          'To authenticate you and keep your devices signed in securely.',
          'To synchronise records between the devices of your business.',
          'To apply the seat and branch limits of your plan.',
          'To produce the exports and reports you ask for.',
          'To protect accounts: rate limiting, revoking sessions, and detecting '
              'reuse of stale credentials.',
          'To answer your support requests when you contact us.',
        ],
        paragraphs: [
          'Business records are not used for advertising, profiling, or '
              'resale, and are not used to train third-party models.',
        ],
      ),
      LegalSection(
        title: '8. Third-party services',
        paragraphs: [
          'There is no advertising SDK in this build, and business records are '
              'never sent to an analytics service. The following external '
              'services are contacted, and only for the purposes listed.',
        ],
        points: [
          'Google Sign-In (Google LLC): used only if you choose to sign in with '
              'Google. Google receives the sign-in request and applies its own '
              'privacy policy.',
          'Email delivery (Resend): if the server operator has configured it, '
              'verification and password-reset messages are sent through Resend, '
              'which receives the recipient address and the message.',
          'GitHub Releases (GitHub, Inc.): on launch the app asks GitHub\'s '
              'public API whether a newer version exists. GitHub receives your '
              'IP address and the app version in that request. No business data '
              'is sent.',
          'Google Fonts: the app\'s typeface is downloaded from Google\'s font '
              'servers the first time it is needed; that request discloses your '
              'IP address. Once cached, the app renders correctly offline.',
          'PostHog (PostHog, Inc.): optional product analytics and crash '
              'reporting. When enabled it receives app events (such as launches '
              'and theme changes), your account identifier, shop identifier and '
              'role, the platform you are running on (Windows or Android), and '
              'crash stack traces. Stock levels, sales, customer records and '
              'report contents are never attached. Both reporting types can be '
              'switched off at any time in Settings -> Crash reports & usage '
              'analytics; with no PostHog project token configured, nothing is '
              'sent at all.',
          'Sync server hosting: operated by the business that supplied the app '
              '(or by you). Its provider and country determine where server '
              'records are stored.',
        ],
      ),
      LegalSection(
        title: '9. Where data is stored and international transfers',
        paragraphs: [
          'Local data stays on your device. Server data stays wherever the '
              'sync server is hosted, which is chosen by whoever operates that '
              'server, not by the app.',
          'If your server is hosted outside your country, records you sync may '
              'be transferred to and stored in that other country. The server '
              'operator is responsible for having a lawful basis for that '
              'transfer.',
        ],
      ),
      LegalSection(
        title: '10. How long information is kept',
        points: [
          'Local records stay on your device until you delete them, delete the '
              'shop, reset the app, or uninstall it.',
          'Server records stay while the business account exists.',
          'When a member deletes their account, the account is deactivated, its '
              'email address, username and Google link are replaced with '
              'non-identifying placeholders, and all of its sessions are '
              'revoked. Business records it created remain with the business.',
          'When a shop is deleted, every member account of that shop is '
              'deactivated and the business is marked inactive. Financial and '
              'audit records may be retained where tax, accounting or '
              'anti-fraud law requires it.',
          'Backup snapshots on the device are rotated: only the five newest are '
              'kept.',
        ],
      ),
      LegalSection(
        title: '11. Backups',
        paragraphs: [
          'Before upgrading the local database schema, the app writes a '
              'consistent snapshot of the database into its private backup '
              'folder on the same device. These snapshots are not uploaded '
              'anywhere by the app, and they are removed when the app is '
              'uninstalled.',
          'Server backups, if any, are the responsibility of the server '
              'operator. The app does not create them.',
        ],
      ),
      LegalSection(
        title: '12. Security practices and limits',
        points: [
          'Server passwords are hashed with bcrypt; the plaintext is never '
              'stored.',
          'Access to server endpoints requires a valid signed token, and every '
              'business-scoped request is limited to the business in that '
              'token.',
          'Sessions can be revoked remotely, and a password change revokes '
              'existing sessions.',
          'Sensitive actions — deleting an account or a shop — require '
              're-authentication and a short-lived confirmation token.',
        ],
        paragraphs: [
          'Limits you should know about: the app allows plain HTTP connections '
              'so it can work on a local network or with a development server. '
              'Plain HTTP is not encrypted in transit; use an HTTPS server '
              'address for any real deployment. The local database is protected '
              'by the operating system account and app sandbox, not by an '
              'app-level database password. No system is perfectly secure.',
        ],
      ),
      LegalSection(
        title: '13. Your rights',
        paragraphs: [
          'Depending on where you live, you may have the right to know what '
              'personal data is held about you, to receive a copy, to correct '
              'it, to ask for it to be deleted, to restrict or object to some '
              'processing, and to complain to a data-protection authority.',
          'Inside the app you can already export your business data, correct '
              'records, change your password or username, sign out all devices '
              'by changing your password, and delete your account in Settings.',
          'Requests about data held on a sync server go to the operator of that '
              'server. Requests about the app itself go to the contact address '
              'below.',
        ],
      ),
      LegalSection(
        title: '14. Deleting your account',
        paragraphs: [
          'Settings → Delete Account starts the process. You first prove it is '
              'you with your password or by signing in with Google again. You '
              'then see exactly what will happen and must type a confirmation '
              'before anything is deleted.',
          'If you own a shop that still has other members, you must hand the '
              'shop over to another member, add a new admin, or delete the shop '
              'first. Deleting a shop removes it for everyone in it.',
          'After deletion your sessions are revoked immediately, you cannot sign '
              'in again with the old account, and your email, username and '
              'Google link are freed so you could register a new account later.',
        ],
      ),
      LegalSection(
        title: '15. Children',
        paragraphs: [
          'This is business software and is not intended for children. It is '
              'not offered to anyone under 16, and we do not knowingly collect '
              'their personal data.',
        ],
      ),
      LegalSection(
        title: '16. Permissions the app asks for',
        points: [
          'Network access: to reach the sync server and check for updates.',
          'Camera: only when you open the barcode scanner, to read a barcode.',
          'Notifications: only if you enable stock and expiry alerts.',
          'Storage / file access: only when you import a spreadsheet or choose '
              'where to save an export or report.',
        ],
        paragraphs: [
          'The app does not read your contacts, messages, call history or '
              'precise location.',
        ],
      ),
      LegalSection(
        title: '17. Changes to this policy',
        paragraphs: [
          'When the app\'s behaviour changes, this policy is updated and the '
              'version and date at the top change with it. Material changes are '
              'announced in the app\'s release notes.',
        ],
      ),
      LegalSection(
        title: '18. Contact',
        paragraphs: [
          'For privacy questions or requests, use the contact shown on the '
              'Support & Contact screen in Settings. If no address is '
              'configured in this build, contact the organisation that supplied '
              'the app to you.',
        ],
      ),
    ],
  );

  // ── Terms of Service ─────────────────────────────────────────────────────

  static const LegalDocument termsOfService = LegalDocument(
    id: 'terms',
    title: 'Terms of Service',
    subtitle: 'GM Inventory Everywhere',
    version: _version,
    lastUpdated: _lastUpdated,
    summary: 'These terms cover your use of GM Inventory Everywhere, your '
        'responsibilities for your business account, and how subscriptions and '
        'cancellations work.',
    sections: [
      LegalSection(
        title: '1. Agreement',
        paragraphs: [
          'By installing or using GM Inventory Everywhere ("the app") you agree '
              'to these terms. If you use the app for a business, you confirm '
              'you are authorised to accept them for that business.',
          'If you do not agree, do not use the app.',
        ],
      ),
      LegalSection(
        title: '2. What the app is',
        paragraphs: [
          'The app is offline-first inventory, sales and business-management '
              'software. It stores its records on your device and, when a sync '
              'server is configured, exchanges them with that server.',
          'The app is a record-keeping tool. It does not verify the accuracy of '
              'what you enter, does not file tax returns, and does not replace '
              'your accountant, your pharmacist\'s professional judgement, or '
              'any record you are legally required to keep.',
        ],
      ),
      LegalSection(
        title: '3. Working offline and sync limitations',
        points: [
          'Every core feature works without a connection.',
          'Changes sync when a connection to your server is available.',
          'Until a change has synced it exists only on that device; if the '
              'device is lost or reset before syncing, that change is lost.',
          'When two devices edit the same record at the same time, the app '
              'records a conflict and asks a user to resolve it; the server '
              'does not invent a merged value.',
          'Uninstalling the app deletes its local database. Export your data '
              'before uninstalling.',
        ],
      ),
      LegalSection(
        title: '4. Your account',
        points: [
          'Give accurate account details and keep your password private.',
          'You are responsible for activity performed with your credentials.',
          'Tell the shop owner or administrator immediately if you believe your '
              'account has been used by someone else.',
          'Do not share one login between several people; create a user for '
              'each person so the audit log is meaningful.',
        ],
      ),
      LegalSection(
        title: '5. Business account responsibilities',
        points: [
          'The shop owner controls the business account, its members and their '
              'permissions, and is responsible for who is given access.',
          'The owner must hold the legal right to the business data entered.',
          'Deleting a shop removes access for every member of that shop.',
          'Each business is responsible for its own record-keeping, tax and '
              'regulatory obligations.',
        ],
      ),
      LegalSection(
        title: '6. Plans, trials and prices',
        paragraphs: [
          'The app offers a free trial and paid plans with seat and branch '
              'limits. The current plan, its price, its billing period, its '
              'limits, and the date it renews are shown on the Plans screen '
              'inside the app.',
          'A trial converts to the plan you choose; it does not convert to a '
              'paid plan silently.',
          'Prices shown in the app are the prices for the currency selected in '
              'Settings. Taxes are not included unless stated.',
        ],
      ),
      LegalSection(
        title: '7. Payment and billing in this version',
        paragraphs: [
          'This version of the app does not process card payments inside the '
              'app. Choosing a plan records that plan against your account and '
              'shares it with your business\'s sync server so your other devices '
              'see it.',
          'Where a fee applies, it is arranged directly with the organisation '
              'that supplied the app to you, under their invoicing terms. Ask '
              'them for written confirmation of the amount, the billing period '
              'and the renewal date before you rely on a paid plan.',
        ],
      ),
      LegalSection(
        title: '8. Upgrades, downgrades and renewal',
        points: [
          'An upgrade takes effect immediately and gives you the higher plan\'s '
              'limits from that moment.',
          'A downgrade also takes effect immediately, but is refused while your '
              'shop still has more users or branches than the lower plan allows.',
          'Changing plan does not move your renewal date.',
          'A plan stops applying when its expiry date passes; the app then falls '
              'back to the trial or free limits.',
        ],
      ),
      LegalSection(
        title: '9. Cancellation and refunds',
        paragraphs: [
          'You can cancel from the Plans screen. Cancelling stops the plan from '
              'renewing and returns the account to trial or free limits; it does '
              'not delete your data.',
          'Refunds are handled by the organisation that invoiced you, under '
              'their refund policy and any consumer law that applies to you. '
              'Nothing in these terms removes a refund right you have by law.',
          'Export your data before cancelling if you need a copy of it.',
        ],
      ),
      LegalSection(
        title: '10. Acceptable use',
        points: [
          'Do not use the app to break the law, including laws on medicines, '
              'taxes and record-keeping.',
          'Do not attempt to bypass plan limits, licence checks or '
              'authentication.',
          'Do not upload malware, or content you have no right to store.',
          'Do not probe, overload or attack the sync server.',
          'Do not resell or redistribute the app except as your agreement with '
              'the supplier allows.',
        ],
      ),
      LegalSection(
        title: '11. Suspension and termination',
        paragraphs: [
          'Access may be suspended if these terms are broken, if a plan expires '
              'and limits are exceeded, or if continuing would expose other '
              'users or the service to harm.',
          'You may stop using the app at any time and delete your account from '
              'Settings.',
          'On termination, local data remains on your device until you delete '
              'it; server data is handled as described in the Privacy Policy.',
        ],
      ),
      LegalSection(
        title: '12. Data ownership',
        paragraphs: [
          'You own the business records you enter. Nothing in these terms '
              'transfers ownership of them to the app developer or to the server '
              'operator.',
          'You grant the operator of your sync server permission to store and '
              'transmit those records only as needed to provide the service.',
          'The app itself, its name, logo and source code remain the property '
              'of their respective owners. Open-source components remain under '
              'their own licences, listed in Open-source licences in Settings.',
        ],
      ),
      LegalSection(
        title: '13. Availability and warranty',
        paragraphs: [
          'The app is provided "as is". It is not warranted to be '
              'uninterrupted, error-free, or fit for a particular purpose beyond '
              'what the law requires.',
          'No warranty is given that the app meets the specific regulatory '
              'requirements of your country or trade. Verify that it does before '
              'relying on it for statutory records.',
        ],
      ),
      LegalSection(
        title: '14. Limitation of liability',
        paragraphs: [
          'To the extent the law allows, the developer and the server operator '
              'are not liable for indirect or consequential loss, loss of '
              'profit, or loss of data caused by device failure, uninstall, '
              'failure to sync, or failure to keep your own exports.',
          'Nothing in these terms limits liability for fraud, death or personal '
              'injury caused by negligence, or any liability that cannot be '
              'limited by law.',
          'Keep your own exports of records you are legally required to keep.',
        ],
      ),
      LegalSection(
        title: '15. Dispute resolution and governing law',
        paragraphs: [
          'Raise a dispute with the organisation that supplied the app first, '
              'in writing, and allow a reasonable period to resolve it.',
          'These terms are governed by the laws of the Federal Democratic '
              'Republic of Ethiopia, and the courts of that country have '
              'jurisdiction, unless a mandatory consumer-protection law in your '
              'country of residence gives you stronger rights or a different '
              'forum. In that case, that law applies.',
        ],
      ),
      LegalSection(
        title: '16. Changes to these terms',
        paragraphs: [
          'These terms may be updated as the app changes. The version and date '
              'at the top of this page show the current edition. Continuing to '
              'use the app after an update means you accept the updated terms.',
        ],
      ),
      LegalSection(
        title: '17. Contact',
        paragraphs: [
          'Questions about these terms go to the contact shown on the Support & '
              'Contact screen in Settings. If no address is configured in this '
              'build, contact the organisation that supplied the app to you.',
        ],
      ),
    ],
  );

  static const List<LegalDocument> all = [privacyPolicy, termsOfService];
}
