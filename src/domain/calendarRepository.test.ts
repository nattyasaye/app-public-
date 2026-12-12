import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {
  CANONICAL_CALENDAR_RECURRENCES,
  DAYWELL_CALENDAR_DEFAULT_CATEGORY,
  MAX_CALENDAR_EVENT_LOCATION_LENGTH,
  normalizeCalendarEventRecord,
  normalizeOptionalCalendarNotes,
} from './calendarContracts';
import { CANONICAL_CALENDAR_DEFAULT_CATEGORY } from './sharedFoundation';
import {
  DAYWELL_CALENDAR_EVENTS_STORAGE_KEY,
  WebCalendarRepository,
} from '../data/calendarRepository';
import { calendarService } from '../services/calendarService';
import { SharedStateBridge } from '../services/sharedStateBridge';

function withMockBrowserStorage(
  fn: (ctx: {
    store: Map<string, string>;
    dispatchedEvents: Array<{ type: string; detail: unknown }>;
  }) => void
): void {
  const store = new Map<string, string>();
  const dispatchedEvents: Array<{ type: string; detail: unknown }> = [];
  const prevWindow = (globalThis as any).window;
  const prevLocalStorage = (globalThis as any).localStorage;
  const prevCustomEvent = (globalThis as any).CustomEvent;

  class MockCustomEvent {
    type: string;
    detail: unknown;
    constructor(type: string, init?: { detail?: unknown }) {
      this.type = type;
      this.detail = init?.detail;
    }
  }

  (globalThis as any).localStorage = {
    getItem: (key: string) => (store.has(key) ? store.get(key)! : null),
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
    removeItem: (key: string) => {
      store.delete(key);
    },
    clear: () => {
      store.clear();
    },
  };
  (globalThis as any).CustomEvent = MockCustomEvent;
  (globalThis as any).window = {
    dispatchEvent: (ev: { type: string; detail: unknown }) => {
      dispatchedEvents.push({ type: ev.type, detail: ev.detail });
      return true;
    },
    CustomEvent: MockCustomEvent,
  };

  try {
    fn({ store, dispatchedEvents });
  } finally {
    (globalThis as any).window = prevWindow;
    (globalThis as any).localStorage = prevLocalStorage;
    (globalThis as any).CustomEvent = prevCustomEvent;
  }
}

describe('Calendar Stage 2A — Canonical Contract, Web Repository & Backup Alignment', () => {
  it('1. Normalizes canonical notes over legacy description, maps dateIso/endDateIso, preserves location/recurrence, and strips linkedTaskId', () => {
    assert.strictEqual(
      normalizeOptionalCalendarNotes('Canonical agenda', 'Legacy description'),
      'Canonical agenda'
    );
    assert.strictEqual(
      normalizeOptionalCalendarNotes('   ', 'Migrated legacy description'),
      'Migrated legacy description'
    );
    assert.strictEqual(normalizeOptionalCalendarNotes(undefined, '  '), undefined);

    const normalized = normalizeCalendarEventRecord(
      {
        id: 'evt-legacy-1',
        title: 'Sprint Planning',
        dateIso: '2026-12-01',
        endDateIso: '2026-12-02',
        startTime: '09:30',
        endTime: '11:00',
        isAllDay: false,
        category: 'work',
        colorHex: '#1B4D3E',
        hasReminder: true,
        description: 'Legacy Web agenda notes',
        location: ' Addis Ababa HQ ',
        recurrence: 'WEEKLY',
        linkedTaskId: 'task-deprecated-99',
        createdAt: '2026-11-28T08:00:00.000Z',
        updatedAt: '2026-11-28T09:00:00.000Z',
      },
      '2026-11-28T10:00:00.000Z'
    );

    assert.ok(normalized);
    assert.strictEqual(normalized.date, '2026-12-01');
    assert.strictEqual(normalized.endDate, '2026-12-02');
    assert.strictEqual(normalized.notes, 'Legacy Web agenda notes');
    assert.strictEqual(normalized.location, 'Addis Ababa HQ');
    assert.strictEqual(normalized.recurrence, 'weekly');
    assert.strictEqual(Object.prototype.hasOwnProperty.call(normalized, 'description'), false);
    assert.strictEqual(Object.prototype.hasOwnProperty.call(normalized, 'dateIso'), false);
    assert.strictEqual(Object.prototype.hasOwnProperty.call(normalized, 'endDateIso'), false);
    assert.strictEqual(Object.prototype.hasOwnProperty.call(normalized, 'linkedTaskId'), false);

    // Unknown recurrence falls back to undefined on normalization
    const unknownRecurrence = normalizeCalendarEventRecord({
      id: 'evt-bad-rec',
      title: 'Fallback Recurrence',
      date: '2026-12-03',
      isAllDay: true,
      category: 'personal',
      colorHex: '#1B4D3E',
      hasReminder: false,
      recurrence: 'biweekly',
    });
    assert.strictEqual(unknownRecurrence?.recurrence, undefined);
    assert.deepStrictEqual(
      [...CANONICAL_CALENDAR_RECURRENCES],
      ['none', 'daily', 'weekly', 'monthly', 'yearly']
    );
  });

  it('2. WebCalendarRepository handles CRUD, corrupt/non-array storage fail-safes, and canonical serialization without raw UI localStorage leaks', () => {
    withMockBrowserStorage(({ store }) => {
      const repo = new WebCalendarRepository();

      // Corrupt JSON and non-array payloads fail gracefully
      store.set(DAYWELL_CALENDAR_EVENTS_STORAGE_KEY, '{not-valid-json');
      assert.deepStrictEqual(repo.getEvents(), []);

      store.set(DAYWELL_CALENDAR_EVENTS_STORAGE_KEY, JSON.stringify({ id: 'wrong-shape' }));
      assert.deepStrictEqual(repo.getEvents(), []);

      // Legacy Web storage payload migrates transparently on read
      store.set(
        DAYWELL_CALENDAR_EVENTS_STORAGE_KEY,
        JSON.stringify([
          {
            id: 'evt-old-1',
            title: 'Legacy Stored Event',
            date: '2026-12-05',
            isAllDay: false,
            category: 'work',
            colorHex: '#1B4D3E',
            hasReminder: true,
            description: 'Stored under old Web key',
            location: 'Piassa',
            recurrence: 'monthly',
            linkedTaskId: 'task-old-1',
            createdAt: '2026-11-20T08:00:00.000Z',
          },
          {
            id: 'evt-old-1',
            title: 'Duplicate ID ignored',
            date: '2026-12-06',
          },
        ])
      );

      const loaded = repo.getEvents();
      assert.strictEqual(loaded.length, 1);
      assert.strictEqual(loaded[0].notes, 'Stored under old Web key');
      assert.strictEqual(loaded[0].location, 'Piassa');
      assert.strictEqual(loaded[0].recurrence, 'monthly');
      assert.strictEqual(Object.prototype.hasOwnProperty.call(loaded[0], 'description'), false);
      assert.strictEqual(Object.prototype.hasOwnProperty.call(loaded[0], 'linkedTaskId'), false);

      const created = repo.createEvent({
        id: 'evt-new-2',
        title: 'Board Review',
        date: '2026-12-10',
        endDate: '2026-12-11',
        startTime: '10:00',
        endTime: '12:00',
        isAllDay: false,
        category: 'work',
        colorHex: '#1B4D3E',
        hasReminder: false,
        notes: 'Prepare slides',
        location: 'Kazanchis',
        recurrence: 'yearly',
      });
      assert.strictEqual(created.id, 'evt-new-2');
      assert.strictEqual(repo.getEventById('evt-new-2')?.location, 'Kazanchis');

      const updated = repo.updateEvent({
        ...created,
        notes: 'Slides finalized',
        location: 'Bole Medhanialem',
      });
      assert.strictEqual(updated.notes, 'Slides finalized');
      assert.strictEqual(repo.getEventById('evt-new-2')?.location, 'Bole Medhanialem');

      const afterDelete = repo.deleteEvent('evt-old-1');
      assert.deepStrictEqual(
        afterDelete.map((ev) => ev.id),
        ['evt-new-2']
      );

      // Persisted JSON never stores deprecated description or linkedTaskId
      const rawPersisted = JSON.parse(store.get(DAYWELL_CALENDAR_EVENTS_STORAGE_KEY)!);
      assert.strictEqual(rawPersisted.length, 1);
      assert.strictEqual(rawPersisted[0].notes, 'Slides finalized');
      assert.strictEqual(Object.prototype.hasOwnProperty.call(rawPersisted[0], 'description'), false);
      assert.strictEqual(Object.prototype.hasOwnProperty.call(rawPersisted[0], 'linkedTaskId'), false);
    });
  });

  it('3. calendarService dispatches sync events and UI modules no longer touch raw daywell_calendar_events storage', () => {
    withMockBrowserStorage(({ dispatchedEvents }) => {
      const created = calendarService.createEvent({
        id: 'evt-svc-1',
        title: 'Doctor Visit',
        date: '2026-12-12',
        isAllDay: true,
        category: 'health',
        colorHex: '#15803D',
        hasReminder: true,
        notes: 'Annual checkup',
        location: 'St. Paul Clinic',
        recurrence: 'none',
      });
      assert.strictEqual(created.id, 'evt-svc-1');
      assert.strictEqual(dispatchedEvents.length, 1);
      assert.strictEqual(dispatchedEvents[0].type, SharedStateBridge.SYNC_EVENT_NAME);

      calendarService.updateEvent({ ...created, location: 'Black Lion Hospital' });
      assert.strictEqual(dispatchedEvents.length, 2);

      calendarService.deleteEvent('evt-svc-1');
      assert.strictEqual(dispatchedEvents.length, 3);
      assert.deepStrictEqual(calendarService.loadEvents(), []);
    });

    const repoRoot = process.cwd();
    for (const uiFile of [
      'src/components/DaywellCalendarModule.tsx',
      'src/App.tsx',
      'src/components/DaywellNotesModule.tsx',
      'src/components/DaywellTasksModule.tsx',
    ]) {
      const source = fs.readFileSync(path.join(repoRoot, uiFile), 'utf8');
      assert.strictEqual(
        source.includes('daywell_calendar_events'),
        false,
        `${uiFile} must route Calendar persistence through calendarService/calendarRepository instead of raw localStorage key`
      );
    }
  });

  it('4. SharedStateBridge validates Calendar location bounds & recurrence enums fail-closed while upgrading legacy backups cleanly', () => {
    withMockBrowserStorage(({ store }) => {
      const baselineRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 14,
          accounts: [],
          transactions: [],
          calendarEvents: [
            {
              id: 'evt-baseline',
              title: 'Existing Event',
              date: '2026-12-01',
              isAllDay: true,
              category: 'personal',
              colorHex: '#1B4D3E',
              hasReminder: false,
              notes: 'Keep me',
              location: 'Addis',
              recurrence: 'daily',
              createdAt: '2026-11-28T08:00:00.000Z',
              updatedAt: '2026-11-28T08:00:00.000Z',
            },
          ],
        })
      );
      assert.strictEqual(baselineRes.success, true, baselineRes.error);
      const snapshotBefore = new Map(store);

      // Invalid recurrence must fail closed without mutating storage
      const badRecurrenceRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 14,
          accounts: [],
          transactions: [],
          calendarEvents: [
            {
              id: 'evt-bad-rec',
              title: 'Invalid Recurrence',
              date: '2026-12-02',
              recurrence: 'every_decade',
            },
          ],
        })
      );
      assert.strictEqual(badRecurrenceRes.success, false);
      assert.strictEqual(badRecurrenceRes.errorKind, 'invalid_payload');
      assert.deepStrictEqual([...store.entries()], [...snapshotBefore.entries()]);

      // Overlong location (> 500 chars) must fail closed without mutating storage
      const badLocationRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 14,
          accounts: [],
          transactions: [],
          calendarEvents: [
            {
              id: 'evt-bad-loc',
              title: 'Too Long Location',
              date: '2026-12-02',
              location: 'x'.repeat(MAX_CALENDAR_EVENT_LOCATION_LENGTH + 1),
            },
          ],
        })
      );
      assert.strictEqual(badLocationRes.success, false);
      assert.strictEqual(badLocationRes.errorKind, 'invalid_payload');
      assert.deepStrictEqual([...store.entries()], [...snapshotBefore.entries()]);

      // Older backup with legacy description, dateIso/endDateIso, and deprecated linkedTaskId imports cleanly
      const legacyImportRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 13,
          accounts: [],
          transactions: [],
          calendarEvents: [
            {
              id: 'evt-v13-legacy',
              title: 'Legacy Calendar Item',
              dateIso: '2026-12-15',
              endDateIso: '2026-12-16',
              description: 'From pre-v14 Web backup',
              location: 'Meskel Square',
              recurrence: 'weekly',
              linkedTaskId: 'task-999',
              createdAt: '2026-11-28T08:00:00.000Z',
            },
          ],
        })
      );
      assert.strictEqual(legacyImportRes.success, true, legacyImportRes.error);
      const exported = JSON.parse(SharedStateBridge.exportToAndroidJson());
      assert.strictEqual(exported.databaseSchemaVersion, 18);
      assert.strictEqual(exported.calendarEvents.length, 1);
      assert.strictEqual(exported.calendarEvents[0].date, '2026-12-15');
      assert.strictEqual(exported.calendarEvents[0].endDate, '2026-12-16');
      assert.strictEqual(exported.calendarEvents[0].notes, 'From pre-v14 Web backup');
      assert.strictEqual(exported.calendarEvents[0].location, 'Meskel Square');
      assert.strictEqual(exported.calendarEvents[0].recurrence, 'weekly');
      assert.strictEqual(
        Object.prototype.hasOwnProperty.call(exported.calendarEvents[0], 'description'),
        false
      );
      assert.strictEqual(
        Object.prototype.hasOwnProperty.call(exported.calendarEvents[0], 'linkedTaskId'),
        false
      );
    });
  });

  it('5. Aligns default Calendar category to "personal" while preserving existing "general" events intact', () => {
    const schemaContracts = JSON.parse(
      fs.readFileSync(
        path.join(process.cwd(), 'shared_foundation', 'schema_contracts.json'),
        'utf8'
      )
    );
    assert.strictEqual(
      schemaContracts.entities.CalendarEvent.fields.category.default,
      'personal'
    );
    assert.strictEqual(CANONICAL_CALENDAR_DEFAULT_CATEGORY, 'personal');
    assert.strictEqual(DAYWELL_CALENDAR_DEFAULT_CATEGORY, 'personal');

    const defaulted = normalizeCalendarEventRecord({
      id: 'evt-default-cat',
      title: 'Default Category Event',
      date: '2026-12-20',
    });
    assert.strictEqual(defaulted?.category, 'personal');

    const legacyGeneral = normalizeCalendarEventRecord({
      id: 'evt-legacy-general',
      title: 'Existing General Event',
      date: '2026-12-21',
      category: 'general',
    });
    assert.strictEqual(legacyGeneral?.category, 'general');

    withMockBrowserStorage(() => {
      const repo = new WebCalendarRepository();
      repo.createEvent({
        id: 'evt-legacy-general-stored',
        title: 'Existing General Event',
        date: '2026-12-21',
        isAllDay: true,
        category: 'general',
        colorHex: '#1B4D3E',
        hasReminder: false,
      });
      assert.strictEqual(
        repo.getEventById('evt-legacy-general-stored')?.category,
        'general'
      );

      const bridgeImport = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 14,
          accounts: [],
          transactions: [],
          calendarEvents: [
            {
              id: 'evt-omitted-cat',
              title: 'Omitted Category',
              date: '2026-12-22',
            },
            {
              id: 'evt-existing-general',
              title: 'Preserved General',
              date: '2026-12-23',
              category: 'general',
            },
          ],
        })
      );
      assert.strictEqual(bridgeImport.success, true, bridgeImport.error);
      const exported = JSON.parse(SharedStateBridge.exportToAndroidJson());
      const byId = new Map<string, any>(
        exported.calendarEvents.map((e: any) => [e.id, e])
      );
      assert.strictEqual(byId.get('evt-omitted-cat')?.category, 'personal');
      assert.strictEqual(byId.get('evt-existing-general')?.category, 'general');
    });
  });
});
