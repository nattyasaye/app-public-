import React, { useState, useEffect, useMemo, useRef } from 'react';
import {
  Calendar,
  CheckCircle2,
  Layers,
  Plus,
  SlidersHorizontal,
  Trash2,
  Zap,
  Flag,
  Bell,
  Repeat2,
  HardDrive,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  Search,
  Check,
  Target,
  NotebookPen,
  Wallet,
  UsersRound,
  Calculator,
  SunMoon,
  Send,
  Info,
  ShieldCheck,
  Download,
  FolderOpen,
  CloudOff,
  RefreshCw,
  X,
  FileText,
  CalendarDays,
  Inbox as InboxIcon,
  Archive,
  ArrowLeft,
  Smartphone,
  Monitor,
  Eye,
  CheckSquare,
  Sparkles,
  Sun,
  Ban,
} from 'lucide-react';

import { CalendarDate, EthiopiaClock, LocalDateTime, SharedDateFormatter } from './domain/date';
import { formatBirr, formatCentsAsInput } from './domain/financialEngine';
import {
  parseQuickCaptureExpense,
  Account,
  CategoryBudget,
  Debt,
  FOUNDATION_DEFAULT_EXPENSE_CATEGORIES,
  FOUNDATION_DEFAULT_INCOME_CATEGORIES,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
} from './domain/doubleEntryFinance';
import {
  buildQuickCaptureExpenseEntryV7,
  calculateAvailableToSpendBreakdownV7,
  classifyAllJournalEntries,
  ensureSystemControlAccounts,
  formatCurrencyCents,
  hydrateLedgerFromSimpleTransactions,
  isActiveVerifiedEtbAccount,
  resolveActiveExpenseCategoryIdV7,
  SharedCommitment,
  SharedCommitmentSettlement,
  SharedRecurringRule,
  SharedSavingsGoal,
  TransactionCategory,
} from './domain/financeV7Engine';
import {
  ConfirmActionState,
  FinanceComposerPrefill,
  FinanceV7TabRequest,
} from './components/finance/financeV7Types';
import { DashboardRecentFinanceActivityList } from './components/finance/DashboardRecentFinanceActivityList';
import { FinanceTransactionDetailModal } from './components/finance/FinanceTransactionDetailModal';
import {
  assignDebtPartyFromCanonicalStorage,
  createPartyFromCanonicalStorage,
  refundExpenseFromCanonicalStorage,
  settleDebtFromCanonicalStorage,
  unvoidJournalEntryFromCanonicalStorage,
  updateDebtMetadataFromCanonicalStorage,
  voidJournalEntryFromCanonicalStorage,
} from './services/financeWebActions';
import { DaywellFinanceModule } from './components/DaywellFinanceModule';
import { DaywellCalendarModule, CalendarEvent } from './components/DaywellCalendarModule';
import { DaywellTasksModule, DaywellTask, DEFAULT_SAMPLE_TASKS } from './components/DaywellTasksModule';
import { DaywellNotesModule, DaywellNote } from './components/DaywellNotesModule';
import { ProjectsWorkspaceView, ProjectWorkspaceFilter } from './components/projects';
import { DashboardCalendarSection } from './components/calendar/DashboardCalendarSection';
import { DashboardRecentNotesSection } from './components/notes/DashboardRecentNotesSection';
import { FirstTimeSetupWizard, UserProfile } from './components/FirstTimeSetupWizard';
import { UnsavedChangesDialog } from './components/UnsavedChangesDialog';
import { FinanceSmsService } from './services/financeSmsService';
import { SharedStateBridge } from './services/sharedStateBridge';
import { calendarService } from './services/calendarService';
import { dailyPlanningService } from './services/dailyPlanningService';
import { dailyRhythmService } from './services/dailyRhythmService';
import { dailyRhythmWorkflowService } from './services/dailyRhythmWorkflowService';
import { inboxService } from './services/inboxService';
import { notesService } from './services/notesService';
import { projectsService } from './services/projectsService';
import { normalizeNoteTitle } from './domain/noteHelpers';
import { createQuickCaptureNoteRecord } from './domain/webNotesLifecycle';
import {
  createEmptyDailyRhythmDay,
  DailyRhythmDayRecord,
  evaluateDailyRhythmTimeline,
} from './domain/dailyRhythm';
import {
  taskRemindersService,
  WebNotificationSupportStatus,
  WebTaskReminderAlert,
} from './services/taskRemindersService';
import {
  countEnabledCategories,
  isCategoryEnabled,
  NOTIFICATION_CATEGORY_METADATA,
  NotificationPreferences,
  setCategoryEnabled,
} from './domain/notifications';
import { notificationsService } from './services/notificationsService';
import {
  getProcessedInboxItems,
  getUnprocessedInboxItems,
  INBOX_CATEGORY_LABELS,
} from './domain/inboxOperations';
import { syncTaskCompletionWithDailyPlanning } from './domain/dailyPlanningOperations';
import {
  isTaskCompleted,
  TaskDueDateFilter,
  TaskViewFilter,
} from './domain/taskOperations';
import {
  buildProjectsOverviewSummary,
  buildTaskOverviewSummary,
} from './domain/taskSummaries';
import {
  completeTaskWithRecurrence,
  formatRecurrenceSummary,
  resolveEffectiveRecurrenceConfig,
} from './domain/taskRecurrence';
import {
  SharedDailyPlanningEntry,
  SharedInboxItem,
  SHARED_DESIGN_TOKENS,
} from './domain/sharedFoundation';
import {
  buildDailyRhythmDashboardOverview,
  buildDailyRhythmTaskReviewSnapshot,
  DailyRhythmFaithStep,
  inspectDailyRhythmFinanceDay,
} from './domain/dailyRhythmWorkflows';
import {
  DailyFaithCheckInCard,
  DailyRhythmDashboardCard,
} from './components/daily-rhythm';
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

export type ScreenId =
  | 'today'
  | 'tasks'
  | 'calendar'
  | 'projects_workspace'
  | 'projects'
  | 'project_detail'
  | 'goals'
  | 'notes'
  | 'finance'
  | 'relationships'
  | 'priorities'
  | 'tools'
  | 'history'
  | 'more'
  | 'sync_backup';

export default function App() {
  // Single Source of Truth for Screen Navigation
  const [activeScreen, setActiveScreen] = useState<ScreenId>('today');
  const [screenHistory, setScreenHistory] = useState<ScreenId[]>(['today']);
  const [tasksSubTab, setTasksSubTab] = useState<'tasks' | 'projects'>('tasks');
  const [selectedProjectId, setSelectedProjectId] = useState<string | null>(null);
  const [projectsWorkspaceCreateTrigger, setProjectsWorkspaceCreateTrigger] = useState(0);

  // Theme State: 'system' | 'light' | 'dark'
  const [themeMode, setThemeMode] = useState<'system' | 'light' | 'dark'>('system');
  const [effectiveDark, setEffectiveDark] = useState<boolean>(false);

  // User Profile State (Safe Startup: default completed=true to reliably show Home screen)
  const [userProfile, setUserProfile] = useState<UserProfile>(() => {
    try {
      const saved = localStorage.getItem('daywell_user_profile');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (parsed && typeof parsed.name === 'string') {
          return parsed;
        }
      }
    } catch (e) {
      // ignore
    }
    return { name: 'Friend', completed: true };
  });
  const [isEditingProfileName, setIsEditingProfileName] = useState(false);
  const [profileNameInput, setProfileNameInput] = useState('');
  const [isSetupWizardOpen, setIsSetupWizardOpen] = useState(false);

  const handleSetupComplete = (profile: UserProfile, setupAccounts: Account[], setupBudgets: CategoryBudget[]) => {
    setUserProfile(profile);
    setIsSetupWizardOpen(false);
    try {
      localStorage.setItem('daywell_user_profile', JSON.stringify(profile));
      localStorage.setItem('daywell_accounts', JSON.stringify(setupAccounts));
      if (setupBudgets.length > 0) {
        localStorage.setItem('daywell_budgets', JSON.stringify(setupBudgets));
      }
    } catch (e) {
      console.error(e);
    }
  };

  // Quick Capture Modal State
  const [isQuickCaptureOpen, setIsQuickCaptureOpen] = useState(false);
  const [quickCaptureType, setQuickCaptureType] = useState<
    'general' | 'task' | 'idea' | 'note' | 'expense' | 'reminder'
  >('general');
  const [quickCaptureInput, setQuickCaptureInput] = useState('');
  const [quickCaptureExpenseAccount, setQuickCaptureExpenseAccount] = useState('CBE');
  const [quickCaptureToast, setQuickCaptureToast] = useState<string | null>(null);
  const [quickCaptureError, setQuickCaptureError] = useState<string | null>(null);
  const [showUnsavedQuickCapture, setShowUnsavedQuickCapture] = useState(false);
  const [isSubmittingQuickCapture, setIsSubmittingQuickCapture] = useState(false);
  const [showTodayFinanceDetails, setShowTodayFinanceDetails] = useState(false);
  const [todayInspectEntryId, setTodayInspectEntryId] = useState<string | null>(null);
  const [todayConfirmState, setTodayConfirmState] = useState<ConfirmActionState | null>(null);
  const financeRequestNonceRef = useRef(0);
  const [financeComposerPrefill, setFinanceComposerPrefill] =
    useState<FinanceComposerPrefill | null>(null);
  const [financeSyncTick, setFinanceSyncTick] = useState(0);
  const [requestedTasksFilter, setRequestedTasksFilter] = useState<{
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
  const [requestedNotesSection, setRequestedNotesSection] = useState<{
    section: 'all' | 'pinned' | 'favorites' | 'archived' | 'trash';
    nonce: number;
  } | null>(null);
  const [requestedProjectsFilter, setRequestedProjectsFilter] = useState<{
    filter: ProjectWorkspaceFilter;
    nonce: number;
  } | null>(null);
  const [requestedFinanceTab, setRequestedFinanceTab] = useState<{
    tab: FinanceV7TabRequest;
    showVoidedNonce?: number;
    openSmsDraftsNonce?: number;
    peopleFocus?: { partyId?: string; debtId?: string };
    nonce: number;
  } | null>(null);
  const [showWebAboutDetails, setShowWebAboutDetails] = useState(false);
  const [isConfirmRerunSetupOpen, setIsConfirmRerunSetupOpen] = useState(false);
  const [dueReminderAlerts, setDueReminderAlerts] = useState<WebTaskReminderAlert[]>([]);
  const [isNotificationStatusModalOpen, setIsNotificationStatusModalOpen] = useState(false);
  const [notificationSupportStatus, setNotificationSupportStatus] =
    useState<WebNotificationSupportStatus>(() =>
      taskRemindersService.getWebNotificationSupportStatus()
    );
  const [activeTaskReminderCount, setActiveTaskReminderCount] = useState<number>(() =>
    taskRemindersService.loadTaskReminders().filter((r) => r.isActive).length
  );
  const [notificationPreferences, setNotificationPreferences] =
    useState<NotificationPreferences>(() => notificationsService.loadPreferences());

  const handleUpdateNotificationPreferences = (
    updater: (prev: NotificationPreferences) => NotificationPreferences
  ) => {
    setNotificationPreferences((prev) =>
      notificationsService.savePreferences(updater(prev))
    );
  };

  const [backupBannerState, setBackupBannerState] = useState<{
    tone: 'info' | 'success' | 'warning' | 'error';
    title?: string;
    message: string;
  } | null>(null);
  const [lastBackupExportStamp, setLastBackupExportStamp] = useState<string | null>(null);
  const [showAllWebBackupCounts, setShowAllWebBackupCounts] = useState(false);
  const [showWebPasteBackup, setShowWebPasteBackup] = useState(false);
  const [pastedBackupJson, setPastedBackupJson] = useState('');
  const [isBackupProcessing, setIsBackupProcessing] = useState(false);
  const [showWebBackupTechnicalDetails, setShowWebBackupTechnicalDetails] = useState(false);
  const [pendingBackupRestore, setPendingBackupRestore] = useState<{
    sourceName: string;
    rawJson: string;
    summary: NonNullable<ReturnType<typeof SharedStateBridge.inspectSnapshotPreview>['summary']>;
  } | null>(null);

  const handleExportSharedFoundation = () => {
    setIsBackupProcessing(true);
    try {
      const json = SharedStateBridge.exportToAndroidJson();
      const dateStr = CalendarDate.today().toIsoString();
      const filename = `daywell_canonical_backup_${dateStr}.json`;
      const blob = new Blob([json], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = filename;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
      setLastBackupExportStamp(dateStr);
      setBackupBannerState({
        tone: 'success',
        title: 'Backup downloaded',
        message: `Saved ${filename} to your Downloads folder. You can store it safely or open it in Android Daywell.`,
      });
    } catch (error) {
      setBackupBannerState({
        tone: 'error',
        title: 'Backup export failed',
        message: error instanceof Error ? error.message : 'Unable to export backup JSON.',
      });
    } finally {
      setIsBackupProcessing(false);
    }
  };

  const inspectBackupCandidate = (rawContent: string, sourceName: string) => {
    const trimmed = rawContent.trim();
    if (!trimmed) {
      setBackupBannerState({
        tone: 'warning',
        title: 'Empty backup',
        message: 'Select a Daywell .json backup file or paste backup JSON before restoring.',
      });
      return;
    }
    const preview = SharedStateBridge.inspectSnapshotPreview(trimmed);
    if (!preview.valid || !preview.summary) {
      setPendingBackupRestore(null);
      setBackupBannerState({
        tone: 'error',
        title: 'Backup rejected — your current data is safe',
        message: preview.error || 'This file is not a compatible Daywell JSON backup.',
      });
      return;
    }
    setBackupBannerState(null);
    setPendingBackupRestore({
      sourceName,
      rawJson: trimmed,
      summary: preview.summary,
    });
  };

  const handleImportSharedFoundation = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setIsBackupProcessing(true);
    const reader = new FileReader();
    reader.onload = (event) => {
      setIsBackupProcessing(false);
      const content = event.target?.result as string;
      if (!content) {
        setBackupBannerState({
          tone: 'error',
          title: 'Could not read file',
          message: 'The selected file was empty. Existing browser data was not changed.',
        });
        return;
      }
      inspectBackupCandidate(content, file.name);
    };
    reader.onerror = () => {
      setIsBackupProcessing(false);
      setBackupBannerState({
        tone: 'error',
        title: 'Could not read file',
        message: 'Failed to read the selected file. Existing browser data was not changed.',
      });
    };
    reader.readAsText(file);
  };

  const handleConfirmPendingBackupRestore = () => {
    if (!pendingBackupRestore) return;
    setIsBackupProcessing(true);
    const res = SharedStateBridge.importFromAndroidJson(pendingBackupRestore.rawJson);
    setIsBackupProcessing(false);
    if (res.success && res.state) {
      setPendingBackupRestore(null);
      setPastedBackupJson('');
      setBackupBannerState({
        tone: 'success',
        title: 'Backup restored',
        message: 'Your browser workspace was updated cleanly. Refreshing views...',
      });
      setTimeout(() => {
        window.location.reload();
      }, 900);
    } else {
      setPendingBackupRestore(null);
      setBackupBannerState({
        tone: 'error',
        title: 'Restore rejected — your current data is safe',
        message: res.error || 'Validation failed while restoring this backup.',
      });
    }
  };

  // Filter & Search states
  const [taskFilter, setTaskFilter] = useState<'today' | 'inbox' | 'upcoming'>('today');
  const [goalFilter, setGoalFilter] = useState<'all' | 'short' | 'long'>('all');
  const [noteFilter, setNoteFilter] = useState<'recent' | 'inbox' | 'collections'>('recent');
  const [searchQuery, setSearchQuery] = useState('');

  // Viewport View: 'desktop' | 'mobile_frame' | 'side_by_side'
  const [viewMode, setViewMode] = useState<'desktop' | 'mobile_frame' | 'side_by_side'>(() => {
    if (
      typeof window !== 'undefined' &&
      window.innerWidth >= SHARED_DESIGN_TOKENS.breakpoints.expanded
    ) {
      return 'desktop';
    }
    return 'mobile_frame';
  });

  // Application Data State (Persistent Daywell Tasks with subtasks & deadlines)
  const [tasks, setTasks] = useState<DaywellTask[]>(() => {
    try {
      const saved = localStorage.getItem('daywell_tasks');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (Array.isArray(parsed) && parsed.length > 0) return parsed;
      }
    } catch (e) {
      // ignore
    }
    return [];
  });

  const [inboxItems, setInboxItems] = useState<SharedInboxItem[]>(() =>
    inboxService.loadInboxItems()
  );

  const [dailyPlanningEntries, setDailyPlanningEntries] = useState<
    SharedDailyPlanningEntry[]
  >(() => dailyPlanningService.loadDailyPlanningEntries());

  const [notes, setNotes] = useState<DaywellNote[]>(() =>
    notesService.loadNotes()
  );

  const [calendarEvents, setCalendarEvents] = useState<CalendarEvent[]>(() =>
    calendarService.loadEvents()
  );

  const [dailyRhythmDays, setDailyRhythmDays] = useState<DailyRhythmDayRecord[]>(
    () => dailyRhythmService.loadDays()
  );
  const [faithFeedback, setFaithFeedback] = useState<string | null>(null);
  const [faithError, setFaithError] = useState<string | null>(null);

  const handleUpdateInboxItems = (next: SharedInboxItem[]) => {
    const saved = inboxService.saveInboxItems(next);
    setInboxItems(saved);
  };

  const handleUpdateDailyPlanningEntries = (
    next: SharedDailyPlanningEntry[]
  ) => {
    const saved = dailyPlanningService.saveDailyPlanningEntries(next);
    setDailyPlanningEntries(saved);
  };

  const handleUpdateNotes = (
    updater: DaywellNote[] | ((prev: DaywellNote[]) => DaywellNote[])
  ) => {
    setNotes((prev) => {
      const nextRaw = typeof updater === 'function' ? updater(prev) : updater;
      return notesService.saveNotes(nextRaw, { emitSync: false });
    });
  };

  const unprocessedInboxItems = useMemo(
    () => getUnprocessedInboxItems(inboxItems),
    [inboxItems]
  );
  const processedInboxCount = useMemo(
    () => getProcessedInboxItems(inboxItems).length,
    [inboxItems]
  );

  // On initial mount, purge any legacy demonstration records while preserving user records
  useEffect(() => {
    try {
      SharedStateBridge.purgeKnownSeedData();
      setInboxItems(inboxService.loadInboxItems());
      setDailyPlanningEntries(dailyPlanningService.loadDailyPlanningEntries());
      setNotes(notesService.loadNotes());
      setCalendarEvents(calendarService.loadEvents());
    } catch (e) {
      console.warn('Seed purge error:', e);
    }
  }, []);

  useEffect(() => {
    try {
      localStorage.setItem('daywell_tasks', JSON.stringify(tasks));
    } catch (e) {
      console.error(e);
    }
    taskRemindersService.syncWebTaskNotifications({ tasks });
    setActiveTaskReminderCount(
      taskRemindersService.loadTaskReminders().filter((r) => r.isActive).length
    );
  }, [tasks, notificationPreferences]);

  useEffect(() => {
    taskRemindersService.setReminderDueListener((alert) => {
      setDueReminderAlerts((prev) =>
        prev.some(
          (item) =>
            item.reminderId === alert.reminderId &&
            item.triggerTimeUtc === alert.triggerTimeUtc
        )
          ? prev
          : [alert, ...prev]
      );
    });
    return () => {
      taskRemindersService.setReminderDueListener(undefined);
      taskRemindersService.cancelAllWebTaskNotifications();
    };
  }, []);

  useEffect(() => {
    const handleSync = (event: Event) => {
      const detail =
        event instanceof CustomEvent &&
        event.detail &&
        typeof event.detail === 'object'
          ? (event.detail as Record<string, unknown>)
          : null;
      const isDailyPlanningOnly =
        detail !== null &&
        'dailyPlanningEntries' in detail &&
        !('tasks' in detail);
      const isInboxOnly =
        detail !== null &&
        'inboxItems' in detail &&
        !('tasks' in detail);
      const isNotesOnly =
        detail !== null &&
        'notes' in detail &&
        !('tasks' in detail);
      const isDailyRhythmOnly =
        detail !== null &&
        'dailyRhythmDays' in detail &&
        !('tasks' in detail);
      const isCalendarOnly =
        detail !== null &&
        'calendarEvents' in detail &&
        !('tasks' in detail);

      if (
        !isDailyPlanningOnly &&
        !isInboxOnly &&
        !isNotesOnly &&
        !isDailyRhythmOnly &&
        !isCalendarOnly
      ) {
        try {
          const saved = localStorage.getItem('daywell_tasks');
          if (saved) {
            const parsed = JSON.parse(saved);
            if (Array.isArray(parsed)) {
              setTasks(parsed);
            }
          }
        } catch (e) {
          // ignore
        }
        setFinanceSyncTick((n) => n + 1);
      }
      if (!isDailyPlanningOnly && !isNotesOnly && !isDailyRhythmOnly && !isCalendarOnly) {
        setInboxItems(inboxService.loadInboxItems());
      }
      if (!isInboxOnly && !isNotesOnly && !isDailyRhythmOnly && !isCalendarOnly) {
        setDailyPlanningEntries(dailyPlanningService.loadDailyPlanningEntries());
      }
      if (!isDailyPlanningOnly && !isInboxOnly && !isDailyRhythmOnly && !isCalendarOnly) {
        setNotes(notesService.loadNotes());
      }
      if (!isDailyPlanningOnly && !isInboxOnly && !isNotesOnly && !isCalendarOnly) {
        setDailyRhythmDays(dailyRhythmService.loadDays());
      }
      if (!isDailyPlanningOnly && !isInboxOnly && !isNotesOnly && !isDailyRhythmOnly) {
        setCalendarEvents(calendarService.loadEvents());
      }
      setActiveTaskReminderCount(
        taskRemindersService.loadTaskReminders().filter((r) => r.isActive).length
      );
      taskRemindersService.syncWebTaskNotifications();
    };
    window.addEventListener(SharedStateBridge.SYNC_EVENT_NAME, handleSync);
    return () => window.removeEventListener(SharedStateBridge.SYNC_EVENT_NAME, handleSync);
  }, []);

  const todayFinanceSummary = useMemo(() => {
    FinanceSmsService.recoverPendingApproval();
    const readArr = <T,>(key: string): T[] => {
      try {
        const raw = localStorage.getItem(key);
        if (!raw) return [];
        const parsed = JSON.parse(raw);
        return Array.isArray(parsed) ? parsed : [];
      } catch {
        return [];
      }
    };
    const rawAccounts = readArr<Account>('daywell_accounts');
    const rawCategories = readArr<TransactionCategory>('daywell_categories');
    const categories =
      rawCategories.length > 0
        ? rawCategories
        : [...FOUNDATION_DEFAULT_EXPENSE_CATEGORIES, ...FOUNDATION_DEFAULT_INCOME_CATEGORIES];
    const rawTxs =
      readArr<SimpleTransaction>('daywell_finance_transactions').length > 0
        ? readArr<SimpleTransaction>('daywell_finance_transactions')
        : readArr<SimpleTransaction>('daywell_transactions');
    const rawEntries = readArr<JournalEntry>('daywell_journal_entries');
    const rawPostings = readArr<Posting>('daywell_postings');
    const parties = readArr<Party>('daywell_parties');
    const debts = readArr<Debt>('daywell_debts');
    const allocations = readArr<SettlementAllocation>('daywell_settlement_allocations');
    const commitments = readArr<SharedCommitment>('daywell_commitments');
    const commitmentSettlements = readArr<SharedCommitmentSettlement>(
      'daywell_commitment_settlements'
    );
    const hydrated = hydrateLedgerFromSimpleTransactions({
      accounts: rawAccounts,
      transactions: rawTxs,
      entries: rawEntries,
      postings: rawPostings,
    });
    const canonicalAccounts = ensureSystemControlAccounts(hydrated.accounts);
    const smsDrafts = FinanceSmsService.loadDrafts({
      accounts: canonicalAccounts,
      categories,
    });
    const horizon = localStorage.getItem('daywell_finance_planning_horizon') || undefined;
    const breakdown = calculateAvailableToSpendBreakdownV7({
      accounts: canonicalAccounts,
      postings: hydrated.postings,
      entries: hydrated.entries,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      recurringRules: readArr<SharedRecurringRule>('daywell_recurring_rules'),
      savingsGoals: readArr<SharedSavingsGoal>('daywell_savings_goals'),
      planningPeriodEndIso: horizon,
    });
    const classificationsByEntryId = classifyAllJournalEntries({
      accounts: canonicalAccounts,
      entries: hydrated.entries,
      postings: hydrated.postings,
      debts,
      allocations,
    });
    const postingsByEntry = new Map<string, Posting[]>();
    for (const p of hydrated.postings) {
      const list = postingsByEntry.get(p.entryId) || [];
      list.push(p);
      postingsByEntry.set(p.entryId, list);
    }
    const recentEntries = [...hydrated.entries]
      .filter((entry) => {
        const cls = classificationsByEntryId.get(entry.id);
        return cls?.status === 'eligible_etb';
      })
      .sort((a, b) =>
        a.occurrenceDate !== b.occurrenceDate
          ? b.occurrenceDate.localeCompare(a.occurrenceDate)
          : (b.createdAt || '').localeCompare(a.createdAt || '')
      )
      .slice(0, 3)
      .map((entry) => {
        const cls = classificationsByEntryId.get(entry.id);
        const list = postingsByEntry.get(entry.id) || [];
        const maxAmount = list.reduce((m, p) => Math.max(m, p.amountCents), 0);
        const formattedAmount = formatBirr(maxAmount);
        return { entry, cls, formattedAmount };
      });
    return {
      breakdown,
      recentEntries,
      accounts: canonicalAccounts,
      entries: hydrated.entries,
      postings: hydrated.postings,
      categories,
      parties,
      debts,
      allocations,
      commitments,
      commitmentSettlements,
      smsDrafts,
      simpleTransactions: rawTxs,
    };
  }, [financeSyncTick, activeScreen]);
  const todaySafeHarbor = todayFinanceSummary.breakdown;

  // System Dark Mode Effect
  useEffect(() => {
    const updateTheme = () => {
      let isDark = false;
      if (themeMode === 'system') {
        isDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
      } else {
        isDark = themeMode === 'dark';
      }
      setEffectiveDark(isDark);
      if (isDark) {
        document.documentElement.classList.add('dark');
      } else {
        document.documentElement.classList.remove('dark');
      }
    };

    updateTheme();
    const media = window.matchMedia('(prefers-color-scheme: dark)');
    media.addEventListener('change', updateTheme);
    return () => media.removeEventListener('change', updateTheme);
  }, [themeMode]);

  // Dual Date under Daywell Ethiopia UTC+3 convention
  const todayCal = useMemo(() => CalendarDate.today(), []);
  const dualDate = useMemo(() => SharedDateFormatter.formatDual(todayCal), [todayCal]);

  const taskOverview = useMemo(
    () =>
      buildTaskOverviewSummary({
        tasks,
        dailyPlanningEntries,
        todayIso: todayCal.toIsoString(),
      }),
    [tasks, dailyPlanningEntries, todayCal]
  );

  const dailyRhythmOverview = useMemo(() => {
    const timelineSummary = evaluateDailyRhythmTimeline(dailyRhythmDays, {
      today: todayCal,
    });
    const taskSnapshot = buildDailyRhythmTaskReviewSnapshot({
      tasks,
      dailyPlanningEntries,
      targetDateIso: todayCal.toIsoString(),
      today: todayCal,
    });
    const financeSummary = inspectDailyRhythmFinanceDay({
      entries: todayFinanceSummary.entries,
      targetDateIso: todayCal.toIsoString(),
      today: todayCal,
    });
    return buildDailyRhythmDashboardOverview({
      timelineSummary,
      taskSnapshot,
      financeSummary,
    });
  }, [dailyRhythmDays, tasks, dailyPlanningEntries, todayFinanceSummary.entries, todayCal]);

  const handleCompleteDailyFaithStep = (step: DailyRhythmFaithStep) => {
    const todayIso = todayCal.toIsoString();
    const res = dailyRhythmWorkflowService.updateFaith({
      dateIso: todayIso,
      bibleStudyDone: step === 'bibleStudy' ? true : undefined,
      prayerDone: step === 'prayer' ? true : undefined,
      todayIso,
    });
    setDailyRhythmDays(dailyRhythmService.loadDays());
    if (!res.applied && res.reason !== 'unchanged') {
      setFaithFeedback(null);
      setFaithError("Only today's Faith check-in can be updated.");
      return;
    }
    setFaithError(null);
    const msg =
      res.record.bibleStudyDone && res.record.prayerDone
        ? 'Faith check-in complete for today (2/2).'
        : step === 'bibleStudy'
        ? 'Bible study saved.'
        : 'Prayer saved.';
    setFaithFeedback(msg);
    setTimeout(() => setFaithFeedback((cur) => (cur === msg ? null : cur)), 3000);
  };

  const projectsOverview = useMemo(() => {
    const activeProjects = projectsService.listProjects({ includeArchived: false });
    const trackingSummaries = projectsService.getAllProjectSummaries({
      asOfDate: todayCal,
      includeArchived: false,
    });
    const milestones = projectsService.listAllMilestones();
    return buildProjectsOverviewSummary({
      projects: activeProjects,
      tasks,
      milestones,
      trackingSummaries,
      todayIso: todayCal.toIsoString(),
    });
  }, [tasks, financeSyncTick, activeScreen, todayCal]);

  const allProjects = useMemo(
    () => projectsService.listProjects({ includeArchived: true }),
    [financeSyncTick, activeScreen]
  );

  const activeProjectsCount = projectsOverview.totalProjectsCount;

  const prioritizedDashboardTasks = useMemo(() => {
    const todayIso = todayCal.toIsoString();
    const priorityRank: Record<string, number> = {
      urgent: 0,
      high: 1,
      medium: 2,
      low: 3,
    };
    const pending = tasks.filter(
      (t) => !t.isArchived && !isTaskCompleted(t) && t.status !== 'cancelled'
    );
    return pending.slice().sort((a, b) => {
      const aUrgentOrDue = Boolean(a.dueDate && a.dueDate <= todayIso);
      const bUrgentOrDue = Boolean(b.dueDate && b.dueDate <= todayIso);
      if (aUrgentOrDue !== bUrgentOrDue) return aUrgentOrDue ? -1 : 1;
      const rankA = priorityRank[a.priority] ?? 2;
      const rankB = priorityRank[b.priority] ?? 2;
      if (rankA !== rankB) return rankA - rankB;
      const dueA = a.dueDate ?? '2099-12-31';
      const dueB = b.dueDate ?? '2099-12-31';
      if (dueA !== dueB) return dueA.localeCompare(dueB);
      return a.title.localeCompare(b.title);
    });
  }, [tasks, todayCal]);

  // Navigate Screen Helper (Single Source of Truth)
  const navigateTo = (rawScreen: ScreenId) => {
    let screen = rawScreen;
    if (rawScreen === 'projects' || rawScreen === 'project_detail') {
      if (rawScreen === 'projects') {
        setSelectedProjectId(null);
      }
      screen = 'projects_workspace';
    }
    if (activeScreen === screen) return; // Prevent duplicate navigation stack entries!
    setActiveScreen(screen);
    setScreenHistory((prev) => {
      if (prev.length > 0 && prev[prev.length - 1] === screen) return prev;
      return [...prev, screen];
    });

    try {
      window.history.pushState({ screen }, '', `#${screen}`);
    } catch {
      // ignore
    }
  };

  const openTasksFromDashboard = (
    filter: TaskViewFilter,
    dueDateFilter: TaskDueDateFilter | '' = '',
    planDate?: string
  ) => {
    setTasksSubTab('tasks');
    setSelectedProjectId(null);
    setRequestedTasksFilter({
      filter,
      dueDateFilter,
      planDate,
      nonce: Date.now(),
    });
    navigateTo('tasks');
  };

  const openProjectsFromDashboard = (
    projectId: string | null = null,
    filter?: ProjectWorkspaceFilter
  ) => {
    setSelectedProjectId(projectId);
    if (filter) {
      setRequestedProjectsFilter({ filter, nonce: Date.now() });
    } else {
      setRequestedProjectsFilter({ filter: 'active', nonce: Date.now() });
    }
    navigateTo('projects_workspace');
  };

  const handleAttemptCloseQuickCapture = () => {
    if (quickCaptureInput.trim()) {
      setShowUnsavedQuickCapture(true);
    } else {
      setIsQuickCaptureOpen(false);
      setQuickCaptureType('general');
      setQuickCaptureError(null);
    }
  };

  useEffect(() => {
    if (activeScreen !== 'today') {
      setTodayInspectEntryId(null);
      setTodayConfirmState(null);
    }
  }, [activeScreen]);

  const handleBack = () => {
    // 1. If a Today Finance confirm/detail dialog or Quick Capture modal is open, close it first
    if (todayConfirmState) {
      setTodayConfirmState(null);
      return;
    }
    if (todayInspectEntryId) {
      setTodayInspectEntryId(null);
      return;
    }
    if (isQuickCaptureOpen) {
      handleAttemptCloseQuickCapture();
      return;
    }

    if (screenHistory.length > 1) {
      const newHist = [...screenHistory];
      newHist.pop();
      const prevScreen = newHist[newHist.length - 1];
      setScreenHistory(newHist);
      setActiveScreen(prevScreen);
    } else {
      setActiveScreen('today');
      setScreenHistory(['today']);
    }
  };

  const activeScreenRef = useRef(activeScreen);
  activeScreenRef.current = activeScreen;
  const todayConfirmOpenRef = useRef(Boolean(todayConfirmState));
  todayConfirmOpenRef.current = Boolean(todayConfirmState);
  const todayInspectOpenRef = useRef(Boolean(todayInspectEntryId));
  todayInspectOpenRef.current = Boolean(todayInspectEntryId);
  const isQuickCaptureOpenRef = useRef(isQuickCaptureOpen);
  isQuickCaptureOpenRef.current = isQuickCaptureOpen;
  const handleAttemptCloseQuickCaptureRef = useRef(handleAttemptCloseQuickCapture);
  handleAttemptCloseQuickCaptureRef.current = handleAttemptCloseQuickCapture;
  const handleBackRef = useRef(handleBack);
  handleBackRef.current = handleBack;

  // Hardware and browser popstate listener for Android back gesture & browser back button
  useEffect(() => {
    try {
      window.history.replaceState({ screen: 'today' }, '', '#today');
    } catch {
      // ignore
    }

    const onPopState = (e: PopStateEvent) => {
      if (todayConfirmOpenRef.current || todayInspectOpenRef.current) {
        if (todayConfirmOpenRef.current) {
          setTodayConfirmState(null);
        } else {
          setTodayInspectEntryId(null);
        }
        try {
          window.history.pushState(
            { screen: activeScreenRef.current },
            '',
            `#${activeScreenRef.current}`
          );
        } catch {
          // ignore
        }
        return;
      }

      // Intercept if Quick Capture modal is open
      if (isQuickCaptureOpenRef.current) {
        handleAttemptCloseQuickCaptureRef.current();
        try {
          window.history.pushState(
            { screen: activeScreenRef.current },
            '',
            `#${activeScreenRef.current}`
          );
        } catch {
          // ignore
        }
        return;
      }

      if (e.state && e.state.screen) {
        let target = e.state.screen as ScreenId;
        if (target === 'projects' || target === 'project_detail') {
          setSelectedProjectId(null);
          target = 'projects_workspace';
        }
        setActiveScreen(target);

        setScreenHistory((prev) => {
          if (prev.length > 1) {
            const copy = [...prev];
            copy.pop();
            return copy;
          }
          return ['today'];
        });
      } else {
        handleBackRef.current();
      }
    };

    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  // Toggle Task Completion (Recurrence-aware + reconciles reminders & DailyPlanningEntries)
  const toggleTask = (id: string) => {
    const prevTasks = tasks;
    const targetBefore = tasks.find((t) => t.id === id);
    const wasCompleted = targetBefore ? isTaskCompleted(targetBefore) : false;
    const nowUtc = EthiopiaClock.nowUtc();
    const result = completeTaskWithRecurrence(tasks, id, { nowUtc });
    if (!result.updatedTask) return;

    const nextCompleted = isTaskCompleted(result.updatedTask);
    const nextEntries = syncTaskCompletionWithDailyPlanning(
      result.tasks,
      dailyPlanningEntries,
      id,
      nextCompleted,
      { nowUtc }
    );
    if (result.generatedNextTask?.projectId) {
      projectsService.copyTaskSectionLink(
        result.generatedNextTask.projectId,
        id,
        result.generatedNextTask
      );
    }
    const reconciled = taskRemindersService.reconcileAndPersistForTasks({
      tasks: result.tasks,
      previousTasks: prevTasks,
      generatedFromTaskId: !wasCompleted ? id : undefined,
      generatedNextTask: result.generatedNextTask,
      persistTasks: true,
      emitSync: false,
      nowUtc,
    });
    try {
      localStorage.setItem('daywell_tasks', JSON.stringify(reconciled.tasks));
    } catch {
      // ignore storage quota errors; React state will still update
    }
    if (nextCompleted) {
      setDueReminderAlerts((prev) => prev.filter((a) => a.taskId !== id));
    }
    setTasks(reconciled.tasks);
    handleUpdateDailyPlanningEntries(nextEntries);
  };

  // Save Quick Capture (Tasks, Notes, Expenses, Calendar Reminders)
  const handleSaveQuickCapture = (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    const text = quickCaptureInput.trim();
    if (!text) {
      setQuickCaptureError('Please enter something to capture.');
      return;
    }

    if (isSubmittingQuickCapture) return;
    setIsSubmittingQuickCapture(true);
    setQuickCaptureError(null);

    if (quickCaptureType === 'expense') {
      const canonical = SharedStateBridge.loadCanonicalState();
      const built = buildQuickCaptureExpenseEntryV7({
        rawText: text,
        accountHint: quickCaptureExpenseAccount,
        accounts: (canonical.accounts || []) as Account[],
        categories: (canonical.categories || []) as TransactionCategory[],
      });

      if (!built.ok || !built.entry || !built.postings || !built.simpleTransaction || !built.targetAccount) {
        setIsSubmittingQuickCapture(false);
        setQuickCaptureError(
          built.error || 'Could not validate expense capture against active ETB accounts.'
        );
        return;
      }

      try {
        const prevEntries = (canonical.journalEntries || []) as JournalEntry[];
        const prevPostings = (canonical.postings || []) as Posting[];
        const nextEntries = [built.entry, ...prevEntries];
        const nextPostings = [...built.postings, ...prevPostings];
        SharedStateBridge.saveCanonicalState({
          ...canonical,
          isFinanceSetupCompleted: true,
          accounts: (built.accountsWithControls || canonical.accounts) as any,
          journalEntries: nextEntries,
          postings: nextPostings,
          transactions: [built.simpleTransaction as any, ...(canonical.transactions || [])],
        });
        dailyRhythmWorkflowService.notifyFinanceLedgerMutation({
          prevEntries,
          prevPostings,
          nextEntries,
          nextPostings,
        });
      } catch (err) {
        console.error(err);
      }

      setIsSubmittingQuickCapture(false);
      setIsQuickCaptureOpen(false);
      setQuickCaptureInput('');
      setQuickCaptureType('general');
      setQuickCaptureToast(
        `Recorded ${formatBirr(built.simpleTransaction.amountCents)}: "${built.simpleTransaction.description}" to ${built.targetAccount.name}`
      );
      setTimeout(() => setQuickCaptureToast(null), 3500);
      return;
    }

    if (quickCaptureType === 'note') {
      const firstNonEmptyLine =
        text
          .split(/\r?\n/)
          .map((line) => line.trim())
          .find((line) => line.length > 0) ?? 'Quick Note';
      const previewTitle = normalizeNoteTitle(firstNonEmptyLine, {
        fallbackTitle: 'Quick Note',
      });
      handleUpdateNotes((prev) => {
        const res = createQuickCaptureNoteRecord({
          existingNotes: prev,
          rawText: text,
        });
        return res.ok ? res.notes : prev;
      });
      setIsSubmittingQuickCapture(false);
      setIsQuickCaptureOpen(false);
      setQuickCaptureInput('');
      setQuickCaptureType('general');
      setQuickCaptureToast(
        `Saved note "${previewTitle.slice(0, 24)}${previewTitle.length > 24 ? '...' : ''}" to Notes`
      );
      setTimeout(() => setQuickCaptureToast(null), 3000);
      return;
    }

    if (quickCaptureType === 'reminder') {
      try {
        calendarService.createEvent(
          {
            title: text,
            date: CalendarDate.today().toIsoString(),
            isAllDay: true,
            category: 'personal',
            colorHex: SHARED_DESIGN_TOKENS.colors.semantic.info,
            hasReminder: true,
          },
          { source: 'quick_capture' }
        );
        setCalendarEvents(calendarService.loadEvents());
      } catch (err) {
        console.error(err);
      }
      setIsSubmittingQuickCapture(false);
      setIsQuickCaptureOpen(false);
      setQuickCaptureInput('');
      setQuickCaptureType('general');
      setQuickCaptureToast(`Scheduled reminder "${text.slice(0, 24)}..." on Calendar`);
      setTimeout(() => setQuickCaptureToast(null), 3000);
      return;
    }

    // Default ('general' | 'task' | 'idea'): Stage in Shared Inbox without auto-creating duplicate Task records
    const captureCategory =
      quickCaptureType === 'idea'
        ? 'idea'
        : quickCaptureType === 'task'
        ? 'task'
        : 'general';
    const captured = inboxService.captureQuickThought({
      rawText: text,
      category: captureCategory,
    });
    if (!captured.ok) {
      setIsSubmittingQuickCapture(false);
      setQuickCaptureError(captured.error);
      return;
    }
    if (captured.items) {
      setInboxItems(captured.items);
    }
    setIsSubmittingQuickCapture(false);
    setIsQuickCaptureOpen(false);
    setQuickCaptureInput('');
    setQuickCaptureType('general');
    setQuickCaptureToast(
      captureCategory === 'general'
        ? `Saved "${text.slice(0, 28)}..." to Inbox for triage`
        : `Saved "${text.slice(0, 28)}..." to Inbox — organize in Tasks`
    );
    setTimeout(() => setQuickCaptureToast(null), 3000);
  };

  if (isSetupWizardOpen) {
    return (
      <FirstTimeSetupWizard
        onComplete={handleSetupComplete}
        initialName={userProfile.name === 'Friend' ? '' : userProfile.name}
      />
    );
  }

  return (
    <div className="min-h-screen bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)] transition-colors duration-200 flex flex-col font-sans">
      {/* Top Workspace Command Bar */}
      <header className="bg-[var(--dw-card)]/90 backdrop-blur-md border-b border-[var(--dw-border)] px-4 py-3 shrink-0 sticky top-0 z-50">
        <div className="max-w-7xl mx-auto flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-8 h-8 rounded-[var(--dw-radius-sm)] bg-[var(--dw-primary-brand)] flex items-center justify-center text-white font-bold text-sm shadow-sm">
              D
            </div>
            <div>
              <div className="flex items-center gap-2">
                <span className="font-bold text-base tracking-tight text-[var(--dw-text-primary)]">Daywell</span>
                <DaywellStatusBadge
                  tone="success"
                  showIcon={false}
                  label="Canonical Design System"
                />
              </div>
              <p className="text-xs text-[var(--dw-text-muted)]">
                Web Preview · Ethiopian/Gregorian Dual Engine · 100% Offline Local Storage
              </p>
            </div>
          </div>

          {/* Quick Screen Jump Selector & Controls */}
          <div className="flex items-center flex-wrap gap-2">
            <div className="flex items-center gap-1.5 bg-[var(--dw-surface-subtle)] p-1 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)]">
              <span className="text-xs text-[var(--dw-text-muted)] pl-2">Screen:</span>
              <select
                value={
                  activeScreen === 'tasks' && tasksSubTab === 'projects'
                    ? 'projects_workspace'
                    : activeScreen
                }
                onChange={(e) => {
                  const next = e.target.value as ScreenId;
                  if (next === 'tasks') {
                    setTasksSubTab('tasks');
                    setSelectedProjectId(null);
                  } else if (next === 'projects_workspace') {
                    setSelectedProjectId(null);
                  }
                  navigateTo(next);
                }}
                aria-label="Screen"
                className="bg-transparent text-xs font-semibold py-1 px-2 rounded-[var(--dw-radius-sm)] text-[var(--dw-text-primary)] outline-none cursor-pointer"
              >
                <option value="today">01 · Today</option>
                <option value="tasks">02 · Tasks</option>
                <option value="calendar">03 · Calendar</option>
                <option value="notes">04 · Notes</option>
                <option value="finance">05 · Finance</option>
                <option value="projects_workspace">06 · Projects</option>
                <option value="more">07 · More & Settings</option>
                <option value="sync_backup">08 · Backup & Restore</option>
              </select>
            </div>

            {/* Theme Toggle */}
            <div className="flex items-center bg-[var(--dw-surface-subtle)] p-1 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)]">
              <button
                type="button"
                onClick={() => setThemeMode('light')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all cursor-pointer ${
                  themeMode === 'light'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                Light
              </button>
              <button
                type="button"
                onClick={() => setThemeMode('dark')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all cursor-pointer ${
                  themeMode === 'dark'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                Dark
              </button>
              <button
                type="button"
                onClick={() => setThemeMode('system')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all cursor-pointer ${
                  themeMode === 'system'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                Auto
              </button>
            </div>

            {/* View Mode Toggle */}
            <div className="flex items-center bg-[var(--dw-surface-subtle)] p-1 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)]">
              <button
                type="button"
                onClick={() => setViewMode('desktop')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all flex items-center gap-1 cursor-pointer ${
                  viewMode === 'desktop'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                <Monitor className="w-3.5 h-3.5" />
                Desktop
              </button>
              <button
                type="button"
                onClick={() => setViewMode('mobile_frame')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all flex items-center gap-1 cursor-pointer ${
                  viewMode === 'mobile_frame'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                <Smartphone className="w-3.5 h-3.5" />
                Phone
              </button>
              <button
                type="button"
                onClick={() => setViewMode('side_by_side')}
                className={`text-xs px-2.5 py-1 rounded-[var(--dw-radius-sm)] font-medium transition-all flex items-center gap-1 cursor-pointer ${
                  viewMode === 'side_by_side'
                    ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-sm'
                    : 'text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)]'
                }`}
              >
                <Eye className="w-3.5 h-3.5" />
                Design Match
              </button>
            </div>

            {/* APK & ZIP Downloads */}
            <a
              href="/personal_management_app_flutter.zip"
              download="personal_management_app_flutter.zip"
              className="text-xs bg-[var(--dw-primary-brand)] hover:opacity-90 text-white font-medium px-3 py-1.5 rounded-[var(--dw-radius-md)] transition-all shadow-sm flex items-center gap-1.5 shrink-0"
            >
              <Download className="w-3.5 h-3.5" />
              Flutter .ZIP
            </a>
          </div>
        </div>
      </header>

      {/* Main Preview Container */}
      <main
        className={`flex-1 flex overflow-auto ${
          viewMode === 'desktop'
            ? 'p-3 md:p-6 items-stretch justify-center'
            : 'p-4 md:p-8 items-center justify-center'
        }`}
      >
        <div
          className={`w-full ${
            viewMode === 'desktop'
              ? 'max-w-[1120px] mx-auto flex flex-col'
              : viewMode === 'side_by_side'
              ? 'max-w-6xl grid grid-cols-1 lg:grid-cols-2 gap-8 items-start'
              : 'max-w-md mx-auto'
          }`}
        >
          {/* Side-by-Side Reference PNG (if side-by-side mode is active) */}
          {viewMode === 'side_by_side' && (
            <div className="bg-[var(--dw-card)] rounded-[38px] p-4 shadow-xl border border-[var(--dw-border)] flex flex-col items-center">
              <div className="w-full flex items-center justify-between pb-3 px-2 border-b border-[var(--dw-divider)] mb-3">
                <span className="dw-type-label uppercase tracking-wider text-[var(--dw-text-muted)]">
                  Visual Screen Reference
                </span>
                <span className="text-xs font-semibold text-[var(--dw-primary)]">
                  {effectiveDark ? 'Dark Theme' : 'Light Theme'}
                </span>
              </div>
              <div className="w-full max-w-[375px] rounded-[32px] overflow-hidden shadow-inner border border-[var(--dw-border)] bg-[var(--dw-canvas)]">
                <img
                  src={
                    activeScreen === 'today'
                      ? effectiveDark
                        ? '/screens/today_dashboard___dark.png'
                        : '/screens/today_dashboard___light.png'
                      : activeScreen === 'projects_workspace' ||
                        (activeScreen === 'tasks' && tasksSubTab === 'projects')
                      ? effectiveDark
                        ? '/screens/projects___dark.png'
                        : '/screens/projects___light.png'
                      : activeScreen === 'tasks'
                      ? effectiveDark
                        ? '/screens/tasks___dark.png'
                        : '/screens/tasks___light.png'
                      : activeScreen === 'goals'
                      ? effectiveDark
                        ? '/screens/goals___dark.png'
                        : '/screens/goals___light.png'
                      : activeScreen === 'notes'
                      ? effectiveDark
                        ? '/screens/notes___knowledge___dark.png'
                        : '/screens/notes___knowledge___light.png'
                      : activeScreen === 'finance'
                      ? effectiveDark
                        ? '/screens/finance___dark.png'
                        : '/screens/finance___light.png'
                      : activeScreen === 'relationships'
                      ? effectiveDark
                        ? '/screens/relationships___dark.png'
                        : '/screens/relationships___light.png'
                      : activeScreen === 'priorities'
                      ? effectiveDark
                        ? '/screens/priorities___dark.png'
                        : '/screens/priorities___light.png'
                      : activeScreen === 'tools'
                      ? effectiveDark
                        ? '/screens/calculations___tools___dark.png'
                        : '/screens/calculations___tools___light.png'
                      : activeScreen === 'history'
                      ? effectiveDark
                        ? '/screens/history___progress___dark.png'
                        : '/screens/history___progress___light.png'
                      : activeScreen === 'sync_backup'
                      ? effectiveDark
                        ? '/screens/sync___backup_settings___dark.png'
                        : '/screens/sync___backup_settings___light.png'
                      : effectiveDark
                      ? '/screens/_all_areas___dark.png'
                      : '/screens/_all_areas___light.png'
                  }
                  alt="Daywell Screen Reference"
                  className="w-full h-auto object-cover"
                />
              </div>
            </div>
          )}

          {/* Interactive App Frame (Responsive Desktop Workspace vs Mobile Device Frame) */}
          <div
            className={
              viewMode === 'desktop'
                ? 'relative mx-auto w-full flex-1 min-h-[calc(100vh-8.5rem)] bg-[var(--dw-canvas)] rounded-[var(--dw-radius-xl)] shadow-xl border border-[var(--dw-border)] flex flex-col overflow-hidden text-[var(--dw-text-primary)] transition-colors duration-200'
                : 'relative mx-auto w-full max-w-[390px] h-[820px] bg-[var(--dw-canvas)] rounded-[48px] shadow-2xl border-[10px] border-[var(--dw-border)] flex flex-col overflow-hidden text-[var(--dw-text-primary)] transition-colors duration-200'
            }
          >
            {viewMode !== 'desktop' && (
              <>
                {/* Top Phone Speaker & Camera Notch */}
                <div className="absolute top-2 left-1/2 -translate-x-1/2 w-28 h-4 bg-[var(--dw-border)] rounded-[var(--dw-radius-full)] z-40 pointer-events-none" />

                {/* Mobile System Status Bar (9:05, Wi-Fi, Cellular, Battery) */}
                <div className="pt-3 px-7 pb-1 flex items-center justify-between text-xs font-semibold text-[var(--dw-text-secondary)] select-none z-30 shrink-0">
                  <span>9:05</span>
                  <div className="flex items-center gap-1.5 text-[var(--dw-text-secondary)]">
                    <span className="text-[10px]">5G</span>
                    <div className="w-4 h-2.5 border border-current rounded-sm relative p-0.5">
                      <div className="h-full bg-current rounded-xs w-3/4" />
                    </div>
                  </div>
                </div>
              </>
            )}

            {/* Responsive Shell Body Container */}
            <div className="flex-1 min-h-0 flex">
              {/* Wide Desktop Left Navigation Rail */}
              {viewMode === 'desktop' && (
                <aside
                  aria-label="Workspace Navigation Rail"
                  className="hidden md:flex w-56 shrink-0 flex-col justify-between border-r border-[var(--dw-border)] bg-[var(--dw-card)] p-3 select-none"
                >
                  <div className="space-y-4">
                    <DaywellButton
                      label="Quick Capture"
                      variant="primary"
                      fullWidth
                      leadingIcon={<Zap className="w-4 h-4" />}
                      onClick={() => setIsQuickCaptureOpen(true)}
                    />

                    <nav aria-label="Primary Navigation" className="space-y-1">
                      {[
                        { id: 'today' as ScreenId, aria: 'Today Dashboard', label: 'Today', icon: Calendar },
                        { id: 'tasks' as ScreenId, aria: 'Tasks', label: 'Tasks', icon: CheckCircle2 },
                        { id: 'calendar' as ScreenId, aria: 'Calendar', label: 'Calendar', icon: CalendarDays },
                        { id: 'notes' as ScreenId, aria: 'Notes & Knowledge', label: 'Notes', icon: NotebookPen },
                        { id: 'finance' as ScreenId, aria: 'Finance Ledger', label: 'Finance', icon: Wallet },
                      ].map((tab) => {
                        const IconComp = tab.icon;
                        const isSelected = activeScreen === tab.id;
                        return (
                          <button
                            key={tab.id}
                            type="button"
                            onClick={() => {
                              if (tab.id === 'tasks' && activeScreen === 'tasks' && selectedProjectId) {
                                setSelectedProjectId(null);
                              } else {
                                navigateTo(tab.id);
                              }
                            }}
                            aria-label={tab.aria}
                            aria-current={isSelected ? 'page' : undefined}
                            className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center gap-3 text-xs font-semibold transition-colors cursor-pointer ${
                              isSelected
                                ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] font-bold'
                                : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)] hover:text-[var(--dw-text-primary)]'
                            }`}
                          >
                            <IconComp className="w-4 h-4 shrink-0" />
                            <span>{tab.label}</span>
                          </button>
                        );
                      })}
                    </nav>

                    <div className="pt-3 border-t border-[var(--dw-divider)] space-y-1">
                      <div className="px-3 text-[10px] font-bold uppercase tracking-wider text-[var(--dw-text-muted)]">
                        Workspace
                      </div>
                      <button
                        type="button"
                        onClick={() => openProjectsFromDashboard(null)}
                        aria-label="Projects Workspace"
                        aria-current={activeScreen === 'projects_workspace' ? 'page' : undefined}
                        className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center justify-between gap-2 text-xs font-semibold transition-colors cursor-pointer ${
                          activeScreen === 'projects_workspace'
                            ? 'bg-[var(--dw-secondary-container)] text-[var(--dw-on-secondary-container)] font-bold'
                            : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)] hover:text-[var(--dw-text-primary)]'
                        }`}
                      >
                        <span className="flex items-center gap-3">
                          <Layers className="w-4 h-4 shrink-0" />
                          <span>Projects</span>
                        </span>
                        {activeProjectsCount > 0 && (
                          <span className="text-[10px] font-bold text-[var(--dw-text-muted)] dw-type-numeric-body">
                            {activeProjectsCount}
                          </span>
                        )}
                      </button>
                    </div>
                  </div>

                  <div className="pt-3 border-t border-[var(--dw-divider)]">
                    <button
                      type="button"
                      onClick={() => navigateTo('more')}
                      aria-label="More and Settings"
                      aria-current={
                        activeScreen === 'more' || activeScreen === 'sync_backup'
                          ? 'page'
                          : undefined
                      }
                      className={`w-full min-h-[44px] px-3 py-2 rounded-[var(--dw-radius-md)] flex items-center gap-3 text-xs font-semibold transition-colors cursor-pointer ${
                        activeScreen === 'more' || activeScreen === 'sync_backup'
                          ? 'bg-[var(--dw-secondary-container)] text-[var(--dw-on-secondary-container)] font-bold'
                          : 'text-[var(--dw-text-secondary)] hover:bg-[var(--dw-surface-subtle)] hover:text-[var(--dw-text-primary)]'
                      }`}
                    >
                      <SlidersHorizontal className="w-4 h-4 shrink-0" />
                      <span>More &amp; Settings</span>
                    </button>
                  </div>
                </aside>
              )}

              {/* Content Column (Compact Shell Actions + Scrollable Viewport + 5-Tab Bottom Bar) */}
              <div className="flex-1 min-w-0 flex flex-col relative overflow-hidden">
                {/* Compact Shell Bar: Global Quick Capture, Projects Workspace & More & Settings */}
                <div
                  className={`${
                    viewMode === 'desktop' ? 'md:hidden ' : ''
                  }px-4 py-2 border-b border-[var(--dw-divider)] bg-[var(--dw-card)]/90 flex items-center justify-between gap-2 shrink-0`}
                >
                  <button
                    type="button"
                    onClick={() => openProjectsFromDashboard(null)}
                    aria-label="Open Projects Workspace"
                    className={`min-h-[36px] px-2.5 py-1 rounded-[var(--dw-radius-md)] flex items-center gap-1.5 text-xs font-semibold border transition-colors cursor-pointer ${
                      activeScreen === 'projects_workspace'
                        ? 'bg-[var(--dw-secondary-container)] text-[var(--dw-on-secondary-container)] border-[var(--dw-primary)]/30'
                        : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)] hover:text-[var(--dw-text-primary)]'
                    }`}
                  >
                    <Layers className="w-3.5 h-3.5" />
                    <span>Projects</span>
                  </button>

                  <div className="flex items-center gap-1.5">
                    <DaywellButton
                      label="Capture"
                      variant="tonal"
                      size="compact"
                      leadingIcon={<Zap className="w-3.5 h-3.5" />}
                      onClick={() => setIsQuickCaptureOpen(true)}
                    />
                    <DaywellIconButton
                      label="More and Settings"
                      size="compact"
                      tone={
                        activeScreen === 'more' || activeScreen === 'sync_backup'
                          ? 'primary'
                          : 'muted'
                      }
                      onClick={() => navigateTo('more')}
                      icon={<SlidersHorizontal className="w-4 h-4" />}
                    />
                  </div>
                </div>

                {/* Active Screen Scrollable Body Area */}
                <div
                  className={`flex-1 overflow-y-auto ${
                    viewMode === 'desktop' ? 'pb-24 md:pb-8 px-5 md:px-8 pt-5' : 'pb-24 px-5 pt-2'
                  }`}
                >
              {/* SCREEN 01: TODAY DASHBOARD */}
              {activeScreen === 'today' && (
                <div className="space-y-4">
                  {/* Header: Calm Date Context without Duplicate Shell Buttons */}
                  <div className="flex items-end justify-between gap-3 pt-1">
                    <div>
                      <div className="dw-type-caption font-bold tracking-wider text-[var(--dw-text-muted)] uppercase">
                        {`${todayCal.englishWeekdayName}, ${todayCal.gregorianShortMonthName} ${todayCal.day}, ${todayCal.year}`}
                      </div>
                      <div className="text-xs font-semibold text-[var(--dw-primary)]">
                        {dualDate.split('(')[0].trim()} ዓ.ም.
                      </div>
                      <h1 className="dw-type-display text-[var(--dw-text-primary)] mt-0.5">
                        Today
                      </h1>
                    </div>
                    {userProfile.name && userProfile.name !== 'Friend' && (
                      <span className="text-xs font-medium text-[var(--dw-text-muted)] pb-1">
                        {userProfile.name}
                      </span>
                    )}
                  </div>

                  {/* Central Daily Rhythm Check-In */}
                  <DailyRhythmDashboardCard
                    overview={dailyRhythmOverview}
                    errorMessage={faithError}
                    onCompleteFaithStep={handleCompleteDailyFaithStep}
                    onOpenFaith={() => navigateTo('more')}
                    onOpenTasksReview={() => openTasksFromDashboard('active', 'today')}
                    onOpenFinanceReview={() => {
                      setRequestedFinanceTab({ tab: 'transactions', nonce: Date.now() });
                      navigateTo('finance');
                    }}
                    onOpenCalendarHistory={() => {
                      setRequestedCalendarFocus({
                        dateStr: todayCal.toIsoString(),
                        nonce: Date.now(),
                      });
                      navigateTo('calendar');
                    }}
                  />

                  <div
                    className={
                      viewMode === 'desktop'
                        ? 'grid grid-cols-1 lg:grid-cols-12 gap-4 items-start'
                        : 'space-y-4'
                    }
                  >
                    {/* Primary Operational Column: Tasks, Schedule & Inbox Triage */}
                    <div
                      className={
                        viewMode === 'desktop'
                          ? 'lg:col-span-7 space-y-4 lg:order-1 order-1'
                          : 'space-y-4'
                      }
                    >
                      {/* Live Task Overview, My Day Summary & Up Next */}
                      <div className="space-y-2.5">
                        <DaywellSectionHeader
                          title="Tasks Overview"
                          count={taskOverview.remainingCount > 0 ? taskOverview.remainingCount : undefined}
                          actionLabel="Open Tasks"
                          onActionPressed={() => openTasksFromDashboard('active')}
                        />

                        <DaywellCard padding="md" radius="lg" className="space-y-3">
                          <div className="flex items-center justify-between gap-2 text-xs">
                            <span className="font-semibold text-[var(--dw-text-secondary)]">
                              Task completion
                            </span>
                            <span className="font-bold text-[var(--dw-text-primary)] dw-type-numeric-body">
                              {taskOverview.completedCount} / {taskOverview.totalActiveAndCompleted} done
                            </span>
                          </div>
                          <DaywellProgressBar
                            value={taskOverview.completionPercentage}
                            label="Overall task completion"
                          />

                          {/* Compact Attention Counts */}
                          <div className="flex flex-wrap gap-1.5">
                            {[
                              {
                                key: 'overdue',
                                label: 'Overdue',
                                count: taskOverview.overdueCount,
                                toneClass:
                                  taskOverview.overdueCount > 0
                                    ? 'bg-[var(--dw-error-container)] text-[var(--dw-on-error-container)] border-[var(--dw-error)]/30 font-bold'
                                    : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]',
                                onClick: () => openTasksFromDashboard('overdue'),
                              },
                              {
                                key: 'due_today',
                                label: 'Due Today',
                                count: taskOverview.dueTodayCount,
                                toneClass:
                                  taskOverview.dueTodayCount > 0
                                    ? 'bg-[var(--dw-warning-container)] text-[var(--dw-on-warning-container)] border-[var(--dw-warning)]/30 font-bold'
                                    : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]',
                                onClick: () => openTasksFromDashboard('active', 'today'),
                              },
                              {
                                key: 'upcoming',
                                label: 'Upcoming',
                                count: taskOverview.upcomingCount,
                                toneClass:
                                  'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]',
                                onClick: () => openTasksFromDashboard('upcoming'),
                              },
                              {
                                key: 'completed',
                                label: 'Completed',
                                count: taskOverview.completedCount,
                                toneClass:
                                  'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border-[var(--dw-border)]',
                                onClick: () => openTasksFromDashboard('completed'),
                              },
                              {
                                key: 'remaining',
                                label: 'Remaining',
                                count: taskOverview.remainingCount,
                                toneClass:
                                  'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-primary)] border-[var(--dw-border)]',
                                onClick: () => openTasksFromDashboard('active'),
                              },
                            ].map((item) => (
                              <button
                                key={item.key}
                                type="button"
                                onClick={item.onClick}
                                className={`inline-flex items-center gap-1.5 rounded-[var(--dw-radius-md)] border px-2.5 py-1.5 text-[11px] transition-opacity hover:opacity-90 cursor-pointer ${item.toneClass}`}
                              >
                                <span className="dw-type-numeric-body font-extrabold">
                                  {item.count}
                                </span>
                                <span className="font-semibold">{item.label}</span>
                              </button>
                            ))}
                          </div>

                          {/* Today's Planned Tasks (My Day) — Distinct from Daily Rhythm */}
                          <div
                            role="button"
                            tabIndex={0}
                            onClick={() =>
                              openTasksFromDashboard('my_day', '', taskOverview.todayPlan.planDateIso)
                            }
                            onKeyDown={(e) => {
                              if (e.key === 'Enter' || e.key === ' ') {
                                e.preventDefault();
                                openTasksFromDashboard('my_day', '', taskOverview.todayPlan.planDateIso);
                              }
                            }}
                            className="p-2.5 rounded-[var(--dw-radius-md)] bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] hover:border-[var(--dw-primary)] transition-colors cursor-pointer space-y-1.5"
                          >
                            <div className="flex items-center justify-between gap-2">
                              <div className="flex items-center gap-1.5 min-w-0">
                                <Sun className="w-3.5 h-3.5 text-[var(--dw-warning)] shrink-0" />
                                <span className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                                  Today&apos;s Plan (My Day)
                                </span>
                              </div>
                              <span className="text-[11px] font-semibold text-[var(--dw-primary)] shrink-0">
                                Open My Day
                              </span>
                            </div>
                            {taskOverview.todayPlan.totalPlannedCount === 0 ? (
                              <p className="text-[11px] text-[var(--dw-text-muted)]">
                                No tasks planned for today yet. Choose intentions in My Day.
                              </p>
                            ) : (
                              <>
                                <div className="flex items-center justify-between gap-2 text-[11px] text-[var(--dw-text-secondary)] dw-type-numeric-body">
                                  <span>
                                    {taskOverview.todayPlan.completedCount} completed ·{' '}
                                    {taskOverview.todayPlan.remainingCount} remaining
                                  </span>
                                  <span className="font-bold text-[var(--dw-text-primary)]">
                                    {taskOverview.todayPlan.progressPercentage}%
                                  </span>
                                </div>
                                <DaywellProgressBar
                                  value={taskOverview.todayPlan.progressPercentage}
                                  label="Today's planned tasks progress"
                                />
                              </>
                            )}
                          </div>

                          {/* Compact Pending Priorities */}
                          {taskOverview.totalActiveAndCompleted === 0 ? (
                            taskOverview.archivedCount > 0 ? (
                              <div className="flex items-center justify-between gap-2 text-xs text-[var(--dw-text-muted)] py-1">
                                <span>
                                  All recorded tasks are archived.
                                </span>
                                <DaywellButton
                                  label="View Archived"
                                  variant="text"
                                  size="compact"
                                  onClick={() => openTasksFromDashboard('archived')}
                                />
                              </div>
                            ) : (
                              <p className="text-xs text-[var(--dw-text-muted)] text-center py-1">
                                No active tasks yet. Add one via Quick Capture or To-Do.
                              </p>
                            )
                          ) : prioritizedDashboardTasks.length === 0 ? (
                            <p className="text-xs font-semibold text-[var(--dw-primary)] py-1">
                              All active tasks are completed.
                            </p>
                          ) : (
                            <div className="space-y-1.5 pt-1 border-t border-[var(--dw-divider)]">
                              <div className="flex items-center justify-between text-[11px] text-[var(--dw-text-muted)]">
                                <span className="font-semibold uppercase tracking-wider">
                                  Up Next
                                </span>
                                <span>{prioritizedDashboardTasks.length} remaining</span>
                              </div>
                              {prioritizedDashboardTasks.slice(0, 3).map((item) => {
                                const isOverdue = Boolean(
                                  item.dueDate && item.dueDate < taskOverview.todayIso
                                );
                                return (
                                  <div
                                    key={item.id}
                                    className="flex items-start gap-2.5 py-1.5"
                                  >
                                    <button
                                      type="button"
                                      aria-label={`Toggle ${item.title}`}
                                      onClick={() => toggleTask(item.id)}
                                      className={`w-4 h-4 rounded-[4px] border mt-0.5 flex items-center justify-center shrink-0 cursor-pointer transition-colors ${
                                        isTaskCompleted(item)
                                          ? 'bg-[var(--dw-primary-brand)] border-[var(--dw-primary-brand)] text-white'
                                          : 'border-[var(--dw-border)] bg-transparent hover:border-[var(--dw-primary)]'
                                      }`}
                                    >
                                      {isTaskCompleted(item) && <Check className="w-3 h-3 stroke-[3]" />}
                                    </button>
                                    <div
                                      role="button"
                                      tabIndex={0}
                                      onClick={() => {
                                        setTasksSubTab('tasks');
                                        setRequestedTaskFocus({
                                          taskId: item.id,
                                          openMode: 'details',
                                          nonce: Date.now(),
                                        });
                                        navigateTo('tasks');
                                      }}
                                      onKeyDown={(e) => {
                                        if (e.key === 'Enter' || e.key === ' ') {
                                          e.preventDefault();
                                          setTasksSubTab('tasks');
                                          setRequestedTaskFocus({
                                            taskId: item.id,
                                            openMode: 'details',
                                            nonce: Date.now(),
                                          });
                                          navigateTo('tasks');
                                        }
                                      }}
                                      className="flex-1 min-w-0 cursor-pointer hover:opacity-85"
                                    >
                                      <p className="text-xs font-semibold text-[var(--dw-text-primary)] truncate">
                                        {item.title}
                                      </p>
                                      <div className="flex flex-wrap items-center gap-1.5 text-[11px] text-[var(--dw-text-muted)] mt-0.5">
                                        {(item.priority === 'urgent' || item.priority === 'high') && (
                                          <Flag className="w-3 h-3 text-[var(--dw-warning)]" />
                                        )}
                                        {item.dueDate && (
                                          <span className={isOverdue ? 'text-[var(--dw-error)] font-semibold' : ''}>
                                            {isOverdue ? 'Overdue' : 'Due'} {item.dueDate}
                                          </span>
                                        )}
                                        {!item.dueDate && (
                                          <span>{item.category || item.projectName || 'Personal'}</span>
                                        )}
                                        {(() => {
                                          const rec = resolveEffectiveRecurrenceConfig(item);
                                          if (!rec) return null;
                                          return (
                                            <span className="inline-flex items-center gap-0.5 text-[var(--dw-text-secondary)]">
                                              <Repeat2 className="w-3 h-3 text-[var(--dw-primary)]" />
                                              {formatRecurrenceSummary(rec)}
                                            </span>
                                          );
                                        })()}
                                      </div>
                                    </div>
                                    {item.hasReminder && (
                                      <Bell className="w-3.5 h-3.5 text-[var(--dw-text-muted)] mt-0.5 shrink-0" />
                                    )}
                                  </div>
                                );
                              })}
                              {prioritizedDashboardTasks.length > 3 && (
                                <DaywellButton
                                  label={`+ ${prioritizedDashboardTasks.length - 3} more remaining tasks`}
                                  variant="text"
                                  size="compact"
                                  onClick={() => openTasksFromDashboard('active')}
                                />
                              )}
                            </div>
                          )}
                        </DaywellCard>
                      </div>

                      {/* Shared Today's Schedule Calendar Section (Live Store) */}
                      <DashboardCalendarSection
                        events={calendarEvents}
                        onOpenCalendar={() => {
                          setRequestedCalendarFocus({
                            dateStr: CalendarDate.today().toIsoString(),
                            nonce: Date.now(),
                          });
                          navigateTo('calendar');
                        }}
                        onOpenEvent={(ev) => {
                          setRequestedCalendarFocus({
                            dateStr: CalendarDate.today().toIsoString(),
                            eventId: ev.id,
                            nonce: Date.now(),
                          });
                          navigateTo('calendar');
                        }}
                      />

                      {/* Shared Quick Capture Inbox Section (Live Store) */}
                      <div className="space-y-2">
                        <DaywellSectionHeader
                          title="Inbox Captures"
                          count={unprocessedInboxItems.length > 0 ? unprocessedInboxItems.length : undefined}
                          actionLabel="Review Inbox"
                          onActionPressed={() => {
                            setRequestedTasksFilter({ filter: 'inbox', nonce: Date.now() });
                            setTasksSubTab('tasks');
                            navigateTo('tasks');
                          }}
                        />
                        <DaywellCard padding="compact" className="space-y-2">
                          <div className="flex items-center justify-between gap-2 text-[11px] text-[var(--dw-text-secondary)]">
                            <span>
                              {unprocessedInboxItems.length === 0
                                ? `Inbox is clear · ${processedInboxCount} processed`
                                : `${unprocessedInboxItems.length} waiting for triage · ${processedInboxCount} processed`}
                            </span>
                            <DaywellButton
                              label="Quick capture"
                              variant="text"
                              size="compact"
                              onClick={() => setIsQuickCaptureOpen(true)}
                            />
                          </div>
                          {unprocessedInboxItems.length > 0 && (
                            <div className="space-y-1.5 pt-1 border-t border-[var(--dw-divider)]">
                              {unprocessedInboxItems.slice(0, 3).map((item) => (
                                <div
                                  key={item.id}
                                  onClick={() => {
                                    setRequestedTasksFilter({ filter: 'inbox', nonce: Date.now() });
                                    setTasksSubTab('tasks');
                                    navigateTo('tasks');
                                  }}
                                  className="flex items-start justify-between gap-2 py-1 border-t border-[var(--dw-divider)] first:border-t-0 first:pt-0 cursor-pointer"
                                >
                                  <p className="text-xs font-medium text-[var(--dw-text-primary)] line-clamp-2 flex-1 min-w-0">
                                    {item.rawText}
                                  </p>
                                  <DaywellStatusBadge
                                    tone="info"
                                    showIcon={false}
                                    label={INBOX_CATEGORY_LABELS[item.category].toUpperCase()}
                                  />
                                </div>
                              ))}
                            </div>
                          )}
                        </DaywellCard>
                      </div>
                    </div>

                    {/* Context & Financial Standing Column: Safe Harbor, Projects & Recent Notes */}
                    <div
                      className={
                        viewMode === 'desktop'
                          ? 'lg:col-span-5 space-y-4 lg:order-2 order-2'
                          : 'space-y-4'
                      }
                    >
                      {/* Concise Safe Harbor Summary (Detailed Breakdown Collapsible) */}
                      <DaywellCard padding="md" radius="xl" className="space-y-2.5">
                        <div className="flex items-center justify-between gap-2 text-[10px] font-bold tracking-wider uppercase">
                          <span
                            className={
                              todaySafeHarbor.isShortfall
                                ? 'text-[var(--dw-on-expense-container)]'
                                : 'text-[var(--dw-text-muted)]'
                            }
                          >
                            {todaySafeHarbor.isShortfall ? 'SHORTFALL · ' : ''}AVAILABLE TO SPEND (H:{' '}
                            {todaySafeHarbor.planningPeriodEndIso})
                          </span>
                        </div>
                        <div className="flex items-baseline justify-between gap-2">
                          <span
                            className={`dw-type-numeric-hero ${
                              todaySafeHarbor.isShortfall
                                ? 'text-[var(--dw-on-expense-container)]'
                                : 'text-[var(--dw-text-primary)]'
                            }`}
                          >
                            {(todaySafeHarbor.availableToSpendCents / 100).toLocaleString('en-US', {
                              minimumFractionDigits: 2,
                              maximumFractionDigits: 2,
                            })}{' '}
                            <span className="text-sm font-bold text-[var(--dw-primary)]">
                              ETB
                            </span>
                          </span>
                          <DaywellButton
                            label="View ledger"
                            variant="text"
                            size="compact"
                            trailingIcon={<ChevronRight className="w-3.5 h-3.5" />}
                            onClick={() => navigateTo('finance')}
                          />
                        </div>
                        <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-[var(--dw-text-secondary)] tabular-nums">
                          <span>
                            Cash {formatBirr(todaySafeHarbor.liquidCashCents)} · Due{' '}
                            {formatBirr(
                              todaySafeHarbor.duePayablesCents +
                                todaySafeHarbor.dueNonDebtCommitmentsCents
                            )}
                          </span>
                          <button
                            type="button"
                            onClick={() => setShowTodayFinanceDetails((prev) => !prev)}
                            className="inline-flex items-center gap-1 font-semibold text-[var(--dw-primary)] hover:underline cursor-pointer"
                          >
                            {showTodayFinanceDetails ? 'Hide details' : 'Details'}
                            {showTodayFinanceDetails ? (
                              <ChevronUp className="w-3.5 h-3.5" />
                            ) : (
                              <ChevronDown className="w-3.5 h-3.5" />
                            )}
                          </button>
                        </div>

                        {(todaySafeHarbor.prepaidCardCreditCents > 0 ||
                          todaySafeHarbor.unverifiedLegacyPaidCount > 0) && (
                          <div className="text-[11px] text-[var(--dw-text-muted)] flex flex-wrap gap-x-3 gap-y-0.5 tabular-nums">
                            {todaySafeHarbor.prepaidCardCreditCents > 0 && (
                              <span className="text-[var(--dw-on-income-container)] font-medium">
                                Includes +{formatBirr(todaySafeHarbor.prepaidCardCreditCents)} Prepaid
                                Credit
                              </span>
                            )}
                            {todaySafeHarbor.unverifiedLegacyPaidCount > 0 && (
                              <span className="text-[var(--dw-on-warning-container)]">
                                {todaySafeHarbor.unverifiedLegacyPaidCount} unverified legacy bill(s)
                              </span>
                            )}
                          </div>
                        )}

                        {showTodayFinanceDetails && (
                          <div className="pt-2 space-y-2 border-t border-[var(--dw-divider)]">
                            <div className="grid grid-cols-2 gap-1.5 text-[11px] text-[var(--dw-text-secondary)] tabular-nums">
                              <div>
                                Liquid cash:{' '}
                                <span className="font-semibold text-[var(--dw-text-primary)]">
                                  {formatBirr(todaySafeHarbor.liquidCashCents)}
                                </span>
                              </div>
                              <div>
                                Commitments:{' '}
                                <span className="font-semibold text-[var(--dw-text-primary)]">
                                  {formatBirr(
                                    todaySafeHarbor.duePayablesCents +
                                      todaySafeHarbor.dueNonDebtCommitmentsCents
                                  )}
                                </span>
                              </div>
                              {todaySafeHarbor.virtualSavingsReservedCents > 0 && (
                                <div>
                                  Reserved goals:{' '}
                                  <span className="font-semibold text-[var(--dw-text-primary)]">
                                    {formatBirr(todaySafeHarbor.virtualSavingsReservedCents)}
                                  </span>
                                </div>
                              )}
                              {todaySafeHarbor.shortTermCreditOwedCents > 0 && (
                                <div>
                                  Short-term credit:{' '}
                                  <span className="font-semibold text-[var(--dw-text-primary)]">
                                    {formatBirr(todaySafeHarbor.shortTermCreditOwedCents)}
                                  </span>
                                </div>
                              )}
                            </div>

                            <DashboardRecentFinanceActivityList
                              items={todayFinanceSummary.recentEntries}
                              onSelectEntry={(entryId) => setTodayInspectEntryId(entryId)}
                            />
                          </div>
                        )}
                      </DaywellCard>

                      {/* Live Project Progress Summary */}
                      <div className="space-y-2">
                        <DaywellSectionHeader
                          title="Project Progress"
                          count={
                            projectsOverview.totalProjectsCount > 0
                              ? projectsOverview.totalProjectsCount
                              : undefined
                          }
                          actionLabel="All Projects"
                          onActionPressed={() => openProjectsFromDashboard(null)}
                        />
                        {projectsOverview.totalProjectsCount === 0 ? (
                          <DaywellCard padding="md" radius="lg">
                            <DaywellEmptyState
                              icon={<Layers className="w-6 h-6" />}
                              message="No active projects yet"
                              subtitle="Group related tasks and milestones into a project."
                              actionLabel="Open Projects"
                              onActionPressed={() => openProjectsFromDashboard(null)}
                            />
                          </DaywellCard>
                        ) : (
                          <DaywellCard padding="md" radius="lg" className="space-y-2.5">
                            <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-[var(--dw-text-secondary)] dw-type-numeric-body">
                              <span>
                                {projectsOverview.completedTasks}/{projectsOverview.totalTasks}{' '}
                                {projectsOverview.totalTasks === 1 ? 'task' : 'tasks'} ·{' '}
                                {projectsOverview.remainingTasks} remaining
                              </span>
                              {projectsOverview.totalMilestones > 0 && (
                                <span>
                                  {projectsOverview.completedMilestones}/{projectsOverview.totalMilestones}{' '}
                                  {projectsOverview.totalMilestones === 1 ? 'milestone' : 'milestones'}
                                </span>
                              )}
                            </div>
                            <div className="space-y-2">
                              {projectsOverview.projects.slice(0, 3).map((item) => (
                                <div
                                  key={item.project.id}
                                  role="button"
                                  tabIndex={0}
                                  onClick={() => openProjectsFromDashboard(item.project.id)}
                                  onKeyDown={(e) => {
                                    if (e.key === 'Enter' || e.key === ' ') {
                                      e.preventDefault();
                                      openProjectsFromDashboard(item.project.id);
                                    }
                                  }}
                                  className="p-2.5 rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] bg-[var(--dw-surface-subtle)] hover:border-[var(--dw-primary)] transition-colors cursor-pointer space-y-1.5"
                                >
                                  <div className="flex items-center justify-between gap-2">
                                    <div className="flex items-center gap-1.5 min-w-0">
                                      <span className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                                        {item.project.title}
                                      </span>
                                      {item.project.status !== 'active' && (
                                        <DaywellStatusBadge
                                          label={item.project.status === 'on_hold' ? 'On Hold' : 'Completed'}
                                          tone={item.project.status === 'completed' ? 'success' : 'warning'}
                                          showIcon={false}
                                        />
                                      )}
                                    </div>
                                    <span className="text-xs font-extrabold text-[var(--dw-text-primary)] dw-type-numeric-body shrink-0">
                                      {item.displayPercentage}%
                                    </span>
                                  </div>
                                  <DaywellProgressBar
                                    value={item.displayPercentage}
                                    label={`${item.project.title} progress`}
                                  />
                                  <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-[11px] text-[var(--dw-text-muted)] dw-type-numeric-body">
                                    <span>
                                      {item.completedTasks}/{item.totalTasks}{' '}
                                      {item.totalTasks === 1 ? 'task' : 'tasks'} · {item.remainingTasks}{' '}
                                      remaining
                                    </span>
                                    {item.hasMilestones && (
                                      <span>
                                        · {item.completedMilestones}/{item.totalMilestones}{' '}
                                        {item.totalMilestones === 1 ? 'milestone' : 'milestones'}
                                      </span>
                                    )}
                                    {item.overdueTasks > 0 && (
                                      <span className="text-[var(--dw-error)] font-semibold">
                                        · {item.overdueTasks} overdue
                                      </span>
                                    )}
                                    {item.primaryMetricTitle && (
                                      <span>· Tracking: {item.primaryMetricTitle}</span>
                                    )}
                                  </div>
                                </div>
                              ))}
                            </div>
                            {projectsOverview.totalProjectsCount > 3 && (
                              <DaywellButton
                                label={`+ ${projectsOverview.totalProjectsCount - 3} more projects`}
                                variant="text"
                                size="compact"
                                onClick={() => openProjectsFromDashboard(null)}
                              />
                            )}
                          </DaywellCard>
                        )}
                      </div>

                      {/* Shared Recent Notes Section (Live Store) */}
                      <DashboardRecentNotesSection
                        notes={notes}
                        onOpenNote={(noteId) => {
                          setRequestedNoteFocus({ noteId, nonce: Date.now() });
                          navigateTo('notes');
                        }}
                        onOpenAllNotes={() => navigateTo('notes')}
                      />

                      {/* Quiet Local Storage Footer Link */}
                      <div className="flex justify-end pt-1">
                        <button
                          type="button"
                          onClick={() => navigateTo('sync_backup')}
                          className="inline-flex items-center gap-1.5 text-[11px] text-[var(--dw-text-muted)] hover:text-[var(--dw-text-primary)] transition-colors cursor-pointer"
                        >
                          <HardDrive className="w-3.5 h-3.5 shrink-0" />
                          <span>Saved on this device · Local backup</span>
                          <ChevronRight className="w-3.5 h-3.5 shrink-0" />
                        </button>
                      </div>
                    </div>
                  </div>
                </div>
              )}

              {/* SCREEN 02: TASKS & PROJECTS (Preserved State) */}
              <div className={activeScreen === 'tasks' ? 'block' : 'hidden'}>
                <DaywellTasksModule
                  tasks={tasks}
                  onUpdateTasks={setTasks}
                  notes={notes}
                  onUpdateNotes={handleUpdateNotes}
                  calendarEvents={calendarEvents}
                  inboxItems={inboxItems}
                  onUpdateInboxItems={handleUpdateInboxItems}
                  dailyPlanningEntries={dailyPlanningEntries}
                  onUpdateDailyPlanningEntries={handleUpdateDailyPlanningEntries}
                  requestedFilter={requestedTasksFilter}
                  requestedTaskFocus={requestedTaskFocus}
                  onRequestQuickCapture={() => setIsQuickCaptureOpen(true)}
                  onNavigateToCalendar={(dateStr) => {
                    setRequestedCalendarFocus({ dateStr, nonce: Date.now() });
                    navigateTo('calendar');
                  }}
                  onNavigateToNote={(noteId) => {
                    setRequestedNoteFocus({ noteId, nonce: Date.now() });
                    navigateTo('notes');
                  }}
                  activeSubTab={tasksSubTab}
                  onSubTabChange={setTasksSubTab}
                  selectedProjectId={selectedProjectId}
                  onSelectProjectId={setSelectedProjectId}
                  onOpenProjectsWorkspace={() => openProjectsFromDashboard(null)}
                />
              </div>

              {/* SCREEN 03: CALENDAR (Preserved State) */}
              <div className={activeScreen === 'calendar' ? 'block' : 'hidden'}>
                <DaywellCalendarModule
                  tasks={tasks
                    .filter((t) => !t.isArchived && t.status !== 'cancelled')
                    .map((t) => {
                      const rec = resolveEffectiveRecurrenceConfig(t);
                      return {
                        id: t.id,
                        title: t.title,
                        dueDate: t.dueDate,
                        scheduledDate: t.scheduledDate,
                        scheduledTime: t.scheduledTime,
                        estimatedDurationMinutes: t.estimatedDurationMinutes,
                        status: t.status,
                        isArchived: t.isArchived,
                        completed: t.completed,
                        priority: t.priority,
                        isRecurring: t.isRecurring,
                        recurringRule: t.recurringRule,
                        recurrenceRule: t.recurrenceRule,
                        recurrenceConfig: t.recurrenceConfig,
                        recurrenceSummary: rec
                          ? formatRecurrenceSummary(rec)
                          : undefined,
                        projectId: t.projectId,
                        projectName: t.projectName,
                      };
                    })}
                  notes={notes}
                  onUpdateNotes={handleUpdateNotes}
                  onToggleTask={toggleTask}
                  onNavigateToTask={(taskId) => {
                    setTasksSubTab('tasks');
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
                  onEventsChange={setCalendarEvents}
                  requestedFocusDate={requestedCalendarFocus}
                  dailyRhythmDays={dailyRhythmDays}
                  onRequestQuickCapture={() => setIsQuickCaptureOpen(true)}
                  layoutMode={viewMode === 'desktop' ? 'auto' : 'compact'}
                />
              </div>

              {/* SCREEN 05: GOALS (DEPRECATED PROTOTYPE) */}
              {activeScreen === 'goals' && (
                <div className="space-y-4">
                  <div className="flex items-center justify-between pt-1">
                    <div className="flex items-center gap-2">
                      <DaywellIconButton
                        label="Go back"
                        tone="muted"
                        onClick={handleBack}
                        icon={<ArrowLeft className="w-5 h-5" />}
                      />
                      <div>
                        <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                          SMALL STEPS, LASTING CHANGE
                        </div>
                        <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                          Goals
                        </h1>
                      </div>
                    </div>
                    <DaywellIconButton
                      label="Quick capture"
                      tone="primary"
                      onClick={() => setIsQuickCaptureOpen(true)}
                      icon={<Plus className="w-5 h-5 stroke-[2.5]" />}
                    />
                  </div>

                  <DeprecatedPrototypeBanner areaName="Goals" />

                  <div className="flex items-center gap-2">
                    {[
                      { key: 'all', label: 'All goals' },
                      { key: 'short', label: 'Short term' },
                      { key: 'long', label: 'Long term' },
                    ].map((opt) => (
                      <button
                        key={opt.key}
                        type="button"
                        onClick={() => setGoalFilter(opt.key as 'all' | 'short' | 'long')}
                        className={`text-xs px-3.5 py-1.5 rounded-[var(--dw-radius-full)] font-semibold transition-all cursor-pointer ${
                          goalFilter === opt.key
                            ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border border-[var(--dw-primary)]'
                            : 'bg-[var(--dw-card)] text-[var(--dw-text-secondary)] border border-[var(--dw-border)]'
                        }`}
                      >
                        {opt.label}
                      </button>
                    ))}
                  </div>

                  <DaywellCard padding="md" radius="xl">
                    <DaywellEmptyState
                      icon={<Target className="w-8 h-8" />}
                      message="No active goals yet"
                      subtitle="Define short-term milestones or long-term personal ambitions in Finance Savings Goals."
                      actionLabel="Open Finance Plan"
                      onActionPressed={() => navigateTo('finance')}
                    />
                  </DaywellCard>
                </div>
              )}

              {/* SCREEN 06: NOTES & KNOWLEDGE (Preserved State) */}
              <div className={activeScreen === 'notes' ? 'block' : 'hidden'}>
                <div className="space-y-4">
                  <DaywellNotesModule
                    notes={notes}
                    onUpdateNotes={handleUpdateNotes}
                    tasks={tasks}
                    projects={allProjects}
                    calendarEvents={calendarEvents}
                    requestedNoteFocus={requestedNoteFocus}
                    requestedSectionFocus={requestedNotesSection}
                    layoutMode={viewMode === 'desktop' ? 'auto' : 'compact'}
                    isActive={activeScreen === 'notes'}
                    onNavigateToTask={(taskId) => {
                      setTasksSubTab('tasks');
                      setRequestedTaskFocus({
                        taskId,
                        openMode: 'details',
                        nonce: Date.now(),
                      });
                      navigateTo('tasks');
                    }}
                    onNavigateToCalendarEvent={(ev) => {
                      setRequestedCalendarFocus({
                        dateStr: ev.date,
                        eventId: ev.id,
                        nonce: Date.now(),
                      });
                      navigateTo('calendar');
                    }}
                    onRequestQuickCapture={() => setIsQuickCaptureOpen(true)}
                    onNavigateToModule={(mod) => navigateTo(mod as ScreenId)}
                  />
                </div>
              </div>

              {/* SCREEN 07: FINANCE (Preserved State) */}
              <div className={activeScreen === 'finance' ? 'block' : 'hidden'}>
                <DaywellFinanceModule
                  effectiveDark={effectiveDark}
                  onOpenQuickCapture={() => setIsQuickCaptureOpen(true)}
                  composerPrefill={financeComposerPrefill}
                  onClearComposerPrefill={() => setFinanceComposerPrefill(null)}
                  requestedTab={requestedFinanceTab}
                />
              </div>

              {/* WORKSPACE ROUTE: STANDALONE PROJECTS */}
              {activeScreen === 'projects_workspace' && (
                <div className="space-y-4">
                  {!selectedProjectId && (
                    <div className="flex items-start justify-between gap-2 pt-1">
                      <div className="flex items-center gap-2 min-w-0">
                        <DaywellIconButton
                          label="Go back"
                          tone="muted"
                          onClick={handleBack}
                          icon={<ArrowLeft className="w-5 h-5" />}
                        />
                        <div className="min-w-0">
                          <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                            DAYWELL / WORKSPACE
                          </div>
                          <h1 className="dw-type-heading text-[var(--dw-text-primary)] truncate">
                            Projects
                          </h1>
                        </div>
                      </div>
                      <div className="flex items-center gap-1.5 shrink-0">
                        <DaywellButton
                          label="Tasks"
                          variant="text"
                          size="compact"
                          leadingIcon={<CheckCircle2 className="w-3.5 h-3.5" />}
                          onClick={() => openTasksFromDashboard('active')}
                        />
                        <DaywellButton
                          label="New Project"
                          variant="primary"
                          size="compact"
                          leadingIcon={<Plus className="w-3.5 h-3.5" />}
                          onClick={() => setProjectsWorkspaceCreateTrigger((n) => n + 1)}
                        />
                      </div>
                    </div>
                  )}

                  <ProjectsWorkspaceView
                    selectedProjectId={selectedProjectId}
                    onSelectProjectId={setSelectedProjectId}
                    externalCreateTrigger={projectsWorkspaceCreateTrigger}
                    requestedFilter={requestedProjectsFilter}
                    notes={notes}
                    onUpdateNotes={handleUpdateNotes}
                    onNavigateToNote={(noteId) => {
                      setRequestedNoteFocus({ noteId, nonce: Date.now() });
                      navigateTo('notes');
                    }}
                  />
                </div>
              )}

              {/* SECONDARY HUB: MORE & SETTINGS */}
              {activeScreen === 'more' && (
                <div className="space-y-4">
                  {/* Header with Back Navigation */}
                  <div className="flex items-center justify-between pt-1">
                    <div className="flex items-center gap-2">
                      <DaywellIconButton
                        label="Go back"
                        tone="muted"
                        onClick={handleBack}
                        icon={<ArrowLeft className="w-5 h-5" />}
                      />
                      <div>
                        <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                          DAYWELL / MORE &amp; SETTINGS
                        </div>
                        <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                          More &amp; Settings
                        </h1>
                      </div>
                    </div>
                    <DaywellIconButton
                      label="Quick capture"
                      tone="primary"
                      onClick={() => setIsQuickCaptureOpen(true)}
                      icon={<Zap className="w-4 h-4" />}
                    />
                  </div>

                  {/* Profile Card */}
                  <DaywellCard padding="compact" className="space-y-2">
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-3 min-w-0">
                        <div className="w-11 h-11 rounded-[var(--dw-radius-full)] bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] font-bold text-sm flex items-center justify-center uppercase shrink-0">
                          {(userProfile.name || 'User').slice(0, 2)}
                        </div>
                        <div className="min-w-0">
                          <h3 className="text-sm font-bold text-[var(--dw-text-primary)] truncate">
                            {userProfile.name || 'Daywell User'}
                          </h3>
                          <p className="text-[11px] text-[var(--dw-text-muted)]">
                            Offline personal life-management workspace
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center gap-1 shrink-0">
                        <DaywellButton
                          label="Edit Name"
                          variant="text"
                          size="compact"
                          onClick={() => {
                            setProfileNameInput(userProfile.name || '');
                            setIsEditingProfileName(true);
                          }}
                        />
                      </div>
                    </div>

                    {isEditingProfileName && (
                      <div className="pt-2 border-t border-[var(--dw-divider)] flex items-center gap-2">
                        <input
                          type="text"
                          value={profileNameInput}
                          onChange={(e) => setProfileNameInput(e.target.value)}
                          placeholder="Enter your name"
                          className="flex-1 min-h-[36px] px-2.5 py-1 text-xs bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] rounded-[var(--dw-radius-sm)] text-[var(--dw-text-primary)] focus:outline-none focus:border-[var(--dw-primary)]"
                        />
                        <DaywellButton
                          label="Save"
                          size="compact"
                          onClick={() => {
                            const trimmed = profileNameInput.trim();
                            if (trimmed) {
                              const updated = { ...userProfile, name: trimmed };
                              setUserProfile(updated);
                              localStorage.setItem('daywell_user_profile', JSON.stringify(updated));
                            }
                            setIsEditingProfileName(false);
                          }}
                        />
                        <DaywellButton
                          label="Cancel"
                          variant="text"
                          size="compact"
                          onClick={() => setIsEditingProfileName(false)}
                        />
                      </div>
                    )}
                  </DaywellCard>

                  {/* Workspaces */}
                  <div className="space-y-2 pt-1">
                    <DaywellSectionHeader title="Workspaces" />
                    <div className="grid grid-cols-2 gap-2.5">
                      <DaywellCard padding="compact" onClick={() => openProjectsFromDashboard(null)} className="space-y-1">
                        <Layers className="w-4 h-4 text-[var(--dw-primary)]" />
                        <h4 className="text-xs font-bold text-[var(--dw-text-primary)]">Projects</h4>
                        <p className="text-[10px] text-[var(--dw-text-muted)] dw-type-numeric-body">
                          {activeProjectsCount} active · Plans &amp; milestones
                        </p>
                      </DaywellCard>

                      <DaywellCard
                        padding="compact"
                        onClick={() => openTasksFromDashboard('inbox')}
                        className="space-y-1"
                      >
                        <InboxIcon className="w-4 h-4 text-[var(--dw-primary)]" />
                        <h4 className="text-xs font-bold text-[var(--dw-text-primary)]">Inbox triage</h4>
                        <p className="text-[10px] text-[var(--dw-text-muted)] dw-type-numeric-body">
                          {unprocessedInboxItems.length} waiting · {processedInboxCount} sorted
                        </p>
                      </DaywellCard>
                    </div>
                  </div>

                  {/* Built-in Daily Faith Check-In (Bible study & Prayer) */}
                  <div className="space-y-2 pt-1">
                    <DaywellSectionHeader title="Daily rhythm" />
                    {(() => {
                      const todayIso = CalendarDate.today().toIsoString();
                      const todayFaithRecord =
                        dailyRhythmDays.find((d) => d.dateIso === todayIso) ??
                        createEmptyDailyRhythmDay(todayIso);
                      return (
                        <DailyFaithCheckInCard
                          dateIso={todayIso}
                          record={todayFaithRecord}
                          isToday={true}
                          statusFeedback={faithFeedback}
                          errorMessage={faithError}
                          onToggleBibleStudy={(nextValue) => {
                            const res = dailyRhythmWorkflowService.updateFaith({
                              dateIso: todayIso,
                              bibleStudyDone: nextValue,
                              todayIso,
                            });
                            setDailyRhythmDays(dailyRhythmService.loadDays());
                            if (!res.applied && res.reason !== 'unchanged') {
                              setFaithFeedback(null);
                              setFaithError('Only today\'s Faith check-in can be updated.');
                              return;
                            }
                            setFaithError(null);
                            const msg = nextValue
                              ? res.record.prayerDone
                                ? 'Faith check-in complete for today (2/2).'
                                : 'Bible study saved.'
                              : 'Bible study unchecked.';
                            setFaithFeedback(msg);
                            setTimeout(() => setFaithFeedback((cur) => (cur === msg ? null : cur)), 3000);
                          }}
                          onTogglePrayer={(nextValue) => {
                            const res = dailyRhythmWorkflowService.updateFaith({
                              dateIso: todayIso,
                              prayerDone: nextValue,
                              todayIso,
                            });
                            setDailyRhythmDays(dailyRhythmService.loadDays());
                            if (!res.applied && res.reason !== 'unchanged') {
                              setFaithFeedback(null);
                              setFaithError('Only today\'s Faith check-in can be updated.');
                              return;
                            }
                            setFaithError(null);
                            const msg = nextValue
                              ? res.record.bibleStudyDone
                                ? 'Faith check-in complete for today (2/2).'
                                : 'Prayer saved.'
                              : 'Prayer unchecked.';
                            setFaithFeedback(msg);
                            setTimeout(() => setFaithFeedback((cur) => (cur === msg ? null : cur)), 3000);
                          }}
                        />
                      );
                    })()}
                  </div>

                  {/* Backup & Restore */}
                  <div className="space-y-2 pt-1">
                    <DaywellSectionHeader title="Backup & data" />
                    <DaywellCard
                      padding="compact"
                      onClick={() => navigateTo('sync_backup')}
                      className="flex items-center justify-between"
                    >
                      <div className="flex items-center gap-2.5">
                        <ShieldCheck className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                        <div>
                          <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                            Backup &amp; Restore
                          </p>
                          <p className="text-[10px] text-[var(--dw-text-muted)]">
                            Save a backup file or restore from an earlier backup
                          </p>
                        </div>
                      </div>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                    </DaywellCard>
                  </div>

                  {/* Recovery & Archive */}
                  {(() => {
                    const trashedNotesCount = notes.filter((n) => Boolean(n.isTrashed)).length;
                    const archivedTasksCount = tasks.filter((t) => Boolean(t.isArchived)).length;
                    const archivedProjectsCount = projectsService
                      .listProjects({ includeArchived: true })
                      .filter((p) => Boolean(p.isArchived)).length;
                    const canonicalSnapshot = SharedStateBridge.loadCanonicalState();
                    const voidedFinanceEntriesCount = (
                      (canonicalSnapshot.journalEntries || []) as JournalEntry[]
                    ).filter((e) => Boolean(e.isVoided)).length;
                    const userFinanceAccountsCount = (
                      (canonicalSnapshot.accounts || []) as Account[]
                    ).filter((a) => !a.isSystem).length;

                    const handleRequestRerunFinanceSetup = () => {
                      const hasExistingFinanceData =
                        userFinanceAccountsCount > 0 ||
                        (canonicalSnapshot.journalEntries || []).length > 0;
                      if (hasExistingFinanceData) {
                        setIsConfirmRerunSetupOpen(true);
                      } else {
                        setIsSetupWizardOpen(true);
                      }
                    };

                    return (
                      <>
                        <div className="space-y-2 pt-1">
                          <DaywellSectionHeader title="Recovery & archive" />
                          <div className="space-y-1.5">
                            <DaywellCard
                              padding="compact"
                              onClick={() => {
                                setRequestedNotesSection({ section: 'trash', nonce: Date.now() });
                                navigateTo('notes');
                              }}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Trash2 className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Notes Trash
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    {trashedNotesCount === 0
                                      ? 'No trashed notes — restore or permanently remove anytime'
                                      : `${trashedNotesCount} trashed note(s) waiting in Trash`}
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                            </DaywellCard>

                            <DaywellCard
                              padding="compact"
                              onClick={() => openTasksFromDashboard('archived')}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Archive className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Archived Tasks
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    {archivedTasksCount === 0
                                      ? 'No archived tasks — Tasks use Archive & Undo'
                                      : `${archivedTasksCount} archived task(s) — restore anytime`}
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                            </DaywellCard>

                            <DaywellCard
                              padding="compact"
                              onClick={() => openProjectsFromDashboard(null, 'archived')}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Layers className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Archived Projects
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    {archivedProjectsCount === 0
                                      ? 'No archived projects — blocks and history stay preserved'
                                      : `${archivedProjectsCount} archived project(s) — restore anytime`}
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                            </DaywellCard>

                            <DaywellCard
                              padding="compact"
                              onClick={() => {
                                setRequestedFinanceTab({
                                  tab: 'transactions',
                                  showVoidedNonce: Date.now(),
                                  nonce: Date.now(),
                                });
                                navigateTo('finance');
                              }}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Ban className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Voided Finance Entries
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    {voidedFinanceEntriesCount === 0
                                      ? 'Finance keeps an immutable ledger — open with Show Voided ON'
                                      : `${voidedFinanceEntriesCount} voided entry(ies) — inspect or unvoid in Ledger`}
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                            </DaywellCard>

                            <p className="px-1 text-[10px] text-[var(--dw-text-muted)] leading-relaxed">
                              Each area keeps its own recovery model: Notes uses Trash, Tasks and Projects use Archive &amp; Undo, and Finance keeps voided entries immutable.
                            </p>
                          </div>
                        </div>

                        {/* Settings */}
                        <div className="space-y-2 pt-1">
                          <DaywellSectionHeader title="Settings" />
                          <div className="space-y-1.5">
                            <DaywellCard padding="compact" className="space-y-2">
                              <div className="flex items-center justify-between gap-2">
                                <div className="flex items-center gap-2.5">
                                  <SunMoon className="w-4 h-4 text-[var(--dw-primary)]" />
                                  <div>
                                    <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                      Appearance
                                    </p>
                                    <p className="text-[10px] text-[var(--dw-text-muted)]">
                                      Current: {themeMode === 'system' ? 'Follow System' : themeMode === 'dark' ? 'Dark' : 'Light'}
                                    </p>
                                  </div>
                                </div>
                              </div>
                              <div className="grid grid-cols-3 gap-1 p-1 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)]">
                                {(
                                  [
                                    { id: 'system', label: 'System' },
                                    { id: 'light', label: 'Light' },
                                    { id: 'dark', label: 'Dark' },
                                  ] as const
                                ).map((modeOpt) => {
                                  const selected = themeMode === modeOpt.id;
                                  return (
                                    <button
                                      key={modeOpt.id}
                                      type="button"
                                      onClick={() => setThemeMode(modeOpt.id)}
                                      className={`min-h-[34px] text-[11px] font-semibold rounded-[var(--dw-radius-sm)] transition-colors cursor-pointer ${
                                        selected
                                          ? 'bg-[var(--dw-card)] text-[var(--dw-text-primary)] shadow-2xs border border-[var(--dw-border)]'
                                          : 'text-[var(--dw-text-secondary)] hover:text-[var(--dw-text-primary)]'
                                      }`}
                                    >
                                      {modeOpt.label}
                                    </button>
                                  );
                                })}
                              </div>
                            </DaywellCard>

                            <DaywellCard
                              padding="compact"
                              onClick={() => {
                                setNotificationSupportStatus(
                                  taskRemindersService.getWebNotificationSupportStatus()
                                );
                                setNotificationPreferences(
                                  notificationsService.loadPreferences()
                                );
                                setActiveTaskReminderCount(
                                  taskRemindersService
                                    .loadTaskReminders()
                                    .filter((r) => r.isActive).length
                                );
                                setIsNotificationStatusModalOpen(true);
                              }}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Bell className="w-4 h-4 text-[var(--dw-primary)]" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Notifications &amp; reminders
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    {countEnabledCategories(notificationPreferences)}/5 categories ·{' '}
                                    {activeTaskReminderCount} active task reminder
                                    {activeTaskReminderCount === 1 ? '' : 's'}
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                            </DaywellCard>

                            <DaywellCard
                              padding="compact"
                              onClick={() => {
                                setRequestedFinanceTab({ tab: 'more', nonce: Date.now() });
                                navigateTo('finance');
                              }}
                              className="flex items-center justify-between"
                            >
                              <div className="flex items-center gap-2.5">
                                <Wallet className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                <div>
                                  <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                    Finance &amp; SMS settings
                                  </p>
                                  <p className="text-[10px] text-[var(--dw-text-muted)]">
                                    Budgets, categories, SMS import drafts &amp; ledger check
                                  </p>
                                </div>
                              </div>
                              <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                            </DaywellCard>

                            <DaywellCard padding="compact" className="space-y-2">
                              <button
                                type="button"
                                onClick={() => setShowWebAboutDetails((v) => !v)}
                                className="w-full flex items-center justify-between gap-2 text-left cursor-pointer"
                              >
                                <div className="flex items-center gap-2.5">
                                  <Info className="w-4 h-4 text-[var(--dw-primary)] shrink-0" />
                                  <div>
                                    <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                                      About Daywell &amp; setup
                                    </p>
                                    <p className="text-[10px] text-[var(--dw-text-muted)]">
                                      Offline storage, Ethiopian calendar (UTC+3), ETB currency &amp; setup
                                    </p>
                                  </div>
                                </div>
                                {showWebAboutDetails ? (
                                  <ChevronUp className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                                ) : (
                                  <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                                )}
                              </button>

                              {showWebAboutDetails && (
                                <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2.5 text-[11px] text-[var(--dw-text-secondary)]">
                                  <div className="grid grid-cols-2 gap-2">
                                    <div>
                                      Version: <strong className="text-[var(--dw-text-primary)]">1.0.2+3</strong>
                                    </div>
                                    <div>
                                      Currency: <strong className="text-[var(--dw-text-primary)]">ETB only</strong>
                                    </div>
                                    <div>
                                      Calendar: <strong className="text-[var(--dw-text-primary)]">Ethiopia (UTC+3)</strong>
                                    </div>
                                    <div>
                                      Storage: <strong className="text-[var(--dw-text-primary)]">Local browser</strong>
                                    </div>
                                  </div>
                                  <div className="pt-1 flex items-center justify-between gap-2 border-t border-[var(--dw-divider)]">
                                    <span className="text-[10px] text-[var(--dw-text-muted)]">
                                      Need starter Finance accounts?
                                    </span>
                                    <DaywellButton
                                      label="Run Starter Setup"
                                      variant="outlined"
                                      size="compact"
                                      onClick={handleRequestRerunFinanceSetup}
                                    />
                                  </div>
                                </div>
                              )}
                            </DaywellCard>
                          </div>
                        </div>

                        <DaywellConfirmationDialog
                          isOpen={isConfirmRerunSetupOpen}
                          title="Re-run Finance Starter Setup?"
                          description={`You currently have ${userFinanceAccountsCount} Finance account(s) stored in this browser. Running starter setup will replace your Finance starter account list (Tasks, Notes, and Calendar stay untouched). Download a backup first if you want a copy.`}
                          cancelLabel="Cancel"
                          confirmLabel="Continue to Setup"
                          destructive
                          onCancel={() => setIsConfirmRerunSetupOpen(false)}
                          onConfirm={() => {
                            setIsConfirmRerunSetupOpen(false);
                            setIsSetupWizardOpen(true);
                          }}
                        />

                        <p className="text-center text-[10px] text-[var(--dw-text-muted)] pt-2 pb-4">
                          Daywell · A considered place for everyday life.
                        </p>
                      </>
                    );
                  })()}
                </div>
              )}

              {/* SCREEN: RELATIONSHIPS (DEPRECATED PROTOTYPE) */}
              {activeScreen === 'relationships' && (
                <div className="space-y-4">
                  <div className="flex items-center justify-between pt-1">
                    <div className="flex items-center gap-2">
                      <DaywellIconButton
                        label="Go back"
                        tone="muted"
                        onClick={handleBack}
                        icon={<ArrowLeft className="w-5 h-5" />}
                      />
                      <div>
                        <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                          INTENTIONAL CONNECTIONS
                        </div>
                        <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                          Relationships
                        </h1>
                      </div>
                    </div>
                    <DaywellIconButton
                      label="Add connection"
                      tone="primary"
                      onClick={() => setIsQuickCaptureOpen(true)}
                      icon={<Plus className="w-5 h-5 stroke-[2.5]" />}
                    />
                  </div>

                  <DeprecatedPrototypeBanner areaName="Relationships" />

                  <DaywellCard padding="md" radius="xl">
                    <DaywellEmptyState
                      icon={<UsersRound className="w-8 h-8" />}
                      message="No contacts or cadence tracked"
                      subtitle="Prototype area — use Notes & Tasks to record follow-ups for now."
                      actionLabel="Open Notes"
                      onActionPressed={() => navigateTo('notes')}
                    />
                  </DaywellCard>
                </div>
              )}

              {/* SCREEN: PRIORITIES (DEPRECATED PROTOTYPE) */}
              {activeScreen === 'priorities' && (
                <div className="space-y-4">
                  <div className="flex items-center justify-between pt-1">
                    <div className="flex items-center gap-2">
                      <DaywellIconButton
                        label="Go back"
                        tone="muted"
                        onClick={handleBack}
                        icon={<ArrowLeft className="w-5 h-5" />}
                      />
                      <div>
                        <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                          THE ESSENTIAL FEW
                        </div>
                        <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                          Priorities
                        </h1>
                      </div>
                    </div>
                    <DaywellButton
                      label="Open Tasks"
                      variant="text"
                      size="compact"
                      onClick={() => navigateTo('tasks')}
                    />
                  </div>

                  <DeprecatedPrototypeBanner areaName="Priorities" />

                  <div className="space-y-2.5">
                    {tasks.filter((t) => !t.isArchived).length === 0 ? (
                      <DaywellCard padding="md" radius="xl">
                        <DaywellEmptyState
                          icon={<CheckSquare className="w-8 h-8" />}
                          message="No priority tasks yet"
                          subtitle="Create tasks in the Tasks module to track your daily priorities."
                          actionLabel="Add Task"
                          onActionPressed={() => navigateTo('tasks')}
                        />
                      </DaywellCard>
                    ) : (
                      tasks.filter((t) => !t.isArchived).slice(0, 3).map((item, idx) => (
                        <DaywellCard
                          key={item.id}
                          padding="compact"
                          onClick={() => toggleTask(item.id)}
                          className="flex items-center gap-3"
                        >
                          <div className="w-6 h-6 rounded-[var(--dw-radius-full)] bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] text-xs font-bold flex items-center justify-center shrink-0">
                            {idx + 1}
                          </div>
                          <div className="flex-1 min-w-0">
                            <p className={`text-xs font-bold ${item.completed ? 'line-through text-[var(--dw-text-muted)]' : 'text-[var(--dw-text-primary)]'}`}>
                              {item.title}
                            </p>
                            <p className="text-[10px] text-[var(--dw-text-muted)]">{item.projectName || item.category}</p>
                          </div>
                          <div
                            className={`w-5 h-5 rounded-md border flex items-center justify-center transition-colors ${
                              item.completed
                                ? 'bg-[var(--dw-primary-brand)] border-[var(--dw-primary-brand)] text-white'
                                : 'border-[var(--dw-border)]'
                            }`}
                          >
                            {item.completed && <Check className="w-3.5 h-3.5" />}
                          </div>
                        </DaywellCard>
                      ))
                    )}
                  </div>
                </div>
              )}

              {/* SCREEN: TOOLS (DEPRECATED PROTOTYPE) */}
              {activeScreen === 'tools' && (
                <div className="space-y-4">
                  <div className="flex items-center gap-2 pt-1">
                    <DaywellIconButton
                      label="Go back"
                      tone="muted"
                      onClick={handleBack}
                      icon={<ArrowLeft className="w-5 h-5" />}
                    />
                    <div>
                      <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                        EVERYDAY UTILITIES
                      </div>
                      <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                        Calculations & tools
                      </h1>
                    </div>
                  </div>

                  <DeprecatedPrototypeBanner areaName="Calculations & Tools" />

                  <div className="space-y-2">
                    <DaywellCard padding="compact" onClick={() => navigateTo('finance')} className="flex items-center justify-between">
                      <div className="flex items-center gap-3">
                        <Wallet className="w-4 h-4 text-[var(--dw-income)]" />
                        <div>
                          <p className="text-xs font-bold text-[var(--dw-text-primary)]">ETB Cents Ledger Calculator</p>
                          <p className="text-[10px] text-[var(--dw-text-muted)]">Open Finance module</p>
                        </div>
                      </div>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                    </DaywellCard>

                    <DaywellCard padding="compact" onClick={() => navigateTo('calendar')} className="flex items-center justify-between">
                      <div className="flex items-center gap-3">
                        <CalendarDays className="w-4 h-4 text-[var(--dw-info)]" />
                        <div>
                          <p className="text-xs font-bold text-[var(--dw-text-primary)]">Ethiopian & Gregorian Dual Converter</p>
                          <p className="text-[10px] text-[var(--dw-text-muted)]">Open Calendar module</p>
                        </div>
                      </div>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                    </DaywellCard>

                    <DaywellCard padding="compact" onClick={() => navigateTo('sync_backup')} className="flex items-center justify-between">
                      <div className="flex items-center gap-3">
                        <Download className="w-4 h-4 text-[var(--dw-primary)]" />
                        <div>
                          <p className="text-xs font-bold text-[var(--dw-text-primary)]">Export Canonical Archive</p>
                          <p className="text-[10px] text-[var(--dw-text-muted)]">Open Sync & Backup</p>
                        </div>
                      </div>
                      <ChevronRight className="w-4 h-4 text-[var(--dw-text-muted)]" />
                    </DaywellCard>
                  </div>
                </div>
              )}

              {/* SCREEN: HISTORY (DEPRECATED PROTOTYPE) */}
              {activeScreen === 'history' && (
                <div className="space-y-4">
                  <div className="flex items-center gap-2 pt-1">
                    <DaywellIconButton
                      label="Go back"
                      tone="muted"
                      onClick={handleBack}
                      icon={<ArrowLeft className="w-5 h-5" />}
                    />
                    <div>
                      <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                        JOURNEY & REFLECTION
                      </div>
                      <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                        History & progress
                      </h1>
                    </div>
                  </div>

                  <DeprecatedPrototypeBanner areaName="History & Progress" />

                  <DaywellCard padding="md" radius="xl" className="space-y-3">
                    <h3 className="text-xs font-bold text-[var(--dw-text-primary)]">Current task snapshot</h3>
                    <div className="grid grid-cols-3 gap-2 text-center pt-1">
                      <div className="p-2.5 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)]">
                        <span className="text-base font-extrabold text-[var(--dw-primary)] tabular-nums">
                          {tasks.filter((t) => !t.isArchived && t.completed).length}
                        </span>
                        <span className="block text-[9px] text-[var(--dw-text-muted)]">Done</span>
                      </div>
                      <div className="p-2.5 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)]">
                        <span className="text-base font-extrabold text-[var(--dw-on-info-container)] tabular-nums">
                          {tasks.filter((t) => !t.isArchived && !t.completed && t.status !== 'cancelled').length}
                        </span>
                        <span className="block text-[9px] text-[var(--dw-text-muted)]">Active</span>
                      </div>
                      <div className="p-2.5 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)]">
                        <span className="text-base font-extrabold text-[var(--dw-on-warning-container)]">100%</span>
                        <span className="block text-[9px] text-[var(--dw-text-muted)]">Offline</span>
                      </div>
                    </div>
                  </DaywellCard>
                </div>
              )}

              {/* SCREEN 13: BACKUP & RESTORE */}
              {activeScreen === 'sync_backup' && (() => {
                const liveSnapshotPreview = SharedStateBridge.inspectSnapshotPreview(
                  SharedStateBridge.exportToAndroidJson()
                );
                const liveCounts = liveSnapshotPreview.summary?.counts ?? {
                  tasks: tasks.length,
                  projects: activeProjectsCount,
                  notes: notes.length,
                  calendarEvents: calendarEvents.length,
                  accounts: 0,
                  entries: 0,
                };
                return (
                  <div className="space-y-4">
                    <div className="flex items-center justify-between pt-1">
                      <div className="flex items-center gap-2">
                        <DaywellIconButton
                          label="Go back"
                          tone="muted"
                          onClick={handleBack}
                          icon={<ArrowLeft className="w-5 h-5" />}
                        />
                        <div>
                          <div className="dw-type-caption uppercase tracking-wider text-[var(--dw-text-muted)]">
                            SETTINGS / BACKUP &amp; DATA
                          </div>
                          <h1 className="dw-type-heading text-[var(--dw-text-primary)]">
                            Backup &amp; Restore
                          </h1>
                        </div>
                      </div>
                    </div>

                    {backupBannerState && (
                      <DaywellStatusBanner
                        tone={backupBannerState.tone}
                        title={backupBannerState.title}
                        message={backupBannerState.message}
                        liveRegion
                        onDismiss={() => setBackupBannerState(null)}
                      />
                    )}

                    {/* 1. Saved on This Device Summary */}
                    <DaywellCard variant="primaryContainer" padding="md" radius="xl" className="space-y-3">
                      <div className="flex items-start gap-3">
                        <div className="w-9 h-9 rounded-[var(--dw-radius-md)] bg-[var(--dw-primary-brand)] text-white flex items-center justify-center shrink-0">
                          <ShieldCheck className="w-5 h-5" />
                        </div>
                        <div className="min-w-0">
                          <h4 className="text-xs font-bold text-[var(--dw-on-primary-container)]">
                            Saved offline in this browser
                          </h4>
                          <p className="text-[11px] text-[var(--dw-text-secondary)] leading-relaxed">
                            Your workspace is stored locally on this device with no cloud server. Download a backup file regularly or before clearing browser storage.
                          </p>
                        </div>
                      </div>

                      <div className="flex flex-wrap gap-1.5">
                        <DaywellStatusBadge tone="neutral" showIcon={false} label={`${liveCounts.tasks} tasks`} />
                        <DaywellStatusBadge tone="neutral" showIcon={false} label={`${liveCounts.projects} projects`} />
                        <DaywellStatusBadge tone="neutral" showIcon={false} label={`${liveCounts.notes} notes`} />
                        <DaywellStatusBadge tone="neutral" showIcon={false} label={`${liveCounts.entries} finance entries`} />
                        <DaywellStatusBadge tone="neutral" showIcon={false} label={`${liveCounts.calendarEvents} events`} />
                      </div>

                      <button
                        type="button"
                        onClick={() => setShowAllWebBackupCounts((v) => !v)}
                        className="text-[11px] font-semibold text-[var(--dw-primary)] inline-flex items-center gap-1 cursor-pointer"
                      >
                        <span>
                          {showAllWebBackupCounts
                            ? 'Hide backup summary details'
                            : 'See backup readiness & details'}
                        </span>
                        {showAllWebBackupCounts ? (
                          <ChevronUp className="w-3.5 h-3.5" />
                        ) : (
                          <ChevronDown className="w-3.5 h-3.5" />
                        )}
                      </button>

                      {showAllWebBackupCounts && (
                        <div className="pt-2 border-t border-[var(--dw-divider)] grid grid-cols-2 gap-2 text-[11px]">
                          <div className="text-[var(--dw-text-secondary)]">
                            Finance accounts: <strong className="text-[var(--dw-text-primary)]">{liveCounts.accounts}</strong>
                          </div>
                          <div className="text-[var(--dw-text-secondary)]">
                            Session export: <strong className="text-[var(--dw-text-primary)]">{lastBackupExportStamp ?? 'Not exported yet'}</strong>
                          </div>
                        </div>
                      )}
                    </DaywellCard>

                    {/* 2. Create Backup */}
                    <div className="space-y-2">
                      <DaywellSectionHeader title="Create a backup" />
                      <DaywellCard padding="md" radius="lg" className="space-y-3">
                        <p className="text-[11px] text-[var(--dw-text-secondary)] leading-relaxed">
                          Downloads a portable <code className="font-mono text-[10px]">.json</code> backup of your tasks, notes, projects, calendar events, and finances to your Downloads folder. You can import this file back here or in Android Daywell.
                        </p>
                        <DaywellButton
                          label={isBackupProcessing ? 'Preparing backup...' : 'Download Backup File (.json)'}
                          variant="primary"
                          fullWidth
                          leadingIcon={<Download className="w-4 h-4" />}
                          disabled={isBackupProcessing}
                          onClick={handleExportSharedFoundation}
                        />
                      </DaywellCard>
                    </div>

                    {/* 3. Restore Backup (2-Step Safe Preview & Confirm) */}
                    <div className="space-y-2">
                      <DaywellSectionHeader title="Restore from a backup" />
                      <DaywellCard padding="md" radius="lg" className="space-y-3">
                        <p className="text-[11px] text-[var(--dw-text-secondary)] leading-relaxed">
                          Choose a Daywell <code className="font-mono text-[10px]">.json</code> backup file to inspect what is inside before anything changes. Restoring replaces your current browser data after you confirm.
                        </p>

                        <div className="flex flex-wrap items-center gap-2">
                          <label className="inline-flex items-center justify-center gap-2 min-h-[40px] px-3.5 py-2 rounded-[var(--dw-radius-md)] bg-[var(--dw-secondary-container)] text-[var(--dw-on-secondary-container)] text-xs font-semibold cursor-pointer hover:opacity-90 transition-opacity">
                            <FolderOpen className="w-4 h-4" />
                            <span>Choose Backup File (.json / .daywell)</span>
                            <input
                              type="file"
                              accept=".json,.daywell"
                              className="hidden"
                              onChange={handleImportSharedFoundation}
                            />
                          </label>

                          <DaywellButton
                            label={showWebPasteBackup ? 'Hide Paste Box' : 'Paste Backup JSON'}
                            variant="outlined"
                            size="compact"
                            onClick={() => setShowWebPasteBackup((v) => !v)}
                          />
                        </div>

                        {showWebPasteBackup && (
                          <div className="space-y-2 pt-2 border-t border-[var(--dw-divider)]">
                            <textarea
                              value={pastedBackupJson}
                              onChange={(e) => setPastedBackupJson(e.target.value)}
                              rows={3}
                              placeholder="Paste canonical Daywell backup JSON here..."
                              className="w-full p-2.5 text-xs bg-[var(--dw-surface-subtle)] border border-[var(--dw-border)] rounded-[var(--dw-radius-md)] text-[var(--dw-text-primary)] font-mono focus:outline-none focus:border-[var(--dw-primary)]"
                            />
                            <DaywellButton
                              label="Inspect Pasted Backup"
                              variant="secondary"
                              size="compact"
                              onClick={() => inspectBackupCandidate(pastedBackupJson, 'Pasted JSON')}
                            />
                          </div>
                        )}

                        {pendingBackupRestore && (
                          <div className="p-3 rounded-[var(--dw-radius-md)] bg-[var(--dw-warning-container)]/40 border border-[var(--dw-warning)]/40 space-y-2.5">
                            <div className="flex items-center justify-between gap-2">
                              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                                Ready to restore: {pendingBackupRestore.sourceName}
                              </span>
                              <DaywellStatusBadge tone="success" showIcon={false} label="Compatible" />
                            </div>
                            <p className="text-[11px] text-[var(--dw-text-secondary)] leading-relaxed">
                              {pendingBackupRestore.summary.isFinanceOnly
                                ? 'Finance-only snapshot'
                                : 'Full workspace backup'}{' '}
                              · App v{pendingBackupRestore.summary.appVersion} · Schema v{pendingBackupRestore.summary.schemaVersion}
                              {pendingBackupRestore.summary.exportedAt
                                ? ` · Exported ${pendingBackupRestore.summary.exportedAt}`
                                : ''}
                            </p>
                            <div className="flex flex-wrap gap-1.5 text-[10px]">
                              <DaywellStatusBadge tone="neutral" showIcon={false} label={`${pendingBackupRestore.summary.counts.tasks} tasks`} />
                              <DaywellStatusBadge tone="neutral" showIcon={false} label={`${pendingBackupRestore.summary.counts.projects} projects`} />
                              <DaywellStatusBadge tone="neutral" showIcon={false} label={`${pendingBackupRestore.summary.counts.notes} notes`} />
                              <DaywellStatusBadge tone="neutral" showIcon={false} label={`${pendingBackupRestore.summary.counts.entries} entries`} />
                            </div>
                            <p className="text-[11px] font-medium text-[var(--dw-on-warning-container)]">
                              Warning: Restoring will replace your current Web Preview browser data. Export a backup first if you want to keep recent edits.
                            </p>
                            <div className="flex items-center justify-end gap-2">
                              <DaywellButton
                                label="Cancel"
                                variant="outlined"
                                size="compact"
                                onClick={() => setPendingBackupRestore(null)}
                              />
                              <DaywellButton
                                label="Replace & Restore Backup"
                                variant="primary"
                                size="compact"
                                disabled={isBackupProcessing}
                                onClick={handleConfirmPendingBackupRestore}
                              />
                            </div>
                          </div>
                        )}
                      </DaywellCard>
                    </div>

                    {/* 4. Technical & Compatibility Details (Collapsed by Default) */}
                    <DaywellCard padding="compact" radius="lg" className="space-y-3">
                      <button
                        type="button"
                        aria-expanded={showWebBackupTechnicalDetails}
                        onClick={() => setShowWebBackupTechnicalDetails((v) => !v)}
                        className="w-full flex items-center justify-between gap-2 text-left cursor-pointer py-1"
                      >
                        <div>
                          <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                            Technical &amp; compatibility details
                          </p>
                          <p className="text-[10px] text-[var(--dw-text-muted)]">
                            Unencrypted .daywell &amp; canonical JSON exchange info
                          </p>
                        </div>
                        {showWebBackupTechnicalDetails ? (
                          <ChevronUp className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                        ) : (
                          <ChevronDown className="w-4 h-4 text-[var(--dw-text-muted)] shrink-0" />
                        )}
                      </button>

                      {showWebBackupTechnicalDetails && (
                        <div className="pt-2 border-t border-[var(--dw-divider)] space-y-3">
                          <div className="space-y-1">
                            <div className="flex items-center justify-between gap-2">
                              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                                Shared Foundation Exchange
                              </span>
                              <DaywellStatusBadge tone="success" showIcon={false} label="Active" />
                            </div>
                            <p className="text-[11px] text-[var(--dw-text-secondary)] leading-relaxed">
                              Web Preview exports canonical JSON (<code className="font-mono text-[10px]">schemaVersion: 5</code>, compatible with <code className="font-mono text-[10px]">v4..v9</code>) aligned with <code className="font-mono text-[10px]">shared_foundation/</code>. Android Daywell uses unencrypted <code className="font-mono text-[10px]">.daywell</code> JSON envelopes (<code className="font-mono text-[10px]">format_version: 2</code>) verified with a canonical SHA-256 checksum; older PBKDF2/AES-GCM encrypted backups are rejected.
                            </p>
                          </div>

                          <div className="pt-2 border-t border-[var(--dw-divider)] space-y-2">
                            <div className="flex items-center justify-between gap-2">
                              <span className="text-xs font-bold text-[var(--dw-text-primary)]">
                                Cloud Sync & Telegram Backup
                              </span>
                              <DaywellStatusBadge tone="warning" showIcon={false} label="Deprecated Prototype" />
                            </div>
                            <DeprecatedPrototypeBanner
                              areaName="Cloud Sync & Telegram Backup"
                              detail="Remote sync and Telegram destinations are static design prototypes only — Daywell operates 100% offline using local exports."
                            />
                          </div>
                        </div>
                      )}
                    </DaywellCard>
                  </div>
                );
              })()}
                </div>

                {/* Fixed Bottom Tab Bar (Exact 5 Primary Tabs: Today, Tasks, Calendar, Notes, Finance) */}
                <nav
                  role="navigation"
                  aria-label="Main Navigation"
                  className={`${
                    viewMode === 'desktop' ? 'md:hidden ' : ''
                  }absolute bottom-0 left-0 right-0 h-16 bg-[var(--dw-card)]/95 backdrop-blur-md border-t border-[var(--dw-border)] px-1 z-40 select-none flex items-center justify-center`}
                >
                  <div className="w-full grid grid-cols-5 items-center">
                    {[
                      { id: 'today' as ScreenId, aria: 'Today Dashboard', label: 'Today', icon: Calendar },
                      { id: 'tasks' as ScreenId, aria: 'Tasks', label: 'Tasks', icon: CheckCircle2 },
                      { id: 'calendar' as ScreenId, aria: 'Calendar', label: 'Calendar', icon: CalendarDays },
                      { id: 'notes' as ScreenId, aria: 'Notes & Knowledge', label: 'Notes', icon: NotebookPen },
                      { id: 'finance' as ScreenId, aria: 'Finance Ledger', label: 'Finance', icon: Wallet },
                    ].map((tab) => {
                      const IconComp = tab.icon;
                      const isSelected = activeScreen === tab.id;
                      return (
                        <button
                          key={tab.id}
                          type="button"
                          onClick={() => {
                            if (tab.id === 'tasks' && activeScreen === 'tasks' && selectedProjectId) {
                              setSelectedProjectId(null);
                            } else {
                              navigateTo(tab.id);
                            }
                          }}
                          aria-label={tab.aria}
                          aria-current={isSelected ? 'page' : undefined}
                          className="flex flex-col items-center justify-center min-h-[48px] py-1 group cursor-pointer active:scale-95 transition-transform"
                        >
                          <div
                            className={`px-2 py-1 rounded-[var(--dw-radius-full)] transition-colors ${
                              isSelected
                                ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)]'
                                : 'text-[var(--dw-text-muted)] group-hover:text-[var(--dw-text-primary)]'
                            }`}
                          >
                            <IconComp className="w-4 h-4" />
                          </div>
                          <span
                            className={`text-[10px] tracking-tight ${
                              isSelected
                                ? 'font-bold text-[var(--dw-primary)]'
                                : 'font-medium text-[var(--dw-text-muted)] group-hover:text-[var(--dw-text-primary)]'
                            }`}
                          >
                            {tab.label}
                          </span>
                        </button>
                      );
                    })}
                  </div>
                </nav>
              </div>
            </div>

            {/* SCREEN 14: QUICK CAPTURE OVERLAY (Input-First Stage 2) */}
            {isQuickCaptureOpen && (
              <div
                role="dialog"
                aria-modal="true"
                aria-label="Quick capture"
                className={`absolute inset-0 bg-black/40 backdrop-blur-xs z-50 flex flex-col ${
                  viewMode === 'desktop' ? 'items-center justify-center p-4' : 'justify-end'
                }`}
              >
                <div
                  className={`bg-[var(--dw-elevated)] border border-[var(--dw-border)] p-5 shadow-2xl space-y-4 w-full ${
                    viewMode === 'desktop'
                      ? 'max-w-lg rounded-[var(--dw-radius-xl)]'
                      : 'rounded-t-[32px] border-t'
                  }`}
                >
                  {/* Top Drag Handle & Title */}
                  {viewMode !== 'desktop' && (
                    <div className="w-10 h-1 bg-[var(--dw-border)] rounded-[var(--dw-radius-full)] mx-auto" />
                  )}
                  <div className="flex items-center justify-between pt-1">
                    <h3 className="dw-type-title text-[var(--dw-text-primary)]">Quick capture</h3>
                    <DaywellIconButton
                      label="Close Quick capture"
                      tone="muted"
                      size="compact"
                      onClick={handleAttemptCloseQuickCapture}
                      icon={<X className="w-5 h-5" />}
                    />
                  </div>

                  {/* Step 1: Immediate Input First */}
                  <div className="space-y-1">
                    <label
                      htmlFor="quick-capture-input"
                      className="dw-type-caption tracking-wider text-[var(--dw-text-muted)] uppercase"
                    >
                      WHAT&apos;S ON YOUR MIND?
                    </label>
                    <div
                      className={`p-3 bg-[var(--dw-card)] rounded-[var(--dw-radius-lg)] border-2 ${
                        quickCaptureError ? 'border-[var(--dw-error)]' : 'border-[var(--dw-primary)]'
                      } shadow-xs`}
                    >
                      <textarea
                        id="quick-capture-input"
                        rows={3}
                        autoFocus
                        value={quickCaptureInput}
                        onChange={(e) => {
                          setQuickCaptureInput(e.target.value);
                          if (quickCaptureError) setQuickCaptureError(null);
                        }}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' && !e.shiftKey) {
                            e.preventDefault();
                            handleSaveQuickCapture();
                          }
                        }}
                        placeholder="Jot down a thought, task, note, or ETB expense..."
                        className="w-full text-sm font-semibold text-[var(--dw-text-primary)] bg-transparent outline-none resize-none"
                      />
                    </div>
                    {quickCaptureError && (
                      <DaywellStatusBanner
                        tone="error"
                        message={quickCaptureError}
                        className="mt-2"
                      />
                    )}
                  </div>

                  {/* Step 2: Optional Destination Selection */}
                  <div className="space-y-2">
                    <div className="text-[11px] font-semibold text-[var(--dw-text-secondary)]">
                      Destination (optional · defaults to Inbox)
                    </div>
                    <div className="flex flex-wrap items-center gap-1.5">
                      {(
                        [
                          {
                            id: 'general',
                            label: 'Inbox',
                            icon: <InboxIcon className="w-3.5 h-3.5" />,
                          },
                          {
                            id: 'task',
                            label: 'Task',
                            icon: <CheckSquare className="w-3.5 h-3.5" />,
                          },
                          {
                            id: 'idea',
                            label: 'Idea',
                            icon: <Sparkles className="w-3.5 h-3.5" />,
                          },
                          {
                            id: 'note',
                            label: 'Note',
                            icon: <FileText className="w-3.5 h-3.5" />,
                          },
                          {
                            id: 'expense',
                            label: 'Expense',
                            icon: <Wallet className="w-3.5 h-3.5" />,
                          },
                          {
                            id: 'reminder',
                            label: 'Reminder',
                            icon: <Bell className="w-3.5 h-3.5" />,
                          },
                        ] as const
                      ).map((opt) => (
                        <button
                          key={opt.id}
                          type="button"
                          onClick={() => {
                            setQuickCaptureType(opt.id);
                            if (quickCaptureError) setQuickCaptureError(null);
                          }}
                          className={`text-xs px-3 py-1.5 rounded-[var(--dw-radius-md)] font-semibold flex items-center gap-1.5 transition-colors cursor-pointer ${
                            quickCaptureType === opt.id
                              ? 'bg-[var(--dw-primary-container)] text-[var(--dw-on-primary-container)] border border-[var(--dw-primary)]'
                              : 'bg-[var(--dw-surface-subtle)] text-[var(--dw-text-secondary)] border border-[var(--dw-border)] hover:text-[var(--dw-text-primary)]'
                          }`}
                        >
                          {opt.icon}
                          {opt.label}
                        </button>
                      ))}
                    </div>
                    <p className="text-[11px] text-[var(--dw-text-muted)]">
                      {quickCaptureType === 'general' &&
                        'Saves straight to Tasks > Inbox so you can organize it later.'}
                      {quickCaptureType === 'task' &&
                        'Stages in Tasks > Inbox without cluttering your active Tasks list.'}
                      {quickCaptureType === 'idea' &&
                        'Stages in Tasks > Inbox tagged as an Idea until you review it.'}
                      {quickCaptureType === 'note' &&
                        'Saves directly as an active Note.'}
                      {quickCaptureType === 'expense' &&
                        'Parses an ETB amount into Finance, or opens the full Expense Composer.'}
                      {quickCaptureType === 'reminder' &&
                        'Schedules an all-day Calendar reminder for today.'}
                    </p>
                  </div>

                  {/* Primary Save & Expense Composer Handoff */}
                  <div className="flex gap-2">
                    {quickCaptureType === 'expense' && (
                      <DaywellButton
                        label="Open in Composer"
                        variant="outlined"
                        disabled={isSubmittingQuickCapture || !quickCaptureInput.trim()}
                        onClick={() => {
                          const text = quickCaptureInput.trim();
                          if (!text) return;
                          const canonical = SharedStateBridge.loadCanonicalState();
                          const storedAccounts = (canonical.accounts || []) as Account[];
                          const storedCategories = (canonical.categories || []) as TransactionCategory[];
                          const etbAccounts = storedAccounts.filter((a) => isActiveVerifiedEtbAccount(a));
                          const hint = quickCaptureExpenseAccount.trim().toLowerCase();
                          const matchedAccount =
                            etbAccounts.find((a) => a.name.toLowerCase().includes(hint)) ||
                            etbAccounts[0];
                          const parsed = parseQuickCaptureExpense(
                            text,
                            matchedAccount?.id || quickCaptureExpenseAccount,
                            storedAccounts,
                            storedCategories
                          );
                          if (parsed.rejectedCurrency) {
                            setQuickCaptureError(
                              parsed.error ||
                                `Daywell Finance supports ETB only. Please enter this amount in ETB (detected ${parsed.rejectedCurrency}).`
                            );
                            return;
                          }
                          const prefillAccountId =
                            etbAccounts.find((a) => a.id === parsed.assetAccountId)?.id ||
                            matchedAccount?.id;
                          const prefillCategoryId = resolveActiveExpenseCategoryIdV7(
                            storedCategories,
                            parsed.categoryId
                          );
                          setFinanceComposerPrefill({
                            nonce: Date.now(),
                            kind: 'expense',
                            amountText: parsed.amountCents > 0 ? formatCentsAsInput(parsed.amountCents) : '',
                            description: parsed.description || text,
                            accountId: prefillAccountId,
                            categoryId: prefillCategoryId,
                          });
                          setIsQuickCaptureOpen(false);
                          setQuickCaptureInput('');
                          setQuickCaptureType('general');
                          setQuickCaptureError(null);
                          navigateTo('finance');
                        }}
                      />
                    )}
                    <DaywellButton
                      label={
                        isSubmittingQuickCapture
                          ? 'Saving...'
                          : quickCaptureType === 'note'
                          ? 'Save to Notes'
                          : quickCaptureType === 'expense'
                          ? 'Record Expense'
                          : quickCaptureType === 'reminder'
                          ? 'Add Reminder'
                          : 'Save to Inbox'
                      }
                      variant="primary"
                      fullWidth
                      isLoading={isSubmittingQuickCapture}
                      disabled={isSubmittingQuickCapture || !quickCaptureInput.trim()}
                      leadingIcon={!isSubmittingQuickCapture ? <InboxIcon className="w-4 h-4" /> : undefined}
                      onClick={() => handleSaveQuickCapture()}
                    />
                  </div>
                </div>
              </div>
            )}

            {/* Unsaved Changes Protection for Quick Capture */}
            <UnsavedChangesDialog
              isOpen={showUnsavedQuickCapture}
              title="Discard Unsaved Quick Capture?"
              description="You have typed text in Quick Capture that has not been saved yet. Discard changes?"
              onStay={() => setShowUnsavedQuickCapture(false)}
              onDiscard={() => {
                setShowUnsavedQuickCapture(false);
                setIsQuickCaptureOpen(false);
                setQuickCaptureInput('');
                setQuickCaptureType('general');
                setQuickCaptureError(null);
              }}
            />

            {/* In-App Due Task Reminder Alert Banner */}
            {dueReminderAlerts.length > 0 && (
              <div
                role="alert"
                aria-label="Due task reminder alert"
                className="absolute bottom-20 left-4 right-4 z-50"
              >
                <DaywellCard padding="compact" radius="lg" className="border-[var(--dw-primary)] shadow-lg space-y-2">
                  <div className="flex items-start justify-between gap-2">
                    <div className="flex items-start gap-2 min-w-0">
                      <Bell className="w-4 h-4 text-[var(--dw-primary)] shrink-0 mt-0.5" />
                      <div className="min-w-0">
                        <div className="text-[10px] font-bold uppercase tracking-wider text-[var(--dw-primary)]">
                          Task Reminder Due
                        </div>
                        <div className="text-xs font-bold text-[var(--dw-text-primary)] truncate">
                          {dueReminderAlerts[0].title}
                        </div>
                        <div className="text-[11px] text-[var(--dw-text-muted)]">
                          {dueReminderAlerts[0].summary}
                          {dueReminderAlerts.length > 1
                            ? ` · +${dueReminderAlerts.length - 1} more`
                            : ''}
                        </div>
                      </div>
                    </div>
                    <DaywellIconButton
                      label="Dismiss reminder alert"
                      size="compact"
                      tone="muted"
                      onClick={() =>
                        setDueReminderAlerts((prev) =>
                          prev.filter((_, idx) => idx !== 0)
                        )
                      }
                      icon={<X className="w-3.5 h-3.5" />}
                    />
                  </div>
                  <div className="flex flex-wrap items-center justify-end gap-1.5">
                    <DaywellButton
                      label="Open Task"
                      variant="outlined"
                      size="compact"
                      onClick={() => {
                        const activeAlert = dueReminderAlerts[0];
                        setDueReminderAlerts((prev) =>
                          prev.filter((item) => item.reminderId !== activeAlert.reminderId)
                        );
                        setTasksSubTab('tasks');
                        navigateTo('tasks');
                        setRequestedTaskFocus({
                          taskId: activeAlert.taskId,
                          openMode: 'details',
                          nonce: Date.now(),
                        });
                      }}
                    />
                    <DaywellButton
                      label="Complete"
                      variant="primary"
                      size="compact"
                      onClick={() => {
                        const activeAlert = dueReminderAlerts[0];
                        toggleTask(activeAlert.taskId);
                        setDueReminderAlerts((prev) =>
                          prev.filter((item) => item.reminderId !== activeAlert.reminderId)
                        );
                      }}
                    />
                  </div>
                </DaywellCard>
              </div>
            )}

            {/* Web Notification Capabilities & Shared Preferences Modal */}
            {isNotificationStatusModalOpen && (
              <div
                role="dialog"
                aria-modal="true"
                aria-label="Notifications and reminders"
                className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 backdrop-blur-xs"
                onClick={(e) => {
                  if (e.target === e.currentTarget) {
                    setIsNotificationStatusModalOpen(false);
                  }
                }}
              >
                <div className="w-full max-w-md max-h-[90vh] overflow-y-auto bg-[var(--dw-elevated)] rounded-[var(--dw-radius-xl)] p-5 shadow-2xl border border-[var(--dw-border)] space-y-3.5">
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <Bell className="w-4 h-4 text-[var(--dw-primary)]" />
                      <h2 className="dw-type-title text-[var(--dw-text-primary)]">
                        Notifications &amp; Reminders
                      </h2>
                    </div>
                    <DaywellIconButton
                      label="Close notification status"
                      size="compact"
                      tone="muted"
                      onClick={() => setIsNotificationStatusModalOpen(false)}
                      icon={<X className="w-4 h-4" />}
                    />
                  </div>

                  <div className="p-3 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] space-y-2 text-xs">
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Active task reminders</span>
                      <span className="font-bold text-[var(--dw-text-primary)]">
                        {activeTaskReminderCount}
                      </span>
                    </div>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Saved calendar reminders</span>
                      <span className="font-bold text-[var(--dw-text-primary)]">
                        {calendarEvents.filter((e) => e.hasReminder).length}
                      </span>
                    </div>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Scheduled in-tab timers</span>
                      <span className="font-bold text-[var(--dw-text-primary)]">
                        {taskRemindersService.getActiveScheduledTimerCount()}
                      </span>
                    </div>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Browser alert permission</span>
                      <DaywellStatusBadge
                        label={
                          notificationSupportStatus.permission === 'granted'
                            ? 'Granted'
                            : notificationSupportStatus.permission === 'denied'
                            ? 'Blocked'
                            : notificationSupportStatus.supported
                            ? 'Not requested'
                            : 'Unavailable'
                        }
                        tone={
                          notificationSupportStatus.permission === 'granted'
                            ? 'success'
                            : notificationSupportStatus.permission === 'denied'
                            ? 'error'
                            : 'neutral'
                        }
                        showIcon={false}
                      />
                    </div>
                    <div className="flex items-center justify-between gap-2">
                      <span className="text-[var(--dw-text-muted)]">Background delivery</span>
                      <span className="font-semibold text-[var(--dw-text-secondary)]">
                        Unsupported in Web Preview
                      </span>
                    </div>
                  </div>

                  <DaywellStatusBanner
                    tone="info"
                    title="Android Notification Delivery"
                    message="Android permissions, quiet-hours enforcement, and background notification delivery run on the Android app. Preferences saved below sync via your Daywell backup."
                  />

                  <div className="p-3 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] space-y-2.5">
                    <p className="text-xs font-bold text-[var(--dw-text-primary)]">
                      Shared categories
                    </p>
                    <div className="space-y-2">
                      {NOTIFICATION_CATEGORY_METADATA.map((cat) => {
                        const checked = isCategoryEnabled(notificationPreferences, cat.id);
                        return (
                          <label
                            key={cat.id}
                            className="flex items-center justify-between gap-2 cursor-pointer text-xs"
                          >
                            <div>
                              <p className="font-semibold text-[var(--dw-text-primary)]">
                                {cat.label}
                              </p>
                              <p className="text-[11px] text-[var(--dw-text-muted)]">
                                {cat.description}
                              </p>
                            </div>
                            <input
                              type="checkbox"
                              checked={checked}
                              onChange={(e) =>
                                handleUpdateNotificationPreferences((prev) =>
                                  setCategoryEnabled(prev, cat.id, e.target.checked)
                                )
                              }
                              className="h-4 w-4 accent-[var(--dw-primary)] shrink-0"
                            />
                          </label>
                        );
                      })}
                    </div>
                  </div>

                  <div className="p-3 bg-[var(--dw-surface-subtle)] rounded-[var(--dw-radius-md)] border border-[var(--dw-border)] space-y-2.5 text-xs">
                    <label className="flex items-center justify-between gap-2 cursor-pointer">
                      <div>
                        <p className="font-bold text-[var(--dw-text-primary)]">Quiet hours</p>
                        <p className="text-[11px] text-[var(--dw-text-muted)]">
                          Ethiopia time (UTC+3), without catch-up alert flood
                        </p>
                      </div>
                      <input
                        type="checkbox"
                        checked={notificationPreferences.quietHoursEnabled}
                        onChange={(e) =>
                          handleUpdateNotificationPreferences((prev) => ({
                            ...prev,
                            quietHoursEnabled: e.target.checked,
                          }))
                        }
                        className="h-4 w-4 accent-[var(--dw-primary)] shrink-0"
                      />
                    </label>
                    <div className="grid grid-cols-2 gap-2">
                      <label className="space-y-1">
                        <span className="text-[11px] text-[var(--dw-text-muted)] block">
                          Start time
                        </span>
                        <input
                          type="time"
                          value={notificationPreferences.quietHoursStart}
                          onChange={(e) =>
                            handleUpdateNotificationPreferences((prev) => ({
                              ...prev,
                              quietHoursStart: e.target.value,
                            }))
                          }
                          className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)] text-xs"
                        />
                      </label>
                      <label className="space-y-1">
                        <span className="text-[11px] text-[var(--dw-text-muted)] block">
                          End time
                        </span>
                        <input
                          type="time"
                          value={notificationPreferences.quietHoursEnd}
                          onChange={(e) =>
                            handleUpdateNotificationPreferences((prev) => ({
                              ...prev,
                              quietHoursEnd: e.target.value,
                            }))
                          }
                          className="w-full px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)] text-xs"
                        />
                      </label>
                    </div>
                    <label className="flex items-center justify-between gap-2 pt-1 border-t border-[var(--dw-border)]">
                      <div>
                        <p className="font-bold text-[var(--dw-text-primary)]">
                          Finance daily reminder
                        </p>
                        <p className="text-[11px] text-[var(--dw-text-muted)]">
                          Default 20:00 (Africa/Addis_Ababa) · Synced preference; delivered on Android
                        </p>
                      </div>
                      <input
                        type="time"
                        value={notificationPreferences.financeReminderTime}
                        onChange={(e) =>
                          handleUpdateNotificationPreferences((prev) => ({
                            ...prev,
                            financeReminderTime: e.target.value,
                          }))
                        }
                        className="px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)] text-xs"
                      />
                    </label>
                    <label className="flex items-center justify-between gap-2 pt-1 border-t border-[var(--dw-border)]">
                      <div>
                        <p className="font-bold text-[var(--dw-text-primary)]">
                          Daily Rhythm reminder
                        </p>
                        <p className="text-[11px] text-[var(--dw-text-muted)]">
                          Default 08:00 (Africa/Addis_Ababa) · Synced preference; Android notification delivery is unavailable in Web Preview
                        </p>
                      </div>
                      <input
                        type="time"
                        value={notificationPreferences.dailyRhythmReminderTime}
                        onChange={(e) =>
                          handleUpdateNotificationPreferences((prev) => ({
                            ...prev,
                            dailyRhythmReminderTime: e.target.value,
                          }))
                        }
                        className="px-2 py-1.5 rounded-[var(--dw-radius-sm)] border border-[var(--dw-border)] bg-[var(--dw-card)] text-[var(--dw-text-primary)] text-xs"
                      />
                    </label>
                  </div>

                  <p className="text-[11px] text-[var(--dw-text-muted)] leading-relaxed">
                    {notificationSupportStatus.capabilityNote}
                  </p>

                  <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
                    {notificationSupportStatus.supported &&
                      notificationSupportStatus.permission === 'default' && (
                        <DaywellButton
                          label="Allow Browser Alerts"
                          variant="outlined"
                          size="compact"
                          onClick={() => {
                            void (async () => {
                              await taskRemindersService.requestWebNotificationPermission();
                              setNotificationSupportStatus(
                                taskRemindersService.getWebNotificationSupportStatus()
                              );
                            })();
                          }}
                        />
                      )}
                    <DaywellButton
                      label="Open Task Reminders"
                      variant="primary"
                      size="compact"
                      onClick={() => {
                        setIsNotificationStatusModalOpen(false);
                        setTasksSubTab('tasks');
                        navigateTo('tasks');
                      }}
                    />
                  </div>
                </div>
              </div>
            )}

            {/* Today Dashboard Reusable Finance Transaction Detail Modal */}
            {activeScreen === 'today' && todayInspectEntryId !== null && (
              <FinanceTransactionDetailModal
                isOpen={true}
                entryId={todayInspectEntryId}
                onClose={() => {
                  setTodayConfirmState(null);
                  setTodayInspectEntryId(null);
                }}
                accounts={todayFinanceSummary.accounts}
                entries={todayFinanceSummary.entries}
                postings={todayFinanceSummary.postings}
                categories={todayFinanceSummary.categories}
                parties={todayFinanceSummary.parties}
                debts={todayFinanceSummary.debts}
                allocations={todayFinanceSummary.allocations}
                commitments={todayFinanceSummary.commitments}
                commitmentSettlements={todayFinanceSummary.commitmentSettlements}
                smsDrafts={todayFinanceSummary.smsDrafts}
                simpleTransactions={todayFinanceSummary.simpleTransactions}
                onOpenComposer={(kind, correctedFromEntryId, prefill) => {
                  const nonce = ++financeRequestNonceRef.current + Date.now();
                  setTodayConfirmState(null);
                  setTodayInspectEntryId(null);
                  setFinanceComposerPrefill({
                    nonce,
                    kind,
                    correctedFromEntryId,
                    ...prefill,
                  });
                  setRequestedFinanceTab({ tab: 'transactions', nonce });
                  navigateTo('finance');
                }}
                onVoidEntry={voidJournalEntryFromCanonicalStorage}
                onRestoreEntry={unvoidJournalEntryFromCanonicalStorage}
                onRefundExpense={refundExpenseFromCanonicalStorage}
                onOpenSmsDrafts={() => {
                  const nonce = ++financeRequestNonceRef.current + Date.now();
                  setTodayConfirmState(null);
                  setTodayInspectEntryId(null);
                  setRequestedFinanceTab({
                    tab: 'transactions',
                    openSmsDraftsNonce: nonce,
                    nonce,
                  });
                  navigateTo('finance');
                }}
                onOpenPeopleBalances={(focus) => {
                  const nonce = ++financeRequestNonceRef.current + Date.now();
                  setTodayConfirmState(null);
                  setTodayInspectEntryId(null);
                  setRequestedFinanceTab({
                    tab: 'plan',
                    peopleFocus: focus,
                    nonce,
                  });
                  navigateTo('finance');
                }}
                onAssignDebtParty={assignDebtPartyFromCanonicalStorage}
                onCreateParty={createPartyFromCanonicalStorage}
                onSettleDebt={settleDebtFromCanonicalStorage}
                onUpdateDebtMetadata={updateDebtMetadataFromCanonicalStorage}
                onRequestConfirm={(title, message, confirmLabel, tone, onConfirm) => {
                  setTodayConfirmState({ title, message, confirmLabel, tone, onConfirm });
                }}
              />
            )}

            {activeScreen === 'today' && todayConfirmState && (
              <DaywellConfirmationDialog
                isOpen={true}
                title={todayConfirmState.title}
                description={todayConfirmState.message}
                confirmLabel={todayConfirmState.confirmLabel}
                destructive={todayConfirmState.tone === 'danger'}
                onCancel={() => setTodayConfirmState(null)}
                onConfirm={() => {
                  const fn = todayConfirmState.onConfirm;
                  setTodayConfirmState(null);
                  fn();
                }}
              />
            )}

            {/* Toast Notification */}
            {quickCaptureToast && (
              <div
                role="status"
                aria-live="polite"
                className="absolute top-12 left-6 right-6 p-3 bg-[var(--dw-primary-brand)] text-white rounded-[var(--dw-radius-lg)] text-xs font-semibold shadow-lg text-center z-50"
              >
                {quickCaptureToast}
              </div>
            )}
          </div>
        </div>
      </main>
    </div>
  );
}
