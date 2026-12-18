#!/usr/bin/env node
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT_DIR = path.resolve(__dirname, '..');
const DEFAULT_APP_PORT = Number(process.env.DEFAULT_APP_PORT || 3000);
const NGINX_PORT = process.env.NGINX_PORT ? Number(process.env.NGINX_PORT) : null;
const ENV_PORT = process.env.PORT ? Number(process.env.PORT) : null;
const PORT =
  ENV_PORT && Number.isFinite(ENV_PORT) && ENV_PORT !== NGINX_PORT
    ? ENV_PORT
    : DEFAULT_APP_PORT;
const HOST = '0.0.0.0';

function readJsonSafe(relPath) {
  try {
    return JSON.parse(fs.readFileSync(path.join(ROOT_DIR, relPath), 'utf8'));
  } catch {
    return null;
  }
}

function escapeHtml(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function renderHtml() {
  const tokens = readJsonSafe('shared_foundation/design_tokens.json');
  const schemas = readJsonSafe('shared_foundation/schema_contracts.json');
  const rules = readJsonSafe('shared_foundation/business_rules.json');

  const emerald = tokens?.colors?.primary?.emerald ?? '#059669';
  const emeraldDark = tokens?.colors?.primary?.emeraldDark ?? '#047857';
  const canvasLight = tokens?.colors?.surface?.canvasLight ?? '#F9FAFB';
  const cardLight = tokens?.colors?.surface?.cardLight ?? '#FFFFFF';
  const borderLight = tokens?.colors?.surface?.borderLight ?? '#E5E7EB';
  const textPrimary = tokens?.colors?.text?.primaryLight ?? '#111827';
  const textSecondary = tokens?.colors?.text?.secondaryLight ?? '#4B5563';

  const tokenVersion = tokens?.version ?? '1.0.0';
  const dbVersion = schemas?.databaseSchemaVersion ?? 18;
  const seedVersion = schemas?.canonicalSeedVersion ?? 5;
  const appName = tokens?.name ?? 'Daywell';
  const timezone = rules?.dates?.timezone ?? 'Africa/Addis_Ababa';
  const currency = rules?.finance?.primaryCurrency ?? 'ETB';

  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(appName)} — Flutter Android Workspace</title>
  <style>
    :root {
      color-scheme: light;
      --primary: ${escapeHtml(emerald)};
      --primary-dark: ${escapeHtml(emeraldDark)};
      --bg: ${escapeHtml(canvasLight)};
      --card: ${escapeHtml(cardLight)};
      --border: ${escapeHtml(borderLight)};
      --text: ${escapeHtml(textPrimary)};
      --muted: ${escapeHtml(textSecondary)};
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
      padding: 32px 20px;
    }
    main {
      max-width: 720px;
      margin: 0 auto;
    }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 16px;
      padding: 24px;
      margin-bottom: 16px;
    }
    .eyebrow {
      display: inline-block;
      font-size: 12px;
      font-weight: 600;
      letter-spacing: 0.04em;
      text-transform: uppercase;
      color: var(--primary-dark);
      margin-bottom: 8px;
    }
    h1 {
      margin: 0 0 8px;
      font-size: 28px;
      line-height: 1.2;
    }
    p {
      margin: 0 0 12px;
      color: var(--muted);
    }
    .grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 12px;
      margin-top: 16px;
    }
    .stat {
      background: var(--bg);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 12px 14px;
    }
    .stat-label {
      font-size: 12px;
      color: var(--muted);
      margin-bottom: 4px;
    }
    .stat-value {
      font-size: 18px;
      font-weight: 700;
      color: var(--text);
    }
    code {
      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
      font-size: 13px;
      background: var(--bg);
      border: 1px solid var(--border);
      border-radius: 6px;
      padding: 2px 6px;
    }
    ul {
      margin: 8px 0 0;
      padding-left: 20px;
      color: var(--muted);
    }
    li { margin-bottom: 6px; }
  </style>
</head>
<body>
  <main>
    <section class="card">
      <div class="eyebrow">Flutter Android &middot; ADR-020</div>
      <h1>${escapeHtml(appName)}</h1>
      <p>
        Daywell is an offline-first Flutter Android personal management system in
        <code>flutter_app/</code>. Per ADR-020, the browser Web Preview was retired so
        the repository remains compliant with Android CI governance checks.
      </p>
      <div class="grid">
        <div class="stat">
          <div class="stat-label">SQLite Schema</div>
          <div class="stat-value">v${escapeHtml(dbVersion)}</div>
        </div>
        <div class="stat">
          <div class="stat-label">Design Tokens</div>
          <div class="stat-value">v${escapeHtml(tokenVersion)}</div>
        </div>
        <div class="stat">
          <div class="stat-label">Seed Contract</div>
          <div class="stat-value">v${escapeHtml(seedVersion)}</div>
        </div>
        <div class="stat">
          <div class="stat-label">Currency / TZ</div>
          <div class="stat-value">${escapeHtml(currency)} &middot; ${escapeHtml(timezone)}</div>
        </div>
      </div>
    </section>

    <section class="card">
      <h2 style="margin: 0 0 8px; font-size: 18px;">Repository Verification Commands</h2>
      <ul>
        <li><code>npm run lint</code> &mdash; runs Shared Foundation, Architecture Boundaries, SQLite Migration, UI Consistency, and Node governance tests.</li>
        <li><code>cd flutter_app &amp;&amp; flutter test</code> &mdash; runs the native Dart &amp; Flutter test suite (in environments with Flutter SDK / GitHub Actions CI).</li>
        <li><code>cd flutter_app &amp;&amp; dart format lib test</code> &mdash; formats all Dart source and test files before pushing to CI.</li>
      </ul>
    </section>
  </main>
</body>
</html>`;
}

const server = http.createServer((req, res) => {
  const urlPath = (req.url || '/').split('?')[0];

  if (urlPath === '/health' || urlPath === '/healthz' || urlPath === '/api/health') {
    const body = JSON.stringify({ ok: true, app: 'daywell-flutter-android' });
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    res.end(body);
    return;
  }

  const html = renderHtml();
  res.writeHead(200, {
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(html);
});

server.on('error', (error) => {
  console.error('[daywell-dev-server] Server error:', error);
  process.exit(1);
});

function shutdown(signal) {
  console.log(`[daywell-dev-server] Received ${signal}, shutting down...`);
  if (typeof server.closeAllConnections === 'function') {
    server.closeAllConnections();
  }
  server.close(() => {
    process.exit(0);
  });
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));

server.listen(PORT, HOST, () => {
  console.log(`[daywell-dev-server] Listening on http://${HOST}:${PORT}`);
});
