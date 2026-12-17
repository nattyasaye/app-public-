# Daywell — GitHub Copilot Repository Instructions

> **Governance Stage:** 2 (Updated per [ADR-020](../docs/architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md) — Stage 3B.7)  
> **Primary Authority:** [`PROJECT_CONSTITUTION.md`](../PROJECT_CONSTITUTION.md)  
> **General Agent Entry Point:** [`AGENTS.md`](../AGENTS.md)

---

## 1. Before Suggesting or Writing Non-Trivial Code

1. Read [`PROJECT_CONSTITUTION.md`](../PROJECT_CONSTITUTION.md) and the relevant architecture docs under `/docs/architecture/`:
   - `overview.md` (topology, verified status, historical root-doc index)
   - `shared-foundation.md` (`/shared_foundation/*.json` & `sync-foundation`)
   - `data-and-persistence.md` (Drift SQLite v18, migrations, `.daywell` v2 SHA-256 backups)
   - `module-boundaries.md` (layering, controllers, repositories, Flutter isolation)
   - `ui-design-system.md` (5-level UI hierarchy, tokens, documented conflicts)
   - `cross-platform-parity.md` (Flutter Android capability summary & retired Web Preview archive)
   - `testing-standards.md` (Node governance checks vs. CI-only Flutter/Android checks)
   - `decisions/README.md` (`accepted` vs. `proposed` ADRs)
2. Inspect existing implementations before proposing replacements, new helpers, or new abstractions.

---

## 2. Authority Hierarchy & Conflict Resolution

### General Repository Authority (Strict Top-Down Order)
1. `PROJECT_CONSTITUTION.md` — Supreme engineering authority.
2. `accepted` ADRs in `/docs/architecture/decisions/ADR-*.md` — Binding approved architectural decisions beneath the constitution (**`proposed` ADRs such as `ADR-006` are not binding**).
3. `/docs/architecture/*.md` — Authoritative topic-specific architecture documentation, which must remain consistent with the constitution and accepted ADRs.
4. `/shared_foundation/*.json` — Canonical machine-readable contracts, tokens, and shared specifications within their defined domains.
5. `/design_assets/` — Approved visual references, subject to the dedicated 5-level UI authority hierarchy below.
6. Generated code & Flutter Android implementation (`flutter_app/lib/core/shared_foundation*.dart`, `flutter_app/`) — Must follow the applicable higher-level authorities.

Do **not** treat pre-constitution root Markdown files (`DEVELOPMENT_ROADMAP.md`, `FINANCE_UI_AUDIT.md`, `IMPLEMENTATION_CHECKLIST.md`, `IMPLEMENTATION_STATUS.md`, `PRODUCTION_APK_AUDIT.md`, `INSTALLED_STORAGE_AND_APK_SIZE_AUDIT.md`, `STORAGE_OPTIMIZATION_FAILURE_INVESTIGATION.md`) as overriding authority. `MAYBE_LATER.md` is the deferred backlog ledger.

### Dedicated 5-Level UI Source-of-Truth Hierarchy
1. Approved Daywell product and visual design decisions (Constitution §2.4 + accepted UI ADRs including `ADR-005`, `ADR-020`, and `ADR-021` Finance-only pilot scope)
2. Canonical shared design tokens (`/shared_foundation/design_tokens.json` & generated Dart `flutter_app/lib/core/shared_foundation*.dart` modules; TypeScript/CSS Web targets retired under `ADR-020`)
3. Historical screen specs and visual assets (`/design_assets/`: `07 · Finance` & mock status bars visually superseded at Level 1 > Level 3 for the Finance pilot; deferred live-module screens unchanged until expansion approval)
4. Shared UI component specs & interaction/validation contracts (`/docs/architecture/ui-design-system.md`, `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`)
5. Flutter Android UI implementation (`flutter_app/lib/ui/`)

**Conflict Rules:**
- If instructions conflict with `PROJECT_CONSTITUTION.md` or an `accepted` ADR, the Constitution and accepted ADR govern.
- If an architecture guide (`/docs/architecture/*.md`) conflicts with an `accepted` ADR, **identify the discrepancy, follow the accepted decision, and flag the documentation for correction**.
- **Never** silently rewrite or reinterpret an accepted decision.
- If two `accepted` ADRs conflict, or an ambiguity cannot be resolved using `PROJECT_CONSTITUTION.md`, **request clarification** instead of silently picking a convenient interpretation.

---

## 3. Core Architecture, Data & UI Rules

- **Architecture & Scope:** Work in small, dependency-ordered stages. Do not implement unrequested features, future roadmap stages, or `MAYBE_LATER.md` items. Do not add new dependencies without explicit justification and approval.
- **Generated-Code Boundaries:** Never manually edit `flutter_app/lib/core/shared_foundation_core.dart`, `flutter_app/lib/core/shared_foundation.dart`, or Drift `*.g.dart` outputs. Edit `/shared_foundation/*.json` and run `npm run sync-foundation` only when authorized.
- **Layer & Isolation Guard:**
  - Flutter (`flutter_app/lib/`): `core/` -> `domain/` -> `application/` -> `data/` & `services/` -> `ui/`. Keep `domain/` free of Flutter and Drift imports; never bundle `/design_assets/`, and never reintroduce retired Web Preview paths (`src/`, `public/`, `index.html`, `vite.config.ts`, `tsconfig.json`).
- **Offline-First & Persistence:** Zero mandatory cloud dependency. Drift SQLite (`schemaVersion => 18`) is Android's sole authoritative persistent store alongside `.daywell` (`format_version: 2`, `ADR-018`) unencrypted SHA-256 backups. Never silently discard, overwrite, or reset user-created data. Preserve non-destructive Drift SQLite upgrade safety.
- **Finance Status & Invariants (`ADR-003`):** Use integer minor units (`cents`, `1 ETB = 100 cents`), balanced double-entry postings, immutable void/supersede chains, and safe deletion/archive guards. **Accurate status:** Recovery Stage 2.1 is `Implemented` (conditionally accepted); Finance v7 is `Partially implemented` with open defects; Recovery Stage 2.2 ETB currency isolation is implemented in code and awaiting full CI verification & acceptance.
- **UI Governance (Mandatory Pre-Change Procedure):** Before modifying or creating Flutter UI: (1) read Constitution §2.4, `ADR-005`, `ADR-020`, `ADR-021`, `docs/ui-migration/finance-pilot-track.md`, `docs/architecture/ui-design-system.md`, and `docs/architecture/cross-platform-parity.md`; (2) inspect `flutter_app/lib/ui/`; (3) respect accepted `ADR-021` (`2026-12-17`, **Finance-only pilot**, `Planned` — Stage 1.1+ not started): classic iOS 15–18 visual design with Daywell's emerald/cream palette, phone-first portrait target (`<600dp`), preserved wide layouts (`>=600dp`/`>=840dp`), Android-native `PopScope`/permissions/notifications/SAF/`share_plus` behavior, strict exclusions (no Liquid Glass, SF Pro, SF Symbols, Apple branding, fake iOS chrome), conditional Stage 1.7 package gates (`pull_down_button`, `flutter_slidable` only), additive shared primitives, unchanged non-Finance modules & global shell until post-phone-review owner approval, and preserved open `ADR-021` §6 tensions; (4) preserve adaptive navigation, accessibility targets (`48dp`), and reusable `shared_ui_widgets.dart` / `finance_shared_widgets.dart` primitives; (5) consume canonical tokens (`DaywellTheme` / `context.daywellColors`) with zero `Color(0x...)` or unallowlisted `Colors.*` literals (`npm run check-ui`); and (6) ensure new modules inherit canonical tokens and primitives automatically.
- **Backward Compatibility (`ADR-007` & Constitution §2.11):** Preserve compatibility for all new changes across schemas, persisted models, backups/restores, snapshots/imports/exports, Shared Foundation contracts, and internal interfaces. Review migration and persisted-data impacts, preserve previously released unencrypted backup and canonical exchange formats until explicitly deprecated, test previous-version data where relevant, fail safely on unsupported future versions, and document/obtain approval for intentional breaking changes (internal interface refactors require updating all affected consumers/tests together). Avoid unnecessary retroactive rewrites of untouched historical code, assessing existing defects when touched or on material data-integrity/functionality risk.

---

## 4. Documentation, Assumptions & Verification

- **Same-Stage Doc Sync:** Update affected `/docs/architecture/` guides and `/docs/architecture/decisions/` ADRs in the same stage when architectural contracts, schemas, tokens, or module boundaries change.
- **Honest Claims:** Classify status using `Implemented`, `Partially implemented`, `Planned`, `Deprecated`, or `Unverified`. Clearly flag assumptions and unverified items.
- **Verification Discipline:** Report only checks actually executed (`npm run check-foundation`, `npm run check-architecture`, `npm run check-migrations`, `npm run check-ui`, `npm test`, `npm run lint` in Node environments; `flutter analyze`, `flutter test`, `dart format`, and Gradle APK builds in Flutter/CI environments). Never claim Flutter/Android device behavior passed unless executed on-device or in verified CI.

---

## 5. Discovery & Scope Note

- `.github/copilot-instructions.md` is GitHub Copilot's standard repository-wide instruction file (applied across Copilot Chat, supported IDEs, and Copilot Coding Agent on GitHub.com).
- Live Copilot instruction ingestion is **unverified** inside this local workspace container.
- Governance Stage 2 intentionally uses a single repository-wide file rather than path-specific `.github/instructions/*.instructions.md` files.
