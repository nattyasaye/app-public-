import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../domain/daily_rhythm/daily_rhythm_contracts.dart';
import '../../domain/daily_rhythm/daily_rhythm_engine.dart';
import '../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../domain/finance/double_entry_engine.dart';
import '../../domain/finance/finance_sms_models.dart';
import '../../domain/tasks/task_models.dart';
import './daily_rhythm_state.dart';

typedef DailyRhythmReadSettingFn = Future<String?> Function(String key);
typedef DailyRhythmWriteSettingFn = Future<void> Function(
  String key,
  String value,
);

class DailyRhythmController extends ChangeNotifier {
  final IDailyRhythmRepository _repository;
  final DailyRhythmReadSettingFn? _readAppSetting;
  final DailyRhythmWriteSettingFn? _writeAppSetting;
  DailyRhythmState _state = DailyRhythmState();
  bool _isDisposed = false;

  DailyRhythmController({
    required IDailyRhythmRepository repository,
    DailyRhythmReadSettingFn? readAppSetting,
    DailyRhythmWriteSettingFn? writeAppSetting,
  })  : _repository = repository,
        _readAppSetting = readAppSetting,
        _writeAppSetting = writeAppSetting;

  DailyRhythmState get state => _state;

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  Future<DailyFinanceReviewSnooze?> _loadValidFinanceReviewSnooze({
    required String todayIso,
    required DateTime nowUtc,
  }) async {
    final readFn = _readAppSetting;
    if (readFn == null) {
      final existing = _state.financeReviewSnooze;
      if (existing != null &&
          existing.isActive(todayIso: todayIso, nowUtc: nowUtc)) {
        return existing;
      }
      return null;
    }

    final raw = await readFn(
      DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
    );
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final decoded = DailyFinanceReviewSnooze.tryDecode(raw);
    if (decoded == null ||
        decoded.dateIso != todayIso ||
        !nowUtc.toUtc().isBefore(decoded.snoozedUntilUtc.toUtc())) {
      await _writeEmptySnoozeSetting();
      return null;
    }
    return decoded;
  }

  Future<void> _writeEmptySnoozeSetting() async {
    final writeFn = _writeAppSetting;
    if (writeFn == null) return;
    await writeFn(DailyRhythmWorkflows.financeReviewReminderSnoozeKey, '');
  }

  Future<void> loadAll({
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    _state = _state.copyWith(isLoading: true, clearError: true);
    _safeNotify();
    try {
      final loaded = await _repository.listDays();
      final normalized = DailyRhythmEngine.normalizeTimeline(loaded);
      final resolvedNowUtc = (todayInstant ?? EthiopiaClock.nowUtc()).toUtc();
      final summary = DailyRhythmEngine.evaluateTimeline(
        normalized,
        today: today,
        todayInstant: todayInstant,
      );
      final todayRecord = summary.todayRecord;
      DailyFinanceReviewSnooze? snooze = await _loadValidFinanceReviewSnooze(
        todayIso: summary.todayIso,
        nowUtc: resolvedNowUtc,
      );
      if (snooze != null && todayRecord.isFinanceComplete) {
        await _writeEmptySnoozeSetting();
        snooze = null;
      }
      _state = DailyRhythmState(
        days: normalized,
        summary: summary,
        financeReviewSnooze: snooze,
        isLoading: false,
        isSaving: false,
      );
    } catch (e) {
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load Daily Rhythm records: $e',
      );
    }
    _safeNotify();
  }

  /// Returns the duration remaining until the next Africa/Addis_Ababa (UTC+3)
  /// midnight boundary plus a small safety buffer so single-shot rollover
  /// timers fire strictly inside the new civil day.
  static Duration timeUntilNextEthiopiaMidnight(DateTime nowUtc) {
    final utc = nowUtc.toUtc();
    final nowLocal = LocalDateTime.fromUtcInstant(utc);
    final nextMidnightUtc = LocalDateTime(
      date: nowLocal.date.addDays(1),
      hour: 0,
      minute: 0,
      second: 0,
    ).toUtcInstant();
    final diff = nextMidnightUtc.difference(utc);
    if (diff.isNegative || diff == Duration.zero) {
      return const Duration(seconds: 1);
    }
    return diff + const Duration(milliseconds: 50);
  }

  /// Re-evaluates the in-memory timeline summary if the authoritative
  /// Africa/Addis_Ababa (UTC+3) date has advanced past `state.summary.todayIso`.
  ///
  /// Returns `false` with zero notifications when already on the current date.
  bool ensureTodayIsCurrent({
    CalendarDate? today,
    DateTime? todayInstant,
  }) {
    final resolvedToday = DailyRhythmEngine.resolveToday(
      today: today,
      todayInstant: todayInstant,
    );
    final targetIso = resolvedToday.toIsoString();
    if (_state.summary.todayIso == targetIso) {
      return false;
    }
    final summary = DailyRhythmEngine.evaluateTimeline(
      _state.days,
      today: resolvedToday,
      todayInstant: todayInstant,
    );
    final staleSnooze = _state.financeReviewSnooze != null &&
        _state.financeReviewSnooze!.dateIso != targetIso;
    _state = _state.copyWith(
      summary: summary,
      clearFinanceReviewSnooze: staleSnooze,
    );
    _safeNotify();
    return true;
  }

  /// Persists a date-aware 2-hour snooze for today's Daily Finance review
  /// reminder under `app_settings` key
  /// [DailyRhythmWorkflows.financeReviewReminderSnoozeKey].
  Future<DailyFinanceReviewSnooze?> snoozeFinanceReviewReminder({
    String? todayIso,
    CalendarDate? today,
    DateTime? nowUtc,
  }) async {
    final resolvedNowUtc = (nowUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final resolvedToday = DailyRhythmEngine.resolveToday(
      todayIso: todayIso,
      today: today,
      todayInstant: resolvedNowUtc,
    );
    final snooze = DailyRhythmWorkflows.createFinanceReviewSnooze(
      todayIso: resolvedToday.toIsoString(),
      nowUtc: resolvedNowUtc,
    );
    try {
      final writeFn = _writeAppSetting;
      if (writeFn != null) {
        await writeFn(
          DailyRhythmWorkflows.financeReviewReminderSnoozeKey,
          snooze.encode(),
        );
      }
      _state = _state.copyWith(
        financeReviewSnooze: snooze,
        clearError: true,
      );
      _safeNotify();
      return snooze;
    } catch (e) {
      _state = _state.copyWith(
        errorMessage: 'Failed to snooze Daily Finance review reminder: $e',
      );
      _safeNotify();
      return null;
    }
  }

  /// Clears any persisted or in-memory Daily Finance review snooze state.
  Future<void> clearFinanceReviewReminderSnooze() async {
    try {
      await _writeEmptySnoozeSetting();
      if (_state.financeReviewSnooze != null) {
        _state = _state.copyWith(clearFinanceReviewSnooze: true);
        _safeNotify();
      }
    } catch (e) {
      _state = _state.copyWith(
        errorMessage: 'Failed to clear Daily Finance review reminder: $e',
      );
      _safeNotify();
    }
  }

  Future<DailyRhythmMutationResult> _commitMutation(
    DailyRhythmMutationResult result, {
    CalendarDate? today,
    DateTime? todayInstant,
    bool clearFinanceReviewSnooze = false,
  }) async {
    if (!result.applied) return result;
    _state = _state.copyWith(isSaving: true, clearError: true);
    _safeNotify();
    try {
      final persisted = await _repository.upsertDay(result.record);
      if (clearFinanceReviewSnooze) {
        await _writeEmptySnoozeSetting();
      }
      final nextDays = DailyRhythmEngine.normalizeTimeline([
        ..._state.days.where((d) => d.dateIso != persisted.dateIso),
        persisted,
      ]);
      final summary = DailyRhythmEngine.evaluateTimeline(
        nextDays,
        today: today,
        todayInstant: todayInstant,
      );
      _state = DailyRhythmState(
        days: nextDays,
        summary: summary,
        financeReviewSnooze:
            clearFinanceReviewSnooze ? null : _state.financeReviewSnooze,
        isLoading: false,
        isSaving: false,
      );
      _safeNotify();
      return DailyRhythmMutationResult(
        applied: true,
        reason: result.reason,
        record: persisted,
      );
    } catch (e) {
      _state = _state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save Daily Rhythm check-in: $e',
      );
      _safeNotify();
      return DailyRhythmMutationResult(
        applied: false,
        reason: DailyRhythmMutationReason.unchanged,
        record: result.record,
      );
    }
  }

  Future<DailyRhythmMutationResult> updateFaith({
    required String dateIso,
    bool? bibleStudyDone,
    bool? prayerDone,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final existing = _state.dayFor(dateIso);
    final result = DailyRhythmEngine.updateFaith(
      record: existing,
      dateIso: dateIso,
      bibleStudyDone: bibleStudyDone,
      prayerDone: prayerDone,
      nowIso: nowIso,
      today: today,
      todayInstant: todayInstant,
    );
    return _commitMutation(result, today: today, todayInstant: todayInstant);
  }

  Future<DailyRhythmMutationResult> confirmTaskReview({
    required String dateIso,
    required List<TaskEntity> tasks,
    required List<DailyPlanningEntryEntity> planningEntries,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final snapshot = DailyRhythmWorkflows.buildTaskReviewSnapshot(
      tasks: tasks,
      planningEntries: planningEntries,
      targetDateIso: dateIso,
      today: today,
      todayInstant: todayInstant,
    );
    final existing = _state.dayFor(snapshot.targetDateIso);
    final result = DailyRhythmEngine.confirmTaskReview(
      record: existing,
      dateIso: snapshot.targetDateIso,
      evidence: snapshot.evidence,
      nowIso: nowIso,
      today: today,
      todayInstant: todayInstant,
    );
    return _commitMutation(result, today: today, todayInstant: todayInstant);
  }

  Future<DailyRhythmMutationResult> confirmFinanceClose({
    required String dateIso,
    required List<JournalEntryModel> entries,
    Map<String, EntryCurrencyClassification>? classificationsByEntryId,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final summary = DailyRhythmWorkflows.inspectFinanceDay(
      entries: entries,
      classificationsByEntryId: classificationsByEntryId,
      targetDateIso: dateIso,
      today: today,
      todayInstant: todayInstant,
    );
    final existing = _state.dayFor(summary.targetDateIso);
    final result = DailyRhythmEngine.confirmFinanceClose(
      record: existing,
      dateIso: summary.targetDateIso,
      hasTransactions: summary.hasTransactions,
      nowIso: nowIso,
      today: today,
      todayInstant: todayInstant,
    );
    return _commitMutation(
      result,
      today: today,
      todayInstant: todayInstant,
      clearFinanceReviewSnooze: true,
    );
  }

  Future<DailyRhythmMutationResult?> handleFinanceLedgerMutation({
    required List<JournalEntryModel> prevEntries,
    required List<PostingModel> prevPostings,
    required List<JournalEntryModel> nextEntries,
    required List<PostingModel> nextPostings,
    Map<String, EntryCurrencyClassification>? prevClassificationsByEntryId,
    Map<String, EntryCurrencyClassification>? nextClassificationsByEntryId,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final resolvedToday = DailyRhythmEngine.resolveToday(
      today: today,
      todayInstant: todayInstant,
    );
    final todayIso = resolvedToday.toIsoString();
    final affectedToday = DailyRhythmWorkflows.didLedgerChangeAffectDate(
      prevEntries: prevEntries,
      prevPostings: prevPostings,
      nextEntries: nextEntries,
      nextPostings: nextPostings,
      prevClassificationsByEntryId: prevClassificationsByEntryId,
      nextClassificationsByEntryId: nextClassificationsByEntryId,
      targetDateIso: todayIso,
      today: resolvedToday,
      todayInstant: todayInstant,
    );
    if (!affectedToday) return null;

    final existing = _state.dayFor(todayIso);
    final result = DailyRhythmEngine.applyFinanceLedgerChange(
      record: existing,
      dateIso: todayIso,
      nowIso: nowIso,
      today: resolvedToday,
      todayInstant: todayInstant,
    );
    return _commitMutation(
      result,
      today: resolvedToday,
      todayInstant: todayInstant,
      clearFinanceReviewSnooze: result.record.financeCloseStatus ==
          DailyRhythmFinanceCloseStatuses.needsReconfirmation,
    );
  }

  Future<DailyRhythmMutationResult> reopenFinanceDay({
    required String dateIso,
    String targetStatus = DailyRhythmFinanceCloseStatuses.open,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final existing = _state.dayFor(dateIso);
    final result = DailyRhythmEngine.reopenFinanceDay(
      record: existing,
      dateIso: dateIso,
      targetStatus: targetStatus,
      nowIso: nowIso,
      today: today,
      todayInstant: todayInstant,
    );
    return _commitMutation(
      result,
      today: today,
      todayInstant: todayInstant,
      clearFinanceReviewSnooze: true,
    );
  }

  /// Reopens today's confirmed daily Finance review (as a single
  /// `needs_reconfirmation` status) when one or more genuinely new, relevant
  /// SMS transaction drafts arrive after confirmation.
  Future<DailyRhythmMutationResult?> handleFinanceSmsDraftsImported({
    required List<FinanceSmsDraftModel> newlyImportedDrafts,
    String? nowIso,
    CalendarDate? today,
    DateTime? todayInstant,
  }) async {
    final resolvedToday = DailyRhythmEngine.resolveToday(
      today: today,
      todayInstant: todayInstant,
    );
    final todayIso = resolvedToday.toIsoString();
    final existing = _state.dayFor(todayIso);
    final relevant = DailyRhythmWorkflows.filterSmsDraftsReopeningFinanceReview(
      newlyImportedDrafts: newlyImportedDrafts,
      todayRecord: existing,
      todayIso: todayIso,
    );
    if (relevant.isEmpty) return null;

    final result = DailyRhythmEngine.applyFinanceLedgerChange(
      record: existing,
      dateIso: todayIso,
      nowIso: nowIso,
      today: resolvedToday,
      todayInstant: todayInstant,
    );
    return _commitMutation(
      result,
      today: resolvedToday,
      todayInstant: todayInstant,
      clearFinanceReviewSnooze: true,
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
