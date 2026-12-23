import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seedFilterBuckets = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  addTearDown(() async {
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
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-boa',
        name: 'BOA Savings 9999',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    if (seedFilterBuckets) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330F10BINBOX',
          'Your account 1****5678 was debited with ETB 120.00 for Coffee. Available Balance: ETB 19,880.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330F10BAPPR',
          'Your account 1****4321 was debited with ETB 75.00 for Taxi. Available Balance: ETB 7,675.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330F10BIGN',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
      );

      final drafts = controller.state.smsDrafts;
      final toApprove = drafts.firstWhere(
        (d) => d.rawSmsText.contains('FT26330F10BAPPR'),
      );
      final toDismiss = drafts.firstWhere(
        (d) => d.rawSmsText.contains('FT26330F10BIGN'),
      );
      final expenseCategoryId = controller.state.categories
          .firstWhere((c) => c.type == 'expense' && !c.isArchived)
          .id;

      await controller.approveSmsDraft(
        draftId: toApprove.id,
        finalType: SmsSuggestedTransactionType.expense,
        accountId: 'acc-cbe',
        categoryId: expenseCategoryId,
        occurrenceDate: CalendarDate.parse('2026-11-22'),
        description: 'Approved coffee draft',
      );
      await controller.dismissSmsDraft(toDismiss.id);
    }
  });

  return (db: db, controller: controller);
}

bool _isSegmentSelected(WidgetTester tester, String key) {
  final semanticsFinder = find.ancestor(
    of: find.byKey(ValueKey<String>(key)),
    matching: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.button == true,
    ),
  );
  return tester.widget<Semantics>(semanticsFinder.first).properties.selected ??
      false;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F10B — FinanceSmsDraftsSheet dual presentation modes', () {
    testWidgets(
      '1, 2 & 6. Default presentationMode is modalSheet with DraggableScrollableSheet, close button, view-inset padding, and modal ListView key',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        const keyboardInset = 240.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 900),
                viewInsets: EdgeInsets.only(bottom: keyboardInset),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                body: FinanceSmsDraftsSheet(controller: fixture.controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sheetWidget = tester.widget<FinanceSmsDraftsSheet>(
          find.byType(FinanceSmsDraftsSheet),
        );
        expect(
          sheetWidget.presentationMode,
          FinanceSmsDraftsPresentationMode.modalSheet,
        );

        final draggableFinder = find.byType(DraggableScrollableSheet);
        expect(draggableFinder, findsOneWidget);
        final draggable =
            tester.widget<DraggableScrollableSheet>(draggableFinder);
        expect(draggable.expand, isFalse);
        expect(draggable.initialChildSize, 0.92);
        expect(draggable.minChildSize, 0.55);
        expect(draggable.maxChildSize, 0.96);

        expect(find.byTooltip('Close SMS Inbox'), findsOneWidget);
        expect(find.byIcon(Icons.close), findsOneWidget);

        final modalListFinder = find.byKey(
          const ValueKey<FinanceSmsDraftsPresentationMode>(
            FinanceSmsDraftsPresentationMode.modalSheet,
          ),
        );
        expect(modalListFinder, findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<FinanceSmsDraftsPresentationMode>(
              FinanceSmsDraftsPresentationMode.embedded,
            ),
          ),
          findsNothing,
        );

        final modalList = tester.widget<ListView>(modalListFinder);
        expect(modalList.controller, isNotNull);
        expect(
          modalList.padding,
          const EdgeInsets.only(
            top: SharedDesignTokens.spacingSm,
            bottom: keyboardInset + SharedDesignTokens.spacingLg,
          ),
        );
      },
    );

    testWidgets(
      '3. Static FinanceSmsDraftsSheet.show opens modal bottom sheet and Close button dismisses it',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () => FinanceSmsDraftsSheet.show(
                      context,
                      controller: fixture.controller,
                    ),
                    child: const Text('Open SMS Drafts'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open SMS Drafts'));
        await tester.pumpAndSettle();

        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        expect(find.byTooltip('Close SMS Inbox'), findsOneWidget);

        await tester.tap(find.byTooltip('Close SMS Inbox'));
        await tester.pumpAndSettle();

        expect(find.byType(FinanceSmsDraftsSheet), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4, 5, 6 & 7. Embedded mode omits DraggableScrollableSheet, close button, and modal view-inset padding, retains controls, uses embedded ListView key, and switches all four filters',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, seedFilterBuckets: true);
        const keyboardInset = 240.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 900),
                viewInsets: EdgeInsets.only(bottom: keyboardInset),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                body: FinanceSmsDraftsSheet(
                  controller: fixture.controller,
                  presentationMode: FinanceSmsDraftsPresentationMode.embedded,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DraggableScrollableSheet), findsNothing);
        expect(find.byTooltip('Close SMS Inbox'), findsNothing);
        expect(find.byIcon(Icons.close), findsNothing);

        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(
          find.text('Amounts affect balances only after approval.'),
          findsOneWidget,
        );
        expect(find.byTooltip('Import & Scan'), findsOneWidget);

        final embeddedListFinder = find.byKey(
          const ValueKey<FinanceSmsDraftsPresentationMode>(
            FinanceSmsDraftsPresentationMode.embedded,
          ),
        );
        expect(embeddedListFinder, findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<FinanceSmsDraftsPresentationMode>(
              FinanceSmsDraftsPresentationMode.modalSheet,
            ),
          ),
          findsNothing,
        );

        final embeddedList = tester.widget<ListView>(embeddedListFinder);
        expect(embeddedList.controller, isNull);
        expect(
          embeddedList.padding,
          const EdgeInsets.only(
            top: SharedDesignTokens.spacingSm,
            bottom: SharedDesignTokens.spacingLg,
          ),
        );

        final needsReviewCount = fixture.controller.state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.needsReview)
            .length;
        final unrecognizedCount = fixture.controller.state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.unrecognized)
            .length;
        final approvedCount = fixture.controller.state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.approved)
            .length;
        final dismissedCount = fixture.controller.state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.dismissed)
            .length;

        expect(needsReviewCount, 1);
        expect(unrecognizedCount, 0);
        expect(approvedCount, 1);
        expect(dismissedCount, 1);

        final historyCount = approvedCount + dismissedCount;
        final inboxLabel = 'Needs Review ($needsReviewCount)';
        final noticesLabel = 'Notices ($unrecognizedCount)';
        final historyLabel = 'History ($historyCount)';

        expect(find.text(inboxLabel), findsOneWidget);
        expect(find.text(noticesLabel), findsOneWidget);
        expect(find.text(historyLabel), findsOneWidget);
        expect(_isSegmentSelected(tester, 'sms_segment_needs_review'), isTrue);

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_segment_notices')));
        await tester.pumpAndSettle();
        expect(_isSegmentSelected(tester, 'sms_segment_notices'), isTrue);
        expect(find.text('No bank notices'), findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_segment_history')));
        await tester.pumpAndSettle();
        expect(_isSegmentSelected(tester, 'sms_segment_history'), isTrue);
        expect(find.text('Approved'), findsOneWidget);
        expect(find.text('Ignored'), findsOneWidget);

        await tester.tap(
            find.byKey(const ValueKey<String>('sms_segment_needs_review')));
        await tester.pumpAndSettle();
        expect(_isSegmentSelected(tester, 'sms_segment_needs_review'), isTrue);
        expect(find.text("You're all caught up"), findsNothing);
      },
    );

    testWidgets(
      '8. Switching between modalSheet and embedded modes and disposing produces no scroll-controller or disposal errors',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, seedFilterBuckets: true);
        final modeNotifier = ValueNotifier<FinanceSmsDraftsPresentationMode>(
          FinanceSmsDraftsPresentationMode.modalSheet,
        );
        addTearDown(modeNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: ValueListenableBuilder<FinanceSmsDraftsPresentationMode>(
                valueListenable: modeNotifier,
                builder: (_, mode, __) => FinanceSmsDraftsSheet(
                  controller: fixture.controller,
                  presentationMode: mode,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);

        modeNotifier.value = FinanceSmsDraftsPresentationMode.embedded;
        await tester.pumpAndSettle();
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        expect(
          tester
              .widget<ListView>(
                find.byKey(
                  const ValueKey<FinanceSmsDraftsPresentationMode>(
                    FinanceSmsDraftsPresentationMode.embedded,
                  ),
                ),
              )
              .controller,
          isNull,
        );

        modeNotifier.value = FinanceSmsDraftsPresentationMode.modalSheet;
        await tester.pumpAndSettle();
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        expect(
          tester
              .widget<ListView>(
                find.byKey(
                  const ValueKey<FinanceSmsDraftsPresentationMode>(
                    FinanceSmsDraftsPresentationMode.modalSheet,
                  ),
                ),
              )
              .controller,
          isNotNull,
        );

        modeNotifier.value = FinanceSmsDraftsPresentationMode.embedded;
        await tester.pumpAndSettle();
        expect(find.byType(DraggableScrollableSheet), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });
}
