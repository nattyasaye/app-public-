import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_setup_wizard.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/screens/more_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/finance/people_balances_cards.dart';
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

typedef _PostF11cFixture = ({
  AppDatabase db,
  DriftFinanceRepository repo,
  FinanceController controller,
});

Future<void> _flushCrossZoneDrift(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pumpAndSettle();
  }
}

Future<_PostF11cFixture> _createFinanceFixture(
  WidgetTester tester, {
  bool seedUsdAccount = false,
  bool seedPendingSms = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Wallet',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    if (seedUsdAccount) {
      final legacyCreatedAt = DateTime.utc(2026, 10, 1);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd',
              name: 'Legacy USD Account',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(25000),
              openingBalanceDate: const Value('2026-10-01'),
              createdAt: legacyCreatedAt,
            ),
          );
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-usd-legacy',
              entryType: 'standard',
              description: 'Legacy USD Hotel',
              occurrenceDate: '2026-10-05',
              createdAt: legacyCreatedAt,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-legacy-dr',
              entryId: 'je-usd-legacy',
              accountId: SystemControlAccounts.expense,
              amountCents: 5000,
              direction: 'debit',
              accountMovementDate: '2026-10-05',
              categoryId: const Value('cat-food'),
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-legacy-cr',
              entryId: 'je-usd-legacy',
              accountId: 'acc-usd',
              amountCents: 5000,
              direction: 'credit',
              accountMovementDate: '2026-10-05',
            ),
          );
      await controller.loadAll();
    }
    if (seedPendingSms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****5678 was debited with ETB 150.00 for Coffee. Available Balance: ETB 19,850.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330POSTF11C',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
      );
    }
  });

  return (db: db, repo: repo, controller: controller);
}

Future<({AppStateManager state, Directory tempDir})> _createAppState(
  WidgetTester tester,
) async {
  final created = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_post_f11c_');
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
    await db.ensureInitialized();
    await state.initialize();
    return (state: state, tempDir: tempDir);
  });
  final res = created!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    if (!res.state.isDisposed) {
      await tester.runAsync(
        () => res.state.disposeAsync().timeout(const Duration(seconds: 10)),
      );
    }
    if (res.tempDir.existsSync()) {
      res.tempDir.deleteSync(recursive: true);
    }
  });
  return res;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Post-F11C Finance Integration Corrections', () {
    test(
      '1A. computePeopleBalances keeps settled, written-off, and voided unassigned ETB receivables discoverable without counting them in active or gross balances, and excludes voided non-ETB records',
      () {
        final etbAccount = AccountModel(
          id: 'acc-etb',
          name: 'CBE',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 1000000,
          openingBalanceDate: '2026-11-01',
        );
        final usdAccount = AccountModel(
          id: 'acc-usd',
          name: 'USD Account',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'USD',
          openingBalanceCents: 50000,
          openingBalanceDate: '2026-11-01',
        );

        final settledBuild = DoubleEntryEngine.buildLendMoney(
          entryId: 'je-unassigned-settled',
          debtId: 'debt-unassigned-settled',
          partyId: null,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: etbAccount.id,
          amountCents: 40000,
          date: '2026-11-05',
          description: 'Settled unassigned lunch',
          currencyCode: 'ETB',
        );
        final settledOrigin = settledBuild['entry'] as JournalEntryModel;
        final settledDebtInitial = settledBuild['debt'] as DebtModel;
        final settlementBuild = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'je-settle-unassigned',
          debt: settledDebtInitial,
          settlementAssetAccountId: etbAccount.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 40000,
          settlementDate: '2026-11-06',
          description: 'Full cash repayment',
        );

        final writtenOffBuild = DoubleEntryEngine.buildOpeningDebt(
          entryId: 'je-unassigned-wo',
          debtId: 'debt-unassigned-wo',
          debtType: DebtType.receivable,
          partyId: null,
          principalCents: 25000,
          occurrenceDate: '2026-11-02',
          description: 'Written-off unassigned taxi',
          currencyCode: 'ETB',
        );
        final writtenOffBuildDebt = writtenOffBuild.debt;
        final writeOffEntry = JournalEntryModel(
          id: 'je-wo-exec',
          entryType: EntryType.writeOff,
          description: 'Write-off unassigned taxi',
          occurrenceDate: '2026-11-07',
        );

        final voidedBuild = DoubleEntryEngine.buildLendMoney(
          entryId: 'je-unassigned-voided',
          debtId: 'debt-unassigned-voided',
          partyId: null,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: etbAccount.id,
          amountCents: 30000,
          date: '2026-11-04',
          description: 'Voided unassigned split',
          currencyCode: 'ETB',
        );
        final voidedOrigin = (voidedBuild['entry'] as JournalEntryModel)
            .copyWith(isVoided: true, voidReason: 'Duplicate entry');
        final voidedDebt = (voidedBuild['debt'] as DebtModel).copyWith(
          status: DebtStatus.voided,
          outstandingCents: 0,
        );

        final voidedUsdBuild = DoubleEntryEngine.buildLendMoney(
          entryId: 'je-unassigned-usd-voided',
          debtId: 'debt-unassigned-usd-voided',
          partyId: null,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: usdAccount.id,
          amountCents: 10000,
          date: '2026-11-03',
          description: 'Voided USD unassigned split',
          currencyCode: 'USD',
        );
        final voidedUsdOrigin = (voidedUsdBuild['entry'] as JournalEntryModel)
            .copyWith(isVoided: true, voidReason: 'Historical void');
        final voidedUsdDebt = (voidedUsdBuild['debt'] as DebtModel).copyWith(
          status: DebtStatus.voided,
          outstandingCents: 0,
        );

        final summary = DoubleEntryEngine.computePeopleBalances(
          parties: const <PartyModel>[],
          accounts: [etbAccount, usdAccount],
          debts: [
            settlementBuild['updatedDebt'] as DebtModel,
            writtenOffBuildDebt.copyWith(
              status: DebtStatus.writtenOff,
              outstandingCents: 0,
              writeOffEntryId: writeOffEntry.id,
            ),
            voidedDebt,
            voidedUsdDebt,
          ],
          entries: [
            settledOrigin,
            settlementBuild['entry'] as JournalEntryModel,
            writtenOffBuild.entry,
            writeOffEntry,
            voidedOrigin,
            voidedUsdOrigin,
          ],
          postings: [
            ...(settledBuild['postings'] as List<PostingModel>),
            ...(settlementBuild['postings'] as List<PostingModel>),
            ...writtenOffBuild.postings,
            ...(voidedBuild['postings'] as List<PostingModel>),
            ...(voidedUsdBuild['postings'] as List<PostingModel>),
          ],
          allocations: [
            settlementBuild['allocation'] as SettlementAllocationModel,
          ],
          asOfDateIso: '2026-11-20',
        );

        expect(summary.unassignedReceivables, isEmpty);
        expect(summary.unassignedReceivableCount, 0);
        expect(summary.unassignedReceivableCents, 0);
        expect(summary.grossReceivablesCents, 0);

        expect(
          summary.unassignedEtbRecords.map((e) => e.debt.id).toSet(),
          const <String>{
            'debt-unassigned-settled',
            'debt-unassigned-wo',
            'debt-unassigned-voided',
          },
        );
        final settledItem = summary.unassignedEtbRecords
            .firstWhere((e) => e.debt.id == 'debt-unassigned-settled');
        expect(settledItem.settlements.length, 1);
        expect(settledItem.activeSettledCents, 40000);
        final voidedItem = summary.unassignedEtbRecords
            .firstWhere((e) => e.debt.id == 'debt-unassigned-voided');
        expect(voidedItem.originEntry?.isVoided, isTrue);
        expect(voidedItem.debt.status, DebtStatus.voided);

        expect(
          summary.excludedHistoricalOrNonEtbDebts
              .any((e) => e.debt.id == 'debt-unassigned-usd-voided'),
          isTrue,
        );
      },
    );

    testWidgets(
      '1B. Closed & voided unassigned ETB receivables remain visible in All Records, Closed, and Unassigned, and open detail history cleanly',
      (WidgetTester tester) async {
        final f = await _createFinanceFixture(tester);
        late DebtModel settledDebt;
        late DebtModel writtenOffDebt;
        late DebtModel voidedDebt;

        await tester.runAsync(() async {
          final d1 = await f.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Settled unassigned lunch',
          );
          await f.controller.recordDoubleEntrySettlement(
            debt: d1!,
            settlementAssetAccountId: 'acc-cash',
            allocatedCents: 50000,
            settlementDate: '2026-11-05',
            description: 'Repaid in cash',
          );
          settledDebt =
              f.controller.state.debts.firstWhere((d) => d.id == d1.id);

          final d2 = await f.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 11, day: 3),
            description: 'Written-off unassigned ride',
          );
          await f.controller.writeOffDebt(
            debtId: d2!.id,
            reason: 'Forgiven small split',
          );
          writtenOffDebt =
              f.controller.state.debts.firstWhere((d) => d.id == d2.id);

          final d3 = await f.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 11, day: 4),
            description: 'Voided unassigned order',
          );
          await f.controller.voidDebtOrigin(
            debtId: d3!.id,
            reason: 'Entered twice',
          );
          voidedDebt =
              f.controller.state.debts.firstWhere((d) => d.id == d3.id);
        });

        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 860,
                child: PeopleBalancesWorkspace(controller: f.controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All Records includes settled, written-off, and voided unassigned receivables.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_allRecords')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${settledDebt.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${writtenOffDebt.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${voidedDebt.id}')),
          findsOneWidget,
        );

        // Closed filter displays all three closed/voided records.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_record_filter_closed')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${settledDebt.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${writtenOffDebt.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${voidedDebt.id}')),
          findsOneWidget,
        );

        // Unassigned section preserves empty active state AND surfaces closed/voided records.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_unassigned')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No unassigned receivables'), findsOneWidget);
        expect(find.text('Closed & Voided Unassigned Records'), findsOneWidget);
        expect(
          find.byKey(ValueKey<String>('pb_debt_card_${settledDebt.id}')),
          findsOneWidget,
        );

        // Detail history sheet opens for settled and voided unassigned records.
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_debt_card_${settledDebt.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey<String>('pb_debt_card_${settledDebt.id}')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('This balance record is no longer available.'),
          findsNothing,
        );
        expect(find.text('Settled unassigned lunch'), findsWidgets);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_debt_card_${voidedDebt.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey<String>('pb_debt_card_${voidedDebt.id}')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('This balance record is no longer available.'),
          findsNothing,
        );
        expect(find.text('Voided unassigned order'), findsWidgets);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '2. System back unwinds People & Balances internal state before exiting debtsParties across wide and phone layouts',
      (WidgetTester tester) async {
        final f = await _createFinanceFixture(tester);
        late String personId;
        await tester.runAsync(() async {
          final p = await f.controller.createParty(name: 'Mekdes Tadesse');
          personId = p!.id;
        });

        // Phone layout: Overview -> People & Balances -> Section (People) -> Person detail -> back unwinds step-by-step
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));
        final shellController = DaywellShellController(
          initialTab: DaywellTabId.finance,
        );
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: f.controller,
              shellController: shellController,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finance Tools'));
        await tester.pumpAndSettle();
        final peopleNav = find.byKey(
          FinancePhoneMoreScreen.destinationKey(
            FinanceDestination.debtsParties,
          ),
        );
        await tester.ensureVisible(peopleNav);
        await tester.pumpAndSettle();
        await tester.tap(peopleNav);
        await tester.pumpAndSettle();

        final phonePeopleRow = find.byKey(
          const ValueKey<String>('pb_nav_people'),
        );
        if (phonePeopleRow.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            phonePeopleRow,
            150,
            scrollable: find
                .descendant(
                  of: find.byKey(const ValueKey<String>('pb_phone_layout')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        await tester.ensureVisible(phonePeopleRow);
        await tester.pumpAndSettle();
        await tester.tap(phonePeopleRow);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_section_people')),
          findsOneWidget,
        );

        final phonePersonTile =
            find.byKey(ValueKey<String>('pb_person_tile_$personId')).first;
        await tester.ensureVisible(phonePersonTile);
        await tester.pumpAndSettle();
        await tester.tap(phonePersonTile);
        await tester.pumpAndSettle();
        expect(find.byType(PersonDetailContent), findsOneWidget);

        // Back 1: Person Detail -> People Section
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(PersonDetailContent), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('pb_section_people')),
          findsOneWidget,
        );
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        // Back 2: People Section -> People Overview
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_section_people')),
          findsNothing,
        );
        expect(find.byType(PeopleBalancesOverviewView), findsOneWidget);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        // Back 3: Exit People & Balances -> Finance More
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        // Back 4: Exit Finance More -> Finance Overview
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Wide layout: People & Balances -> select person -> back clears person before exiting
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        await tester.pumpAndSettle();
        final widePeopleNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.debtsParties),
        );
        await tester.ensureVisible(widePeopleNav);
        await tester.pumpAndSettle();
        await tester.tap(widePeopleNav);
        await tester.pumpAndSettle();

        final widePersonTile = find.byKey(
          ValueKey<String>('pb_person_tile_$personId'),
        );
        if (widePersonTile.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            widePersonTile,
            150,
            scrollable: find
                .descendant(
                  of: find
                      .byKey(const ValueKey<String>('pb_wide_sidebar_list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        await tester.ensureVisible(widePersonTile.first);
        await tester.pumpAndSettle();
        await tester.tap(widePersonTile.first);
        await tester.pumpAndSettle();
        expect(find.byType(PersonDetailContent), findsOneWidget);

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(PersonDetailContent), findsNothing);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceOverviewTab), findsOneWidget);
      },
    );

    testWidgets(
      '3 & 10B. MoreView routes Voided Finance Entries to FinanceDestination.voidedEntries, displays Schema v18, and preserves Finance & SMS settings + Re-open Account Setup',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createAppState(tester);
        await tester.runAsync(() async {
          await created.state.financeController.completeSetup([
            AccountModel(
              id: 'acc-more-etb',
              name: 'CBE',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 100000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
          final finCtrl = created.state.financeController;
          final entry = await finCtrl.recordDirectExpense(
            accountId: 'acc-more-etb',
            categoryId: 'cat-food',
            amountCents: 5000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Mistaken charge',
          );
          await created.state.financeController.voidJournalEntry(
            entry!.id,
            'Duplicate test',
          );
        });

        final shell = DaywellShellController();
        addTearDown(shell.dispose);
        await tester.pumpWidget(
          DaywellApp(stateManager: created.state, shellController: shell),
        );
        await tester.pumpAndSettle();

        // Check Schema v18 in MoreView About dialog
        shell.openSecondaryRoute(DaywellSecondaryRoute.more);
        await tester.pumpAndSettle();
        final moreScroll = find
            .descendant(
              of: find.byType(MoreView),
              matching: find.byType(Scrollable),
            )
            .first;

        final aboutTile = find.text('About Daywell');
        await tester.scrollUntilVisible(
          aboutTile,
          200,
          scrollable: moreScroll,
        );
        await tester.ensureVisible(aboutTile);
        await tester.pumpAndSettle();
        await tester.tap(aboutTile);
        await tester.pumpAndSettle();
        expect(find.text('SQLite (Schema v18)'), findsOneWidget);
        expect(AppDatabase.currentSchemaVersion, 18);
        expect(AppStateManager.localDatabaseSchemaVersion, 18);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // Voided Finance Entries -> FinanceDestination.voidedEntries
        final voidedTile = find.text('Voided Finance Entries');
        await tester.scrollUntilVisible(
          voidedTile,
          -200,
          scrollable: moreScroll,
        );
        await tester.ensureVisible(voidedTile);
        await tester.pumpAndSettle();
        await tester.tap(voidedTile);
        await tester.pumpAndSettle();
        final voidedTab = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(voidedTab.viewMode, FinanceTransactionsViewMode.voidedOnly);
        expect(find.text('Mistaken charge'), findsOneWidget);

        // Finance & SMS settings -> FinanceDestination.legacyMore -> Re-open Account Setup works
        shell.openSecondaryRoute(DaywellSecondaryRoute.more);
        await tester.pumpAndSettle();
        final moreScroll2 = find
            .descendant(
              of: find.byType(MoreView),
              matching: find.byType(Scrollable),
            )
            .first;
        final financeSettingsTile = find.text('Finance & SMS settings');
        await tester.scrollUntilVisible(
          financeSettingsTile,
          200,
          scrollable: moreScroll2,
        );
        await tester.ensureVisible(financeSettingsTile);
        await tester.pumpAndSettle();
        await tester.tap(financeSettingsTile);
        await tester.pumpAndSettle();
        final moreTab = tester.widget<FinanceMoreTab>(
          find.byType(FinanceMoreTab),
        );
        expect(moreTab.viewMode, FinanceMoreViewMode.all);

        final reopenBtn = find.text('Re-open Account Setup');
        await tester.scrollUntilVisible(
          reopenBtn,
          200,
          scrollable: find
              .descendant(
                of: find.byType(FinanceMoreTab),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(reopenBtn);
        await tester.pumpAndSettle();
        await tester.tap(reopenBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Open Setup'));
        final resetWatch = Stopwatch()..start();
        while (created.state.financeController.state.isSetupCompleted &&
            resetWatch.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSetupWizard), findsOneWidget);
      },
    );

    test(
      '4. Manual split expenses persist ETB & manual_split metadata safely and reject non-ETB accounts',
      () async {
        final builtOmittedCurrency = DoubleEntryEngine.buildSplitExpense(
          entryId: 'je-split-domain-1',
          debtId: 'debt-split-domain-1',
          partyId: 'party-1',
          myExpenseAccountId: SystemControlAccounts.expense,
          receivableAccountId: SystemControlAccounts.receivable,
          paidAssetAccountId: 'acc-cbe',
          myShareCents: 10000,
          theirShareCents: 15000,
          occurrenceDate: '2026-11-10',
          description: 'Dinner split',
          categoryId: 'cat-food',
          notes: 'Owed via cash next week',
          sourceRef: 'manual-ref-1',
        );
        final omittedDebt = builtOmittedCurrency['debt'] as DebtModel;
        expect(omittedDebt.currencyCode, isNull);
        expect(omittedDebt.sourceType, 'manual_split');
        expect(omittedDebt.sourceRef, 'manual-ref-1');
        expect(omittedDebt.description, 'Dinner split');
        expect(omittedDebt.notes, 'Owed via cash next week');
        expect(
          PeopleBalancesUiHelpers.formatSourceType(omittedDebt.sourceType),
          'Manual Split',
        );

        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        try {
          final repo = DriftFinanceRepository(db);
          await repo.completeFinanceSetup([
            AccountModel(
              id: 'acc-etb',
              name: 'CBE',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
          await db.into(db.accountsTable).insert(
                AccountsTableCompanion.insert(
                  id: 'acc-usd',
                  name: 'USD Bank',
                  type: 'asset',
                  subType: const Value('bank'),
                  currencyCode: const Value('USD'),
                  openingBalanceCents: const Value(50000),
                  openingBalanceDate: const Value('2026-11-01'),
                  createdAt: DateTime.utc(2026, 11, 1),
                ),
              );
          final party = PartyModel(id: 'party-sara', name: 'Sara');
          await repo.createParty(party);

          await repo.recordSplitExpense(
            paidAccountId: 'acc-etb',
            myCategoryId: 'cat-food',
            myShareCents: 12000,
            theirShareCents: 18000,
            partyId: party.id,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Team coffee',
            note: 'Paid at Tomoca',
          );

          final debts = await repo.getDebts();
          final persistedDebt = debts.single;
          expect(persistedDebt.currencyCode, 'ETB');
          expect(persistedDebt.sourceType, 'manual_split');
          expect(persistedDebt.description, 'Team coffee');
          expect(persistedDebt.notes, 'Paid at Tomoca');

          await expectLater(
            repo.recordSplitExpense(
              paidAccountId: 'acc-usd',
              myCategoryId: 'cat-food',
              myShareCents: 5000,
              theirShareCents: 5000,
              partyId: party.id,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Blocked USD split',
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        } finally {
          await db.close();
        }
      },
    );

    testWidgets(
      '5, 6 & 8. Archive guard blocks gracefully without error banner, FinanceView deduplicates & dismisses controller error banners, and inline shortcuts switch Finance destinations cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFinanceFixture(
          tester,
          seedUsdAccount: true,
          seedPendingSms: true,
        );
        late String openPartyId;
        await tester.runAsync(() async {
          final p = await f.controller.createParty(name: 'Abel Kebede');
          openPartyId = p!.id;
          await f.controller.lendMoney(
            partyId: openPartyId,
            sourceAccountId: 'acc-cbe',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 11, day: 5),
            description: 'Bus ticket',
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        // Stage 2B: Overview SMS alert opens the canonical SMS Inbox directly.
        final reviewDraftsBtn = find.text('Open SMS Inbox');
        await tester.ensureVisible(reviewDraftsBtn);
        await tester.pumpAndSettle();
        await tester.tap(reviewDraftsBtn);
        await tester.pumpAndSettle();
        await _flushCrossZoneDrift(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Inline Legacy Archive button from Overview
        final overviewNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.overview),
        );
        await tester.ensureVisible(overviewNav);
        await tester.pumpAndSettle();
        await tester.tap(overviewNav);
        await tester.pumpAndSettle();
        final overviewScroll = find
            .descendant(
              of: find.byType(FinanceOverviewTab),
              matching: find.byType(Scrollable),
            )
            .first;
        final legacyCardTitle = find.textContaining('Legacy Non-ETB Archive');
        await tester.scrollUntilVisible(
          legacyCardTitle,
          200,
          scrollable: overviewScroll,
        );
        await tester.ensureVisible(legacyCardTitle);
        await tester.pumpAndSettle();
        await tester.tap(legacyCardTitle);
        await tester.pumpAndSettle();
        final openLegacyBtn = find.text('Open Legacy Archive');
        await tester.scrollUntilVisible(
          openLegacyBtn,
          200,
          scrollable: overviewScroll,
        );
        await tester.ensureVisible(openLegacyBtn);
        await tester.pumpAndSettle();
        await tester.tap(openLegacyBtn);
        await tester.pumpAndSettle();
        final legacyTab = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(legacyTab.viewMode, FinanceTransactionsViewMode.legacyOnly);

        // Navigate to People & Balances
        final peopleNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.debtsParties),
        );
        await tester.ensureVisible(peopleNav);
        await tester.pumpAndSettle();
        await tester.tap(peopleNav);
        await tester.pumpAndSettle();

        // Item 5: Archive guard dialog has only OK and triggers no error banner
        final openPartyTile = find.byKey(
          ValueKey<String>('pb_person_tile_$openPartyId'),
        );
        if (openPartyTile.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            openPartyTile,
            150,
            scrollable: find
                .descendant(
                  of: find
                      .byKey(const ValueKey<String>('pb_wide_sidebar_list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        await tester.ensureVisible(openPartyTile.first);
        await tester.pumpAndSettle();
        await tester.tap(openPartyTile.first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        expect(find.text('Cannot Archive Abel Kebede'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Archive'),
          ),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(TextButton, 'OK'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellStatusBanner), findsNothing);

        // Item 6: Trigger controller error while in People & Balances -> single FinanceView banner & Dismiss clears it
        await _flushCrossZoneDrift(tester);
        await tester.runAsync(
          () => f.controller
              .deleteAccount('non-existent-account-id')
              .timeout(const Duration(seconds: 15)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Finance Action Error'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('pb_error_banner')),
          findsNothing,
        );
        await tester.tap(find.byTooltip('Dismiss'));
        await tester.pumpAndSettle();
        expect(f.controller.state.errorMessage, isNull);
        expect(find.text('Finance Action Error'), findsNothing);
      },
    );

    testWidgets(
      '7, 9 & 10C. Destination filter isolation, retired Plan debt UI removal, and FinanceMoreTab pending commitment count parity',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFinanceFixture(tester);
        await tester.runAsync(() async {
          await f.controller.addCommitment(
            CommitmentModel(
              id: 'comm-pending-out',
              title: 'Internet bill',
              amountCents: 20000,
              dueDate: CalendarDate(year: 2026, month: 11, day: 25),
            ),
          );
          await f.controller.addCommitment(
            CommitmentModel(
              id: 'comm-paid-legacy',
              title: 'Legacy paid rent',
              amountCents: 50000,
              dueDate: CalendarDate(year: 2026, month: 11, day: 10),
              legacyPaidUnverified: true,
            ),
          );
          await f.controller.addCommitment(
            CommitmentModel(
              id: 'comm-pending-in',
              title: 'Freelance invoice',
              amountCents: 40000,
              dueDate: CalendarDate(year: 2026, month: 11, day: 28),
              direction: CommitmentDirection.inflow,
            ),
          );
        });

        // Item 9: FinancePlanTab omits debts section completely
        expect(FinancePlanTab.supportedSections.contains('debts'), isFalse);
        expect(FinancePlanTab.normalizeSection('debts'), 'all');

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinancePlanTab(
                controller: f.controller,
                initialSection: 'debts',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Debts & Parties'), findsNothing);
        expect(find.text('Debts, Loans & Parties'), findsNothing);

        // Item 10C: FinanceMoreTab uses state.pendingCommitments.length (2, excluding legacyPaidUnverified)
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceMoreTab(
                controller: f.controller,
                viewMode: FinanceMoreViewMode.all,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(f.controller.state.pendingCommitments.length, 2);
        expect(
          find.textContaining('2 bill(s) due'),
          findsOneWidget,
        );

        // Item 7: All Transactions filter state is isolated from Voided Entries
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        final allTxNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(
            FinanceDestination.allTransactions,
          ),
        );
        await tester.ensureVisible(allTxNav);
        await tester.pumpAndSettle();
        await tester.tap(allTxNav);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(FinanceView.wideSearchButtonKey),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).first,
          'CoffeeFilterToken',
        );
        await tester.pumpAndSettle();

        final voidedNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.voidedEntries),
        );
        await tester.ensureVisible(voidedNav);
        await tester.pumpAndSettle();
        await tester.tap(voidedNav);
        await tester.pumpAndSettle();
        if (find
            .byKey(FinanceTransactionsTab.searchFieldKey)
            .evaluate()
            .isEmpty) {
          await tester.tap(
            find.byKey(FinanceView.wideSearchButtonKey),
          );
          await tester.pumpAndSettle();
        }
        final voidedSearchField = tester.widget<TextField>(
          find.byType(TextField).first,
        );
        expect(voidedSearchField.controller?.text ?? '', isEmpty);
      },
    );
  });
}
