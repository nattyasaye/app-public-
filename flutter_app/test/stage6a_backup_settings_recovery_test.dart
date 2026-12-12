import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/backup_view.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/screens/more_view.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/screens/projects/projects_workspace_screen.dart';
import 'package:personal_management_app/ui/screens/tasks_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';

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

void main() {
  configureSqliteForHostTests();

  Future<void> disposeTestState(
    WidgetTester tester,
    AppStateManager state, {
    Directory? tempDir,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    try {
      if (!state.isDisposed) {
        await tester.runAsync(
          () => state.disposeAsync().timeout(const Duration(seconds: 10)),
        );
      }
    } finally {
      if (tempDir != null && tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  Future<({AppStateManager state, Directory tempDir})> createIsolatedState(
    WidgetTester tester,
  ) async {
    final created = await tester.runAsync(() async {
      final tempDir = Directory.systemTemp.createTempSync('daywell_stage6a_');
      final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final supportDir = Directory(p.join(tempDir.path, 'support'))
        ..createSync();
      final targetDb = AppDatabase(NativeDatabase.memory());
      final state = AppStateManager(
        db: targetDb,
        recoveryExporter: RawDatabaseRecoveryExporter(
          documentsDirProvider: () async => docsDir,
          supportDirProvider: () async => supportDir,
        ),
        notificationService: _NoOpNotificationService(),
      );
      await targetDb.ensureInitialized();
      await state.initialize();
      return (state: state, tempDir: tempDir);
    });
    final res = created!;
    addTearDown(() async {
      await disposeTestState(tester, res.state, tempDir: res.tempDir);
    });
    return res;
  }

  Future<void> settle(WidgetTester tester) {
    return tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 10),
    );
  }

  Future<void> scrollToAndTap(
    WidgetTester tester,
    Finder scrollable,
    Finder target,
  ) async {
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
    await tester.ensureVisible(target);
    await settle(tester);
    await tester.tap(target);
    await settle(tester);
  }

  group('Stage 6A — Simplified Backup, Settings & Recovery UI', () {
    testWidgets(
      '1. MoreView organizes Recovery & Archive + Settings cleanly and routes into all 4 recovery views + Finance preferences',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 880);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final isolated = await createIsolatedState(tester);
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: isolated.state,
            shellController: shellController,
          ),
        );
        await settle(tester);

        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        expect(find.byType(MoreView), findsOneWidget);

        final moreScrollable = find
            .descendant(
              of: find.byType(MoreView),
              matching: find.byType(Scrollable),
            )
            .first;

        // Check simplified MoreView sections and About dialog
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('About Daywell'),
        );
        expect(
          find.text('SQLite (Schema v${AppDatabase.currentSchemaVersion})'),
          findsOneWidget,
        );
        expect(find.text('Ethiopian Birr (ETB)'), findsOneWidget);
        await tester.tap(find.text('Done'));
        await settle(tester);

        // Route 1: Archived Tasks -> TasksView with archived filter
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Archived Tasks'),
        );
        expect(find.byType(TasksView), findsOneWidget);
        expect(isolated.state.tasksController.state.viewFilter, 'archived');

        // Back to More -> Route 2: Archived Projects -> ProjectsWorkspaceScreen with Archived selected
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Archived Projects'),
        );
        expect(find.byType(ProjectsWorkspaceScreen), findsOneWidget);
        expect(find.text('No archived projects'), findsOneWidget);
        final archivedChipFinder = find.widgetWithText(
          ChoiceChip,
          'Archived',
          skipOffstage: false,
        );
        await tester.ensureVisible(archivedChipFinder);
        await settle(tester);
        final archivedChip = tester.widget<ChoiceChip>(archivedChipFinder);
        expect(archivedChip.selected, isTrue);

        // Back to More -> Route 3: Voided Finance Entries -> FinanceView Voided Entries destination
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Voided Finance Entries'),
        );
        expect(find.byType(FinanceView), findsOneWidget);
        // Complete Finance setup so Voided Entries view renders if not completed yet
        if (!isolated.state.financeController.state.isSetupCompleted) {
          await tester.runAsync(
            () => isolated.state.financeController.completeSetup(<AccountModel>[
              AccountModel(
                id: 'acc-cash-stage6a',
                name: 'Cash',
                type: AccountType.asset,
                subType: AccountSubType.cash,
                openingBalanceCents: 10000,
                openingBalanceDate: CalendarDate.today().toIsoString(),
              ),
            ]),
          );
          await settle(tester);
        }
        final voidedTab = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(voidedTab.viewMode, FinanceTransactionsViewMode.voidedOnly);

        // Back to More -> Route 4: Notes Trash -> NotesView section trash
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Notes Trash'),
        );
        expect(find.byType(NotesView), findsOneWidget);
        expect(isolated.state.notesController.state.sectionFilter, 'trash');

        // Back to More -> Finance & SMS settings -> FinanceMoreTab
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Finance & SMS settings'),
        );
        expect(find.byType(FinanceView), findsOneWidget);
        expect(find.byType(FinanceMoreTab), findsOneWidget);

        // Back to More -> Notifications & reminders -> Open Task Reminders
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        await scrollToAndTap(
          tester,
          moreScrollable,
          find.text('Notifications & reminders'),
        );
        expect(find.text('Open Task Reminders'), findsOneWidget);
        await tester.tap(find.text('Open Task Reminders'));
        await settle(tester);
        expect(find.byType(TasksView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. BackupView keeps advanced specs collapsed by default and adapts cleanly on narrow 320px viewports',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final isolated = await createIsolatedState(tester);
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: isolated.state,
            shellController: shellController,
          ),
        );
        await settle(tester);

        shellController.openSecondaryRoute(DaywellSecondaryRoute.backup);
        await settle(tester);
        expect(find.byType(BackupView), findsOneWidget);
        expect(find.text('Saved offline on this device'), findsOneWidget);
        expect(find.text('Create a backup'), findsOneWidget);
        expect(find.text('Export & Copy JSON'), findsNothing);

        final backupScrollable = find
            .descendant(
              of: find.byType(BackupView),
              matching: find.byType(Scrollable),
            )
            .first;

        // Expand detailed counts near the top first
        await scrollToAndTap(
          tester,
          backupScrollable,
          find.text('See everything included in a backup'),
        );
        expect(find.text('Total Tasks'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Restore from a backup'),
          200,
          scrollable: backupScrollable,
        );
        expect(find.text('Restore from a backup'), findsOneWidget);

        // Expand advanced cross-device JSON without overflow
        await scrollToAndTap(
          tester,
          backupScrollable,
          find.text('Cross-device JSON exchange & technical details'),
        );
        expect(find.text('Export & Copy JSON'), findsOneWidget);
        expect(find.text('Import Pasted JSON'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
