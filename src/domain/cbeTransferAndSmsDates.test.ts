import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  Account,
  calculateAccountBalance,
  FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
  FOUNDATION_DEFAULT_INCOME_CATEGORIES,
  JournalEntry,
  Posting,
  summarizeTransferEntry,
  TransactionCategory,
  validateBalancedEntry,
} from './doubleEntryFinance';
import { ensureSystemControlAccounts } from './financeV7Engine';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  buildApprovedSmsLedgerEntry,
  computeSmsFingerprint,
  FinanceSmsDraft,
  formatSmsFeeBreakdownNote,
  parseFinancialSmsMessage,
  repairExistingSmsDraft,
  resolveDefaultDraftOccurrenceDate,
  resolveDraftDateSource,
  totalDraftFeesCents,
} from './financeSms';
import {
  FINANCE_SMS_DRAFTS_STORAGE_KEY,
  FinanceSmsService,
} from '../services/financeSmsService';
import { SharedStateBridge } from '../services/sharedStateBridge';

const EXACT_CBE_TRANSFER_SMS =
  'Dear Natnael Asaye Techane You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed). Service charge of ETB 0.50 and VAT(15%) of 0.08 and Disaster Recovery(5%) of 0.03 with total of ETB 145.61. Your current balance is ETB 6,611.79.';

function makeCbeTestAccounts(): Account[] {
  return ensureSystemControlAccounts([
    {
      id: 'acc-cbe-9737',
      name: 'CBE Main 9737',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 675740, // 6,757.40 ETB -> minus 145.61 = 6,611.79
      openingBalanceDate: '2026-01-01',
      isArchived: false,
      createdAt: '2026-01-01T00:00:00Z',
    },
    {
      id: 'acc-cbe-3509',
      name: 'Nura Account 3509',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 100000, // 1,000.00 ETB
      openingBalanceDate: '2026-01-01',
      isArchived: false,
      createdAt: '2026-01-01T00:00:00Z',
    },
    {
      id: 'acc-boa-4321',
      name: 'BOA Savings 4321',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 500000,
      openingBalanceDate: '2026-01-01',
      isArchived: false,
      createdAt: '2026-01-01T00:00:00Z',
    },
    {
      id: 'acc-tb-1122',
      name: 'Telebirr Wallet',
      type: 'asset',
      subType: 'mobile_money',
      currencyCode: 'ETB',
      openingBalanceCents: 200000,
      openingBalanceDate: '2026-01-01',
      isArchived: false,
      createdAt: '2026-01-01T00:00:00Z',
    },
  ]);
}

function makeTestCategories(): TransactionCategory[] {
  return [...FOUNDATION_DEFAULT_INCOME_CATEGORIES, ...FOUNDATION_DEFAULT_EXPENSE_CATEGORIES];
}

function makeMemoryStorage() {
  const store = new Map<string, string>();
  return {
    store,
    storage: {
      getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
      setItem: (k: string, v: string) => void store.set(k, String(v)),
      removeItem: (k: string) => void store.delete(k),
    },
  };
}

describe('Focused Finance Fix — CBE Transfer Fees, Accounting, Draft Repair & SMS Dates', () => {
  it('1-4. Parses the exact CBE outgoing SMS example with principal 145.00, itemized fees 0.50 + 0.08 + 0.03 = 0.61, total 145.61, balance, hints, and recipient; missing fees default to 0', () => {
    const accounts = makeCbeTestAccounts();
    const categories = makeTestCategories();
    const smsTimestamp = '2026-11-25T11:20:00.000Z';

    const outcome = parseFinancialSmsMessage(EXACT_CBE_TRANSFER_SMS, {
      receivedAtUtc: smsTimestamp,
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });

    assert.strictEqual(outcome.kind, 'draft');
    assert.ok(outcome.draft);
    const d = outcome.draft!;

    assert.strictEqual(d.provider, 'cbe');
    assert.strictEqual(d.direction, 'outgoing');
    assert.strictEqual(d.suggestedType, 'transfer');
    assert.strictEqual(d.status, 'needs_review');
    assert.strictEqual(d.principalCents, 14500);
    assert.strictEqual(d.serviceFeeCents, 50);
    assert.strictEqual(d.vatCents, 8);
    assert.strictEqual(d.otherChargesCents, 3);
    assert.strictEqual(totalDraftFeesCents(d), 61);
    assert.strictEqual(d.totalAmountCents, 14561);
    assert.strictEqual(d.hasAmountMismatch, false);
    assert.strictEqual(d.reportedBalanceCents, 661179);
    assert.strictEqual(d.accountHint, '****9737');
    assert.strictEqual(d.counterpartyHint, '****3509');
    assert.strictEqual(d.counterpartyName, 'Nura Adem Mohammed');
    assert.strictEqual(d.suggestedAccountId, 'acc-cbe-9737');

    // Absent fee components MUST default to 0 and never be invented
    const noVatOrDisaster = parseFinancialSmsMessage(
      'Dear Natnael Asaye Techane You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed). Service charge of ETB 0.50 with total of ETB 145.50. Your current balance is ETB 6,611.90.',
      { receivedAtUtc: smsTimestamp, accounts, categories }
    );
    assert.strictEqual(noVatOrDisaster.draft?.principalCents, 14500);
    assert.strictEqual(noVatOrDisaster.draft?.serviceFeeCents, 50);
    assert.strictEqual(noVatOrDisaster.draft?.vatCents, 0);
    assert.strictEqual(noVatOrDisaster.draft?.otherChargesCents, 0);
    assert.strictEqual(totalDraftFeesCents(noVatOrDisaster.draft!), 50);
    assert.strictEqual(noVatOrDisaster.draft?.hasAmountMismatch, false);
  });

  it('5-7. Approved outgoing CBE transfer debits source 145.61, credits destination 145.00, records 0.61 fee with itemized breakdown, preserves direction, and balances ledger', () => {
    const accounts = makeCbeTestAccounts();
    const accountById = new Map(accounts.map((a) => [a.id, a]));
    const categories = makeTestCategories();
    const smsTimestamp = '2026-11-25T21:30:00.000Z'; // 2026-11-26 00:30 EAT in Addis Ababa

    const outcome = parseFinancialSmsMessage(EXACT_CBE_TRANSFER_SMS, {
      receivedAtUtc: smsTimestamp,
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });
    const draft = outcome.draft!;
    const occurrenceDate = resolveDefaultDraftOccurrenceDate(draft);
    assert.strictEqual(occurrenceDate, '2026-11-26');

    const built = buildApprovedSmsLedgerEntry({
      draft,
      finalType: 'transfer',
      accountId: 'acc-cbe-9737',
      destinationAccountId: 'acc-cbe-3509',
      feeCategoryId: 'cat-fees',
      occurrenceDate,
      description: 'CBE transfer to Nura Adem Mohammed',
      entryId: 'entry-cbe-transfer-1',
      accounts,
      categories,
    });

    // Balanced double-entry invariant
    validateBalancedEntry(built.postings);
    const totalDebits = built.postings
      .filter((p) => p.direction === 'debit')
      .reduce((s, p) => s + p.amountCents, 0);
    const totalCredits = built.postings
      .filter((p) => p.direction === 'credit')
      .reduce((s, p) => s + p.amountCents, 0);
    assert.strictEqual(totalDebits, 14561);
    assert.strictEqual(totalCredits, 14561);

    // Direction preserved: source credited (reduced) 14561, destination debited (increased) 14500, expense fee debited 61
    const srcPosting = built.postings.find(
      (p) => p.accountId === 'acc-cbe-9737' && p.direction === 'credit'
    );
    const destPosting = built.postings.find(
      (p) => p.accountId === 'acc-cbe-3509' && p.direction === 'debit'
    );
    const feePosting = built.postings.find(
      (p) =>
        p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense &&
        p.direction === 'debit'
    );
    assert.ok(srcPosting);
    assert.ok(destPosting);
    assert.ok(feePosting);
    assert.strictEqual(srcPosting!.amountCents, 14561);
    assert.strictEqual(destPosting!.amountCents, 14500);
    assert.strictEqual(feePosting!.amountCents, 61);
    assert.strictEqual(feePosting!.categoryId, 'cat-fees');
    assert.ok(feePosting!.note?.includes('Service fee: ETB 0.50'));
    assert.ok(feePosting!.note?.includes('VAT: ETB 0.08'));
    assert.ok(feePosting!.note?.includes('Disaster Recovery / Other: ETB 0.03'));

    // Resulting account balances
    const srcBal = calculateAccountBalance(accounts[0], built.postings);
    const destBal = calculateAccountBalance(accounts[1], built.postings);
    assert.strictEqual(srcBal, 661179); // 6,757.40 - 145.61 = 6,611.79
    assert.strictEqual(destBal, 114500); // 1,000.00 + 145.00 = 1,145.00 (NOT 1,145.61)

    // Summary helper for UI & audit inspection
    const transferSummary = summarizeTransferEntry({
      entry: built.entry,
      postings: built.postings,
      accountById,
    });
    assert.strictEqual(transferSummary.isTransfer, true);
    assert.strictEqual(transferSummary.principalCents, 14500);
    assert.strictEqual(transferSummary.feeCents, 61);
    assert.strictEqual(transferSummary.totalOutflowCents, 14561);
    assert.strictEqual(transferSummary.sourceAccountId, 'acc-cbe-9737');
    assert.strictEqual(transferSummary.destinationAccountId, 'acc-cbe-3509');
    assert.ok(transferSummary.feeNote?.includes('Service fee: ETB 0.50'));
    assert.ok(transferSummary.feeNote?.includes('VAT: ETB 0.08'));
    assert.ok(transferSummary.feeNote?.includes('Disaster Recovery / Other: ETB 0.03'));
    assert.strictEqual(built.entry.occurrenceDate, '2026-11-26');
  });

  it('8-9 & 12. Auto-repairs existing broken pending drafts in place without duplicates, leaves dismissed/approved drafts and ledger untouched, flags unparseable drafts safely, and preserves privacy exclusions across repeated scans', () => {
    const accounts = makeCbeTestAccounts();
    const categories = makeTestCategories();
    const { store, storage } = makeMemoryStorage();

    // Seed: (a) stale broken pending CBE draft, (b) approved draft + ledger entry, (c) dismissed draft, (d) unparseable pending draft
    const realFingerprint = computeSmsFingerprint(EXACT_CBE_TRANSFER_SMS);
    const brokenPendingDraft: FinanceSmsDraft = {
      id: 'sms-cbe-legacy-pending-1',
      provider: 'cbe',
      fingerprint: realFingerprint,
      suggestedType: 'expense',
      direction: 'outgoing',
      principalCents: 14561, // Wrong: previously grabbed total
      serviceFeeCents: 50,
      vatCents: 0, // Wrong: missed "of 0.08" without ETB prefix
      otherChargesCents: 0, // Wrong: missed "of 0.03" without ETB prefix
      totalAmountCents: 14561,
      hasAmountMismatch: true,
      currencyCode: 'ETB',
      accountHint: '****9737',
      counterpartyHint: '****3509',
      counterpartyName: 'Nura Adem Mohammed',
      receivedAtUtc: '2026-11-25T10:00:00.000Z',
      confidence: 'medium',
      status: 'needs_review',
      isNonLedgerNotice: false,
      parseNotes: 'Stale mismatch note',
      suggestedAccountId: 'acc-cbe-9737',
      suggestedCategoryId: 'cat-other-exp',
      rawSmsText: EXACT_CBE_TRANSFER_SMS,
      createdAt: '2026-11-25T10:00:00.000Z',
      updatedAt: '2026-11-25T10:00:00.000Z',
    };

    const approvedDraft: FinanceSmsDraft = {
      ...brokenPendingDraft,
      id: 'sms-cbe-already-approved',
      fingerprint: 'legacy-approved-fp',
      status: 'approved',
      approvedEntryId: 'entry-existing-approved',
      rawSmsText: EXACT_CBE_TRANSFER_SMS,
    };

    const dismissedDraft: FinanceSmsDraft = {
      ...brokenPendingDraft,
      id: 'sms-cbe-dismissed',
      fingerprint: 'legacy-dismissed-fp',
      status: 'dismissed',
      rawSmsText: EXACT_CBE_TRANSFER_SMS,
    };

    const corruptPendingDraft: FinanceSmsDraft = {
      id: 'sms-cbe-corrupt-pending',
      provider: 'cbe',
      fingerprint: 'corrupt-fp',
      suggestedType: 'expense',
      direction: 'outgoing',
      principalCents: 5000,
      serviceFeeCents: 0,
      vatCents: 0,
      otherChargesCents: 0,
      hasAmountMismatch: false,
      currencyCode: 'ETB',
      receivedAtUtc: '2026-11-24T12:00:00.000Z',
      confidence: 'medium',
      status: 'needs_review',
      isNonLedgerNotice: false,
      rawSmsText: 'Garbled truncated CBE text missing amounts completely',
      createdAt: '2026-11-24T12:00:00.000Z',
      updatedAt: '2026-11-24T12:00:00.000Z',
    };

    const existingApprovedEntry: JournalEntry = {
      id: 'entry-existing-approved',
      entryType: 'standard',
      description: 'Historical approved entry must remain untouched',
      occurrenceDate: '2026-11-25',
      isVoided: false,
      createdAt: '2026-11-25T10:05:00.000Z',
    };
    const existingApprovedPostings: Posting[] = [
      {
        id: 'p-1',
        entryId: 'entry-existing-approved',
        accountId: 'acc-cbe-9737',
        direction: 'credit',
        amountCents: 14561,
        accountMovementDate: '2026-11-25',
      },
      {
        id: 'p-2',
        entryId: 'entry-existing-approved',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: 'cat-other-exp',
        direction: 'debit',
        amountCents: 14561,
        accountMovementDate: '2026-11-25',
      },
    ];
    store.set('daywell_journal_entries', JSON.stringify([existingApprovedEntry]));
    store.set('daywell_postings', JSON.stringify(existingApprovedPostings));
    store.set(
      FINANCE_SMS_DRAFTS_STORAGE_KEY,
      JSON.stringify([brokenPendingDraft, approvedDraft, dismissedDraft, corruptPendingDraft])
    );

    // Load drafts triggers automatic repair
    const loaded = FinanceSmsService.loadDrafts({ storage, accounts, categories });
    assert.strictEqual(loaded.length, 4);

    // Pending broken draft repaired in place, identity & dedup preserved
    const repairedPending = loaded.find((d) => d.id === 'sms-cbe-legacy-pending-1')!;
    assert.strictEqual(repairedPending.fingerprint, realFingerprint);
    assert.strictEqual(repairedPending.receivedAtUtc, '2026-11-25T10:00:00.000Z');
    assert.strictEqual(repairedPending.createdAt, '2026-11-25T10:00:00.000Z');
    assert.strictEqual(repairedPending.principalCents, 14500);
    assert.strictEqual(repairedPending.serviceFeeCents, 50);
    assert.strictEqual(repairedPending.vatCents, 8);
    assert.strictEqual(repairedPending.otherChargesCents, 3);
    assert.strictEqual(repairedPending.totalAmountCents, 14561);
    assert.strictEqual(repairedPending.hasAmountMismatch, false);
    assert.strictEqual(repairedPending.suggestedType, 'transfer');
    assert.strictEqual(repairedPending.suggestedCategoryId, undefined);

    // Approved draft & ledger untouched
    const loadedApproved = loaded.find((d) => d.id === 'sms-cbe-already-approved')!;
    assert.strictEqual(loadedApproved.principalCents, 14561);
    assert.strictEqual(loadedApproved.vatCents, 0);
    assert.strictEqual(loadedApproved.otherChargesCents, 0);
    assert.deepStrictEqual(
      JSON.parse(store.get('daywell_journal_entries')!),
      [existingApprovedEntry]
    );
    assert.deepStrictEqual(
      JSON.parse(store.get('daywell_postings')!),
      existingApprovedPostings
    );

    // Dismissed draft untouched
    const loadedDismissed = loaded.find((d) => d.id === 'sms-cbe-dismissed')!;
    assert.strictEqual(loadedDismissed.status, 'dismissed');
    assert.strictEqual(loadedDismissed.principalCents, 14561);
    assert.strictEqual(loadedDismissed.vatCents, 0);

    // Corrupt pending draft left for manual review with explanation
    const loadedCorrupt = loaded.find((d) => d.id === 'sms-cbe-corrupt-pending')!;
    assert.strictEqual(loadedCorrupt.status, 'needs_review');
    assert.strictEqual(loadedCorrupt.principalCents, 5000);
    assert.ok(loadedCorrupt.parseNotes?.includes('manual'));

    // Repeated scanning & re-importing identical message does NOT undo repair or create duplicates
    const secondRepair = FinanceSmsService.repairPendingDrafts({ storage, accounts, categories });
    assert.strictEqual(secondRepair.repairedCount, 0);

    const rescan = FinanceSmsService.importSmsMessages({
      rawMessages: [EXACT_CBE_TRANSFER_SMS],
      receivedAtUtc: '2026-11-26T08:00:00.000Z',
      accounts,
      categories,
      storage,
    });
    assert.strictEqual(rescan.summary.importedCount, 0);
    assert.strictEqual(rescan.summary.duplicateCount, 1);
    assert.strictEqual(rescan.drafts.length, 4);
    const afterRescanPending = rescan.drafts.find((d) => d.id === 'sms-cbe-legacy-pending-1')!;
    assert.strictEqual(afterRescanPending.principalCents, 14500);
    assert.strictEqual(afterRescanPending.vatCents, 8);
    assert.strictEqual(afterRescanPending.otherChargesCents, 3);

    // Backup privacy exclusion stays intact (set mock localStorage temporarily)
    const prevStorage = (globalThis as { localStorage?: unknown }).localStorage;
    (globalThis as { localStorage?: unknown }).localStorage = storage;
    try {
      const fullBackupJson = SharedStateBridge.exportToAndroidJson();
      const financeOnlyJson = SharedStateBridge.exportFinanceOnlyJson();
      const fullBackupObj = JSON.parse(fullBackupJson) as Record<string, unknown>;
      const financeOnlyObj = JSON.parse(financeOnlyJson) as Record<string, unknown>;
      assert.ok(!('smsDrafts' in fullBackupObj));
      assert.ok(!('smsDrafts' in financeOnlyObj));
      assert.ok(!fullBackupJson.includes('Nura Adem Mohammed'));
      assert.ok(!fullBackupJson.includes(EXACT_CBE_TRANSFER_SMS));
      assert.ok(!financeOnlyJson.includes('Nura Adem Mohammed'));
      assert.ok(!financeOnlyJson.includes(EXACT_CBE_TRANSFER_SMS));
    } finally {
      (globalThis as { localStorage?: unknown }).localStorage = prevStorage;
    }

    // Confirm formatSmsFeeBreakdownNote formatting helper on repaired draft
    assert.strictEqual(
      formatSmsFeeBreakdownNote(afterRescanPending, 'Transfer service fee'),
      'Transfer service fee (Service fee: ETB 0.50, VAT: ETB 0.08, Disaster Recovery / Other: ETB 0.03)'
    );
  });

  it('10-11. Date precedence: SMS body date/time > original SMS timestamp > estimated import fallback (never approval date)', () => {
    const accounts = makeCbeTestAccounts();
    const categories = makeTestCategories();

    // 10a. CBE example has no body date -> uses original SMS timestamp in Addis Ababa (UTC+3), NOT approval date
    // 2026-11-24T21:15:00Z = 2026-11-25 00:15 EAT
    const cbeNoBodyDate = parseFinancialSmsMessage(EXACT_CBE_TRANSFER_SMS, {
      receivedAtUtc: '2026-11-24T21:15:00.000Z',
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });
    assert.strictEqual(cbeNoBodyDate.draft?.transactionDateIso, undefined);
    assert.strictEqual(resolveDraftDateSource(cbeNoBodyDate.draft!), 'sms_timestamp');
    assert.strictEqual(resolveDefaultDraftOccurrenceDate(cbeNoBodyDate.draft!), '2026-11-25');

    // 10b. Missing SMS timestamp -> last-resort import fallback clearly marked as estimated
    const cbeEstimated = parseFinancialSmsMessage(EXACT_CBE_TRANSFER_SMS, {
      receivedAtUtc: '2026-11-28T10:00:00.000Z',
      isReceivedAtEstimated: true,
      accounts,
      categories,
    });
    assert.strictEqual(cbeEstimated.draft?.isDateEstimated, true);
    assert.strictEqual(resolveDraftDateSource(cbeEstimated.draft!), 'import_fallback');

    // Re-scanning with authentic SMS timestamp repairs/upgrades the estimated draft date
    const { storage } = makeMemoryStorage();
    const initial = FinanceSmsService.importSmsMessages({
      rawMessages: [EXACT_CBE_TRANSFER_SMS],
      accounts,
      categories,
      storage,
    });
    const estDraft = initial.drafts[0];
    assert.strictEqual(resolveDraftDateSource(estDraft), 'import_fallback');

    const upgraded = FinanceSmsService.importSmsMessages({
      rawMessages: [EXACT_CBE_TRANSFER_SMS],
      receivedAtUtc: '2026-11-20T12:00:00.000Z',
      accounts,
      categories,
      storage,
    });
    assert.strictEqual(upgraded.summary.duplicateCount, 1);
    assert.strictEqual(upgraded.drafts.length, 1);
    assert.strictEqual(resolveDraftDateSource(upgraded.drafts[0]), 'sms_timestamp');
    assert.strictEqual(resolveDefaultDraftOccurrenceDate(upgraded.drafts[0]), '2026-11-20');

    // 11a. Telebirr explicit transaction date in SMS body overrides much later SMS receipt date
    const telebirrMsg =
      'You have paid ETB 500.00 to Ethio Telecom (251911223344) on 18/11/2026 23:45:00. Your transaction number is TB26322DATE1. Service fee is ETB 2.00 and 15% VAT on service fee is ETB 0.30 with total paid is ETB 502.30. Your current E-Money Account balance is ETB 4,497.70.';
    const tbOutcome = parseFinancialSmsMessage(telebirrMsg, {
      receivedAtUtc: '2026-11-25T10:00:00.000Z',
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });
    assert.strictEqual(tbOutcome.draft?.transactionDateIso, '2026-11-18');
    assert.strictEqual(resolveDraftDateSource(tbOutcome.draft!), 'sms_body');
    assert.strictEqual(resolveDefaultDraftOccurrenceDate(tbOutcome.draft!), '2026-11-18');

    // 11b. BOA explicit transaction date in SMS body overrides later SMS receipt date
    const boaMsg =
      'Your account 1****4321 was debited with ETB 350.00 for Coffee Shop on 19/11/2026 at 14:20:00. Available Balance: ETB 4,650.00. https://cs.bankofabyssinia.com/slip/?trx=FT26323BOA1';
    const boaOutcome = parseFinancialSmsMessage(boaMsg, {
      receivedAtUtc: '2026-11-25T10:00:00.000Z',
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });
    assert.strictEqual(boaOutcome.draft?.transactionDateIso, '2026-11-19');
    assert.strictEqual(resolveDraftDateSource(boaOutcome.draft!), 'sms_body');
    assert.strictEqual(resolveDefaultDraftOccurrenceDate(boaOutcome.draft!), '2026-11-19');

    // 11c. CBE explicit transaction date (when supplied) also takes precedence over receipt date
    const cbeWithBodyDate =
      'You have successfully transferred ETB 145.00 from account 1**9737 to account 1**3509 (Nura Adem Mohammed) on 2026-11-17 09:15:00. Service charge of ETB 0.50 and VAT(15%) of 0.08 and Disaster Recovery(5%) of 0.03 with total of ETB 145.61. Your current balance is ETB 6,611.79.';
    const cbeBodyDtOutcome = parseFinancialSmsMessage(cbeWithBodyDate, {
      receivedAtUtc: '2026-11-25T10:00:00.000Z',
      isReceivedAtEstimated: false,
      accounts,
      categories,
    });
    assert.strictEqual(cbeBodyDtOutcome.draft?.transactionDateIso, '2026-11-17');
    assert.strictEqual(resolveDraftDateSource(cbeBodyDtOutcome.draft!), 'sms_body');
    assert.strictEqual(resolveDefaultDraftOccurrenceDate(cbeBodyDtOutcome.draft!), '2026-11-17');
    assert.strictEqual(cbeBodyDtOutcome.draft?.principalCents, 14500);
    assert.strictEqual(cbeBodyDtOutcome.draft?.vatCents, 8);
    assert.strictEqual(cbeBodyDtOutcome.draft?.otherChargesCents, 3);

    // Confirm repairExistingSmsDraft preserves pure function contract directly
    const directRepair = repairExistingSmsDraft({
      ...estDraft,
      principalCents: 99999,
      vatCents: 0,
      hasAmountMismatch: true,
    });
    assert.strictEqual(directRepair.changed, true);
    assert.strictEqual(directRepair.draft.principalCents, 14500);
    assert.strictEqual(directRepair.draft.vatCents, 8);
    assert.strictEqual(directRepair.draft.otherChargesCents, 3);
  });
});
