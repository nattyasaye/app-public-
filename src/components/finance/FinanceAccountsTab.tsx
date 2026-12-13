import React, { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  Archive,
  ArrowDownLeft,
  ArrowRight,
  ArrowUpRight,
  Building2,
  CreditCard,
  Edit3,
  History,
  Landmark,
  MoreVertical,
  PiggyBank,
  Plus,
  RotateCcw,
  ShieldAlert,
  Smartphone,
  Trash2,
  Wallet,
  X,
} from 'lucide-react';
import {
  Account,
  AccountSubType,
  canDeleteSimpleAccount,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
  TransactionCategory,
} from '../../domain/doubleEntryFinance';
import {
  calculateV7AccountBalance,
  classifyAllJournalEntries,
  classifyCurrencyCode,
  formatCurrencyCents,
  getAccountSubType,
  getOpeningBalanceRevisionHistory,
  isEtbCurrency,
  normalizeCurrencyCode,
  OpeningBalanceRevisionItem,
  resolveTransferDisplayEndpoints,
  SharedCommitment,
  SharedCommitmentSettlement,
  summarizeDirectExpense,
  summarizeTransferEntry,
} from '../../domain/financeV7Engine';
import { FinanceSmsDraft } from '../../domain/financeSms';
import { formatBirr } from '../../domain/financialEngine';
import { AccountReconciliationSummary } from '../../domain/financeReconciliation';
import { FinanceTransactionDetailModal } from './FinanceTransactionDetailModal';
import {
  centsToInputText,
  ComposerKind,
  FinanceComposerPrefill,
  FinanceV7Tab,
  formatDualDateLabel,
  tryParseStrictDecimalToCents,
} from './financeV7Types';
import {
  DaywellButton,
  DaywellCard,
  DaywellEmptyState,
  DaywellIconButton,
  DaywellSectionHeader,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

const SUBTYPE_LABELS: Partial<Record<AccountSubType, string>> = {
  bank: 'Bank',
  cash: 'Cash',
  mobile_money: 'Mobile Money',
  savings_vault: 'Savings Vault',
  credit_card: 'Credit Card',
  receivable: 'Receivable',
  legacy_clearing: 'Legacy Clearing',
};

function AccountTypeIcon({ subType }: { subType: AccountSubType }) {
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

export interface FinanceAccountsTabProps {
  accounts: Account[];
  categories: TransactionCategory[];
  entries: JournalEntry[];
  postings: Posting[];
  simpleTransactions: SimpleTransaction[];
  reconciliationSummaries: AccountReconciliationSummary[];
  parties?: Party[];
  debts?: Debt[];
  allocations?: SettlementAllocation[];
  commitments?: SharedCommitment[];
  commitmentSettlements?: SharedCommitmentSettlement[];
  smsDrafts?: FinanceSmsDraft[];
  onSaveAccount: (payload: {
    editingAccount?: Account;
    name: string;
    subType: AccountSubType;
    currencyCode: string;
    openingBalanceCents: number;
    openingBalanceDate: string;
  }) => { ok: boolean; error?: string };
  onToggleArchiveAccount: (accountId: string) => { ok: boolean; error?: string };
  onDeleteAccount: (accountId: string) => { ok: boolean; error?: string };
  onOpenComposer: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onOpenSmsDrafts: () => void;
  onInspectSmsDraft?: (draftId: string) => void;
  onNavigateTab: (tab: FinanceV7Tab) => void;
  onVoidEntry?: (entryId: string, reason: string) => { ok: boolean; error?: string } | void;
  onRestoreEntry?: (entryId: string) => { ok: boolean; error?: string } | void;
  onRefundExpense?: (payload: {
    originalEntryId: string;
    refundAccountId: string;
    refundCents: number;
    refundDateIso: string;
  }) => { ok: boolean; error?: string };
  onOpenPeopleBalances?: (focus?: { partyId?: string; debtId?: string }) => void;
  onAssignDebtParty?: (debtId: string, partyId: string) => { ok: boolean; error?: string };
  onCreateParty?: (name: string) => Party;
  onSettleDebt?: (payload: {
    debtId: string;
    accountId: string;
    principalCents: number;
    interestCents: number;
    feeCents: number;
    dateIso: string;
  }) => { ok: boolean; error?: string };
  onUpdateDebtMetadata?: (payload: {
    debtId: string;
    description: string;
    dueDate?: string;
  }) => { ok: boolean; error?: string };
  onInspectEntry?: (entryId: string) => void;
  initialSelectedAccountId?: string | null;
  initialInspectEntryId?: string | null;
  onRequestConfirm: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
}

export function FinanceAccountsTab({
  accounts,
  categories,
  entries,
  postings,
  simpleTransactions,
  reconciliationSummaries,
  parties = [],
  debts = [],
  allocations = [],
  commitments = [],
  commitmentSettlements = [],
  smsDrafts = [],
  onSaveAccount,
  onToggleArchiveAccount,
  onDeleteAccount,
  onOpenComposer,
  onOpenSmsDrafts,
  onInspectSmsDraft,
  onNavigateTab,
  onVoidEntry,
  onRestoreEntry,
  onRefundExpense,
  onOpenPeopleBalances,
  onAssignDebtParty,
  onCreateParty,
  onSettleDebt,
  onUpdateDebtMetadata,
  onInspectEntry,
  initialSelectedAccountId = null,
  initialInspectEntryId = null,
  onRequestConfirm,
}: FinanceAccountsTabProps) {
  const [noticeBanner, setNoticeBanner] = useState<string | null>(null);
  const [showArchivedAccounts, setShowArchivedAccounts] = useState(false);
  const [showLegacyArchive, setShowLegacyArchive] = useState(false);

  // Selected Account Detail Drawer/Modal
  const [selectedAccountId, setSelectedAccountId] = useState<string | null>(initialSelectedAccountId);
  const [inspectEntryId, setInspectEntryId] = useState<string | null>(initialInspectEntryId);
  const [showManageMenu, setShowManageMenu] = useState(false);

  useEffect(() => {
    if (!selectedAccountId) {
      setInspectEntryId(null);
      setShowManageMenu(false);
    }
  }, [selectedAccountId]);

  // Account Create/Edit Modal
  const [accountModalOpen, setAccountModalOpen] = useState(false);
  const [editingAccount, setEditingAccount] = useState<Account | undefined>(undefined);
  const [adjustFromReconciliation, setAdjustFromReconciliation] = useState(false);
  const [accName, setAccName] = useState('');
  const [accSubType, setAccSubType] = useState<AccountSubType>('bank');
  const [accOpeningStr, setAccOpeningStr] = useState('0');
  const [accOpeningDate, setAccOpeningDate] = useState(new Date().toISOString().slice(0, 10));
  const [accError, setAccError] = useState<string | null>(null);

  // Opening Balance Revision History Modal
  const [historyAccount, setHistoryAccount] = useState<Account | null>(null);
  const [historyItems, setHistoryItems] = useState<OpeningBalanceRevisionItem[]>([]);

  const reconciliationByAccountId = useMemo(
    () => new Map(reconciliationSummaries.map((s) => [s.accountId, s])),
    [reconciliationSummaries]
  );

  const userAccounts = useMemo(() => accounts.filter((a) => !a.isSystem), [accounts]);
  const etbUserAccounts = useMemo(
    () => userAccounts.filter((a) => isEtbCurrency(a.currencyCode)),
    [userAccounts]
  );
  const legacyNonEtbAccounts = useMemo(
    () => userAccounts.filter((a) => !isEtbCurrency(a.currencyCode)),
    [userAccounts]
  );
  const activeAccounts = useMemo(
    () => etbUserAccounts.filter((a) => !a.isArchived),
    [etbUserAccounts]
  );
  const archivedAccounts = useMemo(
    () => etbUserAccounts.filter((a) => a.isArchived),
    [etbUserAccounts]
  );

  const everydayAccounts = useMemo(
    () =>
      activeAccounts.filter((a) => {
        const sub = getAccountSubType(a);
        return sub === 'bank' || sub === 'mobile_money' || sub === 'cash';
      }),
    [activeAccounts]
  );
  const vaultAccounts = useMemo(
    () => activeAccounts.filter((a) => getAccountSubType(a) === 'savings_vault'),
    [activeAccounts]
  );
  const cardAccounts = useMemo(
    () => activeAccounts.filter((a) => getAccountSubType(a) === 'credit_card'),
    [activeAccounts]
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

  const selectedAccount = useMemo(
    () => (selectedAccountId ? accounts.find((a) => a.id === selectedAccountId) || null : null),
    [accounts, selectedAccountId]
  );

  const accountById = useMemo(
    () => new Map(accounts.map((a) => [a.id, a])),
    [accounts]
  );

  const selectedAccountRecentEntries = useMemo(() => {
    if (!selectedAccount) return [];
    const postingByEntry = new Map<string, Posting[]>();
    for (const p of postings) {
      const list = postingByEntry.get(p.entryId) || [];
      list.push(p);
      postingByEntry.set(p.entryId, list);
    }
    return entries
      .filter((e) => !e.isVoided)
      .filter((e) => (postingByEntry.get(e.id) || []).some((p) => p.accountId === selectedAccount.id))
      .sort((a, b) => b.occurrenceDate.localeCompare(a.occurrenceDate) || b.createdAt.localeCompare(a.createdAt))
      .slice(0, 8)
      .map((entry) => {
        const eps = postingByEntry.get(entry.id) || [];
        const myNetCents = eps
          .filter((p) => p.accountId === selectedAccount.id)
          .reduce(
            (sum, p) =>
              sum + (p.direction === 'debit' ? p.amountCents : -p.amountCents),
            0
          );
        const signedDisplayCents =
          selectedAccount.type === 'liability' ? -myNetCents : myNetCents;
        const catId = eps.find((p) => p.categoryId)?.categoryId;
        const catName = catId ? categories.find((c) => c.id === catId)?.name : undefined;
        let subtitle = catName || entry.entryType;
        if (entry.entryType === 'transfer') {
          const endpoints = resolveTransferDisplayEndpoints(eps, accountById);
          const summary = summarizeTransferEntry({
            entry,
            postings: eps,
            accountById,
          });
          subtitle = endpoints.displayLabel || 'Transfer';
          if (summary.isTransfer && summary.feeCents > 0) {
            subtitle += ` · Fee ${formatBirr(summary.feeCents)}`;
          }
        } else if (entry.entryType === 'standard') {
          const expSum = summarizeDirectExpense({
            entry,
            postings: eps,
            accountById,
          });
          if (expSum.isDirectExpense && expSum.feeCents > 0) {
            subtitle += ` · Incl. ${formatBirr(expSum.feeCents)} fee`;
          }
        }
        return {
          entry,
          signedDisplayCents,
          subtitle,
        };
      });
  }, [selectedAccount, postings, entries, categories, accountById]);

  const openCreateAccount = () => {
    setEditingAccount(undefined);
    setAdjustFromReconciliation(false);
    setAccName('');
    setAccSubType('bank');
    setAccOpeningStr('0');
    setAccOpeningDate(new Date().toISOString().slice(0, 10));
    setAccError(null);
    setAccountModalOpen(true);
  };

  const openEditAccount = (
    acc: Account,
    options?: { fromReconciliation?: boolean }
  ) => {
    const rec = reconciliationByAccountId.get(acc.id);
    const fromReconciliation = Boolean(options?.fromReconciliation);
    setAdjustFromReconciliation(fromReconciliation);
    setEditingAccount(acc);
    setAccName(acc.name);
    setAccSubType(getAccountSubType(acc));
    const initialOpeningCents =
      fromReconciliation &&
      rec &&
      typeof rec.reportedBalanceCents === 'number' &&
      typeof rec.differenceCents === 'number' &&
      rec.differenceCents !== 0
        ? (acc.openingBalanceCents || 0) + rec.differenceCents
        : acc.openingBalanceCents || 0;
    setAccOpeningStr(centsToInputText(initialOpeningCents));
    setAccOpeningDate(acc.openingBalanceDate || new Date().toISOString().slice(0, 10));
    setAccError(null);
    setAccountModalOpen(true);
  };

  const submitAccount = (e: React.FormEvent) => {
    e.preventDefault();
    const trimmed = accName.trim();
    if (!trimmed) {
      setAccError('Account name is required.');
      return;
    }
    const isNonEtbEdit = Boolean(editingAccount && !isEtbCurrency(editingAccount.currencyCode));
    let openingBalanceCents = editingAccount?.openingBalanceCents || 0;
    if (!isNonEtbEdit) {
      const parsedCents = accOpeningStr.trim()
        ? tryParseStrictDecimalToCents(accOpeningStr, { allowNegative: true })
        : 0;
      if (parsedCents === null) {
        setAccError('Enter a valid starting balance (up to 2 decimal places).');
        return;
      }
      openingBalanceCents = parsedCents;
    }
    const nextOpeningDate = isNonEtbEdit
      ? editingAccount?.openingBalanceDate || new Date().toISOString().slice(0, 10)
      : accOpeningDate || new Date().toISOString().slice(0, 10);

    const commitSave = () => {
      const res = onSaveAccount({
        editingAccount,
        name: trimmed,
        subType: accSubType,
        currencyCode: editingAccount ? editingAccount.currencyCode ?? '' : 'ETB',
        openingBalanceCents,
        openingBalanceDate: nextOpeningDate,
      });
      if (!res.ok) {
        setAccError(res.error || 'Could not save account.');
        return;
      }
      setAdjustFromReconciliation(false);
      setAccountModalOpen(false);
    };

    const openingChanged = Boolean(
      editingAccount &&
        !isNonEtbEdit &&
        ((editingAccount.openingBalanceCents || 0) !== openingBalanceCents ||
          (editingAccount.openingBalanceDate || '') !== nextOpeningDate)
    );

    if (openingChanged && editingAccount) {
      const oldOpeningCents = editingAccount.openingBalanceCents || 0;
      const adjustmentDelta = openingBalanceCents - oldOpeningCents;
      const rec = reconciliationByAccountId.get(editingAccount.id);
      const currentRecordedCents =
        rec?.recordedBalanceCents ?? calculateV7AccountBalance(editingAccount, postings, entries);
      const resultingRecordedCents = currentRecordedCents + adjustmentDelta;
      const deltaPrefix = adjustmentDelta > 0 ? '+' : '';
      const smsSummary =
        rec && typeof rec.reportedBalanceCents === 'number'
          ? `Latest SMS balance: ${formatBirr(rec.reportedBalanceCents)}. `
          : '';

      onRequestConfirm(
        'Confirm Starting Balance Adjustment',
        `Recorded balance: ${formatBirr(currentRecordedCents)}. ${smsSummary}Starting balance changes from ${formatBirr(oldOpeningCents)} to ${formatBirr(openingBalanceCents)} (adjustment ${deltaPrefix}${formatBirr(adjustmentDelta)}), resulting in ${formatBirr(resultingRecordedCents)}. This posts an auditable opening-balance journal adjustment and leaves historical transactions unchanged.`,
        'Confirm Adjustment',
        'primary',
        commitSave
      );
      return;
    }

    commitSave();
  };

  const openRevisionHistory = (acc: Account) => {
    setHistoryAccount(acc);
    setHistoryItems(getOpeningBalanceRevisionHistory(acc.id, entries, postings));
  };

  const totalEverydayCents = useMemo(
    () =>
      everydayAccounts.reduce(
        (sum, acc) => sum + calculateV7AccountBalance(acc, postings, entries),
        0
      ),
    [everydayAccounts, postings, entries]
  );
  const discrepanciesCount = useMemo(
    () => reconciliationSummaries.filter((s) => s.isDiscrepancy).length,
    [reconciliationSummaries]
  );

  const renderAccountRow = (acc: Account) => {
    const sub = getAccountSubType(acc);
    const bal = calculateV7AccountBalance(acc, postings, entries);
    const isCardCredit = sub === 'credit_card' && bal < 0;
    const isCardOwed = sub === 'credit_card' && bal > 0;
    const rec = reconciliationByAccountId.get(acc.id);

    return (
      <button
        key={acc.id}
        type="button"
        onClick={() => {
          setSelectedAccountId(acc.id);
          setShowManageMenu(false);
        }}
        className="w-full text-left p-3.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-card)] hover:bg-[var(--dw-surface-subtle)]/70 transition-colors cursor-pointer flex items-center justify-between gap-3"
      >
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-9 h-9 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] flex items-center justify-center shrink-0">
            <AccountTypeIcon subType={sub} />
          </div>
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-1.5">
              <span className="text-sm font-semibold text-[var(--dw-text-primary)] truncate">
                {acc.name}
              </span>
              {acc.isArchived && (
                <DaywellStatusBadge tone="neutral" showIcon={false} label="Archived" />
              )}
              {rec?.isDiscrepancy && (
                <DaywellStatusBadge
                  tone="warning"
                  showIcon={false}
                  label="Balance differs from SMS"
                />
              )}
              {!rec?.isDiscrepancy && (rec?.pendingDraftCountForAccount || 0) > 0 && (
                <DaywellStatusBadge
                  tone="info"
                  showIcon={false}
                  label={`${rec?.pendingDraftCountForAccount} SMS pending`}
                />
              )}
            </div>
            <div className="text-xs text-[var(--dw-text-muted)]">
              {SUBTYPE_LABELS[sub] || sub}
              {isCardCredit ? ' · Prepaid Card Credit' : isCardOwed ? ' · Balance Owed' : ''}
            </div>
          </div>
        </div>

        <div className="flex items-center gap-2 shrink-0">
          <div className="text-right">
            <div
              className={`text-sm font-bold font-mono tabular-nums ${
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
            </div>
          </div>
          <ArrowRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
        </div>
      </button>
    );
  };

  const renderGroup = (title: string, items: Account[], subtitle?: string) => {
    if (items.length === 0) return null;
    return (
      <div className="space-y-2.5">
        <div className="flex items-baseline justify-between gap-2 px-0.5">
          <h3 className="text-xs font-semibold uppercase tracking-wider text-[var(--dw-text-muted)]">
            {title}
          </h3>
          {subtitle && (
            <span className="text-xs font-mono tabular-nums text-[var(--dw-text-secondary)]">
              {subtitle}
            </span>
          )}
        </div>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
          {items.map((acc) => renderAccountRow(acc))}
        </div>
      </div>
    );
  };

  return (
    <div className="space-y-5">
      {noticeBanner && (
        <DaywellStatusBanner
          tone="warning"
          message={noticeBanner}
          onDismiss={() => setNoticeBanner(null)}
        />
      )}

      {discrepanciesCount > 0 && (
        <DaywellStatusBanner
          tone="warning"
          title="Some Account Balances Differ from Recent SMS Alerts"
          message={`${discrepanciesCount} account(s) have a difference between your recorded balance and the latest bank/wallet SMS. Tap any highlighted account to review options.`}
          actionLabel="SMS Drafts"
          onActionPressed={onOpenSmsDrafts}
        />
      )}

      <DaywellSectionHeader
        title="Accounts"
        count={activeAccounts.length}
        actionLabel="+ Add Account"
        onActionPressed={openCreateAccount}
      />

      {activeAccounts.length === 0 ? (
        <DaywellCard padding="lg" radius="lg">
          <DaywellEmptyState
            icon={<Building2 className="w-8 h-8" />}
            message="No active accounts yet"
            subtitle="Add your CBE, BOA, Dashen, Telebirr, or cash wallet to track balances cleanly."
            actionLabel="Add Account"
            onActionPressed={openCreateAccount}
          />
        </DaywellCard>
      ) : (
        <div className="space-y-5">
          {renderGroup('Everyday Accounts', everydayAccounts, formatBirr(totalEverydayCents))}
          {renderGroup('Savings Vaults', vaultAccounts)}
          {renderGroup('Credit Cards', cardAccounts)}
        </div>
      )}

      {archivedAccounts.length > 0 && (
        <div className="space-y-2">
          <DaywellButton
            label={
              showArchivedAccounts
                ? `Hide Archived (${archivedAccounts.length})`
                : `Show Archived (${archivedAccounts.length})`
            }
            variant="text"
            size="compact"
            onClick={() => setShowArchivedAccounts((v) => !v)}
          />
          {showArchivedAccounts && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
              {archivedAccounts.map((acc) => renderAccountRow(acc))}
            </div>
          )}
        </div>
      )}

      {(legacyNonEtbAccounts.length > 0 || legacyNonEtbEntriesCount > 0) && (
        <DaywellCard padding="md" radius="lg" className="space-y-2.5">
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
                {legacyNonEtbAccounts.length} historical account(s) · {legacyNonEtbEntriesCount} entry(s) excluded from ETB totals
              </div>
            </div>
            <span className="text-xs font-semibold text-[var(--dw-primary)]">
              {showLegacyArchive ? 'Hide' : 'Show'}
            </span>
          </button>

          {showLegacyArchive && (
            <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2">
              {legacyNonEtbAccounts.map((acc) => {
                const bal = calculateV7AccountBalance(acc, postings, entries);
                const curTier = classifyCurrencyCode(acc.currencyCode);
                const normCode = normalizeCurrencyCode(acc.currencyCode);
                return (
                  <div
                    key={acc.id}
                    className="py-2 flex items-center justify-between gap-3 text-sm"
                  >
                    <div className="min-w-0">
                      <div className="font-semibold text-[var(--dw-text-primary)] truncate">
                        {acc.name}
                      </div>
                      <div className="text-xs text-[var(--dw-text-muted)]">
                        {curTier === 'verified_non_etb' ? `Legacy (${normCode})` : 'Unclassified'}
                      </div>
                    </div>
                    <span className="font-mono tabular-nums text-xs text-[var(--dw-text-secondary)]">
                      {formatCurrencyCents(bal, acc.currencyCode)}
                    </span>
                  </div>
                );
              })}
              {legacyNonEtbEntriesCount > 0 && (
                <DaywellButton
                  label="Inspect in Transactions"
                  variant="text"
                  size="compact"
                  onClick={() => onNavigateTab('transactions')}
                />
              )}
            </div>
          )}
        </DaywellCard>
      )}

      {/* Account Detail Modal */}
      {selectedAccount && (() => {
        const sub = getAccountSubType(selectedAccount);
        const bal = calculateV7AccountBalance(selectedAccount, postings, entries);
        const isCardCredit = sub === 'credit_card' && bal < 0;
        const isCardOwed = sub === 'credit_card' && bal > 0;
        const rec = reconciliationByAccountId.get(selectedAccount.id);
        const deleteGuard = canDeleteSimpleAccount(selectedAccount.id, simpleTransactions);
        const hasPostings = postings.some((p) => p.accountId === selectedAccount.id);
        const canDelete = deleteGuard.canDelete && !hasPostings;

        return (
          <div
            role="dialog"
            aria-modal="true"
            aria-label={`${selectedAccount.name} details`}
            className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
          >
            <div className="w-full max-w-lg max-h-[90vh] overflow-y-auto rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl">
              <div className="flex items-start justify-between gap-3">
                <div className="flex items-center gap-3 min-w-0">
                  <div className="w-10 h-10 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] flex items-center justify-center shrink-0">
                    <AccountTypeIcon subType={sub} />
                  </div>
                  <div className="min-w-0">
                    <h3 className="dw-type-title text-[var(--dw-text-primary)] truncate">
                      {selectedAccount.name}
                    </h3>
                    <p className="text-xs text-[var(--dw-text-muted)]">
                      {SUBTYPE_LABELS[sub] || sub}
                      {selectedAccount.isArchived ? ' · Archived' : ''}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-1 shrink-0 relative">
                  <DaywellIconButton
                    label="Account actions"
                    size="compact"
                    tone="muted"
                    onClick={() => setShowManageMenu((v) => !v)}
                    icon={<MoreVertical className="w-4 h-4" />}
                  />
                  <DaywellIconButton
                    label="Close account details"
                    size="compact"
                    tone="muted"
                    onClick={() => setSelectedAccountId(null)}
                    icon={<X className="w-4 h-4" />}
                  />
                  {showManageMenu && (
                    <div className="absolute right-8 top-9 z-10 w-48 rounded-[var(--dw-radius-md)] bg-[var(--dw-elevated)] border border-[var(--dw-border)] shadow-lg py-1 text-xs">
                      <button
                        type="button"
                        onClick={() => {
                          setShowManageMenu(false);
                          openEditAccount(selectedAccount);
                        }}
                        className="w-full px-3 py-2 text-left hover:bg-[var(--dw-surface-subtle)] flex items-center gap-2 text-[var(--dw-text-primary)] cursor-pointer"
                      >
                        <Edit3 className="w-3.5 h-3.5" />
                        <span>Edit & Starting Balance</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setShowManageMenu(false);
                          openRevisionHistory(selectedAccount);
                        }}
                        className="w-full px-3 py-2 text-left hover:bg-[var(--dw-surface-subtle)] flex items-center gap-2 text-[var(--dw-text-primary)] cursor-pointer"
                      >
                        <History className="w-3.5 h-3.5" />
                        <span>Starting Balance History</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setShowManageMenu(false);
                          const res = onToggleArchiveAccount(selectedAccount.id);
                          if (!res.ok && res.error) setNoticeBanner(res.error);
                        }}
                        className="w-full px-3 py-2 text-left hover:bg-[var(--dw-surface-subtle)] flex items-center gap-2 text-[var(--dw-text-primary)] cursor-pointer"
                      >
                        {selectedAccount.isArchived ? (
                          <RotateCcw className="w-3.5 h-3.5" />
                        ) : (
                          <Archive className="w-3.5 h-3.5" />
                        )}
                        <span>{selectedAccount.isArchived ? 'Restore Account' : 'Archive Account'}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setShowManageMenu(false);
                          if (!canDelete) {
                            setNoticeBanner(
                              `Cannot delete "${selectedAccount.name}" because transactions already reference it. Archive it instead.`
                            );
                            return;
                          }
                          onRequestConfirm(
                            'Delete Account?',
                            `Permanently delete unused account "${selectedAccount.name}"?`,
                            'Delete',
                            'danger',
                            () => {
                              const res = onDeleteAccount(selectedAccount.id);
                              if (!res.ok && res.error) {
                                setNoticeBanner(res.error);
                              } else {
                                setSelectedAccountId(null);
                              }
                            }
                          );
                        }}
                        className="w-full px-3 py-2 text-left hover:bg-[var(--dw-surface-subtle)] flex items-center gap-2 text-[var(--dw-on-expense-container)] cursor-pointer"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                        <span>Delete Unused Account</span>
                      </button>
                    </div>
                  )}
                </div>
              </div>

              {/* Recorded Balance */}
              <div className="p-4 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] flex flex-wrap items-center justify-between gap-3">
                <div>
                  <div className="text-xs text-[var(--dw-text-muted)]">
                    {isCardCredit
                      ? 'Prepaid Card Credit'
                      : isCardOwed
                      ? 'Current Balance Owed'
                      : 'Recorded Balance'}
                  </div>
                  <div className="dw-type-numeric-hero font-mono text-[var(--dw-text-primary)]">
                    {formatBirr(isCardCredit ? -bal : bal)}
                  </div>
                </div>
                {!selectedAccount.isArchived && isEtbCurrency(selectedAccount.currencyCode) && (
                  <div className="flex flex-wrap gap-2">
                    <DaywellButton
                      label="Expense"
                      size="compact"
                      variant="primary"
                      onClick={() => {
                        setSelectedAccountId(null);
                        onOpenComposer('expense', undefined, { accountId: selectedAccount.id });
                      }}
                    />
                    <DaywellButton
                      label="Transfer"
                      size="compact"
                      variant="outlined"
                      onClick={() => {
                        setSelectedAccountId(null);
                        onOpenComposer('transfer', undefined, { accountId: selectedAccount.id });
                      }}
                    />
                  </div>
                )}
              </div>

              {/* Reconciliation Status (Never hides differences) */}
              {rec && typeof rec.reportedBalanceCents === 'number' && (
                <div
                  className={`p-3.5 rounded-[var(--dw-radius-md)] border space-y-2.5 text-xs ${
                    rec.isDiscrepancy
                      ? 'bg-[var(--dw-warning-container)]/35 border-[var(--dw-warning)]/40'
                      : 'bg-[var(--dw-success-container)]/25 border-[var(--dw-success)]/30'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-semibold text-[var(--dw-text-primary)] flex items-center gap-1.5">
                      {rec.isDiscrepancy ? (
                        <ShieldAlert className="w-4 h-4 text-[var(--dw-warning)]" />
                      ) : (
                        <AlertTriangle className="w-4 h-4 text-[var(--dw-success)]" />
                      )}
                      <span>
                        {rec.isDiscrepancy ? 'Balance Discrepancy Detected' : 'Matches Latest SMS Balance'}
                      </span>
                    </span>
                    {rec.latestReportedAtIso && (
                      <span className="text-[11px] text-[var(--dw-text-muted)]">
                        {rec.latestProviderLabel} · {rec.latestReportedAtIso.slice(0, 10)}
                      </span>
                    )}
                  </div>

                  <div className="grid grid-cols-3 gap-2">
                    <div>
                      <div className="text-[var(--dw-text-muted)]">Recorded</div>
                      <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                        {formatBirr(rec.recordedBalanceCents)}
                      </div>
                    </div>
                    <div>
                      <div className="text-[var(--dw-text-muted)]">Latest SMS</div>
                      <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                        {formatBirr(rec.reportedBalanceCents)}
                      </div>
                    </div>
                    <div>
                      <div className="text-[var(--dw-text-muted)]">Difference</div>
                      <div className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                        {rec.differenceCents === 0
                          ? '0.00 ETB'
                          : `${(rec.differenceCents || 0) > 0 ? '+' : ''}${formatBirr(
                              rec.differenceCents || 0
                            )}`}
                      </div>
                    </div>
                  </div>

                  {rec.isDiscrepancy && (
                    <div className="flex flex-wrap gap-2 pt-1">
                      {rec.pendingDraftCountForAccount > 0 && (
                        <DaywellButton
                          label={`SMS Drafts (${rec.pendingDraftCountForAccount})`}
                          size="compact"
                          variant="secondary"
                          onClick={() => {
                            setSelectedAccountId(null);
                            onOpenSmsDrafts();
                          }}
                        />
                      )}
                      <DaywellButton
                        label="Add Missing Transaction"
                        size="compact"
                        variant="outlined"
                        onClick={() => {
                          const diff = rec.differenceCents || 0;
                          setSelectedAccountId(null);
                          onOpenComposer(diff < 0 ? 'expense' : 'income', undefined, {
                            accountId: selectedAccount.id,
                            amountText: centsToInputText(Math.abs(diff)),
                            description: 'Balance catch-up adjustment',
                          });
                        }}
                      />
                      <DaywellButton
                        label="Adjust Starting Balance"
                        size="compact"
                        variant="text"
                        onClick={() => openEditAccount(selectedAccount, { fromReconciliation: true })}
                      />
                    </div>
                  )}
                </div>
              )}

              {/* Recent Transactions for this Account */}
              <div className="space-y-2">
                <div className="flex items-center justify-between">
                  <h4 className="text-xs font-semibold uppercase tracking-wider text-[var(--dw-text-muted)]">
                    Recent Activity
                  </h4>
                  <DaywellButton
                    label="All Transactions"
                    variant="text"
                    size="compact"
                    onClick={() => {
                      setSelectedAccountId(null);
                      onNavigateTab('transactions');
                    }}
                  />
                </div>
                {selectedAccountRecentEntries.length === 0 ? (
                  <p className="text-xs text-[var(--dw-text-muted)] py-3 text-center border border-dashed border-[var(--dw-border)] rounded-[var(--dw-radius-md)]">
                    No recorded transactions on this account yet.
                  </p>
                ) : (
                  <div className="divide-y divide-[var(--dw-divider)] border border-[var(--dw-border)] rounded-[var(--dw-radius-md)] overflow-hidden">
                    {selectedAccountRecentEntries.map(({ entry, signedDisplayCents, subtitle }) => (
                      <button
                        key={entry.id}
                        type="button"
                        aria-label={`Inspect transaction ${entry.description || subtitle}`}
                        onClick={() => {
                          if (onInspectEntry) {
                            onInspectEntry(entry.id);
                          } else {
                            setInspectEntryId(entry.id);
                          }
                        }}
                        className="w-full min-h-[44px] px-3 py-2.5 flex items-center justify-between gap-2 text-left text-xs hover:bg-[var(--dw-surface-subtle)] transition-colors cursor-pointer"
                      >
                        <div className="flex items-center gap-2 min-w-0">
                          {signedDisplayCents >= 0 ? (
                            <ArrowDownLeft className="w-3.5 h-3.5 text-[var(--dw-income)] shrink-0" />
                          ) : (
                            <ArrowUpRight className="w-3.5 h-3.5 text-[var(--dw-expense)] shrink-0" />
                          )}
                          <div className="min-w-0">
                            <div className="font-semibold text-[var(--dw-text-primary)] truncate">
                              {entry.description || subtitle}
                            </div>
                            <div className="text-[11px] text-[var(--dw-text-muted)] truncate">
                              {subtitle} · {formatDualDateLabel(entry.occurrenceDate)}
                            </div>
                          </div>
                        </div>
                        <span
                          className={`font-mono tabular-nums font-semibold shrink-0 ${
                            signedDisplayCents >= 0
                              ? 'text-[var(--dw-on-income-container)]'
                              : 'text-[var(--dw-on-expense-container)]'
                          }`}
                        >
                          {signedDisplayCents > 0 ? '+' : ''}
                          {formatBirr(signedDisplayCents)}
                        </span>
                      </button>
                    ))}
                  </div>
                )}
              </div>
            </div>
          </div>
        );
      })()}

      {/* Account Create/Edit Modal */}
      {accountModalOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={editingAccount ? 'Edit Account' : 'Create Account'}
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <form
            onSubmit={submitAccount}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl"
          >
            <div className="flex items-center justify-between">
              <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                {editingAccount
                  ? adjustFromReconciliation
                    ? 'Adjust Starting Balance'
                    : 'Edit Account'
                  : 'Add Account'}
              </h3>
              <DaywellIconButton
                label="Close account modal"
                size="compact"
                tone="muted"
                onClick={() => {
                  setAdjustFromReconciliation(false);
                  setAccountModalOpen(false);
                }}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            {accError && <DaywellStatusBanner tone="error" message={accError} />}

            <div className="space-y-3 text-sm">
              <div>
                <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                  Account Name
                </label>
                <input
                  type="text"
                  value={accName}
                  onChange={(e) => setAccName(e.target.value)}
                  placeholder="e.g. CBE Main, Telebirr"
                  className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                  Account Type
                </label>
                <select
                  value={accSubType}
                  onChange={(e) => setAccSubType(e.target.value as AccountSubType)}
                  className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                >
                  <option value="bank">Bank Account</option>
                  <option value="mobile_money">Mobile Money (Telebirr / CBE Birr)</option>
                  <option value="cash">Cash Wallet</option>
                  <option value="savings_vault">Savings Vault</option>
                  <option value="credit_card">Credit Card</option>
                </select>
              </div>

              {!editingAccount || isEtbCurrency(editingAccount.currencyCode) ? (
                <div className="space-y-3">
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                    <div>
                      <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                        {accSubType === 'credit_card' ? 'Starting Owed (ETB)' : 'Starting Balance (ETB)'}
                      </label>
                      <input
                        type="text"
                        inputMode="decimal"
                        value={accOpeningStr}
                        onChange={(e) => setAccOpeningStr(e.target.value)}
                        className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono tabular-nums"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                        Starting Date
                      </label>
                      <input
                        type="date"
                        value={accOpeningDate}
                        onChange={(e) => setAccOpeningDate(e.target.value)}
                        className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                      />
                    </div>
                  </div>
                  {editingAccount && (() => {
                    const rec = reconciliationByAccountId.get(editingAccount.id);
                    const currentRecordedCents =
                      rec?.recordedBalanceCents ??
                      calculateV7AccountBalance(editingAccount, postings, entries);
                    const oldOpeningCents = editingAccount.openingBalanceCents || 0;
                    const parsedNewOpening = accOpeningStr.trim()
                      ? tryParseStrictDecimalToCents(accOpeningStr, { allowNegative: true })
                      : 0;
                    const adjustmentDelta =
                      parsedNewOpening !== null ? parsedNewOpening - oldOpeningCents : null;
                    const resultingBalance =
                      adjustmentDelta !== null ? currentRecordedCents + adjustmentDelta : null;
                    return (
                      <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-1.5 text-xs">
                        <div className="font-semibold text-[var(--dw-text-primary)]">
                          Starting Balance Adjustment Preview
                        </div>
                        <div className="flex justify-between gap-2">
                          <span className="text-[var(--dw-text-muted)]">Current Recorded Balance</span>
                          <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                            {formatBirr(currentRecordedCents)}
                          </span>
                        </div>
                        {rec && typeof rec.reportedBalanceCents === 'number' && (
                          <div className="flex justify-between gap-2">
                            <span className="text-[var(--dw-text-muted)]">
                              Latest SMS Balance ({rec.latestProviderLabel || 'SMS'})
                            </span>
                            <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                              {formatBirr(rec.reportedBalanceCents)}
                            </span>
                          </div>
                        )}
                        <div className="flex justify-between gap-2">
                          <span className="text-[var(--dw-text-muted)]">Current Starting Balance</span>
                          <span className="font-mono tabular-nums text-[var(--dw-text-secondary)]">
                            {formatBirr(oldOpeningCents)}
                          </span>
                        </div>
                        {adjustmentDelta !== null && resultingBalance !== null && (
                          <>
                            <div className="flex justify-between gap-2">
                              <span className="text-[var(--dw-text-muted)]">Proposed Adjustment</span>
                              <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                                {adjustmentDelta > 0 ? '+' : ''}
                                {formatBirr(adjustmentDelta)}
                              </span>
                            </div>
                            <div className="pt-1 border-t border-[var(--dw-divider)] flex justify-between gap-2 font-semibold">
                              <span className="text-[var(--dw-text-primary)]">
                                Resulting Recorded Balance
                              </span>
                              <span className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                                {formatBirr(resultingBalance)}
                              </span>
                            </div>
                          </>
                        )}
                        <p className="text-[11px] text-[var(--dw-text-muted)] pt-0.5">
                          Creates an auditable opening-balance journal entry on save without altering past transactions.
                        </p>
                      </div>
                    );
                  })()}
                </div>
              ) : (
                <DaywellStatusBanner
                  tone="info"
                  message="Historical non-ETB account: name changes are permitted; balance values remain read-only."
                />
              )}
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <DaywellButton
                label="Cancel"
                variant="outlined"
                size="compact"
                onClick={() => {
                  setAdjustFromReconciliation(false);
                  setAccountModalOpen(false);
                }}
              />
              <DaywellButton
                type="submit"
                label={
                  editingAccount
                    ? adjustFromReconciliation
                      ? 'Review & Adjust'
                      : 'Save Changes'
                    : 'Add Account'
                }
                variant="primary"
                size="compact"
                leadingIcon={<Plus className="w-4 h-4" />}
              />
            </div>
          </form>
        </div>
      )}

      {/* Opening Balance History Modal */}
      {historyAccount && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Starting Balance History"
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <div className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl">
            <div className="flex items-center justify-between">
              <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                Starting Balance History · {historyAccount.name}
              </h3>
              <DaywellIconButton
                label="Close history"
                size="compact"
                tone="muted"
                onClick={() => setHistoryAccount(null)}
                icon={<X className="w-4 h-4" />}
              />
            </div>
            {historyItems.length === 0 ? (
              <p className="text-xs text-[var(--dw-text-muted)]">
                No starting balance adjustments recorded yet.
              </p>
            ) : (
              <div className="divide-y divide-[var(--dw-divider)] max-h-72 overflow-y-auto text-xs">
                {historyItems.map((item) => (
                  <div key={item.entryId} className="py-2 flex items-center justify-between gap-2">
                    <div>
                      <div className="font-semibold text-[var(--dw-text-primary)]">
                        {formatDualDateLabel(item.dateIso)}
                      </div>
                      <div className="text-[var(--dw-text-muted)]">
                        {item.isVoided ? 'Replaced / Voided' : 'Active'}
                      </div>
                    </div>
                    <span className="font-mono tabular-nums font-semibold text-[var(--dw-text-primary)]">
                      {formatBirr(item.amountCents)}
                    </span>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Reusable Transaction Detail Modal opened from Account Detail Recent Activity */}
      {!onInspectEntry && inspectEntryId !== null && (
        <FinanceTransactionDetailModal
          isOpen={true}
          entryId={inspectEntryId}
          onClose={() => setInspectEntryId(null)}
          accounts={accounts}
          entries={entries}
          postings={postings}
          categories={categories}
          parties={parties}
          debts={debts}
          allocations={allocations}
          commitments={commitments}
          commitmentSettlements={commitmentSettlements}
          smsDrafts={smsDrafts}
          simpleTransactions={simpleTransactions}
          onOpenComposer={(kind, correctedFromEntryId, prefill) => {
            setInspectEntryId(null);
            setSelectedAccountId(null);
            onOpenComposer(kind, correctedFromEntryId, prefill);
          }}
          onVoidEntry={onVoidEntry || (() => ({ ok: false, error: 'Action unavailable.' }))}
          onRestoreEntry={onRestoreEntry || (() => ({ ok: false, error: 'Action unavailable.' }))}
          onRefundExpense={onRefundExpense}
          onOpenSmsDrafts={() => {
            setInspectEntryId(null);
            setSelectedAccountId(null);
            onOpenSmsDrafts();
          }}
          onInspectSmsDraft={
            onInspectSmsDraft
              ? (draftId) => {
                  setInspectEntryId(null);
                  setSelectedAccountId(null);
                  onInspectSmsDraft(draftId);
                }
              : undefined
          }
          onOpenPeopleBalances={
            onOpenPeopleBalances
              ? (focus) => {
                  setInspectEntryId(null);
                  setSelectedAccountId(null);
                  onOpenPeopleBalances(focus);
                }
              : undefined
          }
          onAssignDebtParty={onAssignDebtParty}
          onCreateParty={onCreateParty}
          onSettleDebt={onSettleDebt}
          onUpdateDebtMetadata={onUpdateDebtMetadata}
          onRequestConfirm={onRequestConfirm}
        />
      )}
    </div>
  );
}
