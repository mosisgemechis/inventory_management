import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../legal/legal_documents.dart';
import '../services/app_update_service.dart';

/// Full-screen, readable view of a legal document.
///
/// Chosen over a cramped dialog so long text stays legible at large system
/// text sizes; the whole page is selectable and every heading is exposed to
/// screen readers as a header.
class LegalDocumentPage extends StatelessWidget {
  const LegalDocumentPage({super.key, required this.document});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(document.title),
        actions: [
          IconButton(
            tooltip: 'Copy the full text of this document',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: document.plainText),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Document copied to clipboard')),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      document.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    document.subtitle,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Version ${document.version} · Last updated '
                    '${document.lastUpdated}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  LegalDocumentContent(document: document),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The document body: review notice, summary and every section.
///
/// Shared by the full page and the consent dialog so the two can never drift
/// apart and show different text.
class LegalDocumentContent extends StatelessWidget {
  const LegalDocumentContent({super.key, required this.document});

  final LegalDocument document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _ReviewNotice(),
        const SizedBox(height: 16),
        Text(
          document.summary,
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
        ),
        const SizedBox(height: 8),
        for (final section in document.sections)
          LegalSectionBlock(section: section),
      ],
    );
  }
}

/// States plainly that the text has not been legally reviewed, so nothing in
/// the app implies a certification that does not exist.
class _ReviewNotice extends StatelessWidget {
  const _ReviewNotice();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.gavel_rounded,
              size: 18, color: scheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This document describes how the app behaves today. It has not '
              'yet been reviewed by a qualified lawyer in every country where '
              'the app is sold.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    height: 1.45,
                    color: scheme.onSecondaryContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class LegalSectionBlock extends StatelessWidget {
  const LegalSectionBlock({super.key, required this.section});

  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.6);
    final bulletStyle = theme.textTheme.bodyMedium?.copyWith(height: 1.55);

    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              section.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final paragraph in section.paragraphs) ...[
            Text(paragraph, style: bodyStyle),
            const SizedBox(height: 10),
          ],
          for (final point in section.points)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 8),
                    child: Icon(
                      Icons.circle,
                      size: 5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Expanded(child: Text(point, style: bulletStyle)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens a legal document as a full page.
Future<void> showLegalDocument(
  BuildContext context,
  LegalDocument document,
) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => LegalDocumentPage(document: document),
    ),
  );
}

/// Shows the open-source licence notices that ship with the app's packages.
Future<void> showOpenSourceLicences(BuildContext context) async {
  String version = '';
  try {
    version = await AppUpdateService.instance.currentVersion();
  } catch (_) {
    version = '';
  }
  if (!context.mounted) return;
  // showLicensePage is synchronous (it pushes a route); it must not be awaited.
  showLicensePage(
    context: context,
    applicationName: 'GM Inventory Everywhere',
    applicationVersion: version.isEmpty ? null : version,
    applicationLegalese:
        'GM Inventory Everywhere includes third-party open-source software. '
        'Each component remains under its own licence, reproduced here.',
  );
}

/// Support and contact details, including where to send privacy requests.
Future<void> showSupportDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final scheme = theme.colorScheme;
      final email = SupportContacts.email;
      final privacy = SupportContacts.privacyEmail;
      final url = SupportContacts.supportUrl;
      final phone = SupportContacts.phone;

      return AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent_rounded, size: 22),
            SizedBox(width: 10),
            Expanded(child: Text('Support & contact')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Include your shop name, the device you are using and what you '
                'expected to happen when you write to us. Never send your '
                'password.',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 16),
              if (email != null)
                _ContactRow(
                  icon: Icons.mail_outline_rounded,
                  label: 'Product support',
                  value: email,
                  onCopy: () => _copy(ctx, email),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'No support address is configured in this build. Contact the '
                    'organisation that supplied the app to you.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                      height: 1.45,
                    ),
                  ),
                ),
              if (phone != null) ...[
                const SizedBox(height: 8),
                _ContactRow(
                  icon: Icons.phone_outlined,
                  label: 'Phone support',
                  value: phone,
                  onCopy: () => _copy(ctx, phone),
                ),
              ],
              if (privacy != null && privacy != email) ...[
                const SizedBox(height: 8),
                _ContactRow(
                  icon: Icons.privacy_tip_outlined,
                  label: 'Privacy requests',
                  value: privacy,
                  onCopy: () => _copy(ctx, privacy),
                ),
              ],
              if (url != null) ...[
                const SizedBox(height: 8),
                _ContactRow(
                  icon: Icons.public_rounded,
                  label: 'Help centre',
                  value: url,
                  onCopy: () => _copy(ctx, url),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

Future<void> _copy(BuildContext context, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Copied to clipboard')),
  );
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelSmall),
              SelectableText(
                value,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Copy $label address to the clipboard',
          icon: const Icon(Icons.copy_rounded, size: 18),
          onPressed: onCopy,
        ),
      ],
    );
  }
}
