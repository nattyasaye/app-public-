# ADR-019: People & Balances Schema v18, Backup/Restore, and Portability Foundation

- **Status:** `accepted` *(CI pending — `app_database.g.dart` `build_runner` regeneration, `flutter analyze`, and `flutter test` require Flutter SDK outside this container)*
- **Date / Version:** 2026-12-11 / Stage P3 (`AppDatabase.schemaVersion = 18`, `schema_contracts.json = 18`)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/shared-foundation.md`](../shared-foundation.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md)

---

## Context

Upcoming People & Balances workflows need unified metadata on existing Parties and Debts (party categorization, debt origin/source provenance, free-form notes, optional recorded currency code, and `updatedAt` timestamps) plus efficient settlement-allocation lookups by `debtId`, without breaking existing v17 SQLite databases, v17 backups, double-entry journal relationships, unassigned receivables, or written-off debts.

Stage P3 delivers the additive schema v18 migration, domain/repository/bridge/backup/portability support, and canonical export parity while leaving People & Balances UI and accounting workflows explicitly out of scope for subsequent stages.

---

## Decision

1. **Extend Existing Unified Tables (`PartiesTable` & `DebtsTable`, Zero Parallel Debt Model):**
   - `PartiesTable` (`parties_table`):
     - `partyType` (`TEXT NOT NULL DEFAULT 'person'`)
     - `updatedAt` (`DateTimeColumn` nullable)
     - Preserves all existing IDs, names, phone numbers, notes, `isArchived`, and `createdAt`; explicitly adds **no** unique name constraint.
   - `DebtsTable` (`debts_table`):
     - `sourceType` (`TEXT`, nullable)
     - `sourceRef` (`TEXT`, nullable)
     - `notes` (`TEXT`, nullable)
     - `currencyCode` (`TEXT`, nullable)
     - `updatedAt` (`DateTimeColumn` nullable)
     - Preserves `originEntryId NOT NULL`, nullable `partyId`, `principalCents`, `outstandingCents`, `dueDate`, `description`, `status`, `writeOffEntryId`, and `createdAt`.
   - `SettlementAllocationsTable` (`settlement_allocations_table`):
     - Adds no columns; creates `idx_settlement_allocations_debt_id` on `(debt_id)` for allocation and reconciliation queries while preserving all foreign-key relationships and partial settlement history.

2. **Conservative Historical Semantics (No Fabricated Provenance or Currency Backfill):**
   - Existing parties migrate with `partyType = 'person'` and `updatedAt = createdAt`.
   - Existing debts migrate with `updatedAt = createdAt`, leaving `sourceType`, `sourceRef`, `notes`, and `currencyCode` as SQL `NULL` (and omitted/`undefined` in TypeScript / `null` in Dart models).
   - **Never** backfill `currencyCode = 'ETB'` for historical debts or infer `'ETB'` during v17-to-v18 migration, v17 snapshot/backup restore, Web bridge normalization, or analytical CSV/SQLite exports.
   - **Never** infer `sourceType`/`sourceRef` from descriptions or fabricate source references.

3. **Transactional, Idempotent Drift Migration `17 -> 18`:**
   - Adds new columns via `_addColumnIfMissing`, backfills `party_type = 'person'` and `updated_at = created_at` on existing rows where null/missing without altering principal, outstanding, or currency values, creates `idx_settlement_allocations_debt_id`, and validates `PRAGMA foreign_key_check` prior to commit.
   - Hardens historical `< 7` (`parties_table`, `debts_table`) and `< 16` (`debts_table`) `TableMigration` calls with `_existingTableColumns(...)` so multi-hop upgrades on pre-v18 databases never assume v18 column presence prematurely.

4. **Backup, Restore, Bridge & Analytical Export Parity:**
   - Advances `SnapshotVersionPolicy` (`supportedDatabaseSchemaVersion = 18`, `maxSupportedDatabaseSchemaVersion = 18`) across Flutter (`SnapshotVersionPolicy`, `DatabasePersistenceCoordinator`, `DaywellBackupService`) and Web (`src/domain/snapshotVersionPolicy.ts`, `SharedStateBridge`).
   - Format-2 snapshots accept previously released `databaseSchemaVersion` values `9..18` (and omitted defaults), supply safe defaults (`partyType = 'person'`, `updatedAt = createdAt`, `currencyCode = null`) for pre-v18 backups, validate non-empty `currencyCode` fail-closed via `DoubleEntryEngine.isValidCurrencyCode` / `normalizeCurrencyCode`, and reject `>= 19` fail-closed as `unsupportedFutureSchema` / `unsupported_future_schema`.
   - Preserves existing unencrypted `.daywell` (`format_version: 2`) SHA-256 architecture, idempotent overwrite/replace restore semantics, unassigned receivables, write-off links, and settlement allocations.
   - Updates `FinanceExportService` (Flutter) and `DataPortabilityService` (Web) CSV + SQLite analytical exports to include all v18 Party & Debt fields, `idx_settlement_allocations_debt_id`, and (fixing Web SQLite schema drift) nullable `debts.party_id`, `debts.description`, and `debts.write_off_entry_id`.

---

## Justification

- Extending `PartiesTable` and `DebtsTable` preserves one unified double-entry source of truth for receivables, payables, split expenses, settlements, and write-offs.
- Keeping historical `currencyCode` nullable (`NULL` rather than `'ETB'`) prevents misclassifying legacy multi-currency or unverified historical records as verified ETB.
- Adding `idx_settlement_allocations_debt_id` speeds per-debt settlement and reconciliation queries without adding redundant columns.

---

## Migration Strategy & Backward Compatibility (`ADR-007`)

1. **Database Schema `v17 -> v18`:** Incremental, transactional, idempotent `if (from < 18)` upgrade step in `AppDatabase.migration.onUpgrade`. `AppDatabase.schemaVersion`, `shared_foundation/schema_contracts.json`, and `scripts/migration_compatibility_baseline.json` advance to `18`.
2. **Snapshots & Backups:** Historical snapshots (`databaseSchemaVersion: 1..18` in format v1; `9..18` in format v2; omitted defaults intact) remain supported; `>= 19` fails closed with `unsupportedFutureSchema` / `unsupported_future_schema`.
3. **Analytical Export Alignment:** Both `FinanceExportService` and `DataPortabilityService` emit `NULL` for historical debts without `currencyCode` and preserve nullable `party_id` in SQLite DDL/INSERT output.

---

## Affected Consumers

- **Canonical Contracts & Governance:** `shared_foundation/schema_contracts.json`, `scripts/migration_compatibility_baseline.json`, generated `src/domain/sharedFoundation.ts`, `flutter_app/lib/core/shared_foundation*.dart`.
- **Flutter Data, Domain & Services:** `flutter_app/lib/data/database/tables.dart`, `flutter_app/lib/data/database/app_database.dart`, `flutter_app/lib/domain/finance/double_entry_engine.dart`, `flutter_app/lib/data/database/v7_ledger_hardener.dart`, `flutter_app/lib/data/repositories/finance_repository.dart`, `flutter_app/lib/core/snapshot_version_policy.dart`, `flutter_app/lib/data/database/database_persistence_coordinator.dart`, `flutter_app/lib/services/export/finance_export_service.dart`.
- **Web Domain & Services:** `src/domain/snapshotVersionPolicy.ts`, `src/domain/doubleEntryFinance.ts`, `src/services/sharedStateBridge.ts`, `src/services/dataPortabilityService.ts`.

---

## Consequences & Trade-Offs

- **Positive:** Seamless non-destructive v17-to-v18 upgrade, full backup/restore and Flutter<->Web portability of People & Balances metadata, and clean preparation for later People & Balances UI stages without ledger duplication.
- **Trade-Off:** Pre-v18 binaries fail closed on v18 SQLite files (`UnsupportedDatabaseVersionException`) and `databaseSchemaVersion: 18` snapshots (`unsupportedFutureSchema`). Because this container lacks the Flutter/Dart SDK, `dart run build_runner build` (`app_database.g.dart`), `flutter analyze`, and `flutter test` await CI execution.
