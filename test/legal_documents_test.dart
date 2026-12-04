import 'package:flutter_test/flutter_test.dart';
import 'package:inventory_manager/core/legal/legal_documents.dart';

/// These tests protect the privacy statement from drifting away from the
/// implementation and from acquiring claims the app cannot back up.
void main() {
  group('legal documents', () {
    test('both documents carry a version and a last-updated date', () {
      for (final doc in LegalDocuments.all) {
        expect(doc.version, isNotEmpty, reason: '${doc.id} needs a version');
        expect(doc.lastUpdated, isNotEmpty, reason: '${doc.id} needs a date');
        expect(doc.sections.length, greaterThan(5));
      }
    });

    test('every section has a title and some content', () {
      for (final doc in LegalDocuments.all) {
        for (final section in doc.sections) {
          expect(section.title.trim(), isNotEmpty);
          expect(
            section.paragraphs.isNotEmpty || section.points.isNotEmpty,
            isTrue,
            reason: '${doc.id} → ${section.title} is empty',
          );
        }
      }
    });

    test('privacy policy covers the disclosures the app actually makes', () {
      final text = LegalDocuments.privacyPolicy.plainText.toLowerCase();

      // Things a reader must be able to find out before signing up.
      for (final required in [
        'what is synchronised',
        'what stays only on your device',
        'github',
        'google fonts',
        'resend',
        'bcrypt',
        'deleting your account',
        'backups',
        'international',
        'contact',
      ]) {
        expect(text, contains(required),
            reason: 'privacy policy must mention "$required"');
      }
    });

    test('privacy policy admits the plain-HTTP and local-storage limits', () {
      final text = LegalDocuments.privacyPolicy.plainText.toLowerCase();
      expect(text, contains('plain http'));
      expect(text, contains('not by an app-level database password'));
    });

    test('terms cover subscriptions, cancellation, refunds and liability', () {
      final text = LegalDocuments.termsOfService.plainText.toLowerCase();
      for (final required in [
        'trial',
        'upgrades',
        'cancellation and refunds',
        'acceptable use',
        'limitation of liability',
        'governing law',
        'data ownership',
        'offline',
      ]) {
        expect(text, contains(required),
            reason: 'terms must mention "$required"');
      }
    });

    test('no unverifiable marketing claims are made', () {
      for (final doc in LegalDocuments.all) {
        final text = doc.plainText.toLowerCase();
        for (final forbidden in [
          '100% secure',
          'military-grade',
          'unhackable',
          'fully gdpr compliant',
          'guaranteed',
          'never shared',
          'anonymous',
          'end-to-end encrypted',
        ]) {
          expect(text, isNot(contains(forbidden)),
              reason: '${doc.id} must not claim "$forbidden"');
        }
      }
    });

    test('plain text export keeps every section heading', () {
      final text = LegalDocuments.privacyPolicy.plainText;
      for (final section in LegalDocuments.privacyPolicy.sections) {
        expect(text, contains(section.title));
      }
    });

    test('contact details are never invented', () {
      // Support addresses come from the build environment; when unset the app
      // must say so rather than display a mailbox nobody reads.
      final text = LegalDocuments.privacyPolicy.plainText;
      expect(text, isNot(contains('@')));
      expect(
        SupportContacts.isConfigured,
        isFalse,
        reason: 'tests run without SUPPORT_EMAIL configured',
      );
    });
  });
}
