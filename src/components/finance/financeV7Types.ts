import { CalendarDate } from '../../domain/date';

export type FinanceV7Tab =
  | 'overview'
  | 'transactions'
  | 'accounts'
  | 'reports'
  | 'more';

export type FinanceV7TabRequest = FinanceV7Tab | 'plan' | 'advanced';

export type FinanceMoreFocusSection = 'planning' | 'advanced';

export type ComposerKind = 'expense' | 'income' | 'transfer' | 'split' | 'lend' | 'borrow' | 'third_party';

export interface FinanceComposerPrefill {
  nonce: number;
  kind: ComposerKind;
  amountText?: string;
  description?: string;
  accountId?: string;
  destinationAccountId?: string;
  categoryId?: string;
  occurrenceDate?: string;
  movementDate?: string;
  feeText?: string;
  feeCategoryId?: string;
  payee?: string;
  correctedFromEntryId?: string;
}

export interface ConfirmActionState {
  title: string;
  message: string;
  confirmLabel: string;
  tone: 'danger' | 'primary';
  onConfirm: () => void;
}

export interface PeopleBalancesFocusRequest {
  partyId?: string;
  debtId?: string;
  nonce: number;
}

export function normalizeFinanceTabRequest(tab: FinanceV7TabRequest): {
  tab: FinanceV7Tab;
  moreFocus?: FinanceMoreFocusSection;
} {
  if (tab === 'plan') {
    return { tab: 'more', moreFocus: 'planning' };
  }
  if (tab === 'advanced') {
    return { tab: 'more', moreFocus: 'advanced' };
  }
  return { tab };
}

export function formatDualDateLabel(isoDate: string): string {
  const cal = CalendarDate.tryParse(isoDate);
  if (!cal) return isoDate;
  const eth = cal.toEthiopian();
  return `${cal.gregorianShortMonthName} ${cal.day}, ${cal.year} · ${eth.englishMonthName} ${eth.day}, ${eth.year}`;
}

import {
  formatCentsAsInput,
  parseDecimalToCentsStrict,
} from '../../domain/financialEngine';

export function centsToInputText(cents: number): string {
  return formatCentsAsInput(cents);
}

export function tryParseStrictDecimalToCents(
  input: string,
  options?: { allowNegative?: boolean }
): number | null {
  const res = parseDecimalToCentsStrict(input, options);
  return res.valid ? res.cents : null;
}
