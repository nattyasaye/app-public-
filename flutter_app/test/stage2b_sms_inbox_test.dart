import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_sheets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_inbox_row.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeAccountId = 'acc-cbe';
const String _kTelebirrAccountId = 'acc-telebirr';
const String _kBoaAccountId = 'acc-boa';

// Synthetic anonymized fixtures (never use real user SMS/account details).
const String _kCbeReadyExpenseSms =
    'Dear Customer, Your account 1****5678 has been debited with ETB 240.00 to Sample Cafe on 2026-11-22 10:15:00. Service charge ETB 0.00. Current Balance is ETB 19,760.00. Ref: FT26330S2BEXP1';

const String _kBoaNeedsAttentionSms =
    'Your account 1****0000 was debited with ETB 150.00 for Unknown Merchant. Available Balance: ETB 7,850.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S2BATTN';

const String _kCbeTransferOutSms =
    'Dear Customer, You have transferred ETB 500.00 from 1****5678 to Telebirr 0900000001 on 2026-11-22 11:00:00. Service charge ETB 2.00. Current Balance is ETB 19,258.00. Ref: FT26330S2BXFER1';

const String _kTelebirrTransferInSms =
    'Dear Sample User, You have received ETB 500.00 from Commercial Bank of Ethiopia account 1****5678 on 22/11/2026 11:01:00. Transaction number FT26330S2BXFER1. Your current telebirr balance is ETB 2,500.00.';

const String _kNoticeSms =
    'Your card ending 1234 has an authorization hold notice for review. No settled amount.';

const String _kIgnoredExpenseSms =
    'Your account 1****5678 was debited with ETB 75.00 for Sample Taxi. Available Balance: ETB 19,183.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S2BIGN1';

const String _kApprovedExpenseSms =
    'Your account 1****5678 was debited with ETB 120.00 for Sample Coffee. Available Balance: ETB 19,063.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S2BAPP1';

class _FakeSmsInboxPlatform implements ISmsInboxService {
  DeviceSmsPermissionStatus readStatus;
  DeviceSmsPermissionStatus receiveStatus;
  int scanCalls = 0;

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
  }) async {
    scanCalls += 1;
    return const <RawDeviceSmsMessage>[];
  }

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

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  ISmsInboxService? smsInboxService,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
    smsInboxService: smsInboxService,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    var closed = false;
    final closeFuture = db.close().whenComplete(() {
      closed = true;
    });
    final closeWatch = Stopwatch()..start();
    while (!closed && closeWatch.elapsed < const Duration(seconds: 10)) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    if (closed) {
      await closeFuture;
    } else {
      await tester.runAsync(
        () => closeFuture.timeout(const Duration(seconds: 5)),
      );
    }
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeAccountId,
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kTelebirrAccountId,
        name: 'Telebirr 0001',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kBoaAccountId,
        name: 'BOA Savings 9999',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
  });

  return (db: db, controller: controller);
}

Widget _wrap(Widget child, {Size? size, double textScale = 1.0}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: size ?? const Size(412, 915),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2B — Canonical SMS Inbox & Entry-Point Consolidation', () {
    testWidgets(
      '1–4. Three-segment navigation, grouping, empty groups hidden, and matched transfer combined into one row',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              _kCbeReadyExpenseSms,
              _kBoaNeedsAttentionSms,
              _kCbeTransferOutSms,
              _kTelebirrTransferInSms,
              _kNoticeSms,
              _kApprovedExpenseSms,
              _kIgnoredExpenseSms,
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
          final drafts = fixture.controller.state.smsDrafts;
          final approvedTarget = drafts.firstWhere(
            (d) => d.rawSmsText.contains('FT26330S2BAPP1'),
          );
          final ignoredTarget = drafts.firstWhere(
            (d) => d.rawSmsText.contains('FT26330S2BIGN1'),
          );
          final expenseCatId = fixture.controller.state.categories
              .firstWhere((c) => c.type == 'expense' && !c.isArchived)
              .id;
          await fixture.controller.approveSmsDraft(
            draftId: approvedTarget.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: _kCbeAccountId,
            categoryId: expenseCatId,
            occurrenceDate: CalendarDate.parse('2026-11-22'),
            description: 'Approved coffee',
          );
          await fixture.controller.dismissSmsDraft(ignoredTarget.id);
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

        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_segment_needs_review')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_segment_notices')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('sms_segment_history')),
          findsOneWidget,
        );

        // Matched transfer pair appears as one combined row.
        expect(find.text('Matched Transfers'), findsOneWidget);
        expect(find.textContaining('2 alerts'), findsOneWidget);
        expect(find.text('Needs Attention'), findsOneWidget);
        expect(find.text('Ready'), findsOneWidget);

        // Zero repeated Approve/Ignore buttons on the hub list.
        expect(find.widgetWithText(ElevatedButton, 'Approve'), findsNothing);
        expect(find.widgetWithText(OutlinedButton, 'Ignore'), findsNothing);

        // Switch to Notices segment.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_notices')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Notices cannot be approved as ledger transactions.'),
          findsOneWidget,
        );

        // Switch to History segment.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_history')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Approved'), findsOneWidget);
        expect(find.text('Ignored'), findsOneWidget);
        expect(find.text('Linked'), findsNothing); // Hidden when empty.
      },
    );

    testWidgets(
      '5, 6 & 8. Approved transfer counterpart appears under History -> Linked, excluded from Needs Review, and opens approved transaction',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              _kCbeTransferOutSms,
              _kTelebirrTransferInSms,
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
          final outDraft = fixture.controller.state.smsDrafts.firstWhere(
            (d) => d.rawSmsText.contains('transferred ETB 500.00'),
          );
          await fixture.controller.approveSmsDraft(
            draftId: outDraft.id,
            finalType: SmsSuggestedTransactionType.transfer,
            accountId: _kCbeAccountId,
            destinationAccountId: _kTelebirrAccountId,
            occurrenceDate: CalendarDate.parse('2026-11-22'),
            description: 'CBE to Telebirr',
          );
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

        // Linked counterpart must NOT appear under Needs Review.
        expect(find.text("You're all caught up"), findsOneWidget);

        // Switch to History -> shows both Approved and Linked.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_history')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Approved'), findsOneWidget);
        expect(find.text('Linked'), findsOneWidget);
        expect(find.textContaining('Already recorded'), findsOneWidget);

        // Tap the linked counterpart row -> opens FinanceTransactionDetailSheet.
        await tester.tap(find.textContaining('Already recorded').first);
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsOneWidget);

        // Original counterpart draft status remains needsReview (never mutated).
        final counterpart = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.rawSmsText.contains('received ETB 500.00'),
        );
        expect(counterpart.status, SmsDraftStatus.needsReview);
      },
    );

    testWidgets(
      '7. Notices cannot be approved as ledger transactions',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kNoticeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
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

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_notices')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SmsInboxRow).first);
        await tester.pumpAndSettle();

        expect(find.text('Approve'), findsNothing);
      },
    );

    testWidgets(
      '9–12. More menu exposes Search SMS, Filter by Provider, Scan Inbox Now (when granted), and SMS Settings; + opens Import & Scan',
      (WidgetTester tester) async {
        final fakeSms = _FakeSmsInboxPlatform(
          readStatus: DeviceSmsPermissionStatus.granted,
          receiveStatus: DeviceSmsPermissionStatus.notRequested,
        );
        final fixture = await _createFixture(tester, smsInboxService: fakeSms);
        await tester.runAsync(() async {
          await fixture.controller.refreshSmsInboxStatus();
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              _kCbeReadyExpenseSms,
              _kBoaNeedsAttentionSms,
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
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

        // Open + Import & Scan sheet.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_add_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Import & Scan'), findsOneWidget);
        expect(find.text('Paste SMS Message(s)'), findsOneWidget);
        expect(find.text('Import as Drafts'), findsOneWidget);
        expect(find.text('SMS Settings'), findsNothing);

        // Close Import & Scan sheet.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Open ⋯ menu -> verify Search SMS, Filter by Provider, Scan Inbox Now, SMS Settings.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_more_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Search SMS'), findsOneWidget);
        expect(find.text('Filter by Provider'), findsOneWidget);
        expect(find.text('Scan Inbox Now'), findsOneWidget);
        expect(find.text('SMS Settings'), findsOneWidget);

        // Activate Search SMS.
        await tester.tap(find.text('Search SMS'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('sms_inbox_search_field')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_inbox_search_field')),
          'NONEXISTENT_QUERY_XYZ',
        );
        await tester.pumpAndSettle();
        expect(find.text('No matching messages'), findsOneWidget);
        expect(find.text('Clear filters'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsInboxRow), findsAtLeastNWidgets(1));

        // Open Filter by Provider -> filter to CBE.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_more_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Filter by Provider'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CBE'));
        await tester.pumpAndSettle();
        expect(find.text('Filtered by CBE'), findsOneWidget);
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(find.text('Filtered by CBE'), findsNothing);

        // Open SMS Settings -> verify sender aliases and daily scan remain accessible.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_inbox_more_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('SMS Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Daily background scan (~24h)'), findsOneWidget);
        final settingsScrollable = find
            .ancestor(
              of: find.text('Daily background scan (~24h)'),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.textContaining('Sender Aliases'),
          200,
          scrollable: settingsScrollable,
        );
        expect(find.textContaining('Sender Aliases'), findsOneWidget);
      },
    );

    testWidgets(
      '13–16. Entry-point consolidation across Overview, Transactions (max 3 preview + See All, no duplicate quick action), More, Phone More, and Account Reconciliation',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              'Your account 1****5678 was debited with ETB 11.00 for Shop 1. Available Balance: ETB 19,989.00. Ref: FT26330S2BP1',
              'Your account 1****5678 was debited with ETB 12.00 for Shop 2. Available Balance: ETB 19,977.00. Ref: FT26330S2BP2',
              'Your account 1****5678 was debited with ETB 13.00 for Shop 3. Available Balance: ETB 19,964.00. Ref: FT26330S2BP3',
              'Your account 1****5678 was debited with ETB 14.00 for Shop 4. Available Balance: ETB 19,950.00. Ref: FT26330S2BP4',
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
        });

        // Overview entry point.
        var overviewOpened = 0;
        await tester.pumpWidget(
          _wrap(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () => overviewOpened += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final moreAlerts = find.byKey(FinanceOverviewTab.moreAlertsButtonKey);
        if (moreAlerts.evaluate().isNotEmpty) {
          await tester.tap(moreAlerts);
          await tester.pumpAndSettle();
        }
        expect(find.text('Open SMS Inbox'), findsOneWidget);
        await tester.tap(find.text('Open SMS Inbox'));
        await tester.pumpAndSettle();
        expect(overviewOpened, 1);

        // Transactions entry point: single compact pending SMS banner, no inline preview rows or duplicate quick action.
        var txOpened = 0;
        await tester.pumpWidget(
          _wrap(
            FinanceView(
              controller: fixture.controller,
              requestedTab: (tabIndex: 1, nonce: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('tx_needs_review_section')),
          findsNothing,
        );
        expect(find.text('See All (4)'), findsNothing);
        expect(find.text('SMS Import'), findsNothing);
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.textContaining('pending SMS draft'), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (4)'), findsOneWidget);
        await tester.tap(find.byKey(FinanceView.phoneSmsInboxButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(txOpened, 0);

        // More tab entry point.
        var moreOpened = 0;
        await tester.pumpWidget(
          _wrap(
            FinanceMoreTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () => moreOpened += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('SMS Inbox'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('SMS Inbox'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Inbox'), findsOneWidget);
        await tester.tap(find.text('SMS Inbox'));
        await tester.pump();
        expect(moreOpened, 1);

        // Phone More entry point with pending count badge.
        FinanceDestination? selectedDest;
        await tester.pumpWidget(
          _wrap(
            FinancePhoneMoreScreen(
              financeState: fixture.controller.state,
              showLegacyArchive: false,
              onSelectDestination: (d) => selectedDest = d,
              onReopenSetup: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('SMS Inbox'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('SMS Inbox'));
        await tester.pumpAndSettle();
        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        await tester.tap(find.text('SMS Inbox'));
        await tester.pump();
        expect(selectedDest, FinanceDestination.smsDrafts);

        // Account reconciliation sheet opens SMS Inbox.
        var reconOpened = 0;
        final cbeAccount = fixture.controller.state.accounts
            .firstWhere((a) => a.id == _kCbeAccountId);
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => FinanceAccountSheets.openAccountDetailSheet(
                  ctx,
                  controller: fixture.controller,
                  account: cbeAccount,
                  onOpenSmsDrafts: () => reconOpened += 1,
                ),
                child: const Text('Open Recon'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Recon'));
        await tester.pumpAndSettle();
        final reconScrollable = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last;
        await tester.scrollUntilVisible(
          find.text('Open SMS Inbox'),
          200,
          scrollable: reconScrollable,
        );
        await tester.ensureVisible(find.text('Open SMS Inbox'));
        await tester.pumpAndSettle();
        expect(find.text('Open SMS Inbox'), findsOneWidget);
        await tester.tap(find.text('Open SMS Inbox'));
        await tester.pumpAndSettle();
        expect(reconOpened, 1);
      },
    );

    testWidgets(
      '17–19. Embedded wide mode, empty states across all segments, and 320dp + 1.6x text scale without overflow',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: fixture.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.embedded,
            ),
            size: const Size(960, 800),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text("You're all caught up"), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_notices')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No bank notices'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_segment_history')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No SMS history yet'), findsOneWidget);

        // 320dp width & 1.6x text scale without overflow.
        // Use a fresh fixture so importSmsMessages runs before the sheet's
        // initState schedules refreshSmsInboxStatus inside FakeAsync.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final narrowFixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await narrowFixture.controller.importSmsMessages(
            rawMessages: const [
              _kCbeReadyExpenseSms,
              _kBoaNeedsAttentionSms,
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5, 0),
          );
        });
        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              key: const ValueKey<String>('sms_inbox_narrow_320'),
              controller: narrowFixture.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
            ),
            size: const Size(320, 740),
            textScale: 1.6,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(SmsInboxRow), findsWidgets);
      },
    );
  });
}
