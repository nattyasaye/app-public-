#!/usr/bin/env node
/**
 * Formats Dart/Flutter `package:test` JSON reporter events (`--file-reporter json:<path>`)
 * into explicit, GitHub Actions-friendly per-test status lines and a failure summary.
 *
 * Strictly a log formatter: does not execute tests, alter exit behavior of `flutter test`,
 * or suppress Flutter's own stdout/stderr reporter output.
 */

import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const MAX_STACK_LINES = 12;
const MAX_ERROR_LINES = 20;
const MAX_PRINT_LINES = 10;

function formatDurationMs(ms) {
  if (!Number.isFinite(ms) || ms < 0) return '0.00s';
  return `${(ms / 1000).toFixed(2)}s`;
}

function normalizeSuitePath(rawPath, fallbackId) {
  if (!rawPath || typeof rawPath !== 'string') {
    return `suite#${fallbackId}`;
  }
  const normalized = rawPath.replaceAll('\\', '/');
  const marker = '/test/';
  const idx = normalized.lastIndexOf(marker);
  if (idx !== -1) {
    return normalized.slice(idx + 1);
  }
  if (normalized.startsWith('test/')) {
    return normalized;
  }
  return path.posix.basename(normalized);
}

function escapeGithubCommandValue(value) {
  return String(value)
    .replaceAll('%', '%25')
    .replaceAll('\r', '%0D')
    .replaceAll('\n', '%0A');
}

function trimMultiline(text, maxLines) {
  const lines = String(text ?? '')
    .replaceAll('\r\n', '\n')
    .split('\n')
    .map((line) => line.trimEnd());
  while (lines.length > 0 && lines[0].trim() === '') lines.shift();
  while (lines.length > 0 && lines[lines.length - 1].trim() === '') lines.pop();
  if (lines.length <= maxLines) return lines;
  return [
    ...lines.slice(0, maxLines),
    `... (${lines.length - maxLines} more line(s) omitted; see Flutter output above)`,
  ];
}

function formatTestItemLines(item, { emitGithubAnnotations, wallMs }) {
  const lines = [];
  if (item.status === 'pass') {
    lines.push(
      `✅ PASS — ${item.displayName} (${formatDurationMs(item.durMs)})`,
    );
  } else if (item.status === 'skip') {
    const reasonSuffix = item.skipReason
      ? ` [reason: ${item.skipReason}]`
      : '';
    lines.push(`⏭️ SKIP — ${item.displayName}${reasonSuffix}`);
  } else if (item.status === 'fail') {
    lines.push(
      `❌ FAIL — ${item.displayName} (${formatDurationMs(item.durMs)})`,
    );
    const firstErrLine =
      item.errors.length > 0
        ? trimMultiline(item.errors[0].error, 1)[0] ?? 'Test failed'
        : `Result: ${item.result ?? 'failure'}`;
    if (emitGithubAnnotations) {
      lines.push(
        `::error::${escapeGithubCommandValue(`❌ FAIL — ${item.displayName}: ${firstErrLine}`)}`,
      );
    }
    for (const err of item.errors) {
      for (const errLine of trimMultiline(err.error, MAX_ERROR_LINES)) {
        lines.push(`    ${errLine}`);
      }
      if (err.stackTrace) {
        lines.push('    Stack trace:');
        for (const stLine of trimMultiline(err.stackTrace, MAX_STACK_LINES)) {
          lines.push(`      ${stLine}`);
        }
      }
    }
    if (item.errors.length === 0 && item.prints.length > 0) {
      for (const pLine of item.prints.slice(-MAX_PRINT_LINES)) {
        lines.push(`    ${pLine}`);
      }
    }
  } else if (item.status === 'interrupted') {
    const activeFor = formatDurationMs(Math.max(0, wallMs - item.startMs));
    const firstErrLine =
      item.errors.length > 0
        ? trimMultiline(item.errors[0].error, 1)[0] ?? 'never completed'
        : 'never completed';
    lines.push(
      `⚠️ INTERRUPTED — ${item.displayName} (did not finish; active ${activeFor})`,
    );
    if (emitGithubAnnotations) {
      lines.push(
        `::error::${escapeGithubCommandValue(`⚠️ INTERRUPTED — ${item.displayName} (${firstErrLine})`)}`,
      );
    }
    for (const err of item.errors) {
      for (const errLine of trimMultiline(err.error, MAX_ERROR_LINES)) {
        lines.push(`    ${errLine}`);
      }
      if (err.stackTrace) {
        lines.push('    Stack trace:');
        for (const stLine of trimMultiline(err.stackTrace, MAX_STACK_LINES)) {
          lines.push(`      ${stLine}`);
        }
      }
    }
    if (item.prints.length > 0) {
      for (const pLine of item.prints.slice(-MAX_PRINT_LINES)) {
        lines.push(`    ${pLine}`);
      }
    }
  }
  return lines;
}

function buildSummaryLine(label, counts, elapsedSeconds) {
  const summaryParts = [
    `✅ ${counts.passed} passed`,
    `❌ ${counts.failed} failed`,
    `⏭️ ${counts.skipped} skipped`,
  ];
  if (counts.interrupted > 0) {
    summaryParts.push(`⚠️ ${counts.interrupted} interrupted`);
  }
  if (counts.notRun > 0) {
    summaryParts.push(`⏸️ ${counts.notRun} not run`);
  }
  const elapsedLabel =
    typeof elapsedSeconds === 'number' ? ` in ${elapsedSeconds}s` : '';
  return `Summary (${label}): ${summaryParts.join(' | ')}${elapsedLabel}`;
}

function buildTimeoutDiagnosticLines({
  wallMs,
  lastTimeMs,
  suitesLoaded,
  totals,
  completedAll,
}) {
  const lines = [];
  lines.push('');
  lines.push(
    `=== Timeout Diagnostics (wall=${(wallMs / 1000).toFixed(1)}s, lastEvent=${(lastTimeMs / 1000).toFixed(1)}s, idle=${(Math.max(0, wallMs - lastTimeMs) / 1000).toFixed(1)}s) ===`,
  );
  lines.push(
    `Suites loaded: ${suitesLoaded} | Completed: passed=${totals.passed}, failed=${totals.failed}, skipped=${totals.skipped} | Active: ${totals.interrupted}`,
  );
  if (totals.interrupted === 0) {
    lines.push(
      '--- No individual tests active (stalled during runner/subprocess finalization) ---',
    );
  }
  const slowest = [...completedAll]
    .sort((a, b) => b.durMs - a.durMs)
    .slice(0, 10);
  if (slowest.length > 0) {
    lines.push('--- Top 10 slowest completed tests ---');
    for (const item of slowest) {
      lines.push(`  ${formatDurationMs(item.durMs)}  ${item.displayName}`);
    }
  }
  return lines;
}

/**
 * Parses a JSONL stream produced by `flutter test --file-reporter json:<path>`
 * and produces explicit per-test result lines plus failure/timeout diagnostics.
 *
 * @param {string} jsonlContent
 * @param {{
 *   label?: string,
 *   exitCode?: number,
 *   elapsedSeconds?: number,
 *   diskTestFiles?: string[],
 *   emitGithubAnnotations?: boolean,
 *   groupByFile?: boolean,
 * }} [options]
 */
export function formatFlutterTestReport(jsonlContent, options = {}) {
  const {
    label = 'Flutter tests',
    exitCode = 0,
    elapsedSeconds = null,
    diskTestFiles = null,
    emitGithubAnnotations = true,
    groupByFile = false,
  } = options;

  if (groupByFile) {
    const chunks = [];
    const reporter = createStreamingFlutterTestReporter({
      label,
      diskTestFiles,
      emitGithubAnnotations,
      flushDelayMs: 0,
      write: (text) => chunks.push(text),
    });
    for (const rawLine of String(jsonlContent ?? '').split('\n')) {
      reporter.pushLine(rawLine);
    }
    const result = reporter.finish({ exitCode, elapsedSeconds });
    return {
      output: chunks.join('\n'),
      counts: result.counts,
      sawDoneEvent: result.sawDoneEvent,
      doneSuccess: result.doneSuccess,
    };
  }

  const timedOut = exitCode === 124 || exitCode === 137 || exitCode === 143;
  const suites = new Map();
  const active = new Map();
  const errorsByTestId = new Map();
  const printsByTestId = new Map();

  const passed = [];
  const failed = [];
  const skipped = [];
  const completedAll = [];
  let lastTimeMs = 0;
  let sawDoneEvent = false;
  let doneSuccess = null;
  let parsedEventCount = 0;

  for (const rawLine of String(jsonlContent ?? '').split('\n')) {
    const trimmed = rawLine.trim();
    if (!trimmed) continue;
    let ev;
    try {
      ev = JSON.parse(trimmed);
    } catch {
      continue;
    }
    parsedEventCount++;
    if (typeof ev.time === 'number' && ev.time > lastTimeMs) {
      lastTimeMs = ev.time;
    }

    if (ev.type === 'suite' && ev.suite) {
      suites.set(
        ev.suite.id,
        normalizeSuitePath(ev.suite.path, ev.suite.id),
      );
    } else if (ev.type === 'testStart' && ev.test) {
      const suitePath =
        suites.get(ev.test.suiteID) ?? `suite#${ev.test.suiteID}`;
      const name = typeof ev.test.name === 'string' ? ev.test.name : '';
      const skipReason =
        ev.test.metadata && typeof ev.test.metadata.skipReason === 'string'
          ? ev.test.metadata.skipReason.trim()
          : '';
      active.set(ev.test.id, {
        id: ev.test.id,
        suitePath,
        name,
        displayName: name ? `${suitePath} :: ${name}` : suitePath,
        startMs: typeof ev.time === 'number' ? ev.time : 0,
        skipReason,
      });
    } else if (ev.type === 'error' && typeof ev.testID === 'number') {
      const list = errorsByTestId.get(ev.testID) ?? [];
      list.push({
        error: typeof ev.error === 'string' ? ev.error : String(ev.error ?? ''),
        stackTrace: typeof ev.stackTrace === 'string' ? ev.stackTrace : '',
        isFailure: Boolean(ev.isFailure),
      });
      errorsByTestId.set(ev.testID, list);
    } else if (ev.type === 'print' && typeof ev.testID === 'number') {
      const list = printsByTestId.get(ev.testID) ?? [];
      if (typeof ev.message === 'string' && ev.message.length > 0) {
        list.push(ev.message);
      }
      printsByTestId.set(ev.testID, list);
    } else if (ev.type === 'testDone' && typeof ev.testID === 'number') {
      const started = active.get(ev.testID) ?? {
        id: ev.testID,
        suitePath: 'unknown',
        name: `test#${ev.testID}`,
        displayName: `test#${ev.testID}`,
        startMs: 0,
        skipReason: '',
      };
      active.delete(ev.testID);

      const durMs =
        typeof ev.time === 'number' ? Math.max(0, ev.time - started.startMs) : 0;
      const isHidden = Boolean(ev.hidden);
      const isSkipped = Boolean(ev.skipped);
      const result = ev.result; // 'success' | 'failure' | 'error'
      const errors = errorsByTestId.get(ev.testID) ?? [];
      const prints = printsByTestId.get(ev.testID) ?? [];

      // Ignore hidden synthetic lifecycle events (e.g. `loading <file>`,
      // `setUpAll`, `tearDownAll`) ONLY when they succeed without errors.
      // Hidden failures (such as a compile/load error) MUST be reported.
      if (isHidden && result === 'success' && errors.length === 0) {
        continue;
      }

      const record = {
        ...started,
        durMs,
        result,
        hidden: isHidden,
        errors,
        prints,
      };

      if (isSkipped) {
        skipped.push(record);
        completedAll.push({ ...record, status: 'skip' });
      } else if (result === 'success' && errors.length === 0) {
        passed.push(record);
        completedAll.push({ ...record, status: 'pass' });
      } else {
        failed.push(record);
        completedAll.push({ ...record, status: 'fail' });
      }
    } else if (ev.type === 'done') {
      sawDoneEvent = true;
      doneSuccess = typeof ev.success === 'boolean' ? ev.success : null;
    }
  }

  // Any test that started (`testStart`) without a matching `testDone` was
  // interrupted (e.g. timeout, crash, SIGTERM/SIGKILL) and must NEVER be
  // reported as passed.
  const interrupted = [...active.values()].map((entry) => ({
    ...entry,
    status: 'interrupted',
    errors: errorsByTestId.get(entry.id) ?? [],
    prints: printsByTestId.get(entry.id) ?? [],
  }));

  // Track test files on disk that were never loaded when a full suite run did
  // not finish cleanly (e.g. timed out or aborted mid-run).
  const loadedBaseNames = new Set(
    [...suites.values()].map((p) => path.posix.basename(p)),
  );
  const notRun =
    Array.isArray(diskTestFiles) &&
    (timedOut || !sawDoneEvent || exitCode !== 0)
      ? [...diskTestFiles]
          .filter((name) => !loadedBaseNames.has(path.posix.basename(name)))
          .sort()
      : [];

  const wallMs =
    typeof elapsedSeconds === 'number' ? elapsedSeconds * 1000 : lastTimeMs;
  const lines = [];
  lines.push(`=== Test Results — ${label} ===`);

  if (parsedEventCount === 0) {
    lines.push(
      `⚠️ INTERRUPTED — No JSON test events were recorded for ${label} (exit ${exitCode}).`,
    );
  } else {
    for (const item of completedAll) {
      lines.push(
        ...formatTestItemLines(item, { emitGithubAnnotations, wallMs }),
      );
    }

    for (const item of interrupted) {
      lines.push(
        ...formatTestItemLines(item, { emitGithubAnnotations, wallMs }),
      );
    }

    for (const fileName of notRun) {
      lines.push(`⏸️ NOT RUN — test/${path.posix.basename(fileName)}`);
    }
  }

  const counts = {
    passed: passed.length,
    failed: failed.length,
    skipped: skipped.length,
    interrupted: interrupted.length,
    notRun: notRun.length,
  };
  lines.push(buildSummaryLine(label, counts, elapsedSeconds));

  if (timedOut) {
    lines.push(
      ...buildTimeoutDiagnosticLines({
        wallMs,
        lastTimeMs,
        suitesLoaded: suites.size,
        totals: counts,
        completedAll,
      }),
    );
  }

  return {
    output: lines.join('\n'),
    counts,
    sawDoneEvent,
    doneSuccess,
  };
}

/**
 * Streams `flutter test --reporter json` events and flushes each test file as
 * soon as all tests in that suite complete (or on `finish()` for EOF/timeout).
 *
 * Every test is emitted exactly once with inline failure/interruption details
 * directly beneath it, followed by a single summary line per file and one
 * final batch summary line.
 *
 * @param {{
 *   label?: string,
 *   diskTestFiles?: string[] | null,
 *   emitGithubAnnotations?: boolean,
 *   flushDelayMs?: number,
 *   write?: (text: string) => void,
 * }} [options]
 */
export function createStreamingFlutterTestReporter(options = {}) {
  const {
    label = 'Flutter tests',
    diskTestFiles = null,
    emitGithubAnnotations = true,
    flushDelayMs = 800,
    write = (text) => console.log(text),
  } = options;

  const suitesById = new Map();
  const testToSuiteId = new Map();
  const errorsByTestId = new Map();
  const printsByTestId = new Map();
  const allCompleted = [];
  const totals = {
    passed: 0,
    failed: 0,
    skipped: 0,
    interrupted: 0,
    notRun: 0,
  };

  let lastTimeMs = 0;
  let sawDoneEvent = false;
  let doneSuccess = null;
  let parsedEventCount = 0;
  let finished = false;
  const wallStartMs = Date.now();

  function getOrCreateSuite(suiteId, rawPath) {
    let suite = suitesById.get(suiteId);
    if (!suite) {
      suite = {
        id: suiteId,
        suitePath: normalizeSuitePath(rawPath, suiteId),
        expectedTestCount: null,
        completedVisibleCount: 0,
        active: new Map(),
        completedItems: [],
        passed: 0,
        failed: 0,
        skipped: 0,
        interrupted: 0,
        firstStartMs: null,
        lastDoneMs: 0,
        flushed: false,
        flushTimer: null,
      };
      suitesById.set(suiteId, suite);
    } else if (rawPath && suite.suitePath.startsWith('suite#')) {
      suite.suitePath = normalizeSuitePath(rawPath, suiteId);
    }
    return suite;
  }

  function clearSuiteTimer(suite) {
    if (suite.flushTimer != null) {
      clearTimeout(suite.flushTimer);
      suite.flushTimer = null;
    }
  }

  function flushSuite(suite, { includeInterrupted = false, wallMs = null } = {}) {
    clearSuiteTimer(suite);
    const pendingInterrupted = includeInterrupted
      ? [...suite.active.values()].map((entry) => ({
          ...entry,
          status: 'interrupted',
          errors: errorsByTestId.get(entry.id) ?? [],
          prints: printsByTestId.get(entry.id) ?? [],
        }))
      : [];
    if (includeInterrupted) {
      suite.active.clear();
    }

    if (
      suite.completedItems.length === 0 &&
      pendingInterrupted.length === 0
    ) {
      return;
    }

    const effectiveWallMs = wallMs ?? lastTimeMs;
    const lines = [];
    if (!suite.flushed) {
      lines.push(`=== Test Results — ${suite.suitePath} ===`);
    }
    for (const item of suite.completedItems) {
      lines.push(
        ...formatTestItemLines(item, {
          emitGithubAnnotations,
          wallMs: effectiveWallMs,
        }),
      );
      if (item.status === 'pass') {
        suite.passed++;
        totals.passed++;
      } else if (item.status === 'skip') {
        suite.skipped++;
        totals.skipped++;
      } else if (item.status === 'fail') {
        suite.failed++;
        totals.failed++;
      }
    }
    suite.completedItems = [];

    for (const item of pendingInterrupted) {
      lines.push(
        ...formatTestItemLines(item, {
          emitGithubAnnotations,
          wallMs: effectiveWallMs,
        }),
      );
      suite.interrupted++;
      totals.interrupted++;
    }

    const durSec =
      suite.firstStartMs !== null && suite.lastDoneMs >= suite.firstStartMs
        ? Number(((suite.lastDoneMs - suite.firstStartMs) / 1000).toFixed(2))
        : null;
    lines.push(
      buildSummaryLine(
        suite.suitePath,
        {
          passed: suite.passed,
          failed: suite.failed,
          skipped: suite.skipped,
          interrupted: suite.interrupted,
          notRun: 0,
        },
        includeInterrupted && pendingInterrupted.length > 0 ? null : durSec,
      ),
    );
    suite.flushed = true;
    write(lines.join('\n'));
  }

  function maybeScheduleFlush(suite) {
    clearSuiteTimer(suite);
    if (finished || suite.flushed || flushDelayMs <= 0) return;
    if (
      suite.expectedTestCount !== null &&
      suite.completedVisibleCount >= suite.expectedTestCount &&
      suite.active.size === 0
    ) {
      suite.flushTimer = setTimeout(() => {
        suite.flushTimer = null;
        if (!finished && !suite.flushed && suite.active.size === 0) {
          flushSuite(suite);
        }
      }, flushDelayMs);
    }
  }

  function pushLine(rawLine) {
    if (finished) return;
    const trimmed = String(rawLine ?? '').trim();
    if (!trimmed) return;
    let ev;
    try {
      ev = JSON.parse(trimmed);
    } catch {
      return;
    }
    parsedEventCount++;
    if (typeof ev.time === 'number' && ev.time > lastTimeMs) {
      lastTimeMs = ev.time;
    }

    if (ev.type === 'suite' && ev.suite) {
      const suite = getOrCreateSuite(ev.suite.id, ev.suite.path);
      clearSuiteTimer(suite);
    } else if (ev.type === 'group' && ev.group) {
      const suite = getOrCreateSuite(ev.group.suiteID, null);
      if (
        ev.group.parentID === null &&
        typeof ev.group.testCount === 'number'
      ) {
        suite.expectedTestCount = ev.group.testCount;
      }
      clearSuiteTimer(suite);
      maybeScheduleFlush(suite);
    } else if (ev.type === 'testStart' && ev.test) {
      const suite = getOrCreateSuite(ev.test.suiteID, null);
      clearSuiteTimer(suite);
      const name = typeof ev.test.name === 'string' ? ev.test.name : '';
      const skipReason =
        ev.test.metadata && typeof ev.test.metadata.skipReason === 'string'
          ? ev.test.metadata.skipReason.trim()
          : '';
      const startMs = typeof ev.time === 'number' ? ev.time : 0;
      const entry = {
        id: ev.test.id,
        suitePath: suite.suitePath,
        name,
        displayName: name ? `${suite.suitePath} :: ${name}` : suite.suitePath,
        startMs,
        skipReason,
      };
      suite.active.set(ev.test.id, entry);
      testToSuiteId.set(ev.test.id, suite.id);
    } else if (ev.type === 'error' && typeof ev.testID === 'number') {
      const suiteId = testToSuiteId.get(ev.testID);
      if (suiteId !== undefined) {
        const suite = suitesById.get(suiteId);
        if (suite) clearSuiteTimer(suite);
      }
      const list = errorsByTestId.get(ev.testID) ?? [];
      list.push({
        error: typeof ev.error === 'string' ? ev.error : String(ev.error ?? ''),
        stackTrace: typeof ev.stackTrace === 'string' ? ev.stackTrace : '',
        isFailure: Boolean(ev.isFailure),
      });
      errorsByTestId.set(ev.testID, list);
    } else if (ev.type === 'print' && typeof ev.testID === 'number') {
      const suiteId = testToSuiteId.get(ev.testID);
      if (suiteId !== undefined) {
        const suite = suitesById.get(suiteId);
        if (suite) clearSuiteTimer(suite);
      }
      const list = printsByTestId.get(ev.testID) ?? [];
      if (typeof ev.message === 'string' && ev.message.length > 0) {
        list.push(ev.message);
      }
      printsByTestId.set(ev.testID, list);
    } else if (ev.type === 'testDone' && typeof ev.testID === 'number') {
      const suiteId = testToSuiteId.get(ev.testID) ?? -1;
      const suite = getOrCreateSuite(suiteId, null);
      const started = suite.active.get(ev.testID) ?? {
        id: ev.testID,
        suitePath: suite.suitePath,
        name: `test#${ev.testID}`,
        displayName: `${suite.suitePath} :: test#${ev.testID}`,
        startMs: 0,
        skipReason: '',
      };
      suite.active.delete(ev.testID);

      const doneMs = typeof ev.time === 'number' ? ev.time : started.startMs;
      const durMs = Math.max(0, doneMs - started.startMs);
      const isHidden = Boolean(ev.hidden);
      const isSkipped = Boolean(ev.skipped);
      const result = ev.result;
      const errors = errorsByTestId.get(ev.testID) ?? [];
      const prints = printsByTestId.get(ev.testID) ?? [];

      if (isHidden && result === 'success' && errors.length === 0) {
        maybeScheduleFlush(suite);
        return;
      }

      if (suite.firstStartMs === null || started.startMs < suite.firstStartMs) {
        suite.firstStartMs = started.startMs;
      }
      if (doneMs > suite.lastDoneMs) {
        suite.lastDoneMs = doneMs;
      }
      if (!isHidden) {
        suite.completedVisibleCount++;
      }

      const status = isSkipped
        ? 'skip'
        : result === 'success' && errors.length === 0
          ? 'pass'
          : 'fail';
      const record = {
        ...started,
        durMs,
        result,
        hidden: isHidden,
        status,
        errors,
        prints,
      };
      suite.completedItems.push(record);
      allCompleted.push(record);
      maybeScheduleFlush(suite);
    } else if (ev.type === 'done') {
      sawDoneEvent = true;
      doneSuccess = typeof ev.success === 'boolean' ? ev.success : null;
    }
  }

  function finish({ exitCode = 0, elapsedSeconds = null } = {}) {
    if (finished) {
      return { counts: { ...totals }, sawDoneEvent, doneSuccess };
    }
    finished = true;
    const effectiveElapsed =
      typeof elapsedSeconds === 'number'
        ? elapsedSeconds
        : Math.max(0, Math.round((Date.now() - wallStartMs) / 1000));
    const wallMs =
      typeof elapsedSeconds === 'number'
        ? elapsedSeconds * 1000
        : Math.max(lastTimeMs, Date.now() - wallStartMs);
    const timedOut =
      !sawDoneEvent ||
      exitCode === 124 ||
      exitCode === 137 ||
      exitCode === 143;

    for (const suite of suitesById.values()) {
      clearSuiteTimer(suite);
      if (
        !suite.flushed ||
        suite.completedItems.length > 0 ||
        suite.active.size > 0
      ) {
        flushSuite(suite, { includeInterrupted: true, wallMs });
      }
    }

    if (parsedEventCount === 0) {
      write(
        [
          `=== Test Results — ${label} ===`,
          `⚠️ INTERRUPTED — No JSON test events were recorded for ${label} (exit ${exitCode}).`,
        ].join('\n'),
      );
    }

    const loadedBaseNames = new Set(
      [...suitesById.values()].map((s) => path.posix.basename(s.suitePath)),
    );
    const notRun =
      Array.isArray(diskTestFiles) &&
      (timedOut || !sawDoneEvent || exitCode !== 0)
        ? [...diskTestFiles]
            .filter((name) => !loadedBaseNames.has(path.posix.basename(name)))
            .sort()
        : [];
    totals.notRun = notRun.length;

    const tailLines = [];
    for (const fileName of notRun) {
      tailLines.push(`⏸️ NOT RUN — test/${path.posix.basename(fileName)}`);
    }
    tailLines.push(buildSummaryLine(label, totals, effectiveElapsed));
    if (timedOut) {
      tailLines.push(
        ...buildTimeoutDiagnosticLines({
          wallMs,
          lastTimeMs,
          suitesLoaded: suitesById.size,
          totals,
          completedAll: allCompleted,
        }),
      );
    }
    write(tailLines.join('\n'));

    return { counts: { ...totals }, sawDoneEvent, doneSuccess };
  }

  return { pushLine, finish };
}

function parseCliArgs(argv) {
  const args = {
    file: '',
    saveEvents: '',
    label: 'Flutter tests',
    exitCode: 0,
    elapsedSeconds: null,
    testDir: null,
    expectedFiles: null,
    emitGithubAnnotations: true,
    stdin: false,
    groupByFile: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--file' && argv[i + 1]) {
      args.file = argv[++i];
    } else if (flag === '--save-events' && argv[i + 1]) {
      args.saveEvents = argv[++i];
    } else if (flag === '--label' && argv[i + 1]) {
      args.label = argv[++i];
    } else if (flag === '--exit-code' && argv[i + 1] !== undefined) {
      const parsed = Number(argv[++i]);
      args.exitCode = Number.isFinite(parsed) ? parsed : 1;
    } else if (flag === '--elapsed' && argv[i + 1] !== undefined) {
      const parsed = Number(argv[++i]);
      args.elapsedSeconds = Number.isFinite(parsed) ? parsed : null;
    } else if (flag === '--test-dir' && argv[i + 1]) {
      args.testDir = argv[++i];
    } else if (flag === '--expected-files' && argv[i + 1]) {
      args.expectedFiles = argv[++i];
    } else if (flag === '--no-annotations') {
      args.emitGithubAnnotations = false;
    } else if (flag === '--stdin') {
      args.stdin = true;
    } else if (flag === '--group-by-file') {
      args.groupByFile = true;
    }
  }
  return args;
}

function loadExpectedFiles(args) {
  if (args.expectedFiles && fs.existsSync(args.expectedFiles)) {
    return fs
      .readFileSync(args.expectedFiles, 'utf8')
      .split('\n')
      .map((line) => line.trim())
      .filter((line) => line.length > 0)
      .sort();
  }
  if (args.testDir && fs.existsSync(args.testDir)) {
    return fs
      .readdirSync(args.testDir)
      .filter((name) => name.endsWith('_test.dart'))
      .sort();
  }
  return null;
}

function main() {
  const args = parseCliArgs(process.argv.slice(2));
  const diskTestFiles = loadExpectedFiles(args);

  if (args.stdin) {
    const saveStream = args.saveEvents
      ? fs.createWriteStream(args.saveEvents, { encoding: 'utf8' })
      : null;
    const reporter = createStreamingFlutterTestReporter({
      label: args.label,
      diskTestFiles,
      emitGithubAnnotations: args.emitGithubAnnotations,
    });
    let buffer = '';
    const onSignal = () => {
      if (buffer.length > 0) {
        reporter.pushLine(buffer);
        buffer = '';
      }
      reporter.finish({ exitCode: 143 });
      saveStream?.end();
      process.exit(0);
    };
    process.on('SIGTERM', onSignal);
    process.on('SIGINT', onSignal);

    process.stdin.setEncoding('utf8');
    process.stdin.on('data', (chunk) => {
      saveStream?.write(chunk);
      buffer += chunk;
      let newlineIdx;
      while ((newlineIdx = buffer.indexOf('\n')) !== -1) {
        const line = buffer.slice(0, newlineIdx);
        buffer = buffer.slice(newlineIdx + 1);
        reporter.pushLine(line);
      }
    });
    process.stdin.on('end', () => {
      if (buffer.length > 0) {
        reporter.pushLine(buffer);
        buffer = '';
      }
      reporter.finish({ exitCode: args.exitCode });
      saveStream?.end();
    });
    return;
  }

  if (!args.file || !fs.existsSync(args.file)) {
    console.log(
      `=== Test Results — ${args.label} ===\n⚠️ INTERRUPTED — No JSON event log found at ${args.file || '(missing --file)'} (exit ${args.exitCode}).`,
    );
    return;
  }

  const content = fs.readFileSync(args.file, 'utf8');
  const report = formatFlutterTestReport(content, {
    label: args.label,
    exitCode: args.exitCode,
    elapsedSeconds: args.elapsedSeconds,
    diskTestFiles,
    emitGithubAnnotations: args.emitGithubAnnotations,
    groupByFile: args.groupByFile,
  });
  console.log(report.output);
}

const isDirectRun =
  process.argv[1] &&
  import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;

if (isDirectRun) {
  main();
}
