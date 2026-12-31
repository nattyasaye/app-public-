import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../domain/finance/finance_contracts.dart';
import '../../domain/finance/finance_reconciliation.dart';
import '../../domain/finance/recurring_engine.dart';
import '../database/app_database.dart';
import '../database/database_persistence_coordinator.dart';
import '../database/v6_ledger_migrator.dart';
import '../database/v7_ledger_hardener.dart';

export '../../domain/finance/finance_contracts.dart';

/// Drift SQLite implementation of [IFinanceRepository].
///
/// Authoritative persistence unit for double-entry ledger entries, accounts,
/// categories, commitments, savings goals, debts, budgets, and recurring rules.
class DriftFinanceRepository implements IFinanceRepository {
  final AppDatabase _db;
  final Uuid _uuid = const Uuid();

  /// Stage 6 test-only fault-injection hook invoked inside SQLite transaction
  /// after processing/inserting a draft and BEFORE advancing the checkpoint.
  @visibleForTesting
  Future<void> Function(SmsInboxMessage message, int index)?
      onBeforeCommitInboxMessageForTesting;

  DriftFinanceRepository(this._db);

  // ==========================================================================
  // Settings & Setup Persistence
  // ==========================================================================

  @override
  Future<({bool isSetupCompleted, int openingBalanceCents})>
      getFinanceSettings() async {
    final setupRow = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(AppDatabase.financeSetupKey)))
        .getSingleOrNull();
    final openRow = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(AppDatabase.openingBalanceKey)))
        .getSingleOrNull();
    final existingAccounts = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.isSystem.equals(false))
          ..limit(1))
        .get();

    final isSetupCompleted = setupRow != null
        ? setupRow.value == 'true'
        : existingAccounts.isNotEmpty;
    final openingBalanceCents = int.tryParse(openRow?.value ?? '') ?? 0;

    return (
      isSetupCompleted: isSetupCompleted,
      openingBalanceCents: openingBalanceCents,
    );
  }

  @override
  Future<void> completeFinanceSetup(List<AccountModel> setupAccounts) async {
    final now = EthiopiaClock.nowUtc();
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      for (final acc in setupAccounts) {
        final isProtectedSystem =
            SystemControlAccounts.isSystemControlId(acc.id) || acc.isSystem;
        if (!isProtectedSystem && !DoubleEntryEngine.isEtb(acc.currencyCode)) {
          throw DoubleEntryValidationError(
            'Daywell Finance supports ETB accounts only; account '
            '"${acc.name}" (${acc.currencyCode}) cannot be created.',
          );
        }
        final normalizedCurrency = isProtectedSystem ? acc.currencyCode : 'ETB';
        final normalizedAcc = isProtectedSystem
            ? acc
            : acc.copyWith(currencyCode: normalizedCurrency);

        await _db.into(_db.accountsTable).insertOnConflictUpdate(
              AccountsTableCompanion.insert(
                id: normalizedAcc.id,
                name: normalizedAcc.name.trim(),
                type: normalizedAcc.type.name,
                subType: Value(normalizedAcc.subType.dbValue),
                isSystem: Value(normalizedAcc.isSystem),
                currencyCode: Value(normalizedCurrency),
                openingBalanceCents: Value(normalizedAcc.openingBalanceCents),
                openingBalanceDate: Value(normalizedAcc.openingBalanceDate),
                isArchived: Value(normalizedAcc.isArchived),
                createdAt: normalizedAcc.createdAt,
              ),
            );

        if (!isProtectedSystem && normalizedAcc.openingBalanceCents != 0) {
          await _syncOpeningBalanceEntryInTx(normalizedAcc);
        }
      }

      await _db.into(_db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: AppDatabase.financeSetupKey,
              value: 'true',
              updatedAt: now,
            ),
          );
    });
  }

  @override
  Future<void> setFinanceSetupCompleted(bool completed) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: AppDatabase.financeSetupKey,
            value: completed ? 'true' : 'false',
            updatedAt: EthiopiaClock.nowUtc(),
          ),
        );
  }

  static const String legacyNonEtbNoticeDismissedKey =
      'daywell_finance_legacy_non_etb_notice_dismissed_v1';

  @override
  Future<bool> getLegacyNonEtbNoticeDismissed() async {
    final row = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(legacyNonEtbNoticeDismissedKey)))
        .getSingleOrNull();
    return row?.value == 'true';
  }

  @override
  Future<void> dismissLegacyNonEtbNotice() async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: legacyNonEtbNoticeDismissedKey,
            value: 'true',
            updatedAt: EthiopiaClock.nowUtc(),
          ),
        );
  }

  static const String planningHorizonKey = 'daywell_finance_planning_horizon';
  static const String overviewPeriodModeKey =
      'daywell_finance_overview_period_mode_v1';

  static ReportPeriodMode _parseOverviewPeriodMode(String? raw) {
    final normalized = raw?.trim();
    if (normalized == null || normalized.isEmpty) {
      return ReportPeriodMode.thisMonth;
    }
    return switch (normalized) {
      'thisMonth' => ReportPeriodMode.thisMonth,
      'ethiopianMonth' => ReportPeriodMode.ethiopianMonth,
      'last30Days' => ReportPeriodMode.last30Days,
      'thisYear' => ReportPeriodMode.thisYear,
      _ => ReportPeriodMode.thisMonth,
    };
  }

  static ReportPeriodMode _normalizeOverviewPeriodMode(ReportPeriodMode mode) {
    return switch (mode) {
      ReportPeriodMode.thisMonth ||
      ReportPeriodMode.ethiopianMonth ||
      ReportPeriodMode.last30Days ||
      ReportPeriodMode.thisYear =>
        mode,
      ReportPeriodMode.custom => ReportPeriodMode.thisMonth,
    };
  }

  @override
  Future<
      ({
        CalendarDate? planningPeriodEnd,
        ReportPeriodMode overviewPeriodMode
      })> getOverviewPreferences() async {
    final horizonRow = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(planningHorizonKey)))
        .getSingleOrNull();
    final modeRow = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(overviewPeriodModeKey)))
        .getSingleOrNull();

    final planningPeriodEnd = CalendarDate.tryParse(horizonRow?.value);
    final overviewPeriodMode = _parseOverviewPeriodMode(modeRow?.value);

    return (
      planningPeriodEnd: planningPeriodEnd,
      overviewPeriodMode: overviewPeriodMode,
    );
  }

  @override
  Future<void> setPlanningPeriodEnd(CalendarDate? date) async {
    final existing = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(planningHorizonKey)))
        .getSingleOrNull();
    if (date == null) {
      if (existing == null) return;
      await (_db.delete(_db.appSettings)
            ..where((tbl) => tbl.key.equals(planningHorizonKey)))
          .go();
      return;
    }
    final iso = date.toIsoString();
    if (existing?.value == iso) return;
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: planningHorizonKey,
            value: iso,
            updatedAt: EthiopiaClock.nowUtc(),
          ),
        );
  }

  @override
  Future<void> setOverviewPeriodMode(ReportPeriodMode mode) async {
    final normalized = _normalizeOverviewPeriodMode(mode);
    final targetValue = normalized.name;
    final existing = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(overviewPeriodModeKey)))
        .getSingleOrNull();
    if (existing?.value == targetValue) return;
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: overviewPeriodModeKey,
            value: targetValue,
            updatedAt: EthiopiaClock.nowUtc(),
          ),
        );
  }

  @override
  Future<String> exportFinanceOnlyJson() async {
    final map =
        await DatabasePersistenceCoordinator(_db).exportFinanceOnlySnapshot();
    return jsonEncode(map);
  }

  @override
  Future<void> importFinanceOnlyJson(String rawJson) async {
    dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Invalid Finance JSON payload.',
      );
    }
    if (decoded is! Map) {
      throw const BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Finance-only snapshot payload must be a JSON object.',
      );
    }
    final stateMap = decoded.map((k, v) => MapEntry(k.toString(), v));
    await DatabasePersistenceCoordinator(_db)
        .importFinanceOnlySnapshot(stateMap);
  }

  // ==========================================================================
  // IAccountRepositoryContract
  // ==========================================================================

  @override
  Future<List<AccountModel>> getAccounts({
    bool includeArchived = false,
    bool includeSystem = false,
  }) async {
    final query = _db.select(_db.accountsTable);
    if (!includeArchived) {
      query.where((tbl) => tbl.isArchived.equals(false));
    }
    if (!includeSystem) {
      query.where((tbl) => tbl.isSystem.equals(false));
    }
    query.orderBy([(tbl) => OrderingTerm.asc(tbl.name)]);
    final rows = await query.get();

    return rows.map(_mapAccountRow).toList();
  }

  @override
  Future<AccountModel?> getAccountById(String id) async {
    final query = _db.select(_db.accountsTable)
      ..where((tbl) => tbl.id.equals(id));
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return _mapAccountRow(row);
  }

  @override
  Future<AccountModel> createAccount(AccountModel account) async {
    late AccountModel saved;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final isProtectedSystem =
          SystemControlAccounts.isSystemControlId(account.id) ||
              account.isSystem;
      if (!isProtectedSystem &&
          !DoubleEntryEngine.isEtb(account.currencyCode)) {
        throw DoubleEntryValidationError(
          'Daywell Finance supports ETB accounts only; account '
          '"${account.name}" (${account.currencyCode}) cannot be created.',
        );
      }
      final normalizedCurrency =
          isProtectedSystem ? account.currencyCode : 'ETB';
      saved = isProtectedSystem
          ? account
          : account.copyWith(currencyCode: normalizedCurrency);

      await _db.into(_db.accountsTable).insertOnConflictUpdate(
            AccountsTableCompanion.insert(
              id: saved.id,
              name: saved.name.trim(),
              type: saved.type.name,
              subType: Value(saved.subType.dbValue),
              isSystem: Value(saved.isSystem),
              currencyCode: Value(normalizedCurrency),
              openingBalanceCents: Value(saved.openingBalanceCents),
              openingBalanceDate: Value(saved.openingBalanceDate),
              isArchived: Value(saved.isArchived),
              createdAt: saved.createdAt,
            ),
          );

      if (!isProtectedSystem && saved.openingBalanceCents != 0) {
        await _syncOpeningBalanceEntryInTx(saved);
      }
      await _syncVaultGoalsInTx();
    });
    return saved;
  }

  @override
  Future<AccountModel> updateAccount(AccountModel account) async {
    late AccountModel saved;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final existing = await (_db.select(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(account.id)))
          .getSingleOrNull();
      final isProtectedSystem =
          SystemControlAccounts.isSystemControlId(account.id) ||
              account.isSystem ||
              (existing?.isSystem ?? false);

      if (!isProtectedSystem && existing != null) {
        final existingIsEtb = DoubleEntryEngine.isEtb(existing.currencyCode);
        final nextNormCurrency =
            DoubleEntryEngine.normalizeCurrencyCode(account.currencyCode);
        final prevNormCurrency =
            DoubleEntryEngine.normalizeCurrencyCode(existing.currencyCode);

        if (!existingIsEtb) {
          // Legacy non-ETB or unverified account: allow safe name/subType/archive
          // updates ONLY without altering currencyCode or opening balances/dates.
          if (nextNormCurrency != prevNormCurrency ||
              account.openingBalanceCents != existing.openingBalanceCents ||
              account.openingBalanceDate != existing.openingBalanceDate) {
            throw DoubleEntryValidationError(
              'Legacy non-ETB or unclassified account opening balances and currencies '
              'cannot be modified.',
            );
          }

          if (!existing.isArchived && account.isArchived) {
            await _assertVaultZeroBalanceBeforeArchiveInTx(existing);
          }

          await (_db.update(_db.accountsTable)
                ..where((tbl) => tbl.id.equals(account.id)))
              .write(
            AccountsTableCompanion(
              name: Value(account.name.trim()),
              subType: Value(account.subType.dbValue),
              isArchived: Value(account.isArchived),
            ),
          );
          saved = _mapAccountRow(existing).copyWith(
            name: account.name.trim(),
            subType: account.subType,
            isArchived: account.isArchived,
          );
          return;
        }

        if (!DoubleEntryEngine.isEtb(account.currencyCode)) {
          throw DoubleEntryValidationError(
            'Daywell Finance supports ETB accounts only; cannot change currency to '
            '"${account.currencyCode}".',
          );
        }
        if (!existing.isArchived && account.isArchived) {
          await _assertVaultZeroBalanceBeforeArchiveInTx(existing);
        }
      } else if (!isProtectedSystem &&
          !DoubleEntryEngine.isEtb(account.currencyCode)) {
        throw DoubleEntryValidationError(
          'Daywell Finance supports ETB accounts only.',
        );
      }

      final normalizedCurrency =
          isProtectedSystem ? account.currencyCode : 'ETB';
      saved = isProtectedSystem
          ? account
          : account.copyWith(currencyCode: normalizedCurrency);

      await (_db.update(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(account.id)))
          .write(
        AccountsTableCompanion(
          name: Value(saved.name.trim()),
          type: Value(saved.type.name),
          subType: Value(saved.subType.dbValue),
          isSystem: Value(isProtectedSystem),
          currencyCode: Value(normalizedCurrency),
          openingBalanceCents: Value(saved.openingBalanceCents),
          openingBalanceDate: Value(saved.openingBalanceDate),
          isArchived: Value(saved.isArchived),
        ),
      );

      final openingChanged = existing == null ||
          saved.openingBalanceCents != existing.openingBalanceCents ||
          saved.openingBalanceDate != existing.openingBalanceDate;
      if (!isProtectedSystem && openingChanged) {
        await _syncOpeningBalanceEntryInTx(saved);
      }
      await _syncVaultGoalsInTx();
    });
    return saved;
  }

  @override
  Future<AccountModel> reviseOpeningBalance({
    required String accountId,
    required int newOpeningBalanceCents,
    required String reason,
    CalendarDate? effectiveDate,
  }) async {
    late AccountModel updated;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final row = await (_db.select(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(accountId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Account not found: $accountId');
      }
      if (row.isSystem) {
        throw StateError('Cannot revise opening balance on system account.');
      }
      await _assertEtbAccountsInTx([accountId]);

      final mapped = _mapAccountRow(row);
      final nextDate =
          effectiveDate?.toIsoString() ?? mapped.openingBalanceDate;
      updated = mapped.copyWith(
        openingBalanceCents: newOpeningBalanceCents,
        openingBalanceDate: nextDate,
      );

      await (_db.update(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(accountId)))
          .write(
        AccountsTableCompanion(
          openingBalanceCents: Value(newOpeningBalanceCents),
          openingBalanceDate: Value(nextDate),
        ),
      );

      await _syncOpeningBalanceEntryInTx(
        updated,
        reason:
            reason.trim().isEmpty ? 'Updated opening balance' : reason.trim(),
      );
      await _syncVaultGoalsInTx();
    });
    return updated;
  }

  @override
  Future<List<JournalEntryModel>> getOpeningBalanceHistory(
    String accountId,
  ) async {
    final openTag = 'open:$accountId';
    final openRevPrefix = '$openTag:rev:%';
    final rows = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) =>
              tbl.legacySourceTxId.equals(openTag) |
              tbl.legacySourceTxId.like(openRevPrefix))
          ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]))
        .get();
    return rows.map(_mapJournalEntryRow).toList();
  }

  @override
  Future<void> archiveAccount(String id) async {
    if (SystemControlAccounts.isSystemControlId(id)) return;
    await _db.transaction(() async {
      final row = await (_db.select(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(id)))
          .getSingleOrNull();
      if (row == null || row.isSystem) return;

      await _assertVaultZeroBalanceBeforeArchiveInTx(row);

      await (_db.update(_db.accountsTable)..where((tbl) => tbl.id.equals(id)))
          .write(
        const AccountsTableCompanion(isArchived: Value(true)),
      );
    });
  }

  @override
  Future<void> unarchiveAccount(String id) async {
    await (_db.update(_db.accountsTable)..where((tbl) => tbl.id.equals(id)))
        .write(
      const AccountsTableCompanion(isArchived: Value(false)),
    );
  }

  @override
  Future<bool> deleteAccount(String id) async {
    if (SystemControlAccounts.isSystemControlId(id)) return false;
    final accRow = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.id.equals(id)))
        .getSingleOrNull();
    if (accRow == null || accRow.isSystem) return false;

    final hasPostings = await (_db.select(_db.postingsTable)
          ..where((tbl) => tbl.accountId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasTx = await (_db.select(_db.financialTransactions)
          ..where((tbl) =>
              tbl.isSuperseded.equals(false) &
              (tbl.accountId.equals(id) | tbl.destinationAccountId.equals(id)))
          ..limit(1))
        .getSingleOrNull();

    final hasCommitments = await (_db.select(_db.financialCommitments)
          ..where((tbl) => tbl.linkedAccountId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasGoals = await (_db.select(_db.savingsGoals)
          ..where((tbl) => tbl.linkedAccountId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasRules = await (_db.select(_db.recurringRulesTable)
          ..where((tbl) =>
              tbl.accountId.equals(id) | tbl.destinationAccountId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    if (hasPostings != null ||
        hasTx != null ||
        hasCommitments != null ||
        hasGoals != null ||
        hasRules != null) {
      return false;
    }

    final deletedCount = await (_db.delete(_db.accountsTable)
          ..where((tbl) => tbl.id.equals(id)))
        .go();
    return deletedCount > 0;
  }

  // ==========================================================================
  // ICategoryRepositoryContract
  // ==========================================================================

  @override
  Future<List<TransactionCategoryModel>> getCategories({
    bool includeArchived = false,
  }) async {
    final query = _db.select(_db.financialCategories);
    if (!includeArchived) {
      query.where((tbl) => tbl.isArchived.equals(false));
    }
    query.orderBy([
      (tbl) => OrderingTerm.asc(tbl.sortOrder),
      (tbl) => OrderingTerm.asc(tbl.name),
    ]);
    final rows = await query.get();
    return rows.map(_mapCategoryRow).toList();
  }

  @override
  Future<TransactionCategoryModel> createCategory({
    String? id,
    required String name,
    required String type,
    String colorHex = '#1B4D3E',
    String? parentId,
    int sortOrder = 0,
    bool isDefault = false,
  }) async {
    final categoryId = id ?? _uuid.v4();
    final cleanName = name.trim();
    await _db.into(_db.financialCategories).insertOnConflictUpdate(
          FinancialCategoriesCompanion.insert(
            id: categoryId,
            name: cleanName,
            type: type,
            colorHex: Value(colorHex),
            parentId: Value(parentId),
            sortOrder: Value(sortOrder),
            isDefault: Value(isDefault),
            isArchived: const Value(false),
          ),
        );
    return TransactionCategoryModel(
      id: categoryId,
      name: cleanName,
      type: type,
      colorHex: colorHex,
      parentId: parentId,
      sortOrder: sortOrder,
      isDefault: isDefault,
      isArchived: false,
    );
  }

  @override
  Future<void> updateCategory(
    String id, {
    String? name,
    String? colorHex,
    String? parentId,
    bool clearParentId = false,
    int? sortOrder,
  }) async {
    if (!clearParentId && parentId != null && parentId == id) {
      throw ArgumentError('A category cannot be its own parent.');
    }
    await (_db.update(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(id)))
        .write(
      FinancialCategoriesCompanion(
        name: name != null ? Value(name.trim()) : const Value.absent(),
        colorHex: colorHex != null ? Value(colorHex) : const Value.absent(),
        parentId: clearParentId
            ? const Value(null)
            : (parentId != null ? Value(parentId) : const Value.absent()),
        sortOrder: sortOrder != null ? Value(sortOrder) : const Value.absent(),
      ),
    );
  }

  @override
  Future<void> toggleArchiveCategory(String id) async {
    final current = await (_db.select(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(id)))
        .getSingleOrNull();
    if (current == null) return;
    await (_db.update(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(id)))
        .write(
      FinancialCategoriesCompanion(isArchived: Value(!current.isArchived)),
    );
  }

  @override
  Future<void> archiveCategory(String id) async {
    await (_db.update(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(id)))
        .write(
      const FinancialCategoriesCompanion(isArchived: Value(true)),
    );
  }

  @override
  Future<bool> deleteCategory(String id) async {
    final hasPostings = await (_db.select(_db.postingsTable)
          ..where((tbl) => tbl.categoryId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasTx = await (_db.select(_db.financialTransactions)
          ..where((tbl) =>
              tbl.categoryId.equals(id) & tbl.isSuperseded.equals(false))
          ..limit(1))
        .getSingleOrNull();

    final hasCommitments = await (_db.select(_db.financialCommitments)
          ..where((tbl) => tbl.categoryId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasBudgets = await (_db.select(_db.budgetsTable)
          ..where((tbl) => tbl.categoryId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasRules = await (_db.select(_db.recurringRulesTable)
          ..where((tbl) => tbl.categoryId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    final hasChildren = await (_db.select(_db.financialCategories)
          ..where((tbl) => tbl.parentId.equals(id))
          ..limit(1))
        .getSingleOrNull();

    if (hasPostings != null ||
        hasTx != null ||
        hasCommitments != null ||
        hasBudgets != null ||
        hasRules != null ||
        hasChildren != null) {
      return false;
    }

    final count = await (_db.delete(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(id)))
        .go();
    return count > 0;
  }

  // ==========================================================================
  // ITransactionRepositoryContract (Double-Entry Authoritative Ledger)
  // ==========================================================================

  @override
  Future<List<JournalEntryModel>> getJournalEntries({
    String? startDate,
    String? endDate,
    bool includeVoided = true,
  }) async {
    final query = _db.select(_db.journalEntriesTable);
    if (!includeVoided) {
      query.where((tbl) => tbl.isVoided.equals(false));
    }
    if (startDate != null) {
      query.where((tbl) => tbl.occurrenceDate.isBiggerOrEqualValue(startDate));
    }
    if (endDate != null) {
      query.where((tbl) => tbl.occurrenceDate.isSmallerOrEqualValue(endDate));
    }
    query.orderBy([
      (tbl) => OrderingTerm.desc(tbl.occurrenceDate),
      (tbl) => OrderingTerm.desc(tbl.createdAt),
    ]);
    final rows = await query.get();
    return rows.map(_mapJournalEntryRow).toList();
  }

  @override
  Future<List<PostingModel>> getPostings({
    String? accountId,
    String? entryId,
    String? startDate,
    String? endDate,
  }) async {
    final query = _db.select(_db.postingsTable);
    if (accountId != null) {
      query.where((tbl) => tbl.accountId.equals(accountId));
    }
    if (entryId != null) {
      query.where((tbl) => tbl.entryId.equals(entryId));
    }
    if (startDate != null) {
      query.where(
          (tbl) => tbl.accountMovementDate.isBiggerOrEqualValue(startDate));
    }
    if (endDate != null) {
      query.where(
          (tbl) => tbl.accountMovementDate.isSmallerOrEqualValue(endDate));
    }
    final rows = await query.get();

    return rows.map((r) {
      final direction = r.direction == 'debit'
          ? PostingDirection.debit
          : PostingDirection.credit;
      return PostingModel(
        id: r.id,
        entryId: r.entryId,
        accountId: r.accountId,
        amountCents: r.amountCents,
        direction: direction,
        accountMovementDate: r.accountMovementDate,
        categoryId: r.categoryId,
        note: r.note,
      );
    }).toList();
  }

  @override
  Future<JournalEntryModel> recordJournalEntry({
    required JournalEntryModel entry,
    required List<PostingModel> postings,
  }) async {
    DoubleEntryEngine.validateBalancedEntry(postings);

    await _db.transaction(() async {
      await _insertEntryAndPostingsInTx(entry, postings);
      await _syncVaultGoalsInTx();
    });

    return entry;
  }

  @override
  Future<JournalEntryModel> recordDirectExpense({
    required String accountId,
    required String categoryId,
    required int amountCents,
    int feeCents = 0,
    String? feeCategoryId,
    required CalendarDate date,
    CalendarDate? movementDate,
    required String description,
    String? payee,
    String? note,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError('Expense amount must be strictly greater than 0.');
    }
    if (feeCents < 0) {
      throw ArgumentError('Expense fee must be non-negative.');
    }
    final cleanDesc = _formatDescription(description, payee: payee);
    final entryId = 'entry-${_uuid.v4()}';
    final txId = 'tx-$entryId';
    final cleanNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : null;
    final cleanPayee =
        (payee != null && payee.trim().isNotEmpty) ? payee.trim() : null;
    final effectiveFeeCategoryId = feeCents > 0
        ? ((feeCategoryId != null && feeCategoryId.trim().isNotEmpty)
            ? feeCategoryId.trim()
            : SystemControlAccounts.feeCategoryId)
        : null;
    final built = DoubleEntryEngine.buildDirectExpense(
      entryId: entryId,
      paidAccountId: accountId,
      categoryId: categoryId,
      amountCents: amountCents,
      feeCents: feeCents,
      feeCategoryId: effectiveFeeCategoryId,
      date: date.toIsoString(),
      movementDate: movementDate?.toIsoString(),
      description: cleanDesc,
      note: cleanNote,
    );
    final entry =
        (built['entry'] as JournalEntryModel).copyWith(legacySourceTxId: txId);
    final postings = built['postings'] as List<PostingModel>;
    DoubleEntryEngine.validateBalancedEntry(postings);

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertSpendableEtbAccountsInTx(
        [accountId],
        roleLabel: 'Paid account',
      );
      await _ensureCategoryExists(
        categoryId,
        DoubleEntryEngine.canonicalCategoryNameForSeed(categoryId),
        'expense',
      );
      if (effectiveFeeCategoryId != null) {
        await _ensureCategoryExists(
          effectiveFeeCategoryId,
          DoubleEntryEngine.canonicalCategoryNameForSeed(
            effectiveFeeCategoryId,
          ),
          'expense',
        );
      }
      await _insertEntryAndPostingsInTx(entry, postings);
      await _db.into(_db.financialTransactions).insertOnConflictUpdate(
            FinancialTransactionsCompanion.insert(
              id: txId,
              categoryId: categoryId,
              amountCents: amountCents,
              type: 'expense',
              transactionDate: date.toIsoString(),
              note: Value(cleanNote),
              payee: Value(cleanPayee),
              accountId: Value(accountId),
              isSuperseded: const Value(false),
              createdAt: entry.createdAt,
            ),
          );
      await _syncVaultGoalsInTx();
    });
    return entry;
  }

  @override
  Future<JournalEntryModel> recordDirectIncome({
    required String accountId,
    required String categoryId,
    required int amountCents,
    required CalendarDate date,
    CalendarDate? movementDate,
    required String description,
    String? payee,
    String? note,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError('Income amount must be strictly greater than 0.');
    }
    final cleanDesc = _formatDescription(description, payee: payee);
    final entryId = 'entry-${_uuid.v4()}';
    final txId = 'tx-$entryId';
    final cleanNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : null;
    final cleanPayee =
        (payee != null && payee.trim().isNotEmpty) ? payee.trim() : null;
    final built = DoubleEntryEngine.buildDirectIncome(
      entryId: entryId,
      destAccountId: accountId,
      categoryId: categoryId,
      amountCents: amountCents,
      date: date.toIsoString(),
      movementDate: movementDate?.toIsoString(),
      description: cleanDesc,
      note: cleanNote,
    );
    final entry =
        (built['entry'] as JournalEntryModel).copyWith(legacySourceTxId: txId);
    final postings = built['postings'] as List<PostingModel>;
    DoubleEntryEngine.validateBalancedEntry(postings);

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertSpendableEtbAccountsInTx(
        [accountId],
        roleLabel: 'Deposit account',
      );
      await _ensureCategoryExists(
        categoryId,
        DoubleEntryEngine.canonicalCategoryNameForSeed(categoryId),
        'income',
      );
      await _insertEntryAndPostingsInTx(entry, postings);
      await _db.into(_db.financialTransactions).insertOnConflictUpdate(
            FinancialTransactionsCompanion.insert(
              id: txId,
              categoryId: categoryId,
              amountCents: amountCents,
              type: 'income',
              transactionDate: date.toIsoString(),
              note: Value(cleanNote),
              payee: Value(cleanPayee),
              accountId: Value(accountId),
              isSuperseded: const Value(false),
              createdAt: entry.createdAt,
            ),
          );
      await _syncVaultGoalsInTx();
    });
    return entry;
  }

  @override
  Future<JournalEntryModel> recordAccountTransfer({
    required String fromAccountId,
    required String toAccountId,
    required int amountCents,
    int transferFeeCents = 0,
    String? feeCategoryId,
    required CalendarDate date,
    CalendarDate? movementDate,
    required String description,
    String? note,
  }) async {
    if (fromAccountId == toAccountId) {
      throw ArgumentError('Source and destination accounts must be distinct.');
    }
    if (amountCents <= 0) {
      throw ArgumentError('Transfer amount must be strictly greater than 0.');
    }
    if (transferFeeCents < 0) {
      throw ArgumentError('Transfer fee cannot be negative.');
    }

    final entryId = 'entry-xfer-${_uuid.v4()}';
    final txId = 'tx-$entryId';
    final dateIso = date.toIsoString();
    final effectiveFeeCatId = transferFeeCents > 0
        ? ((feeCategoryId != null && feeCategoryId.trim().isNotEmpty)
            ? feeCategoryId.trim()
            : SystemControlAccounts.feeCategoryId)
        : null;
    final cleanNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : null;

    final built = DoubleEntryEngine.buildTransfer(
      entryId: entryId,
      fromAssetAccountId: fromAccountId,
      toAssetAccountId: toAccountId,
      amountCents: amountCents,
      date: dateIso,
      movementDate: movementDate?.toIsoString(),
      description:
          description.trim().isEmpty ? 'Account Transfer' : description.trim(),
      transferFeeCents: transferFeeCents,
      feeExpenseAccountId:
          transferFeeCents > 0 ? SystemControlAccounts.expense : null,
      feeCategoryId: effectiveFeeCatId,
      note: cleanNote,
    );

    final entry =
        (built['entry'] as JournalEntryModel).copyWith(legacySourceTxId: txId);
    final postings = built['postings'] as List<PostingModel>;

    DoubleEntryEngine.validateBalancedEntry(postings);

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertTransferEtbAccountsInTx([fromAccountId, toAccountId]);
      final mirrorCategoryId = await _resolveTransferMirrorCategoryIdInTx(
        feeCategoryId: effectiveFeeCatId,
      );
      await _insertEntryAndPostingsInTx(entry, postings);
      await _db.into(_db.financialTransactions).insertOnConflictUpdate(
            FinancialTransactionsCompanion.insert(
              id: txId,
              categoryId: mirrorCategoryId,
              amountCents: amountCents,
              type: 'transfer',
              transactionDate: dateIso,
              note: Value(cleanNote),
              accountId: Value(fromAccountId),
              destinationAccountId: Value(toAccountId),
              isSuperseded: const Value(false),
              createdAt: entry.createdAt,
            ),
          );
      await _syncVaultGoalsInTx();
    });
    return entry;
  }

  @override
  Future<JournalEntryModel> recordSplitExpense({
    required String paidAccountId,
    required String myCategoryId,
    required int myShareCents,
    required int theirShareCents,
    required String partyId,
    required CalendarDate date,
    CalendarDate? movementDate,
    CalendarDate? dueDate,
    required String description,
    String? note,
  }) async {
    if (myShareCents <= 0 || theirShareCents <= 0) {
      throw ArgumentError(
        'Both myShareCents and theirShareCents must be greater than 0.',
      );
    }

    final entryId = 'entry-split-${_uuid.v4()}';
    final debtId = 'debt-split-${_uuid.v4()}';
    final dateIso = date.toIsoString();
    final cleanNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : null;

    late JournalEntryModel entry;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertSpendableEtbAccountsInTx(
        [paidAccountId],
        roleLabel: 'Paid account',
      );
      final paidAccountRow = await (_db.select(_db.accountsTable)
            ..where((tbl) => tbl.id.equals(paidAccountId)))
          .getSingleOrNull();
      final verifiedCurrency = (paidAccountRow != null &&
              DoubleEntryEngine.isEtb(paidAccountRow.currencyCode))
          ? 'ETB'
          : null;

      final built = DoubleEntryEngine.buildSplitExpense(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        myExpenseAccountId: SystemControlAccounts.expense,
        receivableAccountId: SystemControlAccounts.receivable,
        paidAssetAccountId: paidAccountId,
        myShareCents: myShareCents,
        theirShareCents: theirShareCents,
        occurrenceDate: dateIso,
        movementDate: movementDate?.toIsoString(),
        dueDate: dueDate?.toIsoString(),
        description: description.trim(),
        categoryId: myCategoryId,
        note: cleanNote,
        notes: cleanNote,
        sourceType: 'manual_split',
        currencyCode: verifiedCurrency,
      );

      entry = built['entry'] as JournalEntryModel;
      final postings = built['postings'] as List<PostingModel>;
      final debt = built['debt'] as DebtModel;

      DoubleEntryEngine.validateBalancedEntry(postings);

      await _ensureCategoryExists(
        myCategoryId,
        DoubleEntryEngine.canonicalCategoryNameForSeed(myCategoryId),
        'expense',
      );
      await _insertEntryAndPostingsInTx(entry, postings);
      await _db.into(_db.debtsTable).insert(
            DebtsTableCompanion.insert(
              id: debt.id,
              originEntryId: debt.originEntryId,
              partyId: Value(debt.partyId),
              debtType: debt.debtType.name,
              principalCents: debt.principalCents,
              outstandingCents: debt.outstandingCents,
              dueDate: Value(debt.dueDate),
              description: Value(debt.description),
              sourceType: Value(debt.sourceType),
              sourceRef: Value(debt.sourceRef),
              notes: Value(debt.notes),
              currencyCode: Value(debt.currencyCode),
              status: Value(debt.status.dbValue),
              writeOffEntryId: Value(debt.writeOffEntryId),
              createdAt: debt.createdAt,
              updatedAt: Value(debt.updatedAt ?? debt.createdAt),
            ),
          );
      await _syncVaultGoalsInTx();
    });
    return entry;
  }

  @override
  Future<JournalEntryModel> recordExpenseRefund({
    required String originalEntryId,
    required String refundAccountId,
    required int refundCents,
    required CalendarDate date,
    String? note,
  }) async {
    late JournalEntryModel created;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final accounts =
          await getAccounts(includeArchived: true, includeSystem: true);
      final entries = await getJournalEntries(includeVoided: true);
      final postings = await getPostings();
      final debts = await getDebts();
      final allocations = await getSettlementAllocations();

      final refundEntryId = 'entry-refund-${_uuid.v4()}';
      final built = DoubleEntryEngine.buildExpenseRefund(
        refundEntryId: refundEntryId,
        originalEntryId: originalEntryId,
        refundAccountId: refundAccountId,
        refundCents: refundCents,
        refundDateIso: date.toIsoString(),
        note: note,
        entries: entries,
        postings: postings,
        accounts: accounts,
        debts: debts,
        allocations: allocations,
      );
      created = built['entry'] as JournalEntryModel;
      final refundPostings = built['postings'] as List<PostingModel>;
      await _insertEntryAndPostingsInTx(created, refundPostings);
      await _syncVaultGoalsInTx();
    });
    return created;
  }

  @override
  Future<JournalEntryModel> correctJournalEntry({
    required String originalEntryId,
    required JournalEntryModel replacementEntry,
    required List<PostingModel> replacementPostings,
    required String correctionReason,
  }) async {
    DoubleEntryEngine.validateBalancedEntry(replacementPostings);
    if (!DoubleEntryEngine.isCorrectableEntryType(replacementEntry.entryType)) {
      throw DoubleEntryValidationError(
        'Replacement entry type "${replacementEntry.entryType.dbValue}" is '
        'not supported during correction.',
      );
    }
    if (DoubleEntryEngine.isRefundEntry(replacementEntry)) {
      throw DoubleEntryValidationError(
        'Cannot convert an entry into a refund via correction.',
      );
    }
    final linkedEntry = replacementEntry.copyWith(
      correctedFromEntryId: originalEntryId,
      isVoided: false,
    );
    var returnedEntry = linkedEntry;

    await _db.transaction(() async {
      final accounts =
          await getAccounts(includeArchived: true, includeSystem: true);
      final entries = await getJournalEntries(includeVoided: true);
      final postings = await getPostings();
      final debts = await getDebts();
      final allocations = await getSettlementAllocations();
      final cmSettlements = await getCommitmentSettlements();

      final origMatches = entries.where((e) => e.id == originalEntryId);
      if (origMatches.isEmpty) {
        throw DoubleEntryValidationError(
          'Original journal entry "$originalEntryId" not found.',
        );
      }
      final original = origMatches.first;
      final check = DoubleEntryEngine.canCorrectEntry(
        entry: original,
        entries: entries,
        postings: postings,
        accounts: accounts,
        debts: debts,
        allocations: allocations,
        commitmentSettlements: cmSettlements,
      );
      if (!check.ok) {
        throw DoubleEntryValidationError(
          check.error ?? 'Entry cannot be replaced.',
        );
      }

      final nonSystemReplacementIds = replacementPostings
          .map((p) => p.accountId)
          .where((id) => !SystemControlAccounts.isSystemControlId(id));
      if (linkedEntry.entryType == EntryType.transfer) {
        await _assertTransferEtbAccountsInTx(nonSystemReplacementIds);
      } else {
        await _assertSpendableEtbAccountsInTx(nonSystemReplacementIds);
      }

      final origCandidateIds = <String>{
        original.id,
        if (original.id.startsWith('entry-tx-'))
          original.id.substring('entry-tx-'.length),
        if (original.id.startsWith('entry-'))
          original.id.substring('entry-'.length),
        if (original.legacySourceTxId != null &&
            original.legacySourceTxId!.trim().isNotEmpty)
          original.legacySourceTxId!.trim(),
      }.toList();
      final origTxRows = origCandidateIds.isEmpty
          ? const []
          : await (_db.select(_db.financialTransactions)
                ..where((tbl) => tbl.id.isIn(origCandidateIds))
                ..limit(1))
              .get();
      final origTxRow = origTxRows.isEmpty ? null : origTxRows.first;

      await (_db.update(_db.journalEntriesTable)
            ..where((tbl) => tbl.id.equals(originalEntryId)))
          .write(
        JournalEntriesTableCompanion(
          isVoided: const Value(true),
          voidReason: Value('Corrected: ${correctionReason.trim()}'),
        ),
      );
      await _syncDualWriteSupersededInTx(
        entryId: original.id,
        legacySourceTxId: original.legacySourceTxId,
        isSuperseded: true,
      );
      await _syncCommitmentsForEntryInTx(originalEntryId);

      // Ensure any referenced fee/expense/income category exists safely.
      for (final p in replacementPostings) {
        final catId = p.categoryId?.trim();
        if (catId != null && catId.isNotEmpty) {
          final isIncomeControl = p.accountId == SystemControlAccounts.income &&
              p.direction == PostingDirection.credit;
          await _ensureCategoryExists(
            catId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(catId),
            isIncomeControl ? 'income' : 'expense',
          );
        }
      }

      var entryToInsert = linkedEntry;
      if (origTxRow != null) {
        final newTxId = (linkedEntry.legacySourceTxId != null &&
                linkedEntry.legacySourceTxId!.trim().isNotEmpty)
            ? linkedEntry.legacySourceTxId!.trim()
            : 'tx-${linkedEntry.id}';
        final isTransfer = linkedEntry.entryType == EntryType.transfer;
        final isIncome = !isTransfer &&
            replacementPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.income &&
                  p.direction == PostingDirection.credit,
            );

        late String txType;
        late int txAmountCents;
        late String txCategoryId;
        String? txAccountId;
        String? txDestAccountId;
        String? txNote;
        String? txPayee;

        if (isTransfer) {
          txType = 'transfer';
          PostingModel? src;
          PostingModel? dst;
          PostingModel? fee;
          for (final p in replacementPostings) {
            if (p.accountId == SystemControlAccounts.expense) {
              fee ??= p;
              continue;
            }
            if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              src ??= p;
            } else if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              dst ??= p;
            }
          }
          txAmountCents =
              dst?.amountCents ?? src?.amountCents ?? origTxRow.amountCents;
          txCategoryId = await _resolveTransferMirrorCategoryIdInTx(
            feeCategoryId: fee?.categoryId,
            preferredFallbackId: origTxRow.categoryId,
          );
          txAccountId = src?.accountId ?? origTxRow.accountId;
          txDestAccountId = dst?.accountId ?? origTxRow.destinationAccountId;
          txNote = dst?.note ?? src?.note;
        } else if (isIncome) {
          txType = 'income';
          PostingModel? accDr;
          PostingModel? incCr;
          for (final p in replacementPostings) {
            if (p.accountId == SystemControlAccounts.income &&
                p.direction == PostingDirection.credit) {
              incCr ??= p;
            } else if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              accDr ??= p;
            }
          }
          txAmountCents =
              accDr?.amountCents ?? incCr?.amountCents ?? origTxRow.amountCents;
          txCategoryId = incCr?.categoryId ?? origTxRow.categoryId;
          txAccountId = accDr?.accountId ?? origTxRow.accountId;
          txNote = accDr?.note ?? incCr?.note;
          final sepIdx = linkedEntry.description.indexOf(' — ');
          txPayee = sepIdx > 0
              ? linkedEntry.description.substring(0, sepIdx).trim()
              : null;
        } else {
          txType = 'expense';
          PostingModel? expDr;
          PostingModel? accCr;
          for (final p in replacementPostings) {
            if (p.accountId == SystemControlAccounts.expense &&
                p.direction == PostingDirection.debit &&
                !DoubleEntryEngine.isExpenseFeePosting(p)) {
              expDr ??= p;
            } else if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              accCr ??= p;
            }
          }
          txAmountCents =
              expDr?.amountCents ?? accCr?.amountCents ?? origTxRow.amountCents;
          txCategoryId = expDr?.categoryId ?? origTxRow.categoryId;
          txAccountId = accCr?.accountId ?? origTxRow.accountId;
          txNote = expDr?.note ?? accCr?.note;
          final sepIdx = linkedEntry.description.indexOf(' — ');
          txPayee = sepIdx > 0
              ? linkedEntry.description.substring(0, sepIdx).trim()
              : null;
        }

        if (txType != 'transfer') {
          await _ensureCategoryExists(
            txCategoryId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(txCategoryId),
            txType,
          );
        }

        await _db.into(_db.financialTransactions).insertOnConflictUpdate(
              FinancialTransactionsCompanion.insert(
                id: newTxId,
                categoryId: txCategoryId,
                amountCents: txAmountCents.abs(),
                type: txType,
                transactionDate: linkedEntry.occurrenceDate,
                note: Value(txNote?.trim()),
                payee: Value(txPayee),
                accountId: Value(txAccountId),
                destinationAccountId: Value(txDestAccountId),
                isSuperseded: const Value(false),
                correctedFromId: Value(origTxRow.id),
                correctionReason: Value(correctionReason.trim()),
                createdAt: linkedEntry.createdAt,
              ),
            );
        entryToInsert = linkedEntry.copyWith(legacySourceTxId: newTxId);
      }

      await _insertEntryAndPostingsInTx(entryToInsert, replacementPostings);
      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      await _syncVaultGoalsInTx();
      returnedEntry = entryToInsert;
    });
    return returnedEntry;
  }

  @override
  Future<JournalEntryModel> voidJournalEntry({
    required String entryId,
    required String voidReason,
  }) async {
    late JournalEntryModel updated;
    await _db.transaction(() async {
      updated = await _voidEntryInternalInTx(entryId, voidReason);
    });
    return updated;
  }

  @override
  Future<void> unvoidJournalEntry(String entryId) async {
    await _db.transaction(() async {
      await _unvoidEntryInternalInTx(entryId);
    });
  }

  @override
  Future<List<TransactionModel>> getTransactions({
    CalendarDate? startDate,
    CalendarDate? endDate,
  }) async {
    final categories = await _db.select(_db.financialCategories).get();
    final accounts = await _db.select(_db.accountsTable).get();
    final catNames = {for (final c in categories) c.id: c.name};
    final accNames = {for (final a in accounts) a.id: a.name};

    final query = _db.select(_db.financialTransactions);
    if (startDate != null) {
      query.where(
        (tbl) =>
            tbl.transactionDate.isBiggerOrEqualValue(startDate.toIsoString()),
      );
    }
    if (endDate != null) {
      query.where(
        (tbl) =>
            tbl.transactionDate.isSmallerOrEqualValue(endDate.toIsoString()),
      );
    }
    query.orderBy([(tbl) => OrderingTerm.desc(tbl.transactionDate)]);
    final rows = await query.get();

    return rows.map((r) {
      return TransactionModel(
        id: r.id,
        categoryId: r.categoryId,
        categoryName: r.type == 'transfer'
            ? 'Transfer'
            : (catNames[r.categoryId] ?? 'General'),
        amountCents: r.amountCents,
        type: r.type,
        transactionDate: SharedDateFormatter.parseFlexibleToCalendarDate(
          r.transactionDate,
        ),
        note: r.note,
        payee: r.payee,
        isSuperseded: r.isSuperseded,
        correctedFromId: r.correctedFromId,
        correctionReason: r.correctionReason,
        accountId: r.accountId,
        accountName: r.accountId != null ? accNames[r.accountId!] : null,
        destinationAccountId: r.destinationAccountId,
        destinationAccountName: r.destinationAccountId != null
            ? accNames[r.destinationAccountId!]
            : null,
      );
    }).toList();
  }

  Future<void> _ensureCategoryExists(
    String categoryId,
    String categoryName,
    String type,
  ) async {
    final existing = await (_db.select(_db.financialCategories)
          ..where((tbl) => tbl.id.equals(categoryId)))
        .getSingleOrNull();
    if (existing != null) return;

    if (categoryId == SystemControlAccounts.feeCategoryId) {
      await V6LedgerMigrator.ensureSystemCategory(
        _db,
        categoryId: SystemControlAccounts.feeCategoryId,
        name: categoryName.trim().isEmpty || categoryName.trim() == 'General'
            ? 'Financial Fees'
            : categoryName.trim(),
        type: 'expense',
      );
      return;
    }

    final resolvedName =
        (categoryName.trim().isEmpty || categoryName.trim() == 'General')
            ? DoubleEntryEngine.canonicalCategoryNameForSeed(
                categoryId,
                fallback: 'General',
              )
            : categoryName.trim();

    await _db.into(_db.financialCategories).insertOnConflictUpdate(
          FinancialCategoriesCompanion.insert(
            id: categoryId,
            name: resolvedName,
            type: type == 'income' ? 'income' : 'expense',
            colorHex: const Value('#64748B'),
            isDefault: const Value(false),
            isArchived: const Value(false),
          ),
        );
  }

  Future<String> _resolveTransferMirrorCategoryIdInTx({
    String? feeCategoryId,
    String? preferredFallbackId,
  }) async {
    final cleanFee = feeCategoryId?.trim();
    if (cleanFee != null && cleanFee.isNotEmpty) {
      await _ensureCategoryExists(
        cleanFee,
        DoubleEntryEngine.canonicalCategoryNameForSeed(cleanFee),
        'expense',
      );
      return cleanFee;
    }
    final cleanPreferred = preferredFallbackId?.trim();
    if (cleanPreferred != null && cleanPreferred.isNotEmpty) {
      final preferredRow = await (_db.select(_db.financialCategories)
            ..where((tbl) => tbl.id.equals(cleanPreferred)))
          .getSingleOrNull();
      if (preferredRow != null) return preferredRow.id;
    }
    final allCats = await _db.select(_db.financialCategories).get();
    for (final id in [
      SystemControlAccounts.canonicalDefaultExpenseCategoryId,
      SystemControlAccounts.feeCategoryId,
    ]) {
      if (allCats.any((c) => c.id == id)) return id;
    }
    final firstExpense =
        allCats.where((c) => c.type == 'expense').toList(growable: false);
    if (firstExpense.isNotEmpty) return firstExpense.first.id;
    const fallbackId = SystemControlAccounts.canonicalDefaultExpenseCategoryId;
    await _ensureCategoryExists(fallbackId, 'Other', 'expense');
    return fallbackId;
  }

  @override
  Future<TransactionModel> recordTransaction(TransactionModel tx) async {
    final now = EthiopiaClock.nowUtc();
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _ensureCategoryExists(tx.categoryId, tx.categoryName, tx.type);

      String? effectiveAccountId = tx.accountId?.trim();
      if (effectiveAccountId != null && effectiveAccountId.isNotEmpty) {
        await _assertEtbAccountsInTx([effectiveAccountId]);
      } else if (tx.type == 'transfer') {
        throw DoubleEntryValidationError(
          'Transfer requires both source and destination ETB accounts.',
        );
      } else {
        final activeAssets = await (_db.select(_db.accountsTable)
              ..where((tbl) =>
                  tbl.isSystem.equals(false) &
                  tbl.isArchived.equals(false) &
                  tbl.type.equals('asset')))
            .get();
        final firstEtb = activeAssets.where(
          (a) => DoubleEntryEngine.isEtb(a.currencyCode),
        );
        if (firstEtb.isEmpty) {
          throw DoubleEntryValidationError(
            'An active ETB account is required to record a transaction.',
          );
        }
        effectiveAccountId = firstEtb.first.id;
      }

      if (tx.type == 'transfer') {
        final destId = tx.destinationAccountId?.trim();
        if (destId == null || destId.isEmpty) {
          throw DoubleEntryValidationError(
            'Destination ETB account is required for transfer.',
          );
        }
        await _assertEtbAccountsInTx([effectiveAccountId, destId]);
      }

      await _db.into(_db.financialTransactions).insertOnConflictUpdate(
            FinancialTransactionsCompanion.insert(
              id: tx.id,
              categoryId: tx.categoryId,
              amountCents: tx.amountCents.abs(),
              type: tx.type,
              transactionDate: tx.transactionDate.toIsoString(),
              note: Value(tx.note?.trim()),
              payee: Value(tx.payee?.trim()),
              accountId: Value(effectiveAccountId),
              destinationAccountId: Value(tx.destinationAccountId),
              isSuperseded: Value(tx.isSuperseded),
              correctedFromId: Value(tx.correctedFromId),
              correctionReason: Value(tx.correctionReason),
              createdAt: now,
            ),
          );

      final existingLedger = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) => tbl.legacySourceTxId.equals(tx.id))
            ..limit(1))
          .getSingleOrNull();
      if (existingLedger == null && tx.amountCents > 0) {
        final dateIso = tx.transactionDate.toIsoString();
        final desc = _formatDescription(
          tx.note?.trim().isNotEmpty == true ? tx.note! : tx.categoryName,
          payee: tx.payee,
        );
        final entryId = 'entry-tx-${tx.id}';
        late JournalEntryModel entry;
        late List<PostingModel> postings;

        if (tx.type == 'transfer') {
          final built = DoubleEntryEngine.buildTransfer(
            entryId: entryId,
            fromAssetAccountId: effectiveAccountId,
            toAssetAccountId: tx.destinationAccountId!,
            amountCents: tx.amountCents.abs(),
            date: dateIso,
            description: desc,
            note: tx.note?.trim(),
          );
          entry = (built['entry'] as JournalEntryModel).copyWith(
            legacySourceTxId: tx.id,
            isVoided: tx.isSuperseded,
          );
          postings = built['postings'] as List<PostingModel>;
        } else if (tx.type == 'income') {
          final built = DoubleEntryEngine.buildDirectIncome(
            entryId: entryId,
            destAccountId: effectiveAccountId,
            categoryId: tx.categoryId,
            amountCents: tx.amountCents.abs(),
            date: dateIso,
            description: desc,
            note: tx.note?.trim(),
          );
          entry = (built['entry'] as JournalEntryModel).copyWith(
            legacySourceTxId: tx.id,
            isVoided: tx.isSuperseded,
          );
          postings = built['postings'] as List<PostingModel>;
        } else {
          final built = DoubleEntryEngine.buildDirectExpense(
            entryId: entryId,
            paidAccountId: effectiveAccountId,
            categoryId: tx.categoryId,
            amountCents: tx.amountCents.abs(),
            date: dateIso,
            description: desc,
            note: tx.note?.trim(),
          );
          entry = (built['entry'] as JournalEntryModel).copyWith(
            legacySourceTxId: tx.id,
            isVoided: tx.isSuperseded,
          );
          postings = built['postings'] as List<PostingModel>;
        }
        DoubleEntryEngine.validateBalancedEntry(postings);
        await _insertEntryAndPostingsInTx(entry, postings);
      }
      await _syncVaultGoalsInTx();
    });
    return tx;
  }

  @override
  Future<TransactionModel> correctTransaction({
    required String originalId,
    required int newAmountCents,
    required String newCategoryId,
    required String newCategoryName,
    required String correctionReason,
    String? newNote,
    String? newPayee,
  }) async {
    late TransactionModel result;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final original = await (_db.select(_db.financialTransactions)
            ..where((tbl) => tbl.id.equals(originalId)))
          .getSingle();

      if (original.isSuperseded) {
        throw DoubleEntryValidationError(
          'This transaction has already been superseded and cannot be replaced again.',
        );
      }
      if (original.accountId == null || original.accountId!.trim().isEmpty) {
        throw DoubleEntryValidationError(
          'Legacy unlinked transactions cannot be corrected in ETB mode.',
        );
      }
      if (original.type == 'transfer') {
        final destId = original.destinationAccountId?.trim();
        if (destId == null ||
            destId.isEmpty ||
            destId == original.accountId!.trim()) {
          throw DoubleEntryValidationError(
            'Transfer replacement requires distinct source and destination ETB accounts.',
          );
        }
      }
      await _assertEtbAccountsInTx([
        original.accountId!,
        if (original.destinationAccountId != null)
          original.destinationAccountId!,
      ]);

      final originalLedgerPreCheck = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) =>
                tbl.legacySourceTxId.equals(originalId) |
                tbl.id.equals(originalId) |
                tbl.id.equals('entry-$originalId') |
                tbl.id.equals('entry-tx-$originalId'))
            ..limit(1))
          .getSingleOrNull();
      var origEntryPostings = const <PostingModel>[];
      if (originalLedgerPreCheck != null) {
        final accounts =
            await getAccounts(includeArchived: true, includeSystem: true);
        final entries = await getJournalEntries(includeVoided: true);
        final postings = await getPostings();
        final debts = await getDebts();
        final allocations = await getSettlementAllocations();
        final cmSettlements = await getCommitmentSettlements();
        final check = DoubleEntryEngine.canCorrectEntry(
          entry: _mapJournalEntryRow(originalLedgerPreCheck),
          entries: entries,
          postings: postings,
          accounts: accounts,
          debts: debts,
          allocations: allocations,
          commitmentSettlements: cmSettlements,
        );
        if (!check.ok) {
          throw DoubleEntryValidationError(
            check.error ?? 'Only active ETB transactions can be corrected.',
          );
        }
        origEntryPostings = postings
            .where((p) => p.entryId == originalLedgerPreCheck.id)
            .toList();
      }

      final now = EthiopiaClock.nowUtc();
      final newId = 'tx-${now.millisecondsSinceEpoch}';
      final prefixLen = original.id.length < 8 ? original.id.length : 8;
      final newPrefixLen = newId.length < 8 ? newId.length : 8;

      if (original.type != 'transfer') {
        await _ensureCategoryExists(
          newCategoryId,
          newCategoryName,
          original.type,
        );
      }

      final correctionNote =
          '[Corrected from ${original.id.substring(0, prefixLen)}: $correctionReason] ${newNote ?? original.note ?? ''}';

      await _db.into(_db.financialTransactions).insert(
            FinancialTransactionsCompanion.insert(
              id: newId,
              categoryId: newCategoryId,
              amountCents: newAmountCents.abs(),
              type: original.type,
              transactionDate: original.transactionDate,
              note: Value(correctionNote.trim()),
              payee: Value(newPayee ?? original.payee),
              accountId: Value(original.accountId),
              destinationAccountId: Value(original.destinationAccountId),
              isSuperseded: const Value(false),
              correctedFromId: Value(original.id),
              correctionReason: Value(correctionReason),
              createdAt: now,
            ),
          );

      await (_db.update(_db.financialTransactions)
            ..where((tbl) => tbl.id.equals(original.id)))
          .write(
        FinancialTransactionsCompanion(
          isSuperseded: const Value(true),
          note: Value(
            '[Superseded by ${newId.substring(0, newPrefixLen)}] ${original.note ?? ''}',
          ),
        ),
      );

      final originalLedger = originalLedgerPreCheck;
      if (originalLedger != null) {
        await (_db.update(_db.journalEntriesTable)
              ..where((tbl) => tbl.id.equals(originalLedger.id)))
            .write(
          JournalEntriesTableCompanion(
            isVoided: const Value(true),
            voidReason: Value('Corrected: $correctionReason'),
          ),
        );
        await _syncCommitmentsForEntryInTx(originalLedger.id);
      }

      if (newAmountCents.abs() > 0) {
        final effectiveAccountId = original.accountId!;
        final replacementId = 'entry-tx-$newId';
        final desc = _formatDescription(
          correctionNote.trim(),
          payee: newPayee ?? original.payee,
        );
        final sameOccurrenceDate = originalLedger != null &&
            original.transactionDate == originalLedger.occurrenceDate;
        late Map<String, dynamic> built;
        if (original.type == 'transfer') {
          PostingModel? feePosting;
          PostingModel? dstPosting;
          PostingModel? srcPosting;
          for (final p in origEntryPostings) {
            if (p.accountId == SystemControlAccounts.expense) {
              feePosting ??= p;
            } else if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              dstPosting ??= p;
            } else if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              srcPosting ??= p;
            }
          }
          final preservedFeeCents = feePosting?.amountCents ?? 0;
          final preservedFeeCategoryId =
              preservedFeeCents > 0 ? feePosting?.categoryId : null;
          final preservedMovementDate = sameOccurrenceDate
              ? (dstPosting?.accountMovementDate ??
                  srcPosting?.accountMovementDate ??
                  original.transactionDate)
              : original.transactionDate;
          built = DoubleEntryEngine.buildTransfer(
            entryId: replacementId,
            fromAssetAccountId: effectiveAccountId,
            toAssetAccountId: original.destinationAccountId!,
            amountCents: newAmountCents.abs(),
            transferFeeCents: preservedFeeCents,
            feeExpenseAccountId:
                preservedFeeCents > 0 ? SystemControlAccounts.expense : null,
            feeCategoryId: preservedFeeCategoryId,
            date: original.transactionDate,
            movementDate: preservedMovementDate,
            description: desc,
            note: correctionNote.trim(),
          );
          final rawEntry = built['entry'] as JournalEntryModel;
          built['entry'] = rawEntry.copyWith(
            correctedFromEntryId: originalLedger?.id,
          );
        } else if (original.type == 'income') {
          PostingModel? drAcc;
          for (final p in origEntryPostings) {
            if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              drAcc ??= p;
            }
          }
          final preservedMovementDate = sameOccurrenceDate
              ? (drAcc?.accountMovementDate ?? original.transactionDate)
              : original.transactionDate;
          built = DoubleEntryEngine.buildDirectIncome(
            entryId: replacementId,
            destAccountId: effectiveAccountId,
            categoryId: newCategoryId,
            amountCents: newAmountCents.abs(),
            date: original.transactionDate,
            movementDate: preservedMovementDate,
            description: desc,
            note: correctionNote.trim(),
            correctedFromEntryId: originalLedger?.id,
          );
        } else {
          PostingModel? crAcc;
          int origFeeCents = 0;
          String? origFeeCategoryId;
          for (final p in origEntryPostings) {
            if (p.direction == PostingDirection.debit &&
                DoubleEntryEngine.isExpenseFeePosting(p)) {
              origFeeCents += p.amountCents;
              origFeeCategoryId ??= p.categoryId;
            } else if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              crAcc ??= p;
            }
          }
          final preservedMovementDate = sameOccurrenceDate
              ? (crAcc?.accountMovementDate ?? original.transactionDate)
              : original.transactionDate;
          if (origFeeCents > 0) {
            final effectiveFeeCat = (origFeeCategoryId != null &&
                    origFeeCategoryId.trim().isNotEmpty)
                ? origFeeCategoryId.trim()
                : SystemControlAccounts.feeCategoryId;
            await _ensureCategoryExists(
              effectiveFeeCat,
              DoubleEntryEngine.canonicalCategoryNameForSeed(effectiveFeeCat),
              'expense',
            );
          }
          built = DoubleEntryEngine.buildDirectExpense(
            entryId: replacementId,
            paidAccountId: effectiveAccountId,
            categoryId: newCategoryId,
            amountCents: newAmountCents.abs(),
            feeCents: origFeeCents,
            feeCategoryId: origFeeCents > 0
                ? (origFeeCategoryId ?? SystemControlAccounts.feeCategoryId)
                : null,
            date: original.transactionDate,
            movementDate: preservedMovementDate,
            description: desc,
            note: correctionNote.trim(),
            correctedFromEntryId: originalLedger?.id,
          );
        }
        final replacementEntry = (built['entry'] as JournalEntryModel).copyWith(
          legacySourceTxId: newId,
        );
        final replacementPostings = built['postings'] as List<PostingModel>;
        DoubleEntryEngine.validateBalancedEntry(replacementPostings);
        await _insertEntryAndPostingsInTx(
            replacementEntry, replacementPostings);
      }

      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      await _syncVaultGoalsInTx();

      result = TransactionModel(
        id: newId,
        categoryId: newCategoryId,
        categoryName: newCategoryName,
        amountCents: newAmountCents.abs(),
        type: original.type,
        transactionDate: SharedDateFormatter.parseFlexibleToCalendarDate(
          original.transactionDate,
        ),
        note: correctionNote.trim(),
        payee: newPayee ?? original.payee,
        isSuperseded: false,
        correctedFromId: original.id,
        correctionReason: correctionReason,
        accountId: original.accountId,
        destinationAccountId: original.destinationAccountId,
      );
    });

    return result;
  }

  @override
  Future<void> deleteTransaction(String id) async {
    await _db.transaction(() async {
      final linkedEntries = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) =>
                tbl.id.equals(id) |
                tbl.id.equals('entry-$id') |
                tbl.id.equals('entry-tx-$id') |
                tbl.legacySourceTxId.equals(id)))
          .get();
      for (final linked in linkedEntries) {
        await _voidEntryInternalInTx(linked.id, 'Deleted via Finance UI');
      }
      await (_db.delete(_db.financialTransactions)
            ..where((tbl) => tbl.id.equals(id)))
          .go();
      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      await _syncVaultGoalsInTx();
    });
  }

  @override
  Future<void> restoreTransaction(TransactionModel tx) async {
    await _db.transaction(() async {
      final acctId = tx.accountId?.trim();
      if (acctId == null || acctId.isEmpty) {
        throw DoubleEntryValidationError(
          'Legacy unlinked transactions cannot be restored in ETB mode.',
        );
      }
      final destId = tx.destinationAccountId?.trim();
      await _assertEtbAccountsInTx([
        acctId,
        if (destId != null && destId.isNotEmpty) destId,
      ]);

      final existingLinked = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) =>
                tbl.id.equals(tx.id) |
                tbl.id.equals('entry-${tx.id}') |
                tbl.id.equals('entry-tx-${tx.id}') |
                tbl.legacySourceTxId.equals(tx.id)))
          .get();
      for (final linked in existingLinked) {
        await _unvoidEntryInternalInTx(linked.id);
      }

      await recordTransaction(tx.copyWith(isSuperseded: false));
      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      await _syncVaultGoalsInTx();
    });
  }

  // ==========================================================================
  // IDebtRepositoryContract (Debts, Parties, Settlements, Commitments, Savings)
  // ==========================================================================

  @override
  Future<List<DebtModel>> getDebts({DebtType? type, DebtStatus? status}) async {
    final query = _db.select(_db.debtsTable);
    if (type != null) {
      query.where((tbl) => tbl.debtType.equals(type.name));
    }
    if (status != null) {
      query.where((tbl) => tbl.status.equals(status.dbValue));
    }
    query.orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]);
    final rows = await query.get();
    return rows.map(_mapDebtRow).toList();
  }

  @override
  Future<List<PartyModel>> getParties({bool includeArchived = false}) async {
    final query = _db.select(_db.partiesTable);
    if (!includeArchived) {
      query.where((tbl) => tbl.isArchived.equals(false));
    }
    query.orderBy([(tbl) => OrderingTerm.asc(tbl.name)]);
    final rows = await query.get();

    return rows.map(_mapPartyRow).toList();
  }

  PartyModel _mapPartyRow(PartiesTableData r) {
    return PartyModel(
      id: r.id,
      name: r.name,
      partyType: r.partyType,
      phone: r.phone,
      notes: r.notes,
      isArchived: r.isArchived,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
    );
  }

  String _normalizePartyType(String raw) {
    final trimmed = raw.trim();
    final value = trimmed.isEmpty ? 'person' : trimmed;
    if (value.length > 50) {
      throw DoubleEntryValidationError(
        'Person type must be 50 characters or fewer.',
      );
    }
    return value;
  }

  String? _normalizeOptionalText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  Future<PartyModel> createParty(PartyModel party) async {
    final cleanName = party.name.trim();
    if (cleanName.isEmpty) {
      throw DoubleEntryValidationError('Person name is required.');
    }
    final cleanPartyType = _normalizePartyType(party.partyType);
    final cleanPhone = _normalizeOptionalText(party.phone);
    final cleanNotes = _normalizeOptionalText(party.notes);
    final effectiveUpdatedAt = party.updatedAt ?? party.createdAt;
    await _db.into(_db.partiesTable).insertOnConflictUpdate(
          PartiesTableCompanion.insert(
            id: party.id,
            name: cleanName,
            partyType: Value(cleanPartyType),
            phone: Value(cleanPhone),
            notes: Value(cleanNotes),
            isArchived: Value(party.isArchived),
            createdAt: party.createdAt,
            updatedAt: Value(effectiveUpdatedAt),
          ),
        );
    final persisted = await (_db.select(_db.partiesTable)
          ..where((tbl) => tbl.id.equals(party.id)))
        .getSingle();
    return _mapPartyRow(persisted);
  }

  @override
  Future<PartyModel> updateParty(PartyModel party) async {
    final cleanName = party.name.trim();
    if (cleanName.isEmpty) {
      throw DoubleEntryValidationError('Person name is required.');
    }
    final cleanPartyType = _normalizePartyType(party.partyType);
    final cleanPhone = _normalizeOptionalText(party.phone);
    final cleanNotes = _normalizeOptionalText(party.notes);
    return _db.transaction(() async {
      final existing = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(party.id)))
          .getSingleOrNull();
      if (existing == null) {
        throw DoubleEntryValidationError('Person not found.');
      }
      final effectiveUpdatedAt = party.updatedAt ?? EthiopiaClock.nowUtc();
      await (_db.update(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(party.id)))
          .write(
        PartiesTableCompanion(
          name: Value(cleanName),
          partyType: Value(cleanPartyType),
          phone: Value(cleanPhone),
          notes: Value(cleanNotes),
          isArchived: Value(party.isArchived),
          updatedAt: Value(effectiveUpdatedAt),
        ),
      );
      final persisted = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(party.id)))
          .getSingle();
      return _mapPartyRow(persisted);
    });
  }

  @override
  Future<void> archiveParty(String id) async {
    await _db.transaction(() async {
      final partyRow = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(id)))
          .getSingleOrNull();
      if (partyRow == null) {
        throw DoubleEntryValidationError('Person not found.');
      }
      final partyDebts = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.partyId.equals(id)))
          .get();
      final hasActiveDebts = partyDebts.any(
        (d) =>
            d.status == DebtStatus.active.dbValue ||
            (d.outstandingCents > 0 &&
                d.status != DebtStatus.settled.dbValue &&
                d.status != DebtStatus.writtenOff.dbValue &&
                d.status != DebtStatus.voided.dbValue),
      );
      if (hasActiveDebts) {
        throw DoubleEntryValidationError(
          'Cannot archive "${partyRow.name}" while active receivables or '
          'payables remain open. Settle or write off active balances first.',
        );
      }
      await (_db.update(_db.partiesTable)..where((tbl) => tbl.id.equals(id)))
          .write(
        PartiesTableCompanion(
          isArchived: const Value(true),
          updatedAt: Value(EthiopiaClock.nowUtc()),
        ),
      );
    });
  }

  @override
  Future<void> unarchiveParty(String id) async {
    await _db.transaction(() async {
      final partyRow = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(id)))
          .getSingleOrNull();
      if (partyRow == null) {
        throw DoubleEntryValidationError('Person not found.');
      }
      await (_db.update(_db.partiesTable)..where((tbl) => tbl.id.equals(id)))
          .write(
        PartiesTableCompanion(
          isArchived: const Value(false),
          updatedAt: Value(EthiopiaClock.nowUtc()),
        ),
      );
    });
  }

  @override
  Future<List<SettlementAllocationModel>> getSettlementAllocations() async {
    final rows = await _db.select(_db.settlementAllocationsTable).get();
    return rows
        .map((r) => SettlementAllocationModel(
              id: r.id,
              settlementEntryId: r.settlementEntryId,
              debtId: r.debtId,
              allocatedCents: r.allocatedCents,
              settlementDate: r.settlementDate,
            ))
        .toList();
  }

  @override
  Future<DebtModel> recordDebt(DebtModel debt) async {
    if (debt.debtType == DebtType.payable && debt.partyId == null) {
      throw DoubleEntryValidationError(
        'Payable debts require an assigned party.',
      );
    }
    final effectiveUpdatedAt = debt.updatedAt ?? debt.createdAt;
    await _db.into(_db.debtsTable).insert(
          DebtsTableCompanion.insert(
            id: debt.id,
            originEntryId: debt.originEntryId,
            partyId: Value(debt.partyId),
            debtType: debt.debtType.name,
            principalCents: debt.principalCents,
            outstandingCents: debt.outstandingCents,
            dueDate: Value(debt.dueDate),
            description: Value(debt.description),
            sourceType: Value(debt.sourceType),
            sourceRef: Value(debt.sourceRef),
            notes: Value(debt.notes),
            currencyCode: Value(debt.currencyCode),
            status: Value(debt.status.dbValue),
            writeOffEntryId: Value(debt.writeOffEntryId),
            createdAt: debt.createdAt,
            updatedAt: Value(effectiveUpdatedAt),
          ),
        );
    return debt.copyWith(updatedAt: effectiveUpdatedAt);
  }

  @override
  Future<DebtModel> recordDebtWithEntry({
    required JournalEntryModel entry,
    required List<PostingModel> postings,
    required DebtModel debt,
  }) async {
    if (debt.debtType == DebtType.payable && debt.partyId == null) {
      throw DoubleEntryValidationError(
        'Payable debts require an assigned party.',
      );
    }
    DoubleEntryEngine.validateBalancedEntry(postings);
    final effectiveUpdatedAt = debt.updatedAt ?? debt.createdAt;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertSpendableEtbAccountsInTx(
        postings.map((p) => p.accountId),
        roleLabel: 'Debt account',
      );
      await _insertEntryAndPostingsInTx(entry, postings);
      await _db.into(_db.debtsTable).insert(
            DebtsTableCompanion.insert(
              id: debt.id,
              originEntryId: debt.originEntryId,
              partyId: Value(debt.partyId),
              debtType: debt.debtType.name,
              principalCents: debt.principalCents,
              outstandingCents: debt.outstandingCents,
              dueDate: Value(debt.dueDate),
              description: Value(debt.description),
              sourceType: Value(debt.sourceType),
              sourceRef: Value(debt.sourceRef),
              notes: Value(debt.notes),
              currencyCode: Value(debt.currencyCode),
              status: Value(debt.status.dbValue),
              writeOffEntryId: Value(debt.writeOffEntryId),
              createdAt: debt.createdAt,
              updatedAt: Value(effectiveUpdatedAt),
            ),
          );
    });
    return debt.copyWith(updatedAt: effectiveUpdatedAt);
  }

  @override
  Future<DebtModel> recordOpeningDebt({
    required JournalEntryModel entry,
    required List<PostingModel> postings,
    required DebtModel debt,
  }) async {
    if (entry.entryType != EntryType.debtIssuance || entry.isVoided) {
      throw DoubleEntryValidationError(
        'Opening debt requires an active debtIssuance journal entry.',
      );
    }
    if (debt.originEntryId != entry.id) {
      throw DoubleEntryValidationError(
        'Opening debt originEntryId must match entry id.',
      );
    }
    if (debt.principalCents <= 0 ||
        debt.outstandingCents != debt.principalCents ||
        debt.status != DebtStatus.active) {
      throw DoubleEntryValidationError(
        'Opening debt must start active with positive principal equal to outstanding balance.',
      );
    }
    if (debt.debtType == DebtType.payable && debt.partyId == null) {
      throw DoubleEntryValidationError(
        'Payable debts require an assigned party.',
      );
    }
    if (debt.sourceType != 'opening_balance') {
      throw DoubleEntryValidationError(
        'Opening debt must carry sourceType "opening_balance".',
      );
    }
    if (!DoubleEntryEngine.isEtb(debt.currencyCode ?? '')) {
      throw DoubleEntryValidationError(
        'First-release reporting supports ETB writes only; opening debt requires explicit currencyCode "ETB".',
      );
    }

    final expectedControlId = debt.debtType == DebtType.payable
        ? SystemControlAccounts.payable
        : SystemControlAccounts.receivable;
    final expectedControlDirection = debt.debtType == DebtType.payable
        ? PostingDirection.credit
        : PostingDirection.debit;
    final expectedEquityDirection = debt.debtType == DebtType.payable
        ? PostingDirection.debit
        : PostingDirection.credit;
    final hasExpectedControl = postings.any(
      (p) =>
          p.accountId == expectedControlId &&
          p.direction == expectedControlDirection,
    );
    final hasEquity = postings.any(
      (p) =>
          p.accountId == SystemControlAccounts.equity &&
          p.direction == expectedEquityDirection,
    );
    final hasDisallowedPosting = postings.any(
      (p) =>
          (p.accountId != expectedControlId &&
              p.accountId != SystemControlAccounts.equity) ||
          (p.accountId == expectedControlId &&
              p.direction != expectedControlDirection) ||
          (p.accountId == SystemControlAccounts.equity &&
              p.direction != expectedEquityDirection),
    );
    if (!hasExpectedControl || !hasEquity || hasDisallowedPosting) {
      throw DoubleEntryValidationError(
        'Opening debt postings must strictly pair $expectedControlId with opening equity in the proper debit/credit directions (no cash, income, expense, or fee postings).',
      );
    }
    DoubleEntryEngine.validateBalancedEntry(postings);

    final effectiveUpdatedAt = debt.updatedAt ?? debt.createdAt;
    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      if (debt.partyId != null) {
        final partyRow = await (_db.select(_db.partiesTable)
              ..where((tbl) => tbl.id.equals(debt.partyId!)))
            .getSingleOrNull();
        if (partyRow == null) {
          throw DoubleEntryValidationError('Selected person was not found.');
        }
        if (partyRow.isArchived) {
          throw DoubleEntryValidationError(
            'Cannot create an opening debt for archived person "${partyRow.name}".',
          );
        }
      }
      await _insertEntryAndPostingsInTx(
        entry,
        postings,
        allowValidatedEquityDebtEntry: true,
      );
      await _db.into(_db.debtsTable).insert(
            DebtsTableCompanion.insert(
              id: debt.id,
              originEntryId: debt.originEntryId,
              partyId: Value(debt.partyId),
              debtType: debt.debtType.name,
              principalCents: debt.principalCents,
              outstandingCents: debt.outstandingCents,
              dueDate: Value(debt.dueDate),
              description: Value(debt.description),
              sourceType: Value(debt.sourceType),
              sourceRef: Value(debt.sourceRef),
              notes: Value(debt.notes),
              currencyCode: const Value('ETB'),
              status: Value(debt.status.dbValue),
              writeOffEntryId: Value(debt.writeOffEntryId),
              createdAt: debt.createdAt,
              updatedAt: Value(effectiveUpdatedAt),
            ),
          );
    });
    return debt.copyWith(currencyCode: 'ETB', updatedAt: effectiveUpdatedAt);
  }

  @override
  Future<SettlementAllocationModel> recordSettlement({
    required SettlementAllocationModel allocation,
    required JournalEntryModel settlementEntry,
    required List<PostingModel> settlementPostings,
    required DebtModel updatedDebt,
  }) async {
    if (allocation.allocatedCents <= 0) {
      throw DoubleEntryValidationError(
        'Allocated principal must be positive, got ${allocation.allocatedCents}.',
      );
    }
    if (updatedDebt.id != allocation.debtId) {
      throw DoubleEntryValidationError(
        'Settlement debt mismatch: allocation targets "${allocation.debtId}" '
        'but updatedDebt targets "${updatedDebt.id}".',
      );
    }
    if (allocation.settlementEntryId != settlementEntry.id) {
      throw DoubleEntryValidationError(
        'Settlement entry mismatch: allocation targets '
        '"${allocation.settlementEntryId}" but entry is "${settlementEntry.id}".',
      );
    }
    if (settlementEntry.isVoided) {
      throw DoubleEntryValidationError(
        'Cannot record a voided settlement entry.',
      );
    }
    DoubleEntryEngine.validateBalancedEntry(settlementPostings);

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      final debtRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(allocation.debtId)))
          .getSingleOrNull();
      if (debtRow == null) {
        throw DoubleEntryValidationError(
          'Referenced debt "${allocation.debtId}" not found.',
        );
      }

      final liveDebt = _mapDebtRow(debtRow);
      await _assertEtbDebtInTx(debtRow.id, debtOverride: liveDebt);

      // Recompute authoritative pre-settlement status and remaining balance
      // from the live debt row and non-voided settlement allocations inside
      // this transaction (never trust the caller-supplied updatedDebt snapshot).
      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      final reconciledRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(allocation.debtId)))
          .getSingle();
      final reconciledDebt = _mapDebtRow(reconciledRow);

      if (reconciledDebt.status != DebtStatus.active) {
        throw DoubleEntryValidationError(
          'Cannot settle debt in status "${reconciledDebt.status.name}".',
        );
      }
      if (allocation.allocatedCents > reconciledDebt.outstandingCents) {
        throw DoubleEntryValidationError(
          'Over-allocation rejected: ${allocation.allocatedCents} exceeds '
          'outstanding ${reconciledDebt.outstandingCents}.',
        );
      }

      if (reconciledDebt.debtType == DebtType.receivable) {
        final grossDebitAsset = settlementPostings
            .where(
              (p) =>
                  !SystemControlAccounts.isSystemControlId(p.accountId) &&
                  p.direction == PostingDirection.debit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        final feeCreditAsset = settlementPostings
            .where(
              (p) =>
                  !SystemControlAccounts.isSystemControlId(p.accountId) &&
                  p.direction == PostingDirection.credit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        if (grossDebitAsset > 0 && feeCreditAsset >= grossDebitAsset) {
          throw DoubleEntryValidationError(
            'Transaction fee cannot consume or exceed the incoming amount '
            '(net cash received must be greater than 0 ETB).',
          );
        }
      }

      await _assertSpendableEtbAccountsInTx(
        settlementPostings.map((p) => p.accountId),
        roleLabel: 'Settlement account',
      );
      await _insertEntryAndPostingsInTx(settlementEntry, settlementPostings);

      await _db.into(_db.settlementAllocationsTable).insert(
            SettlementAllocationsTableCompanion.insert(
              id: allocation.id,
              settlementEntryId: allocation.settlementEntryId,
              debtId: allocation.debtId,
              allocatedCents: allocation.allocatedCents,
              settlementDate: allocation.settlementDate,
            ),
          );

      await V7LedgerHardener.reconcileAllDebtsV7(_db);
    });

    return allocation;
  }

  @override
  Future<MultiDebtSettlementBuildResult> recordMultiDebtSettlement({
    required String settlementEntryId,
    required String partyId,
    required DebtType debtType,
    required String settlementAssetAccountId,
    required int repaymentPrincipalCents,
    DebtAllocationStrategy strategy = DebtAllocationStrategy.oldestFirst,
    List<ManualDebtAllocationInput>? manualAllocations,
    int interestCents = 0,
    String? interestAccountId,
    int feeCents = 0,
    String? feeAccountId,
    String? feeCategoryId,
    String? feeNote,
    required String settlementDate,
    required String description,
    DateTime? createdAt,
  }) async {
    late MultiDebtSettlementBuildResult persistedResult;

    await _db.transaction(() async {
      persistedResult = await _persistMultiDebtSettlementInTx(
        settlementEntryId: settlementEntryId,
        partyId: partyId,
        debtType: debtType,
        settlementAssetAccountId: settlementAssetAccountId,
        repaymentPrincipalCents: repaymentPrincipalCents,
        strategy: strategy,
        manualAllocations: manualAllocations,
        interestCents: interestCents,
        interestAccountId: interestAccountId,
        feeCents: feeCents,
        feeAccountId: feeAccountId,
        feeCategoryId: feeCategoryId,
        feeNote: feeNote,
        settlementDate: settlementDate,
        description: description,
        createdAt: createdAt,
      );
    });

    return persistedResult;
  }

  Future<MultiDebtSettlementBuildResult> _persistMultiDebtSettlementInTx({
    required String settlementEntryId,
    required String partyId,
    required DebtType debtType,
    required String settlementAssetAccountId,
    required int repaymentPrincipalCents,
    DebtAllocationStrategy strategy = DebtAllocationStrategy.oldestFirst,
    List<ManualDebtAllocationInput>? manualAllocations,
    int interestCents = 0,
    String? interestAccountId,
    int feeCents = 0,
    String? feeAccountId,
    String? feeCategoryId,
    String? feeNote,
    required String settlementDate,
    CalendarDate? movementDate,
    required String description,
    DateTime? createdAt,
  }) async {
    await V6LedgerMigrator.ensureSystemControlAccounts(_db);

    // Recompute authoritative balances from live allocations inside this
    // transaction before planning/validating the new multi-loan settlement.
    await V7LedgerHardener.reconcileAllDebtsV7(_db);

    final accountRows = await _db.select(_db.accountsTable).get();
    final entryRows = await _db.select(_db.journalEntriesTable).get();
    final postingRows = await _db.select(_db.postingsTable).get();
    final debtRows = await _db.select(_db.debtsTable).get();
    final allocRows = await _db.select(_db.settlementAllocationsTable).get();

    final liveAccounts = accountRows.map(_mapAccountRow).toList();
    final liveEntries = entryRows.map(_mapJournalEntryRow).toList();
    final livePostings = postingRows
        .map(
          (r) => PostingModel(
            id: r.id,
            entryId: r.entryId,
            accountId: r.accountId,
            amountCents: r.amountCents,
            direction: r.direction == 'debit'
                ? PostingDirection.debit
                : PostingDirection.credit,
            accountMovementDate: r.accountMovementDate,
            categoryId: r.categoryId,
            note: r.note,
          ),
        )
        .toList();
    final liveDebts = debtRows.map(_mapDebtRow).toList();
    final liveAllocations = allocRows
        .map(
          (r) => SettlementAllocationModel(
            id: r.id,
            settlementEntryId: r.settlementEntryId,
            debtId: r.debtId,
            allocatedCents: r.allocatedCents,
            settlementDate: r.settlementDate,
          ),
        )
        .toList();

    await _assertSpendableEtbAccountsInTx(
      <String>[settlementAssetAccountId.trim()],
      roleLabel: 'Settlement account',
    );

    final built = DoubleEntryEngine.buildMultiDebtSettlement(
      settlementEntryId: settlementEntryId,
      partyId: partyId,
      debtType: debtType,
      settlementAssetAccountId: settlementAssetAccountId,
      repaymentPrincipalCents: repaymentPrincipalCents,
      debts: liveDebts,
      entries: liveEntries,
      postings: livePostings,
      accounts: liveAccounts,
      existingAllocations: liveAllocations,
      strategy: strategy,
      manualAllocations: manualAllocations,
      interestCents: interestCents,
      interestAccountId: interestAccountId,
      feeCents: feeCents,
      feeAccountId: feeAccountId,
      feeCategoryId: feeCategoryId,
      feeNote: feeNote,
      settlementDate: settlementDate,
      description: description,
      createdAt: createdAt,
    );

    for (final planned in built.plan.allocations) {
      await _assertEtbDebtInTx(
        planned.debt.id,
        debtOverride: planned.debt,
      );
    }

    final finalPostings = movementDate != null
        ? built.postings
            .map(
              (p) => (!SystemControlAccounts.isSystemControlId(p.accountId) ||
                      DoubleEntryEngine.isExpenseFeePosting(p))
                  ? p.copyWith(
                      accountMovementDate: movementDate.toIsoString(),
                    )
                  : p,
            )
            .toList(growable: false)
        : built.postings;

    await _assertSpendableEtbAccountsInTx(
      finalPostings.map((p) => p.accountId),
      roleLabel: 'Settlement account',
    );

    DoubleEntryEngine.validateBalancedEntry(finalPostings);
    await _insertEntryAndPostingsInTx(built.entry, finalPostings);

    for (final alloc in built.allocations) {
      await _db.into(_db.settlementAllocationsTable).insert(
            SettlementAllocationsTableCompanion.insert(
              id: alloc.id,
              settlementEntryId: alloc.settlementEntryId,
              debtId: alloc.debtId,
              allocatedCents: alloc.allocatedCents,
              settlementDate: alloc.settlementDate,
            ),
          );
    }

    await V7LedgerHardener.reconcileAllDebtsV7(_db);

    final targetIds = built.allocations.map((a) => a.debtId).toList();
    final updatedRows = await (_db.select(_db.debtsTable)
          ..where((tbl) => tbl.id.isIn(targetIds)))
        .get();
    final updatedById = {
      for (final row in updatedRows) row.id: _mapDebtRow(row),
    };
    final reconciledUpdatedDebts = <DebtModel>[
      for (final alloc in built.allocations)
        updatedById[alloc.debtId] ??
            (throw DoubleEntryValidationError(
              'Persisted debt "${alloc.debtId}" missing after '
              'reconciliation.',
            )),
    ];

    return MultiDebtSettlementBuildResult(
      entry: built.entry,
      postings: finalPostings,
      allocations: built.allocations,
      updatedDebts: List<DebtModel>.unmodifiable(reconciledUpdatedDebts),
      plan: built.plan,
    );
  }

  @override
  Future<ThirdPartyPaidExpenseBuildResult> recordThirdPartyPaidExpense({
    required String entryId,
    required String debtId,
    required String partyId,
    required int amountCents,
    required String occurrenceDate,
    required String description,
    required String categoryId,
    String expenseAccountId = SystemControlAccounts.expense,
    String payableAccountId = SystemControlAccounts.payable,
    String? dueDate,
    String? sourceRef,
    String? notes,
    DateTime? createdAt,
  }) async {
    late ThirdPartyPaidExpenseBuildResult persistedResult;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      final cleanPartyId = partyId.trim();
      if (cleanPartyId.isEmpty) {
        throw DoubleEntryValidationError(
          'Payable debts require an assigned party.',
        );
      }
      final partyRow = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(cleanPartyId)))
          .getSingleOrNull();
      if (partyRow == null) {
        throw DoubleEntryValidationError(
          'Person "$cleanPartyId" was not found.',
        );
      }
      if (partyRow.isArchived) {
        throw DoubleEntryValidationError(
          'Archived person "${partyRow.name}" cannot be used for a new '
          'third-party expense.',
        );
      }

      final accountRows = await _db.select(_db.accountsTable).get();
      final categoryRows = await _db.select(_db.financialCategories).get();
      final liveAccounts = accountRows.map(_mapAccountRow).toList();
      final liveCategories = categoryRows.map(_mapCategoryRow).toList();

      final built = DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
        entryId: entryId,
        debtId: debtId,
        partyId: cleanPartyId,
        amountCents: amountCents,
        occurrenceDate: occurrenceDate,
        description: description,
        categoryId: categoryId,
        expenseAccountId: expenseAccountId,
        payableAccountId: payableAccountId,
        accounts: liveAccounts,
        categories: liveCategories,
        currencyCode: 'ETB',
        dueDate: dueDate,
        sourceRef: sourceRef,
        notes: notes,
        createdAt: createdAt,
      );

      await _assertEtbAccountsInTx(built.postings.map((p) => p.accountId));
      await _insertEntryAndPostingsInTx(
        built.entry,
        built.postings,
        allowValidatedNonCashControlEntry: true,
      );

      final effectiveUpdatedAt = built.debt.updatedAt ?? built.debt.createdAt;
      await _db.into(_db.debtsTable).insert(
            DebtsTableCompanion.insert(
              id: built.debt.id,
              originEntryId: built.debt.originEntryId,
              partyId: Value(built.debt.partyId),
              debtType: built.debt.debtType.name,
              principalCents: built.debt.principalCents,
              outstandingCents: built.debt.outstandingCents,
              dueDate: Value(built.debt.dueDate),
              description: Value(built.debt.description),
              sourceType: Value(built.debt.sourceType),
              sourceRef: Value(built.debt.sourceRef),
              notes: Value(built.debt.notes),
              currencyCode: Value(built.debt.currencyCode),
              status: Value(built.debt.status.dbValue),
              writeOffEntryId: Value(built.debt.writeOffEntryId),
              createdAt: built.debt.createdAt,
              updatedAt: Value(effectiveUpdatedAt),
            ),
          );

      await V7LedgerHardener.reconcileAllDebtsV7(_db);

      final persistedDebtRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(built.debt.id)))
          .getSingleOrNull();
      if (persistedDebtRow == null) {
        throw DoubleEntryValidationError(
          'Persisted debt "${built.debt.id}" missing after reconciliation.',
        );
      }

      persistedResult = ThirdPartyPaidExpenseBuildResult(
        entry: built.entry,
        postings: built.postings,
        debt: _mapDebtRow(persistedDebtRow),
      );
    });

    return persistedResult;
  }

  @override
  Future<ReceivableFundedExpenseBuildResult> recordReceivableFundedExpense({
    required String settlementEntryId,
    required String partyId,
    required int expenseAmountCents,
    required String expenseDate,
    required String description,
    required String categoryId,
    List<String>? eligibleDebtIds,
    DebtAllocationStrategy strategy = DebtAllocationStrategy.oldestFirst,
    List<ManualDebtAllocationInput>? manualAllocations,
    String expenseAccountId = SystemControlAccounts.expense,
    String receivableAccountId = SystemControlAccounts.receivable,
    String? note,
    DateTime? createdAt,
  }) async {
    late ReceivableFundedExpenseBuildResult persistedResult;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      // Recompute authoritative balances from live allocations inside this
      // transaction before planning/validating the receivable offset.
      await V7LedgerHardener.reconcileAllDebtsV7(_db);

      final cleanPartyId = partyId.trim();
      if (cleanPartyId.isEmpty) {
        throw DoubleEntryValidationError(
          'A valid person/party ID is required for a receivable-funded expense.',
        );
      }
      final partyRow = await (_db.select(_db.partiesTable)
            ..where((tbl) => tbl.id.equals(cleanPartyId)))
          .getSingleOrNull();
      if (partyRow == null) {
        throw DoubleEntryValidationError(
          'Person "$cleanPartyId" was not found.',
        );
      }

      final accountRows = await _db.select(_db.accountsTable).get();
      final categoryRows = await _db.select(_db.financialCategories).get();
      final entryRows = await _db.select(_db.journalEntriesTable).get();
      final postingRows = await _db.select(_db.postingsTable).get();
      final debtRows = await _db.select(_db.debtsTable).get();
      final allocRows = await _db.select(_db.settlementAllocationsTable).get();

      final liveAccounts = accountRows.map(_mapAccountRow).toList();
      final liveCategories = categoryRows.map(_mapCategoryRow).toList();
      final liveEntries = entryRows.map(_mapJournalEntryRow).toList();
      final livePostings = postingRows
          .map(
            (r) => PostingModel(
              id: r.id,
              entryId: r.entryId,
              accountId: r.accountId,
              amountCents: r.amountCents,
              direction: r.direction == 'debit'
                  ? PostingDirection.debit
                  : PostingDirection.credit,
              accountMovementDate: r.accountMovementDate,
              categoryId: r.categoryId,
              note: r.note,
            ),
          )
          .toList();
      final liveDebts = debtRows.map(_mapDebtRow).toList();
      final liveAllocations = allocRows
          .map(
            (r) => SettlementAllocationModel(
              id: r.id,
              settlementEntryId: r.settlementEntryId,
              debtId: r.debtId,
              allocatedCents: r.allocatedCents,
              settlementDate: r.settlementDate,
            ),
          )
          .toList();

      List<DebtModel> candidateDebts = liveDebts;
      if (eligibleDebtIds != null) {
        if (eligibleDebtIds.isEmpty) {
          throw DoubleEntryValidationError(
            'At least one eligible receivable debt ID is required when '
            'eligibleDebtIds is provided.',
          );
        }
        final requestedIds = <String>[];
        for (final rawId in eligibleDebtIds) {
          final cleanId = rawId.trim();
          if (cleanId.isEmpty) {
            throw DoubleEntryValidationError(
              'eligibleDebtIds cannot contain blank or whitespace-only debt '
              'IDs.',
            );
          }
          requestedIds.add(cleanId);
        }
        final requestedSet = requestedIds.toSet();
        if (requestedSet.length != requestedIds.length) {
          throw DoubleEntryValidationError(
            'eligibleDebtIds contains duplicate debt IDs.',
          );
        }
        final debtById = {for (final d in liveDebts) d.id: d};
        for (final id in requestedIds) {
          final debt = debtById[id];
          if (debt == null) {
            throw DoubleEntryValidationError(
              'Receivable debt "$id" was not found.',
            );
          }
          if (debt.partyId != cleanPartyId) {
            throw DoubleEntryValidationError(
              'Cross-person allocation rejected: debt "$id" does not belong '
              'to person "$cleanPartyId".',
            );
          }
          if (debt.debtType != DebtType.receivable) {
            throw DoubleEntryValidationError(
              'Incompatible debt type for "$id": expected "receivable", got '
              '"${debt.debtType.name}".',
            );
          }
          if (debt.status != DebtStatus.active) {
            throw DoubleEntryValidationError(
              'Cannot offset debt "$id" in status "${debt.status.dbValue}".',
            );
          }
          await _assertEtbDebtInTx(debt.id, debtOverride: debt);
        }
        if (manualAllocations != null) {
          for (final manual in manualAllocations) {
            final cleanDebtId = manual.debtId.trim();
            if (!requestedSet.contains(cleanDebtId)) {
              throw DoubleEntryValidationError(
                'Manual allocation debt "$cleanDebtId" is not included in '
                'eligibleDebtIds.',
              );
            }
          }
        }
        candidateDebts =
            liveDebts.where((d) => requestedSet.contains(d.id)).toList();
      }

      final built = DoubleEntryEngine.buildReceivableFundedExpense(
        settlementEntryId: settlementEntryId,
        partyId: cleanPartyId,
        expenseAmountCents: expenseAmountCents,
        expenseDate: expenseDate,
        description: description,
        categoryId: categoryId,
        debts: candidateDebts,
        entries: liveEntries,
        postings: livePostings,
        accounts: liveAccounts,
        existingAllocations: liveAllocations,
        strategy: strategy,
        manualAllocations: manualAllocations,
        categories: liveCategories,
        expenseAccountId: expenseAccountId,
        receivableAccountId: receivableAccountId,
        note: note,
        createdAt: createdAt,
      );

      for (final planned in built.plan.allocations) {
        await _assertEtbDebtInTx(
          planned.debt.id,
          debtOverride: planned.debt,
        );
      }

      await _assertEtbAccountsInTx(built.postings.map((p) => p.accountId));
      await _insertEntryAndPostingsInTx(
        built.entry,
        built.postings,
        allowValidatedNonCashControlEntry: true,
      );

      for (final alloc in built.allocations) {
        await _db.into(_db.settlementAllocationsTable).insert(
              SettlementAllocationsTableCompanion.insert(
                id: alloc.id,
                settlementEntryId: alloc.settlementEntryId,
                debtId: alloc.debtId,
                allocatedCents: alloc.allocatedCents,
                settlementDate: alloc.settlementDate,
              ),
            );
      }

      await V7LedgerHardener.reconcileAllDebtsV7(_db);

      final targetIds = built.allocations.map((a) => a.debtId).toList();
      final updatedRows = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.isIn(targetIds)))
          .get();
      final updatedById = {
        for (final row in updatedRows) row.id: _mapDebtRow(row),
      };
      final reconciledUpdatedDebts = <DebtModel>[
        for (final alloc in built.allocations)
          updatedById[alloc.debtId] ??
              (throw DoubleEntryValidationError(
                'Persisted debt "${alloc.debtId}" missing after '
                'reconciliation.',
              )),
      ];

      persistedResult = ReceivableFundedExpenseBuildResult(
        entry: built.entry,
        postings: built.postings,
        allocations: built.allocations,
        updatedDebts: List<DebtModel>.unmodifiable(reconciledUpdatedDebts),
        plan: built.plan,
      );
    });

    return persistedResult;
  }

  @override
  Future<SettlementAllocationModel> recordNonCashSettlement({
    required SettlementAllocationModel allocation,
    required JournalEntryModel settlementEntry,
    required List<PostingModel> settlementPostings,
    required DebtModel updatedDebt,
  }) async {
    if (allocation.allocatedCents <= 0) {
      throw DoubleEntryValidationError(
        'Allocated principal must be positive, got ${allocation.allocatedCents}.',
      );
    }
    if (updatedDebt.id != allocation.debtId) {
      throw DoubleEntryValidationError(
        'Settlement debt mismatch: allocation targets "${allocation.debtId}" '
        'but updatedDebt targets "${updatedDebt.id}".',
      );
    }
    if (allocation.settlementEntryId != settlementEntry.id) {
      throw DoubleEntryValidationError(
        'Settlement entry mismatch: allocation targets '
        '"${allocation.settlementEntryId}" but entry is "${settlementEntry.id}".',
      );
    }
    if (settlementEntry.isVoided ||
        settlementEntry.entryType != EntryType.settlement) {
      throw DoubleEntryValidationError(
        'Non-cash settlement requires an active settlement journal entry.',
      );
    }
    DoubleEntryEngine.validateBalancedEntry(settlementPostings);

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      final debtRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(allocation.debtId)))
          .getSingleOrNull();
      if (debtRow == null) {
        throw DoubleEntryValidationError(
          'Referenced debt "${allocation.debtId}" not found.',
        );
      }

      final liveDebt = _mapDebtRow(debtRow);
      await _assertEtbDebtInTx(debtRow.id, debtOverride: liveDebt);

      await V7LedgerHardener.reconcileAllDebtsV7(_db);
      final reconciledRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(allocation.debtId)))
          .getSingle();
      final reconciledDebt = _mapDebtRow(reconciledRow);

      if (reconciledDebt.status != DebtStatus.active) {
        throw DoubleEntryValidationError(
          'Cannot settle debt in status "${reconciledDebt.status.name}".',
        );
      }
      if (allocation.allocatedCents > reconciledDebt.outstandingCents) {
        throw DoubleEntryValidationError(
          'Over-allocation rejected: ${allocation.allocatedCents} exceeds '
          'outstanding ${reconciledDebt.outstandingCents}.',
        );
      }

      final isPayable = reconciledDebt.debtType == DebtType.payable;
      final expectedControlId = isPayable
          ? SystemControlAccounts.payable
          : SystemControlAccounts.receivable;
      final expectedControlDirection =
          isPayable ? PostingDirection.debit : PostingDirection.credit;
      final expectedEquityDirection =
          isPayable ? PostingDirection.credit : PostingDirection.debit;
      final hasExpectedControl = settlementPostings.any(
        (p) =>
            p.accountId == expectedControlId &&
            p.direction == expectedControlDirection,
      );
      final hasEquity = settlementPostings.any(
        (p) =>
            p.accountId == SystemControlAccounts.equity &&
            p.direction == expectedEquityDirection,
      );
      final hasDisallowedPosting = settlementPostings.any(
        (p) =>
            (p.accountId != expectedControlId &&
                p.accountId != SystemControlAccounts.equity) ||
            (p.accountId == expectedControlId &&
                p.direction != expectedControlDirection) ||
            (p.accountId == SystemControlAccounts.equity &&
                p.direction != expectedEquityDirection),
      );
      if (!hasExpectedControl || !hasEquity || hasDisallowedPosting) {
        throw DoubleEntryValidationError(
          'Non-cash settlement postings must strictly pair $expectedControlId '
          'with opening equity in the proper debit/credit directions (no cash, bank, fee, or interest postings).',
        );
      }

      await _insertEntryAndPostingsInTx(
        settlementEntry,
        settlementPostings,
        allowValidatedEquityDebtEntry: true,
      );

      await _db.into(_db.settlementAllocationsTable).insert(
            SettlementAllocationsTableCompanion.insert(
              id: allocation.id,
              settlementEntryId: allocation.settlementEntryId,
              debtId: allocation.debtId,
              allocatedCents: allocation.allocatedCents,
              settlementDate: allocation.settlementDate,
            ),
          );

      await V7LedgerHardener.reconcileAllDebtsV7(_db);
    });

    return allocation;
  }

  @override
  Future<DebtModel> updateDebtMetadata({
    required String debtId,
    String? description,
    bool clearDescription = false,
    String? dueDate,
    bool clearDueDate = false,
    String? notes,
    bool clearNotes = false,
  }) async {
    return _db.transaction(() async {
      final row = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingleOrNull();
      if (row == null) {
        throw DoubleEntryValidationError('Debt record not found: $debtId');
      }
      final mapped = _mapDebtRow(row);
      final updated = DoubleEntryEngine.applyDebtMetadataEdit(
        debt: mapped,
        description: description,
        clearDescription: clearDescription,
        dueDate: dueDate,
        clearDueDate: clearDueDate,
        notes: notes,
        clearNotes: clearNotes,
      );
      await (_db.update(_db.debtsTable)..where((tbl) => tbl.id.equals(debtId)))
          .write(
        DebtsTableCompanion(
          description: Value(updated.description),
          dueDate: Value(updated.dueDate),
          notes: Value(updated.notes),
          updatedAt: Value(updated.updatedAt),
        ),
      );
      final persisted = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingle();
      return _mapDebtRow(persisted);
    });
  }

  @override
  Future<JournalEntryModel> voidDebtSettlement({
    required String settlementEntryId,
    required String voidReason,
  }) async {
    return _db.transaction(() async {
      final row = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) => tbl.id.equals(settlementEntryId)))
          .getSingleOrNull();
      if (row == null) {
        throw DoubleEntryValidationError(
          'Settlement journal entry "$settlementEntryId" not found.',
        );
      }
      if (row.entryType != EntryType.settlement.dbValue) {
        throw DoubleEntryValidationError(
          'Journal entry "$settlementEntryId" is not a debt settlement.',
        );
      }
      final cleanReason = voidReason.trim().isEmpty
          ? 'Voided debt settlement'
          : voidReason.trim();
      return _voidEntryInternalInTx(settlementEntryId, cleanReason);
    });
  }

  @override
  Future<DebtModel> writeOffDebt({
    required String debtId,
    required String reason,
    required CalendarDate date,
  }) async {
    late DebtModel result;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final row = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Debt record not found: $debtId');
      }

      final mapped = _mapDebtRow(row);
      if (mapped.status != DebtStatus.active ||
          mapped.outstandingCents <= 0 ||
          mapped.writeOffEntryId != null) {
        throw DoubleEntryValidationError(
          'Only active debts with positive balance can be written off.',
        );
      }
      await _assertEtbDebtInTx(debtId, debtOverride: mapped);

      final dateIso = date.toIsoString();
      final entryId = 'entry-wo-${_uuid.v4()}';
      final cleanReason = reason.trim().isEmpty ? 'Written off' : reason.trim();
      final writeOffEntry = JournalEntryModel(
        id: entryId,
        entryType: EntryType.writeOff,
        description: 'Debt Write-Off: $cleanReason',
        occurrenceDate: dateIso,
      );

      final List<PostingModel> postings;
      if (mapped.debtType == DebtType.receivable) {
        postings = [
          PostingModel(
            id: '$entryId-dr-exp',
            entryId: entryId,
            accountId: SystemControlAccounts.expense,
            amountCents: mapped.outstandingCents,
            direction: PostingDirection.debit,
            accountMovementDate: dateIso,
            note: cleanReason,
          ),
          PostingModel(
            id: '$entryId-cr-rec',
            entryId: entryId,
            accountId: SystemControlAccounts.receivable,
            amountCents: mapped.outstandingCents,
            direction: PostingDirection.credit,
            accountMovementDate: dateIso,
            note: cleanReason,
          ),
        ];
      } else {
        postings = [
          PostingModel(
            id: '$entryId-dr-pay',
            entryId: entryId,
            accountId: SystemControlAccounts.payable,
            amountCents: mapped.outstandingCents,
            direction: PostingDirection.debit,
            accountMovementDate: dateIso,
            note: cleanReason,
          ),
          PostingModel(
            id: '$entryId-cr-inc',
            entryId: entryId,
            accountId: SystemControlAccounts.income,
            amountCents: mapped.outstandingCents,
            direction: PostingDirection.credit,
            accountMovementDate: dateIso,
            note: cleanReason,
          ),
        ];
      }

      DoubleEntryEngine.validateBalancedEntry(postings);
      await _insertEntryAndPostingsInTx(writeOffEntry, postings);

      final updatedAtNow = EthiopiaClock.nowUtc();
      await (_db.update(_db.debtsTable)..where((tbl) => tbl.id.equals(debtId)))
          .write(
        DebtsTableCompanion(
          outstandingCents: const Value(0),
          status: Value(DebtStatus.writtenOff.dbValue),
          writeOffEntryId: Value(entryId),
          updatedAt: Value(updatedAtNow),
        ),
      );

      result = mapped.copyWith(
        outstandingCents: 0,
        status: DebtStatus.writtenOff,
        writeOffEntryId: entryId,
        updatedAt: updatedAtNow,
      );
    });

    return result;
  }

  @override
  Future<DebtModel> voidDebtOrigin({
    required String debtId,
    required String reason,
  }) async {
    late DebtModel result;
    await _db.transaction(() async {
      final row = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Debt record not found: $debtId');
      }
      final allocations = await (_db.select(_db.settlementAllocationsTable)
            ..where((tbl) => tbl.debtId.equals(debtId)))
          .get();
      final entries = await _db.select(_db.journalEntriesTable).get();
      final entryMap = {for (final e in entries) e.id: e};

      final hasActiveSettlements = allocations.any(
        (a) => entryMap[a.settlementEntryId]?.isVoided == false,
      );
      if (hasActiveSettlements) {
        throw StateError(
          'Void active debt settlements before voiding the debt origin.',
        );
      }
      if (row.writeOffEntryId != null &&
          entryMap[row.writeOffEntryId!]?.isVoided == false) {
        throw StateError(
          'Void the debt write-off entry before voiding the debt origin.',
        );
      }

      final cleanReason =
          reason.trim().isEmpty ? 'Voided debt origin' : reason.trim();
      await _voidEntryInternalInTx(row.originEntryId, cleanReason);

      final updatedRow = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingle();
      result = _mapDebtRow(updatedRow);
    });
    return result;
  }

  @override
  Future<DebtModel> assignDebtParty({
    required String debtId,
    required String partyId,
  }) async {
    return _db.transaction(() async {
      final row = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingleOrNull();
      if (row == null) {
        throw DoubleEntryValidationError('Debt record not found: $debtId');
      }
      final parties = await getParties(includeArchived: true);
      final updated = DoubleEntryEngine.assignDebtParty(
        debt: _mapDebtRow(row),
        partyId: partyId,
        parties: parties,
      );
      await (_db.update(_db.debtsTable)..where((tbl) => tbl.id.equals(debtId)))
          .write(
        DebtsTableCompanion(
          partyId: Value(updated.partyId),
          updatedAt: Value(EthiopiaClock.nowUtc()),
        ),
      );
      final persisted = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(debtId)))
          .getSingle();
      return _mapDebtRow(persisted);
    });
  }

  @override
  Future<List<CommitmentModel>> getCommitments({bool? isPaid}) async {
    final query = _db.select(_db.financialCommitments);
    if (isPaid != null) {
      query.where((tbl) => tbl.isPaid.equals(isPaid));
    }
    query.orderBy([(tbl) => OrderingTerm.asc(tbl.dueDate)]);
    final rows = await query.get();
    if (rows.isEmpty) return const [];

    final settlements = await _db.select(_db.commitmentSettlementsTable).get();
    final entries = await _db.select(_db.journalEntriesTable).get();
    final activeEntryIds = {
      for (final e in entries)
        if (!e.isVoided) e.id,
    };

    final verifiedByCommitment = <String, int>{};
    for (final s in settlements) {
      if (activeEntryIds.contains(s.entryId)) {
        verifiedByCommitment[s.commitmentId] =
            (verifiedByCommitment[s.commitmentId] ?? 0) + s.amountCents;
      }
    }

    return rows
        .map(
          (row) => _mapCommitmentRow(
            row,
            verifiedSettledCents: verifiedByCommitment[row.id] ?? 0,
          ),
        )
        .toList();
  }

  @override
  Future<List<CommitmentSettlementModel>> getCommitmentSettlements({
    String? commitmentId,
  }) async {
    final query = _db.select(_db.commitmentSettlementsTable);
    if (commitmentId != null) {
      query.where((tbl) => tbl.commitmentId.equals(commitmentId));
    }
    query.orderBy([
      (tbl) => OrderingTerm.desc(tbl.settledDate),
      (tbl) => OrderingTerm.desc(tbl.createdAt),
    ]);
    final rows = await query.get();
    if (rows.isEmpty) return const [];

    final entries = await _db.select(_db.journalEntriesTable).get();
    final activeEntryIds = {
      for (final e in entries)
        if (!e.isVoided) e.id,
    };

    return rows
        .where((r) => activeEntryIds.contains(r.entryId))
        .map(
          (r) => CommitmentSettlementModel(
            id: r.id,
            commitmentId: r.commitmentId,
            entryId: r.entryId,
            amountCents: r.amountCents,
            settledDate:
                SharedDateFormatter.parseFlexibleToCalendarDate(r.settledDate),
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  @override
  Future<CommitmentModel> addCommitment(CommitmentModel commitment) async {
    await _db.transaction(() async {
      final linkedAccId = commitment.linkedAccountId?.trim();
      final linkedDebtId = commitment.linkedDebtId?.trim();
      if (linkedAccId != null && linkedAccId.isNotEmpty) {
        await _assertEtbAccountsInTx([linkedAccId]);
      }
      if (linkedDebtId != null && linkedDebtId.isNotEmpty) {
        await _assertEtbDebtInTx(linkedDebtId);
      }
      await _db.into(_db.financialCommitments).insertOnConflictUpdate(
            FinancialCommitmentsCompanion.insert(
              id: commitment.id,
              title: commitment.title.trim(),
              amountCents: commitment.amountCents.abs(),
              dueDate: commitment.dueDate.toIsoString(),
              isPaid: Value(commitment.isPaid),
              direction: Value(commitment.direction.name),
              legacyPaidUnverified: Value(commitment.legacyPaidUnverified),
              recurringRule: Value(commitment.recurringRule),
              linkedAccountId: Value(
                (linkedAccId != null && linkedAccId.isNotEmpty)
                    ? linkedAccId
                    : null,
              ),
              categoryId: Value(commitment.categoryId),
              linkedDebtId: Value(
                (linkedDebtId != null && linkedDebtId.isNotEmpty)
                    ? linkedDebtId
                    : null,
              ),
              settlementEntryId: Value(commitment.settlementEntryId),
              recurringRuleId: Value(commitment.recurringRuleId),
              createdAt: EthiopiaClock.nowUtc(),
            ),
          );
    });
    return commitment;
  }

  @override
  Future<CommitmentModel> updateCommitment(CommitmentModel commitment) async {
    await _db.transaction(() async {
      final linkedAccId = commitment.linkedAccountId?.trim();
      final linkedDebtId = commitment.linkedDebtId?.trim();
      if (linkedAccId != null && linkedAccId.isNotEmpty) {
        await _assertEtbAccountsInTx([linkedAccId]);
      }
      if (linkedDebtId != null && linkedDebtId.isNotEmpty) {
        await _assertEtbDebtInTx(linkedDebtId);
      }
      await (_db.update(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitment.id)))
          .write(
        FinancialCommitmentsCompanion(
          title: Value(commitment.title.trim()),
          amountCents: Value(commitment.amountCents.abs()),
          dueDate: Value(commitment.dueDate.toIsoString()),
          isPaid: Value(commitment.isPaid),
          direction: Value(commitment.direction.name),
          legacyPaidUnverified: Value(commitment.legacyPaidUnverified),
          recurringRule: Value(commitment.recurringRule),
          linkedAccountId: Value(
            (linkedAccId != null && linkedAccId.isNotEmpty)
                ? linkedAccId
                : null,
          ),
          categoryId: Value(commitment.categoryId),
          linkedDebtId: Value(
            (linkedDebtId != null && linkedDebtId.isNotEmpty)
                ? linkedDebtId
                : null,
          ),
          settlementEntryId: Value(commitment.settlementEntryId),
          recurringRuleId: Value(commitment.recurringRuleId),
        ),
      );
    });
    return commitment;
  }

  @override
  Future<CommitmentModel> linkCommitmentToEtbAccount({
    required String commitmentId,
    required String accountId,
  }) async {
    late CommitmentModel updated;
    await _db.transaction(() async {
      final trimmedAccId = accountId.trim();
      if (trimmedAccId.isEmpty) {
        throw DoubleEntryValidationError(
          'Select an active ETB account to link.',
        );
      }
      await _assertEtbAccountsInTx([trimmedAccId]);
      final existing = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (existing == null) {
        throw StateError('Commitment not found: $commitmentId');
      }
      await (_db.update(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .write(
        FinancialCommitmentsCompanion(
          linkedAccountId: Value(trimmedAccId),
        ),
      );
      updated = _mapCommitmentRow(existing).copyWith(
        linkedAccountId: trimmedAccId,
      );
    });
    return updated;
  }

  @override
  Future<void> deleteCommitment(String commitmentId) async {
    await _db.transaction(() async {
      final row = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (row == null) return;

      final existingSettlements =
          await (_db.select(_db.commitmentSettlementsTable)
                ..where((tbl) => tbl.commitmentId.equals(commitmentId))
                ..limit(1))
              .get();
      if (existingSettlements.isNotEmpty || row.legacyPaidUnverified) {
        throw StateError(
          'Cannot delete a commitment with settlement history; '
          'void its settlements first.',
        );
      }

      await (_db.delete(_db.reminders)
            ..where((tbl) =>
                tbl.targetId.equals(commitmentId) &
                tbl.targetType.equals('commitment')))
          .go();
      await (_db.delete(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .go();
    });
  }

  @override
  Future<CommitmentSettlementModel> recordCommitmentSettlement({
    required String commitmentId,
    required String accountId,
    required int amountCents,
    String? categoryId,
    CalendarDate? settledDate,
    String? note,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError('Settlement amount must be greater than 0.');
    }
    late CommitmentSettlementModel createdSettlement;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      await _assertEtbAccountsInTx([accountId]);

      final commitment = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (commitment == null) {
        throw StateError('Commitment not found: $commitmentId');
      }
      await _assertEtbCommitmentInTx(commitment);
      if (commitment.legacyPaidUnverified) {
        throw StateError(
          'Convert legacy unverified commitment to unpaid before recording '
          'new ledger settlements.',
        );
      }

      final currentSettled =
          await _verifiedCommitmentSettledCentsInTx(commitmentId);
      final remaining = commitment.amountCents - currentSettled;
      if (remaining <= 0) {
        throw DoubleEntryValidationError(
          'Commitment "${commitment.title}" is already fully settled.',
        );
      }
      if (amountCents > remaining) {
        throw DoubleEntryValidationError(
          'Settlement $amountCents exceeds remaining $remaining cents.',
        );
      }

      final effectiveDate = (settledDate ?? CalendarDate.today()).toIsoString();
      final effectiveCategoryId = categoryId ?? commitment.categoryId;
      final entryId = 'entry-commit-${_uuid.v4()}';
      final settlementId = 'cs-${_uuid.v4()}';
      final now = EthiopiaClock.nowUtc();

      var postedViaDebt = false;
      if (commitment.linkedDebtId != null) {
        final debtRow = await (_db.select(_db.debtsTable)
              ..where((tbl) => tbl.id.equals(commitment.linkedDebtId!)))
            .getSingleOrNull();
        if (debtRow != null) {
          final debtModel = _mapDebtRow(debtRow);
          if (debtModel.status == DebtStatus.active &&
              debtModel.outstandingCents > 0) {
            if (amountCents > debtModel.outstandingCents) {
              throw DoubleEntryValidationError(
                'Settlement amount ($amountCents cents) exceeds linked debt '
                'outstanding principal (${debtModel.outstandingCents} cents). '
                'Record an explicit valid principal allocation instead.',
              );
            }
            postedViaDebt = true;
            final debtControlId = debtModel.debtType == DebtType.payable
                ? SystemControlAccounts.payable
                : SystemControlAccounts.receivable;
            final built = DoubleEntryEngine.buildDebtSettlement(
              settlementEntryId: entryId,
              debt: debtModel,
              settlementAssetAccountId: accountId,
              debtAccountId: debtControlId,
              allocatedPrincipalCents: amountCents,
              interestCents: 0,
              interestAccountId: null,
              settlementDate: effectiveDate,
              description: 'Commitment Settled: ${commitment.title}',
            );
            final entry = built['entry'] as JournalEntryModel;
            final postings = built['postings'] as List<PostingModel>;
            final allocation = built['allocation'] as SettlementAllocationModel;
            final updatedDebt = built['updatedDebt'] as DebtModel;

            await _insertEntryAndPostingsInTx(entry, postings);
            await _db.into(_db.settlementAllocationsTable).insert(
                  SettlementAllocationsTableCompanion.insert(
                    id: allocation.id,
                    settlementEntryId: allocation.settlementEntryId,
                    debtId: allocation.debtId,
                    allocatedCents: allocation.allocatedCents,
                    settlementDate: allocation.settlementDate,
                  ),
                );
            await (_db.update(_db.debtsTable)
                  ..where((tbl) => tbl.id.equals(updatedDebt.id)))
                .write(
              DebtsTableCompanion(
                outstandingCents: Value(updatedDebt.outstandingCents),
                status: Value(updatedDebt.status.dbValue),
                updatedAt: Value(EthiopiaClock.nowUtc()),
              ),
            );
          }
        }
      }

      if (!postedViaDebt) {
        final built = commitment.direction == 'inflow'
            ? DoubleEntryEngine.buildCommitmentReceipt(
                entryId: entryId,
                destAccountId: accountId,
                categoryId: effectiveCategoryId,
                amountCents: amountCents,
                date: effectiveDate,
                commitmentTitle: commitment.title,
                note: note?.trim(),
              )
            : DoubleEntryEngine.buildCommitmentPayment(
                entryId: entryId,
                paidAccountId: accountId,
                categoryId: effectiveCategoryId,
                amountCents: amountCents,
                date: effectiveDate,
                commitmentTitle: commitment.title,
                note: note?.trim(),
              );
        await _insertEntryAndPostingsInTx(
          built['entry'] as JournalEntryModel,
          built['postings'] as List<PostingModel>,
        );
      }

      await _db.into(_db.commitmentSettlementsTable).insert(
            CommitmentSettlementsTableCompanion.insert(
              id: settlementId,
              commitmentId: commitmentId,
              entryId: entryId,
              amountCents: amountCents,
              settledDate: effectiveDate,
              createdAt: now,
            ),
          );

      final nextVerified = currentSettled + amountCents;
      final nextIsPaid = nextVerified >= commitment.amountCents;

      await (_db.update(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .write(
        FinancialCommitmentsCompanion(
          isPaid: Value(nextIsPaid),
          legacyPaidUnverified: const Value(false),
          linkedAccountId: Value(accountId),
          categoryId: Value(effectiveCategoryId),
          settlementEntryId: Value(entryId),
        ),
      );

      createdSettlement = CommitmentSettlementModel(
        id: settlementId,
        commitmentId: commitmentId,
        entryId: entryId,
        amountCents: amountCents,
        settledDate:
            SharedDateFormatter.parseFlexibleToCalendarDate(effectiveDate),
        createdAt: now,
      );
    });

    return createdSettlement;
  }

  @override
  Future<void> voidCommitmentSettlement({
    required String settlementId,
    required String reason,
  }) async {
    await _db.transaction(() async {
      final row = await (_db.select(_db.commitmentSettlementsTable)
            ..where((tbl) => tbl.id.equals(settlementId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Commitment settlement not found: $settlementId');
      }
      await _voidEntryInternalInTx(row.entryId, reason);
    });
  }

  @override
  Future<CommitmentModel> markLegacyCommitmentUnpaid(
    String commitmentId,
  ) async {
    late CommitmentModel updated;
    await _db.transaction(() async {
      final row = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Commitment not found: $commitmentId');
      }
      final verified = await _verifiedCommitmentSettledCentsInTx(commitmentId);
      if (verified > 0) {
        throw StateError(
          'Commitment has verified ledger settlements; void them individually.',
        );
      }
      await (_db.update(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .write(
        const FinancialCommitmentsCompanion(
          isPaid: Value(false),
          legacyPaidUnverified: Value(false),
          settlementEntryId: Value(null),
        ),
      );
      final refreshed = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingle();
      updated = _mapCommitmentRow(refreshed, verifiedSettledCents: 0);
    });
    return updated;
  }

  @override
  Future<CommitmentModel> markCommitmentPaidWithPosting({
    required String commitmentId,
    required String accountId,
    String? categoryId,
    CalendarDate? paidDate,
    String? note,
  }) async {
    late CommitmentModel result;

    await _db.transaction(() async {
      final row = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Commitment not found: $commitmentId');
      }
      final currentSettled =
          await _verifiedCommitmentSettledCentsInTx(commitmentId);
      if (row.isPaid &&
          !row.legacyPaidUnverified &&
          currentSettled >= row.amountCents) {
        result = _mapCommitmentRow(row, verifiedSettledCents: currentSettled);
        return;
      }

      if (row.legacyPaidUnverified) {
        await (_db.update(_db.financialCommitments)
              ..where((tbl) => tbl.id.equals(commitmentId)))
            .write(
          const FinancialCommitmentsCompanion(
            isPaid: Value(false),
            legacyPaidUnverified: Value(false),
          ),
        );
      }

      final remaining = max(1, row.amountCents - currentSettled);
      await recordCommitmentSettlement(
        commitmentId: commitmentId,
        accountId: accountId,
        amountCents: remaining,
        categoryId: categoryId,
        settledDate: paidDate,
        note: note,
      );

      final refreshed = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingle();
      final totalSettled =
          await _verifiedCommitmentSettledCentsInTx(commitmentId);
      result = _mapCommitmentRow(
        refreshed,
        verifiedSettledCents: totalSettled,
      );
    });

    return result;
  }

  @override
  Future<void> markCommitmentPaid(
    String commitmentId, {
    bool createExpenseTransaction = false,
  }) async {
    if (!createExpenseTransaction) {
      throw UnsupportedError(
        'Non-ledger paid flags are disabled in Schema v7; use '
        'recordCommitmentSettlement or markCommitmentPaidWithPosting.',
      );
    }

    await _db.transaction(() async {
      final commitment = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (commitment == null) return;

      var accountId = commitment.linkedAccountId;
      if (accountId == null) {
        final activeAssets = await (_db.select(_db.accountsTable)
              ..where((tbl) =>
                  tbl.isSystem.equals(false) &
                  tbl.isArchived.equals(false) &
                  tbl.type.equals('asset')))
            .get();
        final etbAssets = activeAssets.where(
          (a) => DoubleEntryEngine.isEtb(a.currencyCode),
        );
        if (etbAssets.isEmpty) {
          throw StateError(
            'No active ETB asset account available for commitment settlement.',
          );
        }
        accountId = etbAssets.first.id;
      }

      var categoryId = commitment.categoryId;
      if (categoryId == null) {
        final targetType =
            commitment.direction == 'inflow' ? 'income' : 'expense';
        final defaultCat = await (_db.select(_db.financialCategories)
              ..where((tbl) => tbl.type.equals(targetType))
              ..limit(1))
            .getSingleOrNull();
        categoryId = defaultCat?.id;
      }

      await markCommitmentPaidWithPosting(
        commitmentId: commitmentId,
        accountId: accountId,
        categoryId: categoryId,
        paidDate: CalendarDate.today(),
      );
    });
  }

  @override
  Future<List<SavingsGoalModel>> getSavingsGoals({
    bool includeArchived = false,
  }) async {
    final query = _db.select(_db.savingsGoals);
    if (!includeArchived) {
      query.where((tbl) => tbl.status.isNotValue('archived'));
    }
    final rows = await query.get();
    return rows.map(_mapSavingsGoalRow).toList();
  }

  @override
  Future<SavingsGoalModel> createSavingsGoal(SavingsGoalModel goal) async {
    late SavingsGoalModel saved;
    await _db.transaction(() async {
      final vaultId = goal.linkedAccountId?.trim();
      final effectiveVaultId =
          (vaultId != null && vaultId.isNotEmpty) ? vaultId : null;
      if (effectiveVaultId != null) {
        await _assertEtbVaultAccountInTx(effectiveVaultId);
      }
      final targetCents = goal.targetCents.abs();
      final allocated = goal.currentAllocatedCents.abs();
      final initialStatus = goal.status == SavingsGoalStatus.archived
          ? 'archived'
          : ((targetCents > 0 && allocated >= targetCents)
              ? 'completed'
              : 'active');
      await _db.into(_db.savingsGoals).insertOnConflictUpdate(
            SavingsGoalsCompanion.insert(
              id: goal.id,
              title: goal.title.trim(),
              targetCents: targetCents,
              currentAllocatedCents: Value(allocated),
              targetDate: Value(goal.targetDate?.toIsoString()),
              linkedAccountId: Value(effectiveVaultId),
              status: Value(initialStatus),
              createdAt: EthiopiaClock.nowUtc(),
            ),
          );
      await _syncVaultGoalsInTx();
      final row = await (_db.select(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goal.id)))
          .getSingle();
      saved = _mapSavingsGoalRow(row);
    });
    return saved;
  }

  @override
  Future<SavingsGoalModel> updateSavingsGoal(SavingsGoalModel goal) async {
    late SavingsGoalModel updated;
    await _db.transaction(() async {
      final existing = await (_db.select(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goal.id)))
          .getSingleOrNull();
      final vaultId = goal.linkedAccountId?.trim();
      final effectiveVaultId =
          (vaultId != null && vaultId.isNotEmpty) ? vaultId : null;
      if (existing != null &&
          existing.linkedAccountId != null &&
          effectiveVaultId == null &&
          existing.currentAllocatedCents > 0) {
        throw StateError(
          'Withdraw vault balance to 0 before unlinking this savings goal.',
        );
      }
      if (effectiveVaultId != null) {
        await _assertEtbVaultAccountInTx(effectiveVaultId);
      }
      if (goal.status == SavingsGoalStatus.archived &&
          existing?.status != 'archived' &&
          effectiveVaultId != null) {
        await _syncVaultGoalsInTx();
        final accounts =
            await getAccounts(includeArchived: true, includeSystem: true);
        AccountModel? vaultAcc;
        for (final a in accounts) {
          if (a.id == effectiveVaultId) {
            vaultAcc = a;
            break;
          }
        }
        if (vaultAcc != null) {
          final vaultPostings = await getPostings(accountId: effectiveVaultId);
          final allEntries = await getJournalEntries(includeVoided: true);
          final liveBalance = DoubleEntryEngine.calculateAccountBalance(
            account: vaultAcc,
            postings: vaultPostings,
            entries: allEntries,
          );
          if (liveBalance > 0) {
            throw DoubleEntryValidationError(
              'Withdraw vault funds back to a liquid account before archiving.',
            );
          }
        }
      }
      final targetCents = goal.targetCents.abs();
      final allocated = goal.currentAllocatedCents.abs();
      final nextStatus = goal.status == SavingsGoalStatus.archived ||
              existing?.status == 'archived'
          ? goal.status.name
          : ((targetCents > 0 && allocated >= targetCents)
              ? 'completed'
              : 'active');
      await (_db.update(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goal.id)))
          .write(
        SavingsGoalsCompanion(
          title: Value(goal.title.trim()),
          targetCents: Value(targetCents),
          currentAllocatedCents: Value(allocated),
          targetDate: Value(goal.targetDate?.toIsoString()),
          linkedAccountId: Value(effectiveVaultId),
          status: Value(nextStatus),
        ),
      );
      await _syncVaultGoalsInTx();
      final row = await (_db.select(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goal.id)))
          .getSingle();
      updated = _mapSavingsGoalRow(row);
    });
    return updated;
  }

  @override
  Future<void> deleteSavingsGoal(String goalId) async {
    final row = await (_db.select(_db.savingsGoals)
          ..where((tbl) => tbl.id.equals(goalId)))
        .getSingleOrNull();
    if (row == null) return;
    if (row.linkedAccountId != null || row.currentAllocatedCents > 0) {
      throw StateError(
        'Cannot delete a funded or vault-linked savings goal; withdraw and '
        'release to archive instead.',
      );
    }
    await (_db.delete(_db.savingsGoals)..where((tbl) => tbl.id.equals(goalId)))
        .go();
  }

  @override
  Future<SavingsGoalModel> releaseAndArchiveSavingsGoal(String goalId) async {
    late SavingsGoalModel result;
    await _db.transaction(() async {
      await _syncVaultGoalsInTx();
      final row = await (_db.select(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goalId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Savings goal not found: $goalId');
      }
      if (row.linkedAccountId != null && row.currentAllocatedCents > 0) {
        throw StateError(
          'Withdraw vault funds back to a liquid account before archiving.',
        );
      }
      await (_db.update(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goalId)))
          .write(
        const SavingsGoalsCompanion(
          currentAllocatedCents: Value(0),
          status: Value('archived'),
        ),
      );
      result = _mapSavingsGoalRow(row).copyWith(
        currentAllocatedCents: 0,
        status: SavingsGoalStatus.archived,
      );
    });
    return result;
  }

  @override
  Future<void> updateSavingsAllocation(
    String goalId,
    int newAllocatedCents,
  ) async {
    await (_db.update(_db.savingsGoals)..where((tbl) => tbl.id.equals(goalId)))
        .write(
      SavingsGoalsCompanion(
        currentAllocatedCents: Value(newAllocatedCents.abs()),
      ),
    );
  }

  @override
  Future<SavingsGoalModel> fundSavingsGoal({
    required String goalId,
    required int deltaCents,
    String? sourceAccountId,
    CalendarDate? date,
    String? note,
  }) async {
    late SavingsGoalModel result;

    await _db.transaction(() async {
      final row = await (_db.select(_db.savingsGoals)
            ..where((tbl) => tbl.id.equals(goalId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Savings goal not found: $goalId');
      }
      if (row.status == 'archived') {
        throw StateError('Cannot fund or withdraw from an archived goal.');
      }

      if (deltaCents == 0) {
        result = _mapSavingsGoalRow(row);
        return;
      }

      final linkedVaultId = row.linkedAccountId?.trim();
      final isVault = linkedVaultId != null && linkedVaultId.isNotEmpty;

      if (isVault) {
        if (sourceAccountId == null || sourceAccountId.trim().isEmpty) {
          throw ArgumentError(
            'sourceAccountId is required to transfer funds for a vault-linked '
            'goal.',
          );
        }
        if (sourceAccountId == linkedVaultId) {
          throw ArgumentError(
            'Source account and vault account must be distinct.',
          );
        }

        await V6LedgerMigrator.ensureSystemControlAccounts(_db);
        await _assertEtbAccountsInTx([sourceAccountId]);
        await _assertEtbVaultAccountInTx(linkedVaultId);

        final liquidAccRow = await (_db.select(_db.accountsTable)
              ..where((tbl) => tbl.id.equals(sourceAccountId)))
            .getSingle();
        final liquidAcc = _mapAccountRow(liquidAccRow);
        if (liquidAcc.type != AccountType.asset ||
            !liquidAcc.subType.isLiquid) {
          throw DoubleEntryValidationError(
            'Vault transfers must use an active ETB liquid asset '
            'account (Cash, Bank, or Mobile Money).',
          );
        }

        final vaultAccRow = await (_db.select(_db.accountsTable)
              ..where((tbl) => tbl.id.equals(linkedVaultId)))
            .getSingle();
        final vaultAcc = _mapAccountRow(vaultAccRow);
        final vaultPostingsBefore = await getPostings(accountId: linkedVaultId);
        final entriesBefore = await getJournalEntries(includeVoided: true);
        final vaultBalanceBefore = max(
          0,
          DoubleEntryEngine.calculateAccountBalance(
            account: vaultAcc,
            postings: vaultPostingsBefore,
            entries: entriesBefore,
          ),
        );

        if (deltaCents < 0 && deltaCents.abs() > vaultBalanceBefore) {
          throw DoubleEntryValidationError(
            'Cannot withdraw ${deltaCents.abs()} cents from vault '
            '"${vaultAcc.name}": available balance is $vaultBalanceBefore cents.',
          );
        }

        final entryId = 'entry-sav-${_uuid.v4()}';
        final dateIso = (date ?? CalendarDate.today()).toIsoString();
        final built = deltaCents > 0
            ? DoubleEntryEngine.buildVaultTransfer(
                entryId: entryId,
                fromAccountId: sourceAccountId,
                vaultAccountId: linkedVaultId,
                amountCents: deltaCents,
                date: dateIso,
                goalTitle: row.title,
                note: note?.trim(),
              )
            : DoubleEntryEngine.buildTransfer(
                entryId: entryId,
                fromAssetAccountId: linkedVaultId,
                toAssetAccountId: sourceAccountId,
                amountCents: deltaCents.abs(),
                date: dateIso,
                description: 'Savings Withdrawal: ${row.title}',
                note: note?.trim(),
              );

        await _insertEntryAndPostingsInTx(
          built['entry'] as JournalEntryModel,
          built['postings'] as List<PostingModel>,
        );
        await _syncVaultGoalsInTx();

        final updatedRow = await (_db.select(_db.savingsGoals)
              ..where((tbl) => tbl.id.equals(goalId)))
            .getSingle();
        result = _mapSavingsGoalRow(updatedRow);
      } else {
        if (deltaCents < 0 && deltaCents.abs() > row.currentAllocatedCents) {
          throw DoubleEntryValidationError(
            'Cannot release more than the currently allocated reserve '
            '(${row.currentAllocatedCents} cents).',
          );
        }
        final nextAllocated = max(0, row.currentAllocatedCents + deltaCents);
        final nextStatus =
            (row.targetCents > 0 && nextAllocated >= row.targetCents)
                ? 'completed'
                : 'active';
        await (_db.update(_db.savingsGoals)
              ..where((tbl) => tbl.id.equals(goalId)))
            .write(
          SavingsGoalsCompanion(
            currentAllocatedCents: Value(nextAllocated),
            status: Value(nextStatus),
          ),
        );
        result = _mapSavingsGoalRow(row).copyWith(
          currentAllocatedCents: nextAllocated,
          status: nextStatus == 'completed'
              ? SavingsGoalStatus.completed
              : SavingsGoalStatus.active,
        );
      }
    });

    return result;
  }

  // ==========================================================================
  // IBudgetRepositoryContract
  // ==========================================================================

  @override
  Future<List<BudgetModel>> getBudgets({String? monthIso}) async {
    final query = _db.select(_db.budgetsTable);
    if (monthIso != null && monthIso.trim().isNotEmpty) {
      query.where((tbl) => tbl.monthIso.equals(monthIso.trim()));
    }
    query.orderBy([
      (tbl) => OrderingTerm.desc(tbl.monthIso),
      (tbl) => OrderingTerm.asc(tbl.categoryId),
    ]);
    final rows = await query.get();
    return rows.map(_mapBudgetRow).toList();
  }

  @override
  Future<BudgetModel> upsertBudget(BudgetModel budget) async {
    if (budget.limitCents <= 0) {
      throw ArgumentError('Budget limit must be strictly greater than 0.');
    }
    final now = EthiopiaClock.nowUtc();
    late BudgetModel result;

    await _db.transaction(() async {
      final existing = await (_db.select(_db.budgetsTable)
            ..where((tbl) =>
                tbl.id.equals(budget.id) |
                (tbl.monthIso.equals(budget.monthIso) &
                    tbl.categoryId.equals(budget.categoryId)))
            ..limit(1))
          .getSingleOrNull();

      if (existing != null) {
        await (_db.update(_db.budgetsTable)
              ..where((tbl) => tbl.id.equals(existing.id)))
            .write(
          BudgetsTableCompanion(
            categoryId: Value(budget.categoryId),
            monthIso: Value(budget.monthIso),
            limitCents: Value(budget.limitCents),
            rolloverEnabled: Value(budget.rolloverEnabled),
            updatedAt: Value(now),
          ),
        );
        result = BudgetModel(
          id: existing.id,
          categoryId: budget.categoryId,
          monthIso: budget.monthIso,
          limitCents: budget.limitCents,
          rolloverEnabled: budget.rolloverEnabled,
          createdAt: existing.createdAt,
          updatedAt: now,
        );
      } else {
        await _db.into(_db.budgetsTable).insert(
              BudgetsTableCompanion.insert(
                id: budget.id,
                categoryId: budget.categoryId,
                monthIso: budget.monthIso,
                limitCents: budget.limitCents,
                rolloverEnabled: Value(budget.rolloverEnabled),
                createdAt: budget.createdAt,
                updatedAt: now,
              ),
            );
        result = budget.copyWith(updatedAt: now);
      }
    });

    return result;
  }

  @override
  Future<void> deleteBudget(String budgetId) async {
    await (_db.delete(_db.budgetsTable)
          ..where((tbl) => tbl.id.equals(budgetId)))
        .go();
  }

  // ==========================================================================
  // IRecurringRuleRepositoryContract
  // ==========================================================================

  @override
  Future<List<RecurringRuleModel>> getRecurringRules({
    bool activeOnly = false,
  }) async {
    final query = _db.select(_db.recurringRulesTable);
    if (activeOnly) {
      query.where((tbl) => tbl.isActive.equals(true));
    }
    query.orderBy([(tbl) => OrderingTerm.asc(tbl.nextOccurrenceDate)]);
    final rows = await query.get();
    return rows.map(_mapRecurringRuleRow).toList();
  }

  @override
  Future<RecurringRuleModel> upsertRecurringRule(
    RecurringRuleModel rule,
  ) async {
    if (rule.amountCents <= 0) {
      throw ArgumentError('Recurring amount must be strictly greater than 0.');
    }
    if (rule.interval < 1) {
      throw ArgumentError('Recurring interval must be at least 1.');
    }
    final accId = rule.accountId?.trim();
    final destId = rule.destinationAccountId?.trim();
    final debtId = rule.linkedDebtId?.trim();

    if (rule.ruleType != RecurringRuleType.commitment &&
        (accId == null || accId.isEmpty)) {
      throw DoubleEntryValidationError(
        'Recurring ${rule.ruleType.name} rule must specify an active ETB account.',
      );
    }
    if (rule.ruleType == RecurringRuleType.transfer) {
      if (destId == null || destId.isEmpty) {
        throw DoubleEntryValidationError(
          'Recurring transfer rule must specify a destination ETB account.',
        );
      }
      if (accId == destId) {
        throw DoubleEntryValidationError(
          'Recurring transfer source and destination accounts must be distinct.',
        );
      }
    }

    await _db.transaction(() async {
      final accCheck = <String>[
        if (accId != null && accId.isNotEmpty) accId,
        if (destId != null && destId.isNotEmpty) destId,
      ];
      if (accCheck.isNotEmpty) {
        await _assertEtbAccountsInTx(accCheck);
      }
      if (debtId != null && debtId.isNotEmpty) {
        await _assertEtbDebtInTx(debtId);
      }
      await _db.into(_db.recurringRulesTable).insertOnConflictUpdate(
            RecurringRulesTableCompanion.insert(
              id: rule.id,
              title: rule.title.trim(),
              ruleType: rule.ruleType.name,
              amountCents: rule.amountCents,
              frequency: rule.frequency.name,
              interval: Value(rule.interval),
              startDate: rule.startDate.toIsoString(),
              nextOccurrenceDate: rule.nextOccurrenceDate.toIsoString(),
              endDate: Value(rule.endDate?.toIsoString()),
              accountId: Value(
                (accId != null && accId.isNotEmpty) ? accId : null,
              ),
              destinationAccountId: Value(
                (destId != null && destId.isNotEmpty) ? destId : null,
              ),
              categoryId: Value(rule.categoryId),
              linkedDebtId: Value(
                (debtId != null && debtId.isNotEmpty) ? debtId : null,
              ),
              isActive: Value(rule.isActive),
              autoPost: Value(rule.autoPost),
              createdAt: rule.createdAt,
            ),
          );
    });
    return rule;
  }

  @override
  Future<RecurringRuleModel> pauseRecurringRule(String ruleId) async {
    final row = await (_db.select(_db.recurringRulesTable)
          ..where((tbl) => tbl.id.equals(ruleId)))
        .getSingleOrNull();
    if (row == null) {
      throw StateError('Recurring rule not found: $ruleId');
    }
    await (_db.update(_db.recurringRulesTable)
          ..where((tbl) => tbl.id.equals(ruleId)))
        .write(const RecurringRulesTableCompanion(isActive: Value(false)));
    return _mapRecurringRuleRow(row).copyWith(isActive: false);
  }

  @override
  Future<RecurringRuleModel> resumeRecurringRule(
    String ruleId, {
    CalendarDate? today,
  }) async {
    late RecurringRuleModel updated;
    await _db.transaction(() async {
      final row = await (_db.select(_db.recurringRulesTable)
            ..where((tbl) => tbl.id.equals(ruleId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Recurring rule not found: $ruleId');
      }
      final mapped = _mapRecurringRuleRow(row);
      final effectiveToday = today ?? CalendarDate.today();
      final nextDate = RecurringEngine.advanceNextOnOrAfter(
        nextOccurrenceDate: mapped.nextOccurrenceDate,
        frequency: mapped.frequency,
        interval: mapped.interval,
        today: effectiveToday,
      );
      final expired = mapped.endDate != null && nextDate > mapped.endDate!;
      await (_db.update(_db.recurringRulesTable)
            ..where((tbl) => tbl.id.equals(ruleId)))
          .write(
        RecurringRulesTableCompanion(
          nextOccurrenceDate: Value(nextDate.toIsoString()),
          isActive: Value(!expired),
        ),
      );
      updated = mapped.copyWith(
        nextOccurrenceDate: nextDate,
        isActive: !expired,
      );
    });
    return updated;
  }

  @override
  Future<RecurringRuleModel> skipNextOccurrence(String ruleId) async {
    late RecurringRuleModel updated;
    await _db.transaction(() async {
      final row = await (_db.select(_db.recurringRulesTable)
            ..where((tbl) => tbl.id.equals(ruleId)))
          .getSingleOrNull();
      if (row == null) {
        throw StateError('Recurring rule not found: $ruleId');
      }
      final mapped = _mapRecurringRuleRow(row);
      updated = RecurringEngine.skipNext(rule: mapped);
      await (_db.update(_db.recurringRulesTable)
            ..where((tbl) => tbl.id.equals(ruleId)))
          .write(
        RecurringRulesTableCompanion(
          nextOccurrenceDate: Value(updated.nextOccurrenceDate.toIsoString()),
          isActive: Value(updated.isActive),
        ),
      );
    });
    return updated;
  }

  @override
  Future<void> deleteRecurringRule(String ruleId) async {
    await _db.transaction(() async {
      final hasCommitments = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.recurringRuleId.equals(ruleId))
            ..limit(1))
          .getSingleOrNull();
      final hasPostedEntries = await (_db.select(_db.journalEntriesTable)
            ..where((tbl) => tbl.legacySourceTxId.like('rec:$ruleId:%'))
            ..limit(1))
          .getSingleOrNull();
      if (hasCommitments != null || hasPostedEntries != null) {
        throw StateError(
          'Recurring rules with generated commitments or posted entries cannot '
          'be deleted; pause them instead.',
        );
      }
      await (_db.delete(_db.recurringRulesTable)
            ..where((tbl) => tbl.id.equals(ruleId)))
          .go();
    });
  }

  @override
  Future<int> processDueRecurringRules({required CalendarDate asOfDate}) async {
    var processedCount = 0;

    await _db.transaction(() async {
      await V6LedgerMigrator.ensureSystemControlAccounts(_db);
      final now = EthiopiaClock.nowUtc();
      final activeRows = await (_db.select(_db.recurringRulesTable)
            ..where((tbl) => tbl.isActive.equals(true)))
          .get();

      for (final row in activeRows) {
        final rule = _mapRecurringRuleRow(row);
        final dueDates = RecurringEngine.collectDueOccurrences(
          rule: rule,
          asOfDate: asOfDate,
          maxInstancesPerRun: 24,
        );

        if (dueDates.isEmpty) {
          if (rule.endDate != null && rule.nextOccurrenceDate > rule.endDate!) {
            await (_db.update(_db.recurringRulesTable)
                  ..where((tbl) => tbl.id.equals(rule.id)))
                .write(
              const RecurringRulesTableCompanion(isActive: Value(false)),
            );
          }
          continue;
        }

        final idsToCheck = <String>[
          if (rule.accountId != null && rule.accountId!.trim().isNotEmpty)
            rule.accountId!.trim(),
          if (rule.destinationAccountId != null &&
              rule.destinationAccountId!.trim().isNotEmpty)
            rule.destinationAccountId!.trim(),
        ];
        final linkedDebtId = rule.linkedDebtId?.trim();
        var ruleEtbEligible = true;
        if (idsToCheck.isNotEmpty ||
            (linkedDebtId != null && linkedDebtId.isNotEmpty)) {
          try {
            if (idsToCheck.isNotEmpty) {
              await _assertEtbAccountsInTx(idsToCheck);
            }
            if (linkedDebtId != null && linkedDebtId.isNotEmpty) {
              await _assertEtbDebtInTx(linkedDebtId);
            }
          } catch (_) {
            ruleEtbEligible = false;
          }
        }
        if (!ruleEtbEligible) {
          if (rule.autoPost) {
            await (_db.update(_db.recurringRulesTable)
                  ..where((tbl) => tbl.id.equals(rule.id)))
                .write(const RecurringRulesTableCompanion(
              autoPost: Value(false),
            ));
          }
          continue;
        }

        for (final occDate in dueDates) {
          final occIso = occDate.toIsoString();
          final recSourceKey = 'rec:${rule.id}:$occIso';

          final canAutoPost = rule.autoPost &&
              rule.ruleType != RecurringRuleType.commitment &&
              ((rule.ruleType == RecurringRuleType.transfer &&
                      rule.accountId != null &&
                      rule.destinationAccountId != null &&
                      rule.accountId != rule.destinationAccountId) ||
                  (rule.ruleType != RecurringRuleType.transfer &&
                      rule.accountId != null &&
                      rule.categoryId != null));

          if (canAutoPost) {
            final existingEntry = await (_db.select(_db.journalEntriesTable)
                  ..where((tbl) => tbl.legacySourceTxId.equals(recSourceKey))
                  ..limit(1))
                .getSingleOrNull();
            if (existingEntry == null) {
              final entryId = 'entry-rec-${_uuid.v4()}';
              late JournalEntryModel entry;
              late List<PostingModel> postings;

              if (rule.ruleType == RecurringRuleType.expense) {
                final built = DoubleEntryEngine.buildDirectExpense(
                  entryId: entryId,
                  paidAccountId: rule.accountId!,
                  categoryId: rule.categoryId!,
                  amountCents: rule.amountCents,
                  date: occIso,
                  description: rule.title,
                );
                entry = (built['entry'] as JournalEntryModel)
                    .copyWith(legacySourceTxId: recSourceKey);
                postings = built['postings'] as List<PostingModel>;
              } else if (rule.ruleType == RecurringRuleType.income) {
                final built = DoubleEntryEngine.buildDirectIncome(
                  entryId: entryId,
                  destAccountId: rule.accountId!,
                  categoryId: rule.categoryId!,
                  amountCents: rule.amountCents,
                  date: occIso,
                  description: rule.title,
                );
                entry = (built['entry'] as JournalEntryModel)
                    .copyWith(legacySourceTxId: recSourceKey);
                postings = built['postings'] as List<PostingModel>;
              } else {
                final built = DoubleEntryEngine.buildTransfer(
                  entryId: entryId,
                  fromAssetAccountId: rule.accountId!,
                  toAssetAccountId: rule.destinationAccountId!,
                  amountCents: rule.amountCents,
                  date: occIso,
                  description: rule.title,
                );
                entry = (built['entry'] as JournalEntryModel)
                    .copyWith(legacySourceTxId: recSourceKey);
                postings = built['postings'] as List<PostingModel>;
              }

              DoubleEntryEngine.validateBalancedEntry(postings);
              await _insertEntryAndPostingsInTx(entry, postings);
              processedCount++;
            }
          } else {
            final commitmentId = 'com-rec-${rule.id}-$occIso';
            final existingCommitment =
                await (_db.select(_db.financialCommitments)
                      ..where((tbl) => tbl.id.equals(commitmentId))
                      ..limit(1))
                    .getSingleOrNull();
            if (existingCommitment == null) {
              final commitmentDirection =
                  rule.ruleType == RecurringRuleType.income
                      ? 'inflow'
                      : 'outflow';
              await _db.into(_db.financialCommitments).insert(
                    FinancialCommitmentsCompanion.insert(
                      id: commitmentId,
                      title: rule.title,
                      amountCents: rule.amountCents,
                      dueDate: occIso,
                      isPaid: const Value(false),
                      direction: Value(commitmentDirection),
                      recurringRule: Value(rule.frequency.name),
                      linkedAccountId: Value(rule.accountId),
                      categoryId: Value(rule.categoryId),
                      linkedDebtId: Value(rule.linkedDebtId),
                      recurringRuleId: Value(rule.id),
                      createdAt: now,
                    ),
                    mode: InsertMode.insertOrIgnore,
                  );
              processedCount++;
            }
          }
        }

        final nextDate = RecurringEngine.computeNextOccurrence(
          from: dueDates.last,
          frequency: rule.frequency,
          interval: rule.interval,
        );
        final stillActive = rule.endDate == null || nextDate <= rule.endDate!;

        await (_db.update(_db.recurringRulesTable)
              ..where((tbl) => tbl.id.equals(rule.id)))
            .write(
          RecurringRulesTableCompanion(
            nextOccurrenceDate: Value(nextDate.toIsoString()),
            isActive: Value(stillActive),
          ),
        );
      }
      if (processedCount > 0) {
        await _syncVaultGoalsInTx();
      }
    });

    return processedCount;
  }

  // ==========================================================================
  // Migration Diagnostics & Debt Control Audits (Stage 4.0.5)
  // ==========================================================================

  @override
  Future<MigrationDiagnosticReport?> getLatestMigrationReport() async {
    final row = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(V7LedgerHardener.v7ReportKey)))
        .getSingleOrNull();
    if (row == null || row.value.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(row.value);
      if (decoded is Map<String, dynamic>) {
        return MigrationDiagnosticReport.fromJson(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  @override
  Future<DebtControlAuditReport> auditDebtControlBalances() async {
    return V7LedgerHardener.computeDebtControlAudit(_db);
  }

  // ==========================================================================
  // Financial Snapshot (Authoritative Double-Entry Projection)
  // ==========================================================================

  @override
  Future<FinancialSnapshot> getFinancialSnapshot({
    required int openingBalanceCents,
    required CalendarDate periodStart,
    required CalendarDate periodEnd,
    required List<int> expectedFutureIncomeCents,
  }) async {
    final accounts = await getAccounts(
      includeArchived: true,
      includeSystem: true,
    );
    final entries = await getJournalEntries(includeVoided: true);
    final postings = await getPostings();
    final debts = await getDebts();
    final allocations = await getSettlementAllocations();
    final commitments = await getCommitments();
    final commitmentSettlements = await getCommitmentSettlements();
    final recurringRules = await getRecurringRules();
    final savingsGoals = await getSavingsGoals(includeArchived: true);

    final breakdown = DoubleEntryEngine.calculateAvailableToSpendBreakdown(
      accounts: accounts,
      postings: postings,
      entries: entries,
      debts: debts,
      allocations: allocations,
      commitments: commitments,
      commitmentSettlements: commitmentSettlements,
      recurringRules: recurringRules,
      savingsGoals: savingsGoals,
      periodEndIso: periodEnd.toIsoString(),
    );

    final cashflow = DoubleEntryEngine.calculatePeriodCashflowTotals(
      accounts: accounts,
      postings: postings,
      entries: entries,
      debts: debts,
      allocations: allocations,
      startDateIso: periodStart.toIsoString(),
      endDateIso: periodEnd.toIsoString(),
    );

    final expectedTotal =
        expectedFutureIncomeCents.fold<int>(0, (sum, val) => sum + val);

    return FinancialSnapshot(
      openingBalanceCents: openingBalanceCents,
      totalIncomeCents: cashflow.incomeCents,
      totalExpensesCents: cashflow.expenseCents,
      recordedBalanceCents:
          breakdown.liquidCashCents + breakdown.vaultSavingsCents,
      unpaidCommitmentsCents: breakdown.totalDueObligationsCents,
      savingsReservedCents: breakdown.virtualSavingsReservedCents,
      expectedFutureIncomeCents: expectedTotal,
      availableToSpendCents: breakdown.availableToSpendCents,
    );
  }

  // ==========================================================================
  // Private Helpers & Row Mappers
  // ==========================================================================

  Future<Map<String, EntryCurrencyClassification>>
      _classifyAllEntriesInTx() async {
    final accountRows = await _db.select(_db.accountsTable).get();
    final entryRows = await _db.select(_db.journalEntriesTable).get();
    final postingRows = await _db.select(_db.postingsTable).get();
    final debtRows = await _db.select(_db.debtsTable).get();
    final allocRows = await _db.select(_db.settlementAllocationsTable).get();

    return DoubleEntryEngine.classifyAllEntries(
      accounts: accountRows.map(_mapAccountRow).toList(),
      entries: entryRows.map(_mapJournalEntryRow).toList(),
      postings: postingRows
          .map(
            (r) => PostingModel(
              id: r.id,
              entryId: r.entryId,
              accountId: r.accountId,
              amountCents: r.amountCents,
              direction: r.direction == 'debit'
                  ? PostingDirection.debit
                  : PostingDirection.credit,
              accountMovementDate: r.accountMovementDate,
              categoryId: r.categoryId,
              note: r.note,
            ),
          )
          .toList(),
      debts: debtRows.map(_mapDebtRow).toList(),
      allocations: allocRows
          .map(
            (r) => SettlementAllocationModel(
              id: r.id,
              settlementEntryId: r.settlementEntryId,
              debtId: r.debtId,
              allocatedCents: r.allocatedCents,
              settlementDate: r.settlementDate,
            ),
          )
          .toList(),
    );
  }

  Future<void> _assertEtbDebtInTx(
    String debtId, {
    DebtModel? debtOverride,
  }) async {
    final row = debtOverride == null
        ? await (_db.select(_db.debtsTable)
              ..where((tbl) => tbl.id.equals(debtId)))
            .getSingleOrNull()
        : null;
    final debt = debtOverride ?? (row != null ? _mapDebtRow(row) : null);
    if (debt == null) {
      throw DoubleEntryValidationError('Referenced debt "$debtId" not found.');
    }
    final classifications = await _classifyAllEntriesInTx();
    final originClass = classifications[debt.originEntryId];
    if (originClass == null || !originClass.isEligibleEtb) {
      throw DoubleEntryValidationError(
        'Legacy non-ETB debts are read-only and cannot be settled, linked, or written off.',
      );
    }
  }

  Future<void> _assertEtbCommitmentInTx(FinancialCommitment row) async {
    final accountRows = await _db.select(_db.accountsTable).get();
    final entryRows = await _db.select(_db.journalEntriesTable).get();
    final debtRows = await _db.select(_db.debtsTable).get();
    final ruleRows = await _db.select(_db.recurringRulesTable).get();
    final settleRows = await (_db.select(_db.commitmentSettlementsTable)
          ..where((tbl) => tbl.commitmentId.equals(row.id)))
        .get();
    final classifications = await _classifyAllEntriesInTx();

    final mappedCommitment = _mapCommitmentRow(row);
    final res = DoubleEntryEngine.resolveCommitmentCurrencyStatus(
      commitment: mappedCommitment,
      accountById: {
        for (final a in accountRows) a.id: _mapAccountRow(a),
      },
      debtById: {
        for (final d in debtRows) d.id: _mapDebtRow(d),
      },
      entryById: {
        for (final e in entryRows) e.id: _mapJournalEntryRow(e),
      },
      classificationsByEntryId: classifications,
      ruleById: {
        for (final r in ruleRows) r.id: _mapRecurringRuleRow(r),
      },
      settlementsByCommitmentId: {
        row.id: settleRows
            .map(
              (s) => CommitmentSettlementModel(
                id: s.id,
                commitmentId: s.commitmentId,
                entryId: s.entryId,
                amountCents: s.amountCents,
                settledDate: SharedDateFormatter.parseFlexibleToCalendarDate(
                  s.settledDate,
                ),
                createdAt: s.createdAt,
              ),
            )
            .toList(),
      },
    );

    if (res.status != CommitmentCurrencyStatus.eligibleEtb) {
      throw DoubleEntryValidationError(
        res.reason ??
            'Legacy non-ETB or unlinked commitments cannot be settled until linked to an active ETB account.',
      );
    }
  }

  Future<void> _assertEtbAccountsInTx(Iterable<String> accountIds) async {
    final uniqueIds = accountIds
        .where((id) => !SystemControlAccounts.isSystemControlId(id))
        .toSet();
    if (uniqueIds.isEmpty) return;

    final rows = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.id.isIn(uniqueIds.toList())))
        .get();
    final byId = {for (final r in rows) r.id: r};

    for (final id in uniqueIds) {
      final r = byId[id];
      if (r == null) {
        throw DoubleEntryValidationError(
          'Account "$id" not found for ledger posting.',
        );
      }
      if (r.isArchived) {
        throw DoubleEntryValidationError(
          'Archived account "${r.name}" cannot receive new ledger postings.',
        );
      }
      if (!r.isSystem && !DoubleEntryEngine.isEtb(r.currencyCode)) {
        final tier = DoubleEntryEngine.classifyCurrencyCode(r.currencyCode);
        final codeLabel = tier == CurrencyValidationTier.verifiedNonEtb
            ? DoubleEntryEngine.normalizeCurrencyCode(r.currencyCode)
            : 'Unverified';
        throw DoubleEntryValidationError(
          'Daywell Finance supports ETB postings only; legacy account '
          '"${r.name}" ($codeLabel) is read-only and cannot receive new postings.',
        );
      }
    }
  }

  Future<void> _assertSpendableEtbAccountsInTx(
    Iterable<String> accountIds, {
    String roleLabel = 'Account',
  }) async {
    await _assertEtbAccountsInTx(accountIds);
    final uniqueIds = accountIds
        .where((id) => !SystemControlAccounts.isSystemControlId(id))
        .toSet();
    if (uniqueIds.isEmpty) return;

    final rows = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.id.isIn(uniqueIds.toList())))
        .get();
    for (final r in rows) {
      if (r.isSystem) continue;
      final isSpendable = r.subType != AccountSubType.savingsVault.dbValue &&
          r.subType != AccountSubType.receivable.dbValue &&
          r.subType != AccountSubType.payable.dbValue &&
          (r.type == AccountType.asset.name ||
              (r.type == AccountType.liability.name &&
                  r.subType == AccountSubType.creditCard.dbValue));
      if (!isSpendable) {
        throw DoubleEntryValidationError(
          '$roleLabel "${r.name}" cannot be used for this transaction; select an active ETB liquid or credit card account (Savings Vaults are allowed in Transfers only).',
        );
      }
    }
  }

  Future<void> _assertTransferEtbAccountsInTx(
    Iterable<String> accountIds,
  ) async {
    await _assertEtbAccountsInTx(accountIds);
    final uniqueIds = accountIds
        .where((id) => !SystemControlAccounts.isSystemControlId(id))
        .toSet();
    if (uniqueIds.isEmpty) return;

    final rows = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.id.isIn(uniqueIds.toList())))
        .get();
    for (final r in rows) {
      if (r.isSystem) continue;
      final isTransferable = r.subType != AccountSubType.receivable.dbValue &&
          r.subType != AccountSubType.payable.dbValue &&
          (r.type == AccountType.asset.name ||
              (r.type == AccountType.liability.name &&
                  r.subType == AccountSubType.creditCard.dbValue));
      if (!isTransferable) {
        throw DoubleEntryValidationError(
          'Account "${r.name}" cannot participate in an ETB transfer.',
        );
      }
    }
  }

  Future<void> _assertEtbVaultAccountInTx(String accountId) async {
    await _assertEtbAccountsInTx([accountId]);
    final row = await (_db.select(_db.accountsTable)
          ..where((tbl) => tbl.id.equals(accountId)))
        .getSingleOrNull();
    if (row == null ||
        row.isSystem ||
        row.isArchived ||
        row.subType != AccountSubType.savingsVault.dbValue) {
      throw DoubleEntryValidationError(
        'Vault-linked savings goals must link to an active ETB '
        'Savings Vault account.',
      );
    }
  }

  Future<void> _insertEntryAndPostingsInTx(
    JournalEntryModel entry,
    List<PostingModel> postings, {
    bool allowValidatedEquityDebtEntry = false,
    bool allowValidatedNonCashControlEntry = false,
  }) async {
    if (!entry.isVoided) {
      if (postings
          .any((p) => p.accountId == SystemControlAccounts.legacyOffset)) {
        throw DoubleEntryValidationError(
          'New ledger postings cannot reference the legacy clearing offset account.',
        );
      }
      final nonSystemIds = postings
          .map((p) => p.accountId)
          .where((id) => !SystemControlAccounts.isSystemControlId(id))
          .toSet();
      if (nonSystemIds.isEmpty &&
          entry.entryType != EntryType.writeOff &&
          !allowValidatedEquityDebtEntry &&
          !allowValidatedNonCashControlEntry) {
        throw DoubleEntryValidationError(
          'New ledger entries must involve at least one active ETB account.',
        );
      }
      await _assertEtbAccountsInTx(postings.map((p) => p.accountId));
    }

    await _db.into(_db.journalEntriesTable).insert(
          JournalEntriesTableCompanion.insert(
            id: entry.id,
            entryType: entry.entryType.dbValue,
            description: entry.description,
            occurrenceDate: entry.occurrenceDate,
            isVoided: Value(entry.isVoided),
            voidReason: Value(entry.voidReason),
            legacySourceTxId: Value(entry.legacySourceTxId),
            correctedFromEntryId: Value(entry.correctedFromEntryId),
            createdAt: entry.createdAt,
          ),
        );

    for (final p in postings) {
      final catId = p.categoryId;
      if (catId == SystemControlAccounts.feeCategoryId) {
        await V6LedgerMigrator.ensureSystemCategory(
          _db,
          categoryId: SystemControlAccounts.feeCategoryId,
          name: 'Financial Fees',
          type: 'expense',
        );
      } else if (catId == SystemControlAccounts.interestExpenseCategoryId) {
        await V6LedgerMigrator.ensureSystemCategory(
          _db,
          categoryId: SystemControlAccounts.interestExpenseCategoryId,
          name: 'Interest Expense',
          type: 'expense',
        );
      } else if (catId == SystemControlAccounts.interestIncomeCategoryId) {
        await V6LedgerMigrator.ensureSystemCategory(
          _db,
          categoryId: SystemControlAccounts.interestIncomeCategoryId,
          name: 'Interest Income',
          type: 'income',
        );
      }
      await _db.into(_db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: p.id,
              entryId: p.entryId,
              accountId: p.accountId,
              amountCents: p.amountCents,
              direction: p.direction.name,
              accountMovementDate: p.accountMovementDate,
              categoryId: Value(p.categoryId),
              note: Value(p.note),
            ),
          );
    }
  }

  Future<void> _assertVaultZeroBalanceBeforeArchiveInTx(
    AccountsTableData row,
  ) async {
    final mapped = _mapAccountRow(row);
    if (!mapped.subType.isSavingsVault) return;
    final accountPostings = await getPostings(accountId: row.id);
    final entries = await getJournalEntries(includeVoided: true);
    final balanceCents = DoubleEntryEngine.calculateAccountBalance(
      account: mapped,
      postings: accountPostings,
      entries: entries,
    );
    if (balanceCents != 0) {
      throw DoubleEntryValidationError(
        'Cannot archive Savings Vault "${row.name}" while its balance is '
        'non-zero (${(balanceCents / 100).toStringAsFixed(2)} ETB). '
        'Withdraw remaining funds first.',
      );
    }
  }

  Future<void> _syncVaultGoalsInTx() async {
    final goals = await _db.select(_db.savingsGoals).get();
    final vaultGoals = goals
        .where(
          (g) =>
              g.status != 'archived' &&
              g.linkedAccountId != null &&
              g.linkedAccountId!.trim().isNotEmpty,
        )
        .toList();
    if (vaultGoals.isEmpty) return;

    final accounts =
        await getAccounts(includeArchived: true, includeSystem: true);
    final accountById = {for (final a in accounts) a.id: a};
    final postings = await getPostings();
    final entries = await getJournalEntries(includeVoided: true);

    for (final goal in vaultGoals) {
      final acc = accountById[goal.linkedAccountId!.trim()];
      if (acc == null) continue;
      final balance = max(
        0,
        DoubleEntryEngine.calculateAccountBalance(
          account: acc,
          postings: postings,
          entries: entries,
        ),
      );
      final nextStatus = (goal.targetCents > 0 && balance >= goal.targetCents)
          ? 'completed'
          : 'active';
      if (goal.currentAllocatedCents != balance || goal.status != nextStatus) {
        await (_db.update(_db.savingsGoals)
              ..where((tbl) => tbl.id.equals(goal.id)))
            .write(
          SavingsGoalsCompanion(
            currentAllocatedCents: Value(balance),
            status: Value(nextStatus),
          ),
        );
      }
    }
  }

  Future<void> _syncDualWriteSupersededInTx({
    required String entryId,
    String? legacySourceTxId,
    required bool isSuperseded,
  }) async {
    final candidateIds = <String>{
      entryId,
      if (entryId.startsWith('entry-tx-'))
        entryId.substring('entry-tx-'.length),
      if (entryId.startsWith('entry-')) entryId.substring('entry-'.length),
      if (legacySourceTxId != null && legacySourceTxId.trim().isNotEmpty)
        legacySourceTxId.trim(),
    }.toList();
    if (candidateIds.isEmpty) return;
    await (_db.update(_db.financialTransactions)
          ..where((tbl) => tbl.id.isIn(candidateIds)))
        .write(
      FinancialTransactionsCompanion(isSuperseded: Value(isSuperseded)),
    );
  }

  Future<JournalEntryModel> _voidEntryInternalInTx(
    String entryId,
    String voidReason,
  ) async {
    final targetRow = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.equals(entryId)))
        .getSingleOrNull();
    if (targetRow == null) {
      throw DoubleEntryValidationError('Journal entry "$entryId" not found.');
    }
    if (targetRow.isVoided) {
      return _mapJournalEntryRow(targetRow);
    }

    final entryPostings = await getPostings(entryId: entryId);
    if (entryPostings
        .any((p) => p.accountId == SystemControlAccounts.legacyOffset)) {
      throw DoubleEntryValidationError(
        'Legacy clearing offset entries are read-only and cannot be voided.',
      );
    }
    final classifications = await _classifyAllEntriesInTx();
    final cls = classifications[entryId];
    if (cls == null || !cls.isEligibleEtb) {
      throw DoubleEntryValidationError(
        'Legacy non-ETB entries are read-only and cannot be voided.',
      );
    }

    final allEntries = await _db.select(_db.journalEntriesTable).get();
    final voidedEntryIds = {
      for (final e in allEntries)
        if (e.isVoided) e.id,
    };

    // Guard 1: Debt-origin entries cannot be voided while active settlements or active write-off exist.
    final linkedOriginDebts = await (_db.select(_db.debtsTable)
          ..where((tbl) => tbl.originEntryId.equals(entryId)))
        .get();
    for (final debt in linkedOriginDebts) {
      final allocs = await (_db.select(_db.settlementAllocationsTable)
            ..where((tbl) => tbl.debtId.equals(debt.id)))
          .get();
      if (allocs.any((a) => !voidedEntryIds.contains(a.settlementEntryId))) {
        throw DoubleEntryValidationError(
          'Cannot void a debt-origin entry that has active settlements. '
          'Void the settlement entries first.',
        );
      }
      if (debt.writeOffEntryId != null &&
          !voidedEntryIds.contains(debt.writeOffEntryId!)) {
        throw DoubleEntryValidationError(
          'Cannot void a debt-origin entry with an active write-off. '
          'Void the write-off entry first.',
        );
      }
    }

    // Guard 2: Settlements cannot be voided while target debt has an active write-off.
    final targetAllocs = await (_db.select(_db.settlementAllocationsTable)
          ..where((tbl) => tbl.settlementEntryId.equals(entryId)))
        .get();
    for (final alloc in targetAllocs) {
      final debt = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(alloc.debtId)))
          .getSingleOrNull();
      if (debt?.writeOffEntryId != null &&
          !voidedEntryIds.contains(debt!.writeOffEntryId!)) {
        throw DoubleEntryValidationError(
          'Cannot void a settlement while its debt has an active write-off. '
          'Void the write-off first.',
        );
      }
    }

    // Guard 3: Standard expense cannot be voided while active refunds reference it.
    final hasActiveRefund = allEntries.any(
      (e) =>
          !e.isVoided &&
          DoubleEntryEngine.extractRefundOriginEntryId(
                _mapJournalEntryRow(e),
              ) ==
              entryId,
    );
    if (hasActiveRefund) {
      throw DoubleEntryValidationError(
        'Cannot void an expense entry that has active refunds. '
        'Void the refund entries first.',
      );
    }

    // Guard 4: Opening-balance entries must be revised via reviseOpeningBalance.
    if (targetRow.legacySourceTxId?.startsWith('open:') ?? false) {
      throw DoubleEntryValidationError(
        'Opening balance entries cannot be voided directly. '
        'Edit the account opening balance instead.',
      );
    }

    await (_db.update(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.equals(entryId)))
        .write(
      JournalEntriesTableCompanion(
        isVoided: const Value(true),
        voidReason: Value(voidReason),
      ),
    );

    await _syncDualWriteSupersededInTx(
      entryId: targetRow.id,
      legacySourceTxId: targetRow.legacySourceTxId,
      isSuperseded: true,
    );
    await _syncCommitmentsForEntryInTx(entryId);
    await V7LedgerHardener.reconcileAllDebtsV7(_db);
    await _syncVaultGoalsInTx();

    final row = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.equals(entryId)))
        .getSingle();
    return _mapJournalEntryRow(row);
  }

  Future<void> _unvoidEntryInternalInTx(String entryId) async {
    final entryRow = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.equals(entryId)))
        .getSingleOrNull();
    if (entryRow == null) {
      throw DoubleEntryValidationError(
        'Journal entry "$entryId" not found.',
      );
    }

    final mappedTarget = _mapJournalEntryRow(entryRow);
    final entryPostings = await getPostings(entryId: entryId);
    if (entryPostings
        .any((p) => p.accountId == SystemControlAccounts.legacyOffset)) {
      throw DoubleEntryValidationError(
        'Legacy clearing offset entries are read-only and cannot be restored.',
      );
    }
    await _assertEtbAccountsInTx(entryPostings.map((p) => p.accountId));

    if (!entryRow.isVoided) {
      await _syncDualWriteSupersededInTx(
        entryId: entryRow.id,
        legacySourceTxId: entryRow.legacySourceTxId,
        isSuperseded: false,
      );
      return;
    }

    final allEntries = await _db.select(_db.journalEntriesTable).get();
    final voidedEntryIds = {
      for (final e in allEntries)
        if (e.isVoided) e.id,
    };

    // Guard: Do not restore an entry that already has an active replacement.
    final hasActiveReplacement = allEntries.any(
      (e) => !e.isVoided && e.correctedFromEntryId == entryId,
    );
    if (hasActiveReplacement) {
      throw DoubleEntryValidationError(
        'Cannot restore an entry that has an active replacement. '
        'Void the replacement entry first.',
      );
    }

    // Guard: Opening balance entries must use reviseOpeningBalance.
    if (entryRow.legacySourceTxId?.startsWith('open:') ?? false) {
      throw DoubleEntryValidationError(
        'Opening balance entries cannot be restored directly. '
        'Edit the account opening balance instead.',
      );
    }

    // Guard: Write-off entries cannot be unvoided directly.
    if (mappedTarget.entryType == EntryType.writeOff) {
      throw DoubleEntryValidationError(
        'Write-off entries cannot be restored directly. '
        'Record a new write-off from the debt record if needed.',
      );
    }

    // Guard: If settlement entry, verify target debt origin is active, not written off, and won't over-settle.
    final targetAllocs = await (_db.select(_db.settlementAllocationsTable)
          ..where((tbl) => tbl.settlementEntryId.equals(entryId)))
        .get();
    for (final alloc in targetAllocs) {
      final debt = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.id.equals(alloc.debtId)))
          .getSingleOrNull();
      if (debt == null) {
        throw DoubleEntryValidationError(
          'Cannot restore settlement because its debt record no longer exists.',
        );
      }
      final originMatches = allEntries.where((e) => e.id == debt.originEntryId);
      final origin = originMatches.isEmpty ? null : originMatches.first;
      if (origin == null || origin.isVoided || debt.status == 'voided') {
        throw DoubleEntryValidationError(
          'Cannot restore settlement because the underlying debt origin is voided.',
        );
      }
      if (debt.writeOffEntryId != null &&
          !voidedEntryIds.contains(debt.writeOffEntryId!)) {
        throw DoubleEntryValidationError(
          'Cannot restore settlement while the debt has an active write-off.',
        );
      }
      final debtAllocs = await (_db.select(_db.settlementAllocationsTable)
            ..where((tbl) => tbl.debtId.equals(debt.id)))
          .get();
      final currentSettled = debtAllocs
          .where((a) => !voidedEntryIds.contains(a.settlementEntryId))
          .fold<int>(0, (sum, a) => sum + a.allocatedCents);
      if (currentSettled + alloc.allocatedCents > debt.principalCents) {
        throw DoubleEntryValidationError(
          'Cannot restore settlement because total settled principal would '
          'exceed the debt principal.',
        );
      }
    }

    // Guard: If refund entry, verify original expense is active and remaining refundable covers this refund.
    final refundOriginId =
        DoubleEntryEngine.extractRefundOriginEntryId(mappedTarget);
    if (refundOriginId != null) {
      final accounts =
          await getAccounts(includeArchived: true, includeSystem: true);
      final mappedEntries = allEntries.map(_mapJournalEntryRow).toList();
      final postings = await getPostings();
      final debts = await getDebts();
      final allocations = await getSettlementAllocations();
      final summary = DoubleEntryEngine.getExpenseRefundSummary(
        originalEntryId: refundOriginId,
        entries: mappedEntries,
        postings: postings,
        accounts: accounts,
        debts: debts,
        allocations: allocations,
      );
      if (!summary.eligible) {
        throw DoubleEntryValidationError(
          summary.reason ??
              'Cannot restore refund because the original expense is no longer active or eligible.',
        );
      }
      final accountById = {for (final a in accounts) a.id: a};
      final refundAmount = entryPostings
          .where(
            (p) =>
                p.direction == PostingDirection.credit &&
                (p.accountId == SystemControlAccounts.expense ||
                    accountById[p.accountId]?.type == AccountType.expense),
          )
          .fold<int>(0, (sum, p) => sum + p.amountCents);
      if (refundAmount > summary.remainingRefundableCents) {
        throw DoubleEntryValidationError(
          'Cannot restore refund because total refunded amount would exceed '
          'the original expense.',
        );
      }
    }

    // Guard 7: Commitment settlement cannot be restored if doing so would over-settle its commitment.
    final cmQuery = _db.select(_db.commitmentSettlementsTable)
      ..where((tbl) => tbl.entryId.equals(entryId));
    final targetCmSettlements = await cmQuery.get();
    for (final cs in targetCmSettlements) {
      final commitment = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(cs.commitmentId)))
          .getSingleOrNull();
      if (commitment == null) continue;
      final currentSettled =
          await _verifiedCommitmentSettledCentsInTx(cs.commitmentId);
      if (currentSettled + cs.amountCents > commitment.amountCents) {
        throw DoubleEntryValidationError(
          'Cannot restore commitment settlement because total settled amount '
          'would exceed the commitment amount.',
        );
      }
    }

    await (_db.update(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.equals(entryId)))
        .write(
      const JournalEntriesTableCompanion(
        isVoided: Value(false),
        voidReason: Value(null),
      ),
    );

    final classifications = await _classifyAllEntriesInTx();
    final cls = classifications[entryId];
    if (cls == null || !cls.isEligibleEtb) {
      throw DoubleEntryValidationError(
        cls?.reason ?? 'Legacy non-ETB journal entries cannot be restored.',
      );
    }

    await _syncDualWriteSupersededInTx(
      entryId: entryRow.id,
      legacySourceTxId: entryRow.legacySourceTxId,
      isSuperseded: false,
    );

    // If a dual-written legacySourceTxId row was hard-deleted via deleteTransaction
    // and is now restored via unvoidJournalEntry, recreate the FinancialTransactions
    // mirror row so both stores remain consistent.
    final legacyId = entryRow.legacySourceTxId?.trim();
    if (legacyId != null &&
        legacyId.isNotEmpty &&
        !legacyId.startsWith('open:') &&
        (mappedTarget.entryType == EntryType.standard ||
            mappedTarget.entryType == EntryType.transfer) &&
        !DoubleEntryEngine.isRefundEntry(mappedTarget)) {
      final existingDualTx = await (_db.select(_db.financialTransactions)
            ..where((tbl) => tbl.id.equals(legacyId)))
          .getSingleOrNull();
      final linkedOriginDebt = await (_db.select(_db.debtsTable)
            ..where((tbl) => tbl.originEntryId.equals(entryId))
            ..limit(1))
          .getSingleOrNull();
      if (existingDualTx == null &&
          targetAllocs.isEmpty &&
          linkedOriginDebt == null) {
        final isTransfer = mappedTarget.entryType == EntryType.transfer;
        final isIncome = !isTransfer &&
            entryPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.income &&
                  p.direction == PostingDirection.credit,
            );
        late String txType;
        late int txAmount;
        late String txCategoryId;
        String? txAccountId;
        String? txDestAccountId;
        String? txNote;
        String? txPayee;

        if (isTransfer) {
          txType = 'transfer';
          PostingModel? src;
          PostingModel? dst;
          PostingModel? fee;
          for (final p in entryPostings) {
            if (p.accountId == SystemControlAccounts.expense) {
              fee ??= p;
              continue;
            }
            if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              src ??= p;
            } else if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              dst ??= p;
            }
          }
          txAmount = dst?.amountCents ?? src?.amountCents ?? 0;
          txCategoryId = await _resolveTransferMirrorCategoryIdInTx(
            feeCategoryId: fee?.categoryId,
          );
          txAccountId = src?.accountId;
          txDestAccountId = dst?.accountId;
          txNote = dst?.note ?? src?.note;
        } else if (isIncome) {
          txType = 'income';
          PostingModel? drAcc;
          PostingModel? crInc;
          for (final p in entryPostings) {
            if (p.accountId == SystemControlAccounts.income &&
                p.direction == PostingDirection.credit) {
              crInc ??= p;
            } else if (p.direction == PostingDirection.debit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              drAcc ??= p;
            }
          }
          txAmount = drAcc?.amountCents ?? crInc?.amountCents ?? 0;
          txCategoryId = crInc?.categoryId ??
              SystemControlAccounts.canonicalDefaultIncomeCategoryId;
          txAccountId = drAcc?.accountId;
          txNote = drAcc?.note ?? crInc?.note;
          final sepIdx = mappedTarget.description.indexOf(' — ');
          if (sepIdx > 0) {
            txPayee = mappedTarget.description.substring(0, sepIdx).trim();
          }
        } else {
          txType = 'expense';
          PostingModel? drExp;
          PostingModel? crAcc;
          for (final p in entryPostings) {
            if (p.accountId == SystemControlAccounts.expense &&
                p.direction == PostingDirection.debit &&
                !DoubleEntryEngine.isExpenseFeePosting(p)) {
              drExp ??= p;
            } else if (p.direction == PostingDirection.credit &&
                !SystemControlAccounts.isSystemControlId(p.accountId)) {
              crAcc ??= p;
            }
          }
          txAmount = drExp?.amountCents ?? crAcc?.amountCents ?? 0;
          txCategoryId = drExp?.categoryId ??
              SystemControlAccounts.canonicalDefaultExpenseCategoryId;
          txAccountId = crAcc?.accountId;
          txNote = drExp?.note ?? crAcc?.note;
          final sepIdx = mappedTarget.description.indexOf(' — ');
          if (sepIdx > 0) {
            txPayee = mappedTarget.description.substring(0, sepIdx).trim();
          }
        }

        if (txAmount > 0 && txAccountId != null) {
          if (txType != 'transfer') {
            await _ensureCategoryExists(
              txCategoryId,
              DoubleEntryEngine.canonicalCategoryNameForSeed(txCategoryId),
              txType,
            );
          }
          await _db.into(_db.financialTransactions).insertOnConflictUpdate(
                FinancialTransactionsCompanion.insert(
                  id: legacyId,
                  categoryId: txCategoryId,
                  amountCents: txAmount.abs(),
                  type: txType,
                  transactionDate: mappedTarget.occurrenceDate,
                  note: Value(txNote?.trim()),
                  payee: Value(txPayee),
                  accountId: Value(txAccountId),
                  destinationAccountId: Value(txDestAccountId),
                  isSuperseded: const Value(false),
                  correctedFromId: const Value(null),
                  correctionReason: const Value(null),
                  createdAt: mappedTarget.createdAt,
                ),
              );
        }
      }
    }

    await _syncCommitmentsForEntryInTx(entryId);
    await V7LedgerHardener.reconcileAllDebtsV7(_db);
    await _syncVaultGoalsInTx();
  }

  Future<int> _verifiedCommitmentSettledCentsInTx(String commitmentId) async {
    final settlements = await (_db.select(_db.commitmentSettlementsTable)
          ..where((tbl) => tbl.commitmentId.equals(commitmentId)))
        .get();
    if (settlements.isEmpty) return 0;

    final entryIds = settlements.map((s) => s.entryId).toSet().toList();
    final entries = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) => tbl.id.isIn(entryIds)))
        .get();
    final activeIds = {
      for (final e in entries)
        if (!e.isVoided) e.id,
    };
    return settlements
        .where((s) => activeIds.contains(s.entryId))
        .fold<int>(0, (sum, s) => sum + s.amountCents);
  }

  Future<void> _syncCommitmentsForEntryInTx(String entryId) async {
    final linkedSettlements = await (_db.select(_db.commitmentSettlementsTable)
          ..where((tbl) => tbl.entryId.equals(entryId)))
        .get();
    final legacyMatchedCommitments = await (_db.select(_db.financialCommitments)
          ..where((tbl) => tbl.settlementEntryId.equals(entryId)))
        .get();

    final touchedCommitmentIds = <String>{
      for (final s in linkedSettlements) s.commitmentId,
      for (final c in legacyMatchedCommitments) c.id,
    };

    for (final commitmentId in touchedCommitmentIds) {
      final commitment = await (_db.select(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .getSingleOrNull();
      if (commitment == null) continue;

      final allSettlements = await (_db.select(_db.commitmentSettlementsTable)
            ..where((tbl) => tbl.commitmentId.equals(commitmentId))
            ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]))
          .get();

      if (allSettlements.isEmpty) {
        await (_db.update(_db.financialCommitments)
              ..where((tbl) => tbl.id.equals(commitmentId)))
            .write(
          const FinancialCommitmentsCompanion(
            isPaid: Value(false),
            settlementEntryId: Value(null),
          ),
        );
        continue;
      }

      final entryRows = await (_db.select(_db.journalEntriesTable)
            ..where(
              (tbl) => tbl.id.isIn(
                allSettlements.map((s) => s.entryId).toSet().toList(),
              ),
            ))
          .get();
      final activeIds = {
        for (final e in entryRows)
          if (!e.isVoided) e.id,
      };
      final activeSettlements =
          allSettlements.where((s) => activeIds.contains(s.entryId)).toList();
      final verifiedTotal = activeSettlements.fold<int>(
        0,
        (sum, s) => sum + s.amountCents,
      );
      final latestActiveEntryId =
          activeSettlements.isEmpty ? null : activeSettlements.first.entryId;

      await (_db.update(_db.financialCommitments)
            ..where((tbl) => tbl.id.equals(commitmentId)))
          .write(
        FinancialCommitmentsCompanion(
          isPaid: Value(verifiedTotal >= commitment.amountCents),
          settlementEntryId: Value(latestActiveEntryId),
        ),
      );
    }
  }

  /// Immutable `:rev:{n}` opening-balance revision chain (never clears `legacySourceTxId`).
  Future<void> _syncOpeningBalanceEntryInTx(
    AccountModel account, {
    String reason = 'Updated opening balance',
  }) async {
    final openTag = 'open:${account.id}';
    final openRevPrefix = '$openTag:rev:%';

    final allHistory = await (_db.select(_db.journalEntriesTable)
          ..where((tbl) =>
              tbl.legacySourceTxId.equals(openTag) |
              tbl.legacySourceTxId.like(openRevPrefix))
          ..orderBy([(tbl) => OrderingTerm.desc(tbl.createdAt)]))
        .get();

    final activeExisting = allHistory.where((e) => !e.isVoided).toList();
    final primaryActive = activeExisting.isEmpty ? null : activeExisting.first;

    if (primaryActive != null) {
      final postings = await (_db.select(_db.postingsTable)
            ..where((tbl) => tbl.entryId.equals(primaryActive.id)))
          .get();
      final currentAccountBal = postings
          .where((p) => p.accountId == account.id)
          .fold<int>(0, (sum, p) {
        final isDebitNormal = account.type == AccountType.asset ||
            account.type == AccountType.expense;
        if (isDebitNormal) {
          return sum +
              (p.direction == 'debit' ? p.amountCents : -p.amountCents);
        }
        return sum + (p.direction == 'credit' ? p.amountCents : -p.amountCents);
      });

      if (currentAccountBal == account.openingBalanceCents &&
          primaryActive.occurrenceDate == account.openingBalanceDate) {
        return;
      }

      // Mark active opening entry voided WITHOUT clearing `legacySourceTxId`.
      for (final active in activeExisting) {
        await (_db.update(_db.journalEntriesTable)
              ..where((tbl) => tbl.id.equals(active.id)))
            .write(
          JournalEntriesTableCompanion(
            isVoided: const Value(true),
            voidReason: Value(reason),
          ),
        );
      }
    }

    if (account.openingBalanceCents == 0) return;

    var maxRev = 0;
    for (final h in allHistory) {
      final tag = h.legacySourceTxId ?? '';
      if (tag == openTag && maxRev < 1) {
        maxRev = 1;
      } else if (tag.startsWith('$openTag:rev:')) {
        final revNum = int.tryParse(tag.substring('$openTag:rev:'.length)) ?? 1;
        if (revNum > maxRev) maxRev = revNum;
      }
    }
    final nextTag = maxRev == 0 ? openTag : '$openTag:rev:${maxRev + 1}';
    final prevEntryId =
        primaryActive?.id ?? (allHistory.isEmpty ? null : allHistory.first.id);

    final entryId = 'entry-open-${_uuid.v4()}';
    final built = DoubleEntryEngine.buildOpeningBalance(
      entryId: entryId,
      account: account,
      legacySourceTxId: nextTag,
      correctedFromEntryId: prevEntryId,
    );
    final entry = built['entry'] as JournalEntryModel;
    final postings = built['postings'] as List<PostingModel>;
    DoubleEntryEngine.validateBalancedEntry(postings);
    await _insertEntryAndPostingsInTx(entry, postings);
  }

  // ==========================================================================
  // Stage 5 — Financial SMS Drafts (Local-Only Staging; Never Auto-Posts)
  // ==========================================================================

  @override
  Future<List<FinanceSmsDraftModel>> getSmsDrafts({
    SmsDraftStatus? status,
  }) async {
    return _db.transaction(() async {
      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      final allRows = await (_db.select(_db.smsDraftsTable)
            ..orderBy([
              (tbl) => OrderingTerm.desc(tbl.receivedAtUtc),
              (tbl) => OrderingTerm.desc(tbl.createdAt),
            ]))
          .get();

      final hasPending = allRows.any(
        (r) =>
            r.status == SmsDraftStatus.needsReview.dbValue ||
            r.status == SmsDraftStatus.unrecognized.dbValue,
      );

      final List<AccountModel> accounts = hasPending
          ? await getAccounts(includeArchived: true, includeSystem: true)
          : const <AccountModel>[];
      final List<TransactionCategoryModel> categories = hasPending
          ? await getCategories(includeArchived: true)
          : const <TransactionCategoryModel>[];

      var estimatedChanged = false;
      final repairedDrafts = <FinanceSmsDraftModel>[];
      final nowUtc = EthiopiaClock.nowUtc();

      for (final row in allRows) {
        final mapped = _mapSmsDraftRow(
          row,
          isDateEstimated: estimatedIds.contains(row.id),
          reviewEdit: reviewEdits[row.id],
        );
        if (mapped.status == SmsDraftStatus.needsReview ||
            mapped.status == SmsDraftStatus.unrecognized) {
          final repaired = FinanceSmsParsers.repairExistingSmsDraft(
            mapped,
            accounts: accounts,
            categories: categories,
            nowUtc: nowUtc,
          );
          if (repaired.changed) {
            await _writeRepairedSmsDraftRowInTx(repaired.draft);
            if (repaired.draft.isDateEstimated) {
              if (estimatedIds.add(repaired.draft.id)) {
                estimatedChanged = true;
              }
            } else {
              if (estimatedIds.remove(repaired.draft.id)) {
                estimatedChanged = true;
              }
            }
          }
          repairedDrafts.add(repaired.draft);
        } else {
          repairedDrafts.add(mapped);
        }
      }

      if (estimatedChanged) {
        await _writeEstimatedDateDraftIds(estimatedIds, now: nowUtc);
      }

      final filtered = status == null
          ? repairedDrafts
          : repairedDrafts
              .where((d) => d.status == status)
              .toList(growable: false);
      final sorted = List<FinanceSmsDraftModel>.from(filtered)
        ..sort((a, b) {
          final recCmp = b.receivedAtUtc.compareTo(a.receivedAtUtc);
          if (recCmp != 0) return recCmp;
          return b.createdAt.compareTo(a.createdAt);
        });
      return List<FinanceSmsDraftModel>.unmodifiable(sorted);
    });
  }

  @override
  Future<SmsImportBatchResult> importSmsDrafts({
    required List<String> rawMessages,
    SmsProvider? providerHint,
    DateTime? receivedAtUtc,
  }) async {
    final isEstimatedTimestamp = receivedAtUtc == null;
    final effectiveReceivedAt =
        (receivedAtUtc ?? EthiopiaClock.nowUtc()).toUtc();
    return _db.transaction(() async {
      final accounts =
          await getAccounts(includeArchived: true, includeSystem: true);
      final categories = await getCategories(includeArchived: true);
      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      var estimatedChanged = false;
      final existingRows = await _db.select(_db.smsDraftsTable).get();
      final knownDrafts = existingRows
          .map(
            (r) => _mapSmsDraftRow(
              r,
              isDateEstimated: estimatedIds.contains(r.id),
              reviewEdit: reviewEdits[r.id],
            ),
          )
          .toList();

      var importedCount = 0;
      var unrecognizedCount = 0;
      var duplicateCount = 0;
      var ignoredCount = 0;
      final importedDrafts = <FinanceSmsDraftModel>[];
      final ignoredReasons = <String>[];

      for (final rawMsg in rawMessages) {
        final outcome = FinanceSmsParsers.parseFinancialSmsMessage(
          rawMsg,
          providerHint: providerHint,
          receivedAtUtc: effectiveReceivedAt,
          isReceivedAtEstimated: isEstimatedTimestamp,
          accounts: accounts,
          categories: categories,
        );
        if (outcome.isIgnoredNonTransactional || outcome.draft == null) {
          ignoredCount++;
          if (outcome.ignoreReason != null &&
              outcome.ignoreReason!.trim().isNotEmpty) {
            ignoredReasons.add(outcome.ignoreReason!.trim());
          }
          continue;
        }

        final candidate = outcome.draft!;
        final dup =
            FinanceSmsParsers.findDuplicateDraft(candidate, knownDrafts);
        if (dup.isDuplicate) {
          if (dup.existingDraft != null &&
              (dup.existingDraft!.status == SmsDraftStatus.needsReview ||
                  dup.existingDraft!.status == SmsDraftStatus.unrecognized)) {
            final repaired = FinanceSmsParsers.repairExistingSmsDraft(
              dup.existingDraft!,
              accounts: accounts,
              categories: categories,
              nowUtc: effectiveReceivedAt,
              upgradeReceivedAtUtc:
                  isEstimatedTimestamp ? null : effectiveReceivedAt,
              upgradeIsDateEstimated: isEstimatedTimestamp,
            );
            if (repaired.changed) {
              await _writeRepairedSmsDraftRowInTx(repaired.draft);
              final idx =
                  knownDrafts.indexWhere((d) => d.id == dup.existingDraft!.id);
              if (idx != -1) {
                knownDrafts[idx] = repaired.draft;
              }
              if (repaired.draft.isDateEstimated) {
                if (estimatedIds.add(repaired.draft.id)) {
                  estimatedChanged = true;
                }
              } else {
                if (estimatedIds.remove(repaired.draft.id)) {
                  estimatedChanged = true;
                }
              }
            }
          }
          duplicateCount++;
          continue;
        }

        await _db.into(_db.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: candidate.id,
                provider: candidate.provider.dbValue,
                fingerprint: candidate.fingerprint,
                transactionReference: Value(candidate.transactionReference),
                receiptUrl: Value(candidate.receiptUrl),
                suggestedType: Value(candidate.suggestedType.dbValue),
                direction: Value(candidate.direction.dbValue),
                principalCents: Value(candidate.principalCents),
                serviceFeeCents: Value(candidate.serviceFeeCents),
                vatCents: Value(candidate.vatCents),
                otherChargesCents: Value(candidate.otherChargesCents),
                totalAmountCents: Value(candidate.totalAmountCents),
                hasAmountMismatch: Value(candidate.hasAmountMismatch),
                currencyCode: Value(candidate.currencyCode),
                accountHint: Value(candidate.accountHint),
                counterpartyName: Value(candidate.counterpartyName),
                counterpartyHint: Value(candidate.counterpartyHint),
                reportedBalanceCents: Value(candidate.reportedBalanceCents),
                transactionTimestampUtc:
                    Value(candidate.transactionTimestampUtc),
                transactionDateIso: Value(candidate.transactionDateIso),
                receivedAtUtc: candidate.receivedAtUtc,
                confidence: Value(candidate.confidence.dbValue),
                status: Value(candidate.status.dbValue),
                isNonLedgerNotice: Value(candidate.isNonLedgerNotice),
                parseNotes: Value(candidate.parseNotes),
                suggestedAccountId: Value(candidate.suggestedAccountId),
                suggestedCategoryId: Value(candidate.suggestedCategoryId),
                approvedEntryId: Value(candidate.approvedEntryId),
                rawSmsText: candidate.rawSmsText,
                createdAt: candidate.createdAt,
                updatedAt: candidate.updatedAt,
              ),
            );
        if (candidate.isDateEstimated && estimatedIds.add(candidate.id)) {
          estimatedChanged = true;
        }
        knownDrafts.add(candidate);
        importedDrafts.add(candidate);
        if (candidate.status == SmsDraftStatus.unrecognized) {
          unrecognizedCount++;
        } else {
          importedCount++;
        }
      }

      if (estimatedChanged) {
        await _writeEstimatedDateDraftIds(
          estimatedIds,
          now: effectiveReceivedAt,
        );
      }

      return SmsImportBatchResult(
        importedCount: importedCount,
        unrecognizedCount: unrecognizedCount,
        duplicateCount: duplicateCount,
        ignoredCount: ignoredCount,
        importedDrafts: List<FinanceSmsDraftModel>.unmodifiable(importedDrafts),
        ignoredReasons: List<String>.unmodifiable(ignoredReasons),
      );
    });
  }

  @override
  Future<FinanceSmsDraftModel> updateSmsDraftReview({
    required String draftId,
    SmsSuggestedTransactionType? suggestedType,
    SmsApprovalClassification? reviewedClassification,
    bool clearReviewedClassification = false,
    String? reviewedPartyId,
    bool clearReviewedPartyId = false,
    String? reviewedDueDate,
    bool clearReviewedDueDate = false,
    String? reviewedDebtId,
    bool clearReviewedDebtId = false,
    String? reviewedDebtAllocationStrategy,
    bool clearReviewedDebtAllocationStrategy = false,
    List<SmsDebtAllocationModel>? reviewedManualDebtAllocations,
    bool clearReviewedManualDebtAllocations = false,
    String? suggestedAccountId,
    bool clearSuggestedAccountId = false,
    String? suggestedCategoryId,
    bool clearSuggestedCategoryId = false,
    String? reviewedDestinationAccountId,
    bool clearReviewedDestinationAccountId = false,
    String? reviewedFeeCategoryId,
    bool clearReviewedFeeCategoryId = false,
    String? reviewedOccurrenceDateIso,
    bool clearReviewedOccurrenceDateIso = false,
    String? reviewedDescription,
    bool clearReviewedDescription = false,
    String? reviewedPayee,
    bool clearReviewedPayee = false,
    int? reviewedPrincipalCents,
    bool clearReviewedPrincipalCents = false,
    int? reviewedFeeCents,
    bool clearReviewedFeeCents = false,
    List<SmsSplitAllocationModel>? reviewedSplitAllocations,
    bool clearReviewedSplitAllocations = false,
    String? parseNotes,
  }) async {
    if (reviewedPrincipalCents != null && reviewedPrincipalCents <= 0) {
      throw DoubleEntryValidationError(
        'Draft principal amount must be greater than zero ETB.',
      );
    }
    if (reviewedFeeCents != null && reviewedFeeCents < 0) {
      throw DoubleEntryValidationError(
        'Transfer fee cannot be negative.',
      );
    }
    if (!clearReviewedDueDate &&
        reviewedDueDate != null &&
        reviewedDueDate.trim().isNotEmpty &&
        CalendarDate.tryParse(reviewedDueDate.trim()) == null) {
      throw DoubleEntryValidationError('Due date must be YYYY-MM-DD.');
    }
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final existing = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingleOrNull();
      if (existing == null) {
        throw DoubleEntryValidationError('SMS draft "$draftId" not found.');
      }
      if (existing.status == SmsDraftStatus.approved.dbValue) {
        throw DoubleEntryValidationError(
          'Approved SMS drafts cannot be modified.',
        );
      }

      final resolvedTableSuggestedType = suggestedType ??
          (!clearReviewedClassification &&
                  reviewedClassification != null &&
                  reviewedClassification != SmsApprovalClassification.unknown
              ? reviewedClassification.baseSuggestedType
              : null);

      await (_db.update(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .write(
        SmsDraftsTableCompanion(
          suggestedType: resolvedTableSuggestedType != null
              ? Value(resolvedTableSuggestedType.dbValue)
              : const Value.absent(),
          suggestedAccountId: clearSuggestedAccountId
              ? const Value(null)
              : (suggestedAccountId != null
                  ? Value(suggestedAccountId)
                  : const Value.absent()),
          suggestedCategoryId: clearSuggestedCategoryId
              ? const Value(null)
              : (suggestedCategoryId != null
                  ? Value(suggestedCategoryId)
                  : const Value.absent()),
          parseNotes:
              parseNotes != null ? Value(parseNotes) : const Value.absent(),
          updatedAt: Value(nowUtc),
        ),
      );

      final reviewEdits = await _readDraftReviewEdits();
      final nextEdit = Map<String, String>.from(
        reviewEdits[draftId] ?? const <String, String>{},
      );
      var editsChanged = false;
      void applyField(String key, String? value, bool clear) {
        if (clear) {
          if (nextEdit.remove(key) != null) editsChanged = true;
        } else if (value != null) {
          final trimmed = value.trim();
          if (trimmed.isEmpty) {
            if (nextEdit.remove(key) != null) editsChanged = true;
          } else if (nextEdit[key] != trimmed) {
            nextEdit[key] = trimmed;
            editsChanged = true;
          }
        }
      }

      applyField(
        'reviewedClassification',
        reviewedClassification == SmsApprovalClassification.unknown
            ? null
            : reviewedClassification?.dbValue,
        clearReviewedClassification ||
            reviewedClassification == SmsApprovalClassification.unknown,
      );
      applyField(
        'reviewedPartyId',
        reviewedPartyId,
        clearReviewedPartyId,
      );
      applyField(
        'reviewedDueDate',
        reviewedDueDate,
        clearReviewedDueDate,
      );
      applyField(
        'reviewedDebtId',
        reviewedDebtId,
        clearReviewedDebtId,
      );
      applyField(
        'debtAllocationStrategy',
        reviewedDebtAllocationStrategy,
        clearReviewedDebtAllocationStrategy,
      );
      if (clearReviewedManualDebtAllocations) {
        if (nextEdit.remove('manualDebtAllocationsJson') != null) {
          editsChanged = true;
        }
      } else if (reviewedManualDebtAllocations != null) {
        if (reviewedManualDebtAllocations.isEmpty) {
          if (nextEdit.remove('manualDebtAllocationsJson') != null) {
            editsChanged = true;
          }
        } else {
          final encoded = SmsDebtAllocationModel.encodeListJson(
            reviewedManualDebtAllocations,
          );
          if (nextEdit['manualDebtAllocationsJson'] != encoded) {
            nextEdit['manualDebtAllocationsJson'] = encoded;
            editsChanged = true;
          }
        }
      }
      applyField(
        'destinationAccountId',
        reviewedDestinationAccountId,
        clearReviewedDestinationAccountId,
      );
      applyField(
        'feeCategoryId',
        reviewedFeeCategoryId,
        clearReviewedFeeCategoryId,
      );
      applyField(
        'occurrenceDateIso',
        reviewedOccurrenceDateIso,
        clearReviewedOccurrenceDateIso,
      );
      applyField(
        'description',
        reviewedDescription,
        clearReviewedDescription,
      );
      applyField(
        'payee',
        reviewedPayee,
        clearReviewedPayee,
      );
      applyField(
        'reviewedPrincipalCents',
        reviewedPrincipalCents?.toString(),
        clearReviewedPrincipalCents,
      );
      applyField(
        'reviewedFeeCents',
        reviewedFeeCents?.toString(),
        clearReviewedFeeCents,
      );
      if (clearReviewedSplitAllocations) {
        if (nextEdit.remove('splitAllocationsJson') != null) {
          editsChanged = true;
        }
      } else if (reviewedSplitAllocations != null) {
        if (reviewedSplitAllocations.isEmpty) {
          if (nextEdit.remove('splitAllocationsJson') != null) {
            editsChanged = true;
          }
        } else {
          final encoded =
              SmsSplitAllocationModel.encodeListJson(reviewedSplitAllocations);
          if (nextEdit['splitAllocationsJson'] != encoded) {
            nextEdit['splitAllocationsJson'] = encoded;
            editsChanged = true;
          }
        }
      }

      final userModifiedDraftField = suggestedType != null ||
          suggestedAccountId != null ||
          clearSuggestedAccountId ||
          suggestedCategoryId != null ||
          clearSuggestedCategoryId;
      if (userModifiedDraftField && nextEdit['userEdited'] != 'true') {
        nextEdit['userEdited'] = 'true';
        editsChanged = true;
      }
      if ((suggestedAccountId != null || clearSuggestedAccountId) &&
          nextEdit['userEditedAccount'] != 'true') {
        nextEdit['userEditedAccount'] = 'true';
        editsChanged = true;
      }

      if (editsChanged) {
        if (nextEdit.isEmpty) {
          reviewEdits.remove(draftId);
        } else {
          reviewEdits[draftId] = nextEdit;
        }
        await _writeDraftReviewEdits(reviewEdits, now: nowUtc);
      }

      final estimatedIds = await _readEstimatedDateDraftIds();
      final updated = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingle();
      return _mapSmsDraftRow(
        updated,
        isDateEstimated: estimatedIds.contains(updated.id),
        reviewEdit: reviewEdits[updated.id],
      );
    });
  }

  @override
  Future<FinanceSmsDraftModel> dismissSmsDraft(String draftId) async {
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final existing = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingleOrNull();
      if (existing == null) {
        throw DoubleEntryValidationError('SMS draft "$draftId" not found.');
      }
      if (existing.status == SmsDraftStatus.approved.dbValue) {
        throw DoubleEntryValidationError(
          'Approved SMS drafts cannot be dismissed.',
        );
      }

      await (_db.update(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .write(
        SmsDraftsTableCompanion(
          status: Value(SmsDraftStatus.dismissed.dbValue),
          updatedAt: Value(nowUtc),
        ),
      );

      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      final updated = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingle();
      return _mapSmsDraftRow(
        updated,
        isDateEstimated: estimatedIds.contains(updated.id),
        reviewEdit: reviewEdits[updated.id],
      );
    });
  }

  @override
  Future<FinanceSmsDraftModel> restoreSmsDraft(String draftId) async {
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final existing = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingleOrNull();
      if (existing == null) {
        throw DoubleEntryValidationError('SMS draft "$draftId" not found.');
      }
      if (existing.status == SmsDraftStatus.approved.dbValue) {
        throw DoubleEntryValidationError(
          'Approved SMS drafts cannot be restored to review.',
        );
      }
      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      if (existing.status != SmsDraftStatus.dismissed.dbValue) {
        return _mapSmsDraftRow(
          existing,
          isDateEstimated: estimatedIds.contains(existing.id),
          reviewEdit: reviewEdits[existing.id],
        );
      }

      final restoredStatus = (existing.isNonLedgerNotice ||
              SmsParseConfidence.fromDbValue(existing.confidence) ==
                  SmsParseConfidence.unrecognized ||
              existing.principalCents <= 0)
          ? SmsDraftStatus.unrecognized
          : SmsDraftStatus.needsReview;

      await (_db.update(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .write(
        SmsDraftsTableCompanion(
          status: Value(restoredStatus.dbValue),
          updatedAt: Value(nowUtc),
        ),
      );

      final updated = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingle();
      return _mapSmsDraftRow(
        updated,
        isDateEstimated: estimatedIds.contains(updated.id),
        reviewEdit: reviewEdits[updated.id],
      );
    });
  }

  @override
  Future<List<FinanceSmsDraftModel>> dismissSmsDrafts(
    List<String> draftIds,
  ) async {
    final uniqueIds = <String>[];
    for (final raw in draftIds) {
      final id = raw.trim();
      if (id.isNotEmpty && !uniqueIds.contains(id)) uniqueIds.add(id);
    }
    if (uniqueIds.isEmpty) {
      throw DoubleEntryValidationError('No SMS draft IDs provided to dismiss.');
    }
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final rows = <SmsDraftsTableData>[];
      for (final id in uniqueIds) {
        final existing = await (_db.select(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(id)))
            .getSingleOrNull();
        if (existing == null) {
          throw DoubleEntryValidationError('SMS draft "$id" not found.');
        }
        if (existing.status == SmsDraftStatus.approved.dbValue) {
          throw DoubleEntryValidationError(
            'Approved SMS drafts cannot be dismissed.',
          );
        }
        rows.add(existing);
      }

      for (final id in uniqueIds) {
        await (_db.update(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(id)))
            .write(
          SmsDraftsTableCompanion(
            status: Value(SmsDraftStatus.dismissed.dbValue),
            updatedAt: Value(nowUtc),
          ),
        );
      }

      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      final updatedList = <FinanceSmsDraftModel>[];
      for (final id in uniqueIds) {
        final updated = await (_db.select(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(id)))
            .getSingle();
        updatedList.add(
          _mapSmsDraftRow(
            updated,
            isDateEstimated: estimatedIds.contains(updated.id),
            reviewEdit: reviewEdits[updated.id],
          ),
        );
      }
      return updatedList;
    });
  }

  @override
  Future<List<FinanceSmsDraftModel>> restoreSmsDrafts(
    List<String> draftIds,
  ) async {
    final uniqueIds = <String>[];
    for (final raw in draftIds) {
      final id = raw.trim();
      if (id.isNotEmpty && !uniqueIds.contains(id)) uniqueIds.add(id);
    }
    if (uniqueIds.isEmpty) {
      throw DoubleEntryValidationError('No SMS draft IDs provided to restore.');
    }
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final existingRows = <SmsDraftsTableData>[];
      for (final id in uniqueIds) {
        final existing = await (_db.select(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(id)))
            .getSingleOrNull();
        if (existing == null) {
          throw DoubleEntryValidationError('SMS draft "$id" not found.');
        }
        if (existing.status == SmsDraftStatus.approved.dbValue) {
          throw DoubleEntryValidationError(
            'Approved SMS drafts cannot be restored to review.',
          );
        }
        existingRows.add(existing);
      }

      for (final existing in existingRows) {
        if (existing.status != SmsDraftStatus.dismissed.dbValue) continue;
        final restoredStatus = (existing.isNonLedgerNotice ||
                SmsParseConfidence.fromDbValue(existing.confidence) ==
                    SmsParseConfidence.unrecognized ||
                existing.principalCents <= 0)
            ? SmsDraftStatus.unrecognized
            : SmsDraftStatus.needsReview;
        await (_db.update(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(existing.id)))
            .write(
          SmsDraftsTableCompanion(
            status: Value(restoredStatus.dbValue),
            updatedAt: Value(nowUtc),
          ),
        );
      }

      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      final updatedList = <FinanceSmsDraftModel>[];
      for (final id in uniqueIds) {
        final updated = await (_db.select(_db.smsDraftsTable)
              ..where((tbl) => tbl.id.equals(id)))
            .getSingle();
        updatedList.add(
          _mapSmsDraftRow(
            updated,
            isDateEstimated: estimatedIds.contains(updated.id),
            reviewEdit: reviewEdits[updated.id],
          ),
        );
      }
      return updatedList;
    });
  }

  @override
  Future<({FinanceSmsDraftModel draft, JournalEntryModel entry})>
      approveSmsDraft({
    required String draftId,
    required SmsSuggestedTransactionType finalType,
    SmsApprovalClassification? finalClassification,
    required String accountId,
    String? destinationAccountId,
    String? partyId,
    String? dueDate,
    String? debtId,
    DebtAllocationStrategy? debtAllocationStrategy,
    List<ManualDebtAllocationInput>? manualDebtAllocations,
    String? categoryId,
    String? feeCategoryId,
    required CalendarDate occurrenceDate,
    CalendarDate? movementDate,
    required String description,
    String? payee,
    int? principalCentsOverride,
    int? feeCentsOverride,
    List<SmsSplitAllocationModel>? splitAllocations,
  }) async {
    final nowUtc = EthiopiaClock.nowUtc();
    return _db.transaction(() async {
      final existingRow = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingleOrNull();
      if (existingRow == null) {
        throw DoubleEntryValidationError('SMS draft "$draftId" not found.');
      }
      final estimatedIds = await _readEstimatedDateDraftIds();
      final reviewEdits = await _readDraftReviewEdits();
      final draft = _mapSmsDraftRow(
        existingRow,
        isDateEstimated: estimatedIds.contains(existingRow.id),
        reviewEdit: reviewEdits[existingRow.id],
      );

      final effectiveClassification = finalClassification ??
          SmsApprovalClassification.fromSuggestedType(finalType);
      final effectiveBaseType = effectiveClassification.baseSuggestedType !=
              SmsSuggestedTransactionType.unknown
          ? effectiveClassification.baseSuggestedType
          : finalType;

      final effectivePrincipalCents =
          principalCentsOverride ?? draft.effectivePrincipalCents;
      final feesCents =
          effectiveClassification == SmsApprovalClassification.income
              ? 0
              : (feeCentsOverride ?? draft.effectiveFeeCents);
      if (effectivePrincipalCents <= 0) {
        throw DoubleEntryValidationError(
          'Draft principal amount must be greater than zero ETB.',
        );
      }
      if (feesCents < 0) {
        throw DoubleEntryValidationError(
          'Transfer fee cannot be negative.',
        );
      }

      final hasSplitAllocations =
          splitAllocations != null && splitAllocations.isNotEmpty;
      final isSettlement = effectiveClassification.isSettlementClassification;
      final cleanPartyForSettlement = partyId?.trim() ?? '';
      final cleanDebtForSettlement = debtId?.trim() ?? '';
      final hasManualDebtAllocs =
          manualDebtAllocations != null && manualDebtAllocations.isNotEmpty;
      final useMultiLoanSettlement = isSettlement &&
          (debtAllocationStrategy != null ||
              hasManualDebtAllocs ||
              (cleanDebtForSettlement.isEmpty &&
                  cleanPartyForSettlement.isNotEmpty));
      final allPartiesForValidation =
          (effectiveClassification.isNewDebtClassification ||
                  useMultiLoanSettlement)
              ? await getParties(includeArchived: true)
              : null;
      final allDebtsForValidation = isSettlement ? await getDebts() : null;
      final allAccountsForValidation = isSettlement
          ? await getAccounts(includeArchived: true, includeSystem: true)
          : null;
      final allEntriesForValidation =
          isSettlement ? await getJournalEntries() : null;
      final allPostingsForValidation =
          isSettlement ? await getPostings() : null;

      final validationError = FinanceSmsParsers.validateDraftApproval(
        draft: draft,
        finalType: effectiveBaseType,
        finalClassification: effectiveClassification,
        accountId: accountId,
        destinationAccountId: destinationAccountId,
        partyId: partyId,
        parties: allPartiesForValidation,
        dueDate: dueDate,
        debtId: debtId,
        debts: allDebtsForValidation,
        accounts: allAccountsForValidation,
        entries: allEntriesForValidation,
        postings: allPostingsForValidation,
        hasSplitAllocations: hasSplitAllocations,
        hasMultiLoanAllocation: useMultiLoanSettlement,
        principalCentsOverride: principalCentsOverride,
        feeCentsOverride: feeCentsOverride,
      );
      if (validationError != null) {
        throw DoubleEntryValidationError(validationError);
      }

      final allDraftRows = await _db.select(_db.smsDraftsTable).get();
      final allDrafts = allDraftRows
          .map(
            (r) => _mapSmsDraftRow(
              r,
              isDateEstimated: estimatedIds.contains(r.id),
              reviewEdit: reviewEdits[r.id],
            ),
          )
          .toList(growable: false);
      final hasApprovedTransferCandidate =
          !effectiveClassification.isDebtClassification &&
              allDrafts.any(
                (other) =>
                    other.id != draft.id &&
                    other.status == SmsDraftStatus.approved &&
                    other.suggestedType ==
                        SmsSuggestedTransactionType.transfer &&
                    other.allApprovedEntryIds.isNotEmpty,
              );
      if (hasApprovedTransferCandidate) {
        final allAccounts =
            await getAccounts(includeArchived: true, includeSystem: true);
        final allEntries = await getJournalEntries();
        final allPostings = await getPostings();
        final matchedApproved =
            FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
          draft: draft.copyWith(
            reviewedClassification: effectiveClassification,
            reviewedPrincipalCents: effectivePrincipalCents,
            reviewedFeeCents: feesCents,
          ),
          allDrafts: allDrafts,
          accounts: allAccounts,
          entries: allEntries,
          postings: allPostings,
          selectedAccountId: accountId,
        );
        if (matchedApproved != null) {
          throw DoubleEntryValidationError(
            'This SMS alert is already represented by approved ${matchedApproved.approvedDraft.provider.displayName} transfer (${matchedApproved.approvedEntryId}). Ignore it instead of posting a duplicate transaction.',
          );
        }
      }

      await V6LedgerMigrator.ensureSystemControlAccounts(_db);

      final entryId = 'entry-sms-${_uuid.v4()}';
      final txId = 'tx-$entryId';
      final effectiveFeeCategoryId = feesCents > 0
          ? ((feeCategoryId != null && feeCategoryId.trim().isNotEmpty)
              ? feeCategoryId.trim()
              : SystemControlAccounts.feeCategoryId)
          : null;
      final noteDraft = draft.copyWith(
        reviewedPrincipalCents: effectivePrincipalCents,
        reviewedFeeCents: feesCents,
      );

      final cleanDesc = description.trim().isEmpty
          ? FinanceSmsParsers.buildDefaultDraftDescription(draft)
          : description.trim();
      final rawPayee = (payee != null && payee.trim().isNotEmpty)
          ? payee.trim()
          : (effectiveBaseType != SmsSuggestedTransactionType.transfer &&
                  !effectiveClassification.isDebtClassification
              ? draft.counterpartyName?.trim()
              : null);
      final cleanPayee =
          (rawPayee != null && rawPayee.isNotEmpty) ? rawPayee : null;
      final formattedDesc = _formatDescription(cleanDesc, payee: cleanPayee);

      late final JournalEntryModel entry;
      final createdEntries = <JournalEntryModel>[];
      String? persistedCategoryId;

      if (hasSplitAllocations &&
          effectiveClassification != SmsApprovalClassification.expense) {
        throw DoubleEntryValidationError(
          'Split allocations are only supported for expense SMS drafts.',
        );
      }

      if (effectiveClassification == SmsApprovalClassification.transfer) {
        final destId = destinationAccountId!.trim();
        await _assertTransferEtbAccountsInTx([accountId, destId]);
        final mirrorCategoryId = await _resolveTransferMirrorCategoryIdInTx(
          feeCategoryId: effectiveFeeCategoryId,
        );
        final built = DoubleEntryEngine.buildTransfer(
          entryId: entryId,
          fromAssetAccountId: accountId,
          toAssetAccountId: destId,
          amountCents: effectivePrincipalCents,
          date: occurrenceDate.toIsoString(),
          movementDate: movementDate?.toIsoString(),
          description: cleanDesc,
          transferFeeCents: feesCents,
          feeExpenseAccountId:
              feesCents > 0 ? SystemControlAccounts.expense : null,
          feeCategoryId: effectiveFeeCategoryId,
        );
        entry = (built['entry'] as JournalEntryModel)
            .copyWith(legacySourceTxId: txId);
        final rawPostings = built['postings'] as List<PostingModel>;
        final postings = feesCents > 0
            ? rawPostings
                .map(
                  (p) => DoubleEntryEngine.isExpenseFeePosting(p)
                      ? p.copyWith(
                          note: FinanceSmsParsers.formatFeeBreakdownNote(
                            noteDraft,
                            p.note ?? 'Transfer service fee',
                          ),
                        )
                      : p,
                )
                .toList(growable: false)
            : rawPostings;
        DoubleEntryEngine.validateBalancedEntry(postings);
        await _insertEntryAndPostingsInTx(entry, postings);
        createdEntries.add(entry);
        await _db.into(_db.financialTransactions).insertOnConflictUpdate(
              FinancialTransactionsCompanion.insert(
                id: txId,
                categoryId: mirrorCategoryId,
                amountCents: effectivePrincipalCents,
                type: 'transfer',
                transactionDate: occurrenceDate.toIsoString(),
                accountId: Value(accountId),
                destinationAccountId: Value(destId),
                isSuperseded: const Value(false),
                createdAt: entry.createdAt,
              ),
            );
      } else if (effectiveClassification == SmsApprovalClassification.lend) {
        await _assertSpendableEtbAccountsInTx(
          [accountId],
          roleLabel: 'Lend from account',
        );
        if (!DoubleEntryEngine.isEtb(draft.currencyCode)) {
          throw DoubleEntryValidationError(
            'First-release Daywell Finance only approves ETB SMS drafts.',
          );
        }
        final cleanPartyId = partyId!.trim();
        final partyRow = await (_db.select(_db.partiesTable)
              ..where((tbl) => tbl.id.equals(cleanPartyId)))
            .getSingleOrNull();
        if (partyRow == null) {
          throw DoubleEntryValidationError('Selected person was not found.');
        }
        if (partyRow.isArchived) {
          throw DoubleEntryValidationError(
            'Cannot lend to archived person "${partyRow.name}".',
          );
        }
        if (effectiveFeeCategoryId != null) {
          await _ensureCategoryExists(
            effectiveFeeCategoryId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(
              effectiveFeeCategoryId,
            ),
            'expense',
          );
        }
        final cleanDueDate = dueDate?.trim();
        final validDueDate = (cleanDueDate != null && cleanDueDate.isNotEmpty)
            ? CalendarDate.parse(cleanDueDate).toIsoString()
            : null;
        final feeNoteText = feesCents > 0
            ? FinanceSmsParsers.formatFeeBreakdownNote(
                noteDraft,
                'Bank / transaction fee',
              )
            : null;
        final cleanSmsRef = draft.transactionReference?.trim();
        final smsProvenanceNote =
            (cleanSmsRef != null && cleanSmsRef.isNotEmpty)
                ? 'SMS Ref: $cleanSmsRef'
                : null;
        final debtId = 'debt-sms-${_uuid.v4()}';
        final built = DoubleEntryEngine.buildLendMoney(
          entryId: entryId,
          debtId: debtId,
          partyId: cleanPartyId,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: accountId,
          amountCents: effectivePrincipalCents,
          feeCents: feesCents,
          feeExpenseAccountId:
              feesCents > 0 ? SystemControlAccounts.expense : null,
          feeCategoryId: effectiveFeeCategoryId,
          feeNote: feeNoteText,
          date: occurrenceDate.toIsoString(),
          movementDate: movementDate?.toIsoString(),
          dueDate: validDueDate,
          description: cleanDesc,
          note: smsProvenanceNote,
          notes: smsProvenanceNote,
          sourceType: 'sms_lend',
          sourceRef: draft.id,
          currencyCode: 'ETB',
        );
        entry = built['entry'] as JournalEntryModel;
        final postings = built['postings'] as List<PostingModel>;
        final debt = built['debt'] as DebtModel;
        DoubleEntryEngine.validateBalancedEntry(postings);
        await _insertEntryAndPostingsInTx(entry, postings);
        await _db.into(_db.debtsTable).insert(
              DebtsTableCompanion.insert(
                id: debt.id,
                originEntryId: debt.originEntryId,
                partyId: Value(debt.partyId),
                debtType: debt.debtType.name,
                principalCents: debt.principalCents,
                outstandingCents: debt.outstandingCents,
                dueDate: Value(debt.dueDate),
                description: Value(debt.description),
                sourceType: Value(debt.sourceType),
                sourceRef: Value(debt.sourceRef),
                notes: Value(debt.notes),
                currencyCode: Value(debt.currencyCode),
                status: Value(debt.status.dbValue),
                writeOffEntryId: Value(debt.writeOffEntryId),
                createdAt: debt.createdAt,
                updatedAt: Value(debt.updatedAt ?? debt.createdAt),
              ),
            );
        createdEntries.add(entry);
      } else if (effectiveClassification == SmsApprovalClassification.borrow) {
        await _assertSpendableEtbAccountsInTx(
          [accountId],
          roleLabel: 'Deposit account',
        );
        if (!DoubleEntryEngine.isEtb(draft.currencyCode)) {
          throw DoubleEntryValidationError(
            'First-release Daywell Finance only approves ETB SMS drafts.',
          );
        }
        final cleanPartyId = partyId!.trim();
        final partyRow = await (_db.select(_db.partiesTable)
              ..where((tbl) => tbl.id.equals(cleanPartyId)))
            .getSingleOrNull();
        if (partyRow == null) {
          throw DoubleEntryValidationError('Selected person was not found.');
        }
        if (partyRow.isArchived) {
          throw DoubleEntryValidationError(
            'Cannot borrow from archived person "${partyRow.name}".',
          );
        }
        if (effectiveFeeCategoryId != null) {
          await _ensureCategoryExists(
            effectiveFeeCategoryId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(
              effectiveFeeCategoryId,
            ),
            'expense',
          );
        }
        final cleanDueDate = dueDate?.trim();
        final validDueDate = (cleanDueDate != null && cleanDueDate.isNotEmpty)
            ? CalendarDate.parse(cleanDueDate).toIsoString()
            : null;
        final feeNoteText = feesCents > 0
            ? FinanceSmsParsers.formatFeeBreakdownNote(
                noteDraft,
                'Bank / transaction fee',
              )
            : null;
        final cleanSmsRef = draft.transactionReference?.trim();
        final smsProvenanceNote =
            (cleanSmsRef != null && cleanSmsRef.isNotEmpty)
                ? 'SMS Ref: $cleanSmsRef'
                : null;
        final debtId = 'debt-sms-${_uuid.v4()}';
        final built = DoubleEntryEngine.buildBorrowMoney(
          entryId: entryId,
          debtId: debtId,
          partyId: cleanPartyId,
          destAssetAccountId: accountId,
          payableAccountId: SystemControlAccounts.payable,
          amountCents: effectivePrincipalCents,
          feeCents: feesCents,
          feeExpenseAccountId:
              feesCents > 0 ? SystemControlAccounts.expense : null,
          feeCategoryId: effectiveFeeCategoryId,
          feeNote: feeNoteText,
          date: occurrenceDate.toIsoString(),
          movementDate: movementDate?.toIsoString(),
          dueDate: validDueDate,
          description: cleanDesc,
          note: smsProvenanceNote,
          notes: smsProvenanceNote,
          sourceType: 'sms_borrow',
          sourceRef: draft.id,
          currencyCode: 'ETB',
        );
        entry = built['entry'] as JournalEntryModel;
        final postings = built['postings'] as List<PostingModel>;
        final debt = built['debt'] as DebtModel;
        DoubleEntryEngine.validateBalancedEntry(postings);
        await _insertEntryAndPostingsInTx(entry, postings);
        await _db.into(_db.debtsTable).insert(
              DebtsTableCompanion.insert(
                id: debt.id,
                originEntryId: debt.originEntryId,
                partyId: Value(debt.partyId),
                debtType: debt.debtType.name,
                principalCents: debt.principalCents,
                outstandingCents: debt.outstandingCents,
                dueDate: Value(debt.dueDate),
                description: Value(debt.description),
                sourceType: Value(debt.sourceType),
                sourceRef: Value(debt.sourceRef),
                notes: Value(debt.notes),
                currencyCode: Value(debt.currencyCode),
                status: Value(debt.status.dbValue),
                writeOffEntryId: Value(debt.writeOffEntryId),
                createdAt: debt.createdAt,
                updatedAt: Value(debt.updatedAt ?? debt.createdAt),
              ),
            );
        createdEntries.add(entry);
      } else if (effectiveClassification ==
              SmsApprovalClassification.repayDebt ||
          effectiveClassification ==
              SmsApprovalClassification.collectRepayment) {
        final isRepay =
            effectiveClassification == SmsApprovalClassification.repayDebt;
        await _assertSpendableEtbAccountsInTx(
          [accountId],
          roleLabel: isRepay ? 'Paid account' : 'Deposit account',
        );
        if (!DoubleEntryEngine.isEtb(draft.currencyCode)) {
          throw DoubleEntryValidationError(
            'First-release Daywell Finance only approves ETB SMS drafts.',
          );
        }
        final expectedType = isRepay ? DebtType.payable : DebtType.receivable;
        if (effectiveFeeCategoryId != null) {
          await _ensureCategoryExists(
            effectiveFeeCategoryId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(
              effectiveFeeCategoryId,
            ),
            'expense',
          );
        }
        final feeNoteText = feesCents > 0
            ? FinanceSmsParsers.formatFeeBreakdownNote(
                noteDraft,
                'Bank / transaction fee',
              )
            : null;
        if (useMultiLoanSettlement) {
          final partyRow = await (_db.select(_db.partiesTable)
                ..where((tbl) => tbl.id.equals(cleanPartyForSettlement)))
              .getSingleOrNull();
          if (partyRow == null) {
            throw DoubleEntryValidationError('Selected person was not found.');
          }
          final effectiveStrategy = hasManualDebtAllocs
              ? DebtAllocationStrategy.manual
              : (debtAllocationStrategy ?? DebtAllocationStrategy.oldestFirst);
          final multiResult = await _persistMultiDebtSettlementInTx(
            settlementEntryId: entryId,
            partyId: cleanPartyForSettlement,
            debtType: expectedType,
            settlementAssetAccountId: accountId,
            repaymentPrincipalCents: effectivePrincipalCents,
            strategy: effectiveStrategy,
            manualAllocations: manualDebtAllocations,
            feeCents: feesCents,
            feeAccountId: feesCents > 0 ? SystemControlAccounts.expense : null,
            feeCategoryId: effectiveFeeCategoryId,
            feeNote: feeNoteText,
            settlementDate: occurrenceDate.toIsoString(),
            movementDate: movementDate,
            description: cleanDesc,
          );
          entry = multiResult.entry;
          createdEntries.add(entry);
        } else {
          final cleanDebtId = debtId?.trim() ?? '';
          final debtRow = await (_db.select(_db.debtsTable)
                ..where((tbl) => tbl.id.equals(cleanDebtId)))
              .getSingleOrNull();
          if (debtRow == null) {
            throw DoubleEntryValidationError(
                'Selected debt record was not found.');
          }
          final liveDebt = _mapDebtRow(debtRow);
          await _assertEtbDebtInTx(debtRow.id, debtOverride: liveDebt);
          await V7LedgerHardener.reconcileAllDebtsV7(_db);
          final reconciledRow = await (_db.select(_db.debtsTable)
                ..where((tbl) => tbl.id.equals(cleanDebtId)))
              .getSingle();
          final reconciledDebt = _mapDebtRow(reconciledRow);
          if (reconciledDebt.debtType != expectedType) {
            throw DoubleEntryValidationError(
              isRepay
                  ? 'Pay back debt can only settle an active payable (money you owe).'
                  : 'Collect repayment can only settle an active receivable (money owed to you).',
            );
          }
          if (reconciledDebt.status != DebtStatus.active ||
              reconciledDebt.outstandingCents <= 0) {
            throw DoubleEntryValidationError(
              'Cannot settle debt in status "${reconciledDebt.status.name}".',
            );
          }
          if (effectivePrincipalCents > reconciledDebt.outstandingCents) {
            throw DoubleEntryValidationError(
              'Over-allocation rejected: $effectivePrincipalCents exceeds '
              'outstanding ${reconciledDebt.outstandingCents}.',
            );
          }
          final built = DoubleEntryEngine.buildDebtSettlement(
            settlementEntryId: entryId,
            debt: reconciledDebt,
            settlementAssetAccountId: accountId,
            debtAccountId: isRepay
                ? SystemControlAccounts.payable
                : SystemControlAccounts.receivable,
            allocatedPrincipalCents: effectivePrincipalCents,
            feeCents: feesCents,
            feeAccountId: feesCents > 0 ? SystemControlAccounts.expense : null,
            feeCategoryId: effectiveFeeCategoryId,
            feeNote: feeNoteText,
            settlementDate: occurrenceDate.toIsoString(),
            description: cleanDesc,
          );
          entry = built['entry'] as JournalEntryModel;
          final rawPostings = built['postings'] as List<PostingModel>;
          final postings = movementDate != null
              ? rawPostings
                  .map(
                    (p) => (!SystemControlAccounts.isSystemControlId(
                              p.accountId,
                            ) ||
                            DoubleEntryEngine.isExpenseFeePosting(p))
                        ? p.copyWith(
                            accountMovementDate: movementDate.toIsoString(),
                          )
                        : p,
                  )
                  .toList(growable: false)
              : rawPostings;
          final allocation = built['allocation'] as SettlementAllocationModel;
          DoubleEntryEngine.validateBalancedEntry(postings);
          await _insertEntryAndPostingsInTx(entry, postings);
          await _db.into(_db.settlementAllocationsTable).insert(
                SettlementAllocationsTableCompanion.insert(
                  id: allocation.id,
                  settlementEntryId: allocation.settlementEntryId,
                  debtId: allocation.debtId,
                  allocatedCents: allocation.allocatedCents,
                  settlementDate: allocation.settlementDate,
                ),
              );
          await V7LedgerHardener.reconcileAllDebtsV7(_db);
          createdEntries.add(entry);
        }
      } else if (effectiveClassification == SmsApprovalClassification.income) {
        await _assertSpendableEtbAccountsInTx(
          [accountId],
          roleLabel: 'Deposit account',
        );
        final resolvedCatId =
            (categoryId != null && categoryId.trim().isNotEmpty)
                ? categoryId.trim()
                : 'cat-other-inc';
        persistedCategoryId = resolvedCatId;
        await _ensureCategoryExists(
          resolvedCatId,
          DoubleEntryEngine.canonicalCategoryNameForSeed(resolvedCatId),
          'income',
        );
        final built = DoubleEntryEngine.buildDirectIncome(
          entryId: entryId,
          destAccountId: accountId,
          categoryId: resolvedCatId,
          amountCents: effectivePrincipalCents,
          date: occurrenceDate.toIsoString(),
          movementDate: movementDate?.toIsoString(),
          description: formattedDesc,
        );
        entry = (built['entry'] as JournalEntryModel)
            .copyWith(legacySourceTxId: txId);
        final postings = built['postings'] as List<PostingModel>;
        DoubleEntryEngine.validateBalancedEntry(postings);
        await _insertEntryAndPostingsInTx(entry, postings);
        createdEntries.add(entry);
        await _db.into(_db.financialTransactions).insertOnConflictUpdate(
              FinancialTransactionsCompanion.insert(
                id: txId,
                categoryId: resolvedCatId,
                amountCents: effectivePrincipalCents,
                type: 'income',
                transactionDate: occurrenceDate.toIsoString(),
                payee: Value(cleanPayee),
                accountId: Value(accountId),
                isSuperseded: const Value(false),
                createdAt: entry.createdAt,
              ),
            );
      } else {
        await _assertSpendableEtbAccountsInTx(
          [accountId],
          roleLabel: 'Paid account',
        );
        if (effectiveFeeCategoryId != null) {
          await _ensureCategoryExists(
            effectiveFeeCategoryId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(
              effectiveFeeCategoryId,
            ),
            'expense',
          );
        }
        if (hasSplitAllocations) {
          final allAccounts = await getAccounts(
            includeArchived: true,
            includeSystem: true,
          );
          final categories = await getCategories(includeArchived: true);
          final parties = await getParties(includeArchived: true);
          final targetOutflowCents = effectivePrincipalCents + feesCents;
          final splitValidation = FinanceSmsParsers.validateSmsSplitAllocations(
            originalCents: targetOutflowCents,
            feeCents: feesCents,
            allocations: splitAllocations,
            sourceAccountId: accountId,
            accounts: allAccounts,
            categories: categories,
            parties: parties,
          );
          if (!splitValidation.isValid) {
            throw DoubleEntryValidationError(splitValidation.errors.first);
          }

          final feeNoteText = feesCents > 0
              ? FinanceSmsParsers.formatFeeBreakdownNote(
                  noteDraft,
                  'Bank / transaction fee',
                )
              : null;

          for (var i = 0; i < splitAllocations.length; i++) {
            final portion = splitAllocations[i];
            final portionEntryId =
                splitAllocations.length == 1 ? entryId : '$entryId-p${i + 1}';
            final portionTxId = 'tx-$portionEntryId';
            final portionOccStr = portion.occurrenceDate?.trim();
            final portionOccDate =
                (portionOccStr != null && portionOccStr.isNotEmpty)
                    ? CalendarDate.parse(portionOccStr)
                    : occurrenceDate;
            final portionFeeCents =
                (feesCents > 0 && portion.feeAssigned) ? feesCents : 0;
            final netPrincipalCents = portion.amountCents - portionFeeCents;
            final customPortionDesc = portion.description?.trim();
            final portionDesc =
                (customPortionDesc != null && customPortionDesc.isNotEmpty)
                    ? customPortionDesc
                    : formattedDesc;
            final portionNote =
                (customPortionDesc != null && customPortionDesc.isNotEmpty)
                    ? customPortionDesc
                    : null;

            if (portion.type == SmsSplitAllocationType.personalExpense) {
              final portionCatId = portion.categoryId!.trim();
              await _ensureCategoryExists(
                portionCatId,
                DoubleEntryEngine.canonicalCategoryNameForSeed(portionCatId),
                'expense',
              );
              final built = DoubleEntryEngine.buildDirectExpense(
                entryId: portionEntryId,
                paidAccountId: accountId,
                categoryId: portionCatId,
                amountCents: netPrincipalCents,
                feeCents: portionFeeCents,
                feeCategoryId:
                    portionFeeCents > 0 ? effectiveFeeCategoryId : null,
                date: portionOccDate.toIsoString(),
                movementDate: movementDate?.toIsoString(),
                description: portionDesc,
                note: portionNote,
              );
              final portionEntry = (built['entry'] as JournalEntryModel)
                  .copyWith(legacySourceTxId: portionTxId);
              final rawPostings = built['postings'] as List<PostingModel>;
              final portionPostings = portionFeeCents > 0
                  ? rawPostings
                      .map(
                        (p) => DoubleEntryEngine.isExpenseFeePosting(p)
                            ? p.copyWith(note: feeNoteText ?? p.note)
                            : p,
                      )
                      .toList(growable: false)
                  : rawPostings;
              DoubleEntryEngine.validateBalancedEntry(portionPostings);
              await _insertEntryAndPostingsInTx(portionEntry, portionPostings);
              await _db.into(_db.financialTransactions).insertOnConflictUpdate(
                    FinancialTransactionsCompanion.insert(
                      id: portionTxId,
                      categoryId: portionCatId,
                      amountCents: netPrincipalCents,
                      type: 'expense',
                      transactionDate: portionOccDate.toIsoString(),
                      payee: Value(cleanPayee),
                      accountId: Value(accountId),
                      isSuperseded: const Value(false),
                      createdAt: portionEntry.createdAt,
                    ),
                  );
              createdEntries.add(portionEntry);
            } else if (portion.type == SmsSplitAllocationType.receivable) {
              AccountModel? sourceAccount;
              for (final acc in allAccounts) {
                if (acc.id == accountId) {
                  sourceAccount = acc;
                  break;
                }
              }
              final confirmedEtb = sourceAccount != null &&
                  DoubleEntryEngine.isEtb(sourceAccount.currencyCode) &&
                  DoubleEntryEngine.isEtb(draft.currencyCode);
              final built = DoubleEntryEngine.buildDirectReceivableWithFee(
                entryId: portionEntryId,
                debtId: 'debt-$portionEntryId',
                partyId: (portion.partyId != null &&
                        portion.partyId!.trim().isNotEmpty)
                    ? portion.partyId!.trim()
                    : null,
                receivableAccountId: SystemControlAccounts.receivable,
                sourceAssetAccountId: accountId,
                amountCents: netPrincipalCents,
                feeCents: portionFeeCents,
                feeExpenseAccountId:
                    portionFeeCents > 0 ? SystemControlAccounts.expense : null,
                feeCategoryId:
                    portionFeeCents > 0 ? effectiveFeeCategoryId : null,
                feeNote: feeNoteText,
                occurrenceDate: portionOccDate.toIsoString(),
                movementDate: movementDate?.toIsoString(),
                dueDate: (portion.dueDate != null &&
                        portion.dueDate!.trim().isNotEmpty)
                    ? portion.dueDate!.trim()
                    : null,
                description: portionDesc,
                note: portionNote,
                sourceType: 'sms_split',
                sourceRef: draft.id,
                currencyCode: confirmedEtb ? 'ETB' : null,
                createdAt: nowUtc,
              );
              DoubleEntryEngine.validateBalancedEntry(built.postings);
              await _insertEntryAndPostingsInTx(built.entry, built.postings);
              await _db.into(_db.debtsTable).insert(
                    DebtsTableCompanion.insert(
                      id: built.debt.id,
                      originEntryId: built.debt.originEntryId,
                      partyId: Value(built.debt.partyId),
                      debtType: built.debt.debtType.name,
                      principalCents: built.debt.principalCents,
                      outstandingCents: built.debt.outstandingCents,
                      dueDate: Value(built.debt.dueDate),
                      description: Value(built.debt.description),
                      sourceType: Value(built.debt.sourceType),
                      sourceRef: Value(built.debt.sourceRef),
                      notes: Value(built.debt.notes),
                      currencyCode: Value(built.debt.currencyCode),
                      status: Value(built.debt.status.dbValue),
                      writeOffEntryId: Value(built.debt.writeOffEntryId),
                      createdAt: built.debt.createdAt,
                      updatedAt: Value(
                        built.debt.updatedAt ?? built.debt.createdAt,
                      ),
                    ),
                  );
              createdEntries.add(built.entry);
            } else {
              final destId = portion.destinationAccountId!.trim();
              await _assertTransferEtbAccountsInTx([accountId, destId]);
              final mirrorCategoryId =
                  await _resolveTransferMirrorCategoryIdInTx(
                feeCategoryId:
                    portionFeeCents > 0 ? effectiveFeeCategoryId : null,
              );
              final built = DoubleEntryEngine.buildTransfer(
                entryId: portionEntryId,
                fromAssetAccountId: accountId,
                toAssetAccountId: destId,
                amountCents: netPrincipalCents,
                date: portionOccDate.toIsoString(),
                movementDate: movementDate?.toIsoString(),
                description: portionDesc,
                transferFeeCents: portionFeeCents,
                feeExpenseAccountId:
                    portionFeeCents > 0 ? SystemControlAccounts.expense : null,
                feeCategoryId:
                    portionFeeCents > 0 ? effectiveFeeCategoryId : null,
                note: portionNote,
              );
              final portionEntry = (built['entry'] as JournalEntryModel)
                  .copyWith(legacySourceTxId: portionTxId);
              final rawPostings = built['postings'] as List<PostingModel>;
              final portionPostings = portionFeeCents > 0
                  ? rawPostings
                      .map(
                        (p) => DoubleEntryEngine.isExpenseFeePosting(p)
                            ? p.copyWith(note: feeNoteText ?? p.note)
                            : p,
                      )
                      .toList(growable: false)
                  : rawPostings;
              DoubleEntryEngine.validateBalancedEntry(portionPostings);
              await _insertEntryAndPostingsInTx(portionEntry, portionPostings);
              await _db.into(_db.financialTransactions).insertOnConflictUpdate(
                    FinancialTransactionsCompanion.insert(
                      id: portionTxId,
                      categoryId: mirrorCategoryId,
                      amountCents: netPrincipalCents,
                      type: 'transfer',
                      transactionDate: portionOccDate.toIsoString(),
                      accountId: Value(accountId),
                      destinationAccountId: Value(destId),
                      isSuperseded: const Value(false),
                      createdAt: portionEntry.createdAt,
                    ),
                  );
              createdEntries.add(portionEntry);
            }
          }

          entry = createdEntries.first;
          final firstExpense = splitAllocations
              .where((a) => a.type == SmsSplitAllocationType.personalExpense)
              .firstOrNull;
          persistedCategoryId = firstExpense?.categoryId ??
              draft.suggestedCategoryId ??
              SystemControlAccounts.canonicalDefaultExpenseCategoryId;
        } else {
          final resolvedCatId =
              (categoryId != null && categoryId.trim().isNotEmpty)
                  ? categoryId.trim()
                  : SystemControlAccounts.canonicalDefaultExpenseCategoryId;
          persistedCategoryId = resolvedCatId;
          await _ensureCategoryExists(
            resolvedCatId,
            DoubleEntryEngine.canonicalCategoryNameForSeed(resolvedCatId),
            'expense',
          );
          final built = DoubleEntryEngine.buildDirectExpense(
            entryId: entryId,
            paidAccountId: accountId,
            categoryId: resolvedCatId,
            amountCents: effectivePrincipalCents,
            feeCents: feesCents,
            feeCategoryId: effectiveFeeCategoryId,
            date: occurrenceDate.toIsoString(),
            movementDate: movementDate?.toIsoString(),
            description: formattedDesc,
          );
          entry = (built['entry'] as JournalEntryModel)
              .copyWith(legacySourceTxId: txId);
          final rawPostings = built['postings'] as List<PostingModel>;
          final postings = feesCents > 0
              ? rawPostings
                  .map(
                    (p) => DoubleEntryEngine.isExpenseFeePosting(p)
                        ? p.copyWith(
                            note: FinanceSmsParsers.formatFeeBreakdownNote(
                              noteDraft,
                              p.note ?? 'Bank / transaction fee',
                            ),
                          )
                        : p,
                  )
                  .toList(growable: false)
              : rawPostings;
          DoubleEntryEngine.validateBalancedEntry(postings);
          await _insertEntryAndPostingsInTx(entry, postings);
          createdEntries.add(entry);
          await _db.into(_db.financialTransactions).insertOnConflictUpdate(
                FinancialTransactionsCompanion.insert(
                  id: txId,
                  categoryId: resolvedCatId,
                  amountCents: effectivePrincipalCents,
                  type: 'expense',
                  transactionDate: occurrenceDate.toIsoString(),
                  payee: Value(cleanPayee),
                  accountId: Value(accountId),
                  isSuperseded: const Value(false),
                  createdAt: entry.createdAt,
                ),
              );
        }
      }

      await (_db.update(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .write(
        SmsDraftsTableCompanion(
          suggestedType: Value(effectiveBaseType.dbValue),
          suggestedAccountId: Value(accountId),
          suggestedCategoryId: Value(persistedCategoryId),
          status: Value(SmsDraftStatus.approved.dbValue),
          approvedEntryId: Value(entry.id),
          updatedAt: Value(nowUtc),
        ),
      );

      if (estimatedIds.remove(draftId)) {
        await _writeEstimatedDateDraftIds(estimatedIds, now: nowUtc);
      }

      if (principalCentsOverride != null ||
          feeCentsOverride != null ||
          effectiveFeeCategoryId != null ||
          hasSplitAllocations ||
          createdEntries.length > 1 ||
          finalClassification != null ||
          effectiveClassification.isDebtClassification) {
        final nextEdit = Map<String, String>.from(
          reviewEdits[draftId] ?? const <String, String>{},
        );
        var editsChanged = false;
        if (finalClassification != null) {
          final nextClassVal = effectiveClassification.dbValue;
          if (nextEdit['reviewedClassification'] != nextClassVal) {
            nextEdit['reviewedClassification'] = nextClassVal;
            editsChanged = true;
          }
        }
        if (effectiveClassification.isNewDebtClassification) {
          final cleanParty = partyId?.trim() ?? '';
          if (cleanParty.isNotEmpty &&
              nextEdit['reviewedPartyId'] != cleanParty) {
            nextEdit['reviewedPartyId'] = cleanParty;
            editsChanged = true;
          }
          final cleanDue = dueDate?.trim() ?? '';
          if (cleanDue.isNotEmpty) {
            final normalizedDue = CalendarDate.parse(cleanDue).toIsoString();
            if (nextEdit['reviewedDueDate'] != normalizedDue) {
              nextEdit['reviewedDueDate'] = normalizedDue;
              editsChanged = true;
            }
          } else if (nextEdit.remove('reviewedDueDate') != null) {
            editsChanged = true;
          }
          if (nextEdit.remove('reviewedDebtId') != null) {
            editsChanged = true;
          }
        } else if (effectiveClassification.isSettlementClassification) {
          if (useMultiLoanSettlement) {
            if (cleanPartyForSettlement.isNotEmpty &&
                nextEdit['reviewedPartyId'] != cleanPartyForSettlement) {
              nextEdit['reviewedPartyId'] = cleanPartyForSettlement;
              editsChanged = true;
            }
            final savedAllocs =
                await (_db.select(_db.settlementAllocationsTable)
                      ..where((t) => t.settlementEntryId.equals(entry.id)))
                    .get();
            if (savedAllocs.length == 1) {
              final singleId = savedAllocs.first.debtId;
              if (nextEdit['reviewedDebtId'] != singleId) {
                nextEdit['reviewedDebtId'] = singleId;
                editsChanged = true;
              }
            } else if (nextEdit.remove('reviewedDebtId') != null) {
              editsChanged = true;
            }
            final nextStrategyVal = hasManualDebtAllocs ||
                    debtAllocationStrategy == DebtAllocationStrategy.manual
                ? 'manual'
                : 'oldest_first';
            if (nextEdit['debtAllocationStrategy'] != nextStrategyVal) {
              nextEdit['debtAllocationStrategy'] = nextStrategyVal;
              editsChanged = true;
            }
            if (hasManualDebtAllocs) {
              final encodedManual = SmsDebtAllocationModel.encodeListJson(
                manualDebtAllocations
                    .map(
                      (m) => SmsDebtAllocationModel(
                        debtId: m.debtId,
                        allocatedCents: m.allocatedCents,
                      ),
                    )
                    .toList(growable: false),
              );
              if (nextEdit['manualDebtAllocationsJson'] != encodedManual) {
                nextEdit['manualDebtAllocationsJson'] = encodedManual;
                editsChanged = true;
              }
            } else if (nextEdit.remove('manualDebtAllocationsJson') != null) {
              editsChanged = true;
            }
          } else {
            final cleanDebt = debtId?.trim() ?? '';
            if (cleanDebt.isNotEmpty &&
                nextEdit['reviewedDebtId'] != cleanDebt) {
              nextEdit['reviewedDebtId'] = cleanDebt;
              editsChanged = true;
            }
            if (nextEdit.remove('reviewedPartyId') != null) {
              editsChanged = true;
            }
            if (nextEdit.remove('debtAllocationStrategy') != null) {
              editsChanged = true;
            }
            if (nextEdit.remove('manualDebtAllocationsJson') != null) {
              editsChanged = true;
            }
          }
          if (nextEdit.remove('reviewedDueDate') != null) {
            editsChanged = true;
          }
        }
        if (effectivePrincipalCents != draft.principalCents) {
          final nextValue = effectivePrincipalCents.toString();
          if (nextEdit['reviewedPrincipalCents'] != nextValue) {
            nextEdit['reviewedPrincipalCents'] = nextValue;
            editsChanged = true;
          }
        } else if (nextEdit.remove('reviewedPrincipalCents') != null) {
          editsChanged = true;
        }
        if (feesCents != draft.totalFeesCents) {
          final nextValue = feesCents.toString();
          if (nextEdit['reviewedFeeCents'] != nextValue) {
            nextEdit['reviewedFeeCents'] = nextValue;
            editsChanged = true;
          }
        } else if (nextEdit.remove('reviewedFeeCents') != null) {
          editsChanged = true;
        }
        if (effectiveFeeCategoryId != null &&
            effectiveFeeCategoryId.trim().isNotEmpty) {
          final trimmedFeeCat = effectiveFeeCategoryId.trim();
          if (nextEdit['feeCategoryId'] != trimmedFeeCat) {
            nextEdit['feeCategoryId'] = trimmedFeeCat;
            editsChanged = true;
          }
        } else if (nextEdit.remove('feeCategoryId') != null) {
          editsChanged = true;
        }
        if (hasSplitAllocations) {
          final encodedSplit =
              SmsSplitAllocationModel.encodeListJson(splitAllocations);
          if (nextEdit['splitAllocationsJson'] != encodedSplit) {
            nextEdit['splitAllocationsJson'] = encodedSplit;
            editsChanged = true;
          }
        }
        if (createdEntries.length > 1) {
          final encodedIds = jsonEncode(
            createdEntries.map((e) => e.id).toList(growable: false),
          );
          if (nextEdit['approvedEntryIdsJson'] != encodedIds) {
            nextEdit['approvedEntryIdsJson'] = encodedIds;
            editsChanged = true;
          }
        } else if (nextEdit.remove('approvedEntryIdsJson') != null) {
          editsChanged = true;
        }
        if (editsChanged) {
          if (nextEdit.isEmpty) {
            reviewEdits.remove(draftId);
          } else {
            reviewEdits[draftId] = nextEdit;
          }
          await _writeDraftReviewEdits(reviewEdits, now: nowUtc);
        }
      }

      await _syncVaultGoalsInTx();

      final updatedRow = await (_db.select(_db.smsDraftsTable)
            ..where((tbl) => tbl.id.equals(draftId)))
          .getSingle();
      return (
        draft: _mapSmsDraftRow(
          updatedRow,
          isDateEstimated: estimatedIds.contains(updatedRow.id),
          reviewEdit: reviewEdits[updatedRow.id],
        ),
        entry: entry,
      );
    });
  }

  // ==========================================================================
  // Stage 6: Device-Local Inbox Checkpoint & Atomic Chronological Import
  // ==========================================================================

  static const String deviceSmsLastCheckpointKey =
      'device_sms_last_checkpoint_utc';
  static const String deviceSmsLastAttemptKey =
      'device_sms_last_scan_attempt_utc';
  static const String deviceSmsLastSuccessKey = 'device_sms_last_success_utc';
  static const String deviceSmsPermissionAskedKey =
      'device_sms_permission_asked';
  static const String deviceSmsDailyScanEnabledKey =
      'device_sms_daily_scan_enabled';
  static const String deviceSmsSenderAliasesKey =
      'device_sms_sender_aliases_json';
  static const String deviceSmsEstimatedDateIdsKey =
      'device_sms_estimated_date_draft_ids_json';
  static const String deviceSmsDraftReviewEditsKey =
      'device_sms_draft_review_edits_json';
  static const String deviceSmsSyncBaselineKey = 'device_sms_sync_baseline_utc';
  static const String deviceSmsSyncStatusKey = 'device_sms_sync_status';
  static const String deviceSmsScanInProgressKey =
      'device_sms_scan_in_progress';
  static const String deviceSmsConsecutiveFailuresKey =
      'device_sms_consecutive_failures';
  static const String deviceSmsLastErrorSummaryKey =
      'device_sms_last_error_summary';
  static const String deviceSmsOlderHistoryLimitedKey =
      'device_sms_older_history_limited';
  static const String deviceSmsEarliestScannedKey =
      'device_sms_earliest_scanned_utc';
  static const String deviceSmsHasBacklogRemainingKey =
      'device_sms_has_backlog_remaining';
  static const String deviceSmsPermissionPreviouslyGrantedKey =
      'device_sms_permission_previously_granted';

  Future<String?> _readDeviceSmsSetting(String key) async {
    final row = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeDeviceSmsSetting(
    String key,
    String value, {
    DateTime? now,
  }) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: key,
            value: value,
            updatedAt: (now ?? EthiopiaClock.nowUtc()).toUtc(),
          ),
        );
  }

  Future<Set<String>> _readEstimatedDateDraftIds() async {
    final raw = await _readDeviceSmsSetting(deviceSmsEstimatedDateIdsKey);
    if (raw == null || raw.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
      }
    } catch (_) {
      // Ignore malformed local metadata
    }
    return <String>{};
  }

  Future<void> _writeEstimatedDateDraftIds(
    Set<String> ids, {
    DateTime? now,
  }) async {
    final sorted = ids.toList()..sort();
    await _writeDeviceSmsSetting(
      deviceSmsEstimatedDateIdsKey,
      jsonEncode(sorted),
      now: now,
    );
  }

  Future<Map<String, Map<String, String>>> _readDraftReviewEdits() async {
    final raw = await _readDeviceSmsSetting(deviceSmsDraftReviewEditsKey);
    if (raw == null || raw.trim().isEmpty) {
      return <String, Map<String, String>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <String, Map<String, String>>{};
        for (final entry in decoded.entries) {
          final id = entry.key.toString().trim();
          final val = entry.value;
          if (id.isEmpty || val is! Map) continue;
          final fields = <String, String>{};
          for (final kv in val.entries) {
            final k = kv.key.toString().trim();
            final v = kv.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              fields[k] = v;
            }
          }
          if (fields.isNotEmpty) {
            result[id] = fields;
          }
        }
        return result;
      }
    } catch (_) {
      // Ignore malformed local review metadata
    }
    return <String, Map<String, String>>{};
  }

  Future<void> _writeDraftReviewEdits(
    Map<String, Map<String, String>> edits, {
    DateTime? now,
  }) async {
    final sortedKeys = edits.keys.toList()..sort();
    final canonical = <String, Map<String, String>>{
      for (final k in sortedKeys) k: edits[k]!,
    };
    await _writeDeviceSmsSetting(
      deviceSmsDraftReviewEditsKey,
      jsonEncode(canonical),
      now: now,
    );
  }

  Future<void> _writeRepairedSmsDraftRowInTx(
    FinanceSmsDraftModel draft,
  ) async {
    await (_db.update(_db.smsDraftsTable)
          ..where((tbl) => tbl.id.equals(draft.id)))
        .write(
      SmsDraftsTableCompanion(
        provider: Value(draft.provider.dbValue),
        transactionReference: Value(draft.transactionReference),
        receiptUrl: Value(draft.receiptUrl),
        suggestedType: Value(draft.suggestedType.dbValue),
        direction: Value(draft.direction.dbValue),
        principalCents: Value(draft.principalCents),
        serviceFeeCents: Value(draft.serviceFeeCents),
        vatCents: Value(draft.vatCents),
        otherChargesCents: Value(draft.otherChargesCents),
        totalAmountCents: Value(draft.totalAmountCents),
        hasAmountMismatch: Value(draft.hasAmountMismatch),
        currencyCode: Value(draft.currencyCode),
        accountHint: Value(draft.accountHint),
        counterpartyName: Value(draft.counterpartyName),
        counterpartyHint: Value(draft.counterpartyHint),
        reportedBalanceCents: Value(draft.reportedBalanceCents),
        transactionTimestampUtc: Value(draft.transactionTimestampUtc),
        transactionDateIso: Value(draft.transactionDateIso),
        receivedAtUtc: Value(draft.receivedAtUtc),
        confidence: Value(draft.confidence.dbValue),
        status: Value(draft.status.dbValue),
        isNonLedgerNotice: Value(draft.isNonLedgerNotice),
        parseNotes: Value(draft.parseNotes),
        suggestedAccountId: Value(draft.suggestedAccountId),
        suggestedCategoryId: Value(draft.suggestedCategoryId),
        updatedAt: Value(draft.updatedAt),
      ),
    );
  }

  static const List<String> _deviceSmsCheckpointSettingKeys = <String>[
    deviceSmsSyncBaselineKey,
    deviceSmsLastCheckpointKey,
    deviceSmsLastAttemptKey,
    deviceSmsLastSuccessKey,
    deviceSmsPermissionAskedKey,
    deviceSmsPermissionPreviouslyGrantedKey,
    deviceSmsDailyScanEnabledKey,
    deviceSmsSenderAliasesKey,
    deviceSmsSyncStatusKey,
    deviceSmsScanInProgressKey,
    deviceSmsConsecutiveFailuresKey,
    deviceSmsLastErrorSummaryKey,
    deviceSmsOlderHistoryLimitedKey,
    deviceSmsEarliestScannedKey,
    deviceSmsHasBacklogRemainingKey,
  ];

  @override
  Future<SmsScanCheckpointState> getSmsScanCheckpointState() async {
    final rows = await (_db.select(_db.appSettings)
          ..where((tbl) => tbl.key.isIn(_deviceSmsCheckpointSettingKeys)))
        .get();
    final values = <String, String>{
      for (final row in rows) row.key: row.value,
    };
    final baselineRaw = values[deviceSmsSyncBaselineKey];
    final checkpointRaw = values[deviceSmsLastCheckpointKey];
    final attemptRaw = values[deviceSmsLastAttemptKey];
    final successRaw = values[deviceSmsLastSuccessKey];
    final askedRaw = values[deviceSmsPermissionAskedKey];
    final previouslyGrantedRaw =
        values[deviceSmsPermissionPreviouslyGrantedKey];
    final enabledRaw = values[deviceSmsDailyScanEnabledKey];
    final aliasesRaw = values[deviceSmsSenderAliasesKey];
    final statusRaw = values[deviceSmsSyncStatusKey];
    final inProgressRaw = values[deviceSmsScanInProgressKey];
    final failuresRaw = values[deviceSmsConsecutiveFailuresKey];
    final lastErrorRaw = values[deviceSmsLastErrorSummaryKey];
    final olderLimitedRaw = values[deviceSmsOlderHistoryLimitedKey];
    final earliestRaw = values[deviceSmsEarliestScannedKey];
    final backlogRaw = values[deviceSmsHasBacklogRemainingKey];

    return SmsScanCheckpointState(
      syncBaselineUtc: EthiopiaClock.tryParseInstantUtc(baselineRaw),
      lastProcessedReceivedAtUtc:
          EthiopiaClock.tryParseInstantUtc(checkpointRaw),
      lastScanAttemptUtc: EthiopiaClock.tryParseInstantUtc(attemptRaw),
      lastSuccessUtc: EthiopiaClock.tryParseInstantUtc(successRaw),
      permissionAsked: askedRaw == 'true',
      permissionPreviouslyGranted: previouslyGrantedRaw == 'true',
      dailyScanEnabled: enabledRaw == null ? true : enabledRaw == 'true',
      senderAliases: FinanceSmsInboxScanner.parseSenderAliasesJson(aliasesRaw),
      syncStatus: SmsSyncStatus.fromDbValue(statusRaw),
      scanInProgress: inProgressRaw == 'true',
      consecutiveFailureCount: int.tryParse(failuresRaw ?? '') ?? 0,
      lastErrorSummary: (lastErrorRaw != null && lastErrorRaw.trim().isNotEmpty)
          ? lastErrorRaw.trim()
          : null,
      olderHistoryLimited: olderLimitedRaw == 'true',
      earliestScannedMessageUtc: EthiopiaClock.tryParseInstantUtc(earliestRaw),
      hasBacklogRemaining: backlogRaw == 'true',
    );
  }

  @override
  Future<DateTime> ensureSmsSyncBaseline(DateTime initialUtc) async {
    final normalized = initialUtc.toUtc();
    return _db.transaction(() async {
      final existingRaw = await _readDeviceSmsSetting(deviceSmsSyncBaselineKey);
      final existing = EthiopiaClock.tryParseInstantUtc(existingRaw);
      if (existing != null) {
        return existing.toUtc();
      }
      await _writeDeviceSmsSetting(
        deviceSmsSyncBaselineKey,
        EthiopiaClock.toUtcIsoString(normalized),
        now: normalized,
      );
      return normalized;
    });
  }

  @override
  Future<void> updateSmsSyncMetadata({
    SmsSyncStatus? syncStatus,
    bool? scanInProgress,
    int? consecutiveFailureCount,
    String? lastErrorSummary,
    bool clearLastErrorSummary = false,
    bool? olderHistoryLimited,
    DateTime? earliestScannedMessageUtc,
    bool? hasBacklogRemaining,
    bool? permissionPreviouslyGranted,
  }) async {
    final now = EthiopiaClock.nowUtc();
    await _db.transaction(() async {
      if (syncStatus != null) {
        await _writeDeviceSmsSetting(
          deviceSmsSyncStatusKey,
          syncStatus.dbValue,
          now: now,
        );
      }
      if (scanInProgress != null) {
        await _writeDeviceSmsSetting(
          deviceSmsScanInProgressKey,
          scanInProgress ? 'true' : 'false',
          now: now,
        );
      }
      if (consecutiveFailureCount != null) {
        await _writeDeviceSmsSetting(
          deviceSmsConsecutiveFailuresKey,
          consecutiveFailureCount.clamp(0, 10000).toString(),
          now: now,
        );
      }
      if (clearLastErrorSummary) {
        await _writeDeviceSmsSetting(
          deviceSmsLastErrorSummaryKey,
          '',
          now: now,
        );
      } else if (lastErrorSummary != null) {
        await _writeDeviceSmsSetting(
          deviceSmsLastErrorSummaryKey,
          lastErrorSummary.trim(),
          now: now,
        );
      }
      if (olderHistoryLimited != null) {
        await _writeDeviceSmsSetting(
          deviceSmsOlderHistoryLimitedKey,
          olderHistoryLimited ? 'true' : 'false',
          now: now,
        );
      }
      if (earliestScannedMessageUtc != null) {
        final existingRaw =
            await _readDeviceSmsSetting(deviceSmsEarliestScannedKey);
        final existing = EthiopiaClock.tryParseInstantUtc(existingRaw);
        final candidate = earliestScannedMessageUtc.toUtc();
        if (existing == null || candidate.isBefore(existing)) {
          await _writeDeviceSmsSetting(
            deviceSmsEarliestScannedKey,
            EthiopiaClock.toUtcIsoString(candidate),
            now: now,
          );
        }
      }
      if (hasBacklogRemaining != null) {
        await _writeDeviceSmsSetting(
          deviceSmsHasBacklogRemainingKey,
          hasBacklogRemaining ? 'true' : 'false',
          now: now,
        );
      }
      if (permissionPreviouslyGranted != null) {
        await _writeDeviceSmsSetting(
          deviceSmsPermissionPreviouslyGrantedKey,
          permissionPreviouslyGranted ? 'true' : 'false',
          now: now,
        );
      }
    });
  }

  @override
  Future<void> setSmsPermissionAsked(bool asked) async {
    await _writeDeviceSmsSetting(
      deviceSmsPermissionAskedKey,
      asked ? 'true' : 'false',
    );
  }

  @override
  Future<void> setSmsDailyScanEnabled(bool enabled) async {
    await _writeDeviceSmsSetting(
      deviceSmsDailyScanEnabledKey,
      enabled ? 'true' : 'false',
    );
  }

  @override
  Future<void> saveSmsSenderAliases(Map<String, SmsProvider> aliases) async {
    await _writeDeviceSmsSetting(
      deviceSmsSenderAliasesKey,
      FinanceSmsInboxScanner.encodeSenderAliasesJson(aliases),
    );
  }

  @override
  Future<void> recordSmsScanAttempt(DateTime attemptUtc) async {
    await _writeDeviceSmsSetting(
      deviceSmsLastAttemptKey,
      EthiopiaClock.toUtcIsoString(attemptUtc.toUtc()),
      now: attemptUtc.toUtc(),
    );
  }

  @override
  Future<
      ({
        SmsImportBatchResult batch,
        DateTime? updatedCheckpointUtc,
        DateTime completedAtUtc,
      })> importInboxSmsBatchWithCheckpoint({
    required List<SmsInboxMessage> messages,
    DateTime? completedAtUtc,
    bool advanceCheckpoint = true,
    bool recordCompletionSuccess = true,
  }) async {
    final effectiveCompletedAt =
        (completedAtUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final ordered =
        FinanceSmsInboxScanner.sortMessagesChronologically(messages);

    final initialCheckpoint = await getSmsScanCheckpointState();
    final senderAliases = initialCheckpoint.senderAliases;
    final accounts =
        await getAccounts(includeArchived: true, includeSystem: true);
    final categories = await getCategories(includeArchived: true);
    final knownEstimatedIds = await _readEstimatedDateDraftIds();
    final reviewEdits = await _readDraftReviewEdits();
    final existingRows = await _db.select(_db.smsDraftsTable).get();
    final knownDrafts = existingRows
        .map(
          (r) => _mapSmsDraftRow(
            r,
            isDateEstimated: knownEstimatedIds.contains(r.id),
            reviewEdit: reviewEdits[r.id],
          ),
        )
        .toList();

    var lastCommittedCheckpoint =
        initialCheckpoint.lastProcessedReceivedAtUtc?.toUtc();
    var importedCount = 0;
    var unrecognizedCount = 0;
    var duplicateCount = 0;
    var ignoredCount = 0;
    final importedDrafts = <FinanceSmsDraftModel>[];
    final ignoredReasons = <String>[];

    for (var i = 0; i < ordered.length; i++) {
      final msg = ordered[i];
      await _db.transaction(() async {
        final outcome = FinanceSmsInboxScanner.evaluateInboxMessage(
          msg,
          userAliases: senderAliases,
          accounts: accounts,
          categories: categories,
        );

        var insertedNow = false;
        FinanceSmsDraftModel? candidate;

        if (outcome.isIgnoredNonTransactional || outcome.draft == null) {
          ignoredCount++;
          if (outcome.ignoreReason != null &&
              outcome.ignoreReason!.trim().isNotEmpty) {
            ignoredReasons.add(outcome.ignoreReason!.trim());
          }
        } else {
          candidate = outcome.draft!;
          final dup =
              FinanceSmsParsers.findDuplicateDraft(candidate, knownDrafts);
          if (dup.isDuplicate) {
            if (dup.existingDraft != null &&
                (dup.existingDraft!.status == SmsDraftStatus.needsReview ||
                    dup.existingDraft!.status == SmsDraftStatus.unrecognized)) {
              final repaired = FinanceSmsParsers.repairExistingSmsDraft(
                dup.existingDraft!,
                accounts: accounts,
                categories: categories,
                nowUtc: effectiveCompletedAt,
                upgradeReceivedAtUtc: msg.receivedAtUtc.toUtc(),
                upgradeIsDateEstimated: false,
              );
              if (repaired.changed) {
                await _writeRepairedSmsDraftRowInTx(repaired.draft);
                final idx = knownDrafts
                    .indexWhere((d) => d.id == dup.existingDraft!.id);
                if (idx != -1) {
                  knownDrafts[idx] = repaired.draft;
                }
                if (repaired.draft.isDateEstimated == false &&
                    knownEstimatedIds.remove(repaired.draft.id)) {
                  await _writeEstimatedDateDraftIds(
                    knownEstimatedIds,
                    now: effectiveCompletedAt,
                  );
                }
              }
            }
            duplicateCount++;
          } else {
            await _db.into(_db.smsDraftsTable).insert(
                  SmsDraftsTableCompanion.insert(
                    id: candidate.id,
                    provider: candidate.provider.dbValue,
                    fingerprint: candidate.fingerprint,
                    transactionReference: Value(candidate.transactionReference),
                    receiptUrl: Value(candidate.receiptUrl),
                    suggestedType: Value(candidate.suggestedType.dbValue),
                    direction: Value(candidate.direction.dbValue),
                    principalCents: Value(candidate.principalCents),
                    serviceFeeCents: Value(candidate.serviceFeeCents),
                    vatCents: Value(candidate.vatCents),
                    otherChargesCents: Value(candidate.otherChargesCents),
                    totalAmountCents: Value(candidate.totalAmountCents),
                    hasAmountMismatch: Value(candidate.hasAmountMismatch),
                    currencyCode: Value(candidate.currencyCode),
                    accountHint: Value(candidate.accountHint),
                    counterpartyName: Value(candidate.counterpartyName),
                    counterpartyHint: Value(candidate.counterpartyHint),
                    reportedBalanceCents: Value(candidate.reportedBalanceCents),
                    transactionTimestampUtc:
                        Value(candidate.transactionTimestampUtc),
                    transactionDateIso: Value(candidate.transactionDateIso),
                    receivedAtUtc: candidate.receivedAtUtc,
                    confidence: Value(candidate.confidence.dbValue),
                    status: Value(candidate.status.dbValue),
                    isNonLedgerNotice: Value(candidate.isNonLedgerNotice),
                    parseNotes: Value(candidate.parseNotes),
                    suggestedAccountId: Value(candidate.suggestedAccountId),
                    suggestedCategoryId: Value(candidate.suggestedCategoryId),
                    approvedEntryId: Value(candidate.approvedEntryId),
                    rawSmsText: candidate.rawSmsText,
                    createdAt: candidate.createdAt,
                    updatedAt: candidate.updatedAt,
                  ),
                );
            insertedNow = true;
          }
        }

        if (onBeforeCommitInboxMessageForTesting != null) {
          await onBeforeCommitInboxMessageForTesting!(msg, i);
        }

        if (advanceCheckpoint) {
          final candidateCheckpoint = msg.receivedAtUtc.toUtc();
          if (lastCommittedCheckpoint == null ||
              candidateCheckpoint.isAfter(lastCommittedCheckpoint!)) {
            await _writeDeviceSmsSetting(
              deviceSmsLastCheckpointKey,
              EthiopiaClock.toUtcIsoString(candidateCheckpoint),
              now: effectiveCompletedAt,
            );
            lastCommittedCheckpoint = candidateCheckpoint;
          }
        }

        if (insertedNow && candidate != null) {
          knownDrafts.add(candidate);
          importedDrafts.add(candidate);
          if (candidate.status == SmsDraftStatus.unrecognized) {
            unrecognizedCount++;
          } else {
            importedCount++;
          }
        }
      });
    }

    if (recordCompletionSuccess) {
      await _writeDeviceSmsSetting(
        deviceSmsLastSuccessKey,
        EthiopiaClock.toUtcIsoString(effectiveCompletedAt),
        now: effectiveCompletedAt,
      );
      await _writeDeviceSmsSetting(
        deviceSmsScanInProgressKey,
        'false',
        now: effectiveCompletedAt,
      );
      await _writeDeviceSmsSetting(
        deviceSmsConsecutiveFailuresKey,
        '0',
        now: effectiveCompletedAt,
      );
      await _writeDeviceSmsSetting(
        deviceSmsLastErrorSummaryKey,
        '',
        now: effectiveCompletedAt,
      );
      await _writeDeviceSmsSetting(
        deviceSmsSyncStatusKey,
        SmsSyncStatus.ok.dbValue,
        now: effectiveCompletedAt,
      );
    }

    return (
      batch: SmsImportBatchResult(
        importedCount: importedCount,
        unrecognizedCount: unrecognizedCount,
        duplicateCount: duplicateCount,
        ignoredCount: ignoredCount,
        importedDrafts: List<FinanceSmsDraftModel>.unmodifiable(importedDrafts),
        ignoredReasons: List<String>.unmodifiable(ignoredReasons),
      ),
      updatedCheckpointUtc: lastCommittedCheckpoint,
      completedAtUtc: effectiveCompletedAt,
    );
  }

  String _formatDescription(String description, {String? payee}) {
    final cleanDesc = description.trim();
    final cleanPayee = payee?.trim();
    if (cleanPayee != null && cleanPayee.isNotEmpty) {
      if (cleanDesc.isEmpty) return cleanPayee;
      if (cleanDesc.toLowerCase().contains(cleanPayee.toLowerCase())) {
        return cleanDesc;
      }
      return '$cleanPayee — $cleanDesc';
    }
    return cleanDesc.isEmpty ? 'Transaction' : cleanDesc;
  }

  AccountModel _mapAccountRow(AccountsTableData row) {
    final accountType = AccountType.values.firstWhere(
      (e) => e.name == row.type,
      orElse: () => AccountType.asset,
    );
    final subType = AccountSubType.fromDbValue(
      row.subType,
      fallbackType: accountType,
    );
    return AccountModel(
      id: row.id,
      name: row.name,
      type: accountType,
      subType: subType,
      isSystem: row.isSystem,
      currencyCode: row.currencyCode,
      isArchived: row.isArchived,
      openingBalanceCents: row.openingBalanceCents,
      openingBalanceDate: row.openingBalanceDate,
      createdAt: row.createdAt.toUtc(),
    );
  }

  TransactionCategoryModel _mapCategoryRow(FinancialCategory row) {
    return TransactionCategoryModel(
      id: row.id,
      name: row.name,
      type: row.type,
      colorHex: row.colorHex,
      parentId: row.parentId,
      sortOrder: row.sortOrder,
      isDefault: row.isDefault,
      isArchived: row.isArchived,
    );
  }

  JournalEntryModel _mapJournalEntryRow(JournalEntriesTableData row) {
    final entryType = EntryType.fromDbValue(row.entryType);
    return JournalEntryModel.fromPersisted(
      id: row.id,
      entryType: entryType,
      description: row.description,
      occurrenceDate: row.occurrenceDate,
      isVoided: row.isVoided,
      voidReason: row.voidReason,
      legacySourceTxId: row.legacySourceTxId,
      correctedFromEntryId: row.correctedFromEntryId,
      createdAt: row.createdAt,
    );
  }

  DebtModel _mapDebtRow(DebtsTableData row) {
    final debtType =
        row.debtType == 'receivable' ? DebtType.receivable : DebtType.payable;
    return DebtModel(
      id: row.id,
      originEntryId: row.originEntryId,
      partyId: row.partyId,
      debtType: debtType,
      principalCents: row.principalCents,
      outstandingCents: row.outstandingCents,
      dueDate: row.dueDate,
      description: row.description,
      sourceType: row.sourceType,
      sourceRef: row.sourceRef,
      notes: row.notes,
      currencyCode: row.currencyCode,
      status: DebtStatus.fromDbValue(row.status),
      writeOffEntryId: row.writeOffEntryId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  CommitmentModel _mapCommitmentRow(
    FinancialCommitment row, {
    int? verifiedSettledCents,
  }) {
    final direction = row.direction == 'inflow'
        ? CommitmentDirection.inflow
        : CommitmentDirection.outflow;
    final settled = verifiedSettledCents ??
        ((row.isPaid &&
                !row.legacyPaidUnverified &&
                row.settlementEntryId != null)
            ? row.amountCents
            : 0);
    return CommitmentModel(
      id: row.id,
      title: row.title,
      amountCents: row.amountCents,
      dueDate: SharedDateFormatter.parseFlexibleToCalendarDate(row.dueDate),
      isPaid: row.isPaid,
      direction: direction,
      legacyPaidUnverified: row.legacyPaidUnverified,
      verifiedSettledCents: settled,
      recurringRule: row.recurringRule,
      linkedAccountId: row.linkedAccountId,
      categoryId: row.categoryId,
      linkedDebtId: row.linkedDebtId,
      settlementEntryId: row.settlementEntryId,
      recurringRuleId: row.recurringRuleId,
    );
  }

  SavingsGoalModel _mapSavingsGoalRow(SavingsGoal row) {
    final status = SavingsGoalStatus.values.firstWhere(
      (s) => s.name == row.status,
      orElse: () => SavingsGoalStatus.active,
    );
    return SavingsGoalModel(
      id: row.id,
      title: row.title,
      targetCents: row.targetCents,
      currentAllocatedCents: row.currentAllocatedCents,
      targetDate:
          SharedDateFormatter.tryParseFlexibleToCalendarDate(row.targetDate),
      linkedAccountId: row.linkedAccountId,
      status: status,
    );
  }

  BudgetModel _mapBudgetRow(BudgetsTableData row) {
    return BudgetModel(
      id: row.id,
      categoryId: row.categoryId,
      monthIso: row.monthIso,
      limitCents: row.limitCents,
      rolloverEnabled: row.rolloverEnabled,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  RecurringRuleModel _mapRecurringRuleRow(RecurringRulesTableData row) {
    return RecurringRuleModel(
      id: row.id,
      title: row.title,
      ruleType: RecurringRuleType.values.firstWhere(
        (e) => e.name == row.ruleType,
        orElse: () => RecurringRuleType.commitment,
      ),
      amountCents: row.amountCents,
      frequency: RecurrenceFrequency.values.firstWhere(
        (e) => e.name == row.frequency,
        orElse: () => RecurrenceFrequency.monthly,
      ),
      interval: row.interval,
      startDate: SharedDateFormatter.parseFlexibleToCalendarDate(row.startDate),
      nextOccurrenceDate: SharedDateFormatter.parseFlexibleToCalendarDate(
        row.nextOccurrenceDate,
      ),
      endDate: SharedDateFormatter.tryParseFlexibleToCalendarDate(row.endDate),
      accountId: row.accountId,
      destinationAccountId: row.destinationAccountId,
      categoryId: row.categoryId,
      linkedDebtId: row.linkedDebtId,
      isActive: row.isActive,
      autoPost: row.autoPost,
      createdAt: row.createdAt,
    );
  }

  List<String>? _decodeApprovedEntryIdsJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final ids = decoded
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
        return ids.isNotEmpty ? ids : null;
      }
    } catch (_) {
      // Ignore malformed local metadata
    }
    return null;
  }

  FinanceSmsDraftModel _mapSmsDraftRow(
    SmsDraftsTableData row, {
    bool isDateEstimated = false,
    Map<String, String>? reviewEdit,
  }) {
    return FinanceSmsDraftModel(
      id: row.id,
      provider: SmsProvider.fromDbValue(row.provider),
      fingerprint: row.fingerprint,
      transactionReference: row.transactionReference,
      receiptUrl: row.receiptUrl,
      suggestedType: SmsSuggestedTransactionType.fromDbValue(row.suggestedType),
      direction: SmsDirection.fromDbValue(row.direction),
      principalCents: row.principalCents,
      serviceFeeCents: row.serviceFeeCents,
      vatCents: row.vatCents,
      otherChargesCents: row.otherChargesCents,
      totalAmountCents: row.totalAmountCents,
      hasAmountMismatch: row.hasAmountMismatch,
      currencyCode: row.currencyCode,
      accountHint: row.accountHint,
      counterpartyName: row.counterpartyName,
      counterpartyHint: row.counterpartyHint,
      reportedBalanceCents: row.reportedBalanceCents,
      transactionTimestampUtc: row.transactionTimestampUtc,
      transactionDateIso: row.transactionDateIso,
      receivedAtUtc: row.receivedAtUtc,
      isDateEstimated: isDateEstimated,
      confidence: SmsParseConfidence.fromDbValue(row.confidence),
      status: SmsDraftStatus.fromDbValue(row.status),
      isNonLedgerNotice: row.isNonLedgerNotice,
      parseNotes: row.parseNotes,
      suggestedAccountId: row.suggestedAccountId,
      suggestedCategoryId: row.suggestedCategoryId,
      reviewedClassification: (reviewEdit?['reviewedClassification'] != null &&
              reviewEdit!['reviewedClassification']!.trim().isNotEmpty)
          ? SmsApprovalClassification.fromDbValue(
              reviewEdit['reviewedClassification'],
            )
          : null,
      reviewedPartyId: reviewEdit?['reviewedPartyId'],
      reviewedDueDate: reviewEdit?['reviewedDueDate'],
      reviewedDebtId: reviewEdit?['reviewedDebtId'],
      reviewedDebtAllocationStrategy: reviewEdit?['debtAllocationStrategy'],
      reviewedManualDebtAllocations: SmsDebtAllocationModel.decodeListJson(
        reviewEdit?['manualDebtAllocationsJson'],
      ),
      reviewedDestinationAccountId: reviewEdit?['destinationAccountId'],
      reviewedFeeCategoryId: reviewEdit?['feeCategoryId'],
      reviewedOccurrenceDateIso: reviewEdit?['occurrenceDateIso'],
      reviewedDescription: reviewEdit?['description'],
      reviewedPayee: reviewEdit?['payee'],
      reviewedPrincipalCents: int.tryParse(
        reviewEdit?['reviewedPrincipalCents'] ?? '',
      ),
      reviewedFeeCents: int.tryParse(
        reviewEdit?['reviewedFeeCents'] ?? '',
      ),
      reviewedSplitAllocations: SmsSplitAllocationModel.decodeListJson(
        reviewEdit?['splitAllocationsJson'],
      ),
      approvedEntryId: row.approvedEntryId,
      approvedEntryIds:
          _decodeApprovedEntryIdsJson(reviewEdit?['approvedEntryIdsJson']),
      hasUserReviewEdit: reviewEdit?['userEdited'] == 'true',
      hasUserAccountEdit: reviewEdit?['userEditedAccount'] == 'true',
      rawSmsText: row.rawSmsText,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
