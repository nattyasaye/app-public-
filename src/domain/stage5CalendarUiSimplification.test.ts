import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { DaywellCalendarModule } from '../components/DaywellCalendarModule';
import { DailyRhythmCalendarDetailCard } from '../components/daily-rhythm/DailyRhythmCalendarDetailCard';
import {
  DailyRhythmCalendarDayInspection,
  describeDailyRhythmCalendarDay,
} from '../domain/dailyRhythmWorkflows';
import { evaluateDailyRhythmTimeline } from '../domain/dailyRhythm';

const REPO_ROOT = process.cwd();

function readRepoFile(relPath: string): string {
  return fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
}

describe('STAGE 5A — CALENDAR UI SIMPLIFICATION', () => {
  it('1. Web DaywellCalendarModule renders a single compact header without stacked hero/jump card chrome', () => {
    const html = renderToStaticMarkup(
      React.createElement(DaywellCalendarModule, {
        tasks: [
          {
            id: 't-1',
            title: 'Morning Focus Task',
            completed: false,
            scheduledDate: new Date().toISOString().slice(0, 10),
          },
        ],
      })
    );

    assert.equal(html.includes('Dual Ethiopian-Gregorian Calendar'), false);
    assert.equal(html.includes('Month &amp; Year Jump'), false);
    assert.ok(html.includes('Selected:'));
    assert.ok(html.includes('Schedule for'));
    assert.ok(html.includes('Gregorian'));
    assert.ok(html.includes('Ethiopian'));
    assert.ok(html.includes('Daily Rhythm History'));
    assert.ok(html.indexOf('Schedule for') < html.indexOf('Daily Rhythm History'));
  });

  it('2. Places Selected Day Schedule before Daily Rhythm details across Month, Week, and Day views on Web and Flutter', () => {
    const webSrc = readRepoFile('src/components/DaywellCalendarModule.tsx');
    const flutterSrc = readRepoFile('flutter_app/lib/ui/screens/calendar_view.dart');

    // Web Week view: Selected Day Schedule appears before DailyRhythmCalendarDetailCard
    const webWeekStart = webSrc.indexOf("viewMode === 'week'");
    const webMonthDayStart = webSrc.indexOf("(viewMode === 'month' || viewMode === 'day')");
    assert.ok(webWeekStart >= 0 && webMonthDayStart > webWeekStart);
    const webWeekSlice = webSrc.slice(webWeekStart, webMonthDayStart);
    assert.ok(
      webWeekSlice.indexOf('Selected Day ·') <
        webWeekSlice.indexOf('<DailyRhythmCalendarDetailCard')
    );

    // Web Month & Day shared schedule section renders Schedule before DailyRhythmCalendarDetailCard
    const webAgendaStart = webSrc.indexOf("{viewMode === 'agenda' && (");
    assert.ok(webAgendaStart > webMonthDayStart);
    const webMonthDaySlice = webSrc.slice(webMonthDayStart, webAgendaStart);
    assert.ok(
      webMonthDaySlice.indexOf('Schedule for ') <
        webMonthDaySlice.indexOf('<DailyRhythmCalendarDetailCard')
    );

    // Flutter CalendarView: Schedule sections precede DailyRhythmCalendarDetailCard
    assert.ok(
      flutterSrc.indexOf("'Schedule for ") <
        flutterSrc.lastIndexOf('DailyRhythmCalendarDetailCard')
    );
    const flutterWeekIdx = flutterSrc.indexOf('Widget _buildWeekViewSection(');
    const flutterWeekEndIdx = flutterSrc.indexOf('Widget _buildCompactWeekEventRow(');
    assert.ok(flutterWeekIdx >= 0 && flutterWeekEndIdx > flutterWeekIdx);
    const flutterWeekSlice = flutterSrc.slice(flutterWeekIdx, flutterWeekEndIdx);
    assert.ok(
      flutterWeekSlice.indexOf('Selected Day ·') <
        flutterWeekSlice.indexOf('DailyRhythmCalendarDetailCard')
    );
  });

  it('3. Progressive disclosure More details toggle gates optional Event Modal fields while preserving reminder & edit access', () => {
    const webSrc = readRepoFile('src/components/DaywellCalendarModule.tsx');
    const flutterSrc = readRepoFile('flutter_app/lib/ui/screens/calendar_view.dart');

    assert.ok(webSrc.includes('showEventMoreDetails'));
    assert.ok(webSrc.includes('More details'));
    assert.ok(webSrc.includes('formErrors.endDate'));
    assert.ok(webSrc.includes('(event.notes && event.notes.trim())'));
    assert.ok(webSrc.includes('(event.endDate && event.endDate.trim())'));

    assert.ok(flutterSrc.includes('showMoreDetails'));
    assert.ok(flutterSrc.includes('More details (Multi-day, Notes)'));
    assert.ok(
      flutterSrc.includes(
        'isEditing && (endDate != null || notesCtrl.text.trim().isNotEmpty)'
      )
    );
  });

  it('4. DailyRhythmCalendarDetailCard renders streamlined hairline layout without nested card clutter or hardcoded hexes', () => {
    const summary = evaluateDailyRhythmTimeline([
      {
        dateIso: '2026-09-11',
        bibleStudyDone: true,
        bibleStudyCompletedAt: '2026-09-11T07:30:00Z',
        prayerDone: true,
        prayerCompletedAt: '2026-09-11T07:45:00Z',
        taskReviewConfirmed: true,
        taskReviewedAt: '2026-09-11T17:00:00Z',
        financeCloseStatus: 'closed_no_transactions',
        financeClosedAt: '2026-09-11T19:00:00Z',
        updatedAt: '2026-09-11T19:00:00Z',
      },
    ]);
    const inspection: DailyRhythmCalendarDayInspection =
      describeDailyRhythmCalendarDay({
        dateIso: '2026-09-11',
        timelineSummary: summary,
      });

    const html = renderToStaticMarkup(
      React.createElement(DailyRhythmCalendarDetailCard, {
        inspection,
      })
    );

    assert.ok(html.includes('Daily Rhythm History'));
    assert.ok(html.includes('Faith ·'));
    assert.ok(html.includes('Tasks ·'));
    assert.ok(html.includes('Finance ·'));

    const webCardSrc = readRepoFile(
      'src/components/daily-rhythm/DailyRhythmCalendarDetailCard.tsx'
    );
    const webCalendarSrc = readRepoFile('src/components/DaywellCalendarModule.tsx');
    const flutterRhythmSrc = readRepoFile(
      'flutter_app/lib/ui/widgets/daily_rhythm_dashboard_widgets.dart'
    );
    const flutterCalendarSrc = readRepoFile('flutter_app/lib/ui/screens/calendar_view.dart');

    assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(webCardSrc), false);
    assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(webCalendarSrc), false);
    assert.equal(/Color\(\s*0x/i.test(flutterCalendarSrc), false);
    assert.equal(/\bColors\.[a-zA-Z0-9_]+/.test(flutterCalendarSrc), false);
    assert.equal(/\bColors\.[a-zA-Z0-9_]+/.test(flutterRhythmSrc), false);
  });

  it('5. Compact Week empty days render streamlined Free hairline rows and Agenda window avoids heavy card chrome', () => {
    const webSrc = readRepoFile('src/components/DaywellCalendarModule.tsx');
    const flutterSrc = readRepoFile('flutter_app/lib/ui/screens/calendar_view.dart');

    assert.ok(webSrc.includes('!hasItems && !selectedRow'));
    assert.ok(webSrc.includes('>Free<') || webSrc.includes('Free\n'));
    assert.ok(flutterSrc.includes('if (!hasItems && !isSelected)'));
    assert.ok(flutterSrc.includes("'Free'"));
  });
});
