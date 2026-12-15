# Daywell — Module Boundaries & Cross-Module Contracts

> **Purpose:** Defines clean architectural layering, ownership per domain module, platform service abstractions, and coupling restrictions for Flutter Android (`flutter_app/`).  
> **Governed By:** [PROJECT_CONSTITUTION.md](../../PROJECT_CONSTITUTION.md) (Sections 2.2 & 2.10) and [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md)

---

## 1. Layer Dependency Rules

```
  Presentation (flutter_app/lib/ui/screens/, ui/shell/, ui/widgets/)
         │
         ▼  (reads state & dispatches user intents)
  Application  (flutter_app/lib/application/<module>/*_controller.dart + *_state.dart)
         │
         ├───────────────────────────┐
         ▼                           ▼
  Domain (pure business rules,   Data & Platform Services
   models, repo contracts)        (Drift repositories, coordinator, backup, notifications)
         ▲                           │
         └───────────────────────────┘  (Data implements Domain contracts; Domain never imports Data/UI)
```

### Mandatory Boundary Rules
1. **Domain Layer Purity**: Code under `flutter_app/lib/domain/` MUST contain zero Flutter widget imports and zero Drift/SQLite imports.
2. **Presentation Decoupling**: Flutter UI screens and widgets MUST communicate through module controllers (`FinanceController`, `TasksController`, `ProjectsController`, `NotesController`, `CalendarController`, `InboxController`, `DailyRhythmController`, `NotificationsController`) or thin `AppStateManager` callbacks—never executing raw SQL queries or multi-table DB transactions from widgets.
3. **Thin Composition Root (`AppStateManager`)**: Located in `flutter_app/lib/ui/app_state.dart`, `AppStateManager` initializes `AppDatabase`, runs recovery/startup coordination, wires the 8 controllers (`FinanceController`, `TasksController`, `ProjectsController`, `NotesController`, `CalendarController`, `InboxController`, `DailyRhythmController`, `NotificationsController`) + `DriftSearchRepository`, initializes `NotificationsController` ahead of `TasksController` and `CalendarController` during rehydration so notification policy & permission state is live for startup schedule reconciliation, reactively re-syncs Tasks/Calendar schedules when notification preferences or permission status change, coordinates cross-module Finance ledger reconfirmation observers into `DailyRhythmController`, and delegates notification permission/preference workflows cleanly. It holds zero duplicated mutable entity lists; read-only legacy adapter classes (`TaskModel`, `ProjectModel`, `NoteModel`, `InboxItemModel`) remain isolated for compatibility.
4. **Repository Ownership**: Every write table belongs to a single domain repository. `DriftProjectsRepository` (`IProjectsRepository`) owns Projects, `ProjectTrackingBlocks`, and `ProjectTrackingRecords` mutations (while coordinating bottom-up child cleanup and `Tasks.projectId` detachment on project deletion), leaving Tasks and Milestones orchestration inside `DriftTasksRepository` / `TasksController`. `DriftSearchRepository` reads read-only projections across `InboxItems`, `Tasks`, `Notes`, `CalendarEvents`, `FinancialCommitments`, `AccountsTable`, `JournalEntriesTable`, and `DebtsTable` + `PartiesTable`.
5. **Automated Boundary & Web-Retirement Enforcement (`Implemented`)**: `npm run check-architecture` ([`scripts/check_architecture_boundaries.mjs`](../../scripts/check_architecture_boundaries.mjs), chained into `npm run lint` and CI) parses Dart directives without being tripped by comments or string literals, enforcing domain purity (`flutter_app/lib/domain/`), layer isolation (`application`, `data`, `services`, `presentation`, `core`), `pubspec.yaml` asset isolation (no `/design_assets/` or `src/` bundling), and the `[retired-web-preview]` guard prohibiting reintroduction of `src/`, `public/`, `index.html`, `vite.config.ts`, or `tsconfig.json`.
   - **Narrow Allowlist Exceptions ([`scripts/architecture_allowlist.json`](../../scripts/architecture_allowlist.json)):** Wildcards/globs are rejected; only exact documented edges are allowlisted today: `flutter_app/lib/ui/app_state.dart` (thin composition root wiring `AppDatabase`/repositories including `DriftProjectsRepository` and `DriftDailyRhythmRepository`), `flutter_app/lib/ui/shell/daywell_shell_status_view.dart -> RawDatabaseRecoveryExporter` (legacy startup recovery diagnostic edge), and `flutter_app/lib/core/shared_foundation_bridge.dart -> AppStateManager / DoubleEntryEngine` (pre-existing legacy core bridge).

---

## 2. Verified Module Inventory

*(Note: Web Preview hosts under `src/` were retired in Stage 3B.7 per [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md).)*

| Module | Flutter Domain / App / Data | Flutter UI Host | Status |
| :--- | :--- | :--- | :--- |
| **Finance** | `domain/finance/` (`double_entry_engine.dart`, `finance_contracts.dart`, `finance_models.dart`, `financial_engine.dart`, `recurring_engine.dart`, `finance_sms_models.dart`, `finance_sms_parsers.dart`, `finance_sms_inbox_scanner.dart`) · `FinanceController` · `DriftFinanceRepository` · `AndroidSmsInboxService` (`SmsInboxBridge`/`SmsInboxScanWorker`/`SmsImmediateScanWorker`/`SmsReceivedBroadcastReceiver`) | `FinanceView` (`FinanceWorkspaceNavPanel` + `FinanceWorkspaceContentHost` + `finance_shared_widgets.dart`) + `Overview`, `Transactions`, `Accounts`, `Reports`, `More`, `PeopleBalancesWorkspace`, `FinanceSetupWizard`, `FinanceComposerSheet`, `FinanceSmsDraftsSheet`, `FinanceTransactionDetailSheet` | **Partially implemented** — Recovery Stage 2.1 is implemented and conditionally accepted; Stage 2.2 ETB isolation, People & Balances, Stage 2B–2E.2, Stage 3B.2–3B.4B SMS Drafts/Splits/Lending/Repayment, and Stage 5–6 Android SMS inbox/WorkManager scanning are implemented in code (**CI-pending**); existing Finance v7 has open defects and awaits full CI & device verification (Stage 3B.5 recovery & Stage 4 fee semantics deferred). |
| **Tasks & Projects** | `domain/tasks/` (`task_models.dart`, `task_recurrence_engine.dart`, `task_reminder_engine.dart`, `task_calendar_engine.dart`, `task_summary_engine.dart`, `daily_planning_engine.dart`) · `TasksController` · `DriftTasksRepository` · `domain/projects/` (`project_models.dart`, `project_contracts.dart`, `progress_engine.dart`, `project_package_codec.dart`) · `ProjectsController` · `DriftProjectsRepository` · `ProjectPackageIoService` | `TasksView` (`Tasks`, `MyDayPlanningView`, `ProjectsWorkspaceTab`), `ProjectsWorkspaceScreen`, `ProjectDetailScreen`, `ProjectFormSheet`, `ProjectImportDialog`, `DashboardView` (`DashboardTasksSection`, `DashboardProjectProgressSection`) | **Implemented in Code / Unverified** locally pending CI (`flutter analyze`, `flutter test`, `build_runner`, `MainActivity` SAF `MethodChannel`). |
| **Notes** | `domain/notes/` (`note_models.dart`, `note_folder_models.dart`, `note_folder_tree.dart`, `note_contracts.dart`, `note_document_codec.dart`, `note_helpers.dart`, `note_markdown.dart`, `note_editor_formatting.dart`, `note_links.dart`, `task_notes_helpers.dart`) · `NotesController` · `DriftNotesRepository` (`INotesRepository`, `INotesFolderRepository`, v17) | `NotesView` (`NotesWorkspaceNavPanel` nested folders & pinned shortcuts, wide/mobile detail editor, `DaywellAppFlowyNoteEditor` / `AppFlowyEditor` 6.2.0, `DaywellNotesFormattingToolbar`, `DaywellAppFlowyDocumentAdapter` / `DaywellAppFlowyMarkdownCodec` / `DaywellAppFlowyTheme`) | **Implemented in Code / Unverified** locally pending CI (Stages 8, N1.4–N7.1, & Stage 3E nested folder navigation/move/safe-delete/pinning CI-pending). |
| **Calendar** | `domain/calendar/` (`calendar_reminder_engine.dart`, etc.) + `domain/tasks/task_calendar_engine.dart` · `CalendarController` · `DriftCalendarRepository` (v14) | `CalendarView` (Month / Week / Day / Agenda, Gregorian / Ethiopian 13-month grid, Month/Year Jump, Event CRUD, `TaskCalendarEngine` overlay, `DailyRhythmCalendarDetailCard`; `CalendarPlaceholderView` kept solely for unit-test compatibility) | **Implemented in Code / Unverified** locally pending CI (`CalendarView`, `CalendarReminderEngine`, v14 repository). |
| **Inbox & Quick Capture** | `domain/inbox/` · `InboxController` · `InboxRepository` | `QuickCaptureDialog` + Android `MethodChannel('com.example.personalmanagement/quick_capture')` | **Implemented in Code / Unverified** locally pending CI. |
| **Daily Rhythm (Stages A–D & Stage 2)** | `domain/daily_rhythm/` (`daily_rhythm_models.dart`, `daily_rhythm_contracts.dart`, `daily_rhythm_engine.dart`, `daily_rhythm_workflows.dart`) · `DailyRhythmController` · `DriftDailyRhythmRepository` (`daily_rhythm_days` v12) | `DailyFaithCheckInCard` (`MoreView`), `DailyTaskReviewCard` (`TasksView` & `MyDayPlanningView`), `DailyFinanceCloseCard` (`FinanceTransactionsTab`), `DailyRhythmDashboardCard` (`DashboardView`), Calendar markers + `DailyRhythmCalendarDetailCard` (`CalendarView`) | **Implemented in Code / Unverified** locally pending CI. |
| **Search** | `DriftSearchRepository` (`ISearchRepository`) · `NoteDomainHelpers.matchesNoteSearchQuery` | Exposed via controller/search helpers (`NotesView` `requestedNoteFocus` & `onRegisterPendingSaveFlush`) | **Partially implemented** (Unified SQLite search repository exists without a standalone global search screen). |

---

## 3. Platform Service Contracts (`/flutter_app/lib/core/interfaces/platform_service_interfaces.dart`)

| Abstract Contract | Intended Responsibility | Current Implementation Status |
| :--- | :--- | :--- |
| `INotificationService` / `INotificationCoordinator` | Centralized local offline notifications, Android 13+ permission diagnostics, 6 restrained channels across 5 categories (`tasks`, `calendar`, `finance`, `smsDrafts`, `dailyRhythm`), quiet hours, duplicate suppression, and tap routing | **Implemented in Code / Unverified on Android CI (Stages N1–N2.1)** — `NotificationPolicyEngine` (`domain/notifications/`), `NotificationsController` (`application/notifications/`), `LocalNotificationService` (`services/notifications/`), and `NotificationPlatformBridge.kt` (`MethodChannel('com.example.personalmanagement/notifications')`) centralize initialization, all 6 channels, 5-state permission diagnostics, `Africa/Addis_Ababa` quiet-hours evaluation, duplicate suppression, stale OS reminder cleanup, rolling Tasks/Calendar OS `zonedSchedule`, and tap routing. |
| `IBackupService` | Archive export, restore & inspection API | **Planned / Interface-only** — `DaywellBackupService` implements unencrypted `.daywell` (`format_version: 2`) JSON envelope creation, SHA-256 validation, and legacy encrypted rejection (`BackupView`), not the `IBackupService` file interface. |
| `ISecureStorageService` | Android Keystore / iOS Keychain secrets | **Planned / Interface-only** — `flutter_secure_storage` package is declared in `pubspec.yaml` and used for theme preference, with no `ISecureStorageService` wrapper class in `flutter_app/lib/`. |
| `IWidgetSyncService` | Home-screen Quick Capture & Today widgets | **Planned / Interface-only** — No implementing class exists yet. |
| `ISmsInboxService` | Read-only Android SMS inbox access, ~24h WorkManager background scanning, & immediate `SMS_RECEIVED` broadcast permission/handoff | **Implemented in Code / Unverified** — `AndroidSmsInboxService` bridges Flutter `MethodChannel('com.example.personalmanagement/sms_inbox')` to `SmsInboxBridge`, `SmsInboxScanWorker`, `SmsReceivedBroadcastReceiver`, and `SmsImmediateScanWorker`; Flutter/Android CI & physical device execution pending. |

---

## 4. Extensibility Rules for Future Modules

Adding a future standalone module (such as standalone **Goals**, **Relationships**, or **Habits**) MUST follow this exact checklist without restructuring `/docs/architecture/`:
1. Define canonical entity contracts in `/shared_foundation/schema_contracts.json` and run `npm run sync-foundation`.
2. Add normalized tables and atomic migrations in `AppDatabase`, plus an isolated repository implementing a pure-domain contract.
3. Add an immutable state class + `ChangeNotifier` controller registered in `AppStateManager`.
4. Add Flutter UI screens using shared `DaywellTheme` tokens and `/flutter_app/lib/ui/widgets/` primitives, inheriting `design_tokens.json` with `0` `Color(0x...)` or `Colors.*` literals (`npm run check-ui`).
5. Update `module-boundaries.md`, `data-and-persistence.md`, `ui-design-system.md`, and `cross-platform-parity.md` in the same stage.
