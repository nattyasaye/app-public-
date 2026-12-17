# Daywell — Testing, Verification & Build Governance Standards

> **Status Legend:** `Implemented` | `Partially implemented` | `Planned` | `Deprecated` | `Unverified`  
> Governed by [PROJECT_CONSTITUTION.md](../../PROJECT_CONSTITUTION.md) §2.8, [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md), and [ADR-021](./decisions/ADR-021-ios-design-principles-ui-migration.md) (`accepted` 2026-12-17, Finance-only UI pilot initially).

---

## 1. Two Verification Environments (Local Container vs. GitHub Actions CI)

Daywell runs pure-Node.js repository governance checks (`node --test` and `scripts/*.mjs`) locally and in CI, while Flutter/Dart analysis, Drift code generation, native Dart tests, and release APK builds run in GitHub Actions CI (`flutter_app/`). Understanding which checks run where prevents false confidence:

| Capability / Tool | Local Workspace Container | GitHub Actions CI (`.github/workflows/android.yml`) |
| :--- | :--- | :--- |
| **Node.js `22` (`node --test`, `npm run check-*`)** | **Available** — zero external npm deps; runs locally and fast | **Available** — Node.js `22` (`test` job) |
| **Flutter SDK (`3.32.8`) & Dart** | **NOT INSTALLED** (`which flutter dart` missing) | **Available** — `subosito/flutter-action@v2` (`3.32.8`, stable) |
| **Java 17 / Android SDK / Gradle APK Build** | **NOT INSTALLED** | **Available** — builds & signs `arm64-v8a` release APK (`build-release` job) |
| **Physical Android Device / Emulator** | **Unavailable** | **Unavailable** (automated APK signature check only; no instrumentation/device run) |

---

## 2. Verified Node.js Governance & Shared Foundation Test Suite

All repository governance scripts and tests use **Node.js 22 built-in modules only** (`dependencies: {}`, `devDependencies: {}` in `package.json`; legacy `tsx` / `vite` / `tsc` / `src/domain/*.test.ts` suites were retired in Stage 3B.7 per [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md)):

- **Runner:** `npm test` → `node --test scripts/tests/*.test.mjs` ([`package.json`](../../package.json))
- **Foundation Freshness & Contract Gate:** `npm run check-foundation` → `node scripts/sync_foundation.mjs --check` (non-mutating Dart codegen freshness check for `flutter_app/lib/core/shared_foundation_core.dart` & `shared_foundation.dart`, 5-file JSON schema validation, Git-diffed `ADR-007` baseline non-regression + accepted-ADR validation, and `AppDatabase.schemaVersion == 18` guard)
- **Architecture Boundary & Web-Retirement Gate:** `npm run check-architecture` → `node scripts/check_architecture_boundaries.mjs` (Dart layer imports, narrow allowlist manifest, `pubspec.yaml` asset isolation, and `[retired-web-preview]` check blocking `src/`, `public/`, `index.html`, `vite.config.ts`, `tsconfig.json`)
- **Migration Compatibility Gate:** `npm run check-migrations` → `node scripts/check_migration_compatibility.mjs` (static verification of `AppDatabase.schemaVersion >= 18`, explicit fail-closed `if (from > to) { throw ...; }` guard at the top of `onUpgrade`, absence of nonexistent Drift `onDowngrade`, ascending `from < 2..18` + sequential upgrade steps, forbidden `fallbackToDestructiveMigration`, and required delegates)
- **UI Consistency & Design-Token Gate:** `npm run check-ui` → `node scripts/check_ui_consistency.mjs` (verifies `design_tokens.json` parity against `flutter_app/lib/core/shared_foundation.dart`; blocks raw `Color(0x...)` literals and unallowlisted/exceeding `Colors.*` across all 89 `flutter_app/lib/ui/**/*.dart` files via `scripts/ui_consistency_allowlist.json`; verifies all 16 canonical `Daywell*` primitive families in `flutter_app/lib/ui/widgets/`)
- **Verification Lint:** `npm run lint` → `npm run check-foundation && npm run check-architecture && npm run check-migrations && npm run check-ui && npm test`
- **Last Locally Verified Run:** Re-verified in Stage 3B.7 (`npm test`, `npm run lint`, all 4 `check-*` gates passing locally on Node 22; Flutter `build_runner`, `dart format`, `flutter analyze`, and `flutter test` remain **Unverified locally — pending CI**).

### Inventory of Pure-Node Governance Test Files (`scripts/tests/`)

| Focus Area | Verified Test Files (`node --test`) |
| :--- | :--- |
| **Shared Foundation Freshness, Baseline & `schemaVersion` Alignment** | `scripts/tests/foundation_governance.test.mjs` |
| **Dart Layer Boundaries, Retired-Web Guard & Drift SQLite Migration Monotonicity** | `scripts/tests/architecture_and_migrations_governance.test.mjs` |
| **Flutter Design-Token Parity, Color Allowlist & 16 `Daywell*` Primitives** | `scripts/tests/ui_consistency_governance.test.mjs` |

*(Historical TypeScript suites under `src/domain/*.test.ts` were retired with the Web Preview in Stage 3B.7 per [ADR-020](./decisions/ADR-020-retire-web-preview-flutter-sole-app.md); all domain, ledger, calendar, notes, projects, backup, and UI logic continues to be tested directly in Dart under `flutter_app/test/`.)*

---

## 3. Flutter / Dart Test Suite (CI-Executed; Local Status: `Unverified`)

Because Flutter/Dart is not installed in the local workspace container, Dart tests and `flutter analyze` are verified via GitHub Actions CI, while their local execution in this container is **Unverified**.

- **CI Pipeline Commands (`.github/workflows/android.yml` `test` job):**
  1. `flutter pub get`
  2. `dart run build_runner build --delete-conflicting-outputs`
  3. `dart format --output=none --set-exit-if-changed lib test`
  4. `flutter analyze`
  5. `flutter test`

### Inventory of Flutter Test Files (`flutter_app/test/`)

| Focus Area | Test Files (`*_test.dart`) |
| :--- | :--- |
| **Foundation, Tokens & Calendar Dates** | `shared_design_tokens_test.dart`, `ethiopian_calendar_test.dart`, `shared_date_foundation_test.dart` |
| **Theme, Shell & Shared UI Widgets** | `daywell_theme_test.dart`, `daywell_shared_primitives_test.dart`, `daywell_shared_patterns_test.dart`, `daywell_shell_test.dart`, `dashboard_view_test.dart` |
| **Database Migrations & Consolidation** | `database_migration_test.dart`, `stage2_consolidation_test.dart`, `stage_p3_people_balances_schema_v18_test.dart` |
| **Finance v6 / v7 / Stage 4 / Stage 2.2 / Stage 2B–2E.2 / Stage 3B.2–3B.4B / Stage 5–6 SMS** | `financial_engine_test.dart`, `double_entry_finance_test.dart`, `finance_contracts_v6_test.dart`, `finance_engine_v6_test.dart`, `finance_v6_migration_test.dart`, `finance_repository_test.dart`, `finance_controller_test.dart`, `finance_v7_domain_test.dart`, `finance_v7_migration_test.dart`, `finance_v7_stage416_test.dart`, `finance_stage_a_compatibility_test.dart`, `stage4_finance_test.dart`, `finance_stage_f3_composer_test.dart`, `finance_stage_f4_test.dart`, `finance_stage1_transfer_and_expense_fees_test.dart`, `finance_stage2_remove_transaction_note_test.dart`, `finance_stage3_etb_only_cleanup_test.dart`, `stage5_finance_sms_test.dart`, `stage6_android_sms_inbox_test.dart`, `finance_sms_split_test.dart`, `stage2b_unified_transaction_presenter_test.dart`, `stage2c_unified_transaction_ui_test.dart`, `stage2d2_reusable_detail_navigation_test.dart`, `stage2d4_sms_approved_navigation_test.dart`, `stage2d5_people_balances_navigation_test.dart`, `stage2e1_dashboard_return_navigation_test.dart`, `stage2e2_manual_split_portion_inspection_test.dart`, `stage_p2_people_balances_hardening_test.dart`, `stage3b2_sms_draft_transactions_test.dart`, `stage3b4a_sms_lending_borrowing_test.dart`, `stage3b4b_sms_debt_repayment_collection_test.dart`, `stage_f7b_finance_transactions_view_mode_test.dart`, `stage_f10b_finance_sms_drafts_mode_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, `stage_f11c_finance_workspace_shell_test.dart` |
| **Tasks, Projects, Notes, Inbox, Search, Notifications & Calendar** | `task_and_project_test.dart`, `projects_stage1_test.dart`, `project_package_test.dart`, `inbox_repository_test.dart`, `notes_inbox_architecture_test.dart`, `local_search_test.dart`, `stage5_notes_notifications_calendar_test.dart`, `stage2a_calendar_contract_persistence_test.dart`, `stage3b_calendar_views_test.dart`, `stage4_calendar_review_test.dart`, `stage5_calendar_simplification_test.dart`, `stage5_notes_simplification_test.dart`, `stage_n12_note_domain_helpers_test.dart`, `stage_n14_notes_lifecycle_and_save_integrity_test.dart`, `stage_n21_note_markdown_test.dart`, `stage_n22_note_editor_formatting_test.dart`, `stage_n23_note_checklists_test.dart`, `stage_n24_note_internal_links_test.dart`, `stage_n31_notes_ui_compliance_test.dart`, `stage_n41_notes_shared_search_test.dart`, `stage_n63_appflowy_editing_capabilities_test.dart`, `stage_n6c1_editor_core_and_persistence_test.dart`, `stage_n6c2_lifecycle_and_layout_reliability_test.dart`, `stage_n71_notes_ui_redesign_test.dart`, `stage3e1_notes_workspace_navigation_test.dart`, `stage3e2_nested_folder_tree_and_expand_test.dart`, `stage3e2_nested_folder_selection_and_accessibility_test.dart`, `stage3e2_nested_folder_navigation_preservation_test.dart`, `stage3e3_1_folder_creation_test.dart`, `stage3e3_1_subfolder_creation_test.dart`, `stage3e3_1_folder_quick_actions_test.dart`, `stage3e3_2_folder_rename_test.dart`, `stage3e3_3_1_folder_move_test.dart`, `stage3e3_3_2_note_move_menus_and_pickers_test.dart`, `stage3e3_3_2_note_move_integrity_and_guards_test.dart`, `stage3e3_3_2_note_move_concurrency_and_editor_test.dart`, `stage3e3_4_safe_folder_deletion_test.dart`, `stage3e4_1_breadcrumbs_and_hierarchy_polish_test.dart`, `stage3e4_1_empty_folder_and_discovery_polish_test.dart`, `stage3e4_1_responsive_nav_and_mutations_polish_test.dart`, `stage3e4_2b_pinned_folders_persistence_test.dart`, `stage3e4_2c_pinned_folders_ui_test.dart` |
| **Daily Rhythm (Stage A Engine, Stage B Persistence/Backup & Stage C Workflows)** | `daily_rhythm_engine_test.dart`, `stageb_daily_rhythm_persistence_and_backup_test.dart`, `stagec_daily_rhythm_workflows_test.dart` |
| **Backup, Version Bounds & Restore** | `stage6_backup_restore_test.dart`, `stage342_backup_snapshot_validation_test.dart`, `stage344_snapshot_fidelity_restore_test.dart` |
| **Test Helpers** | `flutter_app/test/support/` |

---

## 4. Android Release Build & APK Configuration Truth

**Verified in `.github/workflows/android.yml` (sole active CI workflow) and `flutter_app/android/app/build.gradle`:**
- **Triggers & Job Gating:** `test` job checks out full history (`fetch-depth: 0` for Git baseline diffing) and runs on `push` / `pull_request` for `main` / `master` and `workflow_dispatch` (executing `npm run check-foundation`, `npm run check-architecture`, `npm run check-migrations`, `npm run check-ui`, `npm test`, `npm run lint`, and Flutter format/analyze/test checks); `build-release` APK packaging runs strictly on `push` to `main` / `master` or `workflow_dispatch` (never on pull requests).
- **Target ABI:** Standalone `android-arm64` (`flutter build apk --release --target-platform android-arm64`), artifact `daywell-arm64-v8a-release-apk`.
- **SDK Levels (`build.gradle`):** `compileSdk = 35`, `ndkVersion = "25.1.8937393"`, `minSdk = 26`, `targetSdk = 34`, `version: 1.0.2+3` (`pubspec.yaml`), `multiDexEnabled = true`, `coreLibraryDesugaringEnabled = true`.
- **Fail-Closed Release Signing Guard:** Both `flutter_app/android/app/build.gradle` and `.github/workflows/android.yml` fail closed whenever any `*Release*` build runs without a persistent keystore (`flutter_app/android/app/release.keystore` decoded from `KEYSTORE_BASE64` or local `flutter_app/android/key.properties`) and complete credentials (`KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` defaulting to `KEYSTORE_PASSWORD`). Ephemeral CI `keytool -genkeypair` fallback is disabled so CI cannot silently rotate signing certificates and break in-place updates (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). `.gitignore` excludes `*.keystore`, `*.jks`, `*.p12`, and `flutter_app/android/key.properties`.
- **CI APK Metadata & Certificate Verification:** `build-release` validates `pubspec.yaml` `X.Y.Z+N` version format (and optional `workflow_dispatch` `build_number >= pubspec`), inspects `aapt2 dump badging` (`package: name='com.example.personalmanagement'`, `versionCode`, `versionName`, `sdkVersion:'26'` / `minSdkVersion:'26'` with `aapt2 dump xmltree` `uses-sdk` fallback, non-`application-debuggable`), checks standalone `arm64-v8a` completeness, verifies `apksigner verify --verbose --print-certs` (rejecting `CN=Android Debug` or `CN=Daywell CI Release`), and removes decoded keystore files afterward.
- **Important Contradiction with Legacy Root Docs (`R8 / Shrinking`):** `build.gradle` currently sets:
  ```gradle
  minifyEnabled false
  shrinkResources false
  ```
  Historical root audits (`INSTALLED_STORAGE_AND_APK_SIZE_AUDIT.md`, `STORAGE_OPTIMIZATION_FAILURE_INVESTIGATION.md`) discussed enabling R8 shrinking, which is **currently disabled** in live Gradle config.
- **Unverified Runtime Hardware Behaviors:** Physical Android device APK installation, `apksigner` verification output on real CI artifacts, in-place SQLite upgrade preservation on real hardware across signed versions, `MainActivity.kt` share-intent ingestion, and Android 13+ notification permissions (`flutter_local_notifications` scheduled delivery) remain **Unverified** outside CI/device testing.

---

## 5. Verification Governance Rules for All Future Stages

1. **Zero Fabricated Results:** Agents and engineers MUST ONLY report tests, linters, builds, or manual checks they actually ran in the current session or read directly from a verified CI log.
2. **Stage-Appropriate Verification Scope:**
   - **Documentation-only / Shared Foundation / Governance stage:** Run `npm run sync-foundation` (if JSON changed), `npm run lint` (`check-foundation && check-architecture && check-migrations && check-ui && npm test`), and confirm zero unintended edits to runtime code or historical docs.
   - **Flutter / Dart / Schema stage:** Must run `npm run lint` locally AND update/add matching `flutter_app/test/*_test.dart` coverage and pass CI (`dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, and `build_runner` if Drift codegen changed); explicitly mark Flutter checks as **Unverified locally — pending CI** whenever executed from a container without the Flutter SDK.
3. **Domain Invariant Parity:** Any modification to date math, Safe Harbor math, double-entry balancing, or `.daywell` v2 SHA-256 verification MUST preserve deterministic Dart unit-test coverage and `/shared_foundation/` vector tests.
4. **No Silent Test Weakening:** Never delete, skip (`skip: true`), or loosen assertions in existing failing tests just to turn a suite green unless an approved stage explicitly supersedes the tested requirement and updates its ADR/docs.
5. **Backward-Compatibility & Forward Migration Verification ([ADR-007](./decisions/ADR-007-mandatory-backward-compatibility.md)):**
   - Changes to schemas, persisted models, backup envelopes, snapshots, Shared Foundation contracts, or internal interfaces MUST include proportionate verification of preserved SQLite migration paths, deterministic upcasting of documented previous-version payloads, coordinated updates across all affected in-repo consumers, and fail-closed rejection of unsupported future versions.
   - **Stage 3.4.3 Real SQLite Forward-Migration & Rollback Rules:** Every schema increment from `schemaVersion => 7` (`v8+`) MUST be tested against a **real file-backed SQLite database** (never mock databases alone) covering: (a) clean opening and relational preservation on `v7`, (b) forward upgrade data/FK preservation and safe column defaults, (c) idempotent reopen without re-executing `onUpgrade`, (d) mid-migration DDL+DML failure and `PRAGMA foreign_key_check` abort proving complete SQLite transaction rollback (`user_version` unchanged, partial DDL/DML reverted), and (e) fail-closed rejection when opening a newer `from > to` database (`UnsupportedDatabaseVersionException` / `DatabaseFailureCategory.unsupportedSchemaVersion`, `canRetryUpgrade == false`, and untouched database bytes).
   - *(Current Status: Pure-Node governance gates & tests run locally; Flutter/Dart checks including `dart run build_runner build --delete-conflicting-outputs`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `database_migration_test.dart`, `stage_p3_people_balances_schema_v18_test.dart`, `stage342_backup_snapshot_validation_test.dart`, and `stage344_snapshot_fidelity_restore_test.dart` remain **Unverified locally** due to absent Flutter/Dart SDK and await GitHub Actions CI execution.)*
6. **Finance-Only UI Migration Pilot Verification ([ADR-021](./decisions/ADR-021-ios-design-principles-ui-migration.md) — `Planned`, Stage 1.1+ Not Started):**
   - As pilot Stages `1–4` and `9–11` land, UI verification rules and test inventories (`check-ui`, `daywell_theme_test.dart`, Finance widget tests, and non-Finance visual isolation checks) MUST be updated in the same stage alongside `testing-standards.md` and `ui-design-system.md`.
   - Stage `1.7` MUST verify license compliance, Flutter `>=3.32.0` (CI `3.32.8`) / Dart `>=3.6.0 <4.0.0` compatibility, and APK-size impact before adding conditionally approved `pull_down_button` or `flutter_slidable` to `flutter_app/pubspec.yaml` (all other packages remain frozen).
   - Completing pilot Stage `11` requires building the Android APK and performing a real-device evaluation on the owner's Android phone before any explicit owner approval to expand beyond Finance.
