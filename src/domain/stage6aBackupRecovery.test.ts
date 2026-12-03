import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { SharedStateBridge } from '../services/sharedStateBridge';

function withMockBrowserStorage(
  fn: (
    store: Map<string, string>,
    dispatchedEvents: Array<{ type: string; detail: unknown }>
  ) => void
): void {
  const store = new Map<string, string>();
  const dispatchedEvents: Array<{ type: string; detail: unknown }> = [];
  const prevWindow = (globalThis as any).window;
  const prevLocalStorage = (globalThis as any).localStorage;
  const mockStorage = {
    getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
    setItem: (k: string, v: string) => void store.set(k, String(v)),
    removeItem: (k: string) => void store.delete(k),
    clear: () => void store.clear(),
  };

  (globalThis as any).localStorage = mockStorage;
  (globalThis as any).window = {
    dispatchEvent: (evt: { type: string; detail?: unknown }) => {
      dispatchedEvents.push({ type: evt.type, detail: evt.detail });
      return true;
    },
    CustomEvent: class CustomEvent {
      type: string;
      detail: unknown;
      constructor(type: string, init?: { detail?: unknown }) {
        this.type = type;
        this.detail = init?.detail;
      }
    },
  };

  try {
    fn(store, dispatchedEvents);
  } finally {
    (globalThis as any).window = prevWindow;
    (globalThis as any).localStorage = prevLocalStorage;
  }
}

describe('Stage 6A — Backup, Settings & Recovery UI Simplification Contracts', () => {
  it('1. SharedStateBridge.inspectSnapshotPreview summarizes a valid canonical backup without mutating localStorage', () => {
    withMockBrowserStorage((store) => {
      // Seed canonical records and export a genuine Web/Android snapshot
      store.set(
        'daywell_tasks',
        JSON.stringify([
          {
            id: 'bk-t1',
            title: 'Backup Task 1',
            status: 'not_started',
            priority: 'high',
            createdAt: '2026-12-01T08:00:00.000Z',
            updatedAt: '2026-12-01T08:00:00.000Z',
          },
          {
            id: 'bk-t2',
            title: 'Backup Task 2',
            status: 'completed',
            priority: 'low',
            createdAt: '2026-12-01T08:00:00.000Z',
            updatedAt: '2026-12-01T08:00:00.000Z',
          },
        ])
      );
      store.set(
        'daywell_projects',
        JSON.stringify([
          {
            id: 'bk-p1',
            title: 'Backup Project',
            status: 'active',
            createdAt: '2026-12-01T08:00:00.000Z',
            updatedAt: '2026-12-01T08:00:00.000Z',
          },
        ])
      );
      store.set(
        'daywell_notes',
        JSON.stringify([
          {
            id: 'bk-n1',
            title: 'Backup Note',
            content: 'Hello',
            notebook: 'Personal',
            tags: [],
            isPinned: false,
            isArchived: false,
            createdAt: '2026-12-01T08:00:00.000Z',
            updatedAt: '2026-12-01T08:00:00.000Z',
          },
        ])
      );
      const exportedRaw = JSON.parse(SharedStateBridge.exportToAndroidJson());
      exportedRaw.appVersion = '1.0.2+3';
      exportedRaw.exportedAt = '2026-12-01T10:15:00.000Z';
      const candidatePayload = JSON.stringify(exportedRaw);

      // Replace active store with a completely different existing state
      store.clear();
      store.set('daywell_user_profile', JSON.stringify({ name: 'Existing User', completed: true }));
      store.set(
        'daywell_tasks',
        JSON.stringify([
          {
            id: 'existing-task',
            title: 'Keep existing until confirmed',
            status: 'not_started',
            priority: 'medium',
            createdAt: '2026-11-20T09:00:00.000Z',
            updatedAt: '2026-11-20T09:00:00.000Z',
          },
        ])
      );

      const preview = SharedStateBridge.inspectSnapshotPreview(candidatePayload);
      assert.strictEqual(preview.valid, true, preview.error);
      assert.ok(preview.summary);
      assert.strictEqual(preview.summary.schemaVersion, 5);
      assert.strictEqual(preview.summary.snapshotFormatVersion, 2);
      assert.strictEqual(preview.summary.appVersion, '1.0.2+3');
      assert.strictEqual(preview.summary.exportedAt, '2026-12-01T10:15:00.000Z');
      assert.strictEqual(preview.summary.isFinanceOnly, false);
      assert.strictEqual(preview.summary.counts.tasks, 2);
      assert.strictEqual(preview.summary.counts.projects, 1);
      assert.strictEqual(preview.summary.counts.notes, 1);
      assert.strictEqual(preview.summary.counts.calendarEvents, 0);

      // Verify existing storage was NOT mutated during preview inspection
      const savedTasks = JSON.parse(store.get('daywell_tasks') ?? '[]');
      assert.strictEqual(savedTasks.length, 1);
      assert.strictEqual(savedTasks[0].id, 'existing-task');

      // Now confirm restore succeeds
      const restored = SharedStateBridge.importFromAndroidJson(candidatePayload);
      assert.strictEqual(restored.success, true, restored.error);
      const replacedTasks = JSON.parse(store.get('daywell_tasks') ?? '[]');
      assert.strictEqual(replacedTasks.length, 2);
      assert.strictEqual(replacedTasks[0].id, 'bk-t1');
    });
  });

  it('2. SharedStateBridge.inspectSnapshotPreview detects financeOnly snapshots and fails closed on invalid or future schemas without mutating localStorage', () => {
    withMockBrowserStorage((store) => {
      store.set('daywell_tasks', JSON.stringify([{ id: 'keep-me', title: 'Stay safe' }]));

      const financeOnlyPreview = SharedStateBridge.inspectSnapshotPreview(
        JSON.stringify({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          financeOnly: true,
          accounts: [],
          journalEntries: [],
          transactions: [],
          postings: [],
        })
      );
      assert.strictEqual(financeOnlyPreview.valid, true, financeOnlyPreview.error);
      assert.strictEqual(financeOnlyPreview.summary?.isFinanceOnly, true);

      const badJsonPreview = SharedStateBridge.inspectSnapshotPreview('{not-valid-json');
      assert.strictEqual(badJsonPreview.valid, false);
      assert.strictEqual(badJsonPreview.errorKind, 'invalid_payload');

      const futureSchemaPreview = SharedStateBridge.inspectSnapshotPreview(
        JSON.stringify({
          schemaVersion: 99,
          snapshotFormatVersion: 2,
          tasks: [],
        })
      );
      assert.strictEqual(futureSchemaPreview.valid, false);
      assert.strictEqual(futureSchemaPreview.errorKind, 'unsupported_future_schema');

      const tasksAfter = JSON.parse(store.get('daywell_tasks') ?? '[]');
      assert.strictEqual(tasksAfter.length, 1);
      assert.strictEqual(tasksAfter[0].id, 'keep-me');
    });
  });

  it('3. Flutter BackupView and MoreView use canonical theme tokens with zero raw Colors.* or Color(0x...) literals', () => {
    const repoRoot = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..', '..');
    const backupView = fs.readFileSync(
      path.join(repoRoot, 'flutter_app', 'lib', 'ui', 'screens', 'backup_view.dart'),
      'utf8'
    );
    const moreView = fs.readFileSync(
      path.join(repoRoot, 'flutter_app', 'lib', 'ui', 'screens', 'more_view.dart'),
      'utf8'
    );
    assert.strictEqual(/\bColors\./.test(backupView), false, 'BackupView must have zero Colors.* literals');
    assert.strictEqual(/Color\(\s*0x/.test(backupView), false, 'BackupView must have zero raw Color(0x...) literals');
    assert.strictEqual(/\bColors\./.test(moreView), false, 'MoreView must have zero Colors.* literals');
    assert.strictEqual(/Color\(\s*0x/.test(moreView), false, 'MoreView must have zero raw Color(0x...) literals');
    assert.ok(backupView.includes('Cross-device JSON exchange & technical details'));
    assert.ok(backupView.includes('Valid .daywell backup detected'));
  });

  it('4. Stage 6A.3 keeps distinct per-module Recovery & Archive deep-links, Settings organization, and confirmation-guarded Web starter setup across Web and Flutter', () => {
    const repoRoot = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..', '..');
    const webApp = fs.readFileSync(path.join(repoRoot, 'src', 'App.tsx'), 'utf8');
    const webProjects = fs.readFileSync(
      path.join(repoRoot, 'src', 'components', 'projects', 'ProjectsWorkspaceView.tsx'),
      'utf8'
    );
    const webFinanceTx = fs.readFileSync(
      path.join(repoRoot, 'src', 'components', 'finance', 'FinanceTransactionsTab.tsx'),
      'utf8'
    );
    const flutterMore = fs.readFileSync(
      path.join(repoRoot, 'flutter_app', 'lib', 'ui', 'screens', 'more_view.dart'),
      'utf8'
    );
    const flutterProjects = fs.readFileSync(
      path.join(repoRoot, 'flutter_app', 'lib', 'ui', 'screens', 'projects', 'projects_workspace_tab.dart'),
      'utf8'
    );
    const flutterFinanceTx = fs.readFileSync(
      path.join(repoRoot, 'flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_transactions_tab.dart'),
      'utf8'
    );

    // Distinct 4-module recovery surfaces on both platforms
    const webAppNormalized = webApp.replace(/&amp;/g, '&');
    for (const label of [
      'Notes Trash',
      'Archived Tasks',
      'Archived Projects',
      'Voided Finance Entries',
      'Finance & SMS settings',
    ]) {
      assert.ok(webAppNormalized.includes(label), `Web App.tsx missing "${label}"`);
      assert.ok(flutterMore.includes(label), `Flutter more_view.dart missing "${label}"`);
    }

    // Web About & Starter Setup behind disclosure + confirmation dialog
    assert.ok(webApp.includes('showWebAboutDetails'));
    assert.ok(webApp.includes('isConfirmRerunSetupOpen'));
    assert.ok(webApp.includes('Run Starter Setup'));

    // Deep-link wiring in Projects & Finance Transactions on both platforms
    assert.ok(webProjects.includes('requestedFilter'));
    assert.ok(flutterProjects.includes('requestedFilter'));
    assert.ok(webFinanceTx.includes('requestedShowVoidedNonce'));
    assert.ok(flutterFinanceTx.includes('requestedShowVoidedNonce'));
  });
});
