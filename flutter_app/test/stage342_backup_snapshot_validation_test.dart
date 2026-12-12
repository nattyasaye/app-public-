import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/crypto/sha256_digest.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation_bridge.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/services/backup/daywell_backup_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/backup_view.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

Map<String, dynamic> _minimalValidSnapshot({
  Object? schemaVersion = 7,
  bool includeSchemaVersion = true,
  Object? version,
  bool includeVersion = false,
}) {
  return <String, dynamic>{
    if (includeSchemaVersion) 'schemaVersion': schemaVersion,
    if (includeVersion) 'version': version,
    'isFinanceSetupCompleted': true,
    'openingBalanceCents': 100000,
    'accounts': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'acc-snap-1',
        'name': 'Snapshot Cash',
        'type': 'asset',
        'subType': 'cash',
        'isSystem': false,
        'currencyCode': 'ETB',
        'isArchived': false,
        'openingBalanceCents': 100000,
        'openingBalanceDate': '2026-11-01',
        'createdAt': '2026-11-01T00:00:00.000Z',
      },
    ],
    'categories': <Map<String, dynamic>>[],
    'transactions': <Map<String, dynamic>>[],
    'tasks': <Map<String, dynamic>>[],
    'notes': <Map<String, dynamic>>[],
  };
}

Future<Map<String, Object?>> _captureDbSnapshotForAssertion(
  AppDatabase db,
) async {
  final accounts = await db.select(db.accountsTable).get();
  final reminders = await db.select(db.reminders).get();
  final settings = await db.select(db.appSettings).get();
  final tasks = await db.select(db.tasks).get();
  final notes = await db.select(db.notes).get();
  final accountIds =
      accounts.map((a) => '${a.id}:${a.openingBalanceCents}').toList();
  accountIds.sort();
  final reminderIds =
      reminders.map((r) => '${r.id}:${r.targetId}:${r.isActive}').toList();
  reminderIds.sort();
  final settingsPairs = settings.map((s) => '${s.key}=${s.value}').toList();
  settingsPairs.sort();
  final taskIds = tasks.map((t) => '${t.id}:${t.title}').toList();
  taskIds.sort();
  final noteIds = notes.map((n) => '${n.id}:${n.title}').toList();
  noteIds.sort();
  return <String, Object?>{
    'accountIds': accountIds,
    'reminderIds': reminderIds,
    'settingsPairs': settingsPairs,
    'taskIds': taskIds,
    'noteIds': noteIds,
  };
}

Future<void> _seedProtectedData(AppDatabase db) async {
  final repo = DriftFinanceRepository(db);
  await repo.completeFinanceSetup([
    AccountModel(
      id: 'acc-protected',
      name: 'Protected CBE',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      openingBalanceCents: 450000,
      openingBalanceDate: '2026-11-01',
    ),
  ]);
  final now = DateTime.utc(2026, 11, 10, 9, 0);
  await db.into(db.tasks).insert(
        TasksCompanion.insert(
          id: 'task-protected',
          title: 'Protected Task',
          createdAt: now,
          updatedAt: now,
        ),
      );
  await db.into(db.notes).insert(
        NotesCompanion.insert(
          id: 'note-protected',
          title: 'Protected Note',
          content: 'Must survive rejected imports',
          createdAt: now,
          updatedAt: now,
        ),
      );
  await db.into(db.reminders).insert(
        RemindersCompanion.insert(
          id: 'rem-protected',
          targetId: 'task-protected',
          targetType: 'task',
          triggerTimeUtc: DateTime.utc(2026, 11, 20, 8, 0),
          createdAt: now,
        ),
      );
  await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: 'calendar_preference',
          value: 'ethiopian',
          updatedAt: now,
        ),
      );
  await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: 'default_currency',
          value: 'ETB',
          updatedAt: now,
        ),
      );
}

String _buildEnvelopeWithHeaderOverrides({
  required dynamic snapshot,
  int headerSchemaVersion = 7,
  String format = DaywellBackupService.supportedFormat,
  int formatVersion = DaywellBackupService.supportedFormatVersion,
  String? checksumOverride,
}) {
  final checksumHex = checksumOverride ??
      Sha256Digest.utf8Hex(Sha256Digest.canonicalJsonEncode(snapshot));
  return jsonEncode({
    'header': {
      'format': format,
      'format_version': formatVersion,
      'app_version': '1.0.2+3',
      'schema_version': headerSchemaVersion,
      'created_at_utc': '2026-11-10T08:00:00.000Z',
      'checksum_sha256': checksumHex,
    },
    'snapshot': snapshot,
  });
}

String _buildLegacyEncryptedEnvelopeFixture({int schemaVersion = 5}) {
  return jsonEncode({
    'header': {
      'format': DaywellBackupService.legacyEncryptedFormat,
      'format_version': 1,
      'app_version': '1.0.2+3',
      'schema_version': schemaVersion,
      'created_at_utc': '2026-11-10T08:00:00.000Z',
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': 100000,
      'salt_base64': base64Encode(List<int>.filled(16, 1)),
      'nonce_base64': base64Encode(List<int>.filled(12, 2)),
      'mac_base64': base64Encode(List<int>.filled(16, 3)),
      'checksum_sha256': 'a' * 64,
    },
    'ciphertext_base64': base64Encode(List<int>.filled(24, 9)),
  });
}

Matcher _throwsValidation(BackupFailureKind kind, [String? message]) {
  final matcher =
      isA<BackupValidationException>().having((e) => e.kind, 'kind', kind);
  if (message == null) return throwsA(matcher);
  return throwsA(matcher.having((e) => e.message, 'message', message));
}

void main() {
  configureSqliteForHostTests();

  group('Stage 3.4.2 Flutter Fail-Closed Snapshot & Backup Validation', () {
    test(
        'Accepts canonical snapshots v4..v9 and omitted-version legacy default 5',
        () async {
      for (final version in [4, 5, 6, 7, 8, 9]) {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final coordinator = DatabasePersistenceCoordinator(db);
        final snap = _minimalValidSnapshot(schemaVersion: version);
        await coordinator.importSnapshot(snap);
        final accounts = await db.select(db.accountsTable).get();
        expect(accounts.any((a) => a.id == 'acc-snap-1'), isTrue);
        await db.close();
      }

      // Omitted schemaVersion & version falls back to legacy default 5
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      final coordinator = DatabasePersistenceCoordinator(db);
      final omitted = _minimalValidSnapshot(includeSchemaVersion: false);
      expect(
        DatabasePersistenceCoordinator.validateCanonicalSnapshot(omitted),
        5,
      );
      await coordinator.importSnapshot(omitted);
      final accounts = await db.select(db.accountsTable).get();
      expect(accounts.any((a) => a.id == 'acc-snap-1'), isTrue);
      await db.close();
    });

    test(
        'Rejects 0..3, 10, 99, negative, non-int, null, contradictory, and malformed snapshots with zero data/reminder/settings loss',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      await _seedProtectedData(db);
      final baseline = await _captureDbSnapshotForAssertion(db);
      final coordinator = DatabasePersistenceCoordinator(db);

      final rejectedCases = <({
        String name,
        dynamic payload,
        BackupFailureKind kind,
      })>[
        (
          name: 'schemaVersion 0',
          payload: _minimalValidSnapshot(schemaVersion: 0),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'schemaVersion 2',
          payload: _minimalValidSnapshot(schemaVersion: 2),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'schemaVersion 3',
          payload: _minimalValidSnapshot(schemaVersion: 3),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'future schemaVersion 10',
          payload: _minimalValidSnapshot(schemaVersion: 10),
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'future schemaVersion 99',
          payload: _minimalValidSnapshot(schemaVersion: 99),
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'negative schemaVersion -1',
          payload: _minimalValidSnapshot(schemaVersion: -1),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'string schemaVersion "7"',
          payload: _minimalValidSnapshot(schemaVersion: '7'),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'double schemaVersion 7.5',
          payload: _minimalValidSnapshot(schemaVersion: 7.5),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'boolean schemaVersion true',
          payload: _minimalValidSnapshot(schemaVersion: true),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'explicit null schemaVersion',
          payload: _minimalValidSnapshot(schemaVersion: null),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'contradictory schemaVersion 5 and version 7',
          payload: _minimalValidSnapshot(
            schemaVersion: 5,
            version: 7,
            includeVersion: true,
          ),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'malformed tasks list field',
          payload: {
            ..._minimalValidSnapshot(schemaVersion: 7),
            'tasks': 'not-a-list',
          },
          kind: BackupFailureKind.invalidPayload,
        ),
        (
          name: 'malformed account element',
          payload: {
            ..._minimalValidSnapshot(schemaVersion: 7),
            'accounts': ['not-an-object'],
          },
          kind: BackupFailureKind.invalidPayload,
        ),
      ];

      for (final tc in rejectedCases) {
        await expectLater(
          () async => coordinator.importSnapshot(tc.payload),
          throwsA(
            isA<BackupValidationException>()
                .having((e) => e.kind, 'kind', tc.kind),
          ),
          reason: '${tc.name} must throw BackupValidationException(${tc.kind})',
        );
        expect(
          await _captureDbSnapshotForAssertion(db),
          equals(baseline),
          reason:
              '${tc.name} must preserve all live tables, Reminders, and AppSettings',
        );
      }

      await db.close();
    });

    test(
        'DaywellBackupService validates format_version, headers, SHA-256 integrity, legacy encrypted rejection, and inner snapshot bounds fail-closed',
        () async {
      final service = DaywellBackupService();
      final validInnerMap = _minimalValidSnapshot(schemaVersion: 7);
      final validInner = jsonEncode(validInnerMap);
      final validEnvelope = await service.createBackupPayload(
        rawDatabaseJson: validInner,
        schemaVersion: 7,
      );

      final restored = await service.restoreBackupPayload(
        backupEnvelopeJson: validEnvelope,
      );
      expect(jsonDecode(restored), equals(validInnerMap));

      final parsedValid = jsonDecode(validEnvelope) as Map<String, dynamic>;

      final invalidEnvelopeCases = <({
        String name,
        Map<String, dynamic> Function(Map<String, dynamic>) mutate,
        BackupFailureKind kind,
      })>[
        (
          name: 'wrong format identifier',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['format'] = 'wrong_format';
            return m;
          },
          kind: BackupFailureKind.invalidBackupHeader,
        ),
        (
          name: 'missing format identifier',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>).remove('format');
            return m;
          },
          kind: BackupFailureKind.invalidBackupHeader,
        ),
        (
          name: 'unsupported format_version 1 without encryption markers',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['format_version'] = 1;
            return m;
          },
          kind: BackupFailureKind.unsupportedFormatVersion,
        ),
        (
          name: 'unsupported format_version 99',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['format_version'] = 99;
            return m;
          },
          kind: BackupFailureKind.unsupportedFormatVersion,
        ),
        (
          name: 'future header schema_version 10',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['schema_version'] = 10;
            return m;
          },
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'future header schema_version 99',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['schema_version'] = 99;
            return m;
          },
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'legacy header schema_version 3',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['schema_version'] = 3;
            return m;
          },
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'invalid checksum_sha256',
          mutate: (m) {
            (m['header'] as Map<String, dynamic>)['checksum_sha256'] = 'bad';
            return m;
          },
          kind: BackupFailureKind.invalidBackupHeader,
        ),
        (
          name: 'missing snapshot field',
          mutate: (m) {
            m.remove('snapshot');
            return m;
          },
          kind: BackupFailureKind.invalidPayload,
        ),
      ];

      for (final tc in invalidEnvelopeCases) {
        final copy =
            jsonDecode(jsonEncode(parsedValid)) as Map<String, dynamic>;
        final mutated = tc.mutate(copy);
        await expectLater(
          () async => service.restoreBackupPayload(
            backupEnvelopeJson: jsonEncode(mutated),
          ),
          _throwsValidation(tc.kind),
          reason: '${tc.name} must throw ${tc.kind}',
        );
      }

      // Legacy PBKDF2/AES-GCM encrypted envelope -> unsupportedEncryptedBackup
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: _buildLegacyEncryptedEnvelopeFixture(
            schemaVersion: 7,
          ),
        ),
        _throwsValidation(BackupFailureKind.unsupportedEncryptedBackup),
      );

      // Tampered snapshot data with old checksum -> integrityFailure
      final tamperedSnapshot =
          jsonDecode(jsonEncode(parsedValid)) as Map<String, dynamic>;
      final tamperedSnapshotMap =
          tamperedSnapshot['snapshot'] as Map<String, dynamic>;
      tamperedSnapshotMap['openingBalanceCents'] = 999999;
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: jsonEncode(tamperedSnapshot),
        ),
        _throwsValidation(BackupFailureKind.integrityFailure),
      );

      // SHA-256 mismatch in header -> integrityFailure
      final checksumMismatch =
          jsonDecode(jsonEncode(parsedValid)) as Map<String, dynamic>;
      (checksumMismatch['header'] as Map<String, dynamic>)['checksum_sha256'] =
          '0' * 64;
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: jsonEncode(checksumMismatch),
        ),
        _throwsValidation(BackupFailureKind.integrityFailure),
      );

      // Non-object snapshot (list) -> invalidPayload
      final nonObjectEnvelope = _buildEnvelopeWithHeaderOverrides(
        snapshot: [1, 2, 3],
        headerSchemaVersion: 7,
      );
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: nonObjectEnvelope,
        ),
        _throwsValidation(BackupFailureKind.invalidPayload),
      );

      // Valid header schema 7 wrapping mismatched inner version 8 -> invalidSnapshotVersion
      final mismatchedInnerV8Envelope = _buildEnvelopeWithHeaderOverrides(
        snapshot: _minimalValidSnapshot(schemaVersion: 8),
        headerSchemaVersion: 7,
      );
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: mismatchedInnerV8Envelope,
        ),
        _throwsValidation(BackupFailureKind.invalidSnapshotVersion),
      );

      // Valid header schema 8 wrapping inner future version 10 -> unsupportedFutureSchema
      final innerFutureEnvelope = _buildEnvelopeWithHeaderOverrides(
        snapshot: _minimalValidSnapshot(schemaVersion: 10),
        headerSchemaVersion: 8,
      );
      await expectLater(
        () async => service.restoreBackupPayload(
          backupEnvelopeJson: innerFutureEnvelope,
        ),
        _throwsValidation(BackupFailureKind.unsupportedFutureSchema),
      );
    });

    test(
        'Stage 1.1 / 0.2C / Stage 8 / Stage B / Stage 2A / Stage N6.1 / Stage 3B / Stage P3 separates snapshotFormatVersion (1..2) & databaseSchemaVersion (1..18) from exchange schemaVersion (4..9) across coordinator and backup service',
        () async {
      final service = DaywellBackupService();

      // Accepted canonical combinations (with exchange schemaVersion 5, snapshotFormatVersion 1|2|omitted, databaseSchemaVersion 9..18|omitted)
      final acceptedSnapshots = <Map<String, dynamic>>[
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 18,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 17,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 16,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 15,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 14,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 13,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 12,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 11,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 10,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['databaseSchemaVersion'] = 9,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 2
          ..['financeSchemaVersion'] = 7,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 18,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 17,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 16,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 15,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 14,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 13,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 12,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 11,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 10,
        _minimalValidSnapshot(schemaVersion: 5)
          ..['snapshotFormatVersion'] = 1
          ..['databaseSchemaVersion'] = 9,
        _minimalValidSnapshot(
            schemaVersion: 8), // omitted snapshotFormatVersion -> legacy 1
        _minimalValidSnapshot(
            schemaVersion:
                9), // pre-1.1 v9 snapshot without snapshotFormatVersion
      ];

      for (final snap in acceptedSnapshots) {
        final rawJson = jsonEncode(snap);
        final headerSv = snap['schemaVersion'] as int;
        final env = await service.createBackupPayload(
          rawDatabaseJson: rawJson,
          schemaVersion: headerSv,
        );
        expect(
          jsonDecode(
            await service.restoreBackupPayload(backupEnvelopeJson: env),
          ),
          equals(snap),
        );
        expect(
          DatabasePersistenceCoordinator.validateCanonicalSnapshot(
            snap,
            expectedHeaderVersion: headerSv,
          ),
          headerSv,
        );
      }

      // Rejected future / invalid snapshotFormatVersion and databaseSchemaVersion fail closed
      final rejectedMetaCases = <({
        String name,
        Map<String, dynamic> snap,
        BackupFailureKind kind,
      })>[
        (
          name: 'future snapshotFormatVersion 3',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 3,
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'invalid snapshotFormatVersion 0',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 0,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'non-int snapshotFormatVersion',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = '2',
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'null snapshotFormatVersion',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = null,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'future databaseSchemaVersion 19 (format-2)',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 2
            ..['databaseSchemaVersion'] = 19,
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'future databaseSchemaVersion 19 (format-1)',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 1
            ..['databaseSchemaVersion'] = 19,
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: 'invalid databaseSchemaVersion 0',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['databaseSchemaVersion'] = 0,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'non-int databaseSchemaVersion',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['databaseSchemaVersion'] = '9',
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'format-2 missing explicit schemaVersion',
          snap: _minimalValidSnapshot(includeSchemaVersion: false)
            ..['snapshotFormatVersion'] = 2
            ..['databaseSchemaVersion'] = 9,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'format-2 with databaseSchemaVersion 8',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 2
            ..['databaseSchemaVersion'] = 8,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'format-2 with financeSchemaVersion 6',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 2
            ..['financeSchemaVersion'] = 6,
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: 'format-2 with future financeSchemaVersion 8',
          snap: _minimalValidSnapshot(schemaVersion: 5)
            ..['snapshotFormatVersion'] = 2
            ..['financeSchemaVersion'] = 8,
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
      ];

      for (final tc in rejectedMetaCases) {
        expect(
          () => DatabasePersistenceCoordinator.validateCanonicalSnapshot(
            tc.snap,
            expectedHeaderVersion: 5,
          ),
          _throwsValidation(tc.kind),
          reason: '${tc.name} must fail coordinator validation',
        );
        final env = await service.createBackupPayload(
          rawDatabaseJson: jsonEncode(tc.snap),
          schemaVersion: 5,
        );
        await expectLater(
          () => service.restoreBackupPayload(
            backupEnvelopeJson: env,
          ),
          _throwsValidation(tc.kind),
          reason: '${tc.name} must fail backup service validation',
        );
      }

      // Contradictory format-2 with non-5 schemaVersion (e.g., 9) fails closed
      final contradictoryFormat2V9 = _minimalValidSnapshot(schemaVersion: 9)
        ..['snapshotFormatVersion'] = 2
        ..['databaseSchemaVersion'] = 9;
      expect(
        () => DatabasePersistenceCoordinator.validateCanonicalSnapshot(
          contradictoryFormat2V9,
          expectedHeaderVersion: 9,
        ),
        _throwsValidation(BackupFailureKind.invalidSnapshotVersion),
      );
      final envV9 = await service.createBackupPayload(
        rawDatabaseJson: jsonEncode(contradictoryFormat2V9),
        schemaVersion: 9,
      );
      await expectLater(
        () => service.restoreBackupPayload(
          backupEnvelopeJson: envV9,
        ),
        _throwsValidation(BackupFailureKind.invalidSnapshotVersion),
      );
    });

    test(
        'Enforces strict header vs effective inner-version matrix across DaywellBackupService, DatabasePersistenceCoordinator, and AppStateManager restore/recovery paths',
        () async {
      final service = DaywellBackupService();

      // Accepted (Header, Inner) cases
      final acceptedCases = <({
        String name,
        int headerVersion,
        Map<String, dynamic> innerPayload,
        int expectedResolved,
      })>[
        (
          name: '(5, Omitted)',
          headerVersion: 5,
          innerPayload: _minimalValidSnapshot(includeSchemaVersion: false),
          expectedResolved: 5,
        ),
        (
          name: '(5, 5)',
          headerVersion: 5,
          innerPayload: _minimalValidSnapshot(schemaVersion: 5),
          expectedResolved: 5,
        ),
        (
          name: '(5, version: 5)',
          headerVersion: 5,
          innerPayload: _minimalValidSnapshot(
            includeSchemaVersion: false,
            includeVersion: true,
            version: 5,
          ),
          expectedResolved: 5,
        ),
        (
          name: '(4, 4)',
          headerVersion: 4,
          innerPayload: _minimalValidSnapshot(schemaVersion: 4),
          expectedResolved: 4,
        ),
        (
          name: '(6, 6)',
          headerVersion: 6,
          innerPayload: _minimalValidSnapshot(schemaVersion: 6),
          expectedResolved: 6,
        ),
        (
          name: '(7, 7)',
          headerVersion: 7,
          innerPayload: _minimalValidSnapshot(schemaVersion: 7),
          expectedResolved: 7,
        ),
        (
          name: '(8, 8)',
          headerVersion: 8,
          innerPayload: _minimalValidSnapshot(schemaVersion: 8),
          expectedResolved: 8,
        ),
        (
          name: '(9, 9)',
          headerVersion: 9,
          innerPayload: _minimalValidSnapshot(schemaVersion: 9),
          expectedResolved: 9,
        ),
      ];

      for (final tc in acceptedCases) {
        final rawJson = jsonEncode(tc.innerPayload);
        final envelope = await service.createBackupPayload(
          rawDatabaseJson: rawJson,
          schemaVersion: tc.headerVersion,
        );
        final restored = await service.restoreBackupPayload(
          backupEnvelopeJson: envelope,
        );
        expect(jsonDecode(restored), equals(tc.innerPayload),
            reason: '${tc.name} must restore');
        expect(
          DatabasePersistenceCoordinator.validateCanonicalSnapshot(
            tc.innerPayload,
            expectedHeaderVersion: tc.headerVersion,
          ),
          tc.expectedResolved,
          reason: '${tc.name} must resolve to ${tc.expectedResolved}',
        );
      }

      // Rejected (Header, Inner) cases
      final rejectedMatrixCases = <({
        String name,
        int headerVersion,
        Map<String, dynamic> innerPayload,
        BackupFailureKind kind,
      })>[
        (
          name: '(4, Omitted)',
          headerVersion: 4,
          innerPayload: _minimalValidSnapshot(includeSchemaVersion: false),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(6, Omitted)',
          headerVersion: 6,
          innerPayload: _minimalValidSnapshot(includeSchemaVersion: false),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(6, 5)',
          headerVersion: 6,
          innerPayload: _minimalValidSnapshot(schemaVersion: 5),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(7, 6)',
          headerVersion: 7,
          innerPayload: _minimalValidSnapshot(schemaVersion: 6),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(7, 8)',
          headerVersion: 7,
          innerPayload: _minimalValidSnapshot(schemaVersion: 8),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(10, 10)',
          headerVersion: 10,
          innerPayload: _minimalValidSnapshot(schemaVersion: 10),
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: '(99, 99)',
          headerVersion: 99,
          innerPayload: _minimalValidSnapshot(schemaVersion: 99),
          kind: BackupFailureKind.unsupportedFutureSchema,
        ),
        (
          name: '(5, contradictory 5 vs 6)',
          headerVersion: 5,
          innerPayload: _minimalValidSnapshot(
            schemaVersion: 5,
            includeVersion: true,
            version: 6,
          ),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
        (
          name: '(5, explicit null schemaVersion)',
          headerVersion: 5,
          innerPayload: _minimalValidSnapshot(schemaVersion: null),
          kind: BackupFailureKind.invalidSnapshotVersion,
        ),
      ];

      final tempDir = Directory.systemTemp.createTempSync('daywell_s3421_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbFile = File(p.join(tempDir.path, 'live.sqlite'));
      final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final supportDir = Directory(p.join(tempDir.path, 'support'))
        ..createSync();
      final quarantineDir =
          Directory(p.join(docsDir.path, 'recovery_quarantine'));

      final manager = AppStateManager(
        databaseBuilder: () => AppDatabase(NativeDatabase(dbFile)),
        recoveryExporter: RawDatabaseRecoveryExporter(
          documentsDirProvider: () async => docsDir,
          supportDirProvider: () async => supportDir,
        ),
        notificationService: _NoOpNotificationService(),
      );
      await manager.initialize();
      await manager.financeController.addAccount(
        name: 'Protected Matrix Cash',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        openingBalanceCents: 275000,
      );
      expect(manager.liquidCashCents, 275000);

      for (final tc in rejectedMatrixCases) {
        final envelope = _buildEnvelopeWithHeaderOverrides(
          snapshot: tc.innerPayload,
          headerSchemaVersion: tc.headerVersion,
        );

        await expectLater(
          () async => service.restoreBackupPayload(
            backupEnvelopeJson: envelope,
          ),
          _throwsValidation(tc.kind),
          reason: 'DaywellBackupService ${tc.name} must throw ${tc.kind}',
        );

        expect(
          () => DatabasePersistenceCoordinator.validateCanonicalSnapshot(
            tc.innerPayload,
            expectedHeaderVersion: tc.headerVersion,
          ),
          _throwsValidation(tc.kind),
          reason:
              'DatabasePersistenceCoordinator ${tc.name} must throw ${tc.kind}',
        );

        final resRestore = await manager.restoreFromBackupDetailed(envelope);
        expect(
          resRestore.success,
          isFalse,
          reason: '${tc.name} restore rejected',
        );
        expect(resRestore.failureKind, tc.kind, reason: tc.name);
        expect(quarantineDir.existsSync(), isFalse, reason: tc.name);
        expect(manager.liquidCashCents, 275000, reason: tc.name);

        final resRec = await manager.restoreBackupInRecoveryDetailed(
          backupEnvelopeJson: envelope,
        );
        expect(
          resRec.success,
          isFalse,
          reason: '${tc.name} recovery rejected',
        );
        expect(resRec.failureKind, tc.kind, reason: tc.name);
        expect(quarantineDir.existsSync(), isFalse, reason: tc.name);
        expect(manager.liquidCashCents, 275000, reason: tc.name);
      }

      // Verify accepted (5, Omitted) restores cleanly end-to-end
      final omittedV5Envelope = _buildEnvelopeWithHeaderOverrides(
        snapshot: _minimalValidSnapshot(includeSchemaVersion: false),
        headerSchemaVersion: 5,
      );
      final acceptedResult = await manager.restoreFromBackupDetailed(
        omittedV5Envelope,
      );
      expect(acceptedResult.success, isTrue);
      expect(manager.accounts.any((a) => a.id == 'acc-snap-1'), isTrue);

      await manager.disposeAsync();
    });

    test(
        'AppStateManager restore and SharedFoundationBridge reject unsupported and legacy encrypted backups BEFORE quarantine or DB replacement and expose detailed errors',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('daywell_s342_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbFile = File(p.join(tempDir.path, 'live.sqlite'));
      final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final supportDir = Directory(p.join(tempDir.path, 'support'))
        ..createSync();

      final manager = AppStateManager(
        databaseBuilder: () => AppDatabase(NativeDatabase(dbFile)),
        recoveryExporter: RawDatabaseRecoveryExporter(
          documentsDirProvider: () async => docsDir,
          supportDirProvider: () async => supportDir,
        ),
        notificationService: _NoOpNotificationService(),
      );
      await manager.initialize();
      await manager.financeController.addAccount(
        name: 'Original Cash',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        openingBalanceCents: 330000,
      );
      expect(manager.liquidCashCents, 330000);

      final validBackup = await manager.exportBackup();
      final decodedBackup = jsonDecode(validBackup) as Map<String, dynamic>;
      expect(
        (decodedBackup['header'] as Map<String, dynamic>)['schema_version'],
        5,
      );
      final restoredPayload = jsonDecode(
        await DaywellBackupService().restoreBackupPayload(
          backupEnvelopeJson: validBackup,
        ),
      ) as Map<String, dynamic>;
      expect(restoredPayload['schemaVersion'], 5);
      expect(restoredPayload['snapshotFormatVersion'], 2);
      expect(restoredPayload['databaseSchemaVersion'], 18);
      final quarantineDir =
          Directory(p.join(docsDir.path, 'recovery_quarantine'));

      // 1. Future header schemaVersion rejected BEFORE quarantine
      final futureEnvelope = jsonDecode(validBackup) as Map<String, dynamic>;
      (futureEnvelope['header'] as Map<String, dynamic>)['schema_version'] = 99;
      final resFuture = await manager.restoreFromBackupDetailed(
        jsonEncode(futureEnvelope),
      );
      expect(resFuture.success, isFalse);
      expect(resFuture.failureKind, BackupFailureKind.unsupportedFutureSchema);
      expect(manager.lastBackupError?.kind, resFuture.failureKind);
      expect(manager.lastBackupError?.message, resFuture.message);
      expect(quarantineDir.existsSync(), isFalse);
      expect(manager.liquidCashCents, 330000);

      // 2. Tampered checksum rejected BEFORE quarantine with integrityFailure
      final tamperedChecksum = jsonDecode(validBackup) as Map<String, dynamic>;
      (tamperedChecksum['header'] as Map<String, dynamic>)['checksum_sha256'] =
          '0' * 64;
      final resTampered = await manager.restoreFromBackupDetailed(
        jsonEncode(tamperedChecksum),
      );
      expect(resTampered.success, isFalse);
      expect(resTampered.failureKind, BackupFailureKind.integrityFailure);
      expect(quarantineDir.existsSync(), isFalse);
      expect(manager.liquidCashCents, 330000);

      // 3. Legacy PBKDF2/AES-GCM encrypted envelope rejected BEFORE quarantine
      final resLegacy = await manager.restoreFromBackupDetailed(
        _buildLegacyEncryptedEnvelopeFixture(schemaVersion: 5),
      );
      expect(resLegacy.success, isFalse);
      expect(
        resLegacy.failureKind,
        BackupFailureKind.unsupportedEncryptedBackup,
      );
      expect(
        resLegacy.message,
        DaywellBackupService.unsupportedEncryptedBackupMessage,
      );
      expect(quarantineDir.existsSync(), isFalse);
      expect(manager.liquidCashCents, 330000);

      // 4. SharedFoundationBridge detailed import distinguishes invalid JSON vs future schema
      final r1 = await SharedFoundationBridge.importFromCanonicalJsonDetailed(
        manager,
        '{{{broken',
      );
      expect(r1.success, isFalse);
      expect(r1.failureKind, BackupFailureKind.invalidPayload);

      final r2 = await SharedFoundationBridge.importFromCanonicalJsonDetailed(
        manager,
        jsonEncode(_minimalValidSnapshot(schemaVersion: 10)),
      );
      expect(r2.success, isFalse);
      expect(r2.failureKind, BackupFailureKind.unsupportedFutureSchema);
      expect(manager.liquidCashCents, 330000);

      // 5. SharedFoundationBridge detailed import accepts v8 & v9 snapshots
      final r3 = await SharedFoundationBridge.importFromCanonicalJsonDetailed(
        manager,
        jsonEncode(_minimalValidSnapshot(schemaVersion: 8)),
      );
      expect(r3.success, isTrue);
      expect(manager.accounts.any((a) => a.id == 'acc-snap-1'), isTrue);

      final r4 = await SharedFoundationBridge.importFromCanonicalJsonDetailed(
        manager,
        jsonEncode(_minimalValidSnapshot(schemaVersion: 9)),
      );
      expect(r4.success, isTrue);

      await manager.disposeAsync();
    });

    testWidgets(
        'BackupView surfaces distinct error banners/SnackBars for unsupported encrypted backups, checksum tampering, unsupported format, unsupported future schema, and invalid canonical payload',
        (WidgetTester tester) async {
      final setup = await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync(
          'daywell_s342_ui_',
        );
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        final db = AppDatabase(NativeDatabase.memory());
        final manager = AppStateManager(
          db: db,
          recoveryExporter: RawDatabaseRecoveryExporter(
            documentsDirProvider: () async => docsDir,
            supportDirProvider: () async => supportDir,
          ),
          notificationService: _NoOpNotificationService(),
        );
        try {
          await db.ensureInitialized().timeout(
                const Duration(seconds: 20),
                onTimeout: () => throw TimeoutException(
                  'db.ensureInitialized() timed out after 20s',
                ),
              );
          await _seedProtectedData(db).timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw TimeoutException(
              '_seedProtectedData() timed out after 20s',
            ),
          );
          await manager.initialize().timeout(
                const Duration(seconds: 20),
                onTimeout: () => throw TimeoutException(
                  'manager.initialize() timed out after 20s',
                ),
              );
          final exportFuture = manager.exportBackup();
          final envelope = await exportFuture.timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw TimeoutException(
              'exportBackup() timed out after 20s',
            ),
          );
          return (
            manager: manager,
            tempDir: tempDir,
            validEnvelope: envelope,
          );
        } catch (_) {
          try {
            if (!manager.isDisposed) {
              await manager.disposeAsync().timeout(const Duration(seconds: 5));
            }
          } catch (_) {}
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
          rethrow;
        }
      });
      final manager = setup!.manager;
      final tempDir = setup.tempDir;
      final validEnvelope = setup.validEnvelope;

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        try {
          if (!manager.isDisposed) {
            final disposeFuture = manager.disposeAsync();
            await tester.runAsync(
              () => disposeFuture.timeout(const Duration(seconds: 10)),
            );
          }
        } finally {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      });

      Future<void> settle() => tester.pumpAndSettle(
            const Duration(milliseconds: 100),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 5),
          );

      await tester.pumpWidget(
        MaterialApp(
          home: BackupView(state: manager),
        ),
      );
      await settle();

      // Test 1: Canonical future schema rejection SnackBar (expand Cross-device JSON section first)
      final listScrollable = find.byType(Scrollable).first;
      expect(
        find.text('Import Pasted JSON'),
        findsNothing,
      );
      final crossDeviceToggle =
          find.text('Cross-device JSON exchange & technical details');
      await tester.scrollUntilVisible(
        crossDeviceToggle,
        200,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(crossDeviceToggle);
      await settle();
      await tester.tap(crossDeviceToggle);
      await settle();

      final canonicalInput = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText ==
                'Paste shared canonical JSON payload here...',
      );
      expect(canonicalInput, findsOneWidget);
      await tester.ensureVisible(canonicalInput);
      await settle();
      await tester.enterText(
        canonicalInput,
        jsonEncode(_minimalValidSnapshot(schemaVersion: 10)),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(find.text('Import Pasted JSON'));
      await settle();
      await tester.tap(find.text('Import Pasted JSON'));
      await settle();
      expect(
        find.textContaining('Unsupported future snapshot'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(tester.element(find.byType(BackupView)))
          .clearSnackBars();
      await settle();

      // Test 1b: Invalid canonical JSON payload rejection SnackBar
      await tester.ensureVisible(canonicalInput);
      await settle();
      await tester.enterText(canonicalInput, '{{{broken');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(find.text('Import Pasted JSON'));
      await settle();
      await tester.tap(find.text('Import Pasted JSON'));
      await settle();
      expect(
        find.textContaining('Invalid JSON payload'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(tester.element(find.byType(BackupView)))
          .clearSnackBars();
      await settle();

      // Scroll back to unencrypted restore section and ensure controls are visible
      final restorePayloadField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.hintText == 'Paste .daywell Backup JSON',
      );
      final restoreButton = find.text('Verify & Restore Backup');
      await tester.scrollUntilVisible(
        restorePayloadField,
        -200,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(restorePayloadField);
      await settle();

      // Test 2: Unsupported format_version rejects BEFORE confirmation dialog
      final badFormat = jsonDecode(validEnvelope) as Map<String, dynamic>;
      (badFormat['header'] as Map<String, dynamic>)['format_version'] = 99;
      await tester.enterText(restorePayloadField, jsonEncode(badFormat));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.ensureVisible(restoreButton);
      await settle();
      await tester.tap(restoreButton);
      await settle();
      expect(find.text('Quarantine & Restore Backup?'), findsNothing);
      expect(find.textContaining('format_version 99'), findsWidgets);

      ScaffoldMessenger.of(tester.element(find.byType(BackupView)))
          .clearSnackBars();
      await settle();

      // Test 3: Legacy PBKDF2/AES-GCM encrypted envelope rejects BEFORE confirmation dialog
      await tester.ensureVisible(restorePayloadField);
      await settle();
      await tester.enterText(
        restorePayloadField,
        _buildLegacyEncryptedEnvelopeFixture(schemaVersion: 5),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await settle();
      expect(find.text('Encrypted backup no longer supported'), findsOneWidget);
      await tester.ensureVisible(restoreButton);
      await settle();
      await tester.tap(restoreButton);
      await settle();
      expect(find.text('Quarantine & Restore Backup?'), findsNothing);
      expect(
        find.textContaining('no longer supported or restorable'),
        findsWidgets,
      );

      ScaffoldMessenger.of(tester.element(find.byType(BackupView)))
          .clearSnackBars();
      await settle();

      // Test 4: Valid envelope triggers pre-restore compatibility banner, opens
      // confirmation dialog, and tampered SHA-256 checksum fails closed.
      await tester.ensureVisible(restorePayloadField);
      await settle();
      await tester.enterText(restorePayloadField, validEnvelope);
      await settle();
      expect(find.text('Valid .daywell backup detected'), findsOneWidget);

      final tamperedChecksum =
          jsonDecode(validEnvelope) as Map<String, dynamic>;
      (tamperedChecksum['header'] as Map<String, dynamic>)['checksum_sha256'] =
          '0' * 64;
      await tester.enterText(
        restorePayloadField,
        jsonEncode(tamperedChecksum),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await settle();
      await tester.ensureVisible(restoreButton);
      await settle();
      await tester.tap(restoreButton);
      await settle();
      expect(find.text('Quarantine & Restore Backup?'), findsNothing);
      expect(find.textContaining('Integrity check failed'), findsWidgets);

      ScaffoldMessenger.of(tester.element(find.byType(BackupView)))
          .clearSnackBars();
      await settle();
    });
  });
}
