import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  buildDailyRhythmDashboardOverview,
  buildDailyRhythmTaskReviewSnapshot,
  inspectDailyRhythmFinanceDay,
} from './dailyRhythmWorkflows';
import {
  createEmptyDailyRhythmDay,
  DailyRhythmDayRecord,
  evaluateDailyRhythmTimeline,
} from './dailyRhythm';
import { DailyRhythmDashboardCard } from '../components/daily-rhythm/DailyRhythmDashboardCard';

const REPO_ROOT = process.cwd();
const FIXED_TODAY = '2026-04-10';

function shiftIso(baseIso: string, deltaDays: number): string {
  const [y, m, d] = baseIso.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + deltaDays));
  const yy = dt.getUTCFullYear();
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  return `${yy}-${mm}-${dd}`;
}

function makeQualifyingDay(dateIso: string): DailyRhythmDayRecord {
  return {
    ...createEmptyDailyRhythmDay(dateIso),
    bibleStudyDone: true,
    bibleStudyCompletedAt: `${dateIso}T06:00:00.000Z`,
    prayerDone: true,
    prayerCompletedAt: `${dateIso}T06:15:00.000Z`,
    taskReviewConfirmed: true,
    taskReviewedAt: `${dateIso}T18:00:00.000Z`,
    financeCloseStatus: 'closed_with_transactions',
    financeClosedAt: `${dateIso}T19:00:00.000Z`,
    updatedAt: `${dateIso}T19:00:00.000Z`,
  };
}

function buildOverviewForDays(days: DailyRhythmDayRecord[]) {
  const timelineSummary = evaluateDailyRhythmTimeline(days, {
    todayIso: FIXED_TODAY,
  });
  const taskSnapshot = buildDailyRhythmTaskReviewSnapshot({
    tasks: [],
    dailyPlanningEntries: [],
    targetDateIso: FIXED_TODAY,
    todayIso: FIXED_TODAY,
  });
  const financeSummary = inspectDailyRhythmFinanceDay({
    entries: [],
    targetDateIso: FIXED_TODAY,
    todayIso: FIXED_TODAY,
  });
  return buildDailyRhythmDashboardOverview({
    timelineSummary,
    taskSnapshot,
    financeSummary,
  });
}

describe('STAGE 2 UI REDESIGN: TODAY, DAILY RHYTHM & QUICK CAPTURE', () => {
  it('1. DailyRhythmDashboardCard renders unified check-in list with clear pending/done states and preserves streak & freeze indicators', () => {
    const days: DailyRhythmDayRecord[] = [];
    for (let offset = -16; offset <= -2; offset += 1) {
      days.push(makeQualifyingDay(shiftIso(FIXED_TODAY, offset)));
    }
    const todayPartial: DailyRhythmDayRecord = {
      ...createEmptyDailyRhythmDay(FIXED_TODAY),
      bibleStudyDone: true,
      bibleStudyCompletedAt: `${FIXED_TODAY}T06:00:00.000Z`,
      prayerDone: false,
      financeCloseStatus: 'closed_no_transactions',
      financeClosedAt: `${FIXED_TODAY}T19:00:00.000Z`,
      updatedAt: `${FIXED_TODAY}T19:00:00.000Z`,
    };
    const overview = buildOverviewForDays([...days, todayPartial]);

    const html = renderToStaticMarkup(
      React.createElement(DailyRhythmDashboardCard, {
        overview,
        onCompleteFaithStep: () => {},
        onOpenFaith: () => {},
        onOpenTasksReview: () => {},
        onOpenFinanceReview: () => {},
        onOpenCalendarHistory: () => {},
      })
    );

    // Unified check-in responsibilities + explicit statuses
    assert.match(html, /Faith/);
    assert.match(html, /1\/2/);
    assert.match(html, /Bible study:/);
    assert.match(html, /Prayer:/);
    assert.match(html, />Tasks</);
    assert.match(html, /Needs daily review/);
    assert.match(html, />Finance</);
    assert.match(html, /Confirmed no transactions/);

    // Compact streak & freeze summary with collapsed secondary details by default
    assert.match(html, /Streak:/);
    assert.match(html, /Freezes:/);
    assert.match(html, /Streak details/);
    assert.match(html, /How streak freezes work/);
    assert.match(html, /Provisional freeze protecting/);
  });

  it('2. DailyRhythmDashboardCard surfaces Finance needs_reconfirmation and 3/3 qualified state clearly', () => {
    const reconfirmDay: DailyRhythmDayRecord = {
      ...makeQualifyingDay(FIXED_TODAY),
      financeCloseStatus: 'needs_reconfirmation',
    };
    const reconfirmOverview = buildOverviewForDays([reconfirmDay]);
    const reconfirmHtml = renderToStaticMarkup(
      React.createElement(DailyRhythmDashboardCard, {
        overview: reconfirmOverview,
        onCompleteFaithStep: () => {},
        onOpenFaith: () => {},
        onOpenTasksReview: () => {},
        onOpenFinanceReview: () => {},
        onOpenCalendarHistory: () => {},
      })
    );
    assert.match(reconfirmHtml, /Needs reconfirmation/);

    const qualifiedOverview = buildOverviewForDays([
      makeQualifyingDay(FIXED_TODAY),
    ]);
    const qualifiedHtml = renderToStaticMarkup(
      React.createElement(DailyRhythmDashboardCard, {
        overview: qualifiedOverview,
        onCompleteFaithStep: () => {},
        onOpenFaith: () => {},
        onOpenTasksReview: () => {},
        onOpenFinanceReview: () => {},
        onOpenCalendarHistory: () => {},
      })
    );
    assert.match(qualifiedHtml, /Today is steady and qualified/);
    assert.match(qualifiedHtml, /2\/2/);
  });

  it('3. Web App.tsx Today & Quick Capture satisfy Stage 2 UX rules cleanly', () => {
    const appSrc = fs.readFileSync(path.join(REPO_ROOT, 'src', 'App.tsx'), 'utf8');

    // Removed redundant Today navigation grid, filler tagline, and sample-text overwrite bug
    assert.strictEqual(appSrc.includes('450 ETB groceries'), false);
    assert.strictEqual(appSrc.includes('A little focus. A little more room.'), false);
    assert.strictEqual(appSrc.includes('Dual view'), false);

    // Quick Capture is input-first and defaults to Inbox triage ('general')
    assert.match(appSrc, /useState<\s*'general'\s*\|\s*'task'/);
    const inputIdx = appSrc.indexOf('id="quick-capture-input"');
    const destIdx = appSrc.indexOf('Destination (optional');
    assert.ok(inputIdx > 0 && destIdx > inputIdx, 'Input field must precede optional destination selector');
    assert.ok(appSrc.includes('inboxService.captureQuickThought'));
    assert.ok(appSrc.includes('Save to Notes'));
    assert.ok(appSrc.includes('Record Expense'));
    assert.ok(appSrc.includes('Add Reminder'));
    assert.ok(appSrc.includes('Save to Inbox'));

    // Today keeps My Day strictly separate from Daily Rhythm and folds Safe Harbor detail breakdown
    assert.ok(appSrc.includes("Today&apos;s Plan (My Day)"));
    assert.ok(appSrc.includes('<DailyRhythmDashboardCard'));
    assert.ok(appSrc.includes('showTodayFinanceDetails'));
  });

  it('4. Flutter Today, Daily Rhythm & Quick Capture satisfy Stage 2 UX & canonical theme parity', () => {
    const qcSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'widgets', 'quick_capture_dialog.dart'),
      'utf8'
    );
    const dashSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'screens', 'dashboard_view.dart'),
      'utf8'
    );
    const rhythmSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'widgets', 'daily_rhythm_dashboard_widgets.dart'),
      'utf8'
    );

    // Quick Capture: default 'general', input before destination, zero raw colors
    assert.match(qcSrc, /String _category = 'general';/);
    const tfIdx = qcSrc.indexOf('TextField(');
    const destIdx = qcSrc.indexOf("'Destination (optional)'");
    assert.ok(tfIdx > 0 && destIdx > tfIdx, 'Flutter QuickCaptureDialog must place TextField before optional destination chips');
    assert.strictEqual(/Color\(\s*0x/i.test(qcSrc), false);

    // Today Dashboard: redundant quick navigation strip removed, Safe Harbor details collapsible
    assert.strictEqual(dashSrc.includes('_DashboardQuickNavigationStrip'), false);
    assert.strictEqual(dashSrc.includes('Capture <3s'), false);
    assert.ok(dashSrc.includes('DashboardDailyRhythmSection'));
    assert.ok(dashSrc.includes('DashboardTasksSection'));
    assert.ok(dashSrc.includes('DashboardCalendarSection'));
    assert.ok(dashSrc.includes('DashboardInboxSection'));
    assert.ok(dashSrc.includes('DashboardFinanceSection'));
    assert.ok(dashSrc.includes('DashboardProjectProgressSection'));
    assert.ok(dashSrc.includes('DashboardNotesSection'));
    assert.ok(dashSrc.includes('_showBreakdown'));

    // Daily Rhythm widgets: zero raw colors, unified checklist, freeze rules toggleable
    assert.strictEqual(/Color\(\s*0x/i.test(rhythmSrc), false);
    assert.ok(rhythmSrc.includes('How streak freezes work'));
    assert.ok(rhythmSrc.includes('Provisional freeze active'));
    assert.ok(rhythmSrc.includes('Streak details'));
  });
});
