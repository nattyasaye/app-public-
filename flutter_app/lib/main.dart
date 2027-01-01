import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/date/shared_date.dart';
import 'core/theme/daywell_theme.dart';
import 'domain/calendar/calendar_models.dart';
import 'domain/calendar/calendar_reminder_engine.dart';
import 'domain/finance/finance_sms_models.dart';
import 'domain/notifications/notification_models.dart';
import 'ui/app_state.dart';
import 'ui/screens/backup_view.dart';
import 'ui/screens/calendar_view.dart';
import 'ui/screens/daily_rhythm/daily_rhythm_screen.dart';
import 'ui/screens/dashboard_view.dart';
import 'ui/screens/finance/finance_composer_sheet.dart';
import 'ui/screens/finance/finance_formatters.dart';
import 'ui/screens/finance/people_balances_workspace.dart'
    show PeopleBalancesFocusRequest;
import 'ui/screens/finance_view.dart';
import 'ui/screens/more_view.dart';
import 'ui/screens/notes_view.dart';
import 'ui/screens/notifications_settings_screen.dart';
import 'ui/screens/projects/projects_workspace_screen.dart';
import 'ui/screens/tasks_view.dart';
import 'ui/shell/daywell_app_shell.dart';
import 'ui/shell/daywell_shell_routes.dart';
import 'ui/shell/daywell_shell_status_view.dart';
import 'ui/shell/daywell_theme_controller.dart';
import 'ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'ui/widgets/notes/daywell_appflowy_theme.dart';
import 'ui/widgets/quick_capture_dialog.dart';
import 'ui/widgets/shared_ui_widgets.dart';

typedef DaywellAppShell = MainDaywellScreen;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DaywellApp());
}

@pragma('vm:entry-point')
Future<void> smsBackgroundScanMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppStateManager.runHeadlessBackgroundSmsScan();
}

@pragma('vm:entry-point')
Future<void> smsBackgroundImmediateProcessMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppStateManager.runHeadlessIncomingSmsProcess();
}

class DaywellApp extends StatefulWidget {
  final ThemeMode themeMode;
  final DaywellThemeController? themeController;
  final AppStateManager? stateManager;
  final DaywellShellController? shellController;
  final Future<void> Function()? onExitApp;

  const DaywellApp({
    super.key,
    this.themeMode = ThemeMode.system,
    this.themeController,
    this.stateManager,
    this.shellController,
    this.onExitApp,
  }) : assert(
          themeController == null || themeMode == ThemeMode.system,
          'Pass either themeMode or themeController to DaywellApp, not a non-system themeMode together with themeController.',
        );

  @override
  State<DaywellApp> createState() => _DaywellAppState();
}

class _DaywellAppState extends State<DaywellApp> {
  late DaywellThemeController _themeController;
  late bool _ownsThemeController;

  @override
  void initState() {
    super.initState();
    _ownsThemeController = widget.themeController == null;
    _themeController = widget.themeController ??
        DaywellThemeController(initialMode: widget.themeMode);
  }

  @override
  void didUpdateWidget(covariant DaywellApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.themeController != oldWidget.themeController) {
      if (_ownsThemeController) {
        _themeController.dispose();
      }
      _ownsThemeController = widget.themeController == null;
      _themeController = widget.themeController ??
          DaywellThemeController(initialMode: widget.themeMode);
    } else if (_ownsThemeController &&
        widget.themeMode != oldWidget.themeMode) {
      _themeController.setThemeMode(widget.themeMode);
    }
  }

  @override
  void dispose() {
    if (_ownsThemeController) {
      _themeController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _themeController,
      builder: (BuildContext context, Widget? _) {
        return MaterialApp(
          title: 'Daywell',
          debugShowCheckedModeBanner: false,
          themeMode: _themeController.themeMode,
          theme: DaywellTheme.light,
          darkTheme: DaywellTheme.dark,
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            DaywellAppFlowyEditorLocalizationsDelegate(),
          ],
          supportedLocales: const [
            Locale('en', 'US'),
            Locale('am', 'ET'),
          ],
          home: MainDaywellScreen(
            stateManager: widget.stateManager,
            shellController: widget.shellController,
            themeController: _themeController,
            onExitApp: widget.onExitApp,
          ),
        );
      },
    );
  }
}

class MainDaywellScreen extends StatefulWidget {
  final AppStateManager? stateManager;
  final DaywellShellController? shellController;
  final DaywellThemeController? themeController;
  final Future<void> Function()? onExitApp;

  const MainDaywellScreen({
    super.key,
    this.stateManager,
    this.shellController,
    this.themeController,
    this.onExitApp,
  });

  @override
  State<MainDaywellScreen> createState() => _MainDaywellScreenState();
}

class _MainDaywellScreenState extends State<MainDaywellScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _quickCaptureChannel =
      MethodChannel('com.example.personalmanagement/quick_capture');

  late AppStateManager _state;
  late bool _ownsState;
  late DaywellShellController _shellController;
  late bool _ownsShellController;
  late DaywellThemeController _themeController;
  late bool _ownsThemeController;

  bool _lastInitialized = false;
  String? _lastInitializationError;
  int _lastDatabaseEpoch = 0;

  // Cold-start and duplicate-dialog guard state for Quick Capture & shared text
  bool _pendingQuickCapture = false;
  final List<String> _pendingSharedTexts = <String>[];
  bool _isQuickCaptureDialogOpen = false;
  String? _activeQuickCaptureText;
  bool _drainScheduled = false;
  bool _isRecoveryBusy = false;
  String? _recoveryNotice;
  ({String taskId, int nonce})? _requestedTaskFocus;
  int _taskFocusNonce = 0;
  ({String eventId, int nonce})? _requestedCalendarEventFocus;
  int _calendarEventFocusNonce = 0;
  ({String noteId, int nonce})? _requestedNoteFocus;
  int _noteFocusNonce = 0;
  ({int tabIndex, int nonce})? _requestedTasksSubTab;
  int _tasksSubTabNonce = 0;
  ({int tabIndex, int nonce})? _requestedFinanceTab;
  int _financeTabNonce = 0;
  PeopleBalancesFocusRequest? _requestedFinancePeopleFocus;
  int _financePeopleFocusNonce = 0;
  bool _isDashboardTransactionDetailOpen = false;
  int? _requestedFinanceVoidedNonce;
  int? _requestedFinanceSmsDraftsNonce;
  int _financeSmsDraftsNonce = 0;
  int? _requestedFinanceDailyReviewNonce;
  int _financeDailyReviewNonce = 0;
  int _financeVoidedNonceCounter = 0;
  ({String filter, int nonce})? _requestedProjectsFilter;
  int _projectsFilterNonce = 0;
  Future<bool> Function()? _flushNotesPendingEdits;
  DaywellTabId _lastShellTab = DaywellTabId.today;
  bool _lastShellHasSecondary = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsState = widget.stateManager == null;
    _state = widget.stateManager ?? AppStateManager();
    _lastInitialized = _state.isInitialized;
    _lastInitializationError = _state.initializationError;
    _lastDatabaseEpoch = _state.databaseEpoch;
    _state.addListener(_onInitializationStateChanged);
    _state.notificationsController.addListener(_onNotificationsChanged);

    _ownsShellController = widget.shellController == null;
    _shellController = widget.shellController ?? DaywellShellController();
    _lastShellTab = _shellController.currentTab;
    _lastShellHasSecondary = _shellController.hasSecondaryRoute;
    _shellController.addListener(_onShellNavigationChanged);

    _ownsThemeController = widget.themeController == null;
    _themeController = widget.themeController ?? DaywellThemeController();

    unawaited(_state.initialize());
    _setupMethodChannelListener();
    unawaited(_checkInitialIntentTriggers());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        mounted &&
        _state.isInitialized &&
        !_state.isDisposed) {
      final flush = _flushNotesPendingEdits;
      if (flush != null) {
        unawaited(flush());
      } else {
        unawaited(_state.flushPendingNotesEdits());
      }
    }
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _state.isInitialized &&
        !_state.isDisposed) {
      unawaited(_state.notificationsController.refreshPermissionStatus());
      _state.refreshDailyRhythmForCurrentDate();
      unawaited(_state.tasksController.syncTaskReminders());
      unawaited(_state.calendarController.reconcileReminders());
      unawaited(_state.syncFinanceDailyReminder());
      unawaited(_state.syncDailyRhythmReminder());
      unawaited(
        _state.financeController.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appResume,
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant MainDaywellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stateManager != oldWidget.stateManager) {
      _state.removeListener(_onInitializationStateChanged);
      _state.notificationsController.removeListener(_onNotificationsChanged);
      if (_ownsState) {
        _state.dispose();
      }
      _ownsState = widget.stateManager == null;
      _state = widget.stateManager ?? AppStateManager();
      _lastInitialized = _state.isInitialized;
      _lastInitializationError = _state.initializationError;
      _lastDatabaseEpoch = _state.databaseEpoch;
      _state.addListener(_onInitializationStateChanged);
      _state.notificationsController.addListener(_onNotificationsChanged);
      unawaited(_state.initialize());
      if (_state.isInitialized) {
        _scheduleDrainPendingQuickCapture();
        _drainPendingNotificationTapRoute();
      }
    }

    if (widget.shellController != oldWidget.shellController) {
      _shellController.removeListener(_onShellNavigationChanged);
      if (_ownsShellController) {
        _shellController.dispose();
      }
      _ownsShellController = widget.shellController == null;
      _shellController = widget.shellController ?? DaywellShellController();
      _lastShellTab = _shellController.currentTab;
      _lastShellHasSecondary = _shellController.hasSecondaryRoute;
      _shellController.addListener(_onShellNavigationChanged);
    }

    if (widget.themeController != oldWidget.themeController) {
      if (_ownsThemeController) {
        _themeController.dispose();
      }
      _ownsThemeController = widget.themeController == null;
      _themeController = widget.themeController ?? DaywellThemeController();
    }
  }

  void _onShellNavigationChanged() {
    final nextTab = _shellController.currentTab;
    final nextHasSecondary = _shellController.hasSecondaryRoute;
    final leftNotesTab = _lastShellTab == DaywellTabId.notes &&
        (nextTab != DaywellTabId.notes ||
            (!_lastShellHasSecondary && nextHasSecondary));
    final leftFinanceTab = _lastShellTab == DaywellTabId.finance &&
        (nextTab != DaywellTabId.finance ||
            (!_lastShellHasSecondary && nextHasSecondary));
    _lastShellTab = nextTab;
    _lastShellHasSecondary = nextHasSecondary;
    if (leftFinanceTab && _requestedFinancePeopleFocus != null) {
      setState(() {
        _requestedFinancePeopleFocus = null;
      });
    }
    if (leftNotesTab) {
      final flush = _flushNotesPendingEdits;
      if (flush != null) {
        unawaited(flush());
      } else {
        unawaited(_state.flushPendingNotesEdits());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _quickCaptureChannel.setMethodCallHandler(null);
    _state.removeListener(_onInitializationStateChanged);
    _state.notificationsController.removeListener(_onNotificationsChanged);
    _shellController.removeListener(_onShellNavigationChanged);
    if (_ownsState) {
      _state.dispose();
    }
    if (_ownsShellController) {
      _shellController.dispose();
    }
    if (_ownsThemeController) {
      _themeController.dispose();
    }
    super.dispose();
  }

  /// Isolates shell rebuilds strictly to initialization, database rebind/restore,
  /// and error transitions so routine domain mutations do not rebuild navigation chrome.
  void _onInitializationStateChanged() {
    final nextInitialized = _state.isInitialized;
    final nextError = _state.initializationError;
    final nextDatabaseEpoch = _state.databaseEpoch;
    if (nextInitialized != _lastInitialized ||
        nextError != _lastInitializationError ||
        nextDatabaseEpoch != _lastDatabaseEpoch) {
      _lastInitialized = nextInitialized;
      _lastInitializationError = nextError;
      _lastDatabaseEpoch = nextDatabaseEpoch;
      if (mounted) {
        setState(() {});
      }
    }
    if (nextInitialized) {
      _scheduleDrainPendingQuickCapture();
      _drainPendingNotificationTapRoute();
    }
  }

  void _onNotificationsChanged() {
    if (!mounted || !_state.isInitialized || _state.isDisposed) return;
    _drainPendingNotificationTapRoute();
  }

  void _drainPendingNotificationTapRoute() {
    if (!mounted || !_state.isInitialized || _state.isDisposed) return;
    final route = _state.notificationsController.consumePendingTapRoute();
    if (route == null) return;
    switch (route.category) {
      case NotificationCategory.tasks:
        if (route.targetId.isNotEmpty) {
          setState(() {
            _requestedTaskFocus = (
              taskId: route.targetId,
              nonce: ++_taskFocusNonce,
            );
          });
        }
        _shellController.selectTab(DaywellTabId.tasks);
      case NotificationCategory.calendar:
        if (route.targetId.isNotEmpty) {
          CalendarEventEntity? matched;
          for (final evt in _state.calendarController.state.events) {
            if (evt.id == route.targetId) {
              matched = evt;
              break;
            }
          }
          if (matched != null) {
            final focusDate = CalendarReminderEngine.nextOccurrenceDateForEvent(
                  matched,
                  nowUtc: EthiopiaClock.nowUtc(),
                ) ??
                matched.startDate;
            _state.calendarController.openDateFromNavigation(focusDate);
            setState(() {
              _requestedCalendarEventFocus = (
                eventId: route.targetId,
                nonce: ++_calendarEventFocusNonce,
              );
            });
          }
        }
        _shellController.selectTab(DaywellTabId.calendar);
      case NotificationCategory.finance:
        final isDailyClose = route.targetType == 'daily_close' ||
            route.targetId == 'daily_close';
        setState(() {
          _requestedFinanceTab = (
            tabIndex: isDailyClose ? 1 : 0,
            nonce: ++_financeTabNonce,
          );
          if (isDailyClose) {
            _requestedFinanceDailyReviewNonce = ++_financeDailyReviewNonce;
          }
        });
        _shellController.selectTab(DaywellTabId.finance);
      case NotificationCategory.smsDrafts:
        setState(() {
          _requestedFinanceTab = (
            tabIndex: 0,
            nonce: ++_financeTabNonce,
          );
          _requestedFinanceSmsDraftsNonce = ++_financeSmsDraftsNonce;
        });
        _shellController.selectTab(DaywellTabId.finance);
      case NotificationCategory.dailyRhythm:
        _shellController.openSecondaryRouteOnTab(
          DaywellTabId.today,
          DaywellSecondaryRoute.dailyRhythm,
        );
    }
  }

  void _setupMethodChannelListener() {
    _quickCaptureChannel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onQuickCaptureTriggered') {
        _openQuickCapture();
      } else if (call.method == 'onTextShared') {
        final text = call.arguments as String?;
        if (text != null && text.isNotEmpty) {
          _openQuickCapture(initialText: text);
        }
      }
    });
  }

  Future<void> _checkInitialIntentTriggers() async {
    try {
      final isTriggered = await _quickCaptureChannel
          .invokeMethod<bool>('checkQuickCaptureTrigger');
      if (!mounted) return;
      if (isTriggered == true) {
        _openQuickCapture();
      }
      final sharedText =
          await _quickCaptureChannel.invokeMethod<String?>('getSharedText');
      if (!mounted) return;
      if (sharedText != null && sharedText.isNotEmpty) {
        _openQuickCapture(initialText: sharedText);
      }
    } catch (_) {}
  }

  void _openQuickCapture({String? initialText}) {
    if (!mounted) return;

    if (initialText != null && initialText.isNotEmpty) {
      // Avoid duplicating an identical shared-text payload already shown or queued.
      final alreadyActive =
          _isQuickCaptureDialogOpen && _activeQuickCaptureText == initialText;
      final alreadyQueued = _pendingSharedTexts.contains(initialText);
      if (!alreadyActive && !alreadyQueued) {
        _pendingSharedTexts.add(initialText);
      }
    } else if (!_isQuickCaptureDialogOpen && _pendingSharedTexts.isEmpty) {
      _pendingQuickCapture = true;
    }

    _scheduleDrainPendingQuickCapture();
  }

  void _scheduleDrainPendingQuickCapture() {
    if (!mounted || !_state.isInitialized || _isQuickCaptureDialogOpen) {
      return;
    }
    if (!_pendingQuickCapture && _pendingSharedTexts.isEmpty) {
      return;
    }
    if (_drainScheduled) return;
    _drainScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drainScheduled = false;
      _drainPendingQuickCapture();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _drainPendingQuickCapture() {
    if (!mounted || !_state.isInitialized || _isQuickCaptureDialogOpen) {
      return;
    }

    final String? candidateText =
        _pendingSharedTexts.isNotEmpty ? _pendingSharedTexts.first : null;
    if (candidateText == null && !_pendingQuickCapture) {
      return;
    }

    _isQuickCaptureDialogOpen = true;
    _activeQuickCaptureText = candidateText;

    final Future<void> dialogFuture = showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => QuickCaptureDialog(
        state: _state,
        controller: _state.inboxController,
        initialText: candidateText,
        onOpenExpenseComposer: _openExpenseInFinanceComposer,
      ),
    );

    if (candidateText != null && _pendingSharedTexts.isNotEmpty) {
      _pendingSharedTexts.removeAt(0);
    }
    _pendingQuickCapture = false;

    unawaited(
      dialogFuture.whenComplete(() {
        _isQuickCaptureDialogOpen = false;
        _activeQuickCaptureText = null;
        if (mounted) {
          _scheduleDrainPendingQuickCapture();
        }
      }),
    );
  }

  void _openExpenseInFinanceComposer(String rawText) {
    if (!mounted) return;
    final parsed = AppStateManager.parseQuickCaptureExpense(rawText);
    final initialDesc = parsed?.description ?? rawText.trim();
    final initialAmount = parsed != null
        ? FinanceUiFormatters.formatCentsAsInput(parsed.amountCents)
        : null;

    _shellController.selectTab(DaywellTabId.finance);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        FinanceComposerSheet.show(
          context,
          controller: _state.financeController,
          initialMode: FinanceComposerMode.expense,
          initialDescription: initialDesc.isEmpty ? null : initialDesc,
          initialAmountText: initialAmount,
        ),
      );
    });
  }

  Future<void> _openDashboardTransactionDetail(String entryId) async {
    if (!mounted || _isDashboardTransactionDetailOpen) return;
    _isDashboardTransactionDetailOpen = true;
    try {
      await FinanceTransactionDetailSheet.show(
        context,
        controller: _state.financeController,
        initialEntryId: entryId,
        onOpenSmsDrafts: () {
          if (!mounted) return;
          setState(() {
            _requestedFinancePeopleFocus = null;
            _requestedFinanceTab = (
              tabIndex: 0,
              nonce: ++_financeTabNonce,
            );
            _requestedFinanceSmsDraftsNonce = ++_financeSmsDraftsNonce;
          });
          _shellController.selectTab(DaywellTabId.finance);
        },
        onOpenPeopleBalances: ({String? partyId, String? debtId}) {
          if (!mounted) return;
          setState(() {
            _requestedFinanceTab = null;
            _requestedFinancePeopleFocus = (
              partyId: partyId,
              debtId: debtId,
              nonce: ++_financePeopleFocusNonce,
            );
          });
          _shellController.selectTab(DaywellTabId.finance);
        },
      );
    } finally {
      _isDashboardTransactionDetailOpen = false;
    }
  }

  Widget _buildTabPage(DaywellTabId tab) {
    switch (tab) {
      case DaywellTabId.today:
        return DashboardView(
          state: _state,
          onOpenQuickCapture: () => _openQuickCapture(),
          onSelectTab: _shellController.selectTab,
          onOpenTasksSubTab: (int tabIndex) {
            setState(() {
              _requestedTasksSubTab = (
                tabIndex: tabIndex,
                nonce: ++_tasksSubTabNonce,
              );
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenFinanceTab: (int tabIndex) {
            setState(() {
              _requestedFinancePeopleFocus = null;
              _requestedFinanceTab = (
                tabIndex: tabIndex,
                nonce: ++_financeTabNonce,
              );
            });
            _shellController.selectTab(DaywellTabId.finance);
          },
          onOpenFinanceTransaction: (String entryId) {
            unawaited(_openDashboardTransactionDetail(entryId));
          },
          onOpenNote: (String noteId) {
            setState(() {
              _requestedNoteFocus = (noteId: noteId, nonce: ++_noteFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.notes);
          },
          onOpenBackup: () =>
              _shellController.openSecondaryRoute(DaywellSecondaryRoute.backup),
          onOpenProjects: () {
            setState(() {
              _requestedProjectsFilter = (
                filter: 'all',
                nonce: ++_projectsFilterNonce,
              );
            });
            _shellController.openSecondaryRoute(
              DaywellSecondaryRoute.projects,
            );
          },
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
          onOpenDailyRhythm: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.dailyRhythm,
          ),
        );
      case DaywellTabId.tasks:
        return TasksView(
          state: _state,
          controller: _state.tasksController,
          projectsController: _state.projectsController,
          inboxController: _state.inboxController,
          notesController: _state.notesController,
          calendarController: _state.calendarController,
          requestedTaskFocus: _requestedTaskFocus,
          requestedSubTab: _requestedTasksSubTab,
          shellController: _shellController,
          onOpenCalendarDate: (CalendarDate date) {
            _state.calendarController.openDateFromNavigation(date);
            _shellController.selectTab(DaywellTabId.calendar);
          },
          onOpenNote: (String noteId) {
            setState(() {
              _requestedNoteFocus = (noteId: noteId, nonce: ++_noteFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.notes);
          },
          onOpenQuickCapture: () => _openQuickCapture(),
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
        );
      case DaywellTabId.calendar:
        return CalendarView(
          calendarController: _state.calendarController,
          tasksController: _state.tasksController,
          projectsController: _state.projectsController,
          dailyRhythmController: _state.dailyRhythmController,
          notesController: _state.notesController,
          shellController: _shellController,
          requestedEventFocus: _requestedCalendarEventFocus,
          onOpenTasks: () => _shellController.selectTab(DaywellTabId.tasks),
          onOpenTask: (String taskId) {
            setState(() {
              _requestedTaskFocus = (taskId: taskId, nonce: ++_taskFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenNote: (String noteId) {
            setState(() {
              _requestedNoteFocus = (noteId: noteId, nonce: ++_noteFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.notes);
          },
          onOpenQuickCapture: () => _openQuickCapture(),
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
        );
      case DaywellTabId.notes:
        return NotesView(
          state: _state,
          controller: _state.notesController,
          tasksController: _state.tasksController,
          projectsController: _state.projectsController,
          calendarController: _state.calendarController,
          requestedNoteFocus: _requestedNoteFocus,
          shellController: _shellController,
          onRegisterPendingSaveFlush: (handler) {
            _flushNotesPendingEdits = handler;
          },
          onOpenTask: (String taskId) {
            setState(() {
              _requestedTaskFocus = (taskId: taskId, nonce: ++_taskFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenCalendarEvent: (CalendarEventEntity event) {
            _state.calendarController.openDateFromNavigation(event.startDate);
            _shellController.selectTab(DaywellTabId.calendar);
          },
          onOpenQuickCapture: () => _openQuickCapture(),
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
        );
      case DaywellTabId.finance:
        return FinanceView(
          state: _state,
          controller: _state.financeController,
          dailyRhythmController: _state.dailyRhythmController,
          requestedTab: _requestedFinanceTab,
          requestedShowVoidedNonce: _requestedFinanceVoidedNonce,
          requestedSmsDraftsNonce: _requestedFinanceSmsDraftsNonce,
          requestedDailyReviewNonce: _requestedFinanceDailyReviewNonce,
          requestedPeopleFocus: _requestedFinancePeopleFocus,
          onDailyReviewPopoverVisibilityChanged:
              _state.setDailyFinanceReviewPopoverVisible,
          shellController: _shellController,
          onOpenQuickCapture: () => _openQuickCapture(),
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
        );
    }
  }

  Widget _buildSecondaryRoute(DaywellSecondaryRoute route) {
    switch (route) {
      case DaywellSecondaryRoute.projects:
        return ProjectsWorkspaceScreen(
          projectsController: _state.projectsController,
          tasksController: _state.tasksController,
          notesController: _state.notesController,
          requestedFilter: _requestedProjectsFilter,
          onBack: _shellController.handleBackNavigation,
          onOpenNote: (String noteId) {
            setState(() {
              _requestedNoteFocus = (noteId: noteId, nonce: ++_noteFocusNonce);
            });
            _shellController.selectTab(DaywellTabId.notes);
          },
          onOpenTasks: () {
            setState(() {
              _requestedTasksSubTab = (tabIndex: 0, nonce: ++_tasksSubTabNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenQuickCapture: () => _openQuickCapture(),
          onOpenMore: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.more,
          ),
        );
      case DaywellSecondaryRoute.more:
        return MoreView(
          state: _state,
          onSelectTab: _shellController.selectTab,
          onOpenProjects: () {
            setState(() {
              _requestedProjectsFilter = (
                filter: 'all',
                nonce: ++_projectsFilterNonce,
              );
            });
            _shellController.openSecondaryRoute(
              DaywellSecondaryRoute.projects,
            );
          },
          onOpenInbox: () {
            _state.tasksController.openDashboardFilter(viewFilter: 'inbox');
            setState(() {
              _requestedTasksSubTab = (tabIndex: 0, nonce: ++_tasksSubTabNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenNotesTrash: () {
            _state.notesController.setSectionFilter('trash');
            _shellController.selectTab(DaywellTabId.notes);
          },
          onOpenArchivedTasks: () {
            _state.tasksController.openDashboardFilter(viewFilter: 'archived');
            setState(() {
              _requestedTasksSubTab = (tabIndex: 0, nonce: ++_tasksSubTabNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenArchivedProjects: () {
            setState(() {
              _requestedProjectsFilter = (
                filter: 'archived',
                nonce: ++_projectsFilterNonce,
              );
            });
            _shellController.openSecondaryRoute(
              DaywellSecondaryRoute.projects,
            );
          },
          onOpenVoidedFinance: () {
            setState(() {
              _requestedFinanceTab = (
                tabIndex: 1,
                nonce: ++_financeTabNonce,
              );
              _requestedFinanceVoidedNonce = ++_financeVoidedNonceCounter;
            });
            _shellController.selectTab(DaywellTabId.finance);
          },
          onOpenFinancePreferences: () {
            setState(() {
              _requestedFinanceTab = (
                tabIndex: 4,
                nonce: ++_financeTabNonce,
              );
            });
            _shellController.selectTab(DaywellTabId.finance);
          },
          onOpenNotificationsSettings: () =>
              _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.notifications,
          ),
          onOpenBackup: () => _shellController.openSecondaryRoute(
            DaywellSecondaryRoute.backup,
          ),
          onOpenQuickCapture: () => _openQuickCapture(),
          onBack: _shellController.handleBackNavigation,
          themeController: _themeController,
        );
      case DaywellSecondaryRoute.backup:
        return BackupView(
          state: _state,
          onBack: _shellController.handleBackNavigation,
        );
      case DaywellSecondaryRoute.notifications:
        return NotificationsSettingsScreen(
          controller: _state.notificationsController,
          onBack: _shellController.handleBackNavigation,
          onOpenTaskReminders: () =>
              _shellController.selectTab(DaywellTabId.tasks),
        );
      case DaywellSecondaryRoute.dailyRhythm:
        return DailyRhythmScreen(
          state: _state,
          onBack: _shellController.handleBackNavigation,
          onOpenTasksToday: () {
            setState(() {
              _requestedTasksSubTab = (tabIndex: 0, nonce: ++_tasksSubTabNonce);
            });
            _shellController.selectTab(DaywellTabId.tasks);
          },
          onOpenFinance: () {
            setState(() {
              _requestedFinancePeopleFocus = null;
              _requestedFinanceTab = (
                tabIndex: 1,
                nonce: ++_financeTabNonce,
              );
            });
            _shellController.selectTab(DaywellTabId.finance);
          },
          onOpenCalendarDate: (CalendarDate date) {
            _state.calendarController.openDateFromNavigation(date);
            _shellController.selectTab(DaywellTabId.calendar);
          },
        );
    }
  }

  Future<void> _handleRecoveryRawExport() async {
    if (_isRecoveryBusy) return;
    setState(() {
      _isRecoveryBusy = true;
      _recoveryNotice = null;
    });
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final exportRoot = Directory(p.join(docsDir.path, 'daywell_recovery'));
      final result = await _state.exportRawRecoveryBundle(exportRoot);
      if (!mounted) return;
      setState(() {
        _isRecoveryBusy = false;
        _recoveryNotice =
            'Verified cold backup (${result.entries.length} files, '
            'SHA-256 checked) saved to:\n${result.bundleDirectoryPath}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRecoveryBusy = false;
        _recoveryNotice = 'Raw export failed (live files untouched): $e';
      });
    }
  }

  Future<void> _handleRecoveryBackupRestore() async {
    if (_isRecoveryBusy) return;
    final payloadCtrl = TextEditingController();
    bool confirmedQuarantine = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Restore .daywell Backup'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'This will quarantine the damaged local database '
                      'files before importing your unencrypted backup. '
                      'Legacy encrypted backups are no longer supported.',
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: payloadCtrl,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Backup JSON (.daywell)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: confirmedQuarantine,
                      onChanged: (val) => setDialogState(
                        () => confirmedQuarantine = val ?? false,
                      ),
                      title: const Text(
                        'I understand damaged database files will be moved '
                        'to quarantine before restore.',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: confirmedQuarantine
                      ? () => Navigator.of(ctx).pop(true)
                      : null,
                  child: const Text('Quarantine & Restore'),
                ),
              ],
            );
          },
        );
      },
    );

    final payload = payloadCtrl.text.trim();
    payloadCtrl.dispose();

    if (confirmed != true || payload.isEmpty) {
      return;
    }

    setState(() {
      _isRecoveryBusy = true;
      _recoveryNotice = null;
    });
    final result = await _state.restoreBackupInRecoveryDetailed(
      backupEnvelopeJson: payload,
    );
    if (!mounted) return;
    setState(() {
      _isRecoveryBusy = false;
      _recoveryNotice = result.success
          ? null
          : 'Restore failed (existing recovery state preserved): '
              '${result.message ?? 'Validation failed.'}';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_state.isInitialized) {
      if (_state.initializationError != null) {
        return DaywellShellStatusView(
          errorMessage: _state.initializationError,
          startupFailure: _state.startupFailure,
          diagnosticFilePersisted: _state.diagnosticFilePersisted,
          recoveryNotice: _recoveryNotice,
          isRecoveryBusy: _isRecoveryBusy,
          onExportRawBackup: _handleRecoveryRawExport,
          onRestoreBackup: _handleRecoveryBackupRestore,
          onRetry: _state.retryInitialize,
          retryButton: (_state.startupFailure?.canRetryUpgrade ?? true)
              ? DaywellButton(
                  label: 'Retry',
                  leadingIcon: Icons.refresh,
                  onPressed: _isRecoveryBusy ? null : _state.retryInitialize,
                  variant: DaywellButtonVariant.primary,
                  fullWidth: true,
                )
              : null,
        );
      }

      return const DaywellShellStatusView(errorMessage: null);
    }

    return DaywellAdaptiveScaffold(
      shellController: _shellController,
      tabBuilder: _buildTabPage,
      secondaryRouteBuilder: _buildSecondaryRoute,
      onOpenQuickCapture: () => _openQuickCapture(),
      onOpenProjects: () {
        setState(() {
          _requestedProjectsFilter = (
            filter: 'all',
            nonce: ++_projectsFilterNonce,
          );
        });
        _shellController.openSecondaryRoute(
          DaywellSecondaryRoute.projects,
        );
      },
      onOpenMore: () => _shellController.openSecondaryRoute(
        DaywellSecondaryRoute.more,
      ),
      onExitApp: widget.onExitApp,
    );
  }
}
