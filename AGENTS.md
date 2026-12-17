# AGENTS.md — Daywell Repository Agent Instructions

> **Governance Stage:** 2 (Updated per [ADR-020](./docs/architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md) — Stage 3B.7)  
> **Primary Authority:** [`PROJECT_CONSTITUTION.md`](./PROJECT_CONSTITUTION.md)  
> **Scope:** General repository-wide instructions for all AI coding agents working on Daywell (**Flutter Android**, the sole supported Daywell application).

---

## 1. Mandatory Pre-Work Reading & Inspection

Before making non-trivial edits, designing features, or proposing replacements:

1. Read [`PROJECT_CONSTITUTION.md`](./PROJECT_CONSTITUTION.md).
2. Read the task-relevant guides under [`docs/architecture/`](./docs/architecture/overview.md):
   - **System Topology & Root Doc Index:** [`docs/architecture/overview.md`](./docs/architecture/overview.md)
   - **Tokens, Schemas, Rules, Dates & Codegen:** [`docs/architecture/shared-foundation.md`](./docs/architecture/shared-foundation.md)
   - **SQLite v18, Migrations, Integrity & Backup:** [`docs/architecture/data-and-persistence.md`](./docs/architecture/data-and-persistence.md)
   - **Layering, Controllers, Repos & Isolation:** [`docs/architecture/module-boundaries.md`](./docs/architecture/module-boundaries.md)
   - **5-Level UI Hierarchy, Theme & Conflicts:** [`docs/architecture/ui-design-system.md`](./docs/architecture/ui-design-system.md)
   - **Flutter Capability Status & Retired Web Archive:** [`docs/architecture/cross-platform-parity.md`](./docs/architecture/cross-platform-parity.md)
   - **Test Suites, CI & Verification Limits:** [`docs/architecture/testing-standards.md`](./docs/architecture/testing-standards.md)
   - **Architectural Decision Records (ADRs):** [`docs/architecture/decisions/README.md`](./docs/architecture/decisions/README.md)
3. Inspect the live source files in `flutter_app/` before proposing new abstractions or replacements.

---

## 2. Authority Hierarchy & Conflict Resolution

### General Repository Authority (Strict Top-Down Order)

1. **`PROJECT_CONSTITUTION.md`** — Supreme engineering authority.
2. **Accepted ADRs (`/docs/architecture/decisions/ADR-*.md`, `Status: accepted`)** — Binding approved architectural decisions beneath the constitution.
3. **`/docs/architecture/*.md`** — Authoritative topic-specific architecture documentation, which must remain consistent with the constitution and accepted ADRs.
4. **`/shared_foundation/*.json`** — Canonical machine-readable contracts, tokens, and shared specifications within their defined domains (`design_tokens.json`, `business_rules.json`, `schema_contracts.json`, `canonical_seed_database.json`, `calendar_test_vectors.json`).
5. **`/design_assets/`** — Approved visual references and SVG icons, subject to the dedicated 5-level UI authority hierarchy below.
6. **Generated Code & Flutter Implementation** — `flutter_app/lib/core/shared_foundation*.dart` and the Flutter Android app (`flutter_app/`), which must follow the applicable higher-level authorities. *(The Google AI Studio Web Preview `src/` is permanently retired per `ADR-020`.)*

**Proposed ADRs (such as `ADR-006`) are not binding.** Pre-constitution root documents (`DEVELOPMENT_ROADMAP.md`, `FINANCE_UI_AUDIT.md`, `IMPLEMENTATION_CHECKLIST.md`, `IMPLEMENTATION_STATUS.md`, `PRODUCTION_APK_AUDIT.md`, `INSTALLED_STORAGE_AND_APK_SIZE_AUDIT.md`, `STORAGE_OPTIMIZATION_FAILURE_INVESTIGATION.md`) are **historical/superseded records** indexed in `docs/architecture/overview.md` and MUST NOT override the Constitution, accepted ADRs, or `/docs/architecture/`. `MAYBE_LATER.md` is the deferred backlog ledger.

### Dedicated 5-Level UI Source-of-Truth Hierarchy

Per Constitution Section 2.4, `ADR-005`, `ADR-020`, and accepted `ADR-021`, UI/design conflicts resolve strictly in this separate hierarchy:

1. **Approved Daywell product and visual design decisions** (`PROJECT_CONSTITUTION.md` §2.4 + accepted UI ADRs including `ADR-005`, `ADR-020`, & `ADR-021` Finance-only pilot scope)
2. **Canonical shared design tokens & design-system contracts** (`/shared_foundation/design_tokens.json` and generated Dart `SharedDesignTokens`)
3. **Historical visual design assets & module screens** (`/design_assets/` screens and SVGs: `07 · Finance` & mock status bars visually superseded at Level 1 > Level 3 for the Finance pilot; deferred live-module screens visually unchanged until post-pilot expansion approval)
4. **Shared UI component specs & interaction/validation contracts** (`docs/architecture/ui-design-system.md`, `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`)
5. **Flutter Android implementation** (`flutter_app/lib/ui/`)

### Conflict Resolution Procedure

- If an instruction file conflicts with `PROJECT_CONSTITUTION.md` or an `accepted` ADR, **the Constitution and accepted ADR take precedence**.
- If an architecture guide (`/docs/architecture/*.md`) conflicts with an `accepted` ADR, **identify the discrepancy, follow the accepted decision, and flag the documentation for correction**.
- **Never** silently rewrite or reinterpret an accepted decision.
- If two `accepted` ADRs conflict, or an ambiguity cannot be resolved using `PROJECT_CONSTITUTION.md` (or a UI mockup conflicts with canonical tokens or accepted decisions), **identify the conflict explicitly and request clarification** rather than silently choosing one interpretation.

---

## 3. Capability Status Discipline

Always classify and describe repository capabilities using these five exact labels from `PROJECT_CONSTITUTION.md`:

- `Implemented` | `Partially implemented` | `Planned` | `Deprecated` | `Unverified`

Do not describe architectural requirements, partial scaffolds, or static UI mockups as complete or verified runtime features.

---

## 4. Mandatory Project-Specific Rules

### Architecture & Stage Control
- **Architecture first, implementation second:** Settle domain boundaries, data invariants, and UI contracts before non-trivial implementation.
- **Modular & lean:** Avoid unnecessary abstractions, parallel business engines, or overengineering.
- **Stage discipline:** Work in small, dependency-ordered stages. **Never** implement work outside the user's explicitly authorized stage (including future roadmap stages or `MAYBE_LATER.md` items). Stop cleanly when the authorized stage completes.
- **Architectural deviations:** Explain any proposed deviation clearly and obtain explicit approval before implementing it.

### Data, Persistence & Offline-First Operation
- **100% Offline-First:** Core workflows across Finance, Tasks & Projects, Notes, Calendar, Daily Rhythm, and Inbox MUST work with zero mandatory cloud database, login wall, telemetry, or remote API.
- **Authoritative Local Store (`flutter_app/`):** Drift SQLite (`personal_management.sqlite`, `schemaVersion => 18`) is the sole authoritative persistent store, paired with local recovery/quarantine and unencrypted SHA-256-verified `.daywell` (`format_version: 2`, `ADR-018`) export/restore plus `.daywellproject` (`formatVersion: 1`, `ADR-010`) exports. Browser `localStorage` and Web Preview persistence are retired (`ADR-020`).
- **Preserve User Data:** Never silently discard, overwrite, or reset user-created data. Follow established ledger, atomic migration, fail-closed validation, and recovery rules.
- **Civil Calendar Precision:** Date-only fields use canonical `YYYY-MM-DD` under `Africa/Addis_Ababa` (`UTC+3`, no DST); timestamps use UTC ISO-8601; Ethiopian calendar preserves 13 months with Pagume 5/6 leap accuracy (`year % 4 == 3`).

### Finance Invariants & Current Reality
- **Accepted Requirements (`ADR-003`):** Integer minor units (`cents`, `1 ETB = 100 cents`, zero floats), balanced double-entry `JournalEntry` postings ($\sum \text{Debits} == \sum \text{Credits}$), system control accounts (`SYSTEM_CONTROL_ACCOUNT_IDS`), immutable void/supersede correction chains (never fabricate income on opening-balance edits), safe deletion/archive guards, and Stage 2.2 strict ETB first-release currency isolation.
- **Accurate Current Status (Do Not Overclaim):**
  - **Recovery Stage 2.1** is **Implemented** and conditionally accepted.
  - **Existing Finance v7 architecture** is **Partially implemented**, with open defects and pending full CI/device verification.
  - **Recovery Stage 2.2 ETB currency isolation** is implemented in code but remains awaiting full CI verification & acceptance per `ADR-003`. **Never claim ETB isolation is complete and accepted.**

### UI Governance (`flutter_app/lib/ui/`)
- **One Canonical Design System:** Flutter Android (`DaywellTheme`, `DaywellTypography`, `context.daywellColors`, `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`) consumes **one** canonical design system sourced exclusively from `/shared_foundation/design_tokens.json`. Do not invent custom color palettes or duplicate component families.
- **Accepted UI Direction & Finance-Only Pilot Gate (`ADR-021`, `Planned` — Stage 1.1+ not started):** `ADR-021` (`accepted` 2026-12-17) authorizes classic iOS 15–18 visual design principles with Daywell's emerald/cream brand, phone-first portrait target (`<600dp`), preserved wide layouts (`>=600dp` / `>=840dp`), Android-native behavior (`PopScope`, permissions, notifications, `share_plus`, SAF pickers), strict exclusions (no Liquid Glass, SF Pro, SF Symbols, Apple branding, fake iOS chrome), and conditional Stage 1.7 dependency gates (`pull_down_button`, `flutter_slidable` only). Execution is restricted initially to the **Finance-only pilot** (`docs/ui-migration/finance-pilot-track.md`): keep all non-Finance modules and global shell transitions visually unchanged until the completed Finance APK is reviewed on the owner's phone and the owner explicitly approves expansion. Preserve `ADR-021` §6 tensions as open issues for Stages 1–3.
- **Mandatory Procedure Before Any UI Change or New Module:**
  1. Read `PROJECT_CONSTITUTION.md` (§2.4), `ADR-005`, `ADR-020`, `ADR-021`, `docs/ui-migration/finance-pilot-track.md`, `docs/architecture/ui-design-system.md`, and `docs/architecture/cross-platform-parity.md`.
  2. Inspect the existing implementations in `flutter_app/lib/ui/`.
  3. Preserve responsive layouts (`<600dp` bottom `NavigationBar` / `>=600dp` `NavigationRail` / `>=840dp` sidebars), accessibility targets (`48dp`), omitted bundled font fallbacks, and reusable `Daywell*` / `Finance*` primitives (new pilot components must coexist additively without restyling non-Finance modules).
  4. Consume canonical tokens (`DaywellTheme`, `DaywellTypography`, `context.daywellColors`) and shared primitives (`shared_ui_widgets.dart`)—never introduce raw Flutter `Color(0x...)` literals or unallowlisted `Colors.*` calls (`0` currently across all tracked Flutter UI files, enforced by `npm run check-ui`). Any future module automatically inherits this canonical design system.
  5. Update `docs/architecture/ui-design-system.md` in the same stage when UI contracts or tokens change.

### Backward Compatibility (Mandatory Going Forward — `ADR-007`)
- **Mandatory New-Work Standard (`PROJECT_CONSTITUTION.md` §2.11 & `ADR-007`):** Preserve backward compatibility for all new changes across database schemas (`AppDatabase.onUpgrade`), persisted models, backups/restores, snapshots/imports/exports, Shared Foundation contracts, and internal interfaces.
- **Data, Migration & Backup Discipline:** Review migration and persisted-data implications before changing schemas or contracts; preserve previously released unencrypted backup and canonical exchange formats until an explicit, approved deprecation decision retires them; test previous-version data/migrations where relevant; and fail safely on unsupported future versions (no arbitrary rolling version limit).
- **Breaking Changes & Historical Code:** Document and obtain explicit approval for any intentional breaking change (internal interface refactors are permitted when all in-repo consumers, implementations, and tests update together with verification). Do not perform unnecessary retroactive rewrites of untouched historical code; assess existing compatibility defects when modifying that area or when they pose material data-integrity or functionality risks.

---

## 5. Platform-Specific Engineering Directions

### Flutter Android (`flutter_app/`)
- Respect strict unidirectional layering: `core/` -> `domain/` -> `application/` -> `data/` & `services/` -> `ui/`.
- Keep `flutter_app/lib/domain/` free of Flutter widget and Drift/SQLite imports.
- UI widgets communicate via module controllers (`FinanceController`, `TasksController`, `ProjectsController`, `NotesController`, `CalendarController`, `InboxController`, `DailyRhythmController`, `NotificationsController`) or thin `AppStateManager` callbacks—never raw SQL from UI.
- **Isolation & Retired-Web Guard:** `flutter_app/lib/` and `flutter_app/pubspec.yaml` MUST NEVER import or bundle `/design_assets/`, and retired Web Preview artifacts (`src/`, `public/`, `index.html`, `vite.config.ts`, `tsconfig.json`) MUST NOT be reintroduced (`[retired-web-preview]` in `npm run check-architecture`).
- **Generated Files:** Never manually edit `flutter_app/lib/core/shared_foundation.dart`, `flutter_app/lib/core/shared_foundation_core.dart`, or Drift `*.g.dart` files. Run `npm run sync-foundation` after editing `/shared_foundation/*.json`, and `dart run build_runner` in Flutter environments when Drift/codegen changes.

### Node.js Governance Tooling (`scripts/`)
- Pure Node.js 22 ESM tooling (`scripts/*.mjs` and `scripts/tests/*.test.mjs`, zero third-party npm packages).

---

## 6. Same-Stage Documentation & Honest Verification

### Documentation Maintenance
When an authorized stage changes architecture, database schemas, shared foundation contracts, design tokens, or module boundaries, update the affected guides in `/docs/architecture/` and create/update ADRs in `/docs/architecture/decisions/` **within the same stage**.

### Verification & Reporting Standards
- **Only report checks you actually executed** in the current session (or verified directly from CI logs). Never fabricate test results, assume repository state, or claim unexecuted builds passed.
- **Local Container vs. CI Truth:**
  - Local container supports Node.js governance checks: `npm run check-foundation`, `npm run check-architecture`, `npm run check-migrations`, `npm run check-ui`, `npm test`, `npm run lint` (`check-foundation && check-architecture && check-migrations && check-ui && npm test`).
  - Local container does **not** install Flutter SDK, Dart, Java/Android SDK, or Android hardware/emulator (`flutter analyze`, `flutter test`, `dart format`, and Gradle APK builds run in `.github/workflows/android.yml`).
- Always separate **automated test evidence**, **static inspection**, and **unverified runtime/physical-device behavior** in final reports.

---

## 7. Instruction Discovery & Tool Behavior

- **`AGENTS.md`** follows the open repository instruction convention automatically discovered by compatible agents (e.g., Codex, Cursor, Windsurf, Google Jules, GitHub Copilot coding agent).
- Automated loading by external tools cannot be verified inside this local container; when working in tools that do not auto-load `AGENTS.md`, explicitly attach or reference `AGENTS.md` and `PROJECT_CONSTITUTION.md` at session start.
