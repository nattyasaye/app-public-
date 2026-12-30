import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';

/// Integer-safe formatting and parsing helpers for Daywell Finance UI.
class FinanceUiFormatters {
  const FinanceUiFormatters._();

  static String formatEtbCents(
    int cents, {
    bool includePlusSign = false,
    bool showCurrency = true,
  }) {
    final isNegative = cents < 0;
    final absCents = cents.abs();
    final whole = absCents ~/ 100;
    final frac = (absCents % 100).toString().padLeft(2, '0');
    final wholeFormatted = _formatWithCommas(whole);
    final sign = isNegative ? '-' : (includePlusSign && cents > 0 ? '+' : '');
    final suffix = showCurrency ? ' ETB' : '';
    return '$sign$wholeFormatted.$frac$suffix';
  }

  /// Formats a [ResolvedReportPeriod] label for UI display.
  ///
  /// Replaces raw ISO date ranges on [ReportPeriodMode.last30Days] with a
  /// concise Gregorian range (`Nov 28 – Dec 27`, `Nov 1 – 30`, or
  /// `Dec 12, 2026 – Jan 10, 2027` across year boundaries) without modifying
  /// domain report labels or period boundaries. Set [includeModePrefix] to
  /// `false` when the `Last 30 Days` heading is already shown directly above.
  static String formatReportPeriodLabel(
    ResolvedReportPeriod period, {
    bool includeModePrefix = true,
  }) {
    if (period.mode != ReportPeriodMode.last30Days) {
      return period.label;
    }
    final start = CalendarDate.tryParse(period.currentStart);
    final end = CalendarDate.tryParse(period.currentEnd);
    if (start == null || end == null) {
      return period.label;
    }
    final String range;
    if (start.year != end.year) {
      range = '${start.gregorianShortMonthName} ${start.day}, ${start.year} – '
          '${end.gregorianShortMonthName} ${end.day}, ${end.year}';
    } else if (start.month == end.month) {
      range = '${start.gregorianShortMonthName} ${start.day} – ${end.day}';
    } else {
      range = '${start.gregorianShortMonthName} ${start.day} – '
          '${end.gregorianShortMonthName} ${end.day}';
    }
    return includeModePrefix ? 'Last 30 Days · $range' : range;
  }

  /// Concise Ethiopian civil day label (e.g., `Tahsas 21` or `Pagume 5`).
  static String formatEthiopianDayShort(CalendarDate date) {
    final eth = date.toEthiopian();
    return '${eth.englishMonthName} ${eth.day}';
  }

  /// Ethiopian civil day label with year (e.g., `Tahsas 21, 2019 E.C.`).
  static String formatEthiopianDayLong(
    CalendarDate date, {
    bool useAmharic = false,
  }) {
    final eth = date.toEthiopian();
    return SharedDateFormatter.formatEthiopian(
      eth,
      useAmharic: useAmharic,
      includeEra: true,
    );
  }

  static String currencyDisplayLabel(String? currencyCode) {
    final tier = DoubleEntryEngine.classifyCurrencyCode(currencyCode);
    switch (tier) {
      case CurrencyValidationTier.verifiedEtb:
        return 'ETB';
      case CurrencyValidationTier.verifiedNonEtb:
        return DoubleEntryEngine.normalizeCurrencyCode(currencyCode);
      case CurrencyValidationTier.unverified:
        return 'Unverified';
    }
  }

  static String formatCurrencyCents(
    int cents, {
    String? currencyCode,
    bool includePlusSign = false,
    bool showCurrency = true,
  }) {
    final base = formatEtbCents(
      cents,
      includePlusSign: includePlusSign,
      showCurrency: false,
    );
    if (!showCurrency) return base;
    final tier = DoubleEntryEngine.classifyCurrencyCode(currencyCode);
    switch (tier) {
      case CurrencyValidationTier.verifiedEtb:
        return '$base ETB';
      case CurrencyValidationTier.verifiedNonEtb:
        return '$base ${DoubleEntryEngine.normalizeCurrencyCode(currencyCode)}';
      case CurrencyValidationTier.unverified:
        return '$base (Unverified)';
    }
  }

  static String _formatWithCommas(int number) {
    final raw = number.toString();
    if (raw.length <= 3) return raw;
    final buffer = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final posFromEnd = raw.length - i;
      if (i > 0 && posFromEnd % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(raw[i]);
    }
    return buffer.toString();
  }

  /// Maximum safe ETB cent value (`999,999,999,999.99 ETB`, well under 2^53).
  static const int maxSafeEtbCents = 99999999999999;

  /// Maximum trimmed character length accepted by [parseEtbToCents].
  static const int maxEtbInputLength = 32;

  static final RegExp _etbInputPattern = RegExp(
    r'^((?:\d{1,3}(?:,\d{3})+)|\d+)(?:\.(\d{1,2}))?$',
  );

  /// Decimal-safe parser avoiding floating point rounding drift (ETB -> cents).
  ///
  /// Grammar: non-negative whole ETB digits (either ungrouped or properly
  /// grouped with thousands commas), optionally followed by a decimal point
  /// and 1 or 2 fractional digits. Rejects incomplete decimals (`10.`), leading
  /// dots (`.5`), malformed commas (`1,2`), negatives, >2 decimal digits,
  /// excessively long input, and values exceeding [maxSafeEtbCents].
  static int? parseEtbToCents(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxEtbInputLength) return null;
    final match = _etbInputPattern.firstMatch(trimmed);
    if (match == null) return null;
    final wholeDigits = match.group(1)!.replaceAll(',', '');
    final whole = int.tryParse(wholeDigits);
    if (whole == null || whole > maxSafeEtbCents ~/ 100) return null;
    final fracRaw = match.group(2) ?? '';
    final fracPadded = fracRaw.padRight(2, '0');
    final frac = fracPadded.isEmpty ? 0 : int.tryParse(fracPadded);
    if (frac == null) return null;
    final total = (whole * 100) + frac;
    if (total < 0 || total > maxSafeEtbCents) return null;
    return total;
  }

  static String formatCentsAsInput(int cents) {
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final frac = (abs % 100).toString().padLeft(2, '0');
    return '$whole.$frac';
  }

  static String accountSubTypeLabel(AccountSubType subType) {
    switch (subType) {
      case AccountSubType.cash:
        return 'Cash';
      case AccountSubType.bank:
        return 'Bank Account';
      case AccountSubType.mobileMoney:
        return 'Mobile Money';
      case AccountSubType.savingsVault:
        return 'Savings Vault';
      case AccountSubType.creditCard:
        return 'Credit Card';
      case AccountSubType.receivable:
        return 'Receivable Control';
      case AccountSubType.payable:
        return 'Payable Control';
      case AccountSubType.openingEquity:
        return 'Opening Equity';
      case AccountSubType.nominalIncome:
        return 'Income Control';
      case AccountSubType.nominalExpense:
        return 'Expense Control';
      case AccountSubType.legacyClearing:
        return 'Legacy Clearing';
    }
  }

  static IconData accountSubTypeIcon(AccountSubType subType) {
    switch (subType) {
      case AccountSubType.cash:
        return Icons.payments_outlined;
      case AccountSubType.bank:
        return Icons.account_balance_outlined;
      case AccountSubType.mobileMoney:
        return Icons.smartphone_outlined;
      case AccountSubType.savingsVault:
        return Icons.savings_outlined;
      case AccountSubType.creditCard:
        return Icons.credit_card_outlined;
      case AccountSubType.receivable:
        return Icons.call_received_outlined;
      case AccountSubType.payable:
        return Icons.call_made_outlined;
      case AccountSubType.openingEquity:
      case AccountSubType.nominalIncome:
      case AccountSubType.nominalExpense:
      case AccountSubType.legacyClearing:
        return Icons.account_tree_outlined;
    }
  }

  static Color parseColorHex(String? hex, Color fallback) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  static Future<CalendarDate?> pickCalendarDate(
    BuildContext context, {
    required CalendarDate initialDate,
    CalendarDate? firstDate,
    CalendarDate? lastDate,
    CalendarDate? currentDate,
    String? helpText,
    bool? scopeToFinance,
  }) async {
    final first = firstDate ?? CalendarDate(year: 2015, month: 1, day: 1);
    final last = lastDate ?? CalendarDate(year: 2040, month: 12, day: 31);
    final clampedInitial = initialDate.jdn < first.jdn
        ? first
        : (initialDate.jdn > last.jdn ? last : initialDate);
    final today = currentDate ?? CalendarDate.today();
    final effectiveScope =
        scopeToFinance ?? DaywellFinanceTheme.isActive(context);
    final financeTheme =
        effectiveScope ? DaywellFinanceTheme.fromContext(context) : null;

    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(
        clampedInitial.year,
        clampedInitial.month,
        clampedInitial.day,
      ),
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: DateTime(last.year, last.month, last.day),
      currentDate: DateTime(today.year, today.month, today.day),
      helpText: helpText,
      builder: financeTheme == null
          ? null
          : (BuildContext pickerContext, Widget? child) {
              return Theme(
                data: financeTheme,
                child: child ?? const SizedBox.shrink(),
              );
            },
    );
    if (picked == null) return null;
    return CalendarDate.fromDateComponents(picked);
  }

  /// Shows Android's native [showTimePicker] scoped to [DaywellFinanceTheme]
  /// when inside a Finance subtree (or when [scopeToFinance] is `true`) and
  /// returns a [DayTimeOfDay] or `null` if cancelled/dismissed.
  static Future<DayTimeOfDay?> pickTimeOfDay(
    BuildContext context, {
    required DayTimeOfDay initialTime,
    bool? use24HourFormat,
    String? helpText,
    bool? scopeToFinance,
  }) async {
    final effectiveScope =
        scopeToFinance ?? DaywellFinanceTheme.isActive(context);
    final financeTheme =
        effectiveScope ? DaywellFinanceTheme.fromContext(context) : null;

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: initialTime.hour,
        minute: initialTime.minute,
      ),
      helpText: helpText,
      builder: (financeTheme == null && use24HourFormat == null)
          ? null
          : (BuildContext pickerContext, Widget? child) {
              Widget result = child ?? const SizedBox.shrink();
              if (use24HourFormat != null) {
                result = MediaQuery(
                  data: MediaQuery.of(pickerContext).copyWith(
                    alwaysUse24HourFormat: use24HourFormat,
                  ),
                  child: result,
                );
              }
              if (financeTheme != null) {
                result = Theme(data: financeTheme, child: result);
              }
              return result;
            },
    );
    if (picked == null) return null;
    return DayTimeOfDay(hour: picked.hour, minute: picked.minute);
  }

  static String formatCategoryBreadcrumb(
    String? categoryId,
    Map<String, TransactionCategoryModel> categoryById,
  ) {
    if (categoryId == null || categoryId.trim().isEmpty) {
      return 'Uncategorized';
    }
    final cleanId = categoryId.trim();
    final categoriesList = categoryById.values.toList(growable: false);
    final category = categoryById[cleanId] ??
        DoubleEntryEngine.findCategoryByIdOrAlias(categoriesList, cleanId);
    if (category == null) {
      return DoubleEntryEngine.resolveCategoryDisplayName(
        categoriesList,
        cleanId,
      );
    }
    final parentId = category.parentId;
    if (parentId != null) {
      final parent = categoryById[parentId] ??
          DoubleEntryEngine.findCategoryByIdOrAlias(categoriesList, parentId);
      if (parent != null) {
        return '${parent.name} > ${category.name}';
      }
    }
    return category.name;
  }

  /// Resolves an initial or legacy category ID against available categories
  /// without mutating stored historical records.
  static String? resolveCategorySelectionValue(
    String? currentCategoryId,
    List<TransactionCategoryModel> categories, {
    required String type,
    bool preserveUnmatchedHistorical = false,
  }) {
    if (currentCategoryId == null || currentCategoryId.trim().isEmpty) {
      return null;
    }
    final cleanId = currentCategoryId.trim();
    final activeOfType = categories
        .where((c) => !c.isArchived && c.type == type)
        .toList(growable: false);
    for (final c in activeOfType) {
      if (c.id == cleanId) return c.id;
    }
    final aliasInActive = DoubleEntryEngine.findCategoryByIdOrAlias(
      activeOfType,
      cleanId,
      expectedType: type,
    );
    if (aliasInActive != null) {
      return aliasInActive.id;
    }
    if (preserveUnmatchedHistorical) {
      for (final c in categories) {
        if (c.id == cleanId && c.type == type) return c.id;
      }
      final canonical = DoubleEntryEngine.resolveCanonicalCategoryId(cleanId);
      if (kCanonicalCategoryFallbacks.containsKey(cleanId) ||
          kCanonicalCategoryFallbacks.containsKey(canonical)) {
        return cleanId;
      }
    }
    return null;
  }

  static List<DropdownMenuItem<String>> buildCategoryDropdownItemsWithPreserved(
    List<TransactionCategoryModel> allCategories, {
    required String type,
    String? preserveCategoryId,
  }) {
    final items = buildCategoryDropdownItems(
      allCategories,
      type: type,
      includeArchived: false,
    );
    final cleanPreserve = preserveCategoryId?.trim();
    if (cleanPreserve != null &&
        cleanPreserve.isNotEmpty &&
        !items.any((item) => item.value == cleanPreserve)) {
      final exact = allCategories.where((c) => c.id == cleanPreserve);
      final label = exact.isNotEmpty
          ? (exact.first.isArchived
              ? '${exact.first.name} (Archived)'
              : exact.first.name)
          : DoubleEntryEngine.resolveCategoryDisplayName(
              allCategories,
              cleanPreserve,
            );
      items.add(
        DropdownMenuItem<String>(
          value: cleanPreserve,
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return items;
  }

  static List<DropdownMenuItem<String>> buildFeeCategoryDropdownItems(
    List<TransactionCategoryModel> allCategories, {
    String? preserveCategoryId,
  }) {
    final items = buildCategoryDropdownItems(
      allCategories,
      type: 'expense',
      includeArchived: false,
    );
    if (!items.any((i) => i.value == SystemControlAccounts.feeCategoryId)) {
      items.insert(
        0,
        const DropdownMenuItem<String>(
          value: SystemControlAccounts.feeCategoryId,
          child: Text('Financial Fees', overflow: TextOverflow.ellipsis),
        ),
      );
    }
    final cleanPreserve = preserveCategoryId?.trim();
    if (cleanPreserve != null &&
        cleanPreserve.isNotEmpty &&
        !items.any((i) => i.value == cleanPreserve)) {
      final exact = allCategories.where((c) => c.id == cleanPreserve);
      final label = exact.isNotEmpty
          ? (exact.first.isArchived
              ? '${exact.first.name} (Archived)'
              : exact.first.name)
          : DoubleEntryEngine.resolveCategoryDisplayName(
              allCategories,
              cleanPreserve,
            );
      items.add(
        DropdownMenuItem<String>(
          value: cleanPreserve,
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return items;
  }

  static List<DropdownMenuItem<String>> buildCategoryDropdownItems(
    List<TransactionCategoryModel> categories, {
    required String type,
    bool includeArchived = false,
  }) {
    final filtered = categories
        .where(
          (c) => c.type == type && (includeArchived || !c.isArchived),
        )
        .toList()
      ..sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });

    final parents = filtered
        .where((c) =>
            c.parentId == null || !filtered.any((p) => p.id == c.parentId))
        .toList();

    final items = <DropdownMenuItem<String>>[];
    for (final parent in parents) {
      items.add(
        DropdownMenuItem<String>(
          value: parent.id,
          child: Text(
            parent.name,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      final children = filtered.where((c) => c.parentId == parent.id);
      for (final child in children) {
        items.add(
          DropdownMenuItem<String>(
            value: child.id,
            child: Text(
              '  └ ${child.name}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      }
    }
    return items;
  }

  static String formatEntryTypeLabel(EntryType type) {
    switch (type) {
      case EntryType.standard:
        return 'Standard';
      case EntryType.transfer:
        return 'Transfer';
      case EntryType.splitExpense:
        return 'Split';
      case EntryType.debtIssuance:
        return 'Debt';
      case EntryType.settlement:
        return 'Settlement';
      case EntryType.adjustment:
        return 'Adjustment';
      case EntryType.writeOff:
        return 'Write-Off';
    }
  }
}

/// Owns modal [ChangeNotifier] controllers for the mounted lifetime of a
/// Finance dialog or bottom-sheet route, disposing each strictly once in
/// [State.dispose] after the route's exit transition finishes.
class FinanceModalDisposeScope extends StatefulWidget {
  final List<ChangeNotifier> disposables;
  final Widget child;

  const FinanceModalDisposeScope({
    super.key,
    required this.disposables,
    required this.child,
  });

  @override
  State<FinanceModalDisposeScope> createState() =>
      _FinanceModalDisposeScopeState();
}

class _FinanceModalDisposeScopeState extends State<FinanceModalDisposeScope> {
  @override
  void dispose() {
    for (final item in widget.disposables) {
      item.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
