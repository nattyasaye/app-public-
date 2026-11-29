import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation_core.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/search_repository.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Calendar Stage 2A — Canonical Contract, Drift & Coordinator Parity',
      () {
    test(
      '1. CalendarEventEntity maps notes/description, date/dateIso, location, recurrence, and copyWith clear flags cleanly',
      () {
        final fromLegacyWeb = CalendarEventEntity.fromJson(<String, dynamic>{
          'id': 'evt-web-1',
          'title': 'Partner Sync',
          'date': '2026-12-01',
          'endDate': '2026-12-02',
          'startTime': '09:00',
          'endTime': '10:30',
          'isAllDay': false,
          'category': 'work',
          'colorHex': '#1B4D3E',
          'hasReminder': true,
          'description': 'Migrated from legacy description',
          'location': 'Bole Atlas',
          'recurrence': 'WEEKLY',
          'linkedTaskId': 'task-deprecated',
          'createdAt': '2026-11-28T08:00:00.000Z',
          'updatedAt': '2026-11-28T09:00:00.000Z',
        });

        expect(fromLegacyWeb.dateIso, '2026-12-01');
        expect(fromLegacyWeb.endDateIso, '2026-12-02');
        expect(fromLegacyWeb.notes, 'Migrated from legacy description');
        expect(fromLegacyWeb.location, 'Bole Atlas');
        expect(fromLegacyWeb.recurrence, 'weekly');

        final json = fromLegacyWeb.toJson();
        expect(json['date'], '2026-12-01');
        expect(json['dateIso'], '2026-12-01');
        expect(json['endDate'], '2026-12-02');
        expect(json['endDateIso'], '2026-12-02');
        expect(json['notes'], 'Migrated from legacy description');
        expect(json['location'], 'Bole Atlas');
        expect(json['recurrence'], 'weekly');
        expect(json.containsKey('description'), isFalse);
        expect(json.containsKey('linkedTaskId'), isFalse);

        final cleared = fromLegacyWeb.copyWith(
          clearNotes: true,
          clearLocation: true,
          clearRecurrence: true,
        );
        expect(cleared.notes, isNull);
        expect(cleared.location, isNull);
        expect(cleared.recurrence, isNull);

        expect(
          () => CalendarEventEntity(
            id: 'evt-bad-rec',
            title: 'Invalid Recurrence',
            dateIso: '2026-12-01',
            recurrence: 'biweekly',
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      '2. DriftCalendarRepository persists location/recurrence and DriftSearchRepository searches location, notes, and title',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftCalendarRepository(db);
        final searchRepo = DriftSearchRepository(db);

        final created = await repo.createEvent(
          CalendarEventEntity(
            id: 'evt-drift-1',
            title: 'Quarterly Planning',
            dateIso: '2026-12-10',
            notes: 'Finalize Q1 objectives',
            location: 'Kazanchis Hub',
            recurrence: 'monthly',
          ),
        );
        expect(created.location, 'Kazanchis Hub');
        expect(created.recurrence, 'monthly');

        final fetched = await repo.getEventById('evt-drift-1');
        expect(fetched?.notes, 'Finalize Q1 objectives');
        expect(fetched?.location, 'Kazanchis Hub');
        expect(fetched?.recurrence, 'monthly');

        final locationSearch =
            await searchRepo.searchAll('kazanchis', entityFilter: 'event');
        expect(locationSearch.map((r) => r.id), ['evt-drift-1']);

        final updated = await repo.updateEvent(
          fetched!.copyWith(
            location: 'Piassa Annex',
            recurrence: 'yearly',
          ),
        );
        expect(updated.location, 'Piassa Annex');
        expect(updated.recurrence, 'yearly');

        final oldLocSearch =
            await searchRepo.searchAll('kazanchis', entityFilter: 'event');
        expect(oldLocSearch, isEmpty);
        final newLocSearch =
            await searchRepo.searchAll('piassa', entityFilter: 'event');
        expect(newLocSearch.map((r) => r.id), ['evt-drift-1']);
      },
    );

    test(
      '3. DatabasePersistenceCoordinator round-trips Web/legacy CalendarEvent payloads, rejects invalid recurrence or overlong location fail-closed, and omits linkedTaskId/description',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final coordinator = DatabasePersistenceCoordinator(db);

        // Legacy Web-shaped payload with description + linkedTaskId + date/endDate
        final importReport = await coordinator.importSnapshotDetailed(
          <String, dynamic>{
            'schemaVersion': 5,
            'snapshotFormatVersion': 2,
            'databaseSchemaVersion': 13,
            'accounts': const [],
            'transactions': const [],
            'calendarEvents': [
              {
                'id': 'evt-import-1',
                'title': 'Community Meetup',
                'date': '2026-12-18',
                'endDate': '2026-12-19',
                'isAllDay': false,
                'category': 'personal',
                'colorHex': '#1B4D3E',
                'hasReminder': true,
                'description': 'Legacy description kept as notes',
                'location': 'Meskel Square',
                'recurrence': 'weekly',
                'linkedTaskId': 'task-deprecated-1',
                'createdAt': '2026-11-28T08:00:00.000Z',
                'updatedAt': '2026-11-28T09:00:00.000Z',
              },
            ],
          },
        );
        expect(importReport.restoredRecordCounts['calendarEvents'], 1);

        final exported = await coordinator.exportSnapshot();
        expect(exported['databaseSchemaVersion'], 14);
        final exportedEvents =
            (exported['calendarEvents'] as List).cast<Map<String, dynamic>>();
        expect(exportedEvents, hasLength(1));
        final ev = exportedEvents.single;
        expect(ev['notes'], 'Legacy description kept as notes');
        expect(ev['location'], 'Meskel Square');
        expect(ev['recurrence'], 'weekly');
        expect(ev['date'], '2026-12-18');
        expect(ev['dateIso'], '2026-12-18');
        expect(ev['endDate'], '2026-12-19');
        expect(ev['endDateIso'], '2026-12-19');
        expect(ev.containsKey('description'), isFalse);
        expect(ev.containsKey('linkedTaskId'), isFalse);

        // Invalid recurrence fails closed without overwriting existing data
        await expectLater(
          () => coordinator.importSnapshotDetailed(<String, dynamic>{
            'schemaVersion': 5,
            'snapshotFormatVersion': 2,
            'databaseSchemaVersion': 14,
            'accounts': const [],
            'transactions': const [],
            'calendarEvents': [
              {
                'id': 'evt-bad-rec',
                'title': 'Bad Recurrence',
                'date': '2026-12-20',
                'recurrence': 'quarterly',
              },
            ],
          }),
          throwsA(
            isA<BackupValidationException>().having(
              (e) => e.kind,
              'kind',
              BackupFailureKind.invalidPayload,
            ),
          ),
        );

        // Overlong location (> 500 chars) fails closed without overwriting existing data
        await expectLater(
          () => coordinator.importSnapshotDetailed(<String, dynamic>{
            'schemaVersion': 5,
            'snapshotFormatVersion': 2,
            'databaseSchemaVersion': 14,
            'accounts': const [],
            'transactions': const [],
            'calendarEvents': [
              {
                'id': 'evt-bad-loc',
                'title': 'Overlong Location',
                'date': '2026-12-20',
                'location': 'a' * 501,
              },
            ],
          }),
          throwsA(
            isA<BackupValidationException>().having(
              (e) => e.kind,
              'kind',
              BackupFailureKind.invalidPayload,
            ),
          ),
        );

        final surviving =
            await DriftCalendarRepository(db).getEventById('evt-import-1');
        expect(surviving, isNotNull);
        expect(surviving!.location, 'Meskel Square');
      },
    );

    test(
      '4. CalendarEvent defaults category to "personal" while preserving existing "general" records intact',
      () async {
        expect(SharedCalendarContracts.defaultCategory, 'personal');

        final defaulted = CalendarEventEntity.fromJson(<String, dynamic>{
          'id': 'evt-cat-default',
          'title': 'Default Category',
          'date': '2026-12-20',
        });
        expect(defaulted.category, 'personal');

        final preservedGeneral = CalendarEventEntity.fromJson(<String, dynamic>{
          'id': 'evt-cat-general',
          'title': 'Legacy General Category',
          'date': '2026-12-21',
          'category': 'general',
        });
        expect(preservedGeneral.category, 'general');

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final coordinator = DatabasePersistenceCoordinator(db);
        await coordinator.importSnapshotDetailed(<String, dynamic>{
          'schemaVersion': 5,
          'snapshotFormatVersion': 2,
          'databaseSchemaVersion': 14,
          'accounts': const [],
          'transactions': const [],
          'calendarEvents': [
            {
              'id': 'evt-omitted-cat',
              'title': 'Omitted Category',
              'date': '2026-12-22',
            },
            {
              'id': 'evt-existing-general',
              'title': 'Preserved General',
              'date': '2026-12-23',
              'category': 'general',
            },
          ],
        });

        final repo = DriftCalendarRepository(db);
        final omitted = await repo.getEventById('evt-omitted-cat');
        expect(omitted?.category, 'personal');
        expect(
          (await repo.getEventById('evt-existing-general'))?.category,
          'general',
        );
      },
    );
  });
}
