# Daywell — System Architecture Overview

> **Document Role:** Authoritative top-level map of Daywell's Flutter Android architecture, verified implementation status, historical document index, and `/docs/architecture/` suite.  
> **Governed By:** [PROJECT_CONSTITUTION.md](../../PROJECT_CONSTITUTION.md), [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md), and [ADR-021](./decisions/ADR-021-ios-design-principles-ui-migration.md) (`accepted` 2026-12-17, **Finance-only UI pilot** initially)

---

## 1. High-Level System Topology

Per [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md), **Flutter Android (`flutter_app/`) is the sole supported Daywell application**, fed by the canonical `/shared_foundation/` specification layer. The earlier browser-based Web Preview (`src/`) is permanently retired (`Deprecated`).

```
┌────────────────────────────────────────────────────────────────────────────┐
│                   CANONICAL SPECIFICATION LAYER                            │
│  /shared_foundation/                                                       │
│   ├── design_tokens.json (v1.1.0)                                          │
│   ├── business_rules.json (v1.0.0; Finance, Tasks, Calendar, Daily Rhythm, │
│   │                       Notes & Projects rules)                          │
│   ├── schema_contracts.json (v2.0.0, schemaVersion: 18)                    │
│   ├── canonical_seed_database.json (schemaVersion: 5; clean seed + cats)   │
│   └── calendar_test_vectors.json (Ethiopian <-> Gregorian reference cases) │
└─────────────────────┬──────────────────────────────────────────────────────┘
                      │  npm run sync-foundation (scripts/sync_foundation.mjs)
                      ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  FLUTTER ANDROID APPLICATION (/flutter_app/lib/)                           │
│                                                                            │
│  • core/        (SharedFoundation, Tokens, Ethiopian Date, Platform APIs)  │
│  • domain/      (Finance v7 + SMS, Tasks, Projects, Notes, Calendar,       │
│                  Daily Rhythm, Notifications, Inbox)                       │
│  • application/ (8 ChangeNotifier Controllers + Immutable State)           │
│  • data/        (Drift SQLite v18, 28 tables, Repositories, Coordinator,   │
│                  RawDatabaseRecoveryExporter)                              │
│  • services/    (DaywellBackupService .daywell v2, FinanceExportService,   │
│                  ProjectPackageIoService, LocalNotificationService,        │
│                  AndroidSmsInboxService)                                   │
│  • ui/          (M3 DaywellTheme, Daywell* & Finance* Shared Widgets,      │
│                  Adaptive Shell, Module Screens; Planned ADR-021 classic   │
│                  iOS 15–18 visual pilot in Finance only)                   │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Actual vs. Intended Architecture Inventory

Per [PROJECT_CONSTITUTION.md](../../PROJECT_CONSTITUTION.md), every module and subsystem is classified by what is **verified in source code today**, separating real behavior from partial scaffolds or future plans.

| Capability / Area | Status | Verified Reality in Repository | Authoritative Detail |
| :--- | :--- | :--- | :--- |
| **Shared Foundation Specs & Codegen** | **Implemented** | `scripts/sync_foundation.mjs` validates `design_tokens.json` (`v1.1.0`), `business_rules.json` (`v1.0.0`), `schema_contracts.json` (`v2.0.0`, `schemaVersion: 18`), `canonical_seed_database.json`, and `calendar_test_vectors.json`, and generates `flutter_app/lib/core/shared_foundation_core.dart` and `flutter_app/lib/core/shared_foundation.dart`. *(Legacy TS/CSS targets retired by `ADR-020`.)* | [shared-foundation.md](./shared-foundation.md) |
| **Dual Ethiopian-Gregorian Date Engine** | **Implemented** *(Flutter CI pending)* | `flutter_app/lib/core/date/` implements `EthiopianDate`, `EthiopianCalendar`, `CalendarDate`, and `EthiopiaClock` (`UTC+3` Addis Ababa, 13 months, Pagume 5/6 leap rule), tested against `calendar_test_vectors.json`. | [shared-foundation.md](./shared-foundation.md) |
| **Drift SQLite Database (Schema v18)** | **Implemented in Code** *(Flutter execution & `build_runner` CI pending)* | `AppDatabase` (`schemaVersion => 18`) defines 28 tables (`v9` Projects tracking, `v10` `DailyPlanningEntries` + Task fields, `v11` Notes links, `v12` `DailyRhythmDays`, `v13` local-only `SmsDraftsTable`, `v14` `CalendarEvents.location`/`recurrence`, `v15` canonical AppFlowy Document JSON `Notes.content`, `v16` nullable `DebtsTable.partyId`, `v17` `NotesFolders` + `Notes.folderId`, `v18` Stage P3 `PartiesTable`/`DebtsTable` extensions + `idx_settlement_allocations_debt_id`), `V6LedgerMigrator`, `V7LedgerHardener`, transactional `onUpgrade`, fail-closed `from > to` guard, `DatabasePersistenceCoordinator`, and `RawDatabaseRecoveryExporter`. Verified statically by `npm run check-migrations`. | [data-and-persistence.md](./data-and-persistence.md) |
| **Finance Module (v7 Double-Entry + Safe Harbor + People & Balances + Stage 5–6 SMS)** | **Partially implemented** | **Recovery Stage 2.1** is **Implemented** and conditionally accepted (integer-cents ledger scaffold, `SYSTEM_CONTROL_ACCOUNT_IDS`, immutable void/correction patterns). **Stage 2.2 Strict ETB Isolation**, **Stage A–F4**, **Stage P3–P5 People & Balances**, **Stage F11C Workspace Shell**, **Stage 1 Finance UX Simplification**, **Stage 2B–2E.2 Unified Transactions**, **Stage 3B.2–3B.4B SMS Drafts/Splits/Lending/Repayment**, and **Stage 5–6 Android SMS Draft Foundation & WorkManager scanning** are implemented in Flutter code (**CI-pending**). Remaining Finance v7 defects and open CI/device verification keep overall status **Partially implemented**. | [module-boundaries.md](./module-boundaries.md), [data-and-persistence.md](./data-and-persistence.md), [cross-platform-parity.md](./cross-platform-parity.md) |
| **Tasks & Projects Modules** | **Implemented in Code** *(Flutter CI pending)* | `TasksController` + `DriftTasksRepository` (`Tasks`, `Milestones`, `DailyPlanningEntries`, `TasksView`, `MyDayPlanningView`) and `ProjectsController` + `DriftProjectsRepository` (`Projects`, `ProjectTrackingBlocks`, `ProjectTrackingRecords`, `ProjectsWorkspaceScreen`, `ProjectDetailScreen`, Stage 3 `.daywellproject` portability). | [cross-platform-parity.md](./cross-platform-parity.md) |
| **Notes Module (AppFlowy Editor + Nested Folders)** | **Implemented in Code** *(Flutter CI pending)* | `NotesController` + `DriftNotesRepository` (`v15` AppFlowy Document JSON, `v17` `NotesFolders` nested folder tree) + `NoteDocumentCodec` + `NotesView` + `NotesWorkspaceNavPanel` + `DaywellAppFlowyNoteEditor` (`AppFlowyEditor` 6.2.0) + `DaywellNotesFormattingToolbar` + Stage 3E nested folder/note move, safe delete, breadcrumbs & pinned shortcuts. | [cross-platform-parity.md](./cross-platform-parity.md) |
| **Calendar Module** | **Implemented in Code** *(Flutter CI pending)* | `CalendarView` wired into `MainDaywellScreen` over `CalendarController` + `DriftCalendarRepository` (v14) + `TasksController` + `TaskCalendarEngine`, offering `Month`/`Week`/`Day`/`Agenda` views, `Gregorian`/`Ethiopian` 13-month grid, Month/Year jump, `DailyRhythmCalendarDetailCard`, and rolling OS `zonedSchedule` reminders via `CalendarReminderEngine` & `INotificationCoordinator`. | [cross-platform-parity.md](./cross-platform-parity.md) |
| **Daily Rhythm & Notifications** | **Implemented in Code** *(Android CI & device pending)* | `DailyRhythmController` + `DriftDailyRhythmRepository` (`DailyRhythmDays` v12) + `DailyFaithCheckInCard`/`DailyTaskReviewCard`/`DailyFinanceCloseCard`/`DailyRhythmDashboardCard`; `NotificationsController` + `LocalNotificationService` + `NotificationPlatformBridge.kt` across 6 Android notification channels. | [module-boundaries.md](./module-boundaries.md), [cross-platform-parity.md](./cross-platform-parity.md) |
| **Inbox & Quick Capture** | **Implemented in Code** *(Flutter CI pending)* | `InboxController` + `InboxRepository` + `QuickCaptureDialog` + Android share-intent `MethodChannel` listener. | [cross-platform-parity.md](./cross-platform-parity.md) |
| **Design Token Consumption** | **Implemented** | Canonical `design_tokens.json` -> `SharedDesignTokens` + `DaywellTheme` / `context.daywellColors` + `flutter_app/lib/ui/widgets/`. All tracked Flutter UI files have **`0` raw `Color(0x...)` and `0` unallowlisted `Colors.*` literals**, enforced locally and in CI by `npm run check-ui`. | [ui-design-system.md](./ui-design-system.md) |
| **Finance-Only iOS UI Pilot (`ADR-021`)** | **Planned** *(Stage 0 & 1.1 Preflight docs recorded; Stage 1.1+ not started)* | Accepted `ADR-021` (`2026-12-17`) authorizes classic iOS 15–18 visual design strictly in Finance (preserving Android-native behavior, emerald/cream brand, phone-first portrait target & wide layouts, strict Apple-IP/Liquid Glass exclusions, and conditional Stage 1.7 dependency gates for `pull_down_button`/`flutter_slidable`). Non-Finance modules and global shell stay visually unchanged until post-pilot Android phone review and explicit owner approval. | [ADR-021](./decisions/ADR-021-ios-design-principles-ui-migration.md), [finance-pilot-track.md](../ui-migration/finance-pilot-track.md) |
| **Unencrypted `.daywell` v2 Backup & Restore** | **Implemented in Code** *(Flutter CI pending)* | `DaywellBackupService` + `BackupView` support 1-tap unencrypted `.daywell` (`format_version: 2`) JSON envelopes verified via canonical SHA-256 over canonical snapshots (`schemaVersion: 5`, `snapshotFormatVersion: 2`, `databaseSchemaVersion: 18`), rejecting legacy encrypted v1 `.daywell` files fail-closed (`unsupportedEncryptedBackup`). | [data-and-persistence.md](./data-and-persistence.md) |
| **Platform Service Interfaces** | **Partially implemented** | `INotificationService`/`INotificationCoordinator` (`LocalNotificationService`) and `ISmsInboxService` (`AndroidSmsInboxService`) are implemented in code (CI-pending). `ISecureStorageService`, `IBackupService`, and `IWidgetSyncService` remain planned interfaces. | [module-boundaries.md](./module-boundaries.md) |
| **Google AI Studio Web Preview (`src/`, `public/`, Vite/React/TS)** | **Deprecated** *(Retired by `ADR-020`)* | Permanently retired and removed from the repository in Stage 3B.7 so Flutter Android is the sole maintained Daywell client. Non-essential Web-only UI differences are archived in [cross-platform-parity.md](./cross-platform-parity.md). | [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md) |
| **Android APK R8 Shrinking** | **Partially implemented / Conflicting Docs** | `flutter_app/android/app/proguard-rules.pro` exists and `.github/workflows/android.yml` builds signed ARM64 release APKs; `flutter_app/android/app/build.gradle` sets `minifyEnabled false` and `shrinkResources false`. | [testing-standards.md](./testing-standards.md) |

---

## 3. Historical & Root Documentation Status Index

All pre-existing Markdown documents at repository root are **preserved untouched** for historical auditability per Governance Stage 1 rules. They are NOT authoritative over `PROJECT_CONSTITUTION.md` or `/docs/architecture/`.

| Root File | Original Purpose / Date | Current Governance Status | Superseded By / Notes |
| :--- | :--- | :--- | :--- |
| `/DEVELOPMENT_ROADMAP.md` | Early multi-phase feature & architecture roadmap | **Deprecated / Superseded** | Replaced by `PROJECT_CONSTITUTION.md`, [overview.md](./overview.md), and [cross-platform-parity.md](./cross-platform-parity.md). Contains early `localStorage` & pre-v7 assumptions. |
| `/FINANCE_UI_AUDIT.md` | Pre-Stage-4 Finance Web vs. Flutter audit (2026-11-10) | **Deprecated / Superseded** | Outdated: audited an earlier `finance_view.dart` before the modular `flutter_app/lib/ui/screens/finance/` workspace and Web Preview retirement (`ADR-020`). |
| `/IMPLEMENTATION_CHECKLIST.md` | Early architecture checklist (2026-11-10) | **Deprecated / Superseded** | Historical Phase 0/Stage 1 checklist (`schemaVersion: 3` era). Current reality is tracked in [data-and-persistence.md](./data-and-persistence.md) and [module-boundaries.md](./module-boundaries.md). |
| `/IMPLEMENTATION_STATUS.md` | Running log of Batches 5–6, early UI parity, and CI fixes (2026-11-10) | **Historical / Partially Superseded** | Preserved as historical changelog. |
| `/PRODUCTION_APK_AUDIT.md` | Stage 2 dummy-data removal & clean initialization audit (2026-11-11) | **Historical Reference** | Preserved as Stage 2 audit log. Clean-init and `KnownSeedIds` rules live in [shared-foundation.md](./shared-foundation.md) and [data-and-persistence.md](./data-and-persistence.md). |
| `/INSTALLED_STORAGE_AND_APK_SIZE_AUDIT.md` | APK 3-tier size baseline & debug vs. release investigation (2026-11-11) | **Historical Reference (Partially Inaccurate vs. Current Gradle)** | Explains fat debug APK vs. ARM64 release math, though live `flutter_app/android/app/build.gradle` sets `minifyEnabled false` and `shrinkResources false`. |
| `/STORAGE_OPTIMIZATION_FAILURE_INVESTIGATION.md` | Container vs. GitHub sync & CI `kernel_blob.bin` bleed analysis (2026-11-11) | **Historical Reference (Partially Inaccurate vs. Current Gradle)** | Explains CI isolation fixes, though live `flutter_app/android/app/build.gradle` does not enable R8 `minifyEnabled true`. |
| `/MAYBE_LATER.md` | Permanent bucket list of deferred, experimental, & excluded features | **Active Feature Backlog (Partially Outdated in Section F)** | Preserved as the backlog ledger under Constitution Section 2.10. |

---

## 4. Authoritative Documentation Map (`/docs/architecture/`)

| Document | Scope |
| :--- | :--- |
| [overview.md](./overview.md) | This file: system topology, verified status inventory, root doc status index. |
| [shared-foundation.md](./shared-foundation.md) | `/shared_foundation/*.json` specs, `sync_foundation.mjs` Dart generator, date & currency specs. |
| [data-and-persistence.md](./data-and-persistence.md) | Drift SQLite v18 schema (28 tables), migrations, coordinator, recovery, `.daywell` v2 SHA-256 backup format, local-only SMS draft isolation. |
| [module-boundaries.md](./module-boundaries.md) | Layering, 8 controllers, repositories, platform interfaces, cross-module & Flutter isolation contracts. |
| [ui-design-system.md](./ui-design-system.md) | 5-tier UI authority hierarchy (`ADR-005`, `ADR-020`, `ADR-021`), theme/tokens, shared primitives & patterns, `/design_assets/` pilot classification, open Stage 1–3 tensions. |
| [cross-platform-parity.md](./cross-platform-parity.md) | Flutter Android capability status summary, Finance UI pilot scope (`ADR-021`), & Stage 3B.7 archive of the retired Web Preview. |
| [testing-standards.md](./testing-standards.md) | Pure-Node governance suites (`npm test`, `npm run lint`), Flutter CI tests, APK pipeline, and verification limits. |
| [decisions/README.md](./decisions/README.md) | ADR index (`ADR-001`–`ADR-021`), status definitions, and template for architectural decisions. |
| [../ui-migration/finance-pilot-track.md](../ui-migration/finance-pilot-track.md) | Owner-approved Finance-only UI migration pilot roadmap, isolation safeguards, and phone-review expansion gate. |
