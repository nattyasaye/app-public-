import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  Archive,
  ArrowUpRight,
  Bell,
  CalendarDays,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Database,
  Download,
  FileText,
  FolderOpen,
  HardDrive,
  Info,
  Layers,
  Monitor,
  Moon,
  NotebookPen,
  Plus,
  RefreshCw,
  RotateCcw,
  Settings,
  ShieldCheck,
  Smartphone,
  Sun,
  Trash2,
  Upload,
  Wallet,
  X,
} from 'lucide-react';
import {
  DaywellTasksModule,
  DaywellTask,
} from './components/DaywellTasksModule';
import { DaywellCalendarModule } from './components/DaywellCalendarModule';
import {
  DaywellNotesModule,
  DaywellNote,
} from './components/DaywellNotesModule';
import { DaywellFinanceModule } from './components/DaywellFinanceModule';
import {
  ProjectsWorkspaceView,
  ProjectWorkspaceFilter,
} from './components/projects';
import {
  FirstTimeSetupWizard,
  UserProfile,
} from './components/FirstTimeSetupWizard';
import {
  DailyFaithCheckInCard,
  DailyRhythmDashboardCard,
} from './components/daily-rhythm';
import { DashboardCalendarSection } from './components/calendar/DashboardCalendarSection';
import { DashboardRecentNotesSection } from './components/notes/DashboardRecentNotesSection';
import { DashboardRecentFinanceActivityList } from './components/finance/DashboardRecentFinanceActivityList';
import { FinanceTransactionDetailModal } from './components/finance/FinanceTransactionDetailModal';
import {
  ComposerKind,
  FinanceComposerPrefill,
  FinanceV7TabRequest,
} from './components/finance/financeV7Types';
import {
  DaywellButton,
  DaywellCard,
  DaywellConfirmationDialog,
  DaywellEmptyState,
  DaywellIconButton,
  DaywellProgressBar,
  DaywellSectionHeader,
  DaywellStatusBadge,
  DaywellStatusBanner,
  DeprecatedPrototypeBanner,
} from './components/ui';
import { CalendarDate, EthiopiaClock } from './domain/date';
import {
  Account,
  CategoryBudget,
  classifyAllJournalEntries,
  Debt,
  FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
  FOUNDATION_DEFAULT_INCOME_CATEGORIES,
  JournalEntry,
  parseQuickCaptureExpense,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
  TransactionCategory,
} from './domain/doubleEntryFinance';
import {
  buildDirectExpense,
  calculateAvailableToSpendBreakdownV7,
  ensureSystemControlAccounts,
  hydrateLedgerFromSimpleTransactions,
  SharedBudget,
  SharedCommitment,
  SharedCommitmentSettlement,
  SharedRecurringRule,
  SharedSavingsGoal,
} from './domain/financeV7Engine';
import { formatBirr } from './domain/financialEngine';
import { presentUnifiedTransactions } from './domain/unifiedTransactionPresenter';
import {
  buildProjectsOverviewSummary,
  buildTaskOverviewSummary,
} from './domain/taskSummaries';
import {
  createTaskRecord,
  isTaskCompleted,
  TaskDueDateFilter,
  TaskViewFilter,
  toggleTaskCompletionRecord,
} from './domain/taskOperations';
import { formatRecurrenceSummary } from './domain/taskRecurrence';
import { formatTaskReminderSummary } from './domain/taskReminders';
import {
  NOTIFICATION_CATEGORY_METADATA,
  NotificationPreferences,
} from './domain/notifications';
import {
  DailyRhythmDayRecord,
  evaluateDailyRhythmTimeline,
} from './domain/dailyRhythm';
import {
  buildDailyRhythmDashboardOverview,
  buildDailyRhythmTaskReviewSnapshot,
  DailyRhythmFaithStep,
  inspectDailyRhythmFinanceDay,
} from './domain/dailyRhythmWorkflows';
import {
  SHARED_DESIGN_TOKENS,
  SharedCalendarEvent,
  SharedDailyPlanningEntry,
  SharedInboxItem,
  SharedMilestone,
  SharedProject,
  SYSTEM_CONTROL_ACCOUNT_IDS,
} from './domain/sharedFoundation';
import { FinanceSmsDraft } from './domain/financeSms';
import { calendarService } from './services/calendarService';
import { dailyPlanningService } from './services/dailyPlanningService';
import { dailyRhythmService } from './services/dailyRhythmService';
import { dailyRhythmWorkflowService } from './services/dailyRhythmWorkflowService';
import { DataPortabilityService } from './services/dataPortabilityService';
import { FinanceSmsService } from './services/financeSmsService';
import {
  assignDebtPartyFromCanonicalStorage,
  createPartyFromCanonicalStorage,
  refundExpenseFromCanonicalStorage,
  settleDebtFromCanonicalStorage,
  unvoidJournalEntryFromCanonicalStorage,
  updateDebtMetadataFromCanonicalStorage,
  voidJournalEntryFromCanonicalStorage,
} from './services/financeWebActions';
import { inboxService } from './services/inboxService';
import { notesService } from './services/notesService';
import { notificationsService } from './services/notificationsService';
import {
  ProjectDetailSnapshot,
  projectsService,
} from './services/projectsService';
import { SharedStateBridge } from './services/sharedStateBridge';
import {
  taskRemindersService,
  WebTaskReminderAlert,
} from './services/taskRemindersService';

type PrimaryScreen = 'today' | 'tasks' | 'calendar' | 'notes' | 'finance';
type SecondaryScreen = 'projects_workspace' | 'more' | 'backup';
type DeprecatedPrototypeScreen =
  | 'goals'
  | 'relationships'
  | 'priorities'
  | 'tools'
  | 'history';
type ActiveScreen = PrimaryScreen | SecondaryScreen | DeprecatedPrototypeScreen;
type ViewMode = 'desktop' | 'phone' | 'design_match';
type ThemeMode = 'system' | 'light' | 'dark';

const USER_PROFILE_KEY = 'daywell_user_profile';
const THEME_MODE_KEY = 'daywell_theme_mode';
const TASKS_STORAGE_KEY = 'daywell_tasks';

function readJsonArray<T>(key: string, fallback: T[] = []): T[] {
  if (typeof localStorage === 'undefined') return fallback;
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return fallback;
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? (parsed as T[]) : fallback;
  } catch {
    return fallback;
  }
}

function readUserProfile(): UserProfile | null {
  if (typeof localStorage === 'undefined') return null;
  try {
    const raw = localStorage.getItem(USER_PROFILE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as UserProfile;
    if (parsed && typeof parsed.name === 'string' && parsed.completed) {
      return parsed;
    }
    return null;
  } catch {
    return null;
  }
}

function readThemeMode(): ThemeMode {
  if (typeof localStorage === 'undefined') return 'system';
  const raw = localStorage.getItem(THEME_MODE_KEY);
  if (raw === 'light' || raw === 'dark' || raw === 'system') return raw;
  return 'system';
}

const PRIMARY_NAV_ITEMS: Array<{
  id: PrimaryScreen;
  label: string;
  icon: React.ComponentType<{ className?: string }>;
}> = [
  { id: 'today', label: 'Today', icon: Sun },
  { id: 'tasks', label: 'Tasks', icon: CheckCircle2 },
  { id: 'calendar', label: 'Calendar', icon: CalendarDays },
  { id: 'notes', label: 'Notes', icon: NotebookPen },
  { id: 'finance', label: 'Finance', icon: Wallet },
];

const DEPRECATED_PROTOTYPE_LABELS: Record<DeprecatedPrototypeScreen, string> = {
  goals: 'Goals',
  relationships: 'Relationships',
  priorities: 'Priorities',
  tools: 'Tools & Calculations',
  history: 'History & Progress',
};

export default function App() {
  const [userProfile, setUserProfile] = useState<UserProfile | null>(() =>
    readUserProfile()
  );
  const [activeScreen, setActiveScreen] = useState<ActiveScreen>('today');
  const activeScreenRef = useRef<ActiveScreen>(activeScreen);
  activeScreenRef.current = activeScreen;

  const [viewMode, setViewMode] = useState<ViewMode>(() => {
    if (
      typeof window !== 'undefined' &&
      window.innerWidth < SHARED_DESIGN_TOKENS.breakpoints.expanded
    ) {
      return 'phone';
    }
    return 'desktop';
  });

  const [themeMode, setThemeMode] = useState<ThemeMode>(() => readThemeMode());
  const [systemPrefersDark, setSystemPrefersDark] = useState<boolean>(() =>
    typeof window !== 'undefined' && typeof window.matchMedia === 'function'
      ? window.matchMedia('(prefers-color-scheme: dark)').matches
      : false
  );

  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
      return;
    }
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    const onChange = (e: MediaQueryListEvent) => setSystemPrefersDark(e.matches);
    mq.addEventListener('change', onChange);
    return () => mq.removeEventListener('change', onChange);
  }, []);

  const effectiveDark =
    themeMode === 'dark' || (themeMode === 'system' && systemPrefersDark);

  useEffect(() => {
    if (typeof document !== 'undefined') {
      document.documentElement.classList.toggle('dark', effectiveDark);
    }
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(THEME_MODE_KEY, themeMode);
    }
  }, [effectiveDark, themeMode]);

  // Core module state
  const [tasks, setTasks] = useState<DaywellTask[]>(() =>
    readJsonArray<DaywellTask>(TASKS_STORAGE_KEY)
  );
  const [notes, setNotes] = useState<DaywellNote[]>(() =>
    notesService.loadNotes()
  );
  const [calendarEvents, setCalendarEvents] = useState<SharedCalendarEvent[]>(() =>
    calendarService.loadEvents()
  );
  const [inboxItems, setInboxItems] = useState<SharedInboxItem[]>(() =>
    inboxService.loadInboxItems()
  );
  const [dailyPlanningEntries, setDailyPlanningEntries] = useState<
    SharedDailyPlanningEntry[]
  >(() => dailyPlanningService.loadDailyPlanningEntries());
  const [dailyRhythmDays, setDailyRhythmDays] = useState<DailyRhythmDayRecord[]>(
    () => dailyRhythmService.loadDays()
  );
  const [allProjects, setAllProjects] = useState<SharedProject[]>(() =>
    projectsService.listProjects()
  );
  const [allMilestones, setAllMilestones] = useState<SharedMilestone[]>(() =>
    projectsService.listAllMilestones()
  );

  // Finance snapshots for Today Dashboard & Recovery badges
  const [accounts, setAccounts] = useState<Account[]>(() =>
    ensureSystemControlAccounts(readJsonArray<Account>('daywell_accounts'))
  );
  const [categories, setCategories] = useState<TransactionCategory[]>(() => {
    const stored = readJsonArray<TransactionCategory>('daywell_categories');
    return stored.length > 0
      ? stored
      : [
          ...FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
          ...FOUNDATION_DEFAULT_INCOME_CATEGORIES,
        ];
  });
  const [entries, setEntries] = useState<JournalEntry[]>(() =>
    readJsonArray<JournalEntry>('daywell_journal_entries')
  );
  const [postings, setPostings] = useState<Posting[]>(() =>
    readJsonArray<Posting>('daywell_postings')
  );
  const [parties, setParties] = useState<Party[]>(() =>
    readJsonArray<Party>('daywell_parties')
  );
  const [debts, setDebts] = useState<Debt[]>(() =>
    readJsonArray<Debt>('daywell_debts')
  );
  const [allocations, setAllocations] = useState<SettlementAllocation[]>(() =>
    readJsonArray<SettlementAllocation>('daywell_settlement_allocations')
  );
  const [commitments, setCommitments] = useState<SharedCommitment[]>(() =>
    readJsonArray<SharedCommitment>('daywell_commitments')
  );
  const [commitmentSettlements, setCommitmentSettlements] = useState<
    SharedCommitmentSettlement[]
  >(() =>
    readJsonArray<SharedCommitmentSettlement>('daywell_commitment_settlements')
  );
  const [savingsGoals, setSavingsGoals] = useState<SharedSavingsGoal[]>(() =>
    readJsonArray<SharedSavingsGoal>('daywell_savings_goals')
  );
  const [simpleTransactions, setSimpleTransactions] = useState<
    SimpleTransaction[]
  >(() => {
    const primary = readJsonArray<SimpleTransaction>(
      'daywell_finance_transactions'
    );
    return primary.length > 0
      ? primary
      : readJsonArray<SimpleTransaction>('daywell_transactions');
  });
  const [smsDrafts, setSmsDrafts] = useState<FinanceSmsDraft[]>(() =>
    FinanceSmsService.loadDrafts({
      accounts: readJsonArray<Account>('daywell_accounts'),
      categories: readJsonArray<TransactionCategory>('daywell_categories'),
    })
  );
  const [planningPeriodEnd, setPlanningPeriodEnd] = useState<string | null>(
    () => {
      if (typeof localStorage === 'undefined') return null;
      return localStorage.getItem('daywell_finance_planning_horizon') || null;
    }
  );
  const [notificationPrefs, setNotificationPrefs] =
    useState<NotificationPreferences>(() => notificationsService.loadPreferences());

  const reloadAllStores = useCallback(() => {
    setUserProfile(readUserProfile());
    setTasks(readJsonArray<DaywellTask>(TASKS_STORAGE_KEY));
    setNotes(notesService.loadNotes());
    setCalendarEvents(calendarService.loadEvents());
    setInboxItems(inboxService.loadInboxItems());
    setDailyPlanningEntries(dailyPlanningService.loadDailyPlanningEntries());
    setDailyRhythmDays(dailyRhythmService.loadDays());
    setAllProjects(projectsService.listProjects());
    setAllMilestones(projectsService.listAllMilestones());
    const nextAccounts = ensureSystemControlAccounts(
      readJsonArray<Account>('daywell_accounts')
    );
    const storedCategories = readJsonArray<TransactionCategory>(
      'daywell_categories'
    );
    const nextCategories =
      storedCategories.length > 0
        ? storedCategories
        : [
            ...FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
            ...FOUNDATION_DEFAULT_INCOME_CATEGORIES,
          ];
    setAccounts(nextAccounts);
    setCategories(nextCategories);
    setEntries(readJsonArray<JournalEntry>('daywell_journal_entries'));
    setPostings(readJsonArray<Posting>('daywell_postings'));
    setParties(readJsonArray<Party>('daywell_parties'));
    setDebts(readJsonArray<Debt>('daywell_debts'));
    setAllocations(
      readJsonArray<SettlementAllocation>('daywell_settlement_allocations')
    );
    setCommitments(readJsonArray<SharedCommitment>('daywell_commitments'));
    setCommitmentSettlements(
      readJsonArray<SharedCommitmentSettlement>(
        'daywell_commitment_settlements'
      )
    );
    setSavingsGoals(readJsonArray<SharedSavingsGoal>('daywell_savings_goals'));
    const primaryTxs = readJsonArray<SimpleTransaction>(
      'daywell_finance_transactions'
    );
    setSimpleTransactions(
      primaryTxs.length > 0
        ? primaryTxs
        : readJsonArray<SimpleTransaction>('daywell_transactions')
    );
    setSmsDrafts(
      FinanceSmsService.loadDrafts({
        accounts: nextAccounts,
        categories: nextCategories,
      })
    );
    if (typeof localStorage !== 'undefined') {
      setPlanningPeriodEnd(
        localStorage.getItem('daywell_finance_planning_horizon') || null
      );
    }
    setNotificationPrefs(notificationsService.loadPreferences());
  }, []);

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const onSync = () => reloadAllStores();
    window.addEventListener(SharedStateBridge.SYNC_EVENT_NAME, onSync);
    window.addEventListener('storage', onSync);
    return () => {
      window.removeEventListener(SharedStateBridge.SYNC_EVENT_NAME, onSync);
      window.removeEventListener('storage', onSync);
    };
  }, [reloadAllStores]);

  // Deep-link & cross-module focus states
  const [requestedTaskFilter, setRequestedTaskFilter] = useState<{
    filter: TaskViewFilter;
    dueDateFilter?: TaskDueDateFilter | '';
    planDate?: string;
    nonce: number;
  } | null>(null);
  const [requestedTaskFocus, setRequestedTaskFocus] = useState<{
    taskId: string;
    openMode?: 'details' | 'edit';
    nonce: number;
  } | null>(null);
  const [requestedCalendarFocus, setRequestedCalendarFocus] = useState<{
    dateStr: string;
    eventId?: string;
    nonce: number;
  } | null>(null);
  const [requestedNoteFocus, setRequestedNoteFocus] = useState<{
    noteId: string;
    nonce: number;
  } | null>(null);
  const [requestedNoteSectionFocus, setRequestedNoteSectionFocus] = useState<{
    section: 'all' | 'pinned' | 'favorites' | 'archived' | 'trash';
    nonce: number;
  } | null>(null);
  const [requestedFinanceTab, setRequestedFinanceTab] = useState<{
    tab: FinanceV7TabRequest;
    showVoidedNonce?: number;
    openSmsDraftsNonce?: number;
    peopleFocus?: { partyId?: string; debtId?: string };
    nonce: number;
  } | null>(null);
  const [financeComposerPrefill, setFinanceComposerPrefill] =
    useState<FinanceComposerPrefill | null>(null);
  const [requestedProjectFilter, setRequestedProjectFilter] = useState<{
    filter: ProjectWorkspaceFilter;
    nonce: number;
  } | null>(null);
  const [selectedProjectId, setSelectedProjectId] = useState<string | null>(
    null
  );

  // Today Dashboard interactive states
  const [showTodayFinanceDetails, setShowTodayFinanceDetails] = useState(false);
  const [inspectTodayEntryId, setInspectTodayEntryId] = useState<string | null>(
    null
  );
  const [todayConfirmAction, setTodayConfirmAction] = useState<{
    title: string;
    message: string;
    confirmLabel: string;
    tone: 'danger' | 'primary';
    onConfirm: () => void;
  } | null>(null);

  // Quick Capture modal state (input-first, defaults to Inbox triage 'general')
  const [isQuickCaptureOpen, setIsQuickCaptureOpen] = useState(false);
  const [quickCaptureText, setQuickCaptureText] = useState('');
  const [quickCaptureCategory, setQuickCaptureCategory] = useState<
    'general' | 'task' | 'note' | 'expense' | 'reminder'
  >('general');
  const [quickCaptureFeedback, setQuickCaptureFeedback] = useState<string | null>(
    null
  );
  const [quickCaptureError, setQuickCaptureError] = useState<string | null>(
    null
  );

  // Notifications & Reminders modal + due alert banner
  const [isNotificationStatusModalOpen, setIsNotificationStatusModalOpen] =
    useState(false);
  const [dueReminderAlert, setDueReminderAlert] =
    useState<WebTaskReminderAlert | null>(null);

  // More / Settings / Backup states
  const [showWebAboutDetails, setShowWebAboutDetails] = useState(false);
  const [isConfirmRerunSetupOpen, setIsConfirmRerunSetupOpen] = useState(false);
  const [isSetupWizardForcedOpen, setIsSetupWizardForcedOpen] = useState(false);
  const [backupInputText, setBackupInputText] = useState('');
  const [backupPreview, setBackupPreview] = useState<ReturnType<
    typeof SharedStateBridge.inspectSnapshotPreview
  > | null>(null);
  const [backupFeedback, setBackupFeedback] = useState<{
    tone: 'success' | 'error' | 'info';
    message: string;
  } | null>(null);
  const [showTechnicalBackupDetails, setShowTechnicalBackupDetails] =
    useState(false);
  const [isConfirmRestoreOpen, setIsConfirmRestoreOpen] = useState(false);
  const [faithStatusFeedback, setFaithStatusFeedback] = useState<string | null>(
    null
  );
  const [faithErrorMessage, setFaithErrorMessage] = useState<string | null>(
    null
  );

  // Clear inline Today finance modal whenever leaving Today
  useEffect(() => {
    if (activeScreen !== 'today') {
      setInspectTodayEntryId(null);
    }
  }, [activeScreen]);

  // Task Reminders listener & sync
  useEffect(() => {
    taskRemindersService.setReminderDueListener((alert) => {
      setDueReminderAlert(alert);
    });
    return () => {
      taskRemindersService.setReminderDueListener(undefined);
    };
  }, []);

  useEffect(() => {
    taskRemindersService.syncWebTaskNotifications({ tasks });
  }, [tasks, notificationPrefs]);

  // Navigation helper with legacy project route redirect & browser history
  const navigateTo = useCallback(
    (
      target:
        | ActiveScreen
        | 'projects'
        | 'project_detail',
      options?: { pushHistory?: boolean }
    ) => {
      let resolved: ActiveScreen;
      if (target === 'projects' || target === 'project_detail') {
        resolved = 'projects_workspace';
      } else {
        resolved = target;
      }
      if (resolved !== activeScreenRef.current) {
        setActiveScreen(resolved);
        if (
          options?.pushHistory !== false &&
          typeof window !== 'undefined' &&
          typeof window.history?.pushState === 'function'
        ) {
          try {
            window.history.pushState({ screen: resolved }, '', `#${resolved}`);
          } catch {
            // ignore sandboxed history errors
          }
        }
      }
    },
    []
  );

  useEffect(() => {
    if (typeof window === 'undefined') return;
    const onPopState = (event: PopStateEvent) => {
      const next = event.state?.screen as
        | ActiveScreen
        | 'projects'
        | 'project_detail'
        | undefined;
      if (next) {
        navigateTo(next, { pushHistory: false });
      } else {
        navigateTo('today', { pushHistory: false });
      }
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [navigateTo]);

  const openTasksFromDashboard = useCallback(
    (
      filter: TaskViewFilter,
      dueDateFilter: TaskDueDateFilter | '' = '',
      planDate?: string
    ) => {
      setRequestedTaskFilter({
        filter,
        dueDateFilter,
        planDate,
        nonce: Date.now(),
      });
      navigateTo('tasks');
    },
    [navigateTo]
  );

  const openProjectsFromDashboard = useCallback(
    (filter: ProjectWorkspaceFilter = 'active', projectId?: string | null) => {
      setRequestedProjectFilter({ filter, nonce: Date.now() });
      if (projectId !== undefined) {
        setSelectedProjectId(projectId);
      }
      navigateTo('projects_workspace');
    },
    [navigateTo]
  );

  const navigateToFinance = useCallback(
    (
      tab: FinanceV7TabRequest,
      extra?: {
        showVoidedNonce?: number;
        openSmsDraftsNonce?: number;
        peopleFocus?: { partyId?: string; debtId?: string };
      }
    ) => {
      setRequestedFinanceTab({
        tab,
        ...extra,
        nonce: Date.now(),
      });
      navigateTo('finance');
    },
    [navigateTo]
  );

  const handleUpdateTasks = useCallback((updated: DaywellTask[]) => {
    setTasks(updated);
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(TASKS_STORAGE_KEY, JSON.stringify(updated));
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME));
    }
  }, []);

  const handleUpdateNotes = useCallback(
    (updater: DaywellNote[] | ((prev: DaywellNote[]) => DaywellNote[])) => {
      setNotes((prev) => {
        const next = typeof updater === 'function' ? updater(prev) : updater;
        return notesService.saveNotes(next);
      });
    },
    []
  );

  const openQuickCapture = useCallback(() => {
    setQuickCaptureText('');
    setQuickCaptureCategory('general');
    setQuickCaptureFeedback(null);
    setQuickCaptureError(null);
    setIsQuickCaptureOpen(true);
  }, []);

  // Today Dashboard computed summaries
  const todayIso = CalendarDate.today().toIsoString();

  const hydratedLedger = useMemo(
    () =>
      hydrateLedgerFromSimpleTransactions({
        accounts,
        transactions: simpleTransactions,
        entries,
        postings,
      }),
    [accounts, simpleTransactions, entries, postings]
  );

  const dailyRhythmOverview = useMemo(() => {
    const timelineSummary = evaluateDailyRhythmTimeline(dailyRhythmDays, {
      todayIso,
    });
    const taskSnapshot = buildDailyRhythmTaskReviewSnapshot({
      tasks,
      dailyPlanningEntries,
      targetDateIso: todayIso,
      todayIso,
    });
    const financeSummary = inspectDailyRhythmFinanceDay({
      entries: hydratedLedger.entries,
      targetDateIso: todayIso,
      todayIso,
    });
    return buildDailyRhythmDashboardOverview({
      timelineSummary,
      taskSnapshot,
      financeSummary,
    });
  }, [dailyRhythmDays, tasks, dailyPlanningEntries, hydratedLedger.entries, todayIso]);

  const taskOverview = useMemo(
    () =>
      buildTaskOverviewSummary({
        tasks,
        dailyPlanningEntries,
        todayIso,
      }),
    [tasks, dailyPlanningEntries, todayIso]
  );

  const trackingSummariesByProjectId = useMemo(() => {
    const map: Record<string, ProjectDetailSnapshot['summary']> = {};
    for (const p of allProjects) {
      const snap = projectsService.getProjectDetailSnapshot(p.id);
      if (snap) {
        map[p.id] = snap.summary;
      }
    }
    return map;
  }, [allProjects]);

  const projectsOverview = useMemo(
    () =>
      buildProjectsOverviewSummary({
        projects: allProjects,
        tasks,
        milestones: allMilestones,
        trackingSummaries: trackingSummariesByProjectId,
        todayIso,
      }),
    [allProjects, tasks, allMilestones, trackingSummariesByProjectId, todayIso]
  );

  const safeHarborBreakdown = useMemo(
    () =>
      calculateAvailableToSpendBreakdownV7({
        accounts: hydratedLedger.accounts,
        postings: hydratedLedger.postings,
        entries: hydratedLedger.entries,
        debts,
        commitments,
        commitmentSettlements,
        savingsGoals,
        allocations,
        planningPeriodEndIso: planningPeriodEnd || undefined,
      }),
    [
      hydratedLedger,
      debts,
      commitments,
      commitmentSettlements,
      savingsGoals,
      allocations,
      planningPeriodEnd,
    ]
  );

  const recentFinanceActivityItems = useMemo(() => {
    const classifications = classifyAllJournalEntries({
      accounts: hydratedLedger.accounts,
      entries: hydratedLedger.entries,
      postings: hydratedLedger.postings,
      debts,
      allocations,
    });
    const etbEntries = hydratedLedger.entries.filter(
      (e) => classifications.get(e.id)?.isEligibleEtb ?? false
    );
    const vms = presentUnifiedTransactions({
      entries: etbEntries,
      postings: hydratedLedger.postings,
      accounts: hydratedLedger.accounts,
      categories,
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts,
    });
    const entriesById = new Map(etbEntries.map((e) => [e.id, e]));
    return vms
      .slice(0, 3)
      .map((vm) => {
        const entry = entriesById.get(vm.entryId);
        if (!entry) return null;
        const prefix =
          vm.direction === 'inflow' ? '+' : vm.direction === 'outflow' ? '-' : '';
        return {
          entry,
          formattedAmount: `${prefix}${formatBirr(vm.amountCents)}`,
        };
      })
      .filter((item): item is { entry: JournalEntry; formattedAmount: string } => item !== null);
  }, [
    hydratedLedger,
    debts,
    allocations,
    categories,
    parties,
    commitments,
    commitmentSettlements,
    smsDrafts,
  ]);

  // Recovery & archive counts for More & Settings
  const recoveryCounts = useMemo(() => {
    const trashedNotes = notes.filter((n) => Boolean(n.isTrashed)).length;
    const archivedTasks = tasks.filter((t) => Boolean(t.isArchived)).length;
    const archivedProjects = allProjects.filter((p) => Boolean(p.isArchived)).length;
    const voidedEntries = hydratedLedger.entries.filter((e) => e.isVoided).length;
    return { trashedNotes, archivedTasks, archivedProjects, voidedEntries };
  }, [notes, tasks, allProjects, hydratedLedger.entries]);

  const unprocessedInboxItems = useMemo(
    () => inboxItems.filter((item) => !item.isProcessed),
    [inboxItems]
  );

  const savedCalendarRemindersCount = useMemo(
    () => calendarEvents.filter((ev) => ev.hasReminder).length,
    [calendarEvents]
  );

  const savedTaskRemindersCount = useMemo(
    () => taskRemindersService.loadTaskReminders().filter((r) => r.isActive).length,
    [tasks]
  );

  // Quick Capture Submission
  const handleQuickCaptureSubmit = (
    dest: 'general' | 'task' | 'note' | 'expense' | 'reminder'
  ) => {
    const raw = quickCaptureText.trim();
    if (!raw) {
      setQuickCaptureError('Please type a thought, task, note, or expense first.');
      return;
    }
    setQuickCaptureError(null);

    if (dest === 'general') {
      const res = inboxService.captureQuickThought({
        rawText: raw,
        category: 'general',
      });
      if (!res.ok) {
        setQuickCaptureError(res.error || 'Could not save to Inbox.');
        return;
      }
      if (res.items) setInboxItems(res.items);
      setQuickCaptureFeedback('Saved to Inbox.');
      setQuickCaptureText('');
      return;
    }

    if (dest === 'task') {
      const created = createTaskRecord({
        title: raw,
        dueDate: todayIso,
      });
      if (!created.ok) {
        setQuickCaptureError(
          Object.values(created.errors)[0] || 'Could not create task.'
        );
        return;
      }
      handleUpdateTasks([created.task, ...tasks]);
      setQuickCaptureFeedback('Task created for today.');
      setQuickCaptureText('');
      return;
    }

    if (dest === 'note') {
      const nowIso = EthiopiaClock.nowUtc().toISOString();
      const newNote: DaywellNote = {
        id: `note-${Date.now()}`,
        title: raw.split('\n')[0].slice(0, 80) || 'Quick Note',
        content: raw,
        notebook: 'General',
        tags: [],
        isPinned: false,
        isArchived: false,
        createdAt: nowIso,
        updatedAt: nowIso,
      };
      handleUpdateNotes((prev) => [newNote, ...prev]);
      setQuickCaptureFeedback('Saved to Notes.');
      setQuickCaptureText('');
      return;
    }

    if (dest === 'expense') {
      const parsed = parseQuickCaptureExpense(raw, 'acc-cbe', accounts, categories);
      if (parsed.error || parsed.amountCents <= 0) {
        setQuickCaptureError(
          parsed.error || 'Include an ETB amount (e.g. "250 coffee cash").'
        );
        return;
      }
      const targetAcc =
        accounts.find((a) => a.id === parsed.assetAccountId && !a.isArchived && !a.isSystem) ||
        accounts.find((a) => !a.isArchived && !a.isSystem && a.type === 'asset');
      if (!targetAcc) {
        setQuickCaptureError('Create an active ETB account in Finance first.');
        return;
      }
      const built = buildDirectExpense({
        id: `je-qc-${Date.now()}`,
        assetAccountId: targetAcc.id,
        expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: parsed.categoryId,
        amountCents: parsed.amountCents,
        description: parsed.description || raw,
        occurrenceDate: todayIso,
        movementDate: todayIso,
      });
      const nextEntries = [built.entry, ...entries];
      const nextPostings = [...built.postings, ...postings];
      localStorage.setItem('daywell_journal_entries', JSON.stringify(nextEntries));
      localStorage.setItem('daywell_postings', JSON.stringify(nextPostings));
      setEntries(nextEntries);
      setPostings(nextPostings);
      dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
        prevEntries: entries,
        prevPostings: postings,
        nextEntries,
        nextPostings,
        todayIso,
      });
      window.dispatchEvent(new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME));
      setQuickCaptureFeedback(
        `Recorded ${formatBirr(parsed.amountCents)} expense.`
      );
      setQuickCaptureText('');
      return;
    }

    if (dest === 'reminder') {
      const created = createTaskRecord({
        title: raw,
        dueDate: todayIso,
        hasReminder: true,
      });
      if (!created.ok) {
        setQuickCaptureError(
          Object.values(created.errors)[0] || 'Could not create reminder task.'
        );
        return;
      }
      const nextTasks = [created.task, ...tasks];
      handleUpdateTasks(nextTasks);
      const triggerUtc = new Date(Date.now() + 3600000).toISOString();
      taskRemindersService.setTaskReminder(created.task, triggerUtc);
      setQuickCaptureFeedback(
        `Reminder scheduled (${formatTaskReminderSummary(triggerUtc)}).`
      );
      setQuickCaptureText('');
    }
  };

  // Daily Rhythm Faith toggle handlers
  const handleCompleteFaithStep = (step: DailyRhythmFaithStep) => {
    const res = dailyRhythmWorkflowService.updateFaith({
      dateIso: todayIso,
      todayIso,
      ...(step === 'bibleStudy' ? { bibleStudyDone: true } : { prayerDone: true }),
    });
    if (res.applied) {
      setDailyRhythmDays(dailyRhythmService.loadDays());
    }
  };

  const handleToggleFaithField = (
    field: 'bibleStudyDone' | 'prayerDone',
    nextValue: boolean
  ) => {
    const res = dailyRhythmWorkflowService.updateFaith({
      dateIso: todayIso,
      todayIso,
      [field]: nextValue,
    });
    if (res.applied) {
      setFaithErrorMessage(null);
      setFaithStatusFeedback(
        nextValue ? 'Daily Faith check-in updated.' : 'Faith check-in unchecked.'
      );
      setDailyRhythmDays(dailyRhythmService.loadDays());
    } else {
      setFaithErrorMessage(res.reason || 'Could not update Faith check-in.');
    }
  };

  // Starter Setup completion
  const handleSetupWizardComplete = (
    profile: UserProfile,
    setupAccounts: Account[],
    setupBudgets: CategoryBudget[]
  ) => {
    const normalizedAccounts = ensureSystemControlAccounts(setupAccounts);
    localStorage.setItem(USER_PROFILE_KEY, JSON.stringify(profile));
    localStorage.setItem('daywell_accounts', JSON.stringify(normalizedAccounts));
    localStorage.setItem('daywell_budgets', JSON.stringify(setupBudgets));
    localStorage.setItem('daywell_finance_setup_completed', 'true');
    setUserProfile(profile);
    setAccounts(normalizedAccounts);
    setIsSetupWizardForcedOpen(false);
    window.dispatchEvent(new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME));
  };

  // Backup export & restore handlers
  const handleExportDaywellJson = () => {
    const json = SharedStateBridge.exportToAndroidJson();
    const blob = new Blob([json], { type: 'application/json' });
    DataPortabilityService.triggerDownload(
      blob,
      `daywell_backup_${todayIso}.daywell`
    );
    setBackupFeedback({
      tone: 'success',
      message: 'Exported .daywell canonical backup file.',
    });
  };

  const handleInspectBackupPayload = (rawJson: string) => {
    const preview = SharedStateBridge.inspectSnapshotPreview(rawJson);
    setBackupPreview(preview);
    if (!preview.valid) {
      setBackupFeedback({
        tone: 'error',
        message: preview.error || 'Backup validation failed.',
      });
    } else {
      setBackupFeedback({
        tone: 'info',
        message: 'Backup inspected. Confirm restore to replace local device data.',
      });
    }
  };

  const handleConfirmBackupRestore = () => {
    if (!backupInputText.trim()) return;
    const res = SharedStateBridge.importFromAndroidJson(backupInputText);
    setIsConfirmRestoreOpen(false);
    if (res.success) {
      reloadAllStores();
      setBackupPreview(null);
      setBackupInputText('');
      setBackupFeedback({
        tone: 'success',
        message: 'Backup restored successfully to local browser storage.',
      });
    } else {
      setBackupFeedback({
        tone: 'error',
        message: res.error || 'Restore failed validation.',
      });
    }
  };

  if (!userProfile?.completed || isSetupWizardForcedOpen) {
    return (
      <div className="min-h-screen bg-[var(--dw-canvas)] text-[var(--dw-text-primary)]">
        <FirstTimeSetupWizard
          onComplete={handleSetupWizardComplete}
          initialName={userProfile?.name || ''}
        />
      </div>
    );
  }

  const todayFormatted = CalendarDate.today();
  const ethToday = todayFormatted.toEthiopian();
  const isCompactPreview = viewMode !== 'desktop';
  const webNotificationSupport = taskRemindersService.getWebNotificationSupportStatus();

  return (
    <div className="min-h-screen bg-[var(--dw-canvas)] text-[var(--dw-text-primary)] flex flex-col">
      {/* Top Application Bar */}
      <header className="sticky top-0 z-30 border-b border-[var(--dw-border)] bg-[var(--dw-elevated)]/95 backdrop-blur-sm">
        <div className="max-w-[1120px] mx-auto px-4 py-2.5 flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2.5 min-w-0">
            <span className="dw-type-heading text-[var(--dw-primary)] font-bold tracking-tight">
              Daywell
            </span>
            <DaywellStatusBadge
              tone="info"
              label="Canonical Design System"
              showIcon={false}
            />
          </div>

          <div className="flex items-center gap-2 flex-wrap">
            {/* Viewport preview switcher */}
            <div
              className="hidden sm:inline-flex items-center rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-0.5"
              role="group"
              aria-label="Preview layout mode"
            >
              {(
                [
                  ['desktop', 'Desktop', Monitor],
                  ['phone', 'Phone', Smartphone],
                  ['design_match', 'Design Match', Layers],
                ] as const
              ).map(([mode, label, Icon]) => {
                const active = viewMode === mode;
                return (
                  <button
                    key={mode}
                    type="button"
                    onClick={() => setViewMode(mode)}
                    className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-[var(--dw-radius-sm)] text-[11px] font-semibold transition-colors cursor-pointer ${
                      active
                        ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                        : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                    }`}
                  >
                    <Icon className="w-3.5 h-3.5" />
                    <span>{label}</span>
                  </button>
                );
              })}
            </div>

            <DaywellIconButton
              label="Notifications & reminders"
              icon={<Bell className="w-4 h-4" />}
              onClick={() => setIsNotificationStatusModalOpen(true)}
            />

            <DaywellButton
              label="Quick Capture"
              size="compact"
              variant="primary"
              leadingIcon={<Plus className="w-3.5 h-3.5" />}
              onClick={openQuickCapture}
            />
          </div>
        </div>
      </header>

      {/* Due Reminder In-App Alert Banner */}
      {dueReminderAlert && (
        <div className="max-w-[1120px] w-full mx-auto px-4 pt-3">
          <DaywellStatusBanner
            tone="info"
            icon={<Bell className="w-4 h-4 shrink-0" />}
            title={`Task Reminder: ${dueReminderAlert.title}`}
            message={dueReminderAlert.summary}
            actionLabel="Open Task"
            onActionPressed={() => {
              setRequestedTaskFocus({
                taskId: dueReminderAlert.taskId,
                openMode: 'details',
                nonce: Date.now(),
              });
              setDueReminderAlert(null);
              navigateTo('tasks');
            }}
            onDismiss={() => setDueReminderAlert(null)}
          />
        </div>
      )}

      {/* Main Responsive Shell */}
      <div
        className={`flex-1 w-full mx-auto flex ${
          isCompactPreview
            ? 'max-w-[430px] flex-col border-x border-[var(--dw-border)] bg-[var(--dw-canvas)] my-2 rounded-[var(--dw-radius-xl)] shadow-sm overflow-hidden'
            : 'max-w-[1120px] gap-6 px-4 py-4'
        }`}
      >
        {/* Desktop Persistent Left Workspace Navigation Rail */}
        {!isCompactPreview && (
          <aside
            aria-label="Workspace Navigation Rail"
            className="hidden md:flex flex-col w-56 shrink-0 gap-4"
          >
            <DaywellCard padding="compact" radius="lg" className="space-y-3">
              <DaywellButton
                label="Quick Capture"
                variant="primary"
                fullWidth
                leadingIcon={<Plus className="w-4 h-4" />}
                onClick={openQuickCapture}
              />

              <nav aria-label="Primary destinations" className="space-y-1">
                {PRIMARY_NAV_ITEMS.map((item) => {
                  const Icon = item.icon;
                  const isActive = activeScreen === item.id;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => navigateTo(item.id)}
                      className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center gap-2.5 text-xs font-semibold transition-colors cursor-pointer ${
                        isActive
                          ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                          : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)]'
                      }`}
                    >
                      <Icon className="w-4 h-4 shrink-0" />
                      <span>{item.label}</span>
                    </button>
                  );
                })}
              </nav>

              <div className="pt-2 border-t border-[var(--dw-divider)] space-y-1">
                <button
                  type="button"
                  onClick={() => navigateTo('projects_workspace')}
                  className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center justify-between gap-2 text-xs font-semibold transition-colors cursor-pointer ${
                    activeScreen === 'projects_workspace'
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                      : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)]'
                  }`}
                >
                  <span className="flex items-center gap-2.5">
                    <Layers className="w-4 h-4 shrink-0" />
                    <span>Projects</span>
                  </span>
                  <span className="text-[11px] tabular-nums text-[var(--dw-text-muted)]">
                    {projectsOverview.activeProjectsCount}
                  </span>
                </button>

                <button
                  type="button"
                  onClick={() => navigateTo('more')}
                  className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center gap-2.5 text-xs font-semibold transition-colors cursor-pointer ${
                    activeScreen === 'more' || activeScreen === 'backup'
                      ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                      : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)]'
                  }`}
                >
                  <Settings className="w-4 h-4 shrink-0" />
                  <span>More &amp; Settings</span>
                </button>
              </div>
            </DaywellCard>
          </aside>
        )}

        {/* Compact Mobile Shell Bar */}
        {isCompactPreview && (
          <div className="px-3 py-2 border-b border-[var(--dw-border)] bg-[var(--dw-elevated)] flex items-center justify-between gap-2">
            <DaywellButton
              label="Projects"
              size="compact"
              variant={
                activeScreen === 'projects_workspace' ? 'secondary' : 'outlined'
              }
              leadingIcon={<Layers className="w-3.5 h-3.5" />}
              onClick={() => navigateTo('projects_workspace')}
            />
            <DaywellButton
              label="Capture"
              size="compact"
              variant="primary"
              leadingIcon={<Plus className="w-3.5 h-3.5" />}
              onClick={openQuickCapture}
            />
            <DaywellButton
              label="More & Settings"
              size="compact"
              variant={
                activeScreen === 'more' || activeScreen === 'backup'
                  ? 'secondary'
                  : 'outlined'
              }
              leadingIcon={<Settings className="w-3.5 h-3.5" />}
              onClick={() => navigateTo('more')}
            />
          </div>
        )}

        {/* Active Screen Viewport */}
        <main
          className={`flex-1 min-w-0 ${
            isCompactPreview ? 'p-3 pb-20 space-y-4 overflow-y-auto' : 'pb-16 md:pb-6 space-y-5'
          }`}
        >
          {/* 1. TODAY DASHBOARD */}
          {activeScreen === 'today' && (
            <div className="space-y-4">
              {/* Calm Today Header */}
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h1 className="dw-type-display text-[var(--dw-text-primary)]">
                    Hello, {userProfile.name}
                  </h1>
                  <p className="dw-type-body-compact text-[var(--dw-text-muted)]">
                    {todayFormatted.gregorianShortMonthName} {todayFormatted.day},{' '}
                    {todayFormatted.year} · {ethToday.englishMonthName}{' '}
                    {ethToday.day}, {ethToday.year} ዓ.ም
                  </p>
                </div>
              </div>

              {/* Daily Rhythm Overview */}
              <DailyRhythmDashboardCard
                overview={dailyRhythmOverview}
                onCompleteFaithStep={handleCompleteFaithStep}
                onOpenFaith={() => navigateTo('more')}
                onOpenTasksReview={() => openTasksFromDashboard('today')}
                onOpenFinanceReview={() => navigateToFinance('transactions')}
                onOpenCalendarHistory={() => navigateTo('calendar')}
              />

              {/* Tasks Overview (strictly separate from My Day) */}
              <div className="space-y-2">
                <DaywellSectionHeader
                  title="Tasks Overview"
                  count={taskOverview.remainingCount}
                  actionLabel="Open Tasks"
                  onActionPressed={() => openTasksFromDashboard('today')}
                />
                <DaywellCard padding="md" radius="lg" className="space-y-3">
                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
                    <button
                      type="button"
                      onClick={() => openTasksFromDashboard('today')}
                      className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] text-left hover:border-[var(--dw-primary)]/40 cursor-pointer"
                    >
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Today
                      </div>
                      <div className="text-base font-bold tabular-nums text-[var(--dw-text-primary)]">
                        {taskOverview.todayViewCount}
                      </div>
                    </button>

                    <button
                      type="button"
                      onClick={() => openTasksFromDashboard('overdue', 'overdue')}
                      className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] text-left hover:border-[var(--dw-primary)]/40 cursor-pointer"
                    >
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Overdue
                      </div>
                      <div className="text-base font-bold tabular-nums text-[var(--dw-text-primary)]">
                        {taskOverview.overdueCount}
                      </div>
                    </button>

                    <button
                      type="button"
                      onClick={() => openTasksFromDashboard('upcoming', 'upcoming')}
                      className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] text-left hover:border-[var(--dw-primary)]/40 cursor-pointer"
                    >
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Upcoming
                      </div>
                      <div className="text-base font-bold tabular-nums text-[var(--dw-text-primary)]">
                        {taskOverview.upcomingCount}
                      </div>
                    </button>

                    <button
                      type="button"
                      onClick={() => openTasksFromDashboard('completed')}
                      className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] text-left hover:border-[var(--dw-primary)]/40 cursor-pointer"
                    >
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Completed
                      </div>
                      <div className="text-base font-bold tabular-nums text-[var(--dw-text-primary)]">
                        {taskOverview.completedCount}
                      </div>
                    </button>
                  </div>

                  {/* Separate Today's Plan (My Day) summary */}
                  <div className="pt-2 border-t border-[var(--dw-divider)] flex items-center justify-between gap-2">
                    <div className="min-w-0">
                      <div className="text-xs font-bold text-[var(--dw-text-primary)]">
                        Today&apos;s Plan (My Day)
                      </div>
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        {taskOverview.todayPlan.totalPlannedCount === 0
                          ? 'No tasks planned for today yet.'
                          : `${taskOverview.todayPlan.completedCount}/${taskOverview.todayPlan.totalPlannedCount} planned completed (${taskOverview.todayPlan.remainingCount} left)`}
                      </div>
                    </div>
                    <div className="flex items-center gap-1.5 shrink-0">
                      {taskOverview.archivedCount > 0 && (
                        <DaywellButton
                          label="View Archived"
                          size="compact"
                          variant="text"
                          onClick={() => openTasksFromDashboard('archived')}
                        />
                      )}
                      <DaywellButton
                        label="Plan My Day"
                        size="compact"
                        variant="tonal"
                        onClick={() =>
                          openTasksFromDashboard('my_day', '', todayIso)
                        }
                      />
                    </div>
                  </div>
                </DaywellCard>
              </div>

              {/* Today's Schedule (Calendar) */}
              <DashboardCalendarSection
                events={calendarEvents}
                today={todayFormatted}
                onOpenCalendar={() => navigateTo('calendar')}
                onOpenEvent={(ev) => {
                  setRequestedCalendarFocus({
                    dateStr: ev.date,
                    eventId: ev.id,
                    nonce: Date.now(),
                  });
                  navigateTo('calendar');
                }}
              />

              {/* Inbox Captures */}
              <div className="space-y-2">
                <DaywellSectionHeader
                  title="Inbox Captures"
                  count={unprocessedInboxItems.length}
                  actionLabel="Review Inbox"
                  onActionPressed={() => openTasksFromDashboard('inbox')}
                />
                <DaywellCard padding="md" radius="lg" className="space-y-2">
                  {unprocessedInboxItems.length === 0 ? (
                    <DaywellEmptyState
                      icon={<FolderOpen className="w-6 h-6" />}
                      message="Inbox is clear"
                      subtitle="Use Quick Capture anytime to capture ideas before triaging."
                      actionLabel="Quick Capture"
                      onActionPressed={openQuickCapture}
                      className="py-3"
                    />
                  ) : (
                    <div className="space-y-1.5">
                      {unprocessedInboxItems.slice(0, 3).map((item) => (
                        <div
                          key={item.id}
                          className="px-2.5 py-2 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] flex items-center justify-between gap-2"
                        >
                          <span className="text-xs text-[var(--dw-text-primary)] truncate">
                            {item.rawText}
                          </span>
                          <DaywellStatusBadge
                            tone="neutral"
                            showIcon={false}
                            label={item.category || 'general'}
                          />
                        </div>
                      ))}
                    </div>
                  )}
                </DaywellCard>
              </div>

              {/* Safe Harbor (ETB) */}
              <div className="space-y-2">
                <DaywellSectionHeader
                  title="Safe Harbor (ETB)"
                  actionLabel="Open Finance"
                  onActionPressed={() => navigateToFinance('overview')}
                />
                <DaywellCard padding="md" radius="lg" className="space-y-3">
                  <div className="flex items-start justify-between gap-3">
                    <div>
                      <div className="text-[11px] text-[var(--dw-text-muted)]">
                        Available to Spend
                      </div>
                      <div className="dw-type-numeric-hero text-[var(--dw-text-primary)] tabular-nums">
                        {formatBirr(safeHarborBreakdown.availableToSpendCents)}
                      </div>
                      <div className="text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                        Net position:{' '}
                        {formatBirr(safeHarborBreakdown.netFinancialPositionCents)}
                      </div>
                    </div>
                    <DaywellButton
                      label={showTodayFinanceDetails ? 'Hide details' : 'Details'}
                      size="compact"
                      variant="outlined"
                      onClick={() =>
                        setShowTodayFinanceDetails((prev) => !prev)
                      }
                    />
                  </div>

                  {showTodayFinanceDetails && (
                    <div className="pt-2 border-t border-[var(--dw-divider)] grid grid-cols-2 gap-2 text-xs">
                      <div className="p-2 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)]">
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          Liquid cash
                        </div>
                        <div className="font-semibold tabular-nums">
                          {formatBirr(safeHarborBreakdown.liquidCashCents)}
                        </div>
                      </div>
                      <div className="p-2 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)]">
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          Vault savings
                        </div>
                        <div className="font-semibold tabular-nums">
                          {formatBirr(safeHarborBreakdown.vaultSavingsCents)}
                        </div>
                      </div>
                      <div className="p-2 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)]">
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          Due payables &amp; bills
                        </div>
                        <div className="font-semibold tabular-nums">
                          {formatBirr(
                            safeHarborBreakdown.duePayablesCents +
                              safeHarborBreakdown.dueNonDebtCommitmentsCents
                          )}
                        </div>
                      </div>
                      <div className="p-2 rounded-[var(--dw-radius-sm)] bg-[var(--dw-surface-subtle)]">
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          Receivables
                        </div>
                        <div className="font-semibold tabular-nums">
                          {formatBirr(safeHarborBreakdown.receivablesCents)}
                        </div>
                      </div>
                    </div>
                  )}

                  <DashboardRecentFinanceActivityList
                    items={recentFinanceActivityItems}
                    onSelectEntry={(entryId) => setInspectTodayEntryId(entryId)}
                  />
                </DaywellCard>
              </div>

              {/* Project Progress */}
              <div className="space-y-2">
                <DaywellSectionHeader
                  title="Project Progress"
                  count={projectsOverview.activeProjectsCount}
                  actionLabel={
                    recoveryCounts.archivedProjects > 0
                      ? 'View Archived'
                      : 'All Projects'
                  }
                  onActionPressed={() =>
                    openProjectsFromDashboard(
                      recoveryCounts.archivedProjects > 0 &&
                        projectsOverview.activeProjectsCount === 0
                        ? 'archived'
                        : 'active'
                    )
                  }
                />
                <DaywellCard padding="md" radius="lg" className="space-y-2.5">
                  {projectsOverview.projects.length === 0 ? (
                    <DaywellEmptyState
                      icon={<Layers className="w-6 h-6" />}
                      message="No active projects yet"
                      subtitle="Track multi-step projects, milestones, and metrics in Projects."
                      actionLabel="Open Projects"
                      onActionPressed={() => openProjectsFromDashboard('active')}
                      className="py-3"
                    />
                  ) : (
                    projectsOverview.projects.slice(0, 4).map((item) => (
                      <button
                        key={item.project.id}
                        type="button"
                        onClick={() =>
                          openProjectsFromDashboard('active', item.project.id)
                        }
                        className="w-full text-left p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] hover:border-[var(--dw-primary)]/40 transition-colors cursor-pointer space-y-1.5"
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                            {item.project.title}
                          </span>
                          <div className="flex items-center gap-1.5 shrink-0">
                            {item.overdueTasks > 0 && (
                              <DaywellStatusBadge
                                tone="warning"
                                showIcon={false}
                                label={`${item.overdueTasks} overdue`}
                              />
                            )}
                            <span className="text-[11px] font-bold tabular-nums text-[var(--dw-primary)]">
                              {item.displayPercentage}%
                            </span>
                          </div>
                        </div>
                        <DaywellProgressBar value={item.displayPercentage} />
                        <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-[var(--dw-text-muted)]">
                          <span>
                            {item.completedTasks}/{item.totalTasks} tasks
                            {item.hasMilestones
                              ? ` · ${item.completedMilestones}/${item.totalMilestones} milestones`
                              : ''}
                          </span>
                          {item.primaryMetricTitle && (
                            <span>Tracking: {item.primaryMetricTitle}</span>
                          )}
                        </div>
                      </button>
                    ))
                  )}
                </DaywellCard>
              </div>

              {/* Recent Notes */}
              <DashboardRecentNotesSection
                notes={notes}
                onOpenNote={(noteId) => {
                  setRequestedNoteFocus({ noteId, nonce: Date.now() });
                  navigateTo('notes');
                }}
                onOpenAllNotes={() => navigateTo('notes')}
              />

              {/* Quiet Local Storage Footer Link */}
              <div className="pt-2 text-center">
                <button
                  type="button"
                  onClick={() => navigateTo('backup')}
                  className="inline-flex items-center gap-1.5 text-[11px] text-[var(--dw-text-muted)] hover:text-[var(--dw-primary)] cursor-pointer"
                >
                  <HardDrive className="w-3.5 h-3.5" />
                  <span>Saved on this device · Local backup</span>
                </button>
              </div>
            </div>
          )}

          {/* 2. PRIMARY MODULES (Kept mounted to preserve editing/filter state) */}
          <div className={activeScreen === 'tasks' ? 'block' : 'hidden'}>
            <DaywellTasksModule
              tasks={tasks}
              onUpdateTasks={handleUpdateTasks}
              notes={notes}
              onUpdateNotes={handleUpdateNotes}
              calendarEvents={calendarEvents}
              inboxItems={inboxItems}
              onUpdateInboxItems={(updated) => {
                const saved = inboxService.saveInboxItems(updated);
                setInboxItems(saved);
              }}
              dailyPlanningEntries={dailyPlanningEntries}
              onUpdateDailyPlanningEntries={(updated) => {
                const saved = dailyPlanningService.saveDailyPlanningEntries(updated);
                setDailyPlanningEntries(saved);
              }}
              requestedFilter={requestedTaskFilter}
              requestedTaskFocus={requestedTaskFocus}
              onRequestQuickCapture={openQuickCapture}
              onNavigateToCalendar={(dateStr) => {
                setRequestedCalendarFocus({ dateStr, nonce: Date.now() });
                navigateTo('calendar');
              }}
              onNavigateToNote={(noteId) => {
                setRequestedNoteFocus({ noteId, nonce: Date.now() });
                navigateTo('notes');
              }}
              onOpenProjectsWorkspace={() => navigateTo('projects_workspace')}
            />
          </div>

          <div className={activeScreen === 'calendar' ? 'block' : 'hidden'}>
            <DaywellCalendarModule
              tasks={tasks}
              notes={notes}
              onUpdateNotes={handleUpdateNotes}
              onToggleTask={(taskId) => {
                const updated = tasks.map((t) =>
                  t.id === taskId ? toggleTaskCompletionRecord(t) : t
                );
                handleUpdateTasks(updated);
              }}
              onNavigateToTask={(taskId) => {
                setRequestedTaskFocus({
                  taskId,
                  openMode: 'details',
                  nonce: Date.now(),
                });
                navigateTo('tasks');
              }}
              onNavigateToNote={(noteId) => {
                setRequestedNoteFocus({ noteId, nonce: Date.now() });
                navigateTo('notes');
              }}
              onEventsChange={(updated) => setCalendarEvents(updated)}
              requestedFocusDate={requestedCalendarFocus}
              dailyRhythmDays={dailyRhythmDays}
              onRequestQuickCapture={openQuickCapture}
              layoutMode={viewMode === 'desktop' ? 'auto' : 'compact'}
            />
          </div>

          <div className={activeScreen === 'notes' ? 'block' : 'hidden'}>
            <DaywellNotesModule
              notes={notes}
              onUpdateNotes={handleUpdateNotes}
              tasks={tasks}
              projects={allProjects}
              calendarEvents={calendarEvents}
              requestedNoteFocus={requestedNoteFocus}
              requestedSectionFocus={requestedNoteSectionFocus}
              layoutMode={viewMode === 'desktop' ? 'auto' : 'compact'}
              isActive={activeScreen === 'notes'}
              onNavigateToTask={(taskId) => {
                setRequestedTaskFocus({
                  taskId,
                  openMode: 'details',
                  nonce: Date.now(),
                });
                navigateTo('tasks');
              }}
              onNavigateToCalendarEvent={(event) => {
                setRequestedCalendarFocus({
                  dateStr: event.date,
                  eventId: event.id,
                  nonce: Date.now(),
                });
                navigateTo('calendar');
              }}
              onRequestQuickCapture={openQuickCapture}
            />
          </div>

          <div className={activeScreen === 'finance' ? 'block' : 'hidden'}>
            <DaywellFinanceModule
              effectiveDark={effectiveDark}
              onOpenQuickCapture={openQuickCapture}
              composerPrefill={financeComposerPrefill}
              onClearComposerPrefill={() => setFinanceComposerPrefill(null)}
              requestedTab={requestedFinanceTab}
            />
          </div>

          {/* 3. STANDALONE PROJECTS WORKSPACE */}
          {activeScreen === 'projects_workspace' && (
            <ProjectsWorkspaceView
              selectedProjectId={selectedProjectId}
              onSelectProjectId={setSelectedProjectId}
              notes={notes}
              onUpdateNotes={handleUpdateNotes}
              onNavigateToNote={(noteId) => {
                setRequestedNoteFocus({ noteId, nonce: Date.now() });
                navigateTo('notes');
              }}
              requestedFilter={requestedProjectFilter}
            />
          )}

          {/* 4. MORE & SETTINGS */}
          {activeScreen === 'more' && (
            <div className="space-y-5">
              <div>
                <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                  More &amp; Settings
                </h1>
                <p className="dw-type-body-compact text-[var(--dw-text-muted)]">
                  Secondary workspaces, daily check-ins, recovery tools, and preferences.
                </p>
              </div>

              {/* Workspaces */}
              <div className="space-y-2">
                <DaywellSectionHeader title="Workspaces" />
                <DaywellCard padding="compact" radius="lg" className="divide-y divide-[var(--dw-divider)]">
                  <button
                    type="button"
                    onClick={() => openProjectsFromDashboard('active')}
                    className="w-full min-h-[44px] py-2.5 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                  >
                    <span className="flex items-center gap-2.5 text-xs font-semibold text-[var(--dw-text-primary)]">
                      <Layers className="w-4 h-4 text-[var(--dw-primary)]" />
                      <span>Projects</span>
                    </span>
                    <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                      <span>{projectsOverview.activeProjectsCount} active</span>
                      <ChevronRight className="w-4 h-4" />
                    </span>
                  </button>

                  <button
                    type="button"
                    onClick={() => openTasksFromDashboard('inbox')}
                    className="w-full min-h-[44px] py-2.5 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                  >
                    <span className="flex items-center gap-2.5 text-xs font-semibold text-[var(--dw-text-primary)]">
                      <FolderOpen className="w-4 h-4 text-[var(--dw-primary)]" />
                      <span>Inbox triage</span>
                    </span>
                    <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                      <span>{unprocessedInboxItems.length} waiting</span>
                      <ChevronRight className="w-4 h-4" />
                    </span>
                  </button>
                </DaywellCard>
              </div>

              {/* Daily rhythm */}
              <div className="space-y-2">
                <DaywellSectionHeader title="Daily rhythm" />
                <DailyFaithCheckInCard
                  dateIso={todayIso}
                  record={dailyRhythmWorkflowService.getDayOrEmpty(todayIso, {
                    todayIso,
                  })}
                  isToday
                  statusFeedback={faithStatusFeedback}
                  errorMessage={faithErrorMessage}
                  onToggleBibleStudy={(nextVal) =>
                    handleToggleFaithField('bibleStudyDone', nextVal)
                  }
                  onTogglePrayer={(nextVal) =>
                    handleToggleFaithField('prayerDone', nextVal)
                  }
                />
              </div>

              {/* Backup & data */}
              <div className="space-y-2">
                <DaywellSectionHeader title="Backup & data" />
                <DaywellCard
                  padding="compact"
                  radius="lg"
                  onClick={() => navigateTo('backup')}
                  className="flex items-center justify-between gap-2"
                >
                  <span className="flex items-center gap-2.5 text-xs font-semibold text-[var(--dw-text-primary)]">
                    <Database className="w-4 h-4 text-[var(--dw-primary)]" />
                    <span>Backup &amp; Restore (.daywell)</span>
                  </span>
                  <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                </DaywellCard>
              </div>

              {/* Recovery & archive */}
              <div className="space-y-2">
                <DaywellSectionHeader title="Recovery & archive" />
                <DaywellCard padding="compact" radius="lg" className="space-y-2">
                  <p className="text-[11px] text-[var(--dw-text-muted)] px-1">
                    Each module manages its own recovery or voiding history safely.
                  </p>
                  <div className="divide-y divide-[var(--dw-divider)]">
                    <button
                      type="button"
                      onClick={() => {
                        setRequestedNoteSectionFocus({
                          section: 'trash',
                          nonce: Date.now(),
                        });
                        navigateTo('notes');
                      }}
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <Trash2 className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        <span>Notes Trash</span>
                      </span>
                      <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                        <span>{recoveryCounts.trashedNotes}</span>
                        <ChevronRight className="w-4 h-4" />
                      </span>
                    </button>

                    <button
                      type="button"
                      onClick={() => openTasksFromDashboard('archived')}
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <Archive className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        <span>Archived Tasks</span>
                      </span>
                      <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                        <span>{recoveryCounts.archivedTasks}</span>
                        <ChevronRight className="w-4 h-4" />
                      </span>
                    </button>

                    <button
                      type="button"
                      onClick={() => openProjectsFromDashboard('archived')}
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <Layers className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        <span>Archived Projects</span>
                      </span>
                      <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                        <span>{recoveryCounts.archivedProjects}</span>
                        <ChevronRight className="w-4 h-4" />
                      </span>
                    </button>

                    <button
                      type="button"
                      onClick={() =>
                        navigateToFinance('transactions', {
                          showVoidedNonce: Date.now(),
                        })
                      }
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <RotateCcw className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        <span>Voided Finance Entries</span>
                      </span>
                      <span className="flex items-center gap-1.5 text-xs text-[var(--dw-text-muted)] tabular-nums">
                        <span>{recoveryCounts.voidedEntries}</span>
                        <ChevronRight className="w-4 h-4" />
                      </span>
                    </button>
                  </div>
                </DaywellCard>
              </div>

              {/* Settings */}
              <div className="space-y-2">
                <DaywellSectionHeader title="Settings" />
                <DaywellCard padding="compact" radius="lg" className="space-y-3">
                  <div className="flex items-center justify-between gap-2 px-1">
                    <span className="text-xs font-semibold text-[var(--dw-text-primary)]">
                      Appearance
                    </span>
                    <div className="inline-flex items-center rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] p-0.5">
                      {(
                        [
                          ['system', 'System'],
                          ['light', 'Light'],
                          ['dark', 'Dark'],
                        ] as const
                      ).map(([mode, label]) => (
                        <button
                          key={mode}
                          type="button"
                          onClick={() => setThemeMode(mode)}
                          className={`px-2.5 py-1 rounded-[var(--dw-radius-sm)] text-[11px] font-semibold cursor-pointer ${
                            themeMode === mode
                              ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                              : 'text-[var(--dw-text-muted)]'
                          }`}
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </div>

                  <div className="divide-y divide-[var(--dw-divider)]">
                    <button
                      type="button"
                      onClick={() => setIsNotificationStatusModalOpen(true)}
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <Bell className="w-4 h-4 text-[var(--dw-primary)]" />
                        <span>Notifications &amp; reminders</span>
                      </span>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                    </button>

                    <button
                      type="button"
                      onClick={() => navigateToFinance('more')}
                      className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                    >
                      <span className="flex items-center gap-2.5 text-xs font-semibold">
                        <Wallet className="w-4 h-4 text-[var(--dw-primary)]" />
                        <span>Finance &amp; SMS settings</span>
                      </span>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                    </button>

                    <div className="pt-2">
                      <button
                        type="button"
                        onClick={() =>
                          setShowWebAboutDetails((prev) => !prev)
                        }
                        className="w-full min-h-[44px] py-2 px-2 flex items-center justify-between gap-2 text-left hover:bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-sm)] cursor-pointer"
                      >
                        <span className="flex items-center gap-2.5 text-xs font-semibold">
                          <Info className="w-4 h-4 text-[var(--dw-text-muted)]" />
                          <span>About Daywell &amp; setup</span>
                        </span>
                        {showWebAboutDetails ? (
                          <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        ) : (
                          <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                        )}
                      </button>

                      {showWebAboutDetails && (
                        <div className="mt-2 p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2.5">
                          <p className="text-[11px] text-[var(--dw-text-secondary)]">
                            Daywell Web Preview stores all records locally in your browser&apos;s
                            offline storage. Use Backup &amp; Restore to exchange snapshots with
                            Android.
                          </p>
                          <DaywellButton
                            label="Run Starter Setup"
                            size="compact"
                            variant="outlined"
                            onClick={() => setIsConfirmRerunSetupOpen(true)}
                          />
                        </div>
                      )}
                    </div>
                  </div>
                </DaywellCard>
              </div>
            </div>
          )}

          {/* 5. BACKUP & RESTORE */}
          {activeScreen === 'backup' && (
            <div className="space-y-4">
              <div className="flex items-center justify-between gap-2">
                <div>
                  <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                    Backup &amp; Restore
                  </h1>
                  <p className="dw-type-body-compact text-[var(--dw-text-muted)]">
                    Data stays offline in this browser. Export portable .daywell snapshots anytime.
                  </p>
                </div>
                <DaywellButton
                  label="Back to More"
                  size="compact"
                  variant="outlined"
                  onClick={() => navigateTo('more')}
                />
              </div>

              {backupFeedback && (
                <DaywellStatusBanner
                  tone={backupFeedback.tone}
                  message={backupFeedback.message}
                  onDismiss={() => setBackupFeedback(null)}
                />
              )}

              <DaywellCard padding="md" radius="lg" className="space-y-3">
                <div className="flex items-center gap-2">
                  <ShieldCheck className="w-4 h-4 text-[var(--dw-primary)]" />
                  <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                    Export Canonical Snapshot
                  </h2>
                </div>
                <p className="text-xs text-[var(--dw-text-secondary)]">
                  Downloads an unencrypted portable JSON snapshot compatible with Daywell Android
                  and Web Preview.
                </p>
                <DaywellButton
                  label="Export .daywell Backup"
                  variant="primary"
                  leadingIcon={<Download className="w-4 h-4" />}
                  onClick={handleExportDaywellJson}
                />
              </DaywellCard>

              <DaywellCard padding="md" radius="lg" className="space-y-3">
                <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                  Restore from Snapshot
                </h2>
                <p className="text-xs text-[var(--dw-text-secondary)]">
                  Inspect any .daywell or canonical JSON file before replacing current browser data.
                </p>

                <label className="inline-flex items-center gap-2 px-3 py-2 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] text-xs font-semibold cursor-pointer hover:border-[var(--dw-primary)]">
                  <Upload className="w-4 h-4" />
                  <span>Choose .daywell / JSON file</span>
                  <input
                    type="file"
                    accept=".daywell,.json,application/json"
                    className="hidden"
                    onChange={(e) => {
                      const file = e.target.files?.[0];
                      if (!file) return;
                      const reader = new FileReader();
                      reader.onload = () => {
                        const text = String(reader.result || '');
                        setBackupInputText(text);
                        handleInspectBackupPayload(text);
                      };
                      reader.readAsText(file);
                    }}
                  />
                </label>

                {backupPreview?.valid && backupPreview.summary && (
                  <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2">
                    <div className="text-xs font-bold text-[var(--dw-text-primary)]">
                      Snapshot Preview (schema v{backupPreview.summary.schemaVersion})
                    </div>
                    <div className="grid grid-cols-3 gap-2 text-[11px] text-[var(--dw-text-secondary)]">
                      <div>Tasks: {backupPreview.summary.counts.tasks}</div>
                      <div>Projects: {backupPreview.summary.counts.projects}</div>
                      <div>Notes: {backupPreview.summary.counts.notes}</div>
                      <div>Events: {backupPreview.summary.counts.calendarEvents}</div>
                      <div>Accounts: {backupPreview.summary.counts.accounts}</div>
                      <div>Entries: {backupPreview.summary.counts.entries}</div>
                    </div>
                    <DaywellButton
                      label="Restore Snapshot Now"
                      variant="destructive"
                      size="compact"
                      onClick={() => setIsConfirmRestoreOpen(true)}
                    />
                  </div>
                )}

                <button
                  type="button"
                  onClick={() => setShowTechnicalBackupDetails((prev) => !prev)}
                  className="text-xs font-semibold text-[var(--dw-primary)] inline-flex items-center gap-1 cursor-pointer"
                >
                  <span>Cross-device JSON exchange &amp; technical details</span>
                  {showTechnicalBackupDetails ? (
                    <ChevronDown className="w-3.5 h-3.5" />
                  ) : (
                    <ChevronRight className="w-3.5 h-3.5" />
                  )}
                </button>

                {showTechnicalBackupDetails && (
                  <div className="space-y-2">
                    <textarea
                      value={backupInputText}
                      onChange={(e) => setBackupInputText(e.target.value)}
                      rows={5}
                      placeholder="Paste canonical JSON snapshot here..."
                      className="w-full p-2.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] text-xs font-mono text-[var(--dw-text-primary)]"
                    />
                    <div className="flex items-center gap-2">
                      <DaywellButton
                        label="Inspect JSON"
                        size="compact"
                        variant="outlined"
                        onClick={() => handleInspectBackupPayload(backupInputText)}
                      />
                    </div>
                  </div>
                )}
              </DaywellCard>

              <DaywellCard padding="md" radius="lg" className="space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                    Cloud Sync &amp; Telegram Relay
                  </span>
                  <DaywellStatusBadge tone="warning" label="Deprecated Prototype" />
                </div>
                <DeprecatedPrototypeBanner areaName="Sync & Telegram Backup" />
              </DaywellCard>
            </div>
          )}

          {/* 6. DEPRECATED PROTOTYPE SCREENS (unreachable from menus; preserved safely) */}
          {(activeScreen === 'goals' ||
            activeScreen === 'relationships' ||
            activeScreen === 'priorities' ||
            activeScreen === 'tools' ||
            activeScreen === 'history') && (
            <div className="space-y-4">
              <div className="flex items-center justify-between gap-2">
                <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                  {DEPRECATED_PROTOTYPE_LABELS[activeScreen]}
                </h1>
                <DaywellStatusBadge tone="warning" label="Deprecated Prototype" />
              </div>
              <DeprecatedPrototypeBanner
                areaName={DEPRECATED_PROTOTYPE_LABELS[activeScreen]}
              />
              <DaywellButton
                label="Return to Today"
                variant="primary"
                onClick={() => navigateTo('today')}
              />
            </div>
          )}
        </main>
      </div>

      {/* Mobile 5-Destination Bottom Navigation Bar */}
      <nav
        aria-label="Mobile bottom navigation"
        className={`${
          isCompactPreview ? 'flex' : 'md:hidden flex'
        } sticky bottom-0 z-30 border-t border-[var(--dw-border)] bg-[var(--dw-elevated)] w-full`}
      >
        <div className="grid grid-cols-5 w-full max-w-[430px] mx-auto">
          {PRIMARY_NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            const isActive = activeScreen === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => navigateTo(item.id)}
                className={`min-h-[56px] py-1.5 flex flex-col items-center justify-center gap-0.5 text-[11px] font-semibold transition-colors cursor-pointer ${
                  isActive
                    ? 'text-[var(--dw-primary)]'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                <span
                  className={`px-3 py-0.5 rounded-[var(--dw-radius-full)] ${
                    isActive ? 'bg-[var(--dw-primary-container)]' : ''
                  }`}
                >
                  <Icon className="w-4 h-4" />
                </span>
                <span>{item.label}</span>
              </button>
            );
          })}
        </div>
      </nav>

      {/* Inline Today Finance Transaction Detail Modal */}
      <FinanceTransactionDetailModal
        isOpen={Boolean(inspectTodayEntryId)}
        entryId={inspectTodayEntryId}
        onClose={() => setInspectTodayEntryId(null)}
        accounts={hydratedLedger.accounts}
        entries={hydratedLedger.entries}
        postings={hydratedLedger.postings}
        categories={categories}
        parties={parties}
        debts={debts}
        allocations={allocations}
        commitments={commitments}
        commitmentSettlements={commitmentSettlements}
        smsDrafts={smsDrafts}
        simpleTransactions={simpleTransactions}
        onOpenComposer={(kind: ComposerKind, correctedFromEntryId, prefill) => {
          setInspectTodayEntryId(null);
          setFinanceComposerPrefill({
            nonce: Date.now(),
            kind,
            correctedFromEntryId,
            ...prefill,
          });
          navigateToFinance('overview');
        }}
        onVoidEntry={(entryId, reason) => {
          const res = voidJournalEntryFromCanonicalStorage(entryId, reason);
          reloadAllStores();
          return res;
        }}
        onRestoreEntry={(entryId) => {
          const res = unvoidJournalEntryFromCanonicalStorage(entryId);
          reloadAllStores();
          return res;
        }}
        onRefundExpense={(payload) => {
          const res = refundExpenseFromCanonicalStorage(payload);
          reloadAllStores();
          return res;
        }}
        onOpenSmsDrafts={() => {
          setInspectTodayEntryId(null);
          navigateToFinance('transactions', {
            openSmsDraftsNonce: Date.now(),
          });
        }}
        onOpenPeopleBalances={(focus) => {
          setInspectTodayEntryId(null);
          navigateToFinance('plan', { peopleFocus: focus });
        }}
        onAssignDebtParty={(debtId, partyId) => {
          const res = assignDebtPartyFromCanonicalStorage(debtId, partyId);
          reloadAllStores();
          return res;
        }}
        onCreateParty={(name) => {
          const created = createPartyFromCanonicalStorage(name);
          reloadAllStores();
          return created;
        }}
        onSettleDebt={(payload) => {
          const res = settleDebtFromCanonicalStorage(payload);
          reloadAllStores();
          return res;
        }}
        onUpdateDebtMetadata={(payload) => {
          const res = updateDebtMetadataFromCanonicalStorage(payload);
          reloadAllStores();
          return res;
        }}
        onRequestConfirm={(title, message, confirmLabel, tone, onConfirm) => {
          setTodayConfirmAction({
            title,
            message,
            confirmLabel,
            tone,
            onConfirm,
          });
        }}
      />

      {todayConfirmAction && (
        <DaywellConfirmationDialog
          isOpen
          title={todayConfirmAction.title}
          description={todayConfirmAction.message}
          confirmLabel={todayConfirmAction.confirmLabel}
          destructive={todayConfirmAction.tone === 'danger'}
          onCancel={() => setTodayConfirmAction(null)}
          onConfirm={() => {
            const action = todayConfirmAction.onConfirm;
            setTodayConfirmAction(null);
            action();
          }}
        />
      )}

      {/* Global Input-First Quick Capture Modal */}
      {isQuickCaptureOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Quick Capture"
          className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-4"
        >
          <div className="bg-[var(--dw-elevated)] border border-[var(--dw-border)] rounded-[var(--dw-radius-xl)] max-w-md w-full p-5 space-y-4 shadow-2xl">
            <div className="flex items-center justify-between gap-2">
              <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                Quick Capture
              </h2>
              <DaywellIconButton
                label="Close Quick Capture"
                icon={<X className="w-4 h-4" />}
                onClick={() => setIsQuickCaptureOpen(false)}
              />
            </div>

            {quickCaptureError && (
              <DaywellStatusBanner tone="error" message={quickCaptureError} />
            )}
            {quickCaptureFeedback && (
              <DaywellStatusBanner tone="success" message={quickCaptureFeedback} />
            )}

            <div className="space-y-1.5">
              <label
                htmlFor="quick-capture-input"
                className="text-xs font-semibold text-[var(--dw-text-secondary)]"
              >
                Thought, task, note, or ETB expense
              </label>
              <textarea
                id="quick-capture-input"
                autoFocus
                rows={3}
                value={quickCaptureText}
                onChange={(e) => setQuickCaptureText(e.target.value)}
                placeholder="Type anything to capture..."
                className="w-full p-3 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] text-sm text-[var(--dw-text-primary)] focus-visible:outline-2 focus-visible:outline-[var(--dw-primary)]"
              />
            </div>

            <div className="space-y-2">
              <div className="text-[11px] font-semibold text-[var(--dw-text-muted)]">
                Destination (optional)
              </div>
              <div className="flex flex-wrap gap-1.5">
                {(
                  [
                    ['general', 'Inbox'],
                    ['task', 'Task'],
                    ['note', 'Note'],
                    ['expense', 'Expense'],
                    ['reminder', 'Reminder'],
                  ] as const
                ).map(([cat, label]) => (
                  <button
                    key={cat}
                    type="button"
                    onClick={() => setQuickCaptureCategory(cat)}
                    className={`px-2.5 py-1 rounded-[var(--dw-radius-sm)] text-[11px] font-semibold border cursor-pointer ${
                      quickCaptureCategory === cat
                        ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border-[var(--dw-primary)]/40'
                        : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            </div>

            <div className="grid grid-cols-2 gap-2 pt-1">
              <DaywellButton
                label="Save to Inbox"
                variant={quickCaptureCategory === 'general' ? 'primary' : 'outlined'}
                size="compact"
                onClick={() => handleQuickCaptureSubmit('general')}
              />
              <DaywellButton
                label="Add Task"
                variant={quickCaptureCategory === 'task' ? 'primary' : 'outlined'}
                size="compact"
                onClick={() => handleQuickCaptureSubmit('task')}
              />
              <DaywellButton
                label="Save to Notes"
                variant={quickCaptureCategory === 'note' ? 'primary' : 'outlined'}
                size="compact"
                onClick={() => handleQuickCaptureSubmit('note')}
              />
              <DaywellButton
                label="Record Expense"
                variant={quickCaptureCategory === 'expense' ? 'primary' : 'outlined'}
                size="compact"
                onClick={() => handleQuickCaptureSubmit('expense')}
              />
              <DaywellButton
                label="Add Reminder"
                variant={quickCaptureCategory === 'reminder' ? 'primary' : 'outlined'}
                size="compact"
                className="col-span-2"
                onClick={() => handleQuickCaptureSubmit('reminder')}
              />
            </div>
          </div>
        </div>
      )}

      {/* Notifications & Reminders Modal */}
      {isNotificationStatusModalOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Notifications & reminders"
          className="fixed inset-0 z-50 bg-black/60 backdrop-blur-xs flex items-center justify-center p-4"
        >
          <div className="bg-[var(--dw-elevated)] border border-[var(--dw-border)] rounded-[var(--dw-radius-xl)] max-w-lg w-full max-h-[88vh] overflow-y-auto p-5 space-y-4 shadow-2xl">
            <div className="flex items-center justify-between gap-2">
              <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                Notifications &amp; reminders
              </h2>
              <DaywellIconButton
                label="Close notifications settings"
                icon={<X className="w-4 h-4" />}
                onClick={() => setIsNotificationStatusModalOpen(false)}
              />
            </div>

            <DaywellStatusBanner
              tone="warning"
              title="Unsupported in Web Preview"
              message={`Android notification delivery is unavailable in Web Preview. ${webNotificationSupport.capabilityNote}`}
              actionLabel={
                webNotificationSupport.supported &&
                webNotificationSupport.permission === 'default'
                  ? 'Enable Browser Alerts'
                  : undefined
              }
              onActionPressed={() => {
                void taskRemindersService.requestWebNotificationPermission().then(() => {
                  reloadAllStores();
                });
              }}
            />

            <div className="space-y-2">
              <div className="text-xs font-bold text-[var(--dw-text-primary)]">
                Synced Notification Categories
              </div>
              <div className="space-y-1.5">
                {NOTIFICATION_CATEGORY_METADATA.map((meta) => {
                  const key =
                    meta.id === 'tasks'
                      ? 'tasksEnabled'
                      : meta.id === 'calendar'
                      ? 'calendarEnabled'
                      : meta.id === 'finance'
                      ? 'financeEnabled'
                      : meta.id === 'sms_drafts'
                      ? 'smsDraftsEnabled'
                      : 'dailyRhythmEnabled';
                  const enabled = notificationPrefs[key];
                  return (
                    <label
                      key={meta.id}
                      className="flex items-center justify-between gap-3 p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] cursor-pointer"
                    >
                      <div className="min-w-0">
                        <div className="text-xs font-semibold text-[var(--dw-text-primary)]">
                          {meta.label}
                        </div>
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          {meta.description}
                        </div>
                      </div>
                      <input
                        type="checkbox"
                        checked={enabled}
                        onChange={(e) => {
                          const updated = notificationsService.savePreferences({
                            ...notificationPrefs,
                            [key]: e.target.checked,
                          });
                          setNotificationPrefs(updated);
                        }}
                      />
                    </label>
                  );
                })}
              </div>
            </div>

            <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-2.5">
              <label className="flex items-center justify-between gap-2 cursor-pointer">
                <span className="text-xs font-semibold text-[var(--dw-text-primary)]">
                  Quiet hours (Africa/Addis_Ababa)
                </span>
                <input
                  type="checkbox"
                  checked={notificationPrefs.quietHoursEnabled}
                  onChange={(e) => {
                    const updated = notificationsService.savePreferences({
                      ...notificationPrefs,
                      quietHoursEnabled: e.target.checked,
                    });
                    setNotificationPrefs(updated);
                  }}
                />
              </label>

              <div className="grid grid-cols-2 gap-2 text-xs">
                <label className="space-y-1">
                  <span className="text-[11px] text-[var(--dw-text-muted)]">
                    Start
                  </span>
                  <input
                    type="time"
                    value={notificationPrefs.quietHoursStart}
                    onChange={(e) => {
                      const updated = notificationsService.savePreferences({
                        ...notificationPrefs,
                        quietHoursStart: e.target.value,
                      });
                      setNotificationPrefs(updated);
                    }}
                    className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs"
                  />
                </label>
                <label className="space-y-1">
                  <span className="text-[11px] text-[var(--dw-text-muted)]">
                    End
                  </span>
                  <input
                    type="time"
                    value={notificationPrefs.quietHoursEnd}
                    onChange={(e) => {
                      const updated = notificationsService.savePreferences({
                        ...notificationPrefs,
                        quietHoursEnd: e.target.value,
                      });
                      setNotificationPrefs(updated);
                    }}
                    className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs"
                  />
                </label>
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <label className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-1">
                <span className="text-xs font-semibold text-[var(--dw-text-primary)] block">
                  Finance daily reminder (20:00 EAT default)
                </span>
                <span className="text-[11px] text-[var(--dw-text-muted)] block">
                  Synced preference; delivered on Android
                </span>
                <input
                  type="time"
                  value={notificationPrefs.financeReminderTime}
                  onChange={(e) => {
                    const updated = notificationsService.savePreferences({
                      ...notificationPrefs,
                      financeReminderTime: e.target.value,
                    });
                    setNotificationPrefs(updated);
                  }}
                  className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs"
                />
              </label>

              <label className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] space-y-1">
                <span className="text-xs font-semibold text-[var(--dw-text-primary)] block">
                  Daily Rhythm reminder
                </span>
                <span className="text-[11px] text-[var(--dw-text-muted)] block">
                  Synced preference; delivered on Android
                </span>
                <input
                  type="time"
                  value={notificationPrefs.dailyRhythmReminderTime}
                  onChange={(e) => {
                    const updated = notificationsService.savePreferences({
                      ...notificationPrefs,
                      dailyRhythmReminderTime: e.target.value,
                    });
                    setNotificationPrefs(updated);
                  }}
                  className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-xs"
                />
              </label>
            </div>

            <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] text-xs text-[var(--dw-text-secondary)] space-y-1">
              <div>Saved task reminders: {savedTaskRemindersCount}</div>
              <div>Saved calendar reminders: {savedCalendarRemindersCount}</div>
            </div>
          </div>
        </div>
      )}

      {/* Confirmation: Re-run Starter Setup */}
      <DaywellConfirmationDialog
        isOpen={isConfirmRerunSetupOpen}
        title="Run Starter Setup again?"
        description="This opens the initial setup wizard to update your profile or add starter accounts without deleting existing records."
        confirmLabel="Run Starter Setup"
        onCancel={() => setIsConfirmRerunSetupOpen(false)}
        onConfirm={() => {
          setIsConfirmRerunSetupOpen(false);
          setIsSetupWizardForcedOpen(true);
        }}
      />

      {/* Confirmation: Restore .daywell Backup */}
      <DaywellConfirmationDialog
        isOpen={isConfirmRestoreOpen}
        title="Replace local data with backup?"
        description="Restoring this snapshot overwrites current browser storage with the inspected backup data."
        confirmLabel="Restore Backup"
        destructive
        onCancel={() => setIsConfirmRestoreOpen(false)}
        onConfirm={handleConfirmBackupRestore}
      />
    </div>
  );
}
