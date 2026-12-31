import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_setup_wizard.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _FailOnceSetupRepository extends DriftFinanceRepository {
  bool shouldFailNextComplete = true;

  _FailOnceSetupRepository(super.db);

  @override
  Future<void> completeFinanceSetup(List<AccountModel> accounts) async {
    if (shouldFailNextComplete) {
      shouldFailNextComplete = false;
      throw StateError('Simulated transient persistence error');
    }
    await super.completeFinanceSetup(accounts);
  }
}

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  String reason = 'Condition did not become true in time.',
}) async {
  final watch = Stopwatch()..start();
  while (!predicate()) {
    if (watch.elapsed > const Duration(seconds: 12)) {
      throw StateError(reason);
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
}

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
  bool wrapInFinanceScope = true,
}) {
  Widget body = Scaffold(body: SafeArea(child: child));
  if (wrapInFinanceScope) {
    body = FinanceThemeScope(child: body);
  }
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
          viewInsets: viewInsets,
        ),
        child: widget!,
      );
    },
    home: body,
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool completeSetup = true,
  bool failOnceOnSetup = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = failOnceOnSetup
      ? _FailOnceSetupRepository(db)
      : DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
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
    if (completeSetup) {
      await controller.completeSetup([
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Checking',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          openingBalanceCents: 2000000,
          openingBalanceDate: CalendarDate.today().toIsoString(),
        ),
        AccountModel(
          id: 'acc-vault',
          name: 'Emergency Vault',
          type: AccountType.asset,
          subType: AccountSubType.savingsVault,
          openingBalanceCents: 500000,
          openingBalanceDate: CalendarDate.today().toIsoString(),
        ),
      ]);
      await controller.ensurePartyId('Selamawit');
    } else {
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

Finder _composerField(String label) => find.descendant(
      of: find.widgetWithText(DaywellTextField, label),
      matching: find.byType(TextFormField),
    );

Finder _modeSegment(String label) => find.descendant(
      of: find.byType(DaywellSegmentedControl<FinanceComposerMode>),
      matching: find.text(label),
    );

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.4 — Transaction Composer', () {
    testWidgets(
      '1. Presents showDaywellSheet host, all 6 modes, conditional fields, '
      'amount tabular hero, fee user-responsibility, and submits Split',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 840));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        bool? lastResult;

        await tester.pumpWidget(
          _wrapHost(
            Builder(
              builder: (ctx) => Center(
                child: DaywellButton.finance(
                  label: 'Open Composer',
                  onPressed: () async {
                    lastResult = await FinanceComposerSheet.show(
                      ctx,
                      controller: fixture.controller,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        await tester.tap(find.text('Open Composer'));
        await _settle(tester);

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);

        for (final label in const ['Expense', 'Income', 'Transfer']) {
          expect(_modeSegment(label), findsOneWidget);
        }
        final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
        expect(
          find.descendant(of: moreBtn, matching: find.text('More')),
          findsOneWidget,
        );
        await tester.tap(moreBtn);
        await _settle(tester);
        final moreSheet = find.byType(DaywellActionSheet<FinanceComposerMode>);
        for (final label in const [
          'Split Expense',
          'Lend',
          'Borrow',
          'Collect Repayment',
          'Pay Back Debt',
        ]) {
          expect(
            find.descendant(of: moreSheet, matching: find.text(label)),
            findsOneWidget,
          );
        }
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Hero amount input uses tabular figures.
        final editableAmount = tester.widget<EditableText>(
          find.descendant(
            of: _composerField('Amount (ETB) *'),
            matching: find.byType(EditableText),
          ),
        );
        expect(
          editableAmount.style.fontFeatures
              ?.contains(const FontFeature.tabularFigures()),
          isTrue,
        );

        // Expense -> Transfer -> Vault & Destination Account visible only there.
        expect(find.text('Destination Account'), findsNothing);
        await tester.ensureVisible(_modeSegment('Transfer'));
        await tester.tap(_modeSegment('Transfer'));
        await _settle(tester);
        expect(find.text('Destination Account'), findsOneWidget);

        // Income hides fee field, shows payee.
        await tester.ensureVisible(_modeSegment('Income'));
        await tester.tap(_modeSegment('Income'));
        await _settle(tester);
        expect(
          find.widgetWithText(
            DaywellTextField,
            'Bank / Service Fee (ETB, optional)',
          ),
          findsNothing,
        );
        expect(
          find.widgetWithText(DaywellTextField, 'Source / Payer (optional)'),
          findsOneWidget,
        );

        // Expense fee remains user expense (no receivable created).
        await tester.ensureVisible(_modeSegment('Expense'));
        await tester.tap(_modeSegment('Expense'));
        await _settle(tester);
        await tester.enterText(_composerField('Amount (ETB) *'), '300.00');
        await _settle(tester);
        await tester.ensureVisible(
          _composerField('Bank / Service Fee (ETB, optional)'),
        );
        await tester.enterText(
          _composerField('Bank / Service Fee (ETB, optional)'),
          '12.50',
        );
        await _settle(tester);
        expect(
          find.textContaining('Total deduction: 312.50 ETB'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Post Expense'));
        await tester.tap(find.text('Post Expense'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);
        expect(lastResult, isTrue);
        expect(fixture.controller.state.debts, isEmpty);

        // Open Split Expense and verify split totals + party receivable only.
        await tester.tap(find.text('Open Composer'));
        await _settle(tester);
        await tester.ensureVisible(
          find.byKey(FinanceComposerSheet.moreTypesButtonKey),
        );
        await tester.tap(find.byKey(FinanceComposerSheet.moreTypesButtonKey));
        await _settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellActionSheet<FinanceComposerMode>),
            matching: find.text('Split Expense'),
          ),
        );
        await _settle(tester);

        await tester.enterText(
          _composerField('My Share Amount (ETB) *'),
          '150',
        );
        await tester.enterText(
          _composerField('Their Share / Receivable (ETB) *'),
          '250',
        );
        await _settle(tester);
        expect(find.text('Total Paid: 400.00 ETB'), findsOneWidget);

        await tester.ensureVisible(find.text('Post Split Expense'));
        await tester.tap(find.text('Post Split Expense'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        expect(fixture.controller.state.debts.length, 1);
        expect(fixture.controller.state.debts.first.principalCents, 25000);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Protects clean vs dirty sheet across Back/Close/Save/Discard/Cancel, '
      'validates decimal limits, supports edit correction & keyboard insets',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 840));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        JournalEntryModel? seeded;
        await tester.runAsync(() async {
          seeded = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: 'cat-food',
            amountCents: 40000,
            date: CalendarDate.today(),
            description: 'Initial Lunch',
          );
        });

        bool? result;
        await tester.pumpWidget(
          _wrapHost(
            viewInsets: const EdgeInsets.only(bottom: 240),
            Builder(
              builder: (ctx) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellButton.finance(
                      label: 'New Entry',
                      onPressed: () async {
                        result = await FinanceComposerSheet.show(
                          ctx,
                          controller: fixture.controller,
                        );
                      },
                    ),
                    DaywellButton.finance(
                      label: 'Edit Entry',
                      onPressed: () async {
                        result = await FinanceComposerSheet.show(
                          ctx,
                          controller: fixture.controller,
                          editingEntry: seeded,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Clean composer closes immediately returning false.
        await tester.tap(find.text('New Entry'));
        await _settle(tester);
        await tester.tap(find.byKey(FinanceComposerSheet.cancelButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsNothing);
        expect(result, isFalse);

        // Invalid decimal rejected cleanly without closing.
        await tester.tap(find.text('New Entry'));
        await _settle(tester);
        await tester.enterText(_composerField('Amount (ETB) *'), '12.345');
        await _settle(tester);
        await tester.tap(find.text('Post Expense'));
        await _settle(tester);
        expect(find.textContaining('valid ETB amount'), findsOneWidget);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);

        // Dirty Back prompts DaywellUnsavedChangesDialog -> Cancel stays,
        // Save validates & fixes then persists on valid edit.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellUnsavedChangesDialog),
            matching: find.text('Cancel'),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);

        // Fix amount to valid and save via dirty dialog Save.
        await tester.enterText(_composerField('Amount (ETB) *'), '120.50');
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellUnsavedChangesDialog),
            matching: find.text('Save'),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);
        expect(result, isTrue);

        // Edit mode requires Correction Reason and persists replacement.
        await tester.tap(find.text('Edit Entry'));
        await _settle(tester);
        expect(find.text('Edit Transaction'), findsOneWidget);
        expect(
          _composerField('Correction Reason *'),
          findsOneWidget,
        );
        await tester.enterText(
          _composerField('Amount (ETB) *'),
          '450.00',
        );
        await tester.tap(find.text('Save Correction'));
        await _settle(tester);
        expect(
          find.text('Provide a reason for correcting this ledger entry.'),
          findsOneWidget,
        );

        await tester.ensureVisible(_composerField('Correction Reason *'));
        await tester.enterText(
          _composerField('Correction Reason *'),
          'Updated bill amount',
        );
        await tester.tap(find.text('Save Correction'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);
        expect(result, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Composer adapts in Dark mode, 320dp at 2.0x text scale, 48dp '
      'close button, and leaves non-Finance DaywellTheme untouched',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        late ThemeData capturedNonFinanceTheme;

        await tester.pumpWidget(
          _wrapHost(
            themeMode: ThemeMode.dark,
            textScale: 2.0,
            wrapInFinanceScope: false,
            Builder(
              builder: (ctx) {
                capturedNonFinanceTheme = Theme.of(ctx);
                return FinanceComposerSheet(controller: fixture.controller);
              },
            ),
          ),
        );
        await _settle(tester);

        expect(
            DaywellFinanceTheme.isActive(tester.element(
              find.byType(FinanceComposerSheet),
            )),
            isFalse);
        expect(
          capturedNonFinanceTheme.colorScheme.surface,
          DaywellTheme.dark.colorScheme.surface,
        );

        final closeBox =
            tester.getSize(find.byKey(FinanceComposerSheet.cancelButtonKey));
        expect(closeBox.width, greaterThanOrEqualTo(48.0));
        expect(closeBox.height, greaterThanOrEqualTo(48.0));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 4.4 — Account Setup Wizard', () {
    testWidgets(
      '4. Guided per-account progression stages multi-account entry, allows '
      'editing without data loss, withholds opening entries until Confirm, '
      'and skips zero-balance opening entries',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 840));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester, completeSetup: false);

        await tester.pumpWidget(
          _wrapHost(
            FinanceSetupWizard(controller: fixture.controller),
            wrapInFinanceScope: false,
          ),
        );
        await _settle(tester);

        expect(find.text('Step 1 of 4'), findsOneWidget);
        expect(find.text('Add an Account'), findsOneWidget);
        expect(fixture.controller.state.accounts, isEmpty);
        expect(fixture.controller.state.journalEntries, isEmpty);

        // Step 1 -> Step 2, verify validation on empty name.
        await tester.tap(find.text('Add an Account'));
        await _settle(tester);
        expect(find.text('Step 2 of 4'), findsOneWidget);
        await tester.tap(find.text('Save Account'));
        await _settle(tester);
        expect(find.text('Enter a name for this account.'), findsOneWidget);

        // Add first account (CBE, 5000.00).
        await tester.enterText(_composerField('Account Name *'), 'CBE');
        await tester.enterText(_composerField('Opening Balance (ETB)'), '5000');
        await _settle(tester);
        await tester.tap(find.text('Save Account'));
        await _settle(tester);

        expect(find.text('Step 3 of 4'), findsOneWidget);
        expect(find.text('Added Accounts (1)'), findsOneWidget);
        expect(find.text('CBE'), findsOneWidget);
        // Zero premature persistence before confirmation!
        expect(fixture.controller.state.accounts, isEmpty);
        expect(fixture.controller.state.journalEntries, isEmpty);

        // Add second account (Emergency Vault, 1200.00) + third (Zero Cash).
        await tester.tap(find.text('Add Another Account'));
        await _settle(tester);
        await tester.enterText(_composerField('Account Name *'), 'Safe Vault');
        await tester.tap(find.byType(DropdownButtonFormField<AccountSubType>));
        await _settle(tester);
        await tester.tap(find.text('Savings Vault (Protected)').last);
        await _settle(tester);
        await tester.enterText(
          _composerField('Opening Balance (ETB)'),
          '1200',
        );
        await tester.ensureVisible(find.text('Save Account'));
        await tester.tap(find.text('Save Account'));
        await _settle(tester);

        await tester.tap(find.text('Add Another Account'));
        await _settle(tester);
        await tester.enterText(_composerField('Account Name *'), 'Pocket Cash');
        await tester.ensureVisible(find.text('Save Account'));
        await tester.tap(find.text('Save Account'));
        await _settle(tester);

        expect(find.text('Added Accounts (3)'), findsOneWidget);

        // Continue to Review (Step 4 of 4) and edit CBE from Review cleanly.
        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await _settle(tester);
        expect(find.text('Step 4 of 4'), findsOneWidget);
        expect(find.text('Starting Balance Summary'), findsOneWidget);
        expect(find.text('5,000.00 ETB'), findsWidgets);
        expect(find.text('1,200.00 ETB'), findsWidgets);
        expect(find.text('Zero balance'), findsOneWidget);

        // Edit CBE balance to 6500 without losing Safe Vault or Pocket Cash.
        await tester.tap(find.text('CBE'));
        await _settle(tester);
        expect(find.text('Step 2 of 4'), findsOneWidget);
        await tester.enterText(
          _composerField('Opening Balance (ETB)'),
          '6500',
        );
        await tester.ensureVisible(find.text('Update Account'));
        await tester.tap(find.text('Update Account'));
        await _settle(tester);

        expect(find.text('Step 4 of 4'), findsOneWidget);
        expect(find.text('6,500.00 ETB'), findsWidgets);
        expect(find.text('Safe Vault'), findsOneWidget);
        expect(find.text('Pocket Cash'), findsOneWidget);
        expect(fixture.controller.state.accounts, isEmpty);

        // Confirm Setup -> persists 3 ETB accounts, 2 opening entries only.
        await tester.ensureVisible(find.text('Confirm Setup'));
        await tester.tap(find.text('Confirm Setup'));
        await _pumpUntil(
          tester,
          () => fixture.controller.state.isSetupCompleted,
        );
        await _settle(tester);

        final accounts = fixture.controller.state.accounts
            .where((a) => !a.isSystem)
            .toList();
        expect(accounts.length, 3);
        expect(accounts.every((a) => a.currencyCode == 'ETB'), isTrue);
        final openingEntries = fixture.controller.state.journalEntries
            .where(
              (e) => fixture.controller.state.postings.any(
                (p) =>
                    p.entryId == e.id &&
                    p.accountId == SystemControlAccounts.equity,
              ),
            )
            .toList();
        expect(openingEntries.length, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Retrying Confirm Setup after failure recovers idempotently without '
      'duplicate accounts or duplicate opening-balance entries, and Skip Setup '
      'completes cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(
          tester,
          completeSetup: false,
          failOnceOnSetup: true,
        );

        await tester.pumpWidget(
          _wrapHost(
            FinanceSetupWizard(controller: fixture.controller),
            themeMode: ThemeMode.dark,
            textScale: 2.0,
          ),
        );
        await _settle(tester);

        // Quick Start preset enters Step 2 prefilled.
        await tester.ensureVisible(find.text('Telebirr'));
        await tester.tap(find.text('Telebirr'));
        await _settle(tester);
        expect(find.text('Step 2 of 4'), findsOneWidget);

        await tester.ensureVisible(_composerField('Opening Balance (ETB)'));
        await tester.enterText(
          _composerField('Opening Balance (ETB)'),
          '1500.00',
        );
        await tester.ensureVisible(find.text('Save Account'));
        await tester.tap(find.text('Save Account'));
        await _settle(tester);

        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await _settle(tester);

        // First Confirm fails cleanly and shows error banner while keeping draft.
        await tester.ensureVisible(find.text('Confirm Setup'));
        await tester.tap(find.text('Confirm Setup'));
        await _settle(tester);
        expect(fixture.controller.state.isSetupCompleted, isFalse);
        expect(find.textContaining('Simulated transient persistence error'),
            findsOneWidget);
        expect(find.text('Telebirr'), findsOneWidget);

        // Retry succeeds with 1 account & 1 opening entry (zero duplicates).
        await tester.ensureVisible(find.text('Confirm Setup'));
        await tester.tap(find.text('Confirm Setup'));
        await _pumpUntil(
          tester,
          () => fixture.controller.state.isSetupCompleted,
        );
        await _settle(tester);

        final activeAccs = fixture.controller.state.accounts
            .where((a) => !a.isSystem)
            .toList();
        expect(activeAccs.length, 1);
        expect(
          fixture.controller.state.journalEntries
              .where(
                (e) => fixture.controller.state.postings.any(
                  (p) =>
                      p.entryId == e.id &&
                      p.accountId == SystemControlAccounts.equity,
                ),
              )
              .length,
          1,
        );

        // Verify Skip Setup on a fresh unsetup wizard completes cleanly
        // with zero accounts or opening-balance entries.
        final skipFixture = await _createFixture(tester, completeSetup: false);
        await tester.pumpWidget(
          _wrapHost(
            FinanceSetupWizard(controller: skipFixture.controller),
            themeMode: ThemeMode.dark,
            textScale: 2.0,
          ),
        );
        await _settle(tester);
        await tester.ensureVisible(find.text('Skip Setup'));
        await tester.tap(find.text('Skip Setup'));
        await _pumpUntil(
          tester,
          () => skipFixture.controller.state.isSetupCompleted,
        );
        await _settle(tester);
        expect(
          skipFixture.controller.state.accounts.where((a) => !a.isSystem),
          isEmpty,
        );
        expect(skipFixture.controller.state.journalEntries, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
