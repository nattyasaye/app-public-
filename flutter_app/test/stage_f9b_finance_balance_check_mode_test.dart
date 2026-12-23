import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kDisclaimerSnippet =
    'Imported SMS balances never modify your recorded ledger automatically.';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool withDiscrepancySms = false,
}) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.completeSetup([
      AccountModel(
        id: 'acc-boa-4321',
        name: 'BOA Savings 4321',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 800000, // 8,000.00 ETB
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    if (withDiscrepancySms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00.',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 20, 9, 0),
      );
    }
    return (db: db, controller: controller);
  });

  final fixture = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    fixture.controller.dispose();
    final closeFuture = fixture.db.close();
    await tester.runAsync(
      () => closeFuture.timeout(const Duration(seconds: 10)),
    );
  });
  return fixture;
}

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F9B — FinanceMoreTab balanceCheckOnly mode', () {
    testWidgets(
      '1 & 9. default constructor renders combined More view with collapsible Balance Check',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final tab = FinanceMoreTab(controller: fixture.controller);
        expect(tab.viewMode, FinanceMoreViewMode.all);

        await tester.pumpWidget(_wrapTab(tab));
        await tester.pumpAndSettle();

        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(find.text('Planning: Budgets, Bills & Goals'), findsOneWidget);
        expect(find.text('Balance Check & Reconciliation'), findsOneWidget);
        expect(find.textContaining('Categories ('), findsOneWidget);
        expect(find.text('Advanced Tools & Setup'), findsOneWidget);

        expect(find.byType(FinanceCollapsibleCard), findsNWidgets(2));
        expect(find.textContaining(_kDisclaimerSnippet), findsNothing);
        expect(find.byIcon(Icons.expand_more), findsWidgets);

        await tester.tap(find.text('Balance Check & Reconciliation'));
        await tester.pumpAndSettle();
        expect(find.textContaining(_kDisclaimerSnippet), findsOneWidget);
      },
    );

    testWidgets(
      '2–4. balanceCheckOnly displays expanded with zero discrepancies, no collapse chrome, and omits other sections',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const ValueKey<FinanceMoreViewMode>(
              FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('Balance Check & Reconciliation'), findsOneWidget);
        expect(find.text('All Matched'), findsOneWidget);
        expect(find.textContaining(_kDisclaimerSnippet), findsOneWidget);
        expect(find.text('BOA Savings 4321'), findsOneWidget);

        // No collapse chevron or header InkWell.
        expect(find.byType(FinanceCollapsibleCard), findsNothing);
        expect(find.byIcon(Icons.expand_more), findsNothing);
        expect(find.byIcon(Icons.expand_less), findsNothing);
        expect(
          find.ancestor(
            of: find.text('Balance Check & Reconciliation'),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );

        // Tapping header text keeps body expanded.
        await tester.tap(find.text('Balance Check & Reconciliation'));
        await tester.pumpAndSettle();
        expect(find.textContaining(_kDisclaimerSnippet), findsOneWidget);

        // Other four More sections are absent.
        expect(
          find.text('Review and import bank or Telebirr SMS alerts safely'),
          findsNothing,
        );
        expect(find.text('Planning: Budgets, Bills & Goals'), findsNothing);
        expect(find.textContaining('Categories ('), findsNothing);
        expect(find.text('Advanced Tools & Setup'), findsNothing);
      },
    );

    testWidgets(
      '5 & 8. displays recorded balance, SMS balance, and signed difference without modifying ledger data',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, withDiscrepancySms: true);
        final stateBefore = fixture.controller.state;
        final initialEntryCount = stateBefore.journalEntries.length;
        final boaAccount = stateBefore.accounts.firstWhere(
          (a) => a.id == 'acc-boa-4321',
        );
        final initialBalance = stateBefore.getAccountBalanceCents(boaAccount);

        final summaries = FinanceReconciliationHelper.buildAccountSummaries(
          accounts: stateBefore.accounts,
          entries: stateBefore.journalEntries,
          postings: stateBefore.postings,
          smsDrafts: stateBefore.smsDrafts,
        );
        final boaSummary = summaries.firstWhere(
          (s) => s.accountId == 'acc-boa-4321',
        );
        expect(boaSummary.isDiscrepancy, isTrue);
        expect(boaSummary.recordedBalanceCents, 800000);
        expect(boaSummary.reportedBalanceCents, 775000);
        expect(boaSummary.differenceCents!.abs(), 25000);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 Difference(s)'), findsOneWidget);
        expect(find.text('Differs'), findsOneWidget);
        expect(
          find.textContaining(
            FinanceUiFormatters.formatEtbCents(boaSummary.recordedBalanceCents),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            FinanceUiFormatters.formatEtbCents(
              boaSummary.reportedBalanceCents!,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            FinanceUiFormatters.formatEtbCents(
              boaSummary.differenceCents!,
              includePlusSign: true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('Open SMS Inbox (1)'), findsOneWidget);

        // Read-only guarantee: no automatic ledger mutation occurred.
        final stateAfter = fixture.controller.state;
        expect(stateAfter.journalEntries.length, initialEntryCount);
        expect(stateAfter.getAccountBalanceCents(boaAccount), initialBalance);
      },
    );

    testWidgets(
      '6. SMS Drafts and Add Missing Transaction buttons open their sheets',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, withDiscrepancySms: true);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open SMS Inbox (1)'));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        Navigator.of(tester.element(find.byType(FinanceSmsDraftsSheet))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add Missing Transaction'));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
      },
    );

    testWidgets(
      '7. Open Accounts button shows and fires callback only when provided',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        var openedAccounts = 0;

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Open Accounts'), findsNothing);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
              onOpenAccounts: () => openedAccounts += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Open Accounts'), findsOneWidget);

        await tester.tap(find.text('Open Accounts'));
        await tester.pump();
        expect(openedAccounts, 1);
      },
    );
  });
}
