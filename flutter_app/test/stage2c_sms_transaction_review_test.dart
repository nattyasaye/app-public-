import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kBoaId = 'acc-boa';

// Synthetic anonymized SMS fixtures.
const String _kExpenseWithFeeSms =
    'Dear Customer, You have transferred ETB 200.00 to Sample Cafe on 2026-11-22 10:15:00. '
    'Service charge ETB 2.00 and VAT ETB 0.30. Total amount debited ETB 202.30. '
    'Current Balance is ETB 19,797.70. Ref: FT26330S2CEXP1';

const String _kIncomeSms =
    'Dear Sample User, Your account 1****5678 has been credited with ETB 5,000.00 from Sample Employer '
    'on 2026-11-22 09:00:00. Current Balance is ETB 25,000.00. Ref: FT26330S2CINC1';

const String _kTransferOutSms =
    'Dear Customer, You have transferred ETB 500.00 from 1****5678 to Telebirr 0900000001 '
    'on 2026-11-22 11:00:00. Service charge ETB 2.00. Current Balance is ETB 19,295.70. '
    'Ref: FT26330S2CXFER1';

const String _kTransferInSms =
    'Dear Sample User, You have received ETB 500.00 from Commercial Bank of Ethiopia account 1****5678 '
    'on 22/11/2026 11:01:00. Transaction number FT26330S2CXFER1. '
    'Your current telebirr balance is ETB 2,500.00.';

const String _kDupExpenseSms =
    'Dear Customer, Your account 1****5678 has been debited with ETB 200.00 to Sample Cafe '
    'on 2026-11-22 10:17:00. Current Balance is ETB 19,595.70. Ref: FT26330S2CDUP1';

const String _kNoticeSms =
    'Your card ending 1234 has an authorization hold notice for review. No settled amount.';

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      PartyModel sara,
    })> _createFixture(WidgetTester tester) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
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

  late PartyModel sara;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr 0001',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: _kBoaId,
        name: 'BOA Savings 9999',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    sara = (await controller.createParty(name: 'Sara Tadesse'))!;
  });

  return (db: db, controller: controller, sara: sara);
}

Widget _wrap(
  Widget child, {
  Size size = const Size(412, 915),
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        viewInsets: viewInsets,
      ),
      child: Scaffold(body: child),
    ),
  );
}

Future<void> _waitForDbAction(
  WidgetTester tester,
  bool Function() predicate,
) async {
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 25));
    if (predicate() &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2C — Unified Full-Screen SMS Transaction Review', () {
    testWidgets(
      '1. Phone Inbox opens dedicated full-screen review route directly with editable fields and preserves Inbox segment on back',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            FinanceSmsDraftsSheet(
              controller: fixture.controller,
              presentationMode: FinanceSmsDraftsPresentationMode.fullScreen,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(ValueKey<String>('sms_inbox_row_${draft.id}')));
        await tester.pumpAndSettle();

        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
        expect(find.text('Review Transaction'), findsOneWidget);
        // Stage 2D.1: hero elements are directly editable with zero duplicate Details rows.
        expect(find.byKey(const ValueKey<String>('sms_review_type_trigger')),
            findsOneWidget);
        expect(
            find.byKey(
                const ValueKey<String>('sms_review_description_trigger')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_amount_trigger')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_type_row')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_review_description_row')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_review_principal_row')),
            findsNothing);
        // Existing non-empty fee stays visible and editable.
        expect(find.byKey(const ValueKey<String>('sms_review_fee_row')),
            findsOneWidget);
        // Original SMS is one tap from the toolbar without scrolling.
        expect(
            find.byKey(const ValueKey<String>('sms_review_original_sms_btn')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_ignore_btn')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_approve_btn')),
            findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_back_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsNothing);
        expect(find.text('SMS Inbox'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Type picker enforces direction-allowed types across all 7 transaction types',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms, _kIncomeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final outgoing = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.direction == SmsDirection.outgoing,
        );
        final incoming = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.direction == SmsDirection.incoming,
        );

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: outgoing.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_type_trigger')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_type_option_expense')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_transfer')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_lend')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_repayDebt')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_income')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_type_option_borrow')),
            findsNothing);

        // Select Lend -> hides Category, shows Person, hides empty optional Due date until More details.
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_type_option_lend')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_review_category_row')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_review_person_row')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_due_date_row')),
            findsNothing);
        await tester.tap(find
            .byKey(const ValueKey<String>('sms_review_more_details_toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_review_due_date_row')),
            findsOneWidget);

        // Incoming types: Income, Transfer, Borrow, Collect repayment.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: incoming.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_type_trigger')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_type_option_income')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_transfer')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_borrow')),
            findsOneWidget);
        expect(
            find.byKey(
                const ValueKey<String>('sms_type_option_collectRepayment')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_type_option_expense')),
            findsNothing);
      },
    );

    testWidgets(
      '3–4. Dedicated Amount & Fee sheet distinguishes Principal, Fee, Total, supports Included vs On Top modes, shows breakdown, and rejects invalid fee input preserving input',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
            find.byKey(const ValueKey<String>('sms_review_amount_trigger')));
        await tester.pumpAndSettle();

        expect(find.text('Amount & Fee'), findsOneWidget);
        expect(
            find.byKey(const ValueKey<String>('sms_fee_sheet_pinned_footer')),
            findsOneWidget);
        expect(find.text('Detected SMS breakdown'), findsOneWidget);
        expect(find.text('Service charge'), findsOneWidget);
        expect(find.text('VAT'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_fee_mode_included')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_fee_mode_on_top')),
            findsOneWidget);
        // Cancel and Done are outside the scrollable ListView.
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')),
            matching: find.byType(ListView),
          ),
          findsNothing,
        );

        // Invalid negative fee preserves input and blocks Done.
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_fee_sheet_fee_field')),
          '-5',
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Amount & Fee'), findsOneWidget);
        expect(find.text('-5'), findsOneWidget);

        // Restore valid fee and toggle mode.
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_fee_sheet_fee_field')),
          '2.30',
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_fee_mode_on_top')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Charged on top'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Original SMS sheet displays complete raw message and metadata without leaving review',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Original SMS opens directly from the toolbar without scrolling.
        await tester.tap(
            find.byKey(const ValueKey<String>('sms_review_original_sms_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Original SMS'), findsWidgets);
        expect(find.text(_kExpenseWithFeeSms), findsOneWidget);
        expect(find.text('FT26330S2CEXP1'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
      },
    );

    testWidgets(
      '6. Matched transfer pair shows both sides clearly and approving creates exactly 1 transfer',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kTransferOutSms, _kTransferInSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 11, 5),
          );
        });
        final outDraft = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.direction == SmsDirection.outgoing,
        );
        final inDraft = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.direction == SmsDirection.incoming,
        );

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: outDraft.id,
              counterpartDraftId: inDraft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Matched Transfer'), findsOneWidget);
        expect(find.text('Matched alerts'), findsOneWidget);
        expect(find.textContaining('Outgoing ·'), findsOneWidget);
        expect(find.textContaining('Incoming ·'), findsOneWidget);
        expect(find.text('Approve Transfer'), findsOneWidget);

        final entriesBefore = fixture.controller.state.journalEntries.length;
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_approve_btn')));
        await _waitForDbAction(
          tester,
          () =>
              fixture.controller.state.journalEntries.length ==
              entriesBefore + 1,
        );
        expect(
            fixture.controller.state.journalEntries.length, entriesBefore + 1);
      },
    );

    testWidgets(
      '7–8. Notice has zero Approve button and duplicate confirmation preserves Cancel / Ignore Instead / Confirm Approve',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              _kNoticeSms,
              _kExpenseWithFeeSms,
              _kDupExpenseSms
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final notice = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.status == SmsDraftStatus.unrecognized,
        );
        final dupDraft = fixture.controller.state.smsDrafts.firstWhere(
          (d) => d.rawSmsText == _kDupExpenseSms,
        );
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: notice.id,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Approve'), findsNothing);
        expect(find.text('Ignore Notice'), findsOneWidget);

        // Duplicate confirmation dialog preserves Cancel / Ignore Instead / Confirm Approve.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: dupDraft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_approve_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Possible duplicate or match'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_dup_cancel_btn')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_dup_ignore_btn')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey<String>('sms_dup_confirm_approve_btn')),
            findsOneWidget);

        // Cancel leaves draft pending.
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_dup_cancel_btn')));
        await tester.pumpAndSettle();
        final afterCancel = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.id == dupDraft.id);
        expect(afterCancel.status, SmsDraftStatus.needsReview);
      },
    );

    testWidgets(
      '9–12. Direct editing exposes Save (without approving), Cancel (discards edits), and Back unsaved-changes dialog',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Edit description directly from hero -> dirty state exposes Cancel & Save.
        await tester.tap(find
            .byKey(const ValueKey<String>('sms_review_description_trigger')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_text_edit_field')),
          'Updated Cafe Visit',
        );
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('sms_review_save_btn')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey<String>('sms_review_cancel_edits_btn')),
            findsOneWidget);

        // Cancel genuinely discards edits.
        await tester.tap(
            find.byKey(const ValueKey<String>('sms_review_cancel_edits_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Updated Cafe Visit'), findsNothing);

        // Edit again and trigger Back -> unsaved-changes prompt appears.
        await tester.tap(find
            .byKey(const ValueKey<String>('sms_review_description_trigger')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('sms_text_edit_field')),
          'Saved Draft Title',
        );
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_back_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Unsaved Changes'), findsOneWidget);
        expect(find.text('Save'), findsWidgets);
        expect(find.text('Discard'), findsOneWidget);
        expect(find.text('Cancel'), findsWidgets);

        // Tap Cancel -> stays on screen preserving user input.
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
        expect(find.text('Saved Draft Title'), findsWidgets);

        // Tap Save -> persists edit WITHOUT approving.
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_save_btn')));
        await _waitForDbAction(
          tester,
          () =>
              fixture.controller.state.smsDrafts
                  .firstWhere((d) => d.id == draft.id)
                  .reviewedDescription ==
              'Saved Draft Title',
        );
        final reloaded = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.id == draft.id);
        expect(reloaded.status, SmsDraftStatus.needsReview);
        expect(reloaded.reviewedDescription, 'Saved Draft Title');
      },
    );

    testWidgets(
      '13–14. Responsive at 320dp, 960dp wide embedded, keyboard insets, and 1.6x text scale without overflow',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        // 393x852 with 1.0x text scale.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(393, 852),
            textScale: 1.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 360x800 with 1.3x text scale.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(360, 800),
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 320dp width + 1.6x text scale + keyboard inset.
        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(320, 720),
            textScale: 1.6,
            viewInsets: const EdgeInsets.only(bottom: 240),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 960dp wide embedded workspace mode.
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
        await tester
            .tap(find.byKey(ValueKey<String>('sms_inbox_row_${draft.id}')));
        await tester.pumpAndSettle();
        expect(find.byType(SmsTransactionReviewScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Stage 2D.1: empty optional fee/merchant hidden behind More details; Amount & Fee sheet pins actions with keyboard open',
      (WidgetTester tester) async {
        const feeFreeExpenseSms =
            'Dear Customer, Your account 1****5678 has been debited with ETB 120.00 '
            'on 2026-11-22 14:00:00. Current Balance is ETB 19,880.00. Ref: FT26330NOFEE1';
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [feeFreeExpenseSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 14, 5),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
            size: const Size(360, 800),
            viewInsets: const EdgeInsets.only(bottom: 260),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('sms_review_fee_row')),
            findsNothing);
        expect(find.byKey(const ValueKey<String>('sms_review_payee_row')),
            findsNothing);
        expect(
            find.byKey(
                const ValueKey<String>('sms_review_more_details_toggle')),
            findsOneWidget);

        final moreDetailsToggle = find
            .byKey(const ValueKey<String>('sms_review_more_details_toggle'));
        await tester.ensureVisible(moreDetailsToggle);
        await tester.pumpAndSettle();
        await tester.tap(moreDetailsToggle);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_review_fee_row')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_review_payee_row')),
            findsOneWidget);

        // Open Amount & Fee sheet under keyboard insets -> Cancel/Done stay visible.
        final listScrollable = find
            .descendant(
              of: find.byKey(ValueKey<String>('sms_review_list_${draft.id}')),
              matching: find.byType(Scrollable),
            )
            .first;
        final amountTrigger =
            find.byKey(const ValueKey<String>('sms_review_amount_trigger'));
        await tester.scrollUntilVisible(
          amountTrigger,
          -200,
          scrollable: listScrollable,
        );
        await tester.ensureVisible(amountTrigger);
        await tester.pumpAndSettle();
        await tester.tap(amountTrigger);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey<String>('sms_fee_sheet_cancel_btn')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('sms_fee_sheet_done_btn')),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '15. Debt fee isolation keeps bank fee out of receivable principal on Lend approval',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [_kExpenseWithFeeSms],
            receivedAtUtc: DateTime.utc(2026, 11, 22, 10, 20),
          );
        });
        final draft = fixture.controller.state.smsDrafts.single;

        await tester.pumpWidget(
          _wrap(
            SmsTransactionReviewScreen(
              controller: fixture.controller,
              draftId: draft.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_type_trigger')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('sms_type_option_lend')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_person_row')));
        await tester.pumpAndSettle();
        await tester.tap(find
            .byKey(ValueKey<String>('sms_person_option_${fixture.sara.id}')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('sms_review_approve_btn')));
        await _waitForDbAction(
          tester,
          () => fixture.controller.state.debts.isNotEmpty,
        );

        final createdDebt = fixture.controller.state.debts.single;
        expect(createdDebt.partyId, fixture.sara.id);
        expect(createdDebt.principalCents, 20000);
      },
    );
  });
}
