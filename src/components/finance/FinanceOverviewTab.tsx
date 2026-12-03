import React, { useMemo, useState } from 'react';
import {
  AlertTriangle,
  ArrowDownLeft,
  ArrowRight,
  ArrowUpRight,
  Calendar,
  ChevronDown,
  ChevronRight,
  CreditCard,
  Landmark,
  MessageSquareText,
  PiggyBank,
  Plus,
  ShieldAlert,
  Smartphone,
  Wallet,
  X,
} from 'lucide-react';
import {
  Account,
  AccountSubType,
  AvailableToSpendBreakdownV7,
  calculateCanonicalCategorySpendV7,
  calculatePeriodComparisonReportV7,
  calculateV7AccountBalance,
  classifyAllJournalEntries,
  classifyCurrencyCode,
  formatCurrencyCents,
  getAccountSubType,
  isEtbCurrency,
  JournalEntry,
  normalizeCurrencyCode,
  Posting,
  resolveReportPeriodWithComparisonV7,
  SimpleTransaction,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { CalendarDate } from '../../domain/date';
import { formatBirr } from '../../domain/financialEngine';
import { AccountReconciliationSummary } from '../../domain/financeReconciliation';
import {
  ComposerKind,
  FinanceV7TabRequest,
  formatDualDateLabel,
} from './financeV7Types';
import {
  DaywellButton,
  DaywellCard,
  DaywellIconButton,
  DaywellProgressBar,
  DaywellSectionHeader,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

interface FinanceOverviewTabProps {
  accounts: Account[];
  categories: TransactionCategory[];
  entries: JournalEntry[];
  postings: Posting[];
  simpleTransactions: SimpleTransaction[];
  breakdown: AvailableToSpendBreakdownV7;
  planningPeriodEnd: string | null;
  onChangePlanningPeriodEnd: (isoDate: string | null) => void;
  onOpenComposer: (kind: ComposerKind) => void;
  onSaveAccount?: (payload: {
    editingAccount?: Account;
    name: string;
    subType: AccountSubType;
    currencyCode: string;
    openingBalanceCents: number;
    openingBalanceDate: string;
  }) => { ok: boolean; error?: string };
  onToggleArchiveAccount?: (accountId: string) => { ok: boolean; error?: string };
  onDeleteAccount?: (accountId: string) => { ok: boolean; error?: string };
  onSaveCategory?: (payload: {
    editingCategory?: TransactionCategory & { parentId?: string };
    name: string;
    type: 'income' | 'expense';
    colorHex: string;
    parentId?: string;
  }) => { ok: boolean; error?: string };
  onToggleArchiveCategory?: (categoryId: string) => void;
  onDeleteCategory?: (categoryId: string) => { ok: boolean; error?: string };
  onNavigateTab: (tab: FinanceV7TabRequest) => void;
  onRequestConfirm?: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
  hasIntegrityNotices?: boolean;
  legacyNoticeDismissed?: boolean;
  onDismissLegacyNotice?: () => void;
  pendingSmsDraftCount?: number;
  onOpenSmsDrafts?: () => void;
  reconciliationSummaries?: AccountReconciliationSummary[];
}

const SUBTYPE_LABELS: Partial<Record<AccountSubType, string>> = {
  bank: 'Bank',
  cash: 'Cash',
  mobile_money: 'Mobile Money',
  savings_vault: 'Savings Vault',
  credit_card: 'Credit Card',
  receivable: 'Receivable',
  legacy_clearing: 'Legacy Clearing',
};

function AccountRowIcon({ subType }: { subType: AccountSubType }) {
  switch (subType) {
    case 'mobile_money':
      return <Smartphone className="w-4 h-4 text-[var(--dw-primary)]" />;
    case 'cash':
      return <Wallet className="w-4 h-4 text-[var(--dw-primary)]" />;
    case 'savings_vault':
      return <PiggyBank className="w-4 h-4 text-[var(--dw-transfer)]" />;
    case 'credit_card':
      return <CreditCard className="w-4 h-4 text-[var(--dw-warning)]" />;
    default:
      return <Landmark className="w-4 h-4 text-[var(--dw-primary)]" />;
  }
}

export function FinanceOverviewTab({
  accounts,
  categories,
  entries,
  postings,
  breakdown,
  planningPeriodEnd,
  onChangePlanningPeriodEnd,
  onOpenComposer,
  onNavigateTab,
  hasIntegrityNotices,
  legacyNoticeDismissed,
  onDismissLegacyNotice,
  pendingSmsDraftCount = 0,
  onOpenSmsDrafts,
  reconciliationSummaries = [],
}: FinanceOverviewTabProps) {
  const [showBreakdownModal, setShowBreakdownModal] = useState(false);
  const [showInlineFormula, setShowInlineFormula] = useState(false);
  const [showMoreActions, setShowMoreActions] = useState(false);
  const [showLegacyArchive, setShowLegacyArchive] = useState(false);
  const [localLegacyNoticeDismissed, setLocalLegacyNoticeDismissed] = useState(() => {
    try {
      return localStorage.getItem('daywell_finance_legacy_non_etb_notice_dismissed_v1') === 'true';
    } catch {
      return false;
    }
  });

  const userAccounts = accounts.filter((a) => !a.isSystem);
  const etbUserAccounts = userAccounts.filter((a) => isEtbCurrency(a.currencyCode));
  const legacyNonEtbAccounts = userAccounts.filter((a) => !isEtbCurrency(a.currencyCode));
  const activeAccounts = etbUserAccounts.filter((a) => !a.isArchived);

  const reconciliationByAccountId = useMemo(
    () => new Map(reconciliationSummaries.map((s) => [s.accountId, s])),
    [reconciliationSummaries]
  );
  const discrepanciesCount = useMemo(
    () => reconciliationSummaries.filter((s) => s.isDiscrepancy).length,
    [reconciliationSummaries]
  );

  const entryClassifications = useMemo(
    () => classifyAllJournalEntries({ accounts, entries, postings }),
    [accounts, entries, postings]
  );
  const legacyNonEtbEntriesCount = useMemo(
    () =>
      entries.filter((e) => {
        const cls = entryClassifications.get(e.id);
        return cls && (cls.status === 'excluded_non_etb' || cls.status === 'mixed_or_ambiguous');
      }).length,
    [entries, entryClassifications]
  );
  const hasLegacyNonEtbRecords =
    legacyNonEtbAccounts.length > 0 ||
    legacyNonEtbEntriesCount > 0 ||
    breakdown.nonEtbAccountCount > 0 ||
    (breakdown.unverifiedAccountCount || 0) > 0 ||
    breakdown.excludedNonEtbEntryCount > 0 ||
    breakdown.currencyReviewEntryCount > 0;
  const isLegacyNoticeDismissed = legacyNoticeDismissed ?? localLegacyNoticeDismissed;

  const handleDismissLegacyNotice = () => {
    setLocalLegacyNoticeDismissed(true);
    try {
      localStorage.setItem('daywell_finance_legacy_non_etb_notice_dismissed_v1', 'true');
    } catch {
      // ignore storage failure
    }
    onDismissLegacyNotice?.();
  };

  // Current month Income / Expense summary & top 3 categories
  const todayIso = useMemo(() => CalendarDate.today().toIsoString(), []);
  const currentPeriod = useMemo(
    () => resolveReportPeriodWithComparisonV7({ mode: 'thisMonth', todayIso }),
    [todayIso]
  );
  const periodSummary = useMemo(
    () =>
      calculatePeriodComparisonReportV7({
        accounts,
        categories,
        entries,
        postings,
        period: currentPeriod,
      }),
    [accounts, categories, entries, postings, currentPeriod]
  );
  const topCategories = useMemo(
    () =>
      calculateCanonicalCategorySpendV7({
        accounts,
        categories,
        entries,
        postings,
        startDate: currentPeriod.currentStart,
        endDate: currentPeriod.currentEnd,
      })
        .rows.slice(0, 3),
    [accounts, categories, entries, postings, currentPeriod]
  );

  const handleOpenDiscrepancyTarget = () => {
    if (pendingSmsDraftCount > 0 && onOpenSmsDrafts) {
      onOpenSmsDrafts();
      return;
    }
    onNavigateTab('accounts');
  };

  return (
    <div className="space-y-5">
      {/* 1. Primary Hero: Available to Spend */}
      <DaywellCard padding="lg" radius="lg" className="space-y-3.5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-sm font-semibold text-[var(--dw-text-primary)]">
              Available to Spend
            </h2>
            <p className="text-xs text-[var(--dw-text-muted)]">
              Safe through {formatDualDateLabel(breakdown.planningPeriodEndIso)}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <label className="flex items-center gap-1.5 text-xs text-[var(--dw-text-secondary)] border border-[var(--dw-border)] rounded-[var(--dw-radius-sm)] px-2.5 py-1.5 bg-[var(--dw-canvas)]">
              <Calendar className="w-3.5 h-3.5 text-[var(--dw-primary)] shrink-0" />
              <span className="whitespace-nowrap">Horizon:</span>
              <input
                type="date"
                value={breakdown.planningPeriodEndIso}
                onChange={(e) => onChangePlanningPeriodEnd(e.target.value || null)}
                className="bg-transparent text-xs font-mono tabular-nums text-[var(--dw-text-primary)] outline-none"
                aria-label="Planning horizon end date"
              />
            </label>
            {planningPeriodEnd && (
              <DaywellButton
                label="Reset Month"
                variant="text"
                size="compact"
                onClick={() => onChangePlanningPeriodEnd(null)}
              />
            )}
          </div>
        </div>

        <div className="flex flex-wrap items-baseline justify-between gap-3">
          <div
            className={`dw-type-numeric-hero font-mono ${
              breakdown.isShortfall ? 'text-[var(--dw-on-expense-container)]' : 'text-[var(--dw-primary)]'
            }`}
          >
            {formatBirr(breakdown.availableToSpendCents)}
          </div>
          <div className="flex items-center gap-2">
            <DaywellButton
              label={showInlineFormula ? 'Hide Details' : 'How it works'}
              variant="text"
              size="compact"
              trailingIcon={
                showInlineFormula ? (
                  <ChevronDown className="w-3.5 h-3.5" />
                ) : (
                  <ChevronRight className="w-3.5 h-3.5" />
                )
              }
              onClick={() => setShowInlineFormula((v) => !v)}
            />
            <DaywellButton
              label="Breakdown"
              variant="outlined"
              size="compact"
              onClick={() => setShowBreakdownModal(true)}
            />
          </div>
        </div>

        {breakdown.prepaidCardCreditCents > 0 && !showInlineFormula && (
          <p className="text-xs text-[var(--dw-text-muted)]">
            Includes Prepaid Card Credit ({formatBirr(breakdown.prepaidCardCreditCents)})
          </p>
        )}

        {showInlineFormula && (
          <div className="pt-3 border-t border-[var(--dw-divider)] space-y-2 text-xs">
            <div className="flex items-center justify-between gap-2">
              <span className="text-[var(--dw-text-secondary)]">Everyday Cash & Bank</span>
              <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-income-container)]">
                {formatBirr(breakdown.liquidCashCents)}
              </span>
            </div>
            {breakdown.prepaidCardCreditCents > 0 && (
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-secondary)]">+ Prepaid Card Credit</span>
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-income-container)]">
                  +{formatBirr(breakdown.prepaidCardCreditCents)}
                </span>
              </div>
            )}
            {breakdown.shortTermCreditOwedCents > 0 && (
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-secondary)]">- Credit Card Owed</span>
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-expense-container)]">
                  {formatBirr(-breakdown.shortTermCreditOwedCents)}
                </span>
              </div>
            )}
            {breakdown.duePayablesCents > 0 && (
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-secondary)]">- Loans / Debts Due Soon</span>
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-expense-container)]">
                  {formatBirr(-breakdown.duePayablesCents)}
                </span>
              </div>
            )}
            {breakdown.dueNonDebtCommitmentsCents > 0 && (
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-secondary)]">- Upcoming Bills</span>
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-warning-container)]">
                  {formatBirr(-breakdown.dueNonDebtCommitmentsCents)}
                </span>
              </div>
            )}
            {breakdown.virtualSavingsReservedCents > 0 && (
              <div className="flex items-center justify-between gap-2">
                <span className="text-[var(--dw-text-secondary)]">- Savings Reserved</span>
                <span className="font-mono tabular-nums font-semibold text-[var(--dw-on-transfer-container)]">
                  {formatBirr(-breakdown.virtualSavingsReservedCents)}
                </span>
              </div>
            )}
            <div className="pt-2 border-t border-[var(--dw-divider)] grid grid-cols-3 gap-2">
              <div>
                <div className="text-[11px] text-[var(--dw-text-muted)]">Net Position</div>
                <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  {formatBirr(breakdown.netFinancialPositionCents)}
                </div>
              </div>
              <div>
                <div className="text-[11px] text-[var(--dw-text-muted)]">Vault Savings</div>
                <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  {formatBirr(breakdown.vaultSavingsCents)}
                </div>
              </div>
              <div>
                <div className="text-[11px] text-[var(--dw-text-muted)]">Owed to You</div>
                <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                  {formatBirr(breakdown.receivablesCents)}
                </div>
              </div>
            </div>
          </div>
        )}
      </DaywellCard>

      {/* 2. Important Financial Alerts */}
      <div className="space-y-2.5">
        {breakdown.isShortfall && (
          <DaywellStatusBanner
            tone="error"
            title="Upcoming Obligations Exceed Cash"
            message={`Bills and dues through ${formatDualDateLabel(
              breakdown.planningPeriodEndIso
            )} exceed available cash by ${formatBirr(-breakdown.availableToSpendCents)}.`}
            actionLabel="Open Planning"
            onActionPressed={() => onNavigateTab('plan')}
          />
        )}

        {pendingSmsDraftCount > 0 && onOpenSmsDrafts && (
          <DaywellStatusBanner
            tone="info"
            title={`${pendingSmsDraftCount} SMS Draft(s) Ready for Review`}
            message="Bank and Telebirr alerts wait for your confirmation before changing balances."
            actionLabel="Review Drafts"
            onActionPressed={onOpenSmsDrafts}
          />
        )}

        {discrepanciesCount > 0 && (
          <DaywellStatusBanner
            tone="warning"
            title="Account Balance Differs from Latest SMS"
            message={`${discrepanciesCount} account(s) show a mismatch between your recorded balance and the newest SMS balance.`}
            actionLabel="Check Balances"
            onActionPressed={handleOpenDiscrepancyTarget}
          />
        )}

        {hasLegacyNonEtbRecords && !isLegacyNoticeDismissed && (
          <DaywellStatusBanner
            tone="info"
            title="Historical Non-ETB Records Preserved"
            message="Daywell Finance operates in ETB. Existing historical non-ETB accounts and entries remain read-only below."
            onDismiss={handleDismissLegacyNotice}
          />
        )}

        {breakdown.unverifiedLegacyPaidCount > 0 && (
          <DaywellStatusBanner
            tone="warning"
            title="Migrated Bills Need Confirmation"
            message={`${breakdown.unverifiedLegacyPaidCount} migrated bill(s) need payment confirmation in Planning.`}
            actionLabel="Review Bills"
            onActionPressed={() => onNavigateTab('plan')}
          />
        )}

        {hasIntegrityNotices && (
          <DaywellStatusBanner
            tone="warning"
            title="Ledger Check Notice"
            message="There is a diagnostic notice in Advanced Tools."
            actionLabel="Inspect"
            onActionPressed={() => onNavigateTab('advanced')}
          />
        )}
      </div>

      {/* 3. Everyday Actions */}
      <div className="space-y-2">
        <div className="flex flex-wrap items-center gap-2">
          <DaywellButton
            label="Record Expense"
            variant="primary"
            size="compact"
            leadingIcon={<ArrowUpRight className="w-4 h-4" />}
            onClick={() => onOpenComposer('expense')}
          />
          <DaywellButton
            label="Record Income"
            variant="secondary"
            size="compact"
            leadingIcon={<ArrowDownLeft className="w-4 h-4" />}
            onClick={() => onOpenComposer('income')}
          />
          <DaywellButton
            label="Transfer"
            variant="outlined"
            size="compact"
            leadingIcon={<ArrowRight className="w-4 h-4" />}
            onClick={() => onOpenComposer('transfer')}
          />
          {onOpenSmsDrafts && (
            <DaywellButton
              label={pendingSmsDraftCount > 0 ? `SMS Drafts (${pendingSmsDraftCount})` : 'SMS Drafts'}
              variant={pendingSmsDraftCount > 0 ? 'secondary' : 'outlined'}
              size="compact"
              leadingIcon={<MessageSquareText className="w-4 h-4" />}
              onClick={onOpenSmsDrafts}
            />
          )}
          <DaywellButton
            label={showMoreActions ? 'Less' : 'More Entry Types'}
            variant="text"
            size="compact"
            onClick={() => setShowMoreActions((v) => !v)}
          />
        </div>

        {showMoreActions && (
          <div className="flex flex-wrap gap-2 pt-1">
            <DaywellButton
              label="Split Expense"
              variant="outlined"
              size="compact"
              onClick={() => onOpenComposer('split')}
            />
            <DaywellButton
              label="Lend Money"
              variant="outlined"
              size="compact"
              onClick={() => onOpenComposer('lend')}
            />
            <DaywellButton
              label="Borrow Money"
              variant="outlined"
              size="compact"
              onClick={() => onOpenComposer('borrow')}
            />
          </div>
        )}
      </div>

      {/* 4. This Month Summary & Concise Spending */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <DaywellCard padding="lg" radius="lg" className="space-y-3">
          <div className="flex items-center justify-between gap-2">
            <div>
              <h3 className="text-sm font-semibold text-[var(--dw-text-primary)]">
                This Month Summary
              </h3>
              <p className="text-xs text-[var(--dw-text-muted)]">{currentPeriod.label}</p>
            </div>
            <DaywellButton
              label="Full Reports"
              variant="text"
              size="compact"
              onClick={() => onNavigateTab('reports')}
            />
          </div>

          <div className="grid grid-cols-3 gap-2.5 text-xs">
            <div className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)]">
              <div className="text-[11px] text-[var(--dw-text-muted)]">Income</div>
              <div className="font-mono tabular-nums font-bold text-[var(--dw-on-income-container)] mt-0.5">
                {formatBirr(periodSummary.occurrenceIncome.currentCents)}
              </div>
            </div>
            <div className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)]">
              <div className="text-[11px] text-[var(--dw-text-muted)]">Expenses</div>
              <div className="font-mono tabular-nums font-bold text-[var(--dw-on-expense-container)] mt-0.5">
                {formatBirr(periodSummary.occurrenceExpense.currentCents)}
              </div>
            </div>
            <div className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)]">
              <div className="text-[11px] text-[var(--dw-text-muted)]">Net</div>
              <div
                className={`font-mono tabular-nums font-bold mt-0.5 ${
                  periodSummary.occurrenceNet.currentCents >= 0
                    ? 'text-[var(--dw-on-income-container)]'
                    : 'text-[var(--dw-on-expense-container)]'
                }`}
              >
                {periodSummary.occurrenceNet.currentCents >= 0 ? '+' : ''}
                {formatBirr(periodSummary.occurrenceNet.currentCents)}
              </div>
            </div>
          </div>

          {topCategories.length > 0 && (
            <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)]">
                Top Spending Categories
              </div>
              {topCategories.map((row) => (
                <div key={row.categoryId} className="space-y-1 text-xs">
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-medium text-[var(--dw-text-primary)] truncate">
                      {row.categoryName}
                    </span>
                    <span className="font-mono tabular-nums text-[var(--dw-text-secondary)]">
                      {formatBirr(row.rollupCents)} ({row.sharePercent}%)
                    </span>
                  </div>
                  <DaywellProgressBar value={row.sharePercent} label={row.categoryName} />
                </div>
              ))}
            </div>
          )}
        </DaywellCard>

        {/* 5. Accounts Snapshot */}
        <DaywellCard padding="lg" radius="lg" className="space-y-3">
          <DaywellSectionHeader
            title="Accounts"
            count={activeAccounts.length}
            actionLabel="Manage"
            onActionPressed={() => onNavigateTab('accounts')}
          />

          {activeAccounts.length === 0 ? (
            <div className="py-4 text-center space-y-2">
              <p className="text-xs text-[var(--dw-text-muted)]">
                No active accounts yet. Add CBE, BOA, Telebirr, or Cash in Accounts.
              </p>
              <DaywellButton
                label="Go to Accounts"
                variant="outlined"
                size="compact"
                leadingIcon={<Plus className="w-3.5 h-3.5" />}
                onClick={() => onNavigateTab('accounts')}
              />
            </div>
          ) : (
            <div className="divide-y divide-[var(--dw-divider)]">
              {activeAccounts.slice(0, 6).map((acc) => {
                const sub = getAccountSubType(acc);
                const bal = calculateV7AccountBalance(acc, postings, entries);
                const rec = reconciliationByAccountId.get(acc.id);
                const isCardCredit = sub === 'credit_card' && bal < 0;
                const isCardOwed = sub === 'credit_card' && bal > 0;
                return (
                  <button
                    key={acc.id}
                    type="button"
                    onClick={() => onNavigateTab('accounts')}
                    className="w-full py-2.5 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)]/60 rounded-[var(--dw-radius-sm)] px-1 cursor-pointer"
                  >
                    <div className="flex items-center gap-2.5 min-w-0">
                      <AccountRowIcon subType={sub} />
                      <div className="min-w-0">
                        <div className="flex items-center gap-1.5">
                          <span className="text-sm font-medium text-[var(--dw-text-primary)] truncate">
                            {acc.name}
                          </span>
                          {rec?.isDiscrepancy && (
                            <ShieldAlert className="w-3.5 h-3.5 text-[var(--dw-warning)] shrink-0" />
                          )}
                        </div>
                        <span className="text-[11px] text-[var(--dw-text-muted)]">
                          {SUBTYPE_LABELS[sub] || sub}
                        </span>
                      </div>
                    </div>
                    <span
                      className={`text-sm font-semibold font-mono tabular-nums shrink-0 ${
                        isCardOwed
                          ? 'text-[var(--dw-on-expense-container)]'
                          : isCardCredit
                          ? 'text-[var(--dw-on-income-container)]'
                          : 'text-[var(--dw-text-primary)]'
                      }`}
                    >
                      {isCardCredit
                        ? `${formatBirr(-bal)} credit`
                        : isCardOwed
                        ? `${formatBirr(bal)} owed`
                        : formatBirr(bal)}
                    </span>
                  </button>
                );
              })}
              {activeAccounts.length > 6 && (
                <div className="pt-2">
                  <DaywellButton
                    label={`View all ${activeAccounts.length} accounts`}
                    variant="text"
                    size="compact"
                    onClick={() => onNavigateTab('accounts')}
                  />
                </div>
              )}
            </div>
          )}
        </DaywellCard>
      </div>

      {/* 6. Legacy Non-ETB Archive (Read-Only, collapsed by default) */}
      {hasLegacyNonEtbRecords && (
        <DaywellCard padding="md" radius="lg" className="space-y-2">
          <button
            type="button"
            onClick={() => setShowLegacyArchive((v) => !v)}
            aria-expanded={showLegacyArchive}
            className="w-full flex items-center justify-between gap-2 text-left cursor-pointer"
          >
            <div>
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Legacy Non-ETB Archive (Read-Only)
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                {legacyNonEtbAccounts.length} historical account(s) · {legacyNonEtbEntriesCount} ledger entry(ies) preserved separately from ETB totals
              </div>
            </div>
            <span className="text-xs font-semibold text-[var(--dw-primary)]">
              {showLegacyArchive ? 'Hide' : 'Show'}
            </span>
          </button>

          {showLegacyArchive && (
            <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2 text-xs">
              {legacyNonEtbAccounts.map((acc) => {
                const bal = calculateV7AccountBalance(acc, postings, entries);
                const curTier = classifyCurrencyCode(acc.currencyCode);
                const normCode = normalizeCurrencyCode(acc.currencyCode);
                return (
                  <div key={acc.id} className="py-1.5 flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2 min-w-0">
                      <span className="font-semibold text-[var(--dw-text-primary)] truncate">
                        {acc.name}
                      </span>
                      <DaywellStatusBadge
                        tone="warning"
                        showIcon={false}
                        label={curTier === 'verified_non_etb' ? `Legacy (${normCode})` : 'Unclassified'}
                      />
                    </div>
                    <span className="font-mono tabular-nums text-[var(--dw-text-secondary)]">
                      {formatCurrencyCents(bal, acc.currencyCode)}
                    </span>
                  </div>
                );
              })}
              <DaywellButton
                label="Manage in Accounts"
                variant="text"
                size="compact"
                onClick={() => onNavigateTab('accounts')}
              />
            </div>
          )}
        </DaywellCard>
      )}

      {/* Breakdown Modal */}
      {showBreakdownModal && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Available to Spend Breakdown"
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <div className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                Available to Spend Breakdown
              </h3>
              <DaywellIconButton
                label="Close breakdown"
                size="compact"
                tone="muted"
                onClick={() => setShowBreakdownModal(false)}
                icon={<X className="w-4 h-4" />}
              />
            </div>
            <div className="space-y-2 text-xs text-[var(--dw-text-primary)]">
              <div className="flex justify-between">
                <span className="text-[var(--dw-text-secondary)]">Spending Horizon</span>
                <span className="font-mono tabular-nums font-semibold">
                  {breakdown.planningPeriodEndIso}
                </span>
              </div>
              <div className="flex justify-between">
                <span>Everyday Cash & Bank</span>
                <span className="font-mono tabular-nums">{formatBirr(breakdown.liquidCashCents)}</span>
              </div>
              <div className="flex justify-between text-[var(--dw-on-income-container)]">
                <span>+ Prepaid Card Credit</span>
                <span className="font-mono tabular-nums">{formatBirr(breakdown.prepaidCardCreditCents)}</span>
              </div>
              <div className="flex justify-between text-[var(--dw-on-expense-container)]">
                <span>- Credit Card Owed</span>
                <span className="font-mono tabular-nums">{formatBirr(-breakdown.shortTermCreditOwedCents)}</span>
              </div>
              <div className="flex justify-between text-[var(--dw-on-expense-container)]">
                <span>- Loans / Debts Due Soon</span>
                <span className="font-mono tabular-nums">{formatBirr(-breakdown.duePayablesCents)}</span>
              </div>
              <div className="flex justify-between text-[var(--dw-on-warning-container)]">
                <span>- Upcoming Bills</span>
                <span className="font-mono tabular-nums">{formatBirr(-breakdown.dueNonDebtCommitmentsCents)}</span>
              </div>
              <div className="flex justify-between text-[var(--dw-on-transfer-container)]">
                <span>- Savings Reserved</span>
                <span className="font-mono tabular-nums">{formatBirr(-breakdown.virtualSavingsReservedCents)}</span>
              </div>
              <div className="pt-2 border-t border-[var(--dw-divider)] flex justify-between font-bold text-sm">
                <span>Available to Spend</span>
                <span className="font-mono tabular-nums text-[var(--dw-primary)]">
                  {formatBirr(breakdown.availableToSpendCents)}
                </span>
              </div>
              <div className="pt-2 border-t border-[var(--dw-divider)] space-y-1 text-[11px] text-[var(--dw-text-muted)]">
                <div className="flex justify-between">
                  <span>Protected Vault Savings (separate)</span>
                  <span className="font-mono tabular-nums">{formatBirr(breakdown.vaultSavingsCents)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Money Owed to You (not included until repaid)</span>
                  <span className="font-mono tabular-nums">{formatBirr(breakdown.receivablesCents)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Overall Net Position</span>
                  <span className="font-mono tabular-nums">{formatBirr(breakdown.netFinancialPositionCents)}</span>
                </div>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
