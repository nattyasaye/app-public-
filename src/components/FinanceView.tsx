import React, { useMemo, useState } from 'react';
import {
  ArrowLeftRight,
  ChevronLeft,
  ChevronRight,
  Landmark,
  Plus,
  ShieldCheck,
  Smartphone,
  Wallet,
  X,
} from 'lucide-react';
import { useDaywell } from '../context/DaywellContext';
import { GREGORIAN_FULL_MONTHS, getDualDateInfo } from '../lib/calendarEngine';
import {
  computeAccountBalanceCents,
  computeCombinedBalanceCents,
  computeMonthlySummary,
  formatEtbCents,
  isBalancedDoubleEntry,
  parseEtbInputToCents,
} from '../lib/financeEngine';
import { FinanceAccount, TransactionKind } from '../types/daywell';

export const FinanceView: React.FC = () => {
  const {
    state,
    todayIso,
    addTransaction,
    voidTransaction,
    addAccount,
    updateMonthlyBudget,
  } = useDaywell();

  const [subTab, setSubTab] = useState<'overview' | 'transactions' | 'accounts'>('overview');
  const [monthCursor, setMonthCursor] = useState(todayIso.slice(0, 7));
  const [showTxModal, setShowTxModal] = useState(false);
  const [showAccountForm, setShowAccountForm] = useState(false);

  const [txKind, setTxKind] = useState<TransactionKind>('expense');
  const [txTitle, setTxTitle] = useState('');
  const [txAmountInput, setTxAmountInput] = useState('');
  const [txDate, setTxDate] = useState(todayIso);
  const [txAccountId, setTxAccountId] = useState(state.accounts[0]?.id ?? '');
  const [txToAccountId, setTxToAccountId] = useState(state.accounts[1]?.id ?? '');
  const [txCategoryId, setTxCategoryId] = useState('cat-food');
  const [txError, setTxError] = useState('');

  const [accName, setAccName] = useState('');
  const [accType, setAccType] = useState<FinanceAccount['type']>('bank');
  const [accOpeningInput, setAccOpeningInput] = useState('0');

  const [editingBudget, setEditingBudget] = useState(false);
  const [budgetInput, setBudgetInput] = useState(
    String(Math.trunc(state.monthlyBudgetCents / 100))
  );

  const shiftMonth = (delta: number) => {
    const [y, m] = monthCursor.split('-').map(Number);
    let nextM = m + delta;
    let nextY = y;
    if (nextM > 12) {
      nextM = 1;
      nextY += 1;
    } else if (nextM < 1) {
      nextM = 12;
      nextY -= 1;
    }
    setMonthCursor(`${nextY}-${String(nextM).padStart(2, '0')}`);
  };

  const monthTitle = useMemo(() => {
    const [y, m] = monthCursor.split('-').map(Number);
    return `${GREGORIAN_FULL_MONTHS[m - 1]} ${y}`;
  }, [monthCursor]);

  const summary = useMemo(
    () => computeMonthlySummary(state.transactions, state.categories, monthCursor),
    [state.transactions, state.categories, monthCursor]
  );

  const combinedBalanceCents = useMemo(
    () => computeCombinedBalanceCents(state.accounts, state.transactions),
    [state.accounts, state.transactions]
  );

  const budgetRemainingCents = state.monthlyBudgetCents - summary.expenseCents;
  const budgetPct =
    state.monthlyBudgetCents > 0
      ? Math.min(100, Math.round((summary.expenseCents / state.monthlyBudgetCents) * 100))
      : 0;

  const monthTransactions = useMemo(
    () =>
      state.transactions
        .filter((tx) => tx.date.startsWith(monthCursor))
        .sort((a, b) => b.date.localeCompare(a.date)),
    [state.transactions, monthCursor]
  );

  const allLedgerBalanced = useMemo(
    () => state.transactions.every((tx) => isBalancedDoubleEntry(tx.postings)),
    [state.transactions]
  );

  const handleOpenTxModal = (kind: TransactionKind) => {
    setTxKind(kind);
    setTxError('');
    if (kind === 'income') setTxCategoryId('cat-salary');
    if (kind === 'expense') setTxCategoryId('cat-food');
    setShowTxModal(true);
  };

  const handleSubmitTx = (e: React.FormEvent) => {
    e.preventDefault();
    const cents = parseEtbInputToCents(txAmountInput);
    if (!cents) {
      setTxError('Enter a valid positive ETB amount (max 2 decimal places).');
      return;
    }
    if (!txTitle.trim()) {
      setTxError('Enter a clear description.');
      return;
    }
    if (txKind === 'transfer' && (!txToAccountId || txToAccountId === txAccountId)) {
      setTxError('Select two different accounts for a transfer.');
      return;
    }
    addTransaction({
      kind: txKind,
      title: txTitle.trim(),
      amountCents: cents,
      date: txDate,
      accountId: txAccountId,
      toAccountId: txKind === 'transfer' ? txToAccountId : undefined,
      categoryId: txKind === 'transfer' ? undefined : txCategoryId,
    });
    setTxTitle('');
    setTxAmountInput('');
    setTxError('');
    setShowTxModal(false);
  };

  const handleAddAccount = (e: React.FormEvent) => {
    e.preventDefault();
    if (!accName.trim()) return;
    const trimmed = accOpeningInput.trim() || '0';
    const openingCents = trimmed === '0' ? 0 : parseEtbInputToCents(trimmed) ?? 0;
    addAccount({
      name: accName.trim(),
      type: accType,
      openingBalanceCents: openingCents,
    });
    setAccName('');
    setAccOpeningInput('0');
    setShowAccountForm(false);
  };

  const getAccountIcon = (type: FinanceAccount['type']) => {
    switch (type) {
      case 'bank':
        return <Landmark className="w-4 h-4" />;
      case 'mobile_money':
        return <Smartphone className="w-4 h-4" />;
      default:
        return <Wallet className="w-4 h-4" />;
    }
  };

  return (
    <div className="space-y-5 pb-8">
      <div className="flex items-start justify-between">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-muted)]">
            Your money, clearly · ETB Double-Entry
          </p>
          <h1 className="font-serif-display text-[28px] leading-9 font-bold tracking-tight text-[var(--dw-text-primary)] mt-0.5">
            Finance
          </h1>
        </div>
        <button
          type="button"
          onClick={() => handleOpenTxModal('expense')}
          className="h-10 w-10 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center hover:opacity-90"
          aria-label="Record transaction"
        >
          <Plus className="w-5 h-5" />
        </button>
      </div>

      <div className="flex items-center gap-2">
        {(
          [
            { id: 'overview', label: 'Overview' },
            { id: 'transactions', label: `Ledger (${monthTransactions.length})` },
            { id: 'accounts', label: `Accounts (${state.accounts.length})` },
          ] as const
        ).map((tab) => (
          <button
            key={tab.id}
            type="button"
            onClick={() => setSubTab(tab.id)}
            className={`px-3.5 py-1.5 rounded-full text-xs font-semibold border transition-colors ${
              subTab === tab.id
                ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                : 'border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-secondary)]'
            }`}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {subTab !== 'accounts' && (
        <div className="flex items-center justify-between px-2">
          <button
            type="button"
            onClick={() => shiftMonth(-1)}
            className="p-1.5 rounded-lg text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
            aria-label="Previous month"
          >
            <ChevronLeft className="w-4 h-4" />
          </button>
          <span className="font-serif-display text-base font-bold text-[var(--dw-text-primary)]">
            {monthTitle}
          </span>
          <button
            type="button"
            onClick={() => shiftMonth(1)}
            className="p-1.5 rounded-lg text-[var(--dw-text-secondary)] hover:bg-[var(--dw-subtle)]"
            aria-label="Next month"
          >
            <ChevronRight className="w-4 h-4" />
          </button>
        </div>
      )}

      {subTab === 'overview' && (
        <>
          <div className="rounded-2xl bg-[var(--dw-secondary-mint)]/80 border border-[var(--dw-primary)]/15 p-5">
            <div className="flex items-center justify-between">
              <span className="text-[11px] font-semibold uppercase tracking-[0.08em] text-[var(--dw-text-secondary)]">
                Remaining monthly budget
              </span>
              <button
                type="button"
                onClick={() => setEditingBudget((v) => !v)}
                className="text-xs font-semibold text-[var(--dw-primary)] hover:underline"
              >
                {editingBudget ? 'Cancel' : 'Edit limit'}
              </button>
            </div>

            <p className="text-3xl font-bold font-mono-tabular tracking-tight text-[var(--dw-text-primary)] mt-2">
              {formatEtbCents(budgetRemainingCents, { compact: true })}
            </p>
            <p className="text-xs text-[var(--dw-text-secondary)] mt-1">
              {formatEtbCents(summary.expenseCents, { compact: true })} spent of your{' '}
              {formatEtbCents(state.monthlyBudgetCents, { compact: true })} budget
            </p>

            {editingBudget && (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  const cents = parseEtbInputToCents(budgetInput);
                  if (cents) {
                    updateMonthlyBudget(cents);
                    setEditingBudget(false);
                  }
                }}
                className="flex gap-2 mt-3"
              >
                <input
                  type="text"
                  value={budgetInput}
                  onChange={(e) => setBudgetInput(e.target.value)}
                  placeholder="Monthly limit in ETB"
                  className="flex-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-1.5 text-sm font-mono-tabular"
                />
                <button
                  type="submit"
                  className="px-3.5 py-1.5 rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-xs font-semibold"
                >
                  Save
                </button>
              </form>
            )}

            <div className="h-2 w-full rounded-full bg-[var(--dw-card)]/80 overflow-hidden mt-3.5">
              <div
                className={`h-full rounded-full transition-all ${
                  budgetRemainingCents < 0 ? 'bg-red-500' : 'bg-[var(--dw-primary)]'
                }`}
                style={{ width: `${budgetPct}%` }}
              />
            </div>

            <div className="flex items-center justify-between text-xs text-[var(--dw-text-secondary)] mt-2">
              <span>{budgetPct}% used</span>
              <span className="font-mono-tabular">
                {formatEtbCents(state.monthlyBudgetCents, { compact: true })} limit
              </span>
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4">
              <p className="text-xs text-[var(--dw-text-muted)]">Income</p>
              <p className="text-xl font-bold font-mono-tabular text-[var(--dw-income)] mt-1">
                {formatEtbCents(summary.incomeCents, { compact: true })}
              </p>
            </div>
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4">
              <p className="text-xs text-[var(--dw-text-muted)]">Spent</p>
              <p className="text-xl font-bold font-mono-tabular text-[var(--dw-text-primary)] mt-1">
                {formatEtbCents(summary.expenseCents, { compact: true })}
              </p>
            </div>
          </div>

          <div className="grid grid-cols-3 gap-2">
            <button
              type="button"
              onClick={() => handleOpenTxModal('expense')}
              className="rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] py-2.5 text-xs font-semibold text-[var(--dw-text-primary)] hover:bg-[var(--dw-subtle)]"
            >
              - Expense
            </button>
            <button
              type="button"
              onClick={() => handleOpenTxModal('income')}
              className="rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] py-2.5 text-xs font-semibold text-[var(--dw-income)] hover:bg-[var(--dw-subtle)]"
            >
              + Income
            </button>
            <button
              type="button"
              onClick={() => handleOpenTxModal('transfer')}
              className="inline-flex items-center justify-center gap-1 rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] py-2.5 text-xs font-semibold text-[var(--dw-transfer)] hover:bg-[var(--dw-subtle)]"
            >
              <ArrowLeftRight className="w-3.5 h-3.5" />
              Transfer
            </button>
          </div>

          <section className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 space-y-3">
            <div className="flex items-center justify-between">
              <h2 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)]">
                Where it went
              </h2>
              <span className="text-xs font-semibold text-[var(--dw-primary)]">In ETB</span>
            </div>

            {summary.categoryBreakdown.length > 0 ? (
              <>
                <div className="h-3 w-full rounded-full overflow-hidden flex gap-0.5 bg-[var(--dw-subtle)]">
                  {summary.categoryBreakdown.map((item) => {
                    const widthPct =
                      summary.expenseCents > 0
                        ? (item.totalCents / summary.expenseCents) * 100
                        : 0;
                    return (
                      <div
                        key={item.categoryId}
                        style={{
                          width: `${widthPct}%`,
                          backgroundColor: item.colorHex,
                        }}
                        title={`${item.name}: ${formatEtbCents(item.totalCents)}`}
                      />
                    );
                  })}
                </div>
                <div className="space-y-2 pt-1">
                  {summary.categoryBreakdown.map((item) => (
                    <div
                      key={item.categoryId}
                      className="flex items-center justify-between text-sm"
                    >
                      <span className="inline-flex items-center gap-2 text-[var(--dw-text-secondary)]">
                        <span
                          className="h-2.5 w-2.5 rounded-sm"
                          style={{ backgroundColor: item.colorHex }}
                        />
                        {item.name}
                      </span>
                      <span className="font-mono-tabular font-semibold text-[var(--dw-text-primary)]">
                        {formatEtbCents(item.totalCents, { compact: true })}
                      </span>
                    </div>
                  ))}
                </div>
              </>
            ) : (
              <p className="text-sm text-[var(--dw-text-muted)]">
                No expenses recorded for {monthTitle}.
              </p>
            )}
          </section>

          <section>
            <div className="flex items-center justify-between mb-2">
              <h2 className="font-serif-display text-lg font-bold text-[var(--dw-text-primary)]">
                Recent transactions
              </h2>
              <button
                type="button"
                onClick={() => setSubTab('transactions')}
                className="text-xs font-semibold text-[var(--dw-primary)] hover:underline"
              >
                See all
              </button>
            </div>
            <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
              {monthTransactions.slice(0, 4).map((tx) => {
                const cat = state.categories.find((c) => c.id === tx.categoryId);
                const acc = state.accounts.find((a) => a.id === tx.accountId);
                const toAcc = tx.toAccountId
                  ? state.accounts.find((a) => a.id === tx.toAccountId)
                  : undefined;

                return (
                  <div
                    key={tx.id}
                    className={`flex items-center justify-between px-4 py-3 ${
                      tx.voided ? 'opacity-45 line-through' : ''
                    }`}
                  >
                    <div className="min-w-0 pr-3">
                      <p className="text-sm font-medium text-[var(--dw-text-primary)] truncate">
                        {tx.title}
                      </p>
                      <p className="text-xs text-[var(--dw-text-muted)]">
                        {getDualDateInfo(tx.date).gregorian.formatted} ·{' '}
                        {tx.kind === 'transfer'
                          ? `${acc?.name ?? ''} → ${toAcc?.name ?? ''}`
                          : `${cat?.name ?? 'General'} · ${acc?.name ?? ''}`}
                      </p>
                    </div>
                    <span
                      className={`font-mono-tabular text-sm font-semibold shrink-0 ${
                        tx.kind === 'income'
                          ? 'text-[var(--dw-income)]'
                          : tx.kind === 'transfer'
                          ? 'text-[var(--dw-transfer)]'
                          : 'text-[var(--dw-text-primary)]'
                      }`}
                    >
                      {tx.kind === 'income'
                        ? formatEtbCents(tx.amountCents, { signed: true, compact: true })
                        : tx.kind === 'expense'
                        ? formatEtbCents(-tx.amountCents, { compact: true })
                        : formatEtbCents(tx.amountCents, { compact: true })}
                    </span>
                  </div>
                );
              })}
            </div>
          </section>
        </>
      )}

      {subTab === 'transactions' && (
        <section className="space-y-3">
          <div className="flex items-center justify-between px-1">
            <span className="inline-flex items-center gap-1.5 text-xs text-[var(--dw-primary)] font-medium">
              <ShieldCheck className="w-4 h-4" />
              {allLedgerBalanced
                ? 'Double-entry invariant verified (Debits = Credits)'
                : 'Ledger imbalance detected'}
            </span>
            <button
              type="button"
              onClick={() => handleOpenTxModal('expense')}
              className="text-xs font-semibold text-[var(--dw-primary)] hover:underline"
            >
              + Add entry
            </button>
          </div>

          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
            {monthTransactions.map((tx) => {
              const cat = state.categories.find((c) => c.id === tx.categoryId);
              const acc = state.accounts.find((a) => a.id === tx.accountId);
              const toAcc = tx.toAccountId
                ? state.accounts.find((a) => a.id === tx.toAccountId)
                : undefined;

              return (
                <div
                  key={tx.id}
                  className="flex items-center justify-between gap-3 px-4 py-3.5"
                >
                  <div className={`min-w-0 flex-1 ${tx.voided ? 'opacity-45 line-through' : ''}`}>
                    <p className="text-sm font-medium text-[var(--dw-text-primary)] truncate">
                      {tx.title}
                    </p>
                    <p className="text-xs text-[var(--dw-text-muted)]">
                      {getDualDateInfo(tx.date).gregorian.formatted} ·{' '}
                      {tx.kind === 'transfer'
                        ? `Transfer: ${acc?.name ?? ''} → ${toAcc?.name ?? ''}`
                        : `${cat?.name ?? ''} · ${acc?.name ?? ''}`}
                    </p>
                  </div>
                  <div className="flex items-center gap-3 shrink-0">
                    <span
                      className={`font-mono-tabular text-sm font-semibold ${
                        tx.voided
                          ? 'opacity-45 line-through text-[var(--dw-text-muted)]'
                          : tx.kind === 'income'
                          ? 'text-[var(--dw-income)]'
                          : tx.kind === 'transfer'
                          ? 'text-[var(--dw-transfer)]'
                          : 'text-[var(--dw-text-primary)]'
                      }`}
                    >
                      {tx.kind === 'income'
                        ? formatEtbCents(tx.amountCents, { signed: true })
                        : tx.kind === 'expense'
                        ? formatEtbCents(-tx.amountCents)
                        : formatEtbCents(tx.amountCents)}
                    </span>
                    <button
                      type="button"
                      onClick={() => voidTransaction(tx.id)}
                      className="text-[11px] font-semibold px-2 py-1 rounded-lg border border-[var(--dw-border)] text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]"
                    >
                      {tx.voided ? 'Restore' : 'Void'}
                    </button>
                  </div>
                </div>
              );
            })}

            {monthTransactions.length === 0 && (
              <div className="p-6 text-center text-sm text-[var(--dw-text-muted)]">
                No transactions in {monthTitle}.
              </div>
            )}
          </div>
        </section>
      )}

      {subTab === 'accounts' && (
        <section className="space-y-4">
          <div className="rounded-2xl bg-[#1B4D3E] text-white p-5">
            <span className="text-[11px] font-semibold uppercase tracking-[0.08em] text-white/80">
              Combined active assets
            </span>
            <p className="text-3xl font-bold font-mono-tabular mt-1">
              {formatEtbCents(combinedBalanceCents)}
            </p>
            <p className="text-xs text-white/80 mt-1">
              Integer-cents reconciled across {state.accounts.length} ETB accounts
            </p>
          </div>

          <div className="flex justify-end">
            <button
              type="button"
              onClick={() => setShowAccountForm((v) => !v)}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] text-xs font-semibold"
            >
              <Plus className="w-3.5 h-3.5" />
              Add account
            </button>
          </div>

          {showAccountForm && (
            <form
              onSubmit={handleAddAccount}
              className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] p-4 space-y-3"
            >
              <input
                type="text"
                value={accName}
                onChange={(e) => setAccName(e.target.value)}
                placeholder="Account name (e.g. Dashen Bank)"
                className="w-full rounded-xl border border-[var(--dw-border)] px-3 py-2 text-sm"
              />
              <div className="flex gap-2">
                <select
                  value={accType}
                  onChange={(e) => setAccType(e.target.value as FinanceAccount['type'])}
                  className="rounded-xl border border-[var(--dw-border)] px-3 py-2 text-sm"
                >
                  <option value="bank">Bank</option>
                  <option value="mobile_money">Mobile Money</option>
                  <option value="cash">Cash</option>
                  <option value="savings">Savings</option>
                </select>
                <input
                  type="text"
                  value={accOpeningInput}
                  onChange={(e) => setAccOpeningInput(e.target.value)}
                  placeholder="Opening ETB"
                  className="flex-1 rounded-xl border border-[var(--dw-border)] px-3 py-2 text-sm font-mono-tabular"
                />
                <button
                  type="submit"
                  className="px-4 py-2 rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] text-white text-xs font-semibold"
                >
                  Save
                </button>
              </div>
            </form>
          )}

          <div className="rounded-2xl border border-[var(--dw-border)] bg-[var(--dw-card)] divide-y divide-[var(--dw-divider)]">
            {state.accounts.map((acc) => {
              const bal = computeAccountBalanceCents(acc, state.transactions);
              return (
                <div
                  key={acc.id}
                  className="flex items-center justify-between px-4 py-3.5"
                >
                  <div className="flex items-center gap-3">
                    <div className="h-9 w-9 rounded-xl bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)] flex items-center justify-center">
                      {getAccountIcon(acc.type)}
                    </div>
                    <div>
                      <p className="text-sm font-semibold text-[var(--dw-text-primary)]">
                        {acc.name}
                      </p>
                      <p className="text-xs text-[var(--dw-text-muted)] capitalize">
                        {acc.type.replace('_', ' ')}
                      </p>
                    </div>
                  </div>
                  <span className="font-mono-tabular text-sm font-bold text-[var(--dw-text-primary)]">
                    {formatEtbCents(bal)}
                  </span>
                </div>
              );
            })}
          </div>
        </section>
      )}

      {showTxModal && (
        <div
          className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/45 p-0 sm:p-4"
          onClick={() => setShowTxModal(false)}
        >
          <div
            className="w-full max-w-md rounded-t-3xl sm:rounded-3xl bg-[var(--dw-card)] border border-[var(--dw-border)] p-6 shadow-xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-center justify-between mb-4">
              <h2 className="font-serif-display text-xl font-bold text-[var(--dw-text-primary)]">
                Record ETB Entry
              </h2>
              <button
                type="button"
                onClick={() => setShowTxModal(false)}
                className="p-1.5 rounded-full text-[var(--dw-text-muted)] hover:bg-[var(--dw-subtle)]"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="grid grid-cols-3 gap-2 mb-4">
              {(['expense', 'income', 'transfer'] as const).map((k) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => {
                    setTxKind(k);
                    if (k === 'income') setTxCategoryId('cat-salary');
                    if (k === 'expense') setTxCategoryId('cat-food');
                  }}
                  className={`py-2 rounded-xl text-xs font-semibold capitalize border ${
                    txKind === k
                      ? 'border-[var(--dw-primary)] bg-[var(--dw-secondary-mint)] text-[var(--dw-primary)]'
                      : 'border-[var(--dw-border)] text-[var(--dw-text-secondary)]'
                  }`}
                >
                  {k}
                </button>
              ))}
            </div>

            <form onSubmit={handleSubmitTx} className="space-y-3">
              <div>
                <label className="block text-[11px] font-semibold uppercase tracking-wider text-[var(--dw-text-muted)] mb-1">
                  Amount (ETB)
                </label>
                <input
                  type="text"
                  autoFocus
                  value={txAmountInput}
                  onChange={(e) => setTxAmountInput(e.target.value)}
                  placeholder="0.00"
                  className="w-full rounded-xl border-2 border-[var(--dw-primary)] bg-[var(--dw-card)] px-3.5 py-2.5 text-xl font-bold font-mono-tabular focus:outline-none"
                />
              </div>

              <input
                type="text"
                value={txTitle}
                onChange={(e) => setTxTitle(e.target.value)}
                placeholder="Description (e.g. Groceries, Transfer to Savings)"
                className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3.5 py-2.5 text-sm focus:outline-none focus:border-[var(--dw-primary)]"
              />

              <div className="grid grid-cols-2 gap-2">
                <div>
                  <label className="block text-[11px] text-[var(--dw-text-muted)] mb-1">
                    {txKind === 'transfer' ? 'From Account' : 'Account'}
                  </label>
                  <select
                    value={txAccountId}
                    onChange={(e) => setTxAccountId(e.target.value)}
                    className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-xs"
                  >
                    {state.accounts.map((a) => (
                      <option key={a.id} value={a.id}>
                        {a.name}
                      </option>
                    ))}
                  </select>
                </div>

                {txKind === 'transfer' ? (
                  <div>
                    <label className="block text-[11px] text-[var(--dw-text-muted)] mb-1">
                      To Account
                    </label>
                    <select
                      value={txToAccountId}
                      onChange={(e) => setTxToAccountId(e.target.value)}
                      className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-xs"
                    >
                      {state.accounts.map((a) => (
                        <option key={a.id} value={a.id}>
                          {a.name}
                        </option>
                      ))}
                    </select>
                  </div>
                ) : (
                  <div>
                    <label className="block text-[11px] text-[var(--dw-text-muted)] mb-1">
                      Category
                    </label>
                    <select
                      value={txCategoryId}
                      onChange={(e) => setTxCategoryId(e.target.value)}
                      className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-xs"
                    >
                      {state.categories
                        .filter((c) => c.type === txKind && !c.isArchived)
                        .map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name}
                          </option>
                        ))}
                    </select>
                  </div>
                )}
              </div>

              <div>
                <label className="block text-[11px] text-[var(--dw-text-muted)] mb-1">
                  Date
                </label>
                <input
                  type="date"
                  value={txDate}
                  onChange={(e) => setTxDate(e.target.value)}
                  className="w-full rounded-xl border border-[var(--dw-border)] bg-[var(--dw-card)] px-3 py-2 text-xs"
                />
              </div>

              {txError && <p className="text-xs text-red-600">{txError}</p>}

              <button
                type="submit"
                className="w-full rounded-xl bg-[var(--dw-primary)] dark:bg-[#1B4D3E] py-3 text-sm font-semibold text-white"
              >
                Post Balanced Entry
              </button>
            </form>
          </div>
        </div>
      )}
    </div>
  );
};
