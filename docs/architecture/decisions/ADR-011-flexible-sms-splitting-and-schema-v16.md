# ADR-011: Flexible SMS Transaction Splitting, Optional Unassigned Receivables, and Schema Version 16

- **Status:** accepted
- **Date / Version:** 2026-12-06 (`AppDatabase.schemaVersion = 16`, `schema_contracts.json = 16`)
- **Affected Docs:** [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/shared-foundation.md`](../shared-foundation.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md)

---

## Context

Daywell Finance SMS draft approval previously posted each outgoing SMS expense to a single category via `buildDirectExpense`. Users frequently pay one combined bank/mobile-money amount covering multiple personal expense categories and/or money paid on behalf of other people, including cases where the person who owes reimbursement has not yet been identified.

Creating a fake placeholder `Party` (such as `"Unknown"`) would pollute the user's real People/Parties directory and require synthetic cleanup later.

## Decision

1. **Extend existing `split_expense` and `Debt` contracts (no parallel accounting system):**
   - Allow optional `Debt.partyId` (`required: false` in `shared_foundation/schema_contracts.json`, nullable `party_id` in Drift `DebtsTable`) specifically for `receivable` debts (`debtType == 'receivable'`). `payable` debts continue to require a valid non-empty `partyId` at all snapshot/backup validation boundaries.
   - Add optional `Debt.description` (`string`, nullable, max 500 chars) to record per-portion context for split receivables.
   - Non-null `partyId` values continue to enforce strict foreign-key integrity (`PartiesTable.id`).
2. **Advance `AppDatabase.schemaVersion` and `schema_contracts.json` from `15` to `16`:**
   - Idempotent `if (from < 16)` migration rebuilds `debts_table` using Drift `TableMigration` when `party_id` is `NOT NULL` or `description` is absent, recreates indices, and verifies `PRAGMA foreign_key_check` is empty.
   - Historical snapshots (`databaseSchemaVersion` 9..15 in format v2, 1..16 in format v1) remain fully supported per ADR-007.
3. **Preserve SMS safety and integer-cents double-entry invariants:**
   - Splitting is strictly optional on `expense` SMS drafts and never auto-posts.
   - Single bank/payment account credit for `principalCents + feesCents`; separate expense/receivable debits; later person assignment (`assignDebtParty`) updates only `partyId` on the existing receivable with zero new debts or journal entries.

## Justification

- Fabricating a synthetic placeholder `Party` (such as `"Unknown"`) pollutes the user's real People directory and violates clean relational semantics.
- Relaxing `Debt.partyId` solely for `receivable` records while enforcing `partyId` presence on `payable` records and strict FK checks whenever `partyId` is non-null reuses the single existing double-entry ledger without introducing a parallel tracking table.
- Adding optional `Debt.description` gives users clear context for each split receivable (especially before a person is assigned).

## Migration Strategy

1. **SQLite `v15 -> v16`:** Runs atomically inside `AppDatabase.migration.onUpgrade` (`if (from < 16)`), inspecting `PRAGMA table_info('debts_table')` and rebuilding `debts_table` idempotently via Drift `TableMigration` only when `party_id` is still `NOT NULL` or `description` is absent. Also includes `debtsTable.description` in `if (from < 7)` rebuild for multi-hop upgrades. Recreates indices and verifies `PRAGMA foreign_key_check` is empty.
2. **Backward Compatibility (`ADR-007`):** All historical snapshots (`databaseSchemaVersion` 9..15 in format v2; 1..16 in format v1) with non-null `partyId` and omitted `description` continue to import cleanly. Future versions (`> 16`) fail closed with `unsupportedFutureSchema`.

## Affected Consumers

- **Canonical Contracts:** `shared_foundation/schema_contracts.json`, `scripts/foundation_compatibility_baseline.json`, generated `src/domain/sharedFoundation.ts`, `flutter_app/lib/core/shared_foundation*.dart`.
- **Web Preview:** `src/domain/doubleEntryFinance.ts`, `src/domain/financeV7Engine.ts`, `src/domain/financeSms.ts`, `src/domain/snapshotVersionPolicy.ts`, `src/services/financeSmsService.ts`, `src/services/sharedStateBridge.ts`, `src/services/dataPortabilityService.ts`, `src/components/DaywellFinanceModule.tsx`, `src/components/finance/FinanceMoreTab.tsx`, `src/components/finance/FinancePlanTab.tsx`, `src/components/finance/FinanceSmsDraftsModal.tsx`.
- **Flutter Android:** `flutter_app/lib/data/database/tables.dart`, `flutter_app/lib/data/database/app_database.dart`, `flutter_app/lib/core/snapshot_version_policy.dart`, `flutter_app/lib/services/backup/encryption_backup_service.dart`, `flutter_app/lib/data/database/database_persistence_coordinator.dart`, `flutter_app/lib/data/database/v7_ledger_hardener.dart`, `flutter_app/lib/domain/finance/double_entry_engine.dart`, `flutter_app/lib/domain/finance/finance_sms_models.dart`, `flutter_app/lib/domain/finance/finance_sms_parsers.dart`, `flutter_app/lib/domain/finance/finance_contracts.dart`, `flutter_app/lib/data/repositories/finance_repository.dart`, `flutter_app/lib/application/finance/finance_controller.dart`, `flutter_app/lib/data/repositories/search_repository.dart`, `flutter_app/lib/ui/screens/finance/finance_plan_tab.dart`, `flutter_app/lib/ui/screens/finance/finance_sms_drafts_sheet.dart`.

## Consequences & Trade-Offs

- **Positive:** One unified double-entry ledger handles multi-category personal expenses, assigned receivables, and unassigned receivables across Web and Flutter with zero synthetic `Party` rows.
- **Trade-Off:** Pre-v16 releases cannot open v16 SQLite files or v16 backups and will fail closed with `UnsupportedDatabaseVersionException` / `unsupportedFutureSchema`.

