import React, { useEffect, useMemo, useState } from 'react';
import { X } from 'lucide-react';
import {
  Account,
  Debt,
  isActiveVerifiedEtbAccount,
  Party,
  TransactionCategory,
} from '../../domain/financeV7Engine';
import { DEFAULT_EXPENSE_CATEGORIES } from '../../domain/doubleEntryFinance';
import { formatBirr } from '../../domain/financialEngine';
import { CalendarDate } from '../../domain/date';
import { SHARED_DESIGN_TOKENS } from '../../domain/sharedFoundation';
import {
  CashSettleDebtPayload,
  centsToInputText,
  ComposerKind,
  CreatePartyOptions,
  FinanceComposerPrefill,
  NonCashSettleDebtPayload,
  OpeningDebtPayload,
  tryParseStrictDecimalToCents,
  UpdateDebtMetadataPayload,
  UpdatePartyPayload,
} from './financeV7Types';
import {
  DaywellButton,
  DaywellIconButton,
  DaywellStatusBanner,
} from '../ui';

const PARTY_TYPE_OPTIONS: Array<{ value: string; label: string }> = [
  { value: 'person', label: 'Person' },
  { value: 'friend', label: 'Friend' },
  { value: 'family', label: 'Family' },
  { value: 'colleague', label: 'Colleague' },
  { value: 'merchant', label: 'Merchant' },
  { value: 'organization', label: 'Organization' },
];

export interface PersonFormModalProps {
  isOpen: boolean;
  editingParty?: Party | null;
  parties: Party[];
  onClose: () => void;
  onCreateParty?: (name: string, options?: CreatePartyOptions) => Party;
  onUpdateParty?: (
    payload: UpdatePartyPayload
  ) => { ok: boolean; error?: string; party?: Party };
  onSaved?: (party: Party) => void;
}

export function PersonFormModal({
  isOpen,
  editingParty,
  parties,
  onClose,
  onCreateParty,
  onUpdateParty,
  onSaved,
}: PersonFormModalProps) {
  const [name, setName] = useState(() => editingParty?.name ?? '');
  const [partyType, setPartyType] = useState(() => editingParty?.partyType || 'person');
  const [phone, setPhone] = useState(() => editingParty?.phone ?? '');
  const [notes, setNotes] = useState(() => editingParty?.notes ?? '');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!isOpen) return;
    setName(editingParty?.name ?? '');
    setPartyType(editingParty?.partyType || 'person');
    setPhone(editingParty?.phone ?? '');
    setNotes(editingParty?.notes ?? '');
    setError(null);
  }, [isOpen, editingParty]);

  const duplicateMatches = useMemo(() => {
    const norm = name.trim().toLowerCase();
    if (!norm) return [];
    return parties.filter(
      (p) => p.id !== editingParty?.id && p.name.trim().toLowerCase() === norm
    );
  }, [name, parties, editingParty?.id]);

  if (!isOpen) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const cleanName = name.trim();
    if (!cleanName) {
      setError('Person or organization name is required.');
      return;
    }
    if (editingParty) {
      if (!onUpdateParty) {
        setError('Editing person details is unavailable here.');
        return;
      }
      const res = onUpdateParty({
        partyId: editingParty.id,
        name: cleanName,
        partyType,
        phone: phone.trim() || undefined,
        notes: notes.trim() || undefined,
      });
      if (!res.ok) {
        setError(res.error || 'Could not update person details.');
        return;
      }
      if (res.party) onSaved?.(res.party);
      onClose();
      return;
    }

    if (!onCreateParty) {
      setError('Creating a new person is unavailable here.');
      return;
    }
    const created = onCreateParty(cleanName, {
      partyType,
      phone: phone.trim() || undefined,
      notes: notes.trim() || undefined,
      allowDuplicate: true,
    });
    onSaved?.(created);
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={editingParty ? 'Edit Person' : 'Add Person'}
      className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
      >
        <div className="flex items-center justify-between gap-2">
          <h3 className="dw-type-title text-[var(--dw-text-primary)]">
            {editingParty ? 'Edit Person' : 'New Person'}
          </h3>
          <DaywellIconButton
            label="Close"
            size="compact"
            tone="muted"
            onClick={onClose}
            icon={<X className="w-4 h-4" />}
          />
        </div>

        {error && <DaywellStatusBanner tone="error" message={error} />}

        {duplicateMatches.length > 0 && (
          <DaywellStatusBanner
            tone="warning"
            message={`Another record named "${duplicateMatches[0].name}"${
              duplicateMatches[0].isArchived ? ' (archived)' : ''
            } already exists. You can still save if this is a different person.`}
          />
        )}

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Name
          </label>
          <input
            type="text"
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="e.g. Sara Tadesse"
            className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
              Type
            </label>
            <select
              value={partyType}
              onChange={(e) => setPartyType(e.target.value)}
              className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
            >
              {PARTY_TYPE_OPTIONS.map((opt) => (
                <option key={opt.value} value={opt.value}>
                  {opt.label}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
              Phone (Optional)
            </label>
            <input
              type="tel"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              placeholder="+251 9..."
              className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
            />
          </div>
        </div>

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Notes (Optional)
          </label>
          <textarea
            rows={2}
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Context, relationship, or reminder"
            className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <DaywellButton label="Cancel" variant="text" size="compact" onClick={onClose} />
          <DaywellButton
            type="submit"
            label={editingParty ? 'Save Changes' : 'Create Person'}
            variant="primary"
            size="compact"
          />
        </div>
      </form>
    </div>
  );
}

export interface AddBalanceModalProps {
  isOpen: boolean;
  defaultPartyId?: string;
  parties: Party[];
  onClose: () => void;
  onOpenComposer: (
    kind: ComposerKind,
    correctedFromEntryId?: string,
    prefill?: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'>
  ) => void;
  onRecordOpeningDebt?: (payload: OpeningDebtPayload) => { ok: boolean; error?: string };
  onCreateParty?: (name: string, options?: CreatePartyOptions) => Party;
}

export function AddBalanceModal({
  isOpen,
  defaultPartyId,
  parties,
  onClose,
  onOpenComposer,
  onRecordOpeningDebt,
  onCreateParty,
}: AddBalanceModalProps) {
  const todayIso = useMemo(() => CalendarDate.today().toIsoString(), []);
  const activeParties = useMemo(() => parties.filter((p) => !p.isArchived), [parties]);

  const [mode, setMode] = useState<'cash_now' | 'opening_balance'>('cash_now');
  const [debtType, setDebtType] = useState<'receivable' | 'payable'>('receivable');
  const [partyId, setPartyId] = useState('');
  const [newPartyName, setNewPartyName] = useState('');
  const [amountStr, setAmountStr] = useState('');
  const [occurrenceDate, setOccurrenceDate] = useState(todayIso);
  const [dueDate, setDueDate] = useState('');
  const [description, setDescription] = useState('');
  const [notes, setNotes] = useState('');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!isOpen) return;
    setMode('cash_now');
    setDebtType('receivable');
    const matched =
      defaultPartyId && activeParties.some((p) => p.id === defaultPartyId)
        ? defaultPartyId
        : activeParties[0]?.id || '';
    setPartyId(matched);
    setNewPartyName('');
    setAmountStr('');
    setOccurrenceDate(todayIso);
    setDueDate('');
    setDescription('');
    setNotes('');
    setError(null);
  }, [isOpen, defaultPartyId, activeParties, todayIso]);

  if (!isOpen) return null;

  const handleContinueCashFlow = (kind: 'lend' | 'borrow' | 'split') => {
    const prefill: Omit<FinanceComposerPrefill, 'nonce' | 'kind' | 'correctedFromEntryId'> = {
      ...(partyId ? { partyId } : {}),
      ...(amountStr.trim() ? { amountText: amountStr.trim() } : {}),
      ...(description.trim() ? { description: description.trim() } : {}),
      ...(occurrenceDate ? { occurrenceDate, movementDate: occurrenceDate } : {}),
    };
    onClose();
    onOpenComposer(kind, undefined, prefill);
  };

  const handleSubmitOpening = (e: React.FormEvent) => {
    e.preventDefault();
    if (!onRecordOpeningDebt) {
      setError('Recording opening balances is unavailable here.');
      return;
    }
    const principalCents = tryParseStrictDecimalToCents(amountStr);
    if (principalCents === null || principalCents <= 0) {
      setError('Enter a valid positive ETB amount.');
      return;
    }
    const cleanDescription = description.trim();
    if (!cleanDescription) {
      setError('Description is required.');
      return;
    }

    let resolvedPartyId = partyId.trim() || undefined;
    if (!resolvedPartyId && newPartyName.trim() && onCreateParty) {
      const created = onCreateParty(newPartyName.trim(), { allowDuplicate: true });
      resolvedPartyId = created.id;
    }
    if (debtType === 'payable' && !resolvedPartyId) {
      setError('Select or create a person for an "I owe someone" opening balance.');
      return;
    }

    const res = onRecordOpeningDebt({
      debtType,
      partyId: resolvedPartyId,
      principalCents,
      occurrenceDate,
      dueDate: dueDate.trim() || undefined,
      description: cleanDescription,
      notes: notes.trim() || undefined,
    });
    if (!res.ok) {
      setError(res.error || 'Could not record opening balance.');
      return;
    }
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Add Balance"
      className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
    >
      <div className="w-full max-w-lg rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-4 text-xs shadow-xl max-h-[90vh] overflow-y-auto">
        <div className="flex items-center justify-between gap-2">
          <div>
            <h3 className="dw-type-title text-[var(--dw-text-primary)]">Add Balance</h3>
            <p className="text-[11px] text-[var(--dw-text-muted)]">
              Record new lending/borrowing or an existing balance from before Daywell
            </p>
          </div>
          <DaywellIconButton
            label="Close"
            size="compact"
            tone="muted"
            onClick={onClose}
            icon={<X className="w-4 h-4" />}
          />
        </div>

        <div className="grid grid-cols-2 gap-1.5 p-1 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)]">
          <button
            type="button"
            onClick={() => {
              setMode('cash_now');
              setError(null);
            }}
            className={`min-h-[38px] px-3 py-1.5 rounded-[var(--dw-radius-sm)] font-semibold cursor-pointer ${
              mode === 'cash_now'
                ? 'bg-[var(--dw-primary-brand)] text-white'
                : 'text-[var(--dw-text-secondary)]'
            }`}
          >
            Money moved now
          </button>
          <button
            type="button"
            onClick={() => {
              setMode('opening_balance');
              setError(null);
            }}
            className={`min-h-[38px] px-3 py-1.5 rounded-[var(--dw-radius-sm)] font-semibold cursor-pointer ${
              mode === 'opening_balance'
                ? 'bg-[var(--dw-primary-brand)] text-white'
                : 'text-[var(--dw-text-secondary)]'
            }`}
          >
            Existing balance from before
          </button>
        </div>

        {error && <DaywellStatusBanner tone="error" message={error} />}

        {mode === 'cash_now' ? (
          <div className="space-y-3">
            <DaywellStatusBanner
              tone="info"
              message="Choose whether cash moved from/to one of your ETB accounts now, or split an expense with someone."
            />
            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Person (Optional prefill)
              </label>
              <select
                value={partyId}
                onChange={(e) => setPartyId(e.target.value)}
                className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              >
                <option value="">Select in composer / Unassigned</option>
                {activeParties.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-3 gap-2 pt-1">
              <DaywellButton
                label="Lend Money"
                variant="primary"
                size="compact"
                fullWidth
                onClick={() => handleContinueCashFlow('lend')}
              />
              <DaywellButton
                label="Borrow Money"
                variant="secondary"
                size="compact"
                fullWidth
                onClick={() => handleContinueCashFlow('borrow')}
              />
              <DaywellButton
                label="Split Expense"
                variant="outlined"
                size="compact"
                fullWidth
                onClick={() => handleContinueCashFlow('split')}
              />
            </div>
          </div>
        ) : (
          <form onSubmit={handleSubmitOpening} className="space-y-3">
            <DaywellStatusBanner
              tone="info"
              message="Opening balances record pre-existing ETB amounts against Opening Balance Equity without changing your cash or bank balances."
            />

            <div className="grid grid-cols-2 gap-1.5">
              <button
                type="button"
                onClick={() => setDebtType('receivable')}
                className={`min-h-[40px] px-3 py-1.5 rounded-[var(--dw-radius-sm)] border font-semibold cursor-pointer ${
                  debtType === 'receivable'
                    ? 'bg-[var(--dw-income-container)] text-[var(--dw-on-income-container)] border-[var(--dw-income)]/40'
                    : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]'
                }`}
              >
                Someone owes me
              </button>
              <button
                type="button"
                onClick={() => setDebtType('payable')}
                className={`min-h-[40px] px-3 py-1.5 rounded-[var(--dw-radius-sm)] border font-semibold cursor-pointer ${
                  debtType === 'payable'
                    ? 'bg-[var(--dw-expense-container)] text-[var(--dw-on-expense-container)] border-[var(--dw-expense)]/40'
                    : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]'
                }`}
              >
                I owe someone
              </button>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  {debtType === 'payable' ? 'Person (Required)' : 'Person (Optional for receivable)'}
                </label>
                <select
                  value={partyId}
                  onChange={(e) => setPartyId(e.target.value)}
                  className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                >
                  <option value="">
                    {debtType === 'receivable' ? 'Leave Unassigned / Add New Below' : '— Add New Below —'}
                  </option>
                  {activeParties.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                    </option>
                  ))}
                </select>
              </div>
              {!partyId && onCreateParty ? (
                <div>
                  <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                    Or New Person Name
                  </label>
                  <input
                    type="text"
                    value={newPartyName}
                    onChange={(e) => setNewPartyName(e.target.value)}
                    placeholder="e.g. Abebe"
                    className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
                  />
                </div>
              ) : (
                <div>
                  <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                    Amount (ETB)
                  </label>
                  <input
                    type="number"
                    step="0.01"
                    value={amountStr}
                    onChange={(e) => setAmountStr(e.target.value)}
                    placeholder="0.00"
                    className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                  />
                </div>
              )}
            </div>

            {!partyId && onCreateParty && (
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Amount (ETB)
                </label>
                <input
                  type="number"
                  step="0.01"
                  value={amountStr}
                  onChange={(e) => setAmountStr(e.target.value)}
                  placeholder="0.00"
                  className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
            )}

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Description
              </label>
              <input
                type="text"
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                placeholder="e.g. Prior travel split or opening balance"
                className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              />
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  As-of Date
                </label>
                <input
                  type="date"
                  value={occurrenceDate}
                  onChange={(e) => setOccurrenceDate(e.target.value)}
                  className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
              <div>
                <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                  Due Date (Optional)
                </label>
                <input
                  type="date"
                  value={dueDate}
                  onChange={(e) => setDueDate(e.target.value)}
                  className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
                />
              </div>
            </div>

            <div>
              <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
                Notes (Optional)
              </label>
              <textarea
                rows={2}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                placeholder="Optional note"
                className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
              />
            </div>

            <div className="flex justify-end gap-2 pt-2">
              <DaywellButton label="Cancel" variant="text" size="compact" onClick={onClose} />
              <DaywellButton
                type="submit"
                label="Record Opening Balance"
                variant="primary"
                size="compact"
              />
            </div>
          </form>
        )}
      </div>
    </div>
  );
}

export interface CashSettlementModalProps {
  debt: Debt | null;
  partyName: string;
  accounts: Account[];
  categories: TransactionCategory[];
  onClose: () => void;
  onSettleDebt: (payload: CashSettleDebtPayload) => { ok: boolean; error?: string };
}

export function CashSettlementModal({
  debt,
  partyName,
  accounts,
  categories,
  onClose,
  onSettleDebt,
}: CashSettlementModalProps) {
  const todayIso = useMemo(() => CalendarDate.today().toIsoString(), []);
  const liquidEtbAccounts = useMemo(
    () =>
      accounts.filter(
        (a) =>
          isActiveVerifiedEtbAccount(a) &&
          a.type === 'asset' &&
          a.subType !== 'savings_vault' &&
          a.subType !== 'receivable'
      ),
    [accounts]
  );
  const feeCategoryOptions = useMemo(() => {
    const exp = categories.filter((c) => c.type === 'expense' && !c.isArchived);
    if (exp.some((c) => c.id === 'cat-fees')) return exp;
    return [
      {
        id: 'cat-fees',
        name: 'Financial Fees',
        type: 'expense' as const,
        colorHex:
          DEFAULT_EXPENSE_CATEGORIES.find((c) => c.id === 'cat-fees')?.colorHex ??
          SHARED_DESIGN_TOKENS.colors.text.mutedLight,
        isArchived: false,
      },
      ...exp,
    ];
  }, [categories]);

  const [accountId, setAccountId] = useState('');
  const [principalStr, setPrincipalStr] = useState('');
  const [interestStr, setInterestStr] = useState('0');
  const [feeStr, setFeeStr] = useState('0');
  const [feeCategoryId, setFeeCategoryId] = useState('cat-fees');
  const [dateIso, setDateIso] = useState(todayIso);
  const [description, setDescription] = useState('');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!debt) return;
    setAccountId(liquidEtbAccounts[0]?.id || '');
    setPrincipalStr(centsToInputText(debt.outstandingCents));
    setInterestStr('0');
    setFeeStr('0');
    setFeeCategoryId('cat-fees');
    setDateIso(todayIso);
    setDescription(`Debt Settlement: ${partyName}`);
    setError(null);
  }, [debt, partyName, liquidEtbAccounts, todayIso]);

  if (!debt) return null;

  const parsedPrincipal = tryParseStrictDecimalToCents(principalStr) ?? 0;
  const parsedInterest = tryParseStrictDecimalToCents(interestStr || '0') ?? 0;
  const parsedFee = tryParseStrictDecimalToCents(feeStr || '0') ?? 0;
  const netCashMove =
    debt.debtType === 'receivable'
      ? parsedPrincipal + parsedInterest - parsedFee
      : parsedPrincipal + parsedInterest + parsedFee;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!accountId || !liquidEtbAccounts.some((a) => a.id === accountId)) {
      setError('Select an active ETB cash or bank account.');
      return;
    }
    const principalCents = tryParseStrictDecimalToCents(principalStr);
    const interestCents = interestStr.trim() ? tryParseStrictDecimalToCents(interestStr) : 0;
    const feeCents = feeStr.trim() ? tryParseStrictDecimalToCents(feeStr) : 0;
    if (
      principalCents === null ||
      principalCents <= 0 ||
      interestCents === null ||
      interestCents < 0 ||
      feeCents === null ||
      feeCents < 0
    ) {
      setError('Enter valid ETB principal, interest, and fee amounts (up to 2 decimal places).');
      return;
    }
    if (principalCents > debt.outstandingCents) {
      setError(`Principal cannot exceed remaining balance (${formatBirr(debt.outstandingCents)}).`);
      return;
    }
    const res = onSettleDebt({
      debtId: debt.id,
      accountId,
      principalCents,
      interestCents,
      feeCents,
      dateIso,
      feeCategoryId: feeCents > 0 ? feeCategoryId : undefined,
      description: description.trim() || undefined,
    });
    if (!res.ok) {
      setError(res.error || 'Could not settle debt.');
      return;
    }
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Cash Settle Debt"
      className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl max-h-[90vh] overflow-y-auto"
      >
        <div className="flex items-center justify-between gap-2">
          <div>
            <h3 className="dw-type-title text-[var(--dw-text-primary)]">
              Cash Settlement · {partyName}
            </h3>
            <p className="text-[11px] text-[var(--dw-text-muted)]">
              Remaining balance:{' '}
              <span className="font-mono font-semibold text-[var(--dw-text-primary)]">
                {formatBirr(debt.outstandingCents)}
              </span>
            </p>
          </div>
          <DaywellIconButton
            label="Close"
            size="compact"
            tone="muted"
            onClick={onClose}
            icon={<X className="w-4 h-4" />}
          />
        </div>

        {error && <DaywellStatusBanner tone="error" message={error} />}

        {liquidEtbAccounts.length === 0 && (
          <DaywellStatusBanner
            tone="warning"
            message="No active ETB cash or bank accounts are available for cash settlement."
          />
        )}

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            {debt.debtType === 'receivable' ? 'Deposit To Account' : 'Pay From Account'}
          </label>
          <select
            value={accountId}
            onChange={(e) => setAccountId(e.target.value)}
            className="w-full min-h-[42px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          >
            {liquidEtbAccounts.length === 0 ? (
              <option value="">No active ETB account</option>
            ) : (
              liquidEtbAccounts.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.name}
                </option>
              ))
            )}
          </select>
        </div>

        <div className="grid grid-cols-3 gap-2">
          <div>
            <div className="flex items-center justify-between gap-1 mb-1">
              <label className="font-medium text-[var(--dw-text-secondary)]">Principal</label>
              <button
                type="button"
                onClick={() => setPrincipalStr(centsToInputText(debt.outstandingCents))}
                className="text-[10px] font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer"
              >
                Full
              </button>
            </div>
            <input
              type="number"
              step="0.01"
              value={principalStr}
              onChange={(e) => setPrincipalStr(e.target.value)}
              className="w-full min-h-[40px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">Interest</label>
            <input
              type="number"
              step="0.01"
              value={interestStr}
              onChange={(e) => setInterestStr(e.target.value)}
              className="w-full min-h-[40px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">Fee</label>
            <input
              type="number"
              step="0.01"
              value={feeStr}
              onChange={(e) => setFeeStr(e.target.value)}
              className="w-full min-h-[40px] px-2.5 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
        </div>

        <p className="text-[11px] text-[var(--dw-text-muted)]">
          Fees and interest are posted separately — fees are always your expense and never adjust the balance owed.
        </p>

        {parsedFee > 0 && (
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
              Fee Category
            </label>
            <select
              value={feeCategoryId}
              onChange={(e) => setFeeCategoryId(e.target.value)}
              className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
            >
              {feeCategoryOptions.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </div>
        )}

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
              Settlement Date
            </label>
            <input
              type="date"
              value={dateIso}
              onChange={(e) => setDateIso(e.target.value)}
              className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
              Description
            </label>
            <input
              type="text"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
            />
          </div>
        </div>

        <div className="p-2.5 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] flex items-center justify-between">
          <span className="text-[11px] text-[var(--dw-text-secondary)]">
            {debt.debtType === 'receivable' ? 'Net cash received' : 'Total cash paid'}
          </span>
          <span className="font-mono font-bold text-[var(--dw-text-primary)] tabular-nums">
            {formatBirr(Math.max(0, netCashMove))}
          </span>
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <DaywellButton label="Cancel" variant="text" size="compact" onClick={onClose} />
          <DaywellButton
            type="submit"
            label="Post Settlement"
            variant="primary"
            size="compact"
            disabled={liquidEtbAccounts.length === 0}
          />
        </div>
      </form>
    </div>
  );
}

export interface NonCashSettlementModalProps {
  debt: Debt | null;
  partyName: string;
  onClose: () => void;
  onNonCashSettleDebt?: (payload: NonCashSettleDebtPayload) => { ok: boolean; error?: string };
}

export function NonCashSettlementModal({
  debt,
  partyName,
  onClose,
  onNonCashSettleDebt,
}: NonCashSettlementModalProps) {
  const todayIso = useMemo(() => CalendarDate.today().toIsoString(), []);
  const [principalStr, setPrincipalStr] = useState('');
  const [settlementDate, setSettlementDate] = useState(todayIso);
  const [description, setDescription] = useState('');
  const [note, setNote] = useState('');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!debt) return;
    setPrincipalStr(centsToInputText(debt.outstandingCents));
    setSettlementDate(todayIso);
    setDescription(`Non-cash settlement: ${partyName}`);
    setNote('');
    setError(null);
  }, [debt, partyName, todayIso]);

  if (!debt) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!onNonCashSettleDebt) {
      setError('Non-cash settlement is unavailable here.');
      return;
    }
    const principalCents = tryParseStrictDecimalToCents(principalStr);
    if (principalCents === null || principalCents <= 0) {
      setError('Enter a valid positive ETB principal amount.');
      return;
    }
    if (principalCents > debt.outstandingCents) {
      setError(`Amount cannot exceed remaining balance (${formatBirr(debt.outstandingCents)}).`);
      return;
    }
    if (!description.trim()) {
      setError('Description is required for a non-cash settlement.');
      return;
    }
    const res = onNonCashSettleDebt({
      debtId: debt.id,
      principalCents,
      settlementDate,
      description: description.trim(),
      settlementNote: note.trim() || undefined,
    });
    if (!res.ok) {
      setError(res.error || 'Could not record non-cash settlement.');
      return;
    }
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Non-Cash Settle Debt"
      className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
      >
        <div className="flex items-center justify-between gap-2">
          <div>
            <h3 className="dw-type-title text-[var(--dw-text-primary)]">
              Non-Cash Settlement · {partyName}
            </h3>
            <p className="text-[11px] text-[var(--dw-text-muted)]">
              Remaining balance:{' '}
              <span className="font-mono font-semibold text-[var(--dw-text-primary)]">
                {formatBirr(debt.outstandingCents)}
              </span>
            </p>
          </div>
          <DaywellIconButton
            label="Close"
            size="compact"
            tone="muted"
            onClick={onClose}
            icon={<X className="w-4 h-4" />}
          />
        </div>

        <DaywellStatusBanner
          tone="info"
          message="Reduces the balance via Opening Balance Equity (e.g. mutual agreement, barter, or prior external settlement) with no cash, bank, fee, or interest postings."
        />

        {error && <DaywellStatusBanner tone="error" message={error} />}

        <div className="grid grid-cols-2 gap-3">
          <div>
            <div className="flex items-center justify-between gap-1 mb-1">
              <label className="font-medium text-[var(--dw-text-secondary)]">Principal (ETB)</label>
              <button
                type="button"
                onClick={() => setPrincipalStr(centsToInputText(debt.outstandingCents))}
                className="text-[10px] font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer"
              >
                Full
              </button>
            </div>
            <input
              type="number"
              step="0.01"
              value={principalStr}
              onChange={(e) => setPrincipalStr(e.target.value)}
              className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
          <div>
            <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">Date</label>
            <input
              type="date"
              value={settlementDate}
              onChange={(e) => setSettlementDate(e.target.value)}
              className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
            />
          </div>
        </div>

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Description
          </label>
          <input
            type="text"
            value={description}
            onChange={(e) => setDescription(e.target.value)}
            placeholder="e.g. Settled via mutual exchange"
            className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Note (Optional)
          </label>
          <input
            type="text"
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Optional explanation"
            className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <DaywellButton label="Cancel" variant="text" size="compact" onClick={onClose} />
          <DaywellButton
            type="submit"
            label="Post Non-Cash Settlement"
            variant="primary"
            size="compact"
          />
        </div>
      </form>
    </div>
  );
}

export interface EditDebtInfoModalProps {
  debt: Debt | null;
  onClose: () => void;
  onUpdateDebtMetadata?: (
    payload: UpdateDebtMetadataPayload
  ) => { ok: boolean; error?: string };
}

export function EditDebtInfoModal({
  debt,
  onClose,
  onUpdateDebtMetadata,
}: EditDebtInfoModalProps) {
  const [description, setDescription] = useState('');
  const [dueDate, setDueDate] = useState('');
  const [notes, setNotes] = useState('');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!debt) return;
    setDescription(debt.description || '');
    setDueDate(debt.dueDate || '');
    setNotes(debt.notes || '');
    setError(null);
  }, [debt]);

  if (!debt) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!onUpdateDebtMetadata) {
      setError('Editing debt details is unavailable here.');
      return;
    }
    const cleanDesc = description.trim();
    if (!cleanDesc) {
      setError('Description cannot be blank.');
      return;
    }
    const cleanDue = dueDate.trim();
    const cleanNotes = notes.trim();
    const res = onUpdateDebtMetadata({
      debtId: debt.id,
      description: cleanDesc,
      dueDate: cleanDue || undefined,
      clearDueDate: !cleanDue && Boolean(debt.dueDate),
      notes: cleanNotes || undefined,
      clearNotes: !cleanNotes && Boolean(debt.notes),
    });
    if (!res.ok) {
      setError(res.error || 'Could not update debt details.');
      return;
    }
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Edit Debt Info"
      className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4"
    >
      <form
        onSubmit={handleSubmit}
        className="w-full max-w-md rounded-[var(--dw-radius-lg)] bg-[var(--dw-card)] border border-[var(--dw-border)] p-5 space-y-3 text-xs shadow-xl"
      >
        <div className="flex items-center justify-between gap-2">
          <h3 className="dw-type-title text-[var(--dw-text-primary)]">Edit Debt Information</h3>
          <DaywellIconButton
            label="Close"
            size="compact"
            tone="muted"
            onClick={onClose}
            icon={<X className="w-4 h-4" />}
          />
        </div>

        <p className="text-[11px] text-[var(--dw-text-muted)]">
          Updates description, due date, and notes only. Principal and ledger balances stay unchanged.
        </p>

        {error && <DaywellStatusBanner tone="error" message={error} />}

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Description
          </label>
          <input
            type="text"
            value={description}
            onChange={(e) => setDescription(e.target.value)}
            className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div>
          <div className="flex items-center justify-between gap-2 mb-1">
            <label className="font-medium text-[var(--dw-text-secondary)]">Due Date</label>
            {dueDate && (
              <button
                type="button"
                onClick={() => setDueDate('')}
                className="text-[10px] font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer"
              >
                Clear Due
              </button>
            )}
          </div>
          <input
            type="date"
            value={dueDate}
            onChange={(e) => setDueDate(e.target.value)}
            className="w-full min-h-[40px] px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] font-mono"
          />
        </div>

        <div>
          <label className="block font-medium text-[var(--dw-text-secondary)] mb-1">
            Notes (Optional)
          </label>
          <textarea
            rows={2}
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            className="w-full px-3 py-2 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]"
          />
        </div>

        <div className="flex justify-end gap-2 pt-2">
          <DaywellButton label="Cancel" variant="text" size="compact" onClick={onClose} />
          <DaywellButton type="submit" label="Save Info" variant="primary" size="compact" />
        </div>
      </form>
    </div>
  );
}
