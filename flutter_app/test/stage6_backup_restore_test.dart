import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/services/backup/daywell_backup_service.dart';

void main() {
  group('Stage 6 Unencrypted Backup & Restore Tests', () {
    late DaywellBackupService backupService;

    setUp(() {
      backupService = DaywellBackupService();
    });

    test(
        'Unencrypted export generates complete v2 envelope with SHA-256 checksum',
        () async {
      const sampleDbPayload =
          '{"schemaVersion":5,"tasks":[{"id":"t1","title":"Inspect solar"}],"incomesCents":[3500000]}';

      final envelopeJson = await backupService.createBackupPayload(
        rawDatabaseJson: sampleDbPayload,
        schemaVersion: 5,
      );

      final Map<String, dynamic> parsed = jsonDecode(envelopeJson);
      expect(parsed.containsKey('header'), isTrue);
      expect(parsed.containsKey('snapshot'), isTrue);
      expect(parsed.containsKey('ciphertext_base64'), isFalse);

      final header = parsed['header'] as Map<String, dynamic>;
      expect(header['format'], DaywellBackupService.supportedFormat);
      expect(
        header['format_version'],
        DaywellBackupService.supportedFormatVersion,
      );
      expect(header['schema_version'], 5);
      expect(header['checksum_sha256'], hasLength(64));
      expect(header.containsKey('kdf'), isFalse);
      expect(header.containsKey('salt_base64'), isFalse);
      expect(header.containsKey('nonce_base64'), isFalse);
      expect(header.containsKey('mac_base64'), isFalse);
    });

    test(
        'Unencrypted restore returns matching plaintext JSON and verifies SHA-256',
        () async {
      final sampleDatabase = {
        'schemaVersion': 5,
        'tasks': [
          {
            'id': 'task-101',
            'title': 'Audit monthly living expenses',
            'status': 'in_progress',
            'priority': 'urgent',
          }
        ],
        'transactions': [
          {
            'id': 'tx-1',
            'amountCents': 3500000,
            'note': 'Monthly salary in ETB (ደመወዝ)',
          }
        ],
        'notes': [
          {
            'id': 'note-1',
            'title': 'የዕለት ማስታወሻ',
            'content': 'ትኩረት ማድረግ ያለብኝ ዋና ዋና ጉዳዮች።',
          }
        ],
      };
      final rawJson = jsonEncode(sampleDatabase);

      final envelopeJson = await backupService.createBackupPayload(
        rawDatabaseJson: rawJson,
        schemaVersion: 5,
      );

      final restoredJson = await backupService.restoreBackupPayload(
        backupEnvelopeJson: envelopeJson,
      );

      final restoredMap = jsonDecode(restoredJson) as Map<String, dynamic>;
      expect(restoredMap['schemaVersion'], 5);
      expect(restoredMap['tasks'], isNotEmpty);
      expect(restoredMap['transactions'], isNotEmpty);
      expect(restoredMap['notes'][0]['title'], 'የዕለት ማስታወሻ');
    });

    test(
        'Explicitly rejects obsolete PBKDF2/AES-GCM encrypted backups with unsupportedEncryptedBackup',
        () async {
      final legacyEncrypted = jsonEncode({
        'header': {
          'format': DaywellBackupService.legacyEncryptedFormat,
          'format_version': 1,
          'app_version': '1.0.2+3',
          'schema_version': 5,
          'created_at_utc': '2026-11-01T00:00:00.000Z',
          'kdf': 'PBKDF2-HMAC-SHA256',
          'iterations': 100000,
          'salt_base64': base64Encode(List<int>.filled(16, 1)),
          'nonce_base64': base64Encode(List<int>.filled(12, 2)),
          'mac_base64': base64Encode(List<int>.filled(16, 3)),
          'checksum_sha256': 'a' * 64,
        },
        'ciphertext_base64': base64Encode([1, 2, 3, 4]),
      });

      await expectLater(
        () async => backupService.restoreBackupPayload(
          backupEnvelopeJson: legacyEncrypted,
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.unsupportedEncryptedBackup,
          ),
        ),
      );
    });

    test(
        'Tampering with snapshot data or SHA-256 checksum triggers integrityFailure',
        () async {
      const samplePayload =
          '{"schemaVersion":5,"accounts":[],"transactions":[{"id":"tx-1","amountCents":50000}]}';

      final envelopeJson = await backupService.createBackupPayload(
        rawDatabaseJson: samplePayload,
        schemaVersion: 5,
      );

      final Map<String, dynamic> tamperedSnapshot = jsonDecode(envelopeJson);
      ((tamperedSnapshot['snapshot'] as Map<String, dynamic>)['transactions']
              as List)
          .cast<Map<String, dynamic>>()[0]['amountCents'] = 999999;

      await expectLater(
        () async => backupService.restoreBackupPayload(
          backupEnvelopeJson: jsonEncode(tamperedSnapshot),
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.integrityFailure,
          ),
        ),
      );

      final Map<String, dynamic> tamperedHeader = jsonDecode(envelopeJson);
      (tamperedHeader['header'] as Map<String, dynamic>)['checksum_sha256'] =
          '0' * 64;

      await expectLater(
        () async => backupService.restoreBackupPayload(
          backupEnvelopeJson: jsonEncode(tamperedHeader),
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.kind,
            'kind',
            BackupFailureKind.integrityFailure,
          ),
        ),
      );
    });

    test(
        'Multi-device full restore equivalence test on clean secondary instance',
        () async {
      final primaryDeviceState = {
        'schemaVersion': 5,
        'inboxCount': 3,
        'recordedBalanceCents': 4370000,
        'tasks': [
          {'id': 'task-1', 'title': 'Inspect backup solar'}
        ],
        'notes': [
          {'id': 'note-1', 'title': 'Medical info'}
        ],
        'commitments': [
          {'id': 'c-1', 'amountCents': 800000, 'isPaid': false}
        ],
      };

      // 1. Export from Primary Device
      final backupEnvelope = await backupService.createBackupPayload(
        rawDatabaseJson: jsonEncode(primaryDeviceState),
        schemaVersion: 5,
      );

      // 2. Simulate Secondary Device starting with zero data
      final cleanSecondaryState = <String, dynamic>{};
      expect(cleanSecondaryState.isEmpty, isTrue);

      // 3. Restore on Secondary Device
      final restoredPayload = await backupService.restoreBackupPayload(
        backupEnvelopeJson: backupEnvelope,
      );
      final restoredMap = jsonDecode(restoredPayload) as Map<String, dynamic>;

      // 4. Validate exact equivalence
      expect(
        restoredMap['schemaVersion'],
        primaryDeviceState['schemaVersion'],
      );
      expect(
        restoredMap['recordedBalanceCents'],
        primaryDeviceState['recordedBalanceCents'],
      );
      expect(restoredMap['tasks'], primaryDeviceState['tasks']);
      expect(restoredMap['commitments'], primaryDeviceState['commitments']);
      expect(restoredMap['notes'], primaryDeviceState['notes']);
    });
  });
}
