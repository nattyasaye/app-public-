import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/repositories/daily_rhythm_repository.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_contracts.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/feedback/daywell_finance_feedback.dart';
import 'package:personal_management_app/ui/widgets/finance/daily_finance_review_reminder.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe-c81';
const String _kFoodCatId = 'cat-food';
const String _kTodayIso = '2026-11-10';
const String _kNextDayIso = '2026-11-11';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  Size surfaceSize = const Size(393, 852),
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          size: surfaceSize,
          textScaler: TextScaler.linear(textScale),
        ),
        child: widget!,
      );
    },
    home: Scaffold(
      body: SafeArea(
        child: FinanceThemeScope(child: child),
      ),
    ),
  );
}

Future<
    ({
      AppDatabase db,
      FinanceController financeController,
      DailyRhythmController dailyRhythmController,
    })> _createFixture({
  DateTime? initialTodayUtc,
}) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  await db.ensureInitialized();
  final financeController = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  final dailyRhythmController = DailyRhythmController(
    repository: DriftDailyRhythmRepository(db),
    readAppSetting: db.readAppSetting,
    writeAppSetting: db.writeAppSetting,
  );

  await financeController.completeSetup([
    AccountModel(
      id: _kCbeId,
      name: 'CBE Main',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'ETB',
      openingBalanceCents: 2500000,
      openingBalanceDate: '2026-09-01',
    ),
  ]);
  await dailyRhythmController.loadAll(todayInstant: initialTodayUtc);
  return (
    db: db,
    financeController: financeController,
    dailyRhythmController: dailyRhythmController,
  );
}

Future<void> _disposeFixture(
  ({
    AppDatabase db,
    FinanceController financeController,
    DailyRhythmController dailyRhythmController,
  }) fixture,
) async {
  fixture.dailyRhythmController.dispose();
  fixture.financeController.dispose();
  await fixture.db.close().timeout(const Duration(seconds: 10));
}

Future<void> _insertPendingSmsDraft(
  AppDatabase db, {
  required String id,
  required DateTime timestamp,
  int principalCents = 15000,
}) {
  return db.into(db.smsDraftsTable).insert(
        SmsDraftsTableCompanion.insert(
          id: id,
          provider: 'cbe',
          fingerprint: 'fp-c81-$id',
          suggestedType: const Value('expense'),
          direction: const Value('outgoing'),
          principalCents: Value(principalCents),
          serviceFeeCents: const Value(0),
          vatCents: const Value(0),
          otherChargesCents: const Value(0),
          transactionTimestampUtc: Value(timestamp),
          receivedAtUtc: timestamp,
          confidence: const Value('high'),
          status: const Value('needs_review'),
          suggestedAccountId: const Value(_kCbeId),
          rawSmsText: 'Debited ETB 150.00 at Market.',
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
      );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C8.1 — Domain rules & backup exclusion', () {
    test('snooze payload round-trips and rejects malformed JSON', () {
      final original = DailyRhythmWorkflows.createFinanceReviewSnooze(
        todayIso: _kTodayIso,
        nowUtc: DateTime.utc(2026, 11, 10, 17, 30),
      );
      expect(
        original.snoozedUntilUtc,
        DateTime.utc(2026, 11, 10, 19, 30),
      );

      final decoded = DailyFinanceReviewSnooze.tryDecode(original.encode());
      expect(decoded, equals(original));
      expect(DailyFinanceReviewSnooze.tryDecode(''), isNull);
      expect(DailyFinanceReviewSnooze.tryDecode('not-json'), isNull);
      expect(DailyFinanceReviewSnooze.tryDecode('{"dateIso":"bad"}'), isNull);
    });

    test('snooze key uses device_ prefix and is excluded from backups', () {
      const key = DailyRhythmWorkflows.financeReviewReminderSnoozeKey;
      expect(key, startsWith('device_'));
      expect(AppSettingsBackupPolicy.isSecretOrDeviceKey(key), isTrue);
      expect(AppSettingsBackupPolicy.isExportableUserSetting(key), isFalse);
      expect(AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(key), true);
    });

    test('eligibility preserves 20:00 EAT gate and zero-transaction days', () {
      // 16:59 UTC == 19:59 EAT (hidden).
      final before = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: null,
        todayIso: _kTodayIso,
        snooze: null,
        nowUtc: DateTime.utc(2026, 11, 10, 16, 59),
      );
      expect(before.phase, DailyFinanceReviewReminderPhase.hidden);
      expect(before.isVisible, isFalse);

      // 17:00 UTC == 20:00 EAT (active even with no record/transactions).
      final atWindow = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: null,
        todayIso: _kTodayIso,
        snooze: null,
        nowUtc: DateTime.utc(2026, 11, 10, 17, 0),
      );
      expect(atWindow.phase, DailyFinanceReviewReminderPhase.active);
      expect(atWindow.shouldAutoPresent, isTrue);
    });

    test('2-hour snooze suppresses before expiry and re-activates after', () {
      final snooze = DailyRhythmWorkflows.createFinanceReviewSnooze(
        todayIso: _kTodayIso,
        nowUtc: DateTime.utc(2026, 11, 10, 17, 0), // 20:00 EAT
      );

      final during = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: DailyRhythmDayEntity.empty(_kTodayIso),
        todayIso: _kTodayIso,
        snooze: snooze,
        nowUtc: DateTime.utc(2026, 11, 10, 18, 59), // 21:59 EAT
      );
      expect(during.phase, DailyFinanceReviewReminderPhase.snoozed);
      expect(during.isVisible, isTrue);
      expect(during.shouldAutoPresent, isFalse);
      expect(during.shouldClearStaleSnooze, isFalse);

      final expired = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: DailyRhythmDayEntity.empty(_kTodayIso),
        todayIso: _kTodayIso,
        snooze: snooze,
        nowUtc: DateTime.utc(2026, 11, 10, 19, 0), // 22:00 EAT
      );
      expect(expired.phase, DailyFinanceReviewReminderPhase.active);
      expect(expired.shouldAutoPresent, isTrue);
      expect(expired.shouldClearStaleSnooze, isTrue);
    });

    test(
      'midnight rollover prevents yesterday reminder from reappearing '
      'before next day 20:00 EAT cycle',
      () {
        // Snoozed at 23:30 EAT (20:30 UTC) -> expires 01:30 EAT (22:30 UTC).
        final snooze = DailyRhythmWorkflows.createFinanceReviewSnooze(
          todayIso: _kTodayIso,
          nowUtc: DateTime.utc(2026, 11, 10, 20, 30),
        );

        // Next day 01:00 EAT (22:00 UTC) — before snooze expiry.
        final earlyNextDay = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
          record: null,
          todayIso: _kNextDayIso,
          snooze: snooze,
          nowUtc: DateTime.utc(2026, 11, 10, 22, 0),
        );
        expect(earlyNextDay.phase, DailyFinanceReviewReminderPhase.hidden);
        expect(earlyNextDay.shouldClearStaleSnooze, isTrue);

        // Next day 02:00 EAT (23:00 UTC) — after snooze expiry.
        final afterExpiry = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
          record: null,
          todayIso: _kNextDayIso,
          snooze: snooze,
          nowUtc: DateTime.utc(2026, 11, 10, 23, 0),
        );
        expect(afterExpiry.phase, DailyFinanceReviewReminderPhase.hidden);
        expect(afterExpiry.shouldClearStaleSnooze, isTrue);

        // Next day 20:00 EAT (17:00 UTC) — new cycle starts normally.
        final nextCycle = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
          record: null,
          todayIso: _kNextDayIso,
          snooze: snooze,
          nowUtc: DateTime.utc(2026, 11, 11, 17, 0),
        );
        expect(nextCycle.phase, DailyFinanceReviewReminderPhase.active);
        expect(nextCycle.shouldClearStaleSnooze, isTrue);
      },
    );

    test('closed statuses hide reminder and needs_reconfirmation stays active',
        () {
      final snooze = DailyRhythmWorkflows.createFinanceReviewSnooze(
        todayIso: _kTodayIso,
        nowUtc: DateTime.utc(2026, 11, 10, 17, 0),
      );
      const closedNoTx = DailyRhythmDayEntity(
        dateIso: _kTodayIso,
        financeCloseStatus:
            DailyRhythmFinanceCloseStatuses.closedNoTransactions,
      );
      final evalClosed = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: closedNoTx,
        todayIso: _kTodayIso,
        snooze: snooze,
        nowUtc: DateTime.utc(2026, 11, 10, 17, 30),
      );
      expect(evalClosed.phase, DailyFinanceReviewReminderPhase.hidden);
      expect(evalClosed.shouldClearStaleSnooze, isTrue);

      const reconfirm = DailyRhythmDayEntity(
        dateIso: _kTodayIso,
        financeCloseStatus: DailyRhythmFinanceCloseStatuses.needsReconfirmation,
      );
      final evalReconfirm = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: reconfirm,
        todayIso: _kTodayIso,
        snooze: null,
        nowUtc: DateTime.utc(2026, 11, 10, 18, 0),
      );
      expect(evalReconfirm.phase, DailyFinanceReviewReminderPhase.active);
      expect(evalReconfirm.needsReconfirmation, isTrue);
    });
  });

  group('Stage C8.1 — Controller & app_settings persistence', () {
    test(
      'keeps schemaVersion 18, persists snooze across reload, clears on '
      'confirm/reopen/SMS reconfirm, and preserves snooze on unrelated writes',
      () async {
        final nowUtc = DateTime.utc(2026, 11, 10, 17, 30); // 20:30 EAT
        final fixture = await _createFixture(initialTodayUtc: nowUtc);
        addTearDown(() => _disposeFixture(fixture));

        expect(fixture.db.schemaVersion, 18);

        final saved =
            await fixture.dailyRhythmController.snoozeFinanceReviewReminder(
          todayIso: _kTodayIso,
          nowUtc: nowUtc,
        );
        expect(saved, isNotNull);

        final raw = await fixture.db.readAppSetting(
          DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
        );
        expect(raw, isNotNull);
        expect(DailyFinanceReviewSnooze.tryDecode(raw), equals(saved));

        // Unrelated Faith mutation preserves active snooze.
        await fixture.dailyRhythmController.updateFaith(
          dateIso: _kTodayIso,
          bibleStudyDone: true,
          todayInstant: nowUtc,
        );
        expect(
          fixture.dailyRhythmController.state.financeReviewSnooze,
          equals(saved),
        );

        // Reload restores persisted snooze cleanly.
        await fixture.dailyRhythmController.loadAll(
          todayInstant: DateTime.utc(2026, 11, 10, 18, 0),
        );
        expect(
          fixture.dailyRhythmController.state.financeReviewSnooze,
          equals(saved),
        );

        // Confirm zero-transaction day -> closed_no_transactions & clears.
        final cbeBefore = fixture.financeController.state.accounts
            .firstWhere((a) => a.id == _kCbeId);
        final balBefore =
            fixture.financeController.state.getAccountBalanceCents(cbeBefore);
        final entriesBefore =
            fixture.financeController.state.journalEntries.length;

        final closeRes =
            await fixture.dailyRhythmController.confirmFinanceClose(
          dateIso: _kTodayIso,
          entries: fixture.financeController.state.journalEntries,
          nowIso: DateTime.utc(2026, 11, 10, 18, 5).toIso8601String(),
          todayInstant: DateTime.utc(2026, 11, 10, 18, 5),
        );
        expect(closeRes.applied, isTrue);
        expect(
          closeRes.record.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        );
        expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);
        final afterClear = await fixture.db.readAppSetting(
          DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
        );
        expect(afterClear ?? '', isEmpty);

        // Balances and entries untouched.
        expect(
          fixture.financeController.state.journalEntries.length,
          entriesBefore,
        );
        expect(
          fixture.financeController.state.getAccountBalanceCents(cbeBefore),
          balBefore,
        );

        // Re-snooze then receive a new relevant SMS draft -> needs_reconfirm.
        await fixture.dailyRhythmController.snoozeFinanceReviewReminder(
          todayIso: _kTodayIso,
          nowUtc: DateTime.utc(2026, 11, 10, 18, 10),
        );
        final smsDraft = FinanceSmsDraftModel(
          id: 'sms-reopen-1',
          provider: SmsProvider.cbe,
          fingerprint: 'fp-reopen-1',
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: 25000,
          receivedAtUtc: DateTime.utc(2026, 11, 10, 18, 15),
          transactionDateIso: _kTodayIso,
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          rawSmsText: 'Debited ETB 250.00',
        );
        final smsRes =
            await fixture.dailyRhythmController.handleFinanceSmsDraftsImported(
          newlyImportedDrafts: [smsDraft],
          nowIso: DateTime.utc(2026, 11, 10, 18, 16).toIso8601String(),
          todayInstant: DateTime.utc(2026, 11, 10, 18, 16),
        );
        expect(smsRes, isNotNull);
        expect(
          smsRes!.record.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
        expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);

        // Reopen also clears any snooze.
        await fixture.dailyRhythmController.snoozeFinanceReviewReminder(
          todayIso: _kTodayIso,
          nowUtc: DateTime.utc(2026, 11, 10, 18, 20),
        );
        await fixture.dailyRhythmController.reopenFinanceDay(
          dateIso: _kTodayIso,
          todayInstant: DateTime.utc(2026, 11, 10, 18, 21),
        );
        expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);
      },
    );

    test('loadAll clears corrupted persisted snooze payload', () async {
      final fixture = await _createFixture(
        initialTodayUtc: DateTime.utc(2026, 11, 10, 17, 30),
      );
      addTearDown(() => _disposeFixture(fixture));

      await fixture.db.writeAppSetting(
        DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
        '{corrupt',
      );
      await fixture.dailyRhythmController.loadAll(
        todayInstant: DateTime.utc(2026, 11, 10, 17, 30),
      );
      expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);
      final cleaned = await fixture.db.readAppSetting(
        DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
      );
      expect(cleaned ?? '', isEmpty);
    });

    test(
      'handleFinanceLedgerMutation clears snooze on same-day ledger change '
      'for a closed day and preserves it for yesterday-only edits',
      () async {
        final nowUtc = DateTime.utc(2026, 11, 10, 17, 30); // 20:30 EAT
        final fixture = await _createFixture(initialTodayUtc: nowUtc);
        addTearDown(() => _disposeFixture(fixture));

        await fixture.dailyRhythmController.confirmFinanceClose(
          dateIso: _kTodayIso,
          entries: const [],
          nowIso: nowUtc.toIso8601String(),
          todayInstant: nowUtc,
        );
        final saved =
            await fixture.dailyRhythmController.snoozeFinanceReviewReminder(
          todayIso: _kTodayIso,
          nowUtc: nowUtc,
        );
        expect(saved, isNotNull);

        // Yesterday-only entry must not invalidate close or clear snooze.
        final yestEntry = JournalEntryModel(
          id: 'je-c81-yest',
          entryType: EntryType.standard,
          description: 'Yesterday snack',
          occurrenceDate: '2026-11-09',
          createdAt: DateTime.utc(2026, 11, 9, 10, 0),
        );
        final yestPosting = PostingModel(
          id: 'p-c81-yest',
          entryId: yestEntry.id,
          accountId: _kCbeId,
          amountCents: 1500,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-11-09',
        );
        final yestRes =
            await fixture.dailyRhythmController.handleFinanceLedgerMutation(
          prevEntries: const [],
          prevPostings: const [],
          nextEntries: [yestEntry],
          nextPostings: [yestPosting],
          todayInstant: nowUtc,
        );
        expect(yestRes, isNull);
        expect(
          fixture.dailyRhythmController.state.financeReviewSnooze,
          equals(saved),
        );

        // Same-day entry triggers needs_reconfirmation and clears snooze.
        final todayEntry = JournalEntryModel(
          id: 'je-c81-today',
          entryType: EntryType.standard,
          description: 'Today coffee',
          occurrenceDate: _kTodayIso,
          createdAt: nowUtc,
        );
        final todayPosting = PostingModel(
          id: 'p-c81-today',
          entryId: todayEntry.id,
          accountId: _kCbeId,
          amountCents: 2000,
          direction: PostingDirection.credit,
          accountMovementDate: _kTodayIso,
        );
        final todayRes =
            await fixture.dailyRhythmController.handleFinanceLedgerMutation(
          prevEntries: [yestEntry],
          prevPostings: [yestPosting],
          nextEntries: [yestEntry, todayEntry],
          nextPostings: [yestPosting, todayPosting],
          nowIso: DateTime.utc(2026, 11, 10, 17, 35).toIso8601String(),
          todayInstant: DateTime.utc(2026, 11, 10, 17, 35),
        );
        expect(todayRes, isNotNull);
        expect(
          todayRes!.record.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
        expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);
        final rawAfter = await fixture.db.readAppSetting(
          DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
        );
        expect(rawAfter ?? '', isEmpty);
      },
    );
  });

  group('Stage C8.1 — Transactions pill & popover UI', () {
    testWidgets(
      'auto-opens at 20:00 EAT, separates SMS from posted count, '
      'reopens immediately while snoozed, and confirms without changing '
      'balances or approving SMS drafts',
      (WidgetTester tester) async {
        final fixture = (await tester.runAsync(
          () => _createFixture(
            initialTodayUtc: DateTime.utc(2026, 11, 10, 16, 30),
          ),
        ))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pump();
          }
          await tester.runAsync(() => _disposeFixture(fixture));
        });

        await tester.runAsync(() async {
          await fixture.financeController.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Lunch today',
          );
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c81-sms-1',
            timestamp: DateTime.utc(2026, 11, 10, 12, 0),
          );
          await fixture.financeController.loadAll();
        });

        // 19:59 EAT -> hidden.
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              nowUtcProvider: () => DateTime.utc(2026, 11, 10, 16, 59),
            ),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );

        // 20:00 EAT -> pill visible and popover auto-opens.
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.financeController,
              dailyRhythmController: fixture.dailyRhythmController,
              nowUtcProvider: () => DateTime.utc(2026, 11, 10, 17, 0),
            ),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );
        expect(find.text('1 posted transaction today'), findsOneWidget);
        expect(find.text('1 SMS awaiting review'), findsOneWidget);
        expect(find.text('Not posted · excluded from balance'), findsOneWidget);

        Future<void> waitFor(bool Function() predicate) async {
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
            if (predicate()) break;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
          }
          await _settle(tester);
        }

        // Remind later -> closes popover, keeps pill visible, persists snooze.
        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.remindLaterButtonKey),
        );
        await waitFor(
          () =>
              fixture.dailyRhythmController.state.financeReviewSnooze != null &&
              find
                  .byKey(DailyFinanceReviewPopover.popoverKey)
                  .evaluate()
                  .isEmpty,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          fixture.dailyRhythmController.state.financeReviewSnooze,
          isNotNull,
        );

        // Bottom-left pill reopens popover IMMEDIATELY even during snooze.
        await tester.tap(find.byKey(DailyFinanceReviewReminderPill.pillKey));
        await _settle(tester);
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );
        expect(find.textContaining('Snoozed until'), findsOneWidget);

        // Confirm closes pill/popover, leaves SMS pending and balance intact.
        final cbe = fixture.financeController.state.accounts
            .firstWhere((a) => a.id == _kCbeId);
        final balanceBefore =
            fixture.financeController.state.getAccountBalanceCents(cbe);
        final pendingBefore =
            fixture.financeController.state.pendingSmsDraftCount;
        final entriesBefore =
            fixture.financeController.state.journalEntries.length;

        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await waitFor(
          () =>
              fixture.dailyRhythmController.state
                  .dayFor(_kTodayIso)
                  .isFinanceComplete &&
              find
                  .byKey(DailyFinanceReviewPopover.popoverKey)
                  .evaluate()
                  .isEmpty,
        );

        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          fixture.financeController.state.pendingSmsDraftCount,
          pendingBefore,
        );
        expect(
          fixture.financeController.state.journalEntries.length,
          entriesBefore,
        );
        expect(
          fixture.financeController.state.getAccountBalanceCents(cbe),
          balanceBefore,
        );
        expect(fixture.dailyRhythmController.state.financeReviewSnooze, isNull);
      },
    );

    testWidgets(
      'responsive at 320dp and 393dp with 1.3x and 1.6x text scale in '
      'Light and Dark themes without overlapping FAB',
      (WidgetTester tester) async {
        final fixture = (await tester.runAsync(
          () => _createFixture(
            initialTodayUtc: DateTime.utc(2026, 11, 10, 17, 30),
          ),
        ))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pump();
          }
          await tester.runAsync(() => _disposeFixture(fixture));
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.runAsync(() async {
          await _insertPendingSmsDraft(
            fixture.db,
            id: 'c81-resp-sms',
            timestamp: DateTime.utc(2026, 11, 10, 12, 0),
          );
          await fixture.financeController.loadAll();
        });

        for (final size in const [Size(320, 740), Size(393, 852)]) {
          for (final scale in const [1.3, 1.6]) {
            for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
              tester.view.physicalSize = size;
              tester.view.devicePixelRatio = 1.0;
              await tester.pumpWidget(
                _wrapHost(
                  FinanceTransactionsTab(
                    controller: fixture.financeController,
                    dailyRhythmController: fixture.dailyRhythmController,
                    nowUtcProvider: () => DateTime.utc(2026, 11, 10, 17, 30),
                  ),
                  themeMode: mode,
                  surfaceSize: size,
                  textScale: scale,
                ),
              );
              await _settle(tester);
              expect(tester.takeException(), isNull);

              final pillRect = tester.getRect(
                find.byKey(DailyFinanceReviewReminderPill.pillKey),
              );
              final fabRect = tester.getRect(
                find.byKey(FinanceTransactionsTab.recordFabKey),
              );
              expect(pillRect.right, lessThanOrEqualTo(fabRect.left));
              expect(pillRect.height, greaterThanOrEqualTo(48.0));
            }
          }
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });

  group('Stage C8.1.2 — Daily Finance review Undo restoration', () {
    testWidgets(
      'displays Undo on confirm, restores exact prior status and date, '
      'blocks duplicate execution, leaves no side effects, and stays closed '
      'when Undo is not tapped',
      (WidgetTester tester) async {
        final nowUtc = DateTime.utc(2026, 11, 10, 17, 30); // 20:30 EAT
        configureSqliteForHostTests();
        final db = (await tester.runAsync(() async {
          final database = AppDatabase(NativeDatabase.memory());
          await database.ensureInitialized();
          return database;
        }))!;
        final spyRepo = _CountingDailyRhythmRepository(
          DriftDailyRhythmRepository(db),
        );
        final financeController = FinanceController(
          repository: DriftFinanceRepository(db),
        );
        final drController = DailyRhythmController(
          repository: spyRepo,
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
        );

        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
            await tester.pump();
          }
          drController.dispose();
          financeController.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });

        await tester.runAsync(() async {
          await financeController.completeSetup([
            AccountModel(
              id: _kCbeId,
              name: 'CBE Main',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 2500000,
              openingBalanceDate: '2026-09-01',
            ),
          ]);
          await financeController.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Evening tea',
          );
          await _insertPendingSmsDraft(
            db,
            id: 'c812-sms-1',
            timestamp: DateTime.utc(2026, 11, 10, 12, 0),
          );
          await financeController.loadAll();
          await drController.loadAll(todayInstant: nowUtc);
        });

        final cbe =
            financeController.state.accounts.firstWhere((a) => a.id == _kCbeId);
        final balanceBefore =
            financeController.state.getAccountBalanceCents(cbe);
        final entriesBefore = financeController.state.journalEntries.length;
        final smsBefore = financeController.state.pendingSmsDraftCount;

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: financeController,
              dailyRhythmController: drController,
              nowUtcProvider: () => nowUtc,
            ),
          ),
        );
        await _settle(tester);

        Future<void> waitFor(bool Function() predicate) async {
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 50));
            if (predicate()) break;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
          }
          await _settle(tester);
        }

        // Confirm from open -> displays Undo, hides reminder.
        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await waitFor(
          () => drController.state.dayFor(_kTodayIso).isFinanceComplete,
        );
        expect(find.text('Undo'), findsOneWidget);
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          drController.state.dayFor(_kTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedWithTransactions,
        );
        expect(spyRepo.upsertedDays.length, 1);

        // Invoking Undo callback twice executes reopenFinanceDay only once.
        final toast = tester.widget<DaywellFinanceFeedbackToast>(
          find.byType(DaywellFinanceFeedbackToast),
        );
        expect(toast.onAction, isNotNull);
        toast.onAction!();
        toast.onAction!();
        await waitFor(
          () => !drController.state.dayFor(_kTodayIso).isFinanceComplete,
        );

        expect(spyRepo.upsertedDays.length, 2);
        expect(spyRepo.upsertedDays.last.dateIso, _kTodayIso);
        expect(
          spyRepo.upsertedDays.last.financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.open,
        );
        expect(
          drController.state.dayFor(_kTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.open,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsOneWidget,
        );

        // Confirming from needs_reconfirmation and tapping Undo restores it.
        await tester.runAsync(() async {
          await spyRepo.upsertDay(
            const DailyRhythmDayEntity(
              dateIso: _kTodayIso,
              financeCloseStatus:
                  DailyRhythmFinanceCloseStatuses.needsReconfirmation,
            ),
          );
          await drController.loadAll(todayInstant: nowUtc);
        });
        await _settle(tester);
        final upsertsBeforeReconfirm = spyRepo.upsertedDays.length;

        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await waitFor(
          () => drController.state.dayFor(_kTodayIso).isFinanceComplete,
        );
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await waitFor(
          () => !drController.state.dayFor(_kTodayIso).isFinanceComplete,
        );

        expect(spyRepo.upsertedDays.length, upsertsBeforeReconfirm + 2);
        expect(spyRepo.upsertedDays.last.dateIso, _kTodayIso);
        expect(
          drController.state.dayFor(_kTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsOneWidget,
        );

        // Confirming without tapping Undo leaves today closed after timeout.
        await tester.tap(
          find.byKey(DailyFinanceReviewPopover.confirmButtonKey),
        );
        await waitFor(
          () => drController.state.dayFor(_kTodayIso).isFinanceComplete,
        );
        await tester.pump(const Duration(seconds: 5));
        await _settle(tester);

        expect(
          drController.state.dayFor(_kTodayIso).financeCloseStatus,
          DailyRhythmFinanceCloseStatuses.closedWithTransactions,
        );
        expect(
          find.byKey(DailyFinanceReviewReminderPill.pillKey),
          findsNothing,
        );
        expect(
          find.byKey(DailyFinanceReviewPopover.popoverKey),
          findsNothing,
        );

        // No ledger entries, balances, or SMS draft statuses changed.
        expect(financeController.state.journalEntries.length, entriesBefore);
        expect(
          financeController.state.getAccountBalanceCents(cbe),
          balanceBefore,
        );
        expect(financeController.state.pendingSmsDraftCount, smsBefore);
        expect(db.schemaVersion, 18);
      },
    );
  });
}

class _CountingDailyRhythmRepository implements IDailyRhythmRepository {
  final IDailyRhythmRepository _inner;
  final List<DailyRhythmDayEntity> upsertedDays = <DailyRhythmDayEntity>[];

  _CountingDailyRhythmRepository(this._inner);

  @override
  Future<void> deleteByDate(String dateIso) => _inner.deleteByDate(dateIso);

  @override
  Future<DailyRhythmDayEntity?> getByDate(String dateIso) =>
      _inner.getByDate(dateIso);

  @override
  Future<List<DailyRhythmDayEntity>> listDays({
    String? fromDateIso,
    String? toDateIso,
  }) =>
      _inner.listDays(fromDateIso: fromDateIso, toDateIso: toDateIso);

  @override
  Future<DailyRhythmDayEntity> upsertDay(DailyRhythmDayEntity day) async {
    upsertedDays.add(day);
    return _inner.upsertDay(day);
  }
}
