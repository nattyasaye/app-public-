export type CalendarSystem = 'ethiopian' | 'gregorian';

export type TaskStatus = 'not_started' | 'in_progress' | 'completed' | 'cancelled' | 'inbox';
export type TaskPriority = 'low' | 'medium' | 'high' | 'urgent';

export interface SubTask {
  id: string;
  title: string;
  done: boolean;
}

export interface TaskItem {
  id: string;
  title: string;
  description?: string;
  status: TaskStatus;
  priority: TaskPriority;
  dueDate?: string; // YYYY-MM-DD (Gregorian canonical)
  dueTime?: string; // HH:mm
  projectId?: string;
  isMyDay?: boolean;
  recurrenceLabel?: string;
  hasReminder?: boolean;
  subtasks: SubTask[];
  createdAt: string;
  completedAt?: string;
}

export type ProjectStatus = 'active' | 'completed' | 'on_hold' | 'archived';

export interface ProjectMilestone {
  id: string;
  title: string;
  dueDate?: string;
  completed: boolean;
}

export interface ProjectItem {
  id: string;
  title: string;
  category: string;
  description: string;
  status: ProjectStatus;
  dueDate?: string;
  iconKey: 'layout' | 'home' | 'languages' | 'target';
  milestones: ProjectMilestone[];
  linkedGoalSummary?: string;
}

export type CalendarEventCategory = 'personal' | 'work' | 'health' | 'community' | 'finance';

export interface CalendarEventItem {
  id: string;
  title: string;
  date: string; // YYYY-MM-DD
  startTime?: string;
  endTime?: string;
  category: CalendarEventCategory;
  location?: string;
  notes?: string;
}

export interface NoteFolder {
  id: string;
  name: string;
  parentId?: string | null;
  pinned?: boolean;
}

export type NoteLinkedModule = 'tasks' | 'finance' | 'calendar' | 'projects' | null;

export interface NoteItem {
  id: string;
  title: string;
  content: string;
  folderId: string;
  pinned: boolean;
  archived: boolean;
  trashed: boolean;
  linkedModule?: NoteLinkedModule;
  linkedLabel?: string;
  updatedAt: string;
  createdAt: string;
}

export type AccountType = 'cash' | 'bank' | 'mobile_money' | 'savings';

export interface FinanceAccount {
  id: string;
  name: string;
  type: AccountType;
  openingBalanceCents: number;
  isArchived: boolean;
}

export type CategoryType = 'income' | 'expense';

export interface FinanceCategory {
  id: string;
  name: string;
  type: CategoryType;
  colorHex: string;
  isDefault: boolean;
  isArchived: boolean;
}

export type TransactionKind = 'income' | 'expense' | 'transfer';

export interface FinancePosting {
  accountId: string;
  amountCents: number; // positive = debit/increase for asset; negative = credit/decrease
}

export interface FinanceTransaction {
  id: string;
  kind: TransactionKind;
  title: string;
  amountCents: number; // strictly positive integer minor units (1 ETB = 100 cents)
  date: string; // YYYY-MM-DD
  accountId: string; // primary source account (or fromAccount for transfer)
  toAccountId?: string; // destination account for transfer
  categoryId?: string; // required for income/expense
  postings: FinancePosting[];
  voided?: boolean;
  createdAt: string;
}

export interface DailyRhythmRecord {
  date: string; // YYYY-MM-DD
  responsibilities: [boolean, boolean, boolean];
  faithMorning: boolean;
  faithEvening: boolean;
  financeReviewed: boolean;
}

export type ThemeMode = 'light' | 'dark';

export interface DaywellAppState {
  version: number;
  userName: string;
  theme: ThemeMode;
  primaryCalendar: 'ethiopian' | 'gregorian';
  monthlyBudgetCents: number;
  tasks: TaskItem[];
  projects: ProjectItem[];
  calendarEvents: CalendarEventItem[];
  noteFolders: NoteFolder[];
  notes: NoteItem[];
  accounts: FinanceAccount[];
  categories: FinanceCategory[];
  transactions: FinanceTransaction[];
  dailyRhythmByDate: Record<string, DailyRhythmRecord>;
}
