import React, { useEffect, useMemo, useState } from 'react';
import {
  Archive,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Edit3,
  FileSpreadsheet,
  FolderCog,
  MessageSquareText,
  Plus,
  RotateCcw,
  ShieldAlert,
  ShieldCheck,
  SlidersHorizontal,
  Trash2,
  Users,
  X,
} from 'lucide-react';
import {
  Account,
  canDeleteSimpleCategory,
  computePeopleBalances,
  JournalEntry,
  Party,
  Posting,
  SimpleTransaction,
  TransactionCategory,
} from '../../domain/doubleEntryFinance';
import {
  Debt,
  FinanceV7IntegrityReport,
  SettlementAllocation,
  SharedBudget,
  SharedCommitment,
  SharedCommitmentSettlement,
  SharedRecurringRule,
  SharedSavingsGoal,
} from '../../domain/financeV7Engine';
import { formatBirr } from '../../domain/financialEngine';
import { SHARED_DESIGN_TOKENS } from '../../domain/sharedFoundation';
import { FinanceSmsDraft } from '../../domain/financeSms';
import { AccountReconciliationSummary } from '../../domain/financeReconciliation';
import {
  CashSettleDebtPayload,
  ComposerKind,
  CreatePartyOptions,
  FinanceComposerPrefill,
  FinanceMoreFocusSection,
  FinanceV7Tab,
  NonCashSettleDebtPayload,
  OpeningDebtPayload,
  PeopleBalancesFocusRequest,
  UpdateDebtMetadataPayload,
  UpdatePartyPayload,
} from './financeV7Types';
import { FinancePlanTab } from './FinancePlanTab';
import {
  DaywellButton,
  DaywellCard,
  DaywellIconButton,
  DaywellStatusBadge,
  DaywellStatusBanner,
} from '../ui';

const CATEGORY_SWATCHES = [
  SHARED_DESIGN_TOKENS.colors.primary.emerald,
  SHARED_DESIGN_TOKENS.colors.semantic.income,
  SHARED_DESIGN_TOKENS.colors.semantic.expense,
  SHARED_DESIGN_TOKENS.colors.semantic.transfer,
  SHARED_DESIGN_TOKENS.colors.semantic.warning,
  SHARED_DESIGN_TOKENS.colors.semantic.info,
];

export interface FinanceMoreTabProps {
  focusSection?: FinanceMoreFocusSection;
  requestedPeopleFocus?: PeopleBalancesFocusRequest | null;
  accounts: Account[];
  categories: TransactionCategory[];
  parties: Party[];
  entries: JournalEntry[];
  postings: Posting[];
  debts: Debt[];
  allocations: SettlementAllocation[];
  commitments: SharedCommitment[];
  commitmentSettlements: SharedCommitmentSettlement[];
  savingsGoals: SharedSavingsGoal[];
  budgets: SharedBudget[];
  recurringRules: SharedRecurringRule[];
  simpleTransactions: SimpleTransaction[];
  smsDrafts?: FinanceSmsDraft[];
  availableLiquidCashCents: number;
  integrityReport: FinanceV7IntegrityReport;
  reconciliationSummaries: AccountReconciliationSummary[];
  onAddCommitment: (c: Omit<SharedCommitment, 'id' | 'isPaid'>) => { ok: boolean; error?: string } | void;
  onLinkCommitmentAccount?: (commitmentId: string, accountId: string) => { ok: boolean; error?: string };
  onRecordCommitmentSettlement: (payload: {
    commitmentId: string;
    accountId: string;
    amountCents: number;
    settledDateIso: string;
  }) => { ok: boolean; error?: string };
  onVoidCommitmentSettlement: (settlementId: string, commitmentId: string) => { ok: boolean; error?: string } | void;
  onMarkLegacyUnpaid: (commitmentId: string) => void;
  onOpenComposer: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onVoidEntry?: (entryId: string, reason: string) => { ok: boolean; error?: string } | void;
  onRestoreEntry?: (entryId: string) => { ok: boolean; error?: string } | void;
  onRefundExpense?: (payload: {
    originalEntryId: string;
    refundAccountId: string;
    refundCents: number;
    refundDateIso: string;
  }) => { ok: boolean; error?: string };
  onUpdateDebtMetadata?: (payload: UpdateDebtMetadataPayload) => { ok: boolean; error?: string };
  onSettleDebt: (payload: CashSettleDebtPayload) => { ok: boolean; error?: string };
  onNonCashSettleDebt?: (payload: NonCashSettleDebtPayload) => { ok: boolean; error?: string };
  onRecordOpeningDebt?: (payload: OpeningDebtPayload) => { ok: boolean; error?: string };
  onWriteOffDebt: (debtId: string, reason: string) => void;
  onVoidDebtWriteOff: (debtId: string) => { ok: boolean; error?: string } | void;
  onVoidDebtOrigin: (debtId: string) => { ok: boolean; error?: string };
  onAssignDebtParty?: (debtId: string, partyId: string) => { ok: boolean; error?: string };
  onCreateParty?: (name: string, options?: CreatePartyOptions) => Party;
  onUpdateParty?: (
    payload: UpdatePartyPayload
  ) => { ok: boolean; error?: string; party?: Party };
  onArchiveParty?: (partyId: string) => { ok: boolean; error?: string };
  onUnarchiveParty?: (partyId: string) => { ok: boolean; error?: string };
  onAddSavingsGoal: (g: Omit<SharedSavingsGoal, 'id' | 'currentAllocatedCents' | 'status'>) => { ok: boolean; error?: string } | void;
  onFundSavingsGoal: (payload: {
    goalId: string;
    amountCents: number;
    direction: 'deposit' | 'withdraw';
    sourceAccountId?: string;
    dateIso: string;
  }) => { ok: boolean; error?: string };
  onReleaseAndArchiveGoal: (goalId: string) => { ok: boolean; error?: string } | void;
  onUpsertBudget: (payload: {
    categoryId: string;
    monthIso?: string;
    limitCents: number;
    rolloverEnabled: boolean;
  }) => void;
  onAddRecurringRule: (r: Omit<SharedRecurringRule, 'id' | 'createdAt' | 'isActive'>) => { ok: boolean; error?: string } | void;
  onToggleRecurringActive: (ruleId: string) => void;
  onToggleRecurringAutoPost: (ruleId: string) => void;
  onSkipNextRecurring: (ruleId: string) => void;
  onProcessDueRules: () => number;
  onSaveCategory: (payload: {
    editingCategory?: TransactionCategory & { parentId?: string };
    name: string;
    type: 'income' | 'expense';
    colorHex: string;
    parentId?: string;
  }) => { ok: boolean; error?: string };
  onToggleArchiveCategory: (categoryId: string) => void;
  onDeleteCategory: (categoryId: string) => { ok: boolean; error?: string };
  pendingSmsDraftCount?: number;
  onOpenSmsDrafts: () => void;
  onInspectSmsDraft?: (draftId: string) => void;
  onNavigateTab: (tab: FinanceV7Tab) => void;
  onReopenSetup: () => void;
  onRequestConfirm: (
    title: string,
    message: string,
    confirmLabel: string,
    tone: 'danger' | 'primary',
    onConfirm: () => void
  ) => void;
}

export function FinanceMoreTab({
  focusSection = 'planning',
  requestedPeopleFocus,
  accounts,
  categories,
  parties,
  entries,
  postings,
  debts,
  allocations,
  commitments,
  commitmentSettlements,
  savingsGoals,
  budgets,
  recurringRules,
  smsDrafts = [],
  simpleTransactions,
  availableLiquidCashCents,
  integrityReport,
  reconciliationSummaries,
  onAddCommitment,
  onLinkCommitmentAccount,
  onRecordCommitmentSettlement,
  onVoidCommitmentSettlement,
  onMarkLegacyUnpaid,
  onOpenComposer,
  onVoidEntry,
  onRestoreEntry,
  onRefundExpense,
  onSettleDebt,
  onNonCashSettleDebt,
  onRecordOpeningDebt,
  onWriteOffDebt,
  onVoidDebtWriteOff,
  onVoidDebtOrigin,
  onAssignDebtParty,
  onCreateParty,
  onUpdateParty,
  onArchiveParty,
  onUnarchiveParty,
  onUpdateDebtMetadata,
  onAddSavingsGoal,
  onFundSavingsGoal,
  onReleaseAndArchiveGoal,
  onUpsertBudget,
  onAddRecurringRule,
  onToggleRecurringActive,
  onToggleRecurringAutoPost,
  onSkipNextRecurring,
  onProcessDueRules,
  onSaveCategory,
  onToggleArchiveCategory,
  onDeleteCategory,
  pendingSmsDraftCount = 0,
  onOpenSmsDrafts,
  onInspectSmsDraft,
  onNavigateTab,
  onReopenSetup,
  onRequestConfirm,
}: FinanceMoreTabProps) {
  const [planningOpen, setPlanningOpen] = useState(
    focusSection === 'planning' || Boolean(requestedPeopleFocus)
  );
  const [reconcileOpen, setReconcileOpen] = useState(
    focusSection === 'advanced' || reconciliationSummaries.some((s) => s.isDiscrepancy)
  );
  const [categoriesOpen, setCategoriesOpen] = useState(false);
  const [diagnosticsOpen, setDiagnosticsOpen] = useState(focusSection === 'advanced');
  const [noticeBanner, setNoticeBanner] = useState<string | null>(null);

  useEffect(() => {
    if (requestedPeopleFocus) {
      setPlanningOpen(true);
    }
  }, [requestedPeopleFocus?.nonce]);

  // Categories CRUD modal state
  const [categoryTabType, setCategoryTabType] = useState<'expense' | 'income'>('expense');
  const [showArchivedCategories, setShowArchivedCategories] = useState(false);
  const [catModalOpen, setCatModalOpen] = useState(false);
  const [editingCategory, setEditingCategory] = useState<
    (TransactionCategory & { parentId?: string }) | undefined
  >(undefined);
  const [catName, setCatName] = useState('');
  const [catType, setCatType] = useState<'income' | 'expense'>('expense');
  const [catColor, setCatColor] = useState<string>(SHARED_DESIGN_TOKENS.colors.primary.emerald);
  const [catParentId, setCatParentId] = useState('');
  const [catError, setCatError] = useState<string | null>(null);

  const visibleCategories = useMemo(
    () =>
      categories.filter(
        (c) => c.type === categoryTabType && (showArchivedCategories || !c.isArchived)
      ),
    [categories, categoryTabType, showArchivedCategories]
  );

  const parentCandidates = useMemo(
    () =>
      categories.filter(
        (c) =>
          c.type === catType &&
          !c.isArchived &&
          c.id !== editingCategory?.id &&
          !(c as TransactionCategory & { parentId?: string }).parentId
      ),
    [categories, catType, editingCategory]
  );

  const discrepanciesCount = useMemo(
    () => reconciliationSummaries.filter((s) => s.isDiscrepancy).length,
    [reconciliationSummaries]
  );

  const peopleSummary = useMemo(
    () =>
      computePeopleBalances({
        parties,
        debts,
        entries,
        postings,
        allocations,
        accounts,
      }),
    [parties, debts, entries, postings, allocations, accounts]
  );

  const openCreateCategory = () => {
    setEditingCategory(undefined);
    setCatName('');
    setCatType(categoryTabType);
    setCatColor(
      categoryTabType === 'expense'
        ? SHARED_DESIGN_TOKENS.colors.semantic.expense
        : SHARED_DESIGN_TOKENS.colors.semantic.income
    );
    setCatParentId('');
    setCatError(null);
    setCatModalOpen(true);
  };

  const openEditCategory = (cat: TransactionCategory & { parentId?: string }) => {
    setEditingCategory(cat);
    setCatName(cat.name);
    setCatType(cat.type);
    setCatColor(cat.colorHex || SHARED_DESIGN_TOKENS.colors.primary.emerald);
    setCatParentId(cat.parentId || '');
    setCatError(null);
    setCatModalOpen(true);
  };

  const submitCategory = (e: React.FormEvent) => {
    e.preventDefault();
    const res = onSaveCategory({
      editingCategory,
      name: catName.trim(),
      type: catType,
      colorHex: catColor,
      parentId: catParentId || undefined,
    });
    if (!res.ok) {
      setCatError(res.error || 'Could not save category.');
      return;
    }
    setCatModalOpen(false);
  };

  return (
    <div className="space-y-4">
      {noticeBanner && (
        <DaywellStatusBanner
          tone="warning"
          message={noticeBanner}
          onDismiss={() => setNoticeBanner(null)}
        />
      )}

      {/* 0. Financial SMS Drafts Top-Level Tool */}
      <DaywellCard padding="md" radius="lg">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            <MessageSquareText className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                SMS Drafts
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                {pendingSmsDraftCount > 0
                  ? `${pendingSmsDraftCount} pending CBE, Telebirr, or BOA alert(s) to review`
                  : 'Review and import bank or Telebirr SMS alerts safely'}
              </div>
            </div>
          </div>
          <DaywellButton
            label={pendingSmsDraftCount > 0 ? `SMS Drafts (${pendingSmsDraftCount})` : 'Open SMS Drafts'}
            variant={pendingSmsDraftCount > 0 ? 'secondary' : 'outlined'}
            size="compact"
            onClick={onOpenSmsDrafts}
          />
        </div>
      </DaywellCard>

      {/* 0b. People & Balances Quick Access Summary */}
      <DaywellCard padding="md" radius="lg">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            <Users className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-1.5">
                <span className="text-sm font-semibold text-[var(--dw-text-primary)]">
                  People &amp; Balances
                </span>
                {peopleSummary.unassignedReceivableCount > 0 && (
                  <DaywellStatusBadge
                    tone="info"
                    showIcon={false}
                    label={`${peopleSummary.unassignedReceivableCount} unassigned`}
                  />
                )}
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                Owed to me:{' '}
                <span className="font-mono tabular-nums text-[var(--dw-on-income-container)] font-semibold">
                  {formatBirr(peopleSummary.grossReceivablesCents)}
                </span>{' '}
                · I owe:{' '}
                <span className="font-mono tabular-nums text-[var(--dw-on-expense-container)] font-semibold">
                  {formatBirr(peopleSummary.grossPayablesCents)}
                </span>
              </div>
            </div>
          </div>
          <DaywellButton
            label={planningOpen ? 'People & Balances Open' : 'Open People & Balances'}
            variant="secondary"
            size="compact"
            onClick={() => setPlanningOpen(true)}
          />
        </div>
      </DaywellCard>

      {/* 1. Account Reconciliation & Balance Check */}
      <DaywellCard padding="md" radius="lg" className="space-y-3">
        <button
          type="button"
          onClick={() => setReconcileOpen((v) => !v)}
          aria-expanded={reconcileOpen}
          className="w-full flex items-center justify-between gap-3 text-left cursor-pointer"
        >
          <div className="flex items-center gap-2.5 min-w-0">
            {discrepanciesCount > 0 ? (
              <ShieldAlert className="w-4 h-4 text-[var(--dw-warning)] shrink-0" />
            ) : (
              <ShieldCheck className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            )}
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Balance Check & Reconciliation
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                {discrepanciesCount > 0
                  ? `${discrepanciesCount} account(s) differ from latest SMS balance`
                  : 'Compare your recorded balances against SMS snapshots'}
              </div>
            </div>
          </div>
          {reconcileOpen ? (
            <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          ) : (
            <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          )}
        </button>

        {reconcileOpen && (
          <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2.5">
            {reconciliationSummaries.length === 0 ? (
              <p className="text-xs text-[var(--dw-text-muted)]">
                No active accounts to check yet.
              </p>
            ) : (
              <div className="divide-y divide-[var(--dw-divider)]">
                {reconciliationSummaries.map((s) => (
                  <div key={s.accountId} className="py-2.5 space-y-1.5 text-xs">
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-[var(--dw-text-primary)]">
                        {s.accountName}
                      </span>
                      {typeof s.reportedBalanceCents === 'number' ? (
                        <DaywellStatusBadge
                          tone={s.isDiscrepancy ? 'warning' : 'success'}
                          showIcon={false}
                          label={s.isDiscrepancy ? 'Difference found' : 'Matched'}
                        />
                      ) : (
                        <span className="text-[11px] text-[var(--dw-text-muted)]">
                          No SMS snapshot yet
                        </span>
                      )}
                    </div>
                    <div className="flex flex-wrap items-center justify-between gap-2 text-[var(--dw-text-secondary)]">
                      <span>
                        Recorded:{' '}
                        <strong className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                          {formatBirr(s.recordedBalanceCents)}
                        </strong>
                      </span>
                      {typeof s.reportedBalanceCents === 'number' && (
                        <span>
                          Latest SMS:{' '}
                          <strong className="font-mono tabular-nums text-[var(--dw-text-primary)]">
                            {formatBirr(s.reportedBalanceCents)}
                          </strong>
                          {s.isDiscrepancy && typeof s.differenceCents === 'number' && (
                            <span className="ml-1.5 font-mono tabular-nums text-[var(--dw-warning)]">
                              ({s.differenceCents > 0 ? '+' : ''}
                              {formatBirr(s.differenceCents)})
                            </span>
                          )}
                        </span>
                      )}
                    </div>
                    {s.isDiscrepancy && (
                      <div className="flex flex-wrap gap-2 pt-1">
                        {s.pendingDraftCountForAccount > 0 && (
                          <DaywellButton
                            label={`SMS Drafts (${s.pendingDraftCountForAccount})`}
                            size="compact"
                            variant="secondary"
                            onClick={onOpenSmsDrafts}
                          />
                        )}
                        <DaywellButton
                          label="Open Account"
                          size="compact"
                          variant="outlined"
                          onClick={() => onNavigateTab('accounts')}
                        />
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </DaywellCard>

      {/* 2. Planning: Bills, Budgets, Goals, People & Recurring */}
      <DaywellCard padding="md" radius="lg" className="space-y-3">
        <button
          type="button"
          onClick={() => setPlanningOpen((v) => !v)}
          aria-expanded={planningOpen}
          className="w-full flex items-center justify-between gap-3 text-left cursor-pointer"
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <SlidersHorizontal className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Planning: Bills, Budgets, Goals & People
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                {commitments.filter((c) => !c.isPaid).length} due bill(s) · {budgets.length} budget(s) · {savingsGoals.filter((g) => g.status === 'active').length} goal(s)
              </div>
            </div>
          </div>
          {planningOpen ? (
            <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          ) : (
            <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          )}
        </button>

        {planningOpen && (
          <div className="pt-2 border-t border-[var(--dw-divider)]">
            <FinancePlanTab
              requestedPeopleFocus={requestedPeopleFocus}
              accounts={accounts}
              categories={categories}
              parties={parties}
              entries={entries}
              postings={postings}
              debts={debts}
              allocations={allocations}
              commitments={commitments}
              commitmentSettlements={commitmentSettlements}
              savingsGoals={savingsGoals}
              budgets={budgets}
              recurringRules={recurringRules}
              smsDrafts={smsDrafts}
              simpleTransactions={simpleTransactions}
              availableLiquidCashCents={availableLiquidCashCents}
              onAddCommitment={onAddCommitment}
              onLinkCommitmentAccount={onLinkCommitmentAccount}
              onRecordCommitmentSettlement={onRecordCommitmentSettlement}
              onVoidCommitmentSettlement={onVoidCommitmentSettlement}
              onMarkLegacyUnpaid={onMarkLegacyUnpaid}
              onOpenComposer={onOpenComposer}
              onVoidEntry={onVoidEntry}
              onRestoreEntry={onRestoreEntry}
              onRefundExpense={onRefundExpense}
              onSettleDebt={onSettleDebt}
              onNonCashSettleDebt={onNonCashSettleDebt}
              onRecordOpeningDebt={onRecordOpeningDebt}
              onWriteOffDebt={onWriteOffDebt}
              onVoidDebtWriteOff={onVoidDebtWriteOff}
              onVoidDebtOrigin={onVoidDebtOrigin}
              onAssignDebtParty={onAssignDebtParty}
              onCreateParty={onCreateParty}
              onUpdateParty={onUpdateParty}
              onArchiveParty={onArchiveParty}
              onUnarchiveParty={onUnarchiveParty}
              onUpdateDebtMetadata={onUpdateDebtMetadata}
              onOpenSmsDrafts={onOpenSmsDrafts}
              onInspectSmsDraft={onInspectSmsDraft}
              onAddSavingsGoal={onAddSavingsGoal}
              onFundSavingsGoal={onFundSavingsGoal}
              onReleaseAndArchiveGoal={onReleaseAndArchiveGoal}
              onUpsertBudget={onUpsertBudget}
              onAddRecurringRule={onAddRecurringRule}
              onToggleRecurringActive={onToggleRecurringActive}
              onToggleRecurringAutoPost={onToggleRecurringAutoPost}
              onSkipNextRecurring={onSkipNextRecurring}
              onProcessDueRules={onProcessDueRules}
              onRequestConfirm={onRequestConfirm}
            />
          </div>
        )}
      </DaywellCard>

      {/* 3. Categories Manager (Moved cleanly out of Overview) */}
      <DaywellCard padding="md" radius="lg" className="space-y-3">
        <button
          type="button"
          onClick={() => setCategoriesOpen((v) => !v)}
          aria-expanded={categoriesOpen}
          className="w-full flex items-center justify-between gap-3 text-left cursor-pointer"
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <FolderCog className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Categories
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                Organize {categories.filter((c) => !c.isArchived).length} active income & expense categories
              </div>
            </div>
          </div>
          {categoriesOpen ? (
            <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          ) : (
            <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          )}
        </button>

        {categoriesOpen && (
          <div className="pt-3 border-t border-[var(--dw-divider)] space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-1 p-1 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)]">
                {(['expense', 'income'] as const).map((t) => (
                  <button
                    key={t}
                    type="button"
                    onClick={() => setCategoryTabType(t)}
                    className={`px-3 py-1 text-xs font-medium rounded-[var(--dw-radius-sm)] capitalize cursor-pointer ${
                      categoryTabType === t
                        ? 'bg-[var(--dw-elevated)] text-[var(--dw-text-primary)] shadow-xs'
                        : 'text-[var(--dw-text-muted)]'
                    }`}
                  >
                    {t}
                  </button>
                ))}
              </div>
              <div className="flex items-center gap-2">
                <DaywellButton
                  label={showArchivedCategories ? 'Hide Archived' : 'Show Archived'}
                  variant="outlined"
                  size="compact"
                  onClick={() => setShowArchivedCategories((v) => !v)}
                />
                <DaywellButton
                  label="Add Category"
                  variant="secondary"
                  size="compact"
                  leadingIcon={<Plus className="w-3.5 h-3.5" />}
                  onClick={openCreateCategory}
                />
              </div>
            </div>

            <div className="divide-y divide-[var(--dw-divider)]">
              {visibleCategories.map((cat) => {
                const catWithParent = cat as TransactionCategory & { parentId?: string };
                const parentName = catWithParent.parentId
                  ? categories.find((p) => p.id === catWithParent.parentId)?.name
                  : undefined;
                const guard = canDeleteSimpleCategory(cat.id, simpleTransactions);
                const hasPostingRef = postings.some((p) => p.categoryId === cat.id);
                const canDel = guard.canDelete && !hasPostingRef && !cat.isDefault;

                return (
                  <div key={cat.id} className="py-2.5 flex items-center justify-between gap-3">
                    <div className="flex items-center gap-2.5 min-w-0">
                      <span
                        className="w-3 h-3 rounded-sm shrink-0"
                        style={{
                          backgroundColor: cat.colorHex || SHARED_DESIGN_TOKENS.colors.primary.emerald,
                        }}
                      />
                      <div className="min-w-0">
                        <span className="text-sm font-medium text-[var(--dw-text-primary)] truncate block">
                          {cat.name}
                        </span>
                        <span className="text-xs text-[var(--dw-text-muted)]">
                          {parentName ? `Subcategory of ${parentName}` : 'Top-level category'}
                          {cat.isArchived ? ' · Archived' : ''}
                        </span>
                      </div>
                    </div>
                    <div className="flex items-center gap-1 shrink-0">
                      <DaywellIconButton
                        label="Edit category"
                        size="compact"
                        tone="muted"
                        onClick={() => openEditCategory(catWithParent)}
                        icon={<Edit3 className="w-3.5 h-3.5" />}
                      />
                      <DaywellIconButton
                        label={cat.isArchived ? 'Restore category' : 'Archive category'}
                        size="compact"
                        tone="muted"
                        onClick={() => onToggleArchiveCategory(cat.id)}
                        icon={
                          cat.isArchived ? (
                            <RotateCcw className="w-3.5 h-3.5" />
                          ) : (
                            <Archive className="w-3.5 h-3.5" />
                          )
                        }
                      />
                      <DaywellIconButton
                        label="Delete unused category"
                        size="compact"
                        tone={canDel ? 'danger' : 'muted'}
                        onClick={() => {
                          if (!canDel) {
                            setNoticeBanner(
                              `Category "${cat.name}" is in use or default. Archive it instead.`
                            );
                            return;
                          }
                          onRequestConfirm(
                            'Delete Category?',
                            `Delete unused category "${cat.name}"?`,
                            'Delete',
                            'danger',
                            () => {
                              const res = onDeleteCategory(cat.id);
                              if (!res.ok && res.error) setNoticeBanner(res.error);
                            }
                          );
                        }}
                        icon={<Trash2 className="w-3.5 h-3.5" />}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </DaywellCard>

      {/* 4. Advanced Diagnostics, Exports & Setup */}
      <DaywellCard padding="md" radius="lg" className="space-y-3">
        <button
          type="button"
          onClick={() => setDiagnosticsOpen((v) => !v)}
          aria-expanded={diagnosticsOpen}
          className="w-full flex items-center justify-between gap-3 text-left cursor-pointer"
        >
          <div className="flex items-center gap-2.5 min-w-0">
            <FileSpreadsheet className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-[var(--dw-text-primary)]">
                Advanced Tools, Exports & Diagnostics
              </div>
              <div className="text-xs text-[var(--dw-text-muted)]">
                Ledger health, exports, and starting balance setup
              </div>
            </div>
          </div>
          {diagnosticsOpen ? (
            <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          ) : (
            <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
          )}
        </button>

        {diagnosticsOpen && (
          <div className="pt-3 border-t border-[var(--dw-divider)] space-y-3 text-xs">
            <div className="flex items-center justify-between gap-2 p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)]">
              <div className="flex items-center gap-2">
                {integrityReport.isHealthy ? (
                  <CheckCircle2 className="w-4 h-4 text-[var(--dw-success)]" />
                ) : (
                  <ShieldAlert className="w-4 h-4 text-[var(--dw-warning)]" />
                )}
                <div>
                  <div className="font-semibold text-[var(--dw-text-primary)]">
                    {integrityReport.isHealthy
                      ? 'Double-entry ledger is balanced'
                      : 'Integrity check found notices'}
                  </div>
                  <div className="text-[var(--dw-text-muted)]">
                    {entries.length} recorded entries · {accounts.filter((a) => !a.isSystem).length} accounts
                  </div>
                </div>
              </div>
              <DaywellButton
                label="Exports & Audit"
                variant="outlined"
                size="compact"
                onClick={() => onNavigateTab('reports')}
              />
            </div>

            <div className="flex flex-wrap gap-2">
              <DaywellButton
                label="SMS Drafts"
                variant="secondary"
                size="compact"
                onClick={onOpenSmsDrafts}
              />
              <DaywellButton
                label="Re-open Account Setup"
                variant="outlined"
                size="compact"
                onClick={onReopenSetup}
              />
            </div>
          </div>
        )}
      </DaywellCard>

      {/* Category Modal */}
      {catModalOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label={editingCategory ? 'Edit Category' : 'Add Category'}
          className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
        >
          <form
            onSubmit={submitCategory}
            className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 shadow-xl"
          >
            <div className="flex items-center justify-between">
              <h3 className="dw-type-title text-[var(--dw-text-primary)]">
                {editingCategory ? 'Edit Category' : 'Add Category'}
              </h3>
              <DaywellIconButton
                label="Close category modal"
                size="compact"
                tone="muted"
                onClick={() => setCatModalOpen(false)}
                icon={<X className="w-4 h-4" />}
              />
            </div>

            {catError && <DaywellStatusBanner tone="error" message={catError} />}

            <div className="space-y-3 text-sm">
              <div>
                <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                  Category Name
                </label>
                <input
                  type="text"
                  value={catName}
                  onChange={(e) => setCatName(e.target.value)}
                  placeholder="e.g. Groceries, Consulting"
                  className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                />
              </div>

              <div className="grid grid-cols-2 gap-2.5">
                <div>
                  <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                    Type
                  </label>
                  <select
                    value={catType}
                    onChange={(e) => {
                      setCatType(e.target.value as 'income' | 'expense');
                      setCatParentId('');
                    }}
                    disabled={Boolean(editingCategory)}
                    className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                  >
                    <option value="expense">Expense</option>
                    <option value="income">Income</option>
                  </select>
                </div>
                <div>
                  <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                    Parent Category
                  </label>
                  <select
                    value={catParentId}
                    onChange={(e) => setCatParentId(e.target.value)}
                    className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                  >
                    <option value="">Top-level category</option>
                    {parentCandidates.map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.name}
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-[var(--dw-text-secondary)] mb-1">
                  Color
                </label>
                <div className="flex flex-wrap gap-2">
                  {CATEGORY_SWATCHES.map((hex) => (
                    <button
                      key={hex}
                      type="button"
                      onClick={() => setCatColor(hex)}
                      aria-label={`Select color ${hex}`}
                      className={`w-7 h-7 rounded-full border-2 cursor-pointer ${
                        catColor === hex
                          ? 'border-[var(--dw-text-primary)] scale-110'
                          : 'border-transparent'
                      }`}
                      style={{ backgroundColor: hex }}
                    />
                  ))}
                </div>
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <DaywellButton
                label="Cancel"
                variant="outlined"
                size="compact"
                onClick={() => setCatModalOpen(false)}
              />
              <DaywellButton
                type="submit"
                label={editingCategory ? 'Save Changes' : 'Add Category'}
                variant="primary"
                size="compact"
              />
            </div>
          </form>
        </div>
      )}
    </div>
  );
}
