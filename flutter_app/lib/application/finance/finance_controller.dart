import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../domain/finance/finance_contracts.dart';
import 'finance_overview_snapshot.dart';
import 'finance_state.dart';

/// Module-scoped application controller for Daywell Finance.
///
/// Sole owner of Finance runtime state, hydrated directly from and persisted to
/// [IFinanceRepository] (authoritative Drift SQLite double-entry ledger).
class FinanceController extends ChangeNotifier {
  final IFinanceRepository _repository;
  final ISmsInboxService? _smsInboxService;
  final DateTime Function() _nowUtcProvider;
  final Future<void> Function(List<FinanceSmsDraftModel> persistedDrafts)?
      _onSmsDraftsPersisted;
  final Future<void> Function(List<FinanceSmsDraftModel> importedDrafts)?
      _onSmsDraftsImported;
  final Future<void> Function(SmsSyncHealthEvaluation health)?
      _onSmsSyncHealthChanged;
  final Uuid _uuid = const Uuid();
  final FinanceOverviewCache overviewCache = FinanceOverviewCache();
  FinanceModuleState _state;
  Future<SmsInboxScanResult>? _inFlightSmsScanFuture;
  bool _isDisposed = false;

  FinanceController({
    required IFinanceRepository repository,
    ISmsInboxService? smsInboxService,
    DateTime Function()? nowUtcProvider,
    Future<void> Function(List<FinanceSmsDraftModel> persistedDrafts)?
        onSmsDraftsPersisted,
    Future<void> Function(List<FinanceSmsDraftModel> importedDrafts)?
        onSmsDraftsImported,
    Future<void> Function(SmsSyncHealthEvaluation health)?
        onSmsSyncHealthChanged,
    FinanceModuleState? initialState,
  })  : _repository = repository,
        _smsInboxService = smsInboxService,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _onSmsDraftsPersisted = onSmsDraftsPersisted,
        _onSmsDraftsImported = onSmsDraftsImported,
        _onSmsSyncHealthChanged = onSmsSyncHealthChanged,
        _state = initialState ?? const FinanceModuleState();

  FinanceModuleState get state => _state;

  // --- Hydration ---

  Future<void> loadAll() async {
    _state = _state.copyWith(isLoading: true, clearError: true);
    notifyListeners();
    try {
      await _hydrateState();
    } catch (e) {
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
    notifyListeners();
  }

  Future<void> _hydrateState() async {
    final settings = await _repository.getFinanceSettings();
    final accounts = await _repository.getAccounts(includeArchived: true);
    final categories = await _repository.getCategories(includeArchived: true);
    final parties = await _repository.getParties(includeArchived: true);
    final entries = await _repository.getJournalEntries(includeVoided: true);
    final postings = await _repository.getPostings();
    final debts = await _repository.getDebts();
    final allocations = await _repository.getSettlementAllocations();
    final transactions = await _repository.getTransactions();
    final commitments = await _repository.getCommitments();
    final commitmentSettlements = await _repository.getCommitmentSettlements();
    final savingsGoals =
        await _repository.getSavingsGoals(includeArchived: true);
    final budgets = await _repository.getBudgets();
    final recurringRules = await _repository.getRecurringRules();
    final smsDrafts = await _repository.getSmsDrafts();
    final migrationReport = await _repository.getLatestMigrationReport();
    final debtControlAudit = await _repository.auditDebtControlBalances();
    final legacyNoticeDismissed =
        await _repository.getLegacyNonEtbNoticeDismissed();
    final overviewPrefs = await _repository.getOverviewPreferences();
    final smsCheckpoint = await _repository.getSmsScanCheckpointState();
    final smsPermission = _smsInboxService != null
        ? await _smsInboxService.getPermissionStatus()
        : DeviceSmsPermissionStatus.unavailable;
    final smsReceivePermission = _smsInboxService != null
        ? await _smsInboxService.getReceivePermissionStatus()
        : DeviceSmsPermissionStatus.unavailable;

    _state = _state.copyWith(
      accounts: List<AccountModel>.unmodifiable(accounts),
      categories: List<TransactionCategoryModel>.unmodifiable(categories),
      parties: List<PartyModel>.unmodifiable(parties),
      journalEntries: List<JournalEntryModel>.unmodifiable(entries),
      postings: List<PostingModel>.unmodifiable(postings),
      debts: List<DebtModel>.unmodifiable(debts),
      settlementAllocations:
          List<SettlementAllocationModel>.unmodifiable(allocations),
      transactions: List<TransactionModel>.unmodifiable(transactions),
      commitments: List<CommitmentModel>.unmodifiable(commitments),
      commitmentSettlements:
          List<CommitmentSettlementModel>.unmodifiable(commitmentSettlements),
      savingsGoals: List<SavingsGoalModel>.unmodifiable(savingsGoals),
      budgets: List<BudgetModel>.unmodifiable(budgets),
      recurringRules: List<RecurringRuleModel>.unmodifiable(recurringRules),
      smsDrafts: List<FinanceSmsDraftModel>.unmodifiable(smsDrafts),
      openingBalanceCents: settings.openingBalanceCents,
      isSetupCompleted: settings.isSetupCompleted,
      legacyNonEtbNoticeDismissed: legacyNoticeDismissed,
      planningPeriodEnd: overviewPrefs.planningPeriodEnd,
      clearPlanningPeriodEnd: overviewPrefs.planningPeriodEnd == null,
      overviewPeriodMode: normalizeOverviewPeriodMode(
        overviewPrefs.overviewPeriodMode,
      ),
      smsPermissionStatus: smsPermission,
      smsReceivePermissionStatus: smsReceivePermission,
      smsScanCheckpoint: smsCheckpoint,
      migrationReport: migrationReport,
      clearMigrationReport: migrationReport == null,
      debtControlAudit: debtControlAudit,
      isLoading: false,
      clearError: true,
    );
  }

  Future<void> dismissLegacyNonEtbNotice() async {
    _state = _state.copyWith(legacyNonEtbNoticeDismissed: true);
    notifyListeners();
    try {
      await _repository.dismissLegacyNonEtbNotice();
    } catch (_) {
      // Non-fatal: dismissal remains active for current session.
    }
  }

  Future<void> refreshAuditDiagnostics() async {
    try {
      final migrationReport = await _repository.getLatestMigrationReport();
      final debtControlAudit = await _repository.auditDebtControlBalances();
      _state = _state.copyWith(
        migrationReport: migrationReport,
        clearMigrationReport: migrationReport == null,
        debtControlAudit: debtControlAudit,
        clearError: true,
      );
      notifyListeners();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> _refreshAccountsAndLedger() async {
    await _hydrateState();
    if (_isDisposed) return;
    notifyListeners();
  }

  // --- Presentation Filter Controls ---

  void setSearchQuery(String query) {
    final changed = query != _state.searchQuery;
    _state = _state.copyWith(
      searchQuery: query,
      txDisplayLimit: changed ? 25 : _state.txDisplayLimit,
    );
    notifyListeners();
  }

  void setTypeFilter(String filter) {
    final changed = filter != _state.typeFilter;
    _state = _state.copyWith(
      typeFilter: filter,
      txDisplayLimit: changed ? 25 : _state.txDisplayLimit,
    );
    notifyListeners();
  }

  void setAccountFilter(String accountId) {
    final changed = accountId != _state.accountFilter;
    _state = _state.copyWith(
      accountFilter: accountId,
      txDisplayLimit: changed ? 25 : _state.txDisplayLimit,
    );
    notifyListeners();
  }

  void setDatePresetFilter(String preset) {
    final isCustom = preset == 'custom';
    final changed = preset != _state.datePresetFilter ||
        (!isCustom &&
            (_state.customStartDate != null || _state.customEndDate != null));
    _state = _state.copyWith(
      datePresetFilter: preset,
      clearCustomStartDate: !isCustom,
      clearCustomEndDate: !isCustom,
      txDisplayLimit: changed ? 25 : _state.txDisplayLimit,
    );
    notifyListeners();
  }

  void setCustomDateRange(CalendarDate? start, CalendarDate? end) {
    final changed = _state.datePresetFilter != 'custom' ||
        start != _state.customStartDate ||
        end != _state.customEndDate;
    _state = _state.copyWith(
      datePresetFilter: 'custom',
      customStartDate: start,
      clearCustomStartDate: start == null,
      customEndDate: end,
      clearCustomEndDate: end == null,
      txDisplayLimit: changed ? 25 : _state.txDisplayLimit,
    );
    notifyListeners();
  }

  void setTxDisplayLimit(int limit) {
    _state = _state.copyWith(txDisplayLimit: limit);
    notifyListeners();
  }

  Future<void> setPlanningPeriodEnd(CalendarDate? date) async {
    if (_state.planningPeriodEnd == date) return;
    _state = date == null
        ? _state.copyWith(clearPlanningPeriodEnd: true)
        : _state.copyWith(planningPeriodEnd: date);
    notifyListeners();
    try {
      await _repository.setPlanningPeriodEnd(date);
    } catch (_) {
      // Non-fatal: selection remains active for current session.
    }
  }

  Future<void> setOverviewPeriodMode(ReportPeriodMode mode) async {
    final normalized = normalizeOverviewPeriodMode(mode);
    final changed = _state.overviewPeriodMode != normalized;
    if (changed) {
      _state = _state.copyWith(overviewPeriodMode: normalized);
      notifyListeners();
    }
    try {
      await _repository.setOverviewPeriodMode(normalized);
    } catch (_) {
      // Non-fatal: selection remains active for current session.
    }
  }

  void clearError() {
    if (_state.errorMessage == null) return;
    _state = _state.copyWith(clearError: true);
    notifyListeners();
  }

  void clearAllFilters() {
    _state = _state.copyWith(
      typeFilter: 'all',
      accountFilter: 'all',
      datePresetFilter: 'all',
      clearCustomStartDate: true,
      clearCustomEndDate: true,
      searchQuery: '',
      txDisplayLimit: 25,
    );
    notifyListeners();
  }

  // --- Account Lifecycle Workflows ---

  void _preflightAssertEtbAccountIfLoaded(
    String accountId, {
    String roleLabel = 'Account',
  }) {
    if (SystemControlAccounts.isSystemControlId(accountId)) return;
    if (_state.accounts.isEmpty) return;
    final match = _state.accounts.where((a) => a.id == accountId);
    if (match.isNotEmpty) {
      DoubleEntryEngine.assertVerifiedEtbAccount(
        match.first,
        roleLabel: roleLabel,
      );
    }
  }

  void _preflightAssertSpendableEtbAccountIfLoaded(
    String accountId, {
    String roleLabel = 'Account',
  }) {
    _preflightAssertEtbAccountIfLoaded(accountId, roleLabel: roleLabel);
    if (SystemControlAccounts.isSystemControlId(accountId)) return;
    if (_state.accounts.isEmpty) return;
    final match = _state.accounts.where((a) => a.id == accountId);
    if (match.isEmpty) return;
    final acc = match.first;
    if (acc.isArchived) {
      throw DoubleEntryValidationError(
        '$roleLabel "${acc.name}" is archived and cannot receive new postings.',
      );
    }
    final isSpendable = !acc.subType.isSavingsVault &&
        acc.subType != AccountSubType.receivable &&
        acc.subType != AccountSubType.payable &&
        (acc.type == AccountType.asset ||
            (acc.type == AccountType.liability &&
                acc.subType == AccountSubType.creditCard));
    if (!isSpendable) {
      throw DoubleEntryValidationError(
        '$roleLabel "${acc.name}" cannot be used here; select an active ETB liquid asset or credit card account (Savings Vaults are allowed in Transfers only).',
      );
    }
  }

  void _preflightAssertTransferEtbAccountIfLoaded(
    String accountId, {
    String roleLabel = 'Account',
  }) {
    _preflightAssertEtbAccountIfLoaded(accountId, roleLabel: roleLabel);
    if (SystemControlAccounts.isSystemControlId(accountId)) return;
    if (_state.accounts.isEmpty) return;
    final match = _state.accounts.where((a) => a.id == accountId);
    if (match.isEmpty) return;
    final acc = match.first;
    if (acc.isArchived) {
      throw DoubleEntryValidationError(
        '$roleLabel "${acc.name}" is archived and cannot participate in transfers.',
      );
    }
    final isTransferable = acc.subType != AccountSubType.receivable &&
        acc.subType != AccountSubType.payable &&
        (acc.type == AccountType.asset ||
            (acc.type == AccountType.liability &&
                acc.subType == AccountSubType.creditCard));
    if (!isTransferable) {
      throw DoubleEntryValidationError(
        '$roleLabel "${acc.name}" cannot participate in an ETB transfer.',
      );
    }
  }

  Future<void> addAccount({
    required String name,
    required AccountType type,
    AccountSubType? subType,
    String currencyCode = 'ETB',
    int openingBalanceCents = 0,
    String? openingBalanceDate,
  }) async {
    _state = _state.copyWith(clearError: true);
    if (!DoubleEntryEngine.isEtb(currencyCode)) {
      _state = _state.copyWith(
        errorMessage: DoubleEntryValidationError(
          'Daywell Finance supports ETB accounts only; currency '
          '"${currencyCode.trim().isEmpty ? 'Unverified' : currencyCode.trim()}" '
          'cannot be created.',
        ).toString(),
      );
      notifyListeners();
      return;
    }

    final now = EthiopiaClock.nowUtc();
    final accId = 'acc-${_uuid.v4()}';
    final dateStr = openingBalanceDate ??
        CalendarDate.fromUtcInstantInEthiopia(now).toIsoString();

    final newAccount = AccountModel(
      id: accId,
      name: name.trim(),
      type: type,
      subType: subType ?? AccountSubType.defaultForType(type),
      currencyCode: 'ETB',
      openingBalanceCents: openingBalanceCents,
      openingBalanceDate: dateStr,
      createdAt: now,
    );

    try {
      await _repository.createAccount(newAccount);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> updateAccount(AccountModel account) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.updateAccount(account);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> renameAccount(String accountId, String newName) async {
    try {
      final account = await _repository.getAccountById(accountId);
      if (account == null) return;
      await _repository.updateAccount(account.copyWith(name: newName.trim()));
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> archiveAccount(String accountId) async {
    try {
      await _repository.archiveAccount(accountId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> unarchiveAccount(String accountId) async {
    try {
      await _repository.unarchiveAccount(accountId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<bool> deleteAccount(String accountId) async {
    try {
      final deleted = await _repository.deleteAccount(accountId);
      if (deleted) {
        await _refreshAccountsAndLedger();
      } else {
        _state = _state.copyWith(
          errorMessage:
              'Account could not be deleted. Missing, system, or referenced accounts cannot be deleted and should be archived instead.',
        );
        notifyListeners();
      }
      return deleted;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  Future<AccountModel?> reviseOpeningBalance({
    required String accountId,
    required int newOpeningBalanceCents,
    String reason = 'Updated opening balance',
    CalendarDate? effectiveDate,
  }) async {
    try {
      _preflightAssertEtbAccountIfLoaded(accountId, roleLabel: 'Account');
      final updated = await _repository.reviseOpeningBalance(
        accountId: accountId,
        newOpeningBalanceCents: newOpeningBalanceCents,
        reason: reason,
        effectiveDate: effectiveDate,
      );
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<List<JournalEntryModel>> getOpeningBalanceHistory(String accountId) {
    return _repository.getOpeningBalanceHistory(accountId);
  }

  Future<void> updateAccountOpeningBalance({
    required String accountId,
    required int newOpeningBalanceCents,
    required String openingDate,
    String reason = 'Updated opening balance',
  }) async {
    final canonicalDate =
        SharedDateFormatter.parseFlexibleToCalendarDate(openingDate);
    await reviseOpeningBalance(
      accountId: accountId,
      newOpeningBalanceCents: newOpeningBalanceCents,
      reason: reason,
      effectiveDate: canonicalDate,
    );
  }

  // --- Category Workflows ---

  Future<TransactionCategoryModel?> addCategory(
    TransactionCategoryModel category,
  ) async {
    _state = _state.copyWith(clearError: true);
    try {
      final created = await _repository.createCategory(
        id: category.id,
        name: category.name,
        type: category.type,
        colorHex: category.colorHex,
        parentId: category.parentId,
        sortOrder: category.sortOrder,
        isDefault: category.isDefault,
      );
      final updated = await _repository.getCategories(includeArchived: true);
      _state = _state.copyWith(
        categories: List<TransactionCategoryModel>.unmodifiable(updated),
        clearError: true,
      );
      notifyListeners();
      return created;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> updateCategoryDetails(
    String id, {
    String? name,
    String? colorHex,
    String? parentId,
    bool clearParentId = false,
    int? sortOrder,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.updateCategory(
        id,
        name: name,
        colorHex: colorHex,
        parentId: parentId,
        clearParentId: clearParentId,
        sortOrder: sortOrder,
      );
      final updated = await _repository.getCategories(includeArchived: true);
      _state = _state.copyWith(
        categories: List<TransactionCategoryModel>.unmodifiable(updated),
        clearError: true,
      );
      notifyListeners();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> renameCategory(String id, String newName) async {
    await updateCategoryDetails(id, name: newName.trim());
  }

  Future<void> archiveCategory(String id) async {
    try {
      await _repository.toggleArchiveCategory(id);
      final updated = await _repository.getCategories(includeArchived: true);
      _state = _state.copyWith(
        categories: List<TransactionCategoryModel>.unmodifiable(updated),
        clearError: true,
      );
      notifyListeners();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<bool> deleteCategory(String id) async {
    try {
      final deleted = await _repository.deleteCategory(id);
      if (deleted) {
        final updated = await _repository.getCategories(includeArchived: true);
        _state = _state.copyWith(
          categories: List<TransactionCategoryModel>.unmodifiable(updated),
          clearError: true,
        );
        notifyListeners();
      }
      return deleted;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  // --- Double-Entry Ledger Transaction Workflows ---

  Future<JournalEntryModel?> recordDirectExpense({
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
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        accountId,
        roleLabel: 'Paid account',
      );
      final entry = await _repository.recordDirectExpense(
        accountId: accountId,
        categoryId: categoryId,
        amountCents: amountCents,
        feeCents: feeCents,
        feeCategoryId: feeCategoryId,
        date: date,
        movementDate: movementDate,
        description: description,
        payee: payee,
        note: note,
      );
      await _refreshAccountsAndLedger();
      return entry;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<JournalEntryModel?> recordDirectIncome({
    required String accountId,
    required String categoryId,
    required int amountCents,
    required CalendarDate date,
    CalendarDate? movementDate,
    required String description,
    String? payee,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        accountId,
        roleLabel: 'Deposit account',
      );
      final entry = await _repository.recordDirectIncome(
        accountId: accountId,
        categoryId: categoryId,
        amountCents: amountCents,
        date: date,
        movementDate: movementDate,
        description: description,
        payee: payee,
        note: note,
      );
      await _refreshAccountsAndLedger();
      return entry;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<JournalEntryModel?> recordSplitExpense({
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
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        paidAccountId,
        roleLabel: 'Paid account',
      );
      final entry = await _repository.recordSplitExpense(
        paidAccountId: paidAccountId,
        myCategoryId: myCategoryId,
        myShareCents: myShareCents,
        theirShareCents: theirShareCents,
        partyId: partyId,
        date: date,
        movementDate: movementDate,
        dueDate: dueDate,
        description: description,
        note: note,
      );
      await _refreshAccountsAndLedger();
      return entry;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<JournalEntryModel?> correctJournalEntry({
    required String originalEntryId,
    required JournalEntryModel replacementEntry,
    required List<PostingModel> replacementPostings,
    required String correctionReason,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (!DoubleEntryEngine.isCorrectableEntryType(
            replacementEntry.entryType,
          ) ||
          DoubleEntryEngine.isRefundEntry(replacementEntry)) {
        throw DoubleEntryValidationError(
          'Replacement entry type "${replacementEntry.entryType.dbValue}" is '
          'not supported during correction.',
        );
      }
      final origMatches =
          _state.journalEntries.where((e) => e.id == originalEntryId);
      if (origMatches.isNotEmpty) {
        final orig = origMatches.first;
        final origCls = _state.classifyEntry(orig);
        if (!origCls.isEligibleEtb) {
          throw DoubleEntryValidationError(
            'Legacy non-ETB journal entries are read-only and cannot be edited or replaced.',
          );
        }
        final check = DoubleEntryEngine.canCorrectEntry(
          entry: orig,
          entries: _state.journalEntries,
          postings: _state.postings,
          accounts: _state.accounts,
          debts: _state.debts,
          allocations: _state.settlementAllocations,
          commitmentSettlements: _state.commitmentSettlements,
        );
        if (!check.ok) {
          throw DoubleEntryValidationError(
            check.error ?? 'Entry cannot be replaced.',
          );
        }
      }
      for (final p in replacementPostings) {
        if (replacementEntry.entryType == EntryType.transfer) {
          _preflightAssertTransferEtbAccountIfLoaded(p.accountId);
        } else {
          _preflightAssertSpendableEtbAccountIfLoaded(p.accountId);
        }
      }
      final entry = await _repository.correctJournalEntry(
        originalEntryId: originalEntryId,
        replacementEntry: replacementEntry,
        replacementPostings: replacementPostings,
        correctionReason: correctionReason,
      );
      await _refreshAccountsAndLedger();
      return entry;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<JournalEntryModel?> recordExpenseRefund({
    required String originalEntryId,
    required String refundAccountId,
    required int refundCents,
    CalendarDate? date,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        refundAccountId,
        roleLabel: 'Refund destination account',
      );
      final entry = await _repository.recordExpenseRefund(
        originalEntryId: originalEntryId,
        refundAccountId: refundAccountId,
        refundCents: refundCents,
        date: date ?? CalendarDate.today(),
        note: note,
      );
      await _refreshAccountsAndLedger();
      return entry;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> recordTransfer({
    required String fromAssetAccountId,
    required String toAssetAccountId,
    required int amountCents,
    required String date,
    String? movementDate,
    required String description,
    int transferFeeCents = 0,
    String? feeCategoryId,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertTransferEtbAccountIfLoaded(
        fromAssetAccountId,
        roleLabel: 'Source account',
      );
      _preflightAssertTransferEtbAccountIfLoaded(
        toAssetAccountId,
        roleLabel: 'Destination account',
      );
      await _repository.recordAccountTransfer(
        fromAccountId: fromAssetAccountId,
        toAccountId: toAssetAccountId,
        amountCents: amountCents,
        transferFeeCents: transferFeeCents,
        feeCategoryId: feeCategoryId,
        date: SharedDateFormatter.parseFlexibleToCalendarDate(date),
        movementDate: movementDate != null
            ? SharedDateFormatter.parseFlexibleToCalendarDate(movementDate)
            : null,
        description: description,
        note: note,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      rethrow;
    }
  }

  Future<void> addDoubleEntryTransfer({
    required String sourceAssetAccountId,
    required String destAssetAccountId,
    required int principalCents,
    int bankFeeCents = 0,
    required String date,
    required String description,
  }) async {
    await recordTransfer(
      fromAssetAccountId: sourceAssetAccountId,
      toAssetAccountId: destAssetAccountId,
      amountCents: principalCents,
      date: date,
      description: description,
      transferFeeCents: bankFeeCents,
    );
  }

  Future<void> voidJournalEntry(String entryId, String reason) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.voidJournalEntry(
        entryId: entryId,
        voidReason: reason,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> unvoidJournalEntry(String entryId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.unvoidJournalEntry(entryId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> addDoubleEntryDirectExpense({
    required String assetAccountId,
    required String expenseAccountId,
    required int amountCents,
    required String description,
    required String occurrenceDate,
    String? categoryId,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertEtbAccountIfLoaded(
        assetAccountId,
        roleLabel: 'Asset account',
      );
      final entryId = 'entry-${_uuid.v4()}';
      final entry = JournalEntryModel(
        id: entryId,
        entryType: EntryType.standard,
        description: description,
        occurrenceDate: occurrenceDate,
      );
      final pDr = PostingModel(
        id: '$entryId-dr',
        entryId: entryId,
        accountId: expenseAccountId,
        amountCents: amountCents,
        direction: PostingDirection.debit,
        accountMovementDate: occurrenceDate,
        categoryId: categoryId,
      );
      final pCr = PostingModel(
        id: '$entryId-cr',
        entryId: entryId,
        accountId: assetAccountId,
        amountCents: amountCents,
        direction: PostingDirection.credit,
        accountMovementDate: occurrenceDate,
      );
      await _repository.recordJournalEntry(entry: entry, postings: [pDr, pCr]);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  // --- Legacy Cashflow Bridge Methods (Maintained for Test & Caller Compatibility) ---

  @Deprecated('Use recordDirectExpense, recordDirectIncome, or recordTransfer.')
  Future<void> recordTransaction(TransactionModel tx) async {
    try {
      // ignore: deprecated_member_use_from_same_package
      await _repository.recordTransaction(tx);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  @Deprecated('Use correctJournalEntry.')
  Future<void> correctTransaction({
    required String originalId,
    required int newAmountCents,
    required String newCategoryId,
    required String newCategoryName,
    required String reason,
    String? newNote,
    String? newPayee,
  }) async {
    try {
      // ignore: deprecated_member_use_from_same_package
      await _repository.correctTransaction(
        originalId: originalId,
        newAmountCents: newAmountCents,
        newCategoryId: newCategoryId,
        newCategoryName: newCategoryName,
        correctionReason: reason,
        newNote: newNote,
        newPayee: newPayee,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  @Deprecated('Use voidJournalEntry.')
  Future<void> deleteTransaction(String id) async {
    try {
      // ignore: deprecated_member_use_from_same_package
      await _repository.deleteTransaction(id);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  @Deprecated('Use unvoidJournalEntry.')
  Future<void> restoreTransaction(TransactionModel tx) async {
    try {
      // ignore: deprecated_member_use_from_same_package
      await _repository.restoreTransaction(tx);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  // --- Commitments & Savings Goals Workflows ---

  Future<void> addCommitment(CommitmentModel commitment) async {
    _state = _state.copyWith(clearError: true);
    try {
      final linkedAccId = commitment.linkedAccountId?.trim();
      final linkedDebtId = commitment.linkedDebtId?.trim();
      if (linkedAccId != null && linkedAccId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          linkedAccId,
          roleLabel: 'Linked account',
        );
      }
      if (linkedDebtId != null &&
          linkedDebtId.isNotEmpty &&
          _state.journalEntries.isNotEmpty) {
        final match = _state.debts.where((d) => d.id == linkedDebtId);
        if (match.isNotEmpty) {
          DoubleEntryEngine.assertEtbDebtEligible(
            debt: match.first,
            accounts: _state.accounts,
            entries: _state.journalEntries,
            postings: _state.postings,
            allocations: _state.settlementAllocations,
          );
        }
      }
      await _repository.addCommitment(commitment);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> updateCommitment(CommitmentModel commitment) async {
    _state = _state.copyWith(clearError: true);
    try {
      final linkedAccId = commitment.linkedAccountId?.trim();
      final linkedDebtId = commitment.linkedDebtId?.trim();
      if (linkedAccId != null && linkedAccId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          linkedAccId,
          roleLabel: 'Linked account',
        );
      }
      if (linkedDebtId != null &&
          linkedDebtId.isNotEmpty &&
          _state.journalEntries.isNotEmpty) {
        final match = _state.debts.where((d) => d.id == linkedDebtId);
        if (match.isNotEmpty) {
          DoubleEntryEngine.assertEtbDebtEligible(
            debt: match.first,
            accounts: _state.accounts,
            entries: _state.journalEntries,
            postings: _state.postings,
            allocations: _state.settlementAllocations,
          );
        }
      }
      await _repository.updateCommitment(commitment);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<bool> linkCommitmentToAccount({
    required String commitmentId,
    required String accountId,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertEtbAccountIfLoaded(
        accountId,
        roleLabel: 'Linked account',
      );
      await _repository.linkCommitmentToEtbAccount(
        commitmentId: commitmentId,
        accountId: accountId,
      );
      await _refreshAccountsAndLedger();
      return true;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  Future<void> deleteCommitment(String commitmentId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.deleteCommitment(commitmentId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<CommitmentSettlementModel?> recordCommitmentSettlement({
    required String commitmentId,
    required String accountId,
    required int amountCents,
    String? categoryId,
    CalendarDate? settledDate,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertEtbAccountIfLoaded(
        accountId,
        roleLabel: 'Settlement account',
      );
      final saved = await _repository.recordCommitmentSettlement(
        commitmentId: commitmentId,
        accountId: accountId,
        amountCents: amountCents,
        categoryId: categoryId,
        settledDate: settledDate,
        note: note,
      );
      await _refreshAccountsAndLedger();
      return saved;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> voidCommitmentSettlement({
    required String settlementId,
    required String reason,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.voidCommitmentSettlement(
        settlementId: settlementId,
        reason: reason,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> markLegacyCommitmentUnpaid(String commitmentId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.markLegacyCommitmentUnpaid(commitmentId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> markCommitmentPaidWithPosting({
    required String commitmentId,
    required String accountId,
    String? categoryId,
    CalendarDate? paidDate,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        accountId,
        roleLabel: 'Payment account',
      );
      await _repository.markCommitmentPaidWithPosting(
        commitmentId: commitmentId,
        accountId: accountId,
        categoryId: categoryId,
        paidDate: paidDate,
        note: note,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  @Deprecated('Use markCommitmentPaidWithPosting.')
  Future<void> markCommitmentPaid(String id, {bool logExpense = true}) async {
    try {
      // ignore: deprecated_member_use_from_same_package
      await _repository.markCommitmentPaid(
        id,
        createExpenseTransaction: logExpense,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> addSavingsGoal(SavingsGoalModel goal) async {
    _state = _state.copyWith(clearError: true);
    try {
      final vaultId = goal.linkedAccountId?.trim();
      if (vaultId != null && vaultId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          vaultId,
          roleLabel: 'Vault account',
        );
      }
      await _repository.createSavingsGoal(goal);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> updateSavingsGoal(SavingsGoalModel goal) async {
    _state = _state.copyWith(clearError: true);
    try {
      final vaultId = goal.linkedAccountId?.trim();
      if (vaultId != null && vaultId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          vaultId,
          roleLabel: 'Vault account',
        );
      }
      await _repository.updateSavingsGoal(goal);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> deleteSavingsGoal(String goalId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.deleteSavingsGoal(goalId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<SavingsGoalModel?> releaseAndArchiveSavingsGoal(String goalId) async {
    _state = _state.copyWith(clearError: true);
    try {
      final archived = await _repository.releaseAndArchiveSavingsGoal(goalId);
      await _refreshAccountsAndLedger();
      return archived;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> fundSavingsGoal({
    required String goalId,
    required int deltaCents,
    String? sourceAccountId,
    CalendarDate? date,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (sourceAccountId != null && sourceAccountId.trim().isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          sourceAccountId.trim(),
          roleLabel: 'Source account',
        );
      }
      await _repository.fundSavingsGoal(
        goalId: goalId,
        deltaCents: deltaCents,
        sourceAccountId: sourceAccountId,
        date: date,
        note: note,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> adjustSavingsAllocation(
    String id,
    int deltaCents, {
    String? sourceAccountId,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.fundSavingsGoal(
        goalId: id,
        deltaCents: deltaCents,
        sourceAccountId: sourceAccountId,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  // --- Party & Debt Workflows ---

  Future<String> ensurePartyId(String name, {String? phone}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Party name cannot be empty.');
    }
    final match = _state.parties
        .where((p) => p.name.toLowerCase() == trimmed.toLowerCase());
    if (match.isNotEmpty) return match.first.id;

    final now = EthiopiaClock.nowUtc();
    final newParty = PartyModel(
      id: 'party-${_uuid.v4()}',
      name: trimmed,
      phone: phone?.trim(),
      createdAt: now,
    );
    await _repository.createParty(newParty);
    await _refreshAccountsAndLedger();
    return newParty.id;
  }

  PeopleBalancesSummary get peopleBalancesSummary =>
      _state.peopleBalancesSummary;

  PeopleBalancesSummary getPeopleBalancesSummary({String? asOfDateIso}) {
    return DoubleEntryEngine.computePeopleBalances(
      parties: _state.parties,
      debts: _state.debts,
      entries: _state.journalEntries,
      postings: _state.postings,
      allocations: _state.settlementAllocations,
      accounts: _state.accounts,
      asOfDateIso: asOfDateIso,
    );
  }

  List<DebtTimelineItem> getPersonDebtTimeline(
    String partyId, {
    String? asOfDateIso,
  }) {
    return _state.personDebtTimeline(partyId, asOfDateIso: asOfDateIso);
  }

  Future<PartyModel?> createParty({
    required String name,
    String partyType = 'person',
    String? phone,
    String? notes,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final party = PartyModel(
        id: 'party-${_uuid.v4()}',
        name: name.trim(),
        partyType: partyType.trim().isEmpty ? 'person' : partyType.trim(),
        phone: phone?.trim(),
        notes: notes?.trim(),
      );
      final saved = await _repository.createParty(party);
      await _refreshAccountsAndLedger();
      return saved;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> updateParty(PartyModel party) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.updateParty(party);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> archiveParty(String id) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.archiveParty(id);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> unarchiveParty(String id) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.unarchiveParty(id);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<DebtModel?> lendMoney({
    String? partyId,
    required String sourceAccountId,
    required int amountCents,
    int feeCents = 0,
    String? feeCategoryId,
    String? feeNote,
    required CalendarDate date,
    CalendarDate? movementDate,
    CalendarDate? dueDate,
    required String description,
    String? note,
    String? notes,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (amountCents <= 0) {
        throw ArgumentError('Loan amount must be strictly greater than 0.');
      }
      if (feeCents < 0) {
        throw DoubleEntryValidationError('Transaction fee cannot be negative.');
      }
      _preflightAssertSpendableEtbAccountIfLoaded(
        sourceAccountId,
        roleLabel: 'Source account',
      );
      final entryId = 'entry-lend-${_uuid.v4()}';
      final debtId = 'debt-${_uuid.v4()}';
      final payload = DoubleEntryEngine.buildLendMoney(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: sourceAccountId,
        amountCents: amountCents,
        feeCents: feeCents,
        feeExpenseAccountId:
            feeCents > 0 ? SystemControlAccounts.expense : null,
        feeCategoryId: feeCents > 0 ? feeCategoryId : null,
        feeNote: feeCents > 0 ? feeNote : null,
        date: date.toIsoString(),
        movementDate: movementDate?.toIsoString(),
        dueDate: dueDate?.toIsoString(),
        description: description.trim(),
        note: note,
        notes: notes,
        sourceType: 'manual',
        currencyCode: 'ETB',
      );
      final saved = await _repository.recordDebtWithEntry(
        entry: payload['entry'] as JournalEntryModel,
        postings: payload['postings'] as List<PostingModel>,
        debt: payload['debt'] as DebtModel,
      );
      await _refreshAccountsAndLedger();
      return saved;
    } catch (e) {
      if (_isDisposed) return null;
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<DebtModel?> borrowMoney({
    required String partyId,
    required String destinationAccountId,
    required int amountCents,
    int feeCents = 0,
    String? feeCategoryId,
    String? feeNote,
    required CalendarDate date,
    CalendarDate? movementDate,
    CalendarDate? dueDate,
    required String description,
    String? note,
    String? notes,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (amountCents <= 0) {
        throw ArgumentError('Loan amount must be strictly greater than 0.');
      }
      if (feeCents < 0) {
        throw DoubleEntryValidationError('Transaction fee cannot be negative.');
      }
      _preflightAssertSpendableEtbAccountIfLoaded(
        destinationAccountId,
        roleLabel: 'Destination account',
      );
      final entryId = 'entry-borrow-${_uuid.v4()}';
      final debtId = 'debt-${_uuid.v4()}';
      final payload = DoubleEntryEngine.buildBorrowMoney(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        destAssetAccountId: destinationAccountId,
        payableAccountId: SystemControlAccounts.payable,
        amountCents: amountCents,
        feeCents: feeCents,
        feeExpenseAccountId:
            feeCents > 0 ? SystemControlAccounts.expense : null,
        feeCategoryId: feeCents > 0 ? feeCategoryId : null,
        feeNote: feeCents > 0 ? feeNote : null,
        date: date.toIsoString(),
        movementDate: movementDate?.toIsoString(),
        dueDate: dueDate?.toIsoString(),
        description: description.trim(),
        note: note,
        notes: notes,
        sourceType: 'manual',
        currencyCode: 'ETB',
      );
      final saved = await _repository.recordDebtWithEntry(
        entry: payload['entry'] as JournalEntryModel,
        postings: payload['postings'] as List<PostingModel>,
        debt: payload['debt'] as DebtModel,
      );
      await _refreshAccountsAndLedger();
      return saved;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<DebtModel?> recordOpeningDebt({
    required DebtType debtType,
    String? partyId,
    required int principalCents,
    required CalendarDate date,
    CalendarDate? dueDate,
    required String description,
    String? notes,
    String currencyCode = 'ETB',
    String? sourceRef,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (!DoubleEntryEngine.isEtb(currencyCode)) {
        throw DoubleEntryValidationError(
          'Daywell Finance supports ETB opening balances only.',
        );
      }
      final built = DoubleEntryEngine.buildOpeningDebt(
        entryId: 'entry-open-debt-${_uuid.v4()}',
        debtId: 'debt-open-${_uuid.v4()}',
        debtType: debtType,
        partyId: partyId,
        principalCents: principalCents,
        occurrenceDate: date.toIsoString(),
        dueDate: dueDate?.toIsoString(),
        description: description,
        notes: notes,
        currencyCode: 'ETB',
        sourceType: 'opening_balance',
        sourceRef: sourceRef,
      );
      final saved = await _repository.recordOpeningDebt(
        entry: built.entry,
        postings: built.postings,
        debt: built.debt,
      );
      await _refreshAccountsAndLedger();
      return saved;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> recordDoubleEntrySettlement({
    required DebtModel debt,
    required String settlementAssetAccountId,
    required int allocatedCents,
    int interestCents = 0,
    int feeCents = 0,
    String? feeCategoryId,
    String? feeNote,
    required String settlementDate,
    required String description,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        settlementAssetAccountId,
        roleLabel: 'Settlement account',
      );
      if (_state.journalEntries.isNotEmpty) {
        DoubleEntryEngine.assertEtbDebtEligible(
          debt: debt,
          accounts: _state.accounts,
          entries: _state.journalEntries,
          postings: _state.postings,
          allocations: _state.settlementAllocations,
        );
      }
      final settlementEntryId = 'entry-settle-${_uuid.v4()}';
      final debtAccountId = debt.debtType == DebtType.payable
          ? SystemControlAccounts.payable
          : SystemControlAccounts.receivable;
      final res = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: settlementEntryId,
        debt: debt,
        settlementAssetAccountId: settlementAssetAccountId,
        debtAccountId: debtAccountId,
        allocatedPrincipalCents: allocatedCents,
        interestCents: interestCents,
        interestAccountId: interestCents > 0
            ? (debt.debtType == DebtType.payable
                ? SystemControlAccounts.expense
                : SystemControlAccounts.income)
            : null,
        feeCents: feeCents,
        feeAccountId: feeCents > 0 ? SystemControlAccounts.expense : null,
        feeCategoryId: feeCategoryId,
        feeNote: feeNote,
        settlementDate: settlementDate,
        description: description,
      );
      await _repository.recordSettlement(
        allocation: res['allocation'] as SettlementAllocationModel,
        settlementEntry: res['entry'] as JournalEntryModel,
        settlementPostings: res['postings'] as List<PostingModel>,
        updatedDebt: res['updatedDebt'] as DebtModel,
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      if (_isDisposed) return;
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<MultiDebtSettlementBuildResult?> recordMultiDebtSettlement({
    required String partyId,
    required DebtType debtType,
    required String settlementAssetAccountId,
    required int repaymentPrincipalCents,
    DebtAllocationStrategy strategy = DebtAllocationStrategy.oldestFirst,
    List<ManualDebtAllocationInput>? manualAllocations,
    int interestCents = 0,
    int feeCents = 0,
    String? feeCategoryId,
    String? feeNote,
    required String settlementDate,
    required String description,
    DateTime? createdAt,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      _preflightAssertSpendableEtbAccountIfLoaded(
        settlementAssetAccountId,
        roleLabel: 'Settlement account',
      );
      final settlementEntryId = 'entry-settle-${_uuid.v4()}';
      final result = await _repository.recordMultiDebtSettlement(
        settlementEntryId: settlementEntryId,
        partyId: partyId,
        debtType: debtType,
        settlementAssetAccountId: settlementAssetAccountId,
        repaymentPrincipalCents: repaymentPrincipalCents,
        strategy: strategy,
        manualAllocations: manualAllocations,
        interestCents: interestCents,
        interestAccountId: interestCents > 0
            ? (debtType == DebtType.payable
                ? SystemControlAccounts.expense
                : SystemControlAccounts.income)
            : null,
        feeCents: feeCents,
        feeAccountId: feeCents > 0 ? SystemControlAccounts.expense : null,
        feeCategoryId: feeCategoryId,
        feeNote: feeNote,
        settlementDate: settlementDate,
        description: description,
        createdAt: createdAt,
      );
      await _refreshAccountsAndLedger();
      return result;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<ThirdPartyPaidExpenseBuildResult?> recordThirdPartyPaidExpense({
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
    _state = _state.copyWith(clearError: true);
    try {
      final entryId = 'entry-tp-${_uuid.v4()}';
      final debtId = 'debt-tp-${_uuid.v4()}';
      final result = await _repository.recordThirdPartyPaidExpense(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        amountCents: amountCents,
        occurrenceDate: occurrenceDate,
        description: description,
        categoryId: categoryId,
        expenseAccountId: expenseAccountId,
        payableAccountId: payableAccountId,
        dueDate: dueDate,
        sourceRef: sourceRef,
        notes: notes,
        createdAt: createdAt,
      );
      await _refreshAccountsAndLedger();
      return result;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<ReceivableFundedExpenseBuildResult?> recordReceivableFundedExpense({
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
    _state = _state.copyWith(clearError: true);
    try {
      final settlementEntryId = 'entry-settle-${_uuid.v4()}';
      final result = await _repository.recordReceivableFundedExpense(
        settlementEntryId: settlementEntryId,
        partyId: partyId,
        expenseAmountCents: expenseAmountCents,
        expenseDate: expenseDate,
        description: description,
        categoryId: categoryId,
        eligibleDebtIds: eligibleDebtIds,
        strategy: strategy,
        manualAllocations: manualAllocations,
        expenseAccountId: expenseAccountId,
        receivableAccountId: receivableAccountId,
        note: note,
        createdAt: createdAt,
      );
      await _refreshAccountsAndLedger();
      return result;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<bool> recordNonCashSettlement({
    required DebtModel debt,
    required int allocatedCents,
    required String settlementDate,
    required String description,
    String? note,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      if (_state.journalEntries.isNotEmpty) {
        DoubleEntryEngine.assertEtbDebtEligible(
          debt: debt,
          accounts: _state.accounts,
          entries: _state.journalEntries,
          postings: _state.postings,
          allocations: _state.settlementAllocations,
        );
      }
      final built = DoubleEntryEngine.buildNonCashDebtSettlement(
        settlementEntryId: 'entry-noncash-${_uuid.v4()}',
        debt: debt,
        allocatedPrincipalCents: allocatedCents,
        settlementDate: settlementDate,
        description: description,
        currencyCode: 'ETB',
        note: note,
      );
      await _repository.recordNonCashSettlement(
        allocation: built.allocation,
        settlementEntry: built.entry,
        settlementPostings: built.postings,
        updatedDebt: built.updatedDebt,
      );
      await _refreshAccountsAndLedger();
      return true;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  Future<DebtModel?> updateDebtMetadata({
    required String debtId,
    String? description,
    bool clearDescription = false,
    String? dueDate,
    bool clearDueDate = false,
    String? notes,
    bool clearNotes = false,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.updateDebtMetadata(
        debtId: debtId,
        description: description,
        clearDescription: clearDescription,
        dueDate: dueDate,
        clearDueDate: clearDueDate,
        notes: notes,
        clearNotes: clearNotes,
      );
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<bool> voidDebtSettlement({
    required String settlementEntryId,
    required String voidReason,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.voidDebtSettlement(
        settlementEntryId: settlementEntryId,
        voidReason: voidReason,
      );
      await _refreshAccountsAndLedger();
      return true;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  Future<void> writeOffDebt({
    required String debtId,
    required String reason,
    CalendarDate? date,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final debtMatches = _state.debts.where((d) => d.id == debtId);
      if (debtMatches.isNotEmpty && _state.journalEntries.isNotEmpty) {
        DoubleEntryEngine.assertEtbDebtEligible(
          debt: debtMatches.first,
          accounts: _state.accounts,
          entries: _state.journalEntries,
          postings: _state.postings,
          allocations: _state.settlementAllocations,
        );
      }
      await _repository.writeOffDebt(
        debtId: debtId,
        reason: reason,
        date: date ?? CalendarDate.today(),
      );
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<DebtModel?> voidDebtOrigin({
    required String debtId,
    required String reason,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.voidDebtOrigin(
        debtId: debtId,
        reason: reason,
      );
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<DebtModel?> assignDebtParty({
    required String debtId,
    required String partyId,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.assignDebtParty(
        debtId: debtId,
        partyId: partyId,
      );
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  // --- Budgets & Recurring Rules Workflows ---

  Future<void> upsertBudget(BudgetModel budget) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.upsertBudget(budget);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> deleteBudget(String budgetId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.deleteBudget(budgetId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> upsertRecurringRule(RecurringRuleModel rule) async {
    _state = _state.copyWith(clearError: true);
    try {
      final accId = rule.accountId?.trim();
      final destId = rule.destinationAccountId?.trim();
      final debtId = rule.linkedDebtId?.trim();
      if (accId != null && accId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(accId, roleLabel: 'Rule account');
      }
      if (destId != null && destId.isNotEmpty) {
        _preflightAssertEtbAccountIfLoaded(
          destId,
          roleLabel: 'Destination account',
        );
      }
      if (debtId != null &&
          debtId.isNotEmpty &&
          _state.journalEntries.isNotEmpty) {
        final match = _state.debts.where((d) => d.id == debtId);
        if (match.isNotEmpty) {
          DoubleEntryEngine.assertEtbDebtEligible(
            debt: match.first,
            accounts: _state.accounts,
            entries: _state.journalEntries,
            postings: _state.postings,
            allocations: _state.settlementAllocations,
          );
        }
      }
      await _repository.upsertRecurringRule(rule);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<RecurringRuleModel?> pauseRecurringRule(String ruleId) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.pauseRecurringRule(ruleId);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<RecurringRuleModel?> resumeRecurringRule(
    String ruleId, {
    CalendarDate? today,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated =
          await _repository.resumeRecurringRule(ruleId, today: today);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<RecurringRuleModel?> skipNextOccurrence(String ruleId) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.skipNextOccurrence(ruleId);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.deleteRecurringRule(ruleId);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<int> processDueRecurringRules({CalendarDate? asOfDate}) async {
    try {
      final count = await _repository.processDueRecurringRules(
        asOfDate: asOfDate ?? CalendarDate.today(),
      );
      if (count > 0) {
        await _refreshAccountsAndLedger();
      }
      return count;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return 0;
    }
  }

  // --- Setup Workflows ---

  Future<void> completeSetup(List<AccountModel> setupAccounts) async {
    try {
      for (final acc in setupAccounts) {
        if (!acc.isSystem && !DoubleEntryEngine.isEtb(acc.currencyCode)) {
          throw DoubleEntryValidationError(
            'Daywell Finance supports ETB accounts only; account '
            '"${acc.name}" (${acc.currencyCode}) cannot be created.',
          );
        }
      }
      await _repository.completeFinanceSetup(setupAccounts);
      await _refreshAccountsAndLedger();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> dismissSetupWizard() async {
    try {
      await _repository.setFinanceSetupCompleted(true);
      _state = _state.copyWith(isSetupCompleted: true, clearError: true);
      notifyListeners();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  Future<void> resetSetup() async {
    try {
      await _repository.setFinanceSetupCompleted(false);
      _state = _state.copyWith(isSetupCompleted: false, clearError: true);
      notifyListeners();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
    }
  }

  // --- Finance-Only JSON Portability ---

  Future<String> exportFinanceOnlyJson() async {
    _state = _state.copyWith(clearError: true);
    try {
      return await _repository.exportFinanceOnlyJson();
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      rethrow;
    }
  }

  Future<bool> importFinanceOnlyJson(String rawJson) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.importFinanceOnlyJson(rawJson);
      await _hydrateState();
      notifyListeners();
      return true;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return false;
    }
  }

  // --- Stage 5: Financial SMS Draft Workflows (Never Auto-Post) ---

  Future<SmsImportBatchResult?> importSmsMessages({
    required List<String> rawMessages,
    SmsProvider? providerHint,
    DateTime? receivedAtUtc,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final result = await _repository.importSmsDrafts(
        rawMessages: rawMessages,
        providerHint: providerHint,
        receivedAtUtc: receivedAtUtc,
      );
      if (result.importedDrafts.isNotEmpty && _onSmsDraftsImported != null) {
        try {
          await _onSmsDraftsImported(result.importedDrafts);
        } catch (_) {
          // Review-reopen errors never fail committed SMS persistence.
        }
      }
      await _refreshAccountsAndLedger();
      return result;
    } catch (e) {
      if (_isDisposed) return null;
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<FinanceSmsDraftModel?> updateSmsDraftReview({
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
    List<SmsSplitAllocationModel>? reviewedSplitAllocations,
    bool clearReviewedSplitAllocations = false,
    int? reviewedPrincipalCents,
    bool clearReviewedPrincipalCents = false,
    int? reviewedFeeCents,
    bool clearReviewedFeeCents = false,
    String? parseNotes,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.updateSmsDraftReview(
        draftId: draftId,
        suggestedType: suggestedType,
        reviewedClassification: reviewedClassification,
        clearReviewedClassification: clearReviewedClassification,
        reviewedPartyId: reviewedPartyId,
        clearReviewedPartyId: clearReviewedPartyId,
        reviewedDueDate: reviewedDueDate,
        clearReviewedDueDate: clearReviewedDueDate,
        reviewedDebtId: reviewedDebtId,
        clearReviewedDebtId: clearReviewedDebtId,
        reviewedDebtAllocationStrategy: reviewedDebtAllocationStrategy,
        clearReviewedDebtAllocationStrategy:
            clearReviewedDebtAllocationStrategy,
        reviewedManualDebtAllocations: reviewedManualDebtAllocations,
        clearReviewedManualDebtAllocations: clearReviewedManualDebtAllocations,
        suggestedAccountId: suggestedAccountId,
        clearSuggestedAccountId: clearSuggestedAccountId,
        suggestedCategoryId: suggestedCategoryId,
        clearSuggestedCategoryId: clearSuggestedCategoryId,
        reviewedDestinationAccountId: reviewedDestinationAccountId,
        clearReviewedDestinationAccountId: clearReviewedDestinationAccountId,
        reviewedFeeCategoryId: reviewedFeeCategoryId,
        clearReviewedFeeCategoryId: clearReviewedFeeCategoryId,
        reviewedOccurrenceDateIso: reviewedOccurrenceDateIso,
        clearReviewedOccurrenceDateIso: clearReviewedOccurrenceDateIso,
        reviewedDescription: reviewedDescription,
        clearReviewedDescription: clearReviewedDescription,
        reviewedPayee: reviewedPayee,
        clearReviewedPayee: clearReviewedPayee,
        reviewedSplitAllocations: reviewedSplitAllocations,
        clearReviewedSplitAllocations: clearReviewedSplitAllocations,
        reviewedPrincipalCents: reviewedPrincipalCents,
        clearReviewedPrincipalCents: clearReviewedPrincipalCents,
        reviewedFeeCents: reviewedFeeCents,
        clearReviewedFeeCents: clearReviewedFeeCents,
        parseNotes: parseNotes,
      );
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      if (_isDisposed) return null;
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<FinanceSmsDraftModel?> dismissSmsDraft(String draftId) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.dismissSmsDraft(draftId);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<List<FinanceSmsDraftModel>?> dismissSmsDrafts(
    List<String> draftIds,
  ) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.dismissSmsDrafts(draftIds);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<FinanceSmsDraftModel?> restoreSmsDraft(String draftId) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.restoreSmsDraft(draftId);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<List<FinanceSmsDraftModel>?> restoreSmsDrafts(
    List<String> draftIds,
  ) async {
    _state = _state.copyWith(clearError: true);
    try {
      final updated = await _repository.restoreSmsDrafts(draftIds);
      await _refreshAccountsAndLedger();
      return updated;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<JournalEntryModel?> approveSmsDraft({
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
    List<SmsSplitAllocationModel>? splitAllocations,
    int? principalCentsOverride,
    int? feeCentsOverride,
  }) async {
    _state = _state.copyWith(clearError: true);
    try {
      final effectiveClassification = finalClassification ??
          SmsApprovalClassification.fromSuggestedType(finalType);
      if (effectiveClassification == SmsApprovalClassification.transfer) {
        _preflightAssertTransferEtbAccountIfLoaded(
          accountId,
          roleLabel: 'Source account',
        );
        if (destinationAccountId != null &&
            destinationAccountId.trim().isNotEmpty) {
          _preflightAssertTransferEtbAccountIfLoaded(
            destinationAccountId,
            roleLabel: 'Destination account',
          );
        }
      } else {
        final roleLabel = switch (effectiveClassification) {
          SmsApprovalClassification.lend => 'Lend from account',
          SmsApprovalClassification.repayDebt => 'Paid account',
          SmsApprovalClassification.borrow ||
          SmsApprovalClassification.collectRepayment ||
          SmsApprovalClassification.income =>
            'Deposit account',
          _ => 'Paid account',
        };
        _preflightAssertSpendableEtbAccountIfLoaded(
          accountId,
          roleLabel: roleLabel,
        );
        if (splitAllocations != null) {
          for (final item in splitAllocations) {
            if (item.type == SmsSplitAllocationType.transfer &&
                item.destinationAccountId != null &&
                item.destinationAccountId!.trim().isNotEmpty) {
              _preflightAssertTransferEtbAccountIfLoaded(
                item.destinationAccountId!,
                roleLabel: 'Destination account',
              );
            }
          }
        }
      }

      final res = await _repository.approveSmsDraft(
        draftId: draftId,
        finalType: finalType,
        finalClassification: finalClassification,
        accountId: accountId,
        destinationAccountId: destinationAccountId,
        partyId: partyId,
        dueDate: dueDate,
        debtId: debtId,
        debtAllocationStrategy: debtAllocationStrategy,
        manualDebtAllocations: manualDebtAllocations,
        categoryId: categoryId,
        feeCategoryId: feeCategoryId,
        occurrenceDate: occurrenceDate,
        movementDate: movementDate,
        description: description,
        payee: payee,
        splitAllocations: splitAllocations,
        principalCentsOverride: principalCentsOverride,
        feeCentsOverride: feeCentsOverride,
      );
      await _refreshAccountsAndLedger();
      return res.entry;
    } catch (e) {
      if (_isDisposed) return null;
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  // --- Stage 6: Android Read-Only SMS Inbox & Daily Scan Workflows ---

  Future<void> _reconcileDailySchedule({
    required DeviceSmsPermissionStatus permissionStatus,
    required SmsScanCheckpointState checkpoint,
  }) async {
    final service = _smsInboxService;
    if (service == null ||
        permissionStatus == DeviceSmsPermissionStatus.unavailable) {
      return;
    }
    try {
      if (permissionStatus == DeviceSmsPermissionStatus.granted &&
          checkpoint.dailyScanEnabled) {
        await service.scheduleDailyScan();
      } else {
        await service.cancelDailyScan();
      }
    } catch (_) {
      // Non-fatal in headless test environments or if WorkManager is unavailable.
    }
  }

  /// Persists the initial SMS synchronization baseline timestamp once.
  /// Subsequent calls return the original baseline unchanged so delayed
  /// permission grants never silently move the baseline forward.
  Future<DateTime> ensureSmsSyncBaseline() async {
    final baseline =
        await _repository.ensureSmsSyncBaseline(_nowUtcProvider().toUtc());
    if (!_isDisposed && _state.smsScanCheckpoint.syncBaselineUtc != baseline) {
      _state = _state.copyWith(
        smsScanCheckpoint: _state.smsScanCheckpoint.copyWith(
          syncBaselineUtc: baseline,
        ),
      );
      notifyListeners();
    }
    return baseline;
  }

  /// Read-only helper that loads available inbox SMS messages when `READ_SMS`
  /// is granted so new-account opening balance suggestions can inspect the
  /// latest reliable balance without modifying drafts, checkpoints, or ledger.
  Future<List<SmsInboxMessage>> readRawInboxMessagesForBalanceSuggestion({
    int limit = 300,
  }) async {
    final service = _smsInboxService;
    if (service == null || _isDisposed) return const <SmsInboxMessage>[];
    try {
      final status = await service.getPermissionStatus();
      if (status != DeviceSmsPermissionStatus.granted) {
        return const <SmsInboxMessage>[];
      }
      final raw = await service.readInboxMessages(limit: limit);
      return raw
          .map(
            (m) => SmsInboxMessage(
              deviceMessageId: m.deviceMessageId,
              senderAddress: m.senderAddress,
              body: m.body,
              receivedAtUtc: m.receivedAtUtc,
            ),
          )
          .toList(growable: false);
    } catch (_) {
      return const <SmsInboxMessage>[];
    }
  }

  Future<void> _emitSyncHealth({
    required DeviceSmsPermissionStatus permissionStatus,
    required SmsScanCheckpointState checkpoint,
    required DateTime nowUtc,
  }) async {
    final callback = _onSmsSyncHealthChanged;
    if (callback == null) return;
    try {
      final evaluation = FinanceSmsInboxScanner.evaluateSyncHealth(
        isPermissionGranted:
            permissionStatus == DeviceSmsPermissionStatus.granted,
        isPermissionUnavailable:
            permissionStatus == DeviceSmsPermissionStatus.unavailable,
        checkpoint: checkpoint,
        nowUtc: nowUtc,
      );
      await callback(evaluation);
    } catch (_) {
      // Sync health notification errors must never block SMS sync or Finance UI.
    }
  }

  Future<void> refreshSmsInboxStatus() async {
    try {
      final checkpoint = await _repository.getSmsScanCheckpointState();
      final permission = _smsInboxService != null
          ? await _smsInboxService.getPermissionStatus()
          : DeviceSmsPermissionStatus.unavailable;
      final receivePermission = _smsInboxService != null
          ? await _smsInboxService.getReceivePermissionStatus()
          : DeviceSmsPermissionStatus.unavailable;
      if (_isDisposed) return;
      _state = _state.copyWith(
        smsPermissionStatus: permission,
        smsReceivePermissionStatus: receivePermission,
        smsScanCheckpoint: checkpoint,
      );
      notifyListeners();
      await _reconcileDailySchedule(
        permissionStatus: permission,
        checkpoint: checkpoint,
      );
    } catch (e) {
      if (_isDisposed) return;
      _state = _state.copyWith(errorMessage: 'Unable to check SMS status.');
      notifyListeners();
    }
  }

  Future<SmsInboxScanResult> requestSmsPermissionAndScan() async {
    final service = _smsInboxService;
    if (service == null) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.permissionGrant,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    final currentStatus = await service.getPermissionStatus();
    final currentReceiveStatus = await service.getReceivePermissionStatus();
    if (currentStatus == DeviceSmsPermissionStatus.unavailable) {
      if (!_isDisposed) {
        _state = _state.copyWith(
          smsPermissionStatus: currentStatus,
          smsReceivePermissionStatus: currentReceiveStatus,
        );
        notifyListeners();
      }
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.permissionGrant,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    if (currentStatus == DeviceSmsPermissionStatus.permanentlyDenied) {
      if (!_isDisposed) {
        _state = _state.copyWith(
          smsPermissionStatus: currentStatus,
          smsReceivePermissionStatus: currentReceiveStatus,
        );
        notifyListeners();
      }
      await _reconcileDailySchedule(
        permissionStatus: currentStatus,
        checkpoint: _state.smsScanCheckpoint,
      );
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.permissionGrant,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    final nextStatus = currentStatus == DeviceSmsPermissionStatus.granted
        ? DeviceSmsPermissionStatus.granted
        : await service.requestPermission();
    final nextReceiveStatus = await service.getReceivePermissionStatus();
    await _repository.setSmsPermissionAsked(true);
    final checkpoint = await _repository.getSmsScanCheckpointState();
    if (_isDisposed) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.permissionGrant,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    _state = _state.copyWith(
      smsPermissionStatus: nextStatus,
      smsReceivePermissionStatus: nextReceiveStatus,
      smsScanCheckpoint: checkpoint,
      clearError: true,
    );
    notifyListeners();

    await _reconcileDailySchedule(
      permissionStatus: nextStatus,
      checkpoint: checkpoint,
    );

    if (nextStatus != DeviceSmsPermissionStatus.granted) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.permissionGrant,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    return _runLockedInboxScan(
      trigger: SmsScanTrigger.permissionGrant,
      acquireNativeLock: true,
    );
  }

  /// Requests Android `RECEIVE_SMS` independently of `READ_SMS` so immediate
  /// `SMS_RECEIVED` broadcast detection can operate even if inbox scanning is
  /// declined or handled separately. Never triggers periodic WorkManager or
  /// prompts again if already permanently denied.
  Future<DeviceSmsPermissionStatus> requestReceiveSmsPermission() async {
    final service = _smsInboxService;
    if (service == null) {
      return DeviceSmsPermissionStatus.unavailable;
    }

    final currentReceiveStatus = await service.getReceivePermissionStatus();
    final readStatus = await service.getPermissionStatus();
    if (currentReceiveStatus == DeviceSmsPermissionStatus.unavailable ||
        currentReceiveStatus == DeviceSmsPermissionStatus.permanentlyDenied) {
      if (!_isDisposed) {
        _state = _state.copyWith(
          smsPermissionStatus: readStatus,
          smsReceivePermissionStatus: currentReceiveStatus,
        );
        notifyListeners();
      }
      return currentReceiveStatus;
    }

    final nextReceiveStatus =
        currentReceiveStatus == DeviceSmsPermissionStatus.granted
            ? DeviceSmsPermissionStatus.granted
            : await service.requestReceivePermission();
    final latestReadStatus = await service.getPermissionStatus();
    if (!_isDisposed) {
      _state = _state.copyWith(
        smsPermissionStatus: latestReadStatus,
        smsReceivePermissionStatus: nextReceiveStatus,
        clearError: true,
      );
      notifyListeners();
    }
    return nextReceiveStatus;
  }

  Future<bool> openSmsPermissionSettings() async {
    final service = _smsInboxService;
    if (service == null) return false;
    return await service.openAppSettings();
  }

  Future<void> setSmsDailyScanEnabled(bool enabled) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.setSmsDailyScanEnabled(enabled);
      final checkpoint = await _repository.getSmsScanCheckpointState();
      final permission = _smsInboxService != null
          ? await _smsInboxService.getPermissionStatus()
          : DeviceSmsPermissionStatus.unavailable;
      final receivePermission = _smsInboxService != null
          ? await _smsInboxService.getReceivePermissionStatus()
          : DeviceSmsPermissionStatus.unavailable;
      if (_isDisposed) return;
      _state = _state.copyWith(
        smsPermissionStatus: permission,
        smsReceivePermissionStatus: receivePermission,
        smsScanCheckpoint: checkpoint,
      );
      notifyListeners();
      await _reconcileDailySchedule(
        permissionStatus: permission,
        checkpoint: checkpoint,
      );
    } catch (_) {
      if (_isDisposed) return;
      _state = _state.copyWith(
        errorMessage: 'Unable to update daily SMS scan preference.',
      );
      notifyListeners();
    }
  }

  Future<void> saveSmsSenderAliases(Map<String, SmsProvider> aliases) async {
    _state = _state.copyWith(clearError: true);
    try {
      await _repository.saveSmsSenderAliases(aliases);
      final checkpoint = await _repository.getSmsScanCheckpointState();
      if (_isDisposed) return;
      _state = _state.copyWith(smsScanCheckpoint: checkpoint);
      notifyListeners();
    } catch (_) {
      if (_isDisposed) return;
      _state = _state.copyWith(
        errorMessage: 'Unable to save SMS sender aliases.',
      );
      notifyListeners();
    }
  }

  Future<SmsInboxScanResult> scanSmsInboxNow() {
    return _runLockedInboxScan(
      trigger: SmsScanTrigger.manual,
      acquireNativeLock: true,
    );
  }

  /// Automatic SMS synchronization invoked on app initialization and resume.
  ///
  /// Uses a persistent initialization baseline on first scan, incremental
  /// overlapping windows thereafter, an anti-storm cooldown to avoid rebuild
  /// spam, and a concurrency guard so overlapping scans never execute.
  Future<SmsInboxScanResult> runLifecycleAutoSmsSyncIfNeeded({
    required SmsScanTrigger trigger,
    Duration attemptCooldown =
        FinanceSmsInboxScanner.defaultLifecycleAutoSyncCooldown,
  }) async {
    final nowUtc = _nowUtcProvider().toUtc();
    DateTime? baselineUtc;
    try {
      baselineUtc = await _repository.ensureSmsSyncBaseline(nowUtc);
    } catch (_) {}

    final service = _smsInboxService;
    if (service == null || _isDisposed) {
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        skippedBecausePermission: true,
        syncBaselineUtc: baselineUtc,
      );
    }
    if (_inFlightSmsScanFuture != null) {
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        skippedBecauseLocked: true,
        syncBaselineUtc: baselineUtc,
      );
    }

    try {
      final status = await service.getPermissionStatus();
      final receiveStatus = await service.getReceivePermissionStatus();
      var checkpoint = await _repository.getSmsScanCheckpointState();
      if (_isDisposed) {
        return SmsInboxScanResult(
          trigger: trigger,
          executed: false,
          skippedBecauseFresh: true,
          syncBaselineUtc: checkpoint.syncBaselineUtc ?? baselineUtc,
        );
      }

      if (status != DeviceSmsPermissionStatus.granted) {
        if (status != DeviceSmsPermissionStatus.unavailable) {
          final nextStatus = checkpoint.permissionPreviouslyGranted
              ? SmsSyncStatus.permissionRevoked
              : (checkpoint.permissionAsked
                  ? SmsSyncStatus.permissionDenied
                  : SmsSyncStatus.idle);
          if (checkpoint.syncStatus != nextStatus) {
            await _repository.updateSmsSyncMetadata(syncStatus: nextStatus);
            checkpoint = await _repository.getSmsScanCheckpointState();
          }
          await _emitSyncHealth(
            permissionStatus: status,
            checkpoint: checkpoint,
            nowUtc: nowUtc,
          );
        }
        if (!_isDisposed) {
          _state = _state.copyWith(
            smsPermissionStatus: status,
            smsReceivePermissionStatus: receiveStatus,
            smsScanCheckpoint: checkpoint,
          );
          notifyListeners();
        }
        await _reconcileDailySchedule(
          permissionStatus: status,
          checkpoint: checkpoint,
        );
        return SmsInboxScanResult(
          trigger: trigger,
          executed: false,
          skippedBecausePermission: true,
          syncBaselineUtc: checkpoint.syncBaselineUtc ?? baselineUtc,
          checkpointBeforeUtc: checkpoint.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpoint.lastProcessedReceivedAtUtc,
          syncStatus: checkpoint.syncStatus,
        );
      }

      if (!checkpoint.permissionPreviouslyGranted) {
        await _repository.updateSmsSyncMetadata(
          permissionPreviouslyGranted: true,
        );
        checkpoint = await _repository.getSmsScanCheckpointState();
      }

      await _reconcileDailySchedule(
        permissionStatus: status,
        checkpoint: checkpoint,
      );

      final shouldScan = FinanceSmsInboxScanner.shouldRunLifecycleAutoSync(
        isPermissionGranted: true,
        checkpoint: checkpoint,
        nowUtc: nowUtc,
        trigger: trigger,
        attemptCooldown: attemptCooldown,
      );
      if (!shouldScan) {
        if (!_isDisposed) {
          _state = _state.copyWith(
            smsPermissionStatus: status,
            smsReceivePermissionStatus: receiveStatus,
            smsScanCheckpoint: checkpoint,
          );
          notifyListeners();
        }
        await _emitSyncHealth(
          permissionStatus: status,
          checkpoint: checkpoint,
          nowUtc: nowUtc,
        );
        return SmsInboxScanResult(
          trigger: trigger,
          executed: false,
          skippedBecauseFresh: true,
          syncBaselineUtc: checkpoint.syncBaselineUtc ?? baselineUtc,
          checkpointBeforeUtc: checkpoint.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpoint.lastProcessedReceivedAtUtc,
          syncStatus: checkpoint.syncStatus,
        );
      }

      return _runLockedInboxScan(
        trigger: trigger,
        acquireNativeLock: true,
      );
    } catch (_) {
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        syncBaselineUtc: baselineUtc,
        syncStatus: SmsSyncStatus.failed,
        errorMessage: 'Unable to check automatic SMS sync status.',
      );
    }
  }

  Future<SmsInboxScanResult> runForegroundCatchUpSmsScanIfNeeded() async {
    final service = _smsInboxService;
    if (service == null || _isDisposed) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.foregroundCatchUp,
        executed: false,
        skippedBecausePermission: true,
      );
    }
    if (_inFlightSmsScanFuture != null) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.foregroundCatchUp,
        executed: false,
        skippedBecauseLocked: true,
      );
    }

    try {
      final status = await service.getPermissionStatus();
      final receiveStatus = await service.getReceivePermissionStatus();
      final checkpoint = await _repository.getSmsScanCheckpointState();
      if (_isDisposed) {
        return const SmsInboxScanResult(
          trigger: SmsScanTrigger.foregroundCatchUp,
          executed: false,
          skippedBecauseFresh: true,
        );
      }

      if (status != _state.smsPermissionStatus ||
          receiveStatus != _state.smsReceivePermissionStatus ||
          checkpoint.lastProcessedReceivedAtUtc !=
              _state.smsScanCheckpoint.lastProcessedReceivedAtUtc ||
          checkpoint.lastSuccessUtc !=
              _state.smsScanCheckpoint.lastSuccessUtc ||
          checkpoint.syncBaselineUtc !=
              _state.smsScanCheckpoint.syncBaselineUtc ||
          checkpoint.dailyScanEnabled !=
              _state.smsScanCheckpoint.dailyScanEnabled) {
        _state = _state.copyWith(
          smsPermissionStatus: status,
          smsReceivePermissionStatus: receiveStatus,
          smsScanCheckpoint: checkpoint,
        );
        notifyListeners();
      }

      await _reconcileDailySchedule(
        permissionStatus: status,
        checkpoint: checkpoint,
      );

      if (status != DeviceSmsPermissionStatus.granted) {
        return SmsInboxScanResult(
          trigger: SmsScanTrigger.foregroundCatchUp,
          executed: false,
          skippedBecausePermission: true,
          syncBaselineUtc: checkpoint.syncBaselineUtc,
          checkpointBeforeUtc: checkpoint.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpoint.lastProcessedReceivedAtUtc,
        );
      }

      final shouldScan = FinanceSmsInboxScanner.shouldRunForegroundCatchUp(
        isPermissionGranted: true,
        checkpoint: checkpoint,
        nowUtc: _nowUtcProvider(),
      );
      if (!shouldScan) {
        return SmsInboxScanResult(
          trigger: SmsScanTrigger.foregroundCatchUp,
          executed: false,
          skippedBecauseFresh: true,
          syncBaselineUtc: checkpoint.syncBaselineUtc,
          checkpointBeforeUtc: checkpoint.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpoint.lastProcessedReceivedAtUtc,
        );
      }

      return _runLockedInboxScan(
        trigger: SmsScanTrigger.foregroundCatchUp,
        acquireNativeLock: true,
      );
    } catch (_) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.foregroundCatchUp,
        executed: false,
        errorMessage: 'Unable to check foreground SMS catch-up.',
      );
    }
  }

  Future<bool> runBackgroundWorkerSmsScan() async {
    final res = await _runLockedInboxScan(
      trigger: SmsScanTrigger.backgroundWorker,
      acquireNativeLock: false,
    );
    return res.errorMessage == null;
  }

  /// Processes a single incoming Android `SMS_RECEIVED` broadcast event using
  /// the existing Stage 5 parser, draft storage, and deduplication rules.
  ///
  /// Serializes behind any active inbox scan and intentionally preserves the
  /// full-scan inbox checkpoint (`advanceCheckpoint: false`,
  /// `recordCompletionSuccess: false`) so earlier missed messages remain
  /// discoverable by daily WorkManager and foreground catch-up scans. Never
  /// schedules periodic WorkManager jobs.
  Future<SmsInboxScanResult> processIncomingSmsEvent({
    RawDeviceSmsMessage? message,
    DateTime? fallbackEventReceivedAtUtc,
    bool fallbackToInbox = false,
    bool acquireNativeLock = true,
  }) async {
    while (_inFlightSmsScanFuture != null) {
      final active = _inFlightSmsScanFuture;
      if (active != null) {
        try {
          await active;
        } catch (_) {}
      }
      if (_isDisposed) {
        return const SmsInboxScanResult(
          trigger: SmsScanTrigger.incomingBroadcast,
          executed: false,
          skippedBecauseLocked: true,
        );
      }
    }

    final future = _executeIncomingSmsEvent(
      message: message,
      fallbackEventReceivedAtUtc: fallbackEventReceivedAtUtc,
      fallbackToInbox: fallbackToInbox,
      acquireNativeLock: acquireNativeLock,
    );
    _inFlightSmsScanFuture = future;
    return future.whenComplete(() {
      if (identical(_inFlightSmsScanFuture, future)) {
        _inFlightSmsScanFuture = null;
      }
    });
  }

  Future<SmsInboxScanResult> _executeIncomingSmsEvent({
    RawDeviceSmsMessage? message,
    DateTime? fallbackEventReceivedAtUtc,
    required bool fallbackToInbox,
    required bool acquireNativeLock,
  }) async {
    final service = _smsInboxService;
    if (service == null || _isDisposed) {
      return const SmsInboxScanResult(
        trigger: SmsScanTrigger.incomingBroadcast,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    final receiveStatus = await service.getReceivePermissionStatus();
    final readStatus = await service.getPermissionStatus();
    final checkpointBefore = await _repository.getSmsScanCheckpointState();
    if (receiveStatus != DeviceSmsPermissionStatus.granted) {
      if (!_isDisposed) {
        _state = _state.copyWith(
          smsPermissionStatus: readStatus,
          smsReceivePermissionStatus: receiveStatus,
          smsScanCheckpoint: checkpointBefore,
        );
        notifyListeners();
      }
      return SmsInboxScanResult(
        trigger: SmsScanTrigger.incomingBroadcast,
        executed: false,
        skippedBecausePermission: true,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
      );
    }

    if (acquireNativeLock) {
      final acquired = await service.tryAcquireScanLock();
      if (!acquired) {
        return SmsInboxScanResult(
          trigger: SmsScanTrigger.incomingBroadcast,
          executed: false,
          skippedBecauseLocked: true,
          checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        );
      }
    }

    DateTime? windowStartUtc;
    try {
      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: true,
          smsPermissionStatus: readStatus,
          smsReceivePermissionStatus: receiveStatus,
          smsScanCheckpoint: checkpointBefore,
          clearError: true,
        );
        notifyListeners();
      }

      final nowUtc = _nowUtcProvider().toUtc();
      final List<SmsInboxMessage> inboxMessages;
      if (!fallbackToInbox &&
          message != null &&
          message.body.trim().isNotEmpty) {
        inboxMessages = <SmsInboxMessage>[
          SmsInboxMessage(
            deviceMessageId: message.deviceMessageId,
            senderAddress: message.senderAddress,
            body: message.body,
            receivedAtUtc: message.receivedAtUtc,
          ),
        ];
      } else {
        if (readStatus != DeviceSmsPermissionStatus.granted) {
          if (!_isDisposed) {
            _state = _state.copyWith(
              isSmsScanning: false,
              smsPermissionStatus: readStatus,
              smsReceivePermissionStatus: receiveStatus,
            );
            notifyListeners();
          }
          return SmsInboxScanResult(
            trigger: SmsScanTrigger.incomingBroadcast,
            executed: false,
            skippedBecausePermission: true,
            checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
            checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
          );
        }

        final eventUtc =
            (fallbackEventReceivedAtUtc ?? message?.receivedAtUtc ?? nowUtc)
                .toUtc();
        windowStartUtc =
            FinanceSmsInboxScanner.computeIncomingEventFallbackWindowStartUtc(
          eventReceivedAtUtc: eventUtc,
          checkpointUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        );
        final rawMessages = await service.readInboxMessages(
          sinceUtc: windowStartUtc,
        );
        final hasCandidateNearEvent = rawMessages.any(
          (m) => !m.receivedAtUtc.isBefore(
            eventUtc.subtract(const Duration(minutes: 2)),
          ),
        );
        if (!hasCandidateNearEvent) {
          final retryResult = SmsInboxScanResult(
            trigger: SmsScanTrigger.incomingBroadcast,
            executed: false,
            windowStartUtc: windowStartUtc,
            checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
            checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
            errorMessage:
                'Incoming SMS not yet visible in device inbox; retry pending.',
          );
          if (!_isDisposed) {
            _state = _state.copyWith(
              isSmsScanning: false,
              lastSmsScanResult: retryResult,
            );
            notifyListeners();
          }
          return retryResult;
        }
        inboxMessages = rawMessages
            .map(
              (m) => SmsInboxMessage(
                deviceMessageId: m.deviceMessageId,
                senderAddress: m.senderAddress,
                body: m.body,
                receivedAtUtc: m.receivedAtUtc,
              ),
            )
            .toList(growable: false);
      }

      final committed = await _repository.importInboxSmsBatchWithCheckpoint(
        messages: inboxMessages,
        completedAtUtc: nowUtc,
        advanceCheckpoint: false,
        recordCompletionSuccess: false,
      );

      if (committed.batch.importedDrafts.isNotEmpty) {
        if (_onSmsDraftsImported != null) {
          try {
            await _onSmsDraftsImported(committed.batch.importedDrafts);
          } catch (_) {
            // Review-reopen errors never fail committed SMS persistence.
          }
        }
        if (_onSmsDraftsPersisted != null) {
          try {
            await _onSmsDraftsPersisted(committed.batch.importedDrafts);
          } catch (_) {
            // Notification delivery errors never fail committed SMS persistence.
          }
        }
      }

      if (!_isDisposed) {
        await _hydrateState();
      }

      final result = SmsInboxScanResult(
        trigger: SmsScanTrigger.incomingBroadcast,
        executed: true,
        scannedMessageCount: inboxMessages.length,
        importedCount: committed.batch.importedCount,
        unrecognizedCount: committed.batch.unrecognizedCount,
        duplicateCount: committed.batch.duplicateCount,
        ignoredCount: committed.batch.ignoredCount,
        windowStartUtc: windowStartUtc,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: committed.updatedCheckpointUtc ??
            checkpointBefore.lastProcessedReceivedAtUtc,
      );

      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: false,
          smsPermissionStatus: readStatus,
          smsReceivePermissionStatus: receiveStatus,
          lastSmsScanResult: result,
          clearError: true,
        );
        notifyListeners();
      }
      return result;
    } catch (_) {
      final failResult = SmsInboxScanResult(
        trigger: SmsScanTrigger.incomingBroadcast,
        executed: false,
        windowStartUtc: windowStartUtc,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        errorMessage: 'Unable to process incoming SMS alert.',
      );
      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: false,
          lastSmsScanResult: failResult,
          errorMessage: failResult.errorMessage,
        );
        notifyListeners();
      }
      return failResult;
    } finally {
      if (acquireNativeLock) {
        try {
          await service.releaseScanLock();
        } catch (_) {}
      }
    }
  }

  Future<SmsInboxScanResult> _runLockedInboxScan({
    required SmsScanTrigger trigger,
    required bool acquireNativeLock,
  }) {
    if (_inFlightSmsScanFuture != null) {
      return Future<SmsInboxScanResult>.value(
        SmsInboxScanResult(
          trigger: trigger,
          executed: false,
          skippedBecauseLocked: true,
          checkpointBeforeUtc:
              _state.smsScanCheckpoint.lastProcessedReceivedAtUtc,
          checkpointAfterUtc:
              _state.smsScanCheckpoint.lastProcessedReceivedAtUtc,
        ),
      );
    }

    final future = _executeInboxScan(
      trigger: trigger,
      acquireNativeLock: acquireNativeLock,
    );
    _inFlightSmsScanFuture = future;
    return future.whenComplete(() {
      if (identical(_inFlightSmsScanFuture, future)) {
        _inFlightSmsScanFuture = null;
      }
    });
  }

  Future<SmsInboxScanResult> _executeInboxScan({
    required SmsScanTrigger trigger,
    required bool acquireNativeLock,
  }) async {
    final service = _smsInboxService;
    if (service == null || _isDisposed) {
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        skippedBecausePermission: true,
      );
    }

    final permissionStatus = await service.getPermissionStatus();
    if (permissionStatus != DeviceSmsPermissionStatus.granted) {
      final receiveStatus = await service.getReceivePermissionStatus();
      var checkpoint = await _repository.getSmsScanCheckpointState();
      if (permissionStatus != DeviceSmsPermissionStatus.unavailable) {
        final nextStatus = checkpoint.permissionPreviouslyGranted
            ? SmsSyncStatus.permissionRevoked
            : (checkpoint.permissionAsked
                ? SmsSyncStatus.permissionDenied
                : SmsSyncStatus.idle);
        if (checkpoint.syncStatus != nextStatus) {
          await _repository.updateSmsSyncMetadata(syncStatus: nextStatus);
          checkpoint = await _repository.getSmsScanCheckpointState();
        }
        await _emitSyncHealth(
          permissionStatus: permissionStatus,
          checkpoint: checkpoint,
          nowUtc: _nowUtcProvider().toUtc(),
        );
      }
      if (!_isDisposed) {
        _state = _state.copyWith(
          smsPermissionStatus: permissionStatus,
          smsReceivePermissionStatus: receiveStatus,
          smsScanCheckpoint: checkpoint,
        );
        notifyListeners();
      }
      await _reconcileDailySchedule(
        permissionStatus: permissionStatus,
        checkpoint: checkpoint,
      );
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        skippedBecausePermission: true,
        syncBaselineUtc: checkpoint.syncBaselineUtc,
        checkpointBeforeUtc: checkpoint.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: checkpoint.lastProcessedReceivedAtUtc,
        syncStatus: checkpoint.syncStatus,
      );
    }

    final checkpointBefore = await _repository.getSmsScanCheckpointState();
    if (trigger == SmsScanTrigger.backgroundWorker &&
        !checkpointBefore.dailyScanEnabled) {
      await _reconcileDailySchedule(
        permissionStatus: permissionStatus,
        checkpoint: checkpointBefore,
      );
      return SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        skippedBecauseFresh: true,
        syncBaselineUtc: checkpointBefore.syncBaselineUtc,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        syncStatus: checkpointBefore.syncStatus,
      );
    }

    if (acquireNativeLock) {
      final acquired = await service.tryAcquireScanLock();
      if (!acquired) {
        return SmsInboxScanResult(
          trigger: trigger,
          executed: false,
          skippedBecauseLocked: true,
          syncBaselineUtc: checkpointBefore.syncBaselineUtc,
          checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
          checkpointAfterUtc: checkpointBefore.lastProcessedReceivedAtUtc,
          syncStatus: checkpointBefore.syncStatus,
        );
      }
    }

    DateTime? windowStartUtc;
    DateTime? syncBaselineUtc = checkpointBefore.syncBaselineUtc;
    final recoveredFromInterruption = checkpointBefore.scanInProgress ||
        checkpointBefore.syncStatus == SmsSyncStatus.interrupted;
    try {
      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: true,
          smsPermissionStatus: permissionStatus,
          smsScanCheckpoint: checkpointBefore,
          clearError: true,
        );
        notifyListeners();
      }

      final nowUtc = _nowUtcProvider().toUtc();
      syncBaselineUtc ??= await _repository.ensureSmsSyncBaseline(nowUtc);
      await _repository.recordSmsScanAttempt(nowUtc);
      await _repository.updateSmsSyncMetadata(
        syncStatus: SmsSyncStatus.syncing,
        scanInProgress: true,
        permissionPreviouslyGranted: true,
      );

      // Preserve legacy 7-day lookback when an existing test/install already
      // called computeInboxReadWindowStartUtc with no persisted baseline prior
      // to this scan. Only pass syncBaselineUtc when it was persisted before
      // this scan started (so delayed permission grants never lose history!).
      final effectiveBaseline = checkpointBefore.syncBaselineUtc;
      windowStartUtc = FinanceSmsInboxScanner.computeInboxReadWindowStartUtc(
        checkpointUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        syncBaselineUtc: effectiveBaseline,
        nowUtc: nowUtc,
      );

      var pageStartUtc = windowStartUtc;
      var totalScanned = 0;
      var totalImported = 0;
      var totalUnrecognized = 0;
      var totalDuplicate = 0;
      var totalIgnored = 0;
      var hasMoreBacklog = false;
      DateTime? earliestSeenUtc;
      DateTime? latestCheckpointUtc =
          checkpointBefore.lastProcessedReceivedAtUtc;
      final allImportedDrafts = <FinanceSmsDraftModel>[];

      for (var batchIdx = 0;
          batchIdx < FinanceSmsInboxScanner.defaultMaxBatchesPerScan;
          batchIdx++) {
        final rawMessages = await service.readInboxMessages(
          sinceUtc: pageStartUtc,
          limit: FinanceSmsInboxScanner.defaultInboxBatchSize,
        );
        final inboxMessages = rawMessages
            .map(
              (m) => SmsInboxMessage(
                deviceMessageId: m.deviceMessageId,
                senderAddress: m.senderAddress,
                body: m.body,
                receivedAtUtc: m.receivedAtUtc,
              ),
            )
            .toList(growable: false);

        if (inboxMessages.isNotEmpty) {
          final sorted =
              FinanceSmsInboxScanner.sortMessagesChronologically(inboxMessages);
          final firstMsgTime = sorted.first.receivedAtUtc.toUtc();
          if (earliestSeenUtc == null ||
              firstMsgTime.isBefore(earliestSeenUtc)) {
            earliestSeenUtc = firstMsgTime;
          }
        }

        final committed = await _repository.importInboxSmsBatchWithCheckpoint(
          messages: inboxMessages,
          completedAtUtc: nowUtc,
          advanceCheckpoint: true,
          recordCompletionSuccess: true,
        );

        totalScanned += inboxMessages.length;
        totalImported += committed.batch.importedCount;
        totalUnrecognized += committed.batch.unrecognizedCount;
        totalDuplicate += committed.batch.duplicateCount;
        totalIgnored += committed.batch.ignoredCount;
        latestCheckpointUtc =
            committed.updatedCheckpointUtc ?? latestCheckpointUtc;
        allImportedDrafts.addAll(committed.batch.importedDrafts);

        final hitBatchCap =
            rawMessages.length >= FinanceSmsInboxScanner.defaultInboxBatchSize;
        if (!hitBatchCap) {
          hasMoreBacklog = false;
          break;
        }
        if (batchIdx == FinanceSmsInboxScanner.defaultMaxBatchesPerScan - 1) {
          hasMoreBacklog = true;
          break;
        }
        final nextPageStart = committed.updatedCheckpointUtc;
        if (nextPageStart == null || !nextPageStart.isAfter(pageStartUtc)) {
          // Guard against identical-timestamp bursts causing an infinite loop.
          hasMoreBacklog = true;
          break;
        }
        pageStartUtc = nextPageStart;
      }

      final olderHistoryLimited = checkpointBefore.olderHistoryLimited ||
          FinanceSmsInboxScanner.detectOlderHistoryPossiblyMissing(
            syncBaselineUtc: checkpointBefore.syncBaselineUtc,
            priorCheckpointUtc: checkpointBefore.lastProcessedReceivedAtUtc,
            earliestReturnedMessageUtc: earliestSeenUtc,
            nowUtc: nowUtc,
          );
      final finalSyncStatus =
          hasMoreBacklog ? SmsSyncStatus.behind : SmsSyncStatus.ok;

      await _repository.updateSmsSyncMetadata(
        syncStatus: finalSyncStatus,
        scanInProgress: false,
        consecutiveFailureCount: 0,
        clearLastErrorSummary: true,
        olderHistoryLimited: olderHistoryLimited,
        earliestScannedMessageUtc: earliestSeenUtc,
        hasBacklogRemaining: hasMoreBacklog,
        permissionPreviouslyGranted: true,
      );

      if (allImportedDrafts.isNotEmpty) {
        if (_onSmsDraftsImported != null) {
          try {
            await _onSmsDraftsImported(allImportedDrafts);
          } catch (_) {
            // Review-reopen errors never fail committed SMS persistence.
          }
        }
        if (_onSmsDraftsPersisted != null) {
          try {
            await _onSmsDraftsPersisted(allImportedDrafts);
          } catch (_) {
            // Notification delivery errors never fail committed SMS persistence.
          }
        }
      }

      if (trigger != SmsScanTrigger.backgroundWorker) {
        await _reconcileDailySchedule(
          permissionStatus: permissionStatus,
          checkpoint: checkpointBefore,
        );
      }

      if (!_isDisposed) {
        await _hydrateState();
      }

      final updatedCheckpoint = await _repository.getSmsScanCheckpointState();
      await _emitSyncHealth(
        permissionStatus: permissionStatus,
        checkpoint: updatedCheckpoint,
        nowUtc: nowUtc,
      );

      final result = SmsInboxScanResult(
        trigger: trigger,
        executed: true,
        scannedMessageCount: totalScanned,
        importedCount: totalImported,
        unrecognizedCount: totalUnrecognized,
        duplicateCount: totalDuplicate,
        ignoredCount: totalIgnored,
        syncBaselineUtc: syncBaselineUtc,
        windowStartUtc: windowStartUtc,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: latestCheckpointUtc,
        hasMoreBacklog: hasMoreBacklog,
        olderHistoryLimited: olderHistoryLimited,
        recoveredFromInterruption: recoveredFromInterruption,
        syncStatus: finalSyncStatus,
      );

      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: false,
          smsScanCheckpoint: updatedCheckpoint,
          lastSmsScanResult: result,
          clearError: true,
        );
        notifyListeners();
      }
      return result;
    } catch (_) {
      final nextFailureCount = checkpointBefore.consecutiveFailureCount + 1;
      const sanitizedError =
          'Unable to complete SMS inbox scan. Your saved data and checkpoint were preserved.';
      try {
        await _repository.updateSmsSyncMetadata(
          syncStatus: SmsSyncStatus.failed,
          scanInProgress: false,
          consecutiveFailureCount: nextFailureCount,
          lastErrorSummary: sanitizedError,
        );
      } catch (_) {}
      SmsScanCheckpointState? latestCheckpoint;
      try {
        latestCheckpoint = await _repository.getSmsScanCheckpointState();
      } catch (_) {}
      if (latestCheckpoint != null) {
        await _emitSyncHealth(
          permissionStatus: permissionStatus,
          checkpoint: latestCheckpoint,
          nowUtc: _nowUtcProvider().toUtc(),
        );
      }
      final failResult = SmsInboxScanResult(
        trigger: trigger,
        executed: false,
        syncBaselineUtc: syncBaselineUtc,
        windowStartUtc: windowStartUtc,
        checkpointBeforeUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        checkpointAfterUtc: latestCheckpoint?.lastProcessedReceivedAtUtc ??
            checkpointBefore.lastProcessedReceivedAtUtc,
        recoveredFromInterruption: recoveredFromInterruption,
        syncStatus: SmsSyncStatus.failed,
        errorMessage: 'Unable to complete SMS inbox scan.',
      );
      if (!_isDisposed) {
        _state = _state.copyWith(
          isSmsScanning: false,
          smsScanCheckpoint: latestCheckpoint ?? _state.smsScanCheckpoint,
          lastSmsScanResult: failResult,
          errorMessage: failResult.errorMessage,
        );
        notifyListeners();
      }
      return failResult;
    } finally {
      if (acquireNativeLock) {
        try {
          await service.releaseScanLock();
        } catch (_) {}
      }
    }
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    super.dispose();
  }
}
