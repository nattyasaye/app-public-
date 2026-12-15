import {
  FinanceAccount,
  FinanceCategory,
  FinancePosting,
  FinanceTransaction,
  TransactionKind,
} from '../types/daywell';

/**
 * Formats integer ETB cents into readable Ethiopian Birr strings.
 * Business rule: integer cents only (1 ETB = 100 cents, zero float math).
 */
export function formatEtbCents(cents: number, options?: { compact?: boolean; signed?: boolean }): string {
  const safeCents = Math.trunc(cents);
  const absCents = Math.abs(safeCents);
  const whole = Math.trunc(absCents / 100);
  const frac = absCents % 100;

  const formattedWhole = whole.toLocaleString('en-US');
  const numStr =
    options?.compact && frac === 0
      ? formattedWhole
      : `${formattedWhole}.${String(frac).padStart(2, '0')}`;

  if (safeCents < 0) {
    return `-ETB ${numStr}`;
  }
  if (options?.signed && safeCents > 0) {
    return `+ETB ${numStr}`;
  }
  return `ETB ${numStr}`;
}

export function parseEtbInputToCents(raw: string): number | null {
  const cleaned = raw.trim().replace(/,/g, '');
  if (!/^\d+(\.\d{1,2})?$/.test(cleaned)) return null;
  const [majorStr, minorStr = ''] = cleaned.split('.');
  const major = Number(majorStr);
  const minor = Number(minorStr.padEnd(2, '0'));
  const total = major * 100 + minor;
  if (!Number.isSafeInteger(total) || total <= 0) return null;
  return total;
}

export function buildDoubleEntryPostings(params: {
  kind: TransactionKind;
  amountCents: number;
  accountId: string;
  toAccountId?: string;
}): FinancePosting[] {
  const { kind, amountCents, accountId, toAccountId } = params;
  if (!Number.isInteger(amountCents) || amountCents <= 0) {
    throw new Error('Amount must be a positive integer in cents.');
  }
  if (kind === 'transfer') {
    if (!toAccountId || toAccountId === accountId) {
      throw new Error('Transfers require two distinct accounts.');
    }
    return [
      { accountId, amountCents: -amountCents },
      { accountId: toAccountId, amountCents: amountCents },
    ];
  }
  if (kind === 'income') {
    return [
      { accountId, amountCents: amountCents },
      { accountId: 'sys-income-equity', amountCents: -amountCents },
    ];
  }
  return [
    { accountId, amountCents: -amountCents },
    { accountId: 'sys-expense-equity', amountCents: amountCents },
  ];
}

export function isBalancedDoubleEntry(postings: FinancePosting[]): boolean {
  const net = postings.reduce((sum, p) => sum + p.amountCents, 0);
  return net === 0;
}

export function computeAccountBalanceCents(
  account: FinanceAccount,
  transactions: FinanceTransaction[]
): number {
  let balance = account.openingBalanceCents;
  for (const tx of transactions) {
    if (tx.voided) continue;
    if (tx.kind === 'income' && tx.accountId === account.id) {
      balance += tx.amountCents;
    } else if (tx.kind === 'expense' && tx.accountId === account.id) {
      balance -= tx.amountCents;
    } else if (tx.kind === 'transfer') {
      if (tx.accountId === account.id) balance -= tx.amountCents;
      if (tx.toAccountId === account.id) balance += tx.amountCents;
    }
  }
  return balance;
}

export function computeCombinedBalanceCents(
  accounts: FinanceAccount[],
  transactions: FinanceTransaction[]
): number {
  return accounts
    .filter((a) => !a.isArchived)
    .reduce((sum, a) => sum + computeAccountBalanceCents(a, transactions), 0);
}

export function computeMonthlySummary(
  transactions: FinanceTransaction[],
  categories: FinanceCategory[],
  yearMonth: string // YYYY-MM
) {
  let incomeCents = 0;
  let expenseCents = 0;
  const byCategory = new Map<string, number>();

  for (const tx of transactions) {
    if (tx.voided || !tx.date.startsWith(yearMonth)) continue;
    if (tx.kind === 'income') {
      incomeCents += tx.amountCents;
    } else if (tx.kind === 'expense') {
      expenseCents += tx.amountCents;
      const catId = tx.categoryId ?? 'cat-other-exp';
      byCategory.set(catId, (byCategory.get(catId) ?? 0) + tx.amountCents);
    }
  }

  const categoryBreakdown = Array.from(byCategory.entries())
    .map(([categoryId, totalCents]) => {
      const cat = categories.find((c) => c.id === categoryId);
      return {
        categoryId,
        name: cat?.name ?? 'Other',
        colorHex: cat?.colorHex ?? '#94A3B8',
        totalCents,
      };
    })
    .sort((a, b) => b.totalCents - a.totalCents);

  return {
    incomeCents,
    expenseCents,
    netCents: incomeCents - expenseCents,
    categoryBreakdown,
  };
}
