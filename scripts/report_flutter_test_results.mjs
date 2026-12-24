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
 * }} [options]
 */
export function formatFlutterTestReport(jsonlContent, options = {}) {
  const {
    label = 'Flutter tests',
    exitCode = 0,
    elapsedSeconds = null,
    diskTestFiles = null,
    emitGithubAnnotations = true,
  } = options;

  const timedOut = exitCode === 124 || exitCode === 137;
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

  const lines = [];
  lines.push(`=== Test Results — ${label} ===`);

  if (parsedEventCount === 0) {
    lines.push(
      `⚠️ INTERRUPTED — No JSON test events were recorded for ${label} (exit ${exitCode}).`,
    );
  } else {
    for (const item of completedAll) {
      if (item.status === 'fail') {
        lines.push(
          `❌ FAIL — ${item.displayName} (${formatDurationMs(item.durMs)})`,
        );
      } else if (item.status === 'skip') {
        const reasonSuffix = item.skipReason ? ` [reason: ${item.skipReason}]` : '';
        lines.push(`⏭️ SKIP — ${item.displayName}${reasonSuffix}`);
      }
    }

    for (const item of interrupted) {
      const wallMs =
        typeof elapsedSeconds === 'number' ? elapsedSeconds * 1000 : lastTimeMs;
      const activeFor = formatDurationMs(Math.max(0, wallMs - item.startMs));
      lines.push(
        `⚠️ INTERRUPTED — ${item.displayName} (did not finish; active ${activeFor})`,
      );
    }

    for (const fileName of notRun) {
      lines.push(`⏸️ NOT RUN — test/${path.posix.basename(fileName)}`);
    }
  }

  const summaryParts = [
    `✅ ${passed.length} passed`,
    `❌ ${failed.length} failed`,
    `⏭️ ${skipped.length} skipped`,
  ];
  if (interrupted.length > 0) {
    summaryParts.push(`⚠️ ${interrupted.length} interrupted`);
  }
  if (notRun.length > 0) {
    summaryParts.push(`⏸️ ${notRun.length} not run`);
  }
  const elapsedLabel =
    typeof elapsedSeconds === 'number' ? ` in ${elapsedSeconds}s` : '';
  lines.push(`Summary (${label}): ${summaryParts.join(' | ')}${elapsedLabel}`);

  if (failed.length > 0 || interrupted.length > 0) {
    lines.push('');
    lines.push(`=== Failure Summary — ${label} ===`);
    for (const item of failed) {
      lines.push(`❌ FAIL — ${item.displayName}`);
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
    }
    for (const item of interrupted) {
      const firstErrLine =
        item.errors.length > 0
          ? trimMultiline(item.errors[0].error, 1)[0] ?? 'never completed'
          : 'never completed';
      lines.push(`⚠️ INTERRUPTED — ${item.displayName} (${firstErrLine})`);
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
  }

  if (timedOut) {
    const wallMs =
      typeof elapsedSeconds === 'number' ? elapsedSeconds * 1000 : lastTimeMs;
    lines.push('');
    lines.push(
      `=== Timeout Diagnostics (wall=${(wallMs / 1000).toFixed(1)}s, lastEvent=${(lastTimeMs / 1000).toFixed(1)}s, idle=${(Math.max(0, wallMs - lastTimeMs) / 1000).toFixed(1)}s) ===`,
    );
    lines.push(
      `Suites loaded: ${suites.size} | Completed: passed=${passed.length}, failed=${failed.length}, skipped=${skipped.length} | Active: ${interrupted.length}`,
    );
    if (interrupted.length === 0) {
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
  }

  return {
    output: lines.join('\n'),
    counts: {
      passed: passed.length,
      failed: failed.length,
      skipped: skipped.length,
      interrupted: interrupted.length,
      notRun: notRun.length,
    },
    sawDoneEvent,
    doneSuccess,
  };
}

function parseCliArgs(argv) {
  const args = {
    file: '',
    label: 'Flutter tests',
    exitCode: 0,
    elapsedSeconds: null,
    testDir: null,
    expectedFiles: null,
    emitGithubAnnotations: true,
  };
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--file' && argv[i + 1]) {
      args.file = argv[++i];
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
    }
  }
  return args;
}

function main() {
  const args = parseCliArgs(process.argv.slice(2));
  if (!args.file || !fs.existsSync(args.file)) {
    console.log(
      `=== Test Results — ${args.label} ===\n⚠️ INTERRUPTED — No JSON event log found at ${args.file || '(missing --file)'} (exit ${args.exitCode}).`,
    );
    return;
  }

  const content = fs.readFileSync(args.file, 'utf8');
  let diskTestFiles = null;
  if (args.expectedFiles && fs.existsSync(args.expectedFiles)) {
    diskTestFiles = fs
      .readFileSync(args.expectedFiles, 'utf8')
      .split('\n')
      .map((line) => line.trim())
      .filter((line) => line.length > 0)
      .sort();
  } else if (args.testDir && fs.existsSync(args.testDir)) {
    diskTestFiles = fs
      .readdirSync(args.testDir)
      .filter((name) => name.endsWith('_test.dart'))
      .sort();
  }

  const report = formatFlutterTestReport(content, {
    label: args.label,
    exitCode: args.exitCode,
    elapsedSeconds: args.elapsedSeconds,
    diskTestFiles,
    emitGithubAnnotations: args.emitGithubAnnotations,
  });
  console.log(report.output);
}

const isDirectRun =
  process.argv[1] &&
  import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;

if (isDirectRun) {
  main();
}
