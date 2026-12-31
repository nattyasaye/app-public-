import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/finance/finance_contracts.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/screens/dashboard_view.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/screens/more_view.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/screens/tasks_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 10),
  );
}

Future<({AppStateManager state, Directory tempDir})> _createShellFixture(
  WidgetTester tester,
) async {
  final result = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_fin_hdr_');
    final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
    final supportDir = Directory(p.join(tempDir.path, 'support'))..createSync();
    final db = AppDatabase(NativeDatabase.memory());
    final state = AppStateManager(
      db: db,
      recoveryExporter: RawDatabaseRecoveryExporter(
        documentsDirProvider: () async => docsDir,
        supportDirProvider: () async => supportDir,
      ),
      notificationService: _NoOpNotificationService(),
    );
    await db.ensureInitialized().timeout(const Duration(seconds: 20));
    await state.initialize().timeout(const Duration(seconds: 20));
    await state.financeController.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    return (state: state, tempDir: tempDir);
  });

  final created = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    if (!created.state.isDisposed) {
      await tester.runAsync(
        () => created.state.disposeAsync().timeout(const Duration(seconds: 10)),
      );
    }
    if (created.tempDir.existsSync()) {
      created.tempDir.deleteSync(recursive: true);
    }
  });
  return created;
}

void main() {
  configureSqliteForHostTests();

  group('Finance-Specific Header Cleanup', () {
    testWidgets(
      'Phone (<600dp): Finance header is first visible content, hides header '
      '+ Record and Quick Capture with no extra space, and preserves '
      'Transactions + Record, Finance More, global More & Settings, and 5-tab nav',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        // Verify all 5 global bottom navigation destinations exist.
        for (final label in const [
          'Today',
          'Tasks',
          'Calendar',
          'Notes',
          'Finance',
        ]) {
          expect(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(label),
            ),
            findsOneWidget,
          );
        }

        // Switch into Finance.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);

        expect(find.byType(FinanceView), findsOneWidget);
        expect(find.byType(DaywellNavBar), findsOneWidget);

        // Finance header starts directly at the top with no global strip above.
        expect(tester.getTopLeft(find.byType(DaywellNavBar)).dy, 0.0);

        // Header + Record and Quick Capture shortcuts are hidden.
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byTooltip('Quick Capture'), findsNothing);
        expect(find.byTooltip('1-Tap Quick Capture'), findsNothing);

        // Stage C7: compact single-row phone header with strictly 2 actions:
        // SMS Inbox and More menu (•••).
        final navBar = tester.widget<DaywellNavBar>(find.byType(DaywellNavBar));
        expect(navBar.largeTitle, isFalse);
        final financeTitle = find.descendant(
          of: find.byType(DaywellNavBar),
          matching: find.text('Finance'),
        );
        final smsInbox = find.byKey(FinanceView.phoneSmsInboxButtonKey);
        final moreMenu = find.byKey(FinanceView.phoneMoreMenuButtonKey);
        expect(financeTitle, findsOneWidget);
        expect(smsInbox, findsOneWidget);
        expect(moreMenu, findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreButtonKey), findsNothing);
        expect(
          (tester.getCenter(financeTitle).dy - tester.getCenter(moreMenu).dy)
              .abs(),
          lessThan(4.0),
        );
        expect(
          (tester.getCenter(smsInbox).dy - tester.getCenter(moreMenu).dy).abs(),
          lessThan(4.0),
        );

        // Transactions uses the floating Record (+) FAB opening composer directly.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        final txRecord = find.byKey(FinanceTransactionsTab.recordFabKey);
        expect(txRecord, findsOneWidget);
        await tester.tap(txRecord);
        await _settle(tester);
        expect(find.text('Record Transaction'), findsOneWidget);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);

        // Close composer cleanly.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsNothing);

        // Finance Tools destination remains accessible via header More menu.
        await tester.tap(moreMenu);
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        expect(
          find.byKey(
            FinancePhoneMoreScreen.destinationKey(
              FinanceDestination.reportsStatements,
            ),
          ),
          findsOneWidget,
        );
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);

        // Global More & Settings remains accessible from Finance Tools header.
        final globalMoreOnTools = find.byKey(FinanceView.moreSettingsButtonKey);
        await tester.tap(globalMoreOnTools);
        await _settle(tester);
        expect(find.byType(MoreView), findsOneWidget);
        expect(shell.activeSecondaryRoute, DaywellSecondaryRoute.more);

        // Back unwinds global More -> Finance More -> Transactions.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(MoreView), findsNothing);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsNothing);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Wide (>=840dp) & Medium (600–839dp): Finance hides NavigationRail Quick '
      'Capture and header + Record/Quick Capture while keeping More, Settings, '
      'and sidebar toggle',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        // Today (non-Finance) keeps NavigationRail Quick Capture.
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );

        // Switch to Finance (wide >= 840dp).
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);

        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byKey(FinanceView.navToggleButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byKey(FinanceView.moreSettingsButtonKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsNothing,
        );
        // Trailing Projects & More remain on NavigationRail.
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Projects'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('More'),
          ),
          findsOneWidget,
        );

        // Transactions keeps its floating Record (+) FAB on wide layout.
        await tester.tap(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(
              FinanceDestination.allTransactions,
            ),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.recordFabKey),
          findsOneWidget,
        );

        // Medium width (700dp): NavigationRail still hides Quick Capture on Finance.
        await tester.binding.setSurfaceSize(const Size(700, 800));
        await _settle(tester);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(DaywellNavBar), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsNothing,
        );
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byKey(FinanceView.moreSettingsButtonKey), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreMenuButtonKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Non-Finance tabs (Today, Tasks, Calendar, Notes) retain unchanged '
      'headers, Quick Capture, More & Settings, and clean switching/back history',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        Finder railQuickCapture() => find.descendant(
              of: find.byType(NavigationRail),
              matching: find.byTooltip('Quick Capture'),
            );

        // 1. Today retains its header shortcuts and rail Quick Capture.
        expect(find.byType(DashboardView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(DashboardView),
            matching: find.byTooltip('1-Tap Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(DashboardView),
            matching: find.byTooltip('Backup & Restore'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(DashboardView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );
        expect(railQuickCapture(), findsOneWidget);

        // 2. Tasks retains its header shortcuts and rail Quick Capture.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Tasks'),
          ),
        );
        await _settle(tester);
        expect(find.byType(TasksView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TasksView),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(TasksView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );
        expect(railQuickCapture(), findsOneWidget);

        // 3. Calendar retains its header shortcuts and rail Quick Capture.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Calendar'),
          ),
        );
        await _settle(tester);
        expect(find.byType(CalendarView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CalendarView),
            matching: find.byTooltip('Add Event'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(CalendarView),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(CalendarView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );
        expect(railQuickCapture(), findsOneWidget);

        // 4. Notes retains its header shortcuts and rail Quick Capture.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Notes'),
          ),
        );
        await _settle(tester);
        expect(find.byType(NotesView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(NotesView),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(NotesView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );
        expect(railQuickCapture(), findsOneWidget);

        // 5. Switch into Finance -> rail Quick Capture disappears.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceView), findsOneWidget);
        expect(railQuickCapture(), findsNothing);

        // Opening secondary More over Finance restores rail Quick Capture.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('More'),
          ),
        );
        await _settle(tester);
        expect(find.byType(MoreView), findsOneWidget);
        expect(railQuickCapture(), findsOneWidget);

        // Back unwinds More -> Finance (hidden) -> Notes (restored) ->
        // Calendar -> Tasks -> Today.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.finance);
        expect(shell.hasSecondaryRoute, isFalse);
        expect(railQuickCapture(), findsNothing);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.notes);
        expect(railQuickCapture(), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.calendar);
        expect(railQuickCapture(), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.tasks);
        expect(railQuickCapture(), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.today);
        expect(railQuickCapture(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Phone (<600dp): Non-Finance tabs (Today, Tasks, Calendar, Notes) retain '
      'their header shortcuts unchanged after visiting Finance',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        Future<void> tapBottomTab(String label) async {
          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(label),
            ),
          );
          await _settle(tester);
        }

        // Visit Finance first so hidden state is exercised before other tabs.
        await tapBottomTab('Finance');
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);

        // Today
        await tapBottomTab('Today');
        expect(
          find.descendant(
            of: find.byType(DashboardView),
            matching: find.byTooltip('1-Tap Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(DashboardView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );

        // Tasks
        await tapBottomTab('Tasks');
        expect(
          find.descendant(
            of: find.byType(TasksView),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(TasksView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );

        // Calendar (Stage 3.1 single top bar consolidates Quick Capture and
        // More & Settings inside Calendar Options on <600dp phones)
        await tapBottomTab('Calendar');
        expect(
          find.descendant(
            of: find.byType(CalendarView),
            matching: find.byTooltip('Add Event'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await _settle(tester);
        expect(
          find.byKey(const ValueKey<String>('calendar_options_quick_capture')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('calendar_options_more_settings')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close options'));
        await _settle(tester);

        // Notes
        await tapBottomTab('Notes');
        expect(
          find.descendant(
            of: find.byType(NotesView),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(NotesView),
            matching: find.byTooltip('More & Settings'),
          ),
          findsOneWidget,
        );

        // Return to Finance -> shortcuts remain hidden; 2-action header preserved.
        await tapBottomTab('Finance');
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreMenuButtonKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Compact Finance header handles 320dp + 2.0x text scale cleanly with '
      'global module access, Finance More, and global More & Settings intact',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);

        expect(find.byType(DaywellNavBar), findsOneWidget);
        expect(
          tester.widget<DaywellNavBar>(find.byType(DaywellNavBar)).largeTitle,
          isFalse,
        );
        expect(
          find.descendant(
            of: find.byType(DaywellNavBar),
            matching: find.text('Finance'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(FinanceView.phoneSmsInboxButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreMenuButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
