# ADR-020: Complete Retirement of Google AI Studio Web Preview and Consolidation on Flutter Android

- **Status:** `accepted` *(Node governance checks verified; Flutter/Android checks remain CI-pending outside this container)*
- **Date / Version:** 2026-12-15 / Stage 3B.7 (`AppDatabase.schemaVersion = 18`, `schema_contracts.json = 18`)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`AGENTS.md`](../../../AGENTS.md), [`GEMINI.md`](../../../GEMINI.md), [`.github/copilot-instructions.md`](../../../.github/copilot-instructions.md), [`flutter_app/README.md`](../../../flutter_app/README.md), [`THIRD_PARTY_NOTICES.md`](../../../THIRD_PARTY_NOTICES.md), [`docs/architecture/overview.md`](../overview.md), [`docs/architecture/shared-foundation.md`](../shared-foundation.md), [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/module-boundaries.md`](../module-boundaries.md), [`docs/architecture/ui-design-system.md`](../ui-design-system.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md), [`docs/architecture/testing-standards.md`](../testing-standards.md)

---

## Context

Daywell was originally structured as a dual-runtime repository pairing a production **Flutter Android application** (`flutter_app/`, backed by Drift SQLite `schemaVersion => 18`) with a browser-based **Google AI Studio Web Preview** (`src/`, React 19, Vite, Tailwind CSS, TypeScript, and browser `localStorage`).

Maintaining two full application UIs, two parallel client storage layers, dual TipTap/AppFlowy note stacks, browser-only portability bundles (`xlsx`/`jszip`), Vite/React/TypeScript toolchains, and cross-runtime Web↔Flutter parity ceremonies introduced sustained maintenance overhead without contributing to the sole shipping product: the offline-first Flutter Android application.

Stage 3B.7 authorizes the complete retirement of the browser-based Web Preview across all Daywell modules (`Today`, `Tasks & Projects`, `Calendar`, `Notes`, `Finance`, `People & Balances`, `Daily Rhythm`, `Inbox & Quick Capture`, `More & Settings`, and `Backup`), alongside its obsolete npm dependencies, build/dev configs, and Web-only test suites, while preserving 100% of Flutter Android (`flutter_app/`), SQLite/Drift persistence (`schemaVersion => 18`), `/shared_foundation/*.json` contracts, design-token generation into Dart, and Node.js repository governance checks.

---

## Decision

1. **Flutter Android as Sole Supported Application (`flutter_app/`):**
   - Daywell is maintained solely as the Flutter Android application (`flutter_app/`).
   - The Google AI Studio Web Preview (`src/`, `public/`, `dist/`, `index.html`, `vite.config.ts`, `tsconfig.json`, and `bun.lock`) is permanently retired (`Deprecated`) and removed from the repository.
   - All `package.json` runtime and dev npm packages solely serving the Web Preview (React, Vite, Tailwind CSS, TipTap, `lucide-react`, `motion`, `jszip`, `xlsx`, `@google/genai`, `express`, `dotenv`, `esbuild`, `tsx`, `typescript`, `@types/*`) and Web scripts (`dev`, `build`, `preview`, `clean`) are retired.

2. **Preserved Shared Foundation, Design Tokens & Flutter-Only Generation (`scripts/sync_foundation.mjs`):**
   - `/shared_foundation/` (`design_tokens.json`, `business_rules.json`, `schema_contracts.json`, `canonical_seed_database.json`, `calendar_test_vectors.json`, and fixtures) remains the canonical specification layer.
   - `scripts/sync_foundation.mjs` continues generating and `--check`ing **solely** `flutter_app/lib/core/shared_foundation_core.dart` and `flutter_app/lib/core/shared_foundation.dart`, while continuing to enforce `ADR-007` baseline non-regression (`scripts/foundation_compatibility_baseline.json`) and `AppDatabase.schemaVersion == schema_contracts.json`.
   - `src/domain/sharedFoundation.ts` and `src/styles/daywellTokens.css` generation targets are retired.

3. **Preserved Flutter Data Integrity, Backups, Exports & Historical Exchange Formats:**
   - Zero alterations are made to `flutter_app/lib/` or `flutter_app/test/` domain logic, UI screens, `AppDatabase.schemaVersion => 18` (28 tables), `from < 2..18` upgrade chain, unencrypted `.daywell` (`format_version: 2`) SHA-256 backup/restore (`DaywellBackupService`), `.daywellproject` (`formatVersion: 1`) portability, `FinanceExportService` CSV/SQL exports, or `SharedFoundationBridge` canonical JSON compatibility (`schemaVersion: 5`, `snapshotFormatVersion: 2`, `databaseSchemaVersion: 18`).
   - Four non-essential Web-only UI/tooling conveniences (`Calendar` modal `location`/`recurrence` inputs while keeping DB v14 columns & rendering intact; browser `.xlsx`/`.zip` download vs. Flutter `share_plus` 13-CSV + `.sql` export; Web Quick Capture `'reminder'` shortcut; and Web-only prototype screens/viewport switcher) are archived in `docs/architecture/cross-platform-parity.md` with zero unrequested Flutter feature additions.

4. **Pure Node.js Governance Tooling & Pure-Node ESM Tests (`scripts/`):**
   - Governance scripts (`sync_foundation.mjs`, `check_architecture_boundaries.mjs`, `check_migration_compatibility.mjs`, `check_ui_consistency.mjs`) run using Node.js 22 built-in modules only (zero external npm dependencies).
   - `scripts/check_architecture_boundaries.mjs` explicitly forbids reintroducing retired Web Preview paths (`src/`, `public/`, `index.html`, `vite.config.ts`, `tsconfig.json`) via `[retired-web-preview]`.
   - Repository governance unit tests move to `node --test scripts/tests/*.test.mjs` (`foundation_governance.test.mjs`, `architecture_and_migrations_governance.test.mjs`, `ui_consistency_governance.test.mjs`).

5. **Partial Supersession of Prior Dual-Platform ADRs:**
   - Historical accepted ADRs retain immutable bodies per `decisions/README.md`.
   - Dual-platform Web Preview / TypeScript / CSS clauses in **ADR-001** (browser `localStorage` persistence), **ADR-002** (`sharedFoundation.ts` / `daywellTokens.css` generation), and **ADR-005** (Web Preview UI parity & `src/components/ui/`) are superseded by **ADR-020**. Web-parity clauses in proposed **ADR-006** are closed as resolved/superseded by this decision.

---

## Justification

- Eliminating a parallel React/TypeScript UI and `localStorage` engine prevents feature drift, redundant schema serialization work, and npm/browser dependency maintenance across modules that already exist natively in Flutter Android (`flutter_app/`).
- Keeping pure Node.js governance scripts (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`) protects Dart layer boundaries, Drift SQLite v18 forward-migration safety, `/shared_foundation/` compatibility (`ADR-007`), and `0 Color(0x...)` / `0 Colors.*` design-token discipline locally and in `.github/workflows/android.yml` without requiring npm third-party packages.

---

## Migration Strategy

1. Migrate governance unit tests from `src/domain/*.test.ts` (`tsx`) to zero-dependency Node 22 ESM tests (`scripts/tests/*.test.mjs`) and update governance scripts (`sync_foundation.mjs`, `check_ui_consistency.mjs`, `check_architecture_boundaries.mjs`, `foundation_compatibility_baseline.json`, `ui_consistency_allowlist.json`) so they check Flutter + `/shared_foundation/` without `src/`.
2. Update `PROJECT_CONSTITUTION.md`, `AGENTS.md`, `GEMINI.md`, `.github/copilot-instructions.md`, `flutter_app/README.md`, `THIRD_PARTY_NOTICES.md`, `/docs/architecture/*.md`, and `/docs/architecture/decisions/README.md` synchronously in Stage 3B.7.
3. Delete `src/`, `public/`, `dist/`, `index.html`, `vite.config.ts`, `tsconfig.json`, and `bun.lock`; prune `package.json` dependencies to zero and replace npm scripts with Node governance scripts; update `.github/workflows/android.yml`.
4. Leave `flutter_app/` runtime, SQLite `schemaVersion => 18`, `/shared_foundation/*.json`, `/design_assets/` (non-bundled visual reference), historical root audit docs, `.env.example`, and `metadata.json` untouched.

---

## Affected Consumers

- **Documentation & Governance Rules:** `PROJECT_CONSTITUTION.md`, `AGENTS.md`, `GEMINI.md`, `.github/copilot-instructions.md`, `flutter_app/README.md`, `THIRD_PARTY_NOTICES.md`, `/docs/architecture/*.md`, `/docs/architecture/decisions/README.md`.
- **Node Governance Tooling & CI:** `package.json`, `.github/workflows/android.yml`, `scripts/sync_foundation.mjs`, `scripts/check_ui_consistency.mjs`, `scripts/check_architecture_boundaries.mjs`, `scripts/foundation_compatibility_baseline.json`, `scripts/ui_consistency_allowlist.json`, `scripts/tests/*.test.mjs`.
- **Preserved Production App:** `flutter_app/` (consumes `flutter_app/lib/core/shared_foundation_core.dart` & `flutter_app/lib/core/shared_foundation.dart`; zero imports from deleted Web files).

---

## Alternatives Considered

1. **Delete Node.js `scripts/` alongside `src/` (`package.json` total removal):** Rejected because `check-foundation`, `check-architecture`, `check-migrations`, and `check-ui` enforce `/shared_foundation/` contracts, Dart layer boundaries, SQLite migration safety, and `DesignTokens` compliance locally and in Android CI even without Flutter installed locally.
2. **Retain `src/domain/` TypeScript math/tests as a headless Node mirror:** Rejected because Stage 3B.7 directs complete Web Preview retirement across domain/data/UI/TS tooling, and Flutter Android maintains complete native Dart domain engines and `flutter_app/test/` suites verified in `.github/workflows/android.yml`.

---

## Consequences & Trade-Offs

- **Positive:** Single production Flutter Android codebase (`flutter_app/`), zero third-party npm packages or Web bundler attack/maintenance surface, faster `npm test && npm run lint` governance checks using pure Node.js 22, and unambiguous `PROJECT_CONSTITUTION.md` / architecture truth.
- **Trade-Off:** Interactive browser preview (`vite` dev server on port 3000) is no longer available; UI and runtime verification rely on static Node governance checks locally plus Flutter/Dart analysis, `flutter_app/test/`, and signed ARM64 APK CI verification in `.github/workflows/android.yml`.
- **Verification Scope:** `npm run check-foundation`, `npm run check-architecture`, `npm run check-migrations`, `npm run check-ui`, `npm test`, and `npm run lint` run locally on Node 22; `flutter pub get`, `build_runner`, `dart format`, `flutter analyze`, `flutter test`, and release APK signing remain CI-only outside this Linux container.
