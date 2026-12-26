import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_sheets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeAccountId = 'acc-cbe-stage-b';

// Synthetic anonymized SMS fixture (no real account/message data).
const String _kDiscrepancySms =
    'Dear Customer, Your account 1****5678 has been debited with ETB 240.00 to '
    'Sample Cafe on 2026-11-22 10:15:00. Service charge ETB 0.00. '
    'Current Balance is ETB 19,760.00. Ref: FT26330STGB001';

class _FakeSmsInboxPlatform implements ISmsInboxService {
  DeviceSmsPermissionStatus readStatus;
  DeviceSmsPermissionStatus receiveStatus;

  _FakeSmsInboxPlatform({
    this.readStatus = DeviceSmsPermissionStatus.granted,
    this.receiveStatus = DeviceSmsPermissionStatus.notRequested,
  });

  @override
  Future<DeviceSmsPermissionStatus> getPermissionStatus() async => readStatus;

  @override
  Future<DeviceSmsPermissionStatus> getReceivePermissionStatus() async =>
      receiveStatus;

  @override
  Future<DeviceSmsPermissionStatus> requestPermission() async => readStatus;

  @override
  Future<DeviceSmsPermissionStatus> requestReceivePermission() async =>
      receiveStatus;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<List<RawDeviceSmsMessage>> readInboxMessages({
    DateTime? sinceUtc,
    int limit = 500,
  }) async =>
      const <RawDeviceSmsMessage>[];

  @override
  Future<void> scheduleDailyScan() async {}

  @override
  Future<void> cancelDailyScan() async {}

  @override
  Future<bool> isDailyScanScheduled() async => true;

  @override
  Future<bool> tryAcquireScanLock() async => true;

  @override
  Future<void> releaseScanLock() async {}
}

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      AccountModel cbeAccount,
    })> _createFixture(
  WidgetTester tester, {
  ISmsInboxService? smsInboxService,
}) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
    smsInboxService: smsInboxService,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  final cbeAccount = AccountModel(
    id: _kCbeAccountId,
    name: 'CBE Checking 5678',
    type: AccountType.asset,
    subType: AccountSubType.bank,
    currencyCode: 'ETB',
    openingBalanceCents: 2000000,
    openingBalanceDate: '2026-11-01',
  );

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([cbeAccount]);
  });

  return (db: db, controller: controller, cbeAccount: cbeAccount);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump(const Duration(milliseconds: 250));
}

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(body: child),
  );
}

void main() {
  group('Stage B — Finance Navigation & Duplicate Entry-Point Simplification',
      () {
    testWidgets(
      '1. Phone header distinguishes Finance Tools from More & Settings and '
      'places SMS Inbox under Review & People with concise copy',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        var moreOpened = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              onOpenQuickCapture: () {},
              onOpenMore: () => moreOpened += 1,
            ),
          ),
        );
        await _settle(tester);

        final smsBtn = find.byKey(FinanceView.phoneSmsInboxButtonKey);
        final moreMenuBtn = find.byKey(FinanceView.phoneMoreMenuButtonKey);
        expect(smsBtn, findsOneWidget);
        expect(moreMenuBtn, findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreButtonKey), findsNothing);
        expect(find.byKey(FinanceView.moreSettingsButtonKey), findsNothing);

        await tester.tap(moreMenuBtn);
        await _settle(tester);
        expect(find.text('Finance Tools'), findsOneWidget);
        expect(find.text('More & Settings'), findsOneWidget);
        await tester.tap(find.text('More & Settings'));
        await _settle(tester);
        expect(moreOpened, 1);

        await tester.tap(moreMenuBtn);
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        expect(find.text('Finance Tools'), findsOneWidget);

        // SMS Inbox appears once with concise subtitle under Review & People.
        expect(find.text('Review & People'), findsOneWidget);
        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(find.text('Bank & wallet alerts'), findsOneWidget);
        expect(
          find.textContaining('Scan inbox, paste alerts'),
          findsNothing,
        );
        expect(
          find.byKey(
            FinancePhoneMoreScreen.destinationKey(FinanceDestination.smsDrafts),
          ),
          findsOneWidget,
        );
        final reviewSection = find
            .ancestor(
              of: find.text('Review & People'),
              matching: find.byType(DaywellGroupedSection),
            )
            .first;
        expect(
          find.descendant(
            of: reviewSection,
            matching: find.text('SMS Inbox'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Import & Scan omits duplicate SMS Settings row and SMS Settings '
      'omits duplicate Scan Inbox Now button when granted',
      (WidgetTester tester) async {
        final fakeSms = _FakeSmsInboxPlatform(
          readStatus: DeviceSmsPermissionStatus.granted,
          receiveStatus: DeviceSmsPermissionStatus.notRequested,
        );
        final fixture = await _createFixture(tester, smsInboxService: fakeSms);
        await tester.runAsync(() async {
          await fixture.controller.refreshSmsInboxStatus();
        });

        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: fixture.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Import & Scan retains Scan Inbox Now and paste import, without duplicate SMS Settings.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_add_btn')),
        );
        await tester.pumpAndSettle();
        final importSheet = find.byType(BottomSheet).last;
        expect(
          find.descendant(
            of: importSheet,
            matching: find.text('Import & Scan'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: importSheet,
            matching: find.text('Scan Inbox Now'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: importSheet,
            matching: find.text('Paste SMS Message(s)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: importSheet,
            matching: find.text('SMS Settings'),
          ),
          findsNothing,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Inbox More menu keeps Search SMS, Filter by Provider, Scan Inbox Now, and SMS Settings.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_more_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Search SMS'), findsOneWidget);
        expect(find.text('Filter by Provider'), findsOneWidget);
        expect(find.text('Scan Inbox Now'), findsOneWidget);
        expect(find.text('SMS Settings'), findsOneWidget);

        await tester.tap(find.text('SMS Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Android SMS Permissions'), findsOneWidget);
        expect(find.text('Scan Inbox Now'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Wide embedded SMS Inbox hides duplicate heading below AppBar while '
      'keeping Quick Access and toolbar actions',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        await tester.tap(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.smsDrafts),
          ),
        );
        await _settle(tester);

        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('SMS Inbox'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(FinanceSmsDraftsSheet),
            matching: find.text('SMS Inbox'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_inbox_add_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_inbox_more_btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Account details and FinanceMoreTab show contextual SMS Inbox '
      'actions only when relevant',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        // Fresh account with no SMS balance, no discrepancy, no pending drafts.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => FinanceAccountSheets.openAccountDetailSheet(
                    context,
                    controller: fixture.controller,
                    account: fixture.cbeAccount,
                  ),
                  child: const Text('Open Account'),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.text('Open Account'));
        await _settle(tester);
        expect(find.text('Open SMS Inbox'), findsNothing);
        expect(find.text('Add Missing Entry'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // FinanceMoreTab (all mode) omits duplicate Balance Check SMS button without discrepancies.
        await tester.pumpWidget(
          _wrap(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.all,
            ),
          ),
        );
        await _settle(tester);
        expect(find.textContaining('Open SMS Inbox'), findsNothing);
        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(find.text('Bank & wallet alerts'), findsOneWidget);

        // Import SMS creating reported balance/pending draft -> contextual button returns.
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kDiscrepancySms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 15, 0),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => FinanceAccountSheets.openAccountDetailSheet(
                    context,
                    controller: fixture.controller,
                    account: fixture.cbeAccount,
                  ),
                  child: const Text('Open Account'),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.text('Open Account'));
        await _settle(tester);
        expect(find.text('Open SMS Inbox'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
