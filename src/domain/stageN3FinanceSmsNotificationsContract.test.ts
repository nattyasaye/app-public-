import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {
  createDefaultNotificationPreferences,
  DEFAULT_FINANCE_REMINDER_TIME,
  FINANCE_REMINDER_TIMEZONE,
} from './notifications';

const ROOT = process.cwd();

function readRepoFile(relPath: string): string {
  return fs.readFileSync(path.join(ROOT, relPath), 'utf8');
}

describe('Stage N3 — Finance Daily Reminder & SMS Draft Notification Contracts', () => {
  it('1. Web Preview retains canonical 20:00 Africa/Addis_Ababa preference defaults and distinguishes synced config from Android delivery', () => {
    const prefs = createDefaultNotificationPreferences();
    assert.equal(DEFAULT_FINANCE_REMINDER_TIME, '20:00');
    assert.equal(FINANCE_REMINDER_TIMEZONE, 'Africa/Addis_Ababa');
    assert.equal(prefs.financeReminderTime, '20:00');
    assert.equal(prefs.financeReminderTimeZone, 'Africa/Addis_Ababa');
    assert.equal(prefs.financeEnabled, true);
    assert.equal(prefs.smsDraftsEnabled, true);

    const appTsx = readRepoFile('src/App.tsx');
    assert.ok(
      appTsx.includes('Synced preference; delivered on Android'),
      'Web Preview must clearly distinguish Finance reminder configuration from Android delivery'
    );
  });

  it('2. Flutter FinanceNotificationEngine stays layer-pure with zero Flutter/Drift/plugin imports', () => {
    const engine = readRepoFile(
      'flutter_app/lib/domain/finance/finance_notification_engine.dart'
    );
    assert.equal(engine.includes("package:flutter/"), false);
    assert.equal(engine.includes("package:drift/"), false);
    assert.equal(engine.includes("flutter_local_notifications"), false);
    assert.ok(engine.includes("dailyReminderKeyPrefix = 'fin-daily-close-'"));
    assert.ok(engine.includes("dailyReminderPayload = 'finance:daily_close'"));
    assert.ok(engine.includes("smsDraftAlertKey = 'sms-draft-review-summary'"));
    assert.ok(engine.includes("smsDraftAlertPayload = 'sms_drafts'"));
    assert.ok(
      engine.includes("notifiedDraftMarkersSettingsKey =\n      'device_sms_notified_draft_ids_v1'"),
      'Notified draft marker key must use device_ prefix for backup exclusion'
    );
    assert.ok(engine.includes('closed_with_transactions'));
    assert.ok(engine.includes('closed_no_transactions'));
    assert.ok(engine.includes("'closed'"));
  });

  it('3. SMS draft alert copy is privacy-safe and never interpolates sensitive draft fields', () => {
    const engine = readRepoFile(
      'flutter_app/lib/domain/finance/finance_notification_engine.dart'
    );
    assert.ok(engine.includes('A new Finance SMS draft is ready for review.'));
    assert.ok(engine.includes('new Finance SMS drafts are ready for review.'));
    assert.equal(engine.includes('rawSmsText'), false);
    assert.equal(engine.includes('counterpartyName'), false);
    assert.equal(engine.includes('accountHint'), false);
    assert.equal(engine.includes('totalAmountCents'), false);
    assert.equal(engine.includes('reportedBalanceCents'), false);
  });

  it('4. Foreground and headless SMS persistence paths, close observer, and tap routing are wired end-to-end', () => {
    const financeController = readRepoFile(
      'flutter_app/lib/application/finance/finance_controller.dart'
    );
    assert.ok(financeController.includes('_onSmsDraftsPersisted'));
    assert.ok(
      (financeController.match(/_onSmsDraftsPersisted\(committed\.batch\.importedDrafts\)/g) ?? []).length === 2,
      'Both incoming SMS_RECEIVED and inbox scan paths must notify only after repository commit'
    );

    const appState = readRepoFile('flutter_app/lib/ui/app_state.dart');
    assert.ok(appState.includes('Future<void> syncFinanceDailyReminder('));
    assert.ok(appState.includes('Future<bool> notifyPersistedSmsDrafts('));
    assert.ok(appState.includes('_dispatchHeadlessSmsDraftNotifications('));
    assert.ok(appState.includes('_onDailyRhythmStateChanged'));
    assert.ok(appState.includes('cancelStaleFinanceDailyReminders'));

    const mainDart = readRepoFile('flutter_app/lib/main.dart');
    assert.ok(mainDart.includes('syncFinanceDailyReminder()'));
    assert.ok(mainDart.includes("route.targetId == 'daily_close'"));
    assert.ok(mainDart.includes('requestedSmsDraftsNonce'));

    const financeView = readRepoFile(
      'flutter_app/lib/ui/screens/finance_view.dart'
    );
    assert.ok(financeView.includes('FinanceDestination.smsDrafts'));
    assert.ok(financeView.includes('FinanceWorkspaceContentHost'));
    assert.ok(financeView.includes('requestedSmsDraftsNonce'));
  });
});
