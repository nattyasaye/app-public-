import 'package:flutter/material.dart';

/// Stable destinations for the Finance workspace navigation model (Stage F4).
///
/// The first 15 values represent visible sidebar destinations. [legacyMore] is
/// a compatibility-only destination representing the existing Finance More view
/// (which bundles settings, setup reset, and advanced tools) and is intentionally
/// excluded from [kFinanceVisibleDestinations].
enum FinanceDestination {
  overview('overview'),
  allTransactions('all_transactions'),
  smsDrafts('sms_drafts'),
  accounts('accounts'),
  categories('categories'),
  budgets('budgets'),
  billsCommitments('bills_commitments'),
  recurringRules('recurring_rules'),
  savingsGoals('savings_goals'),
  debtsParties('debts_parties'),
  balanceCheck('balance_check'),
  voidedEntries('voided_entries'),
  legacyArchive('legacy_archive'),
  reportsStatements('reports_statements'),
  auditExports('audit_exports'),

  /// Compatibility-only destination for legacy tab index `4` and `more` /
  /// `advanced` string keys. Excluded from visible sidebar navigation groups.
  legacyMore('legacy_more');

  /// Canonical stable `snake_case` identifier for this destination.
  final String id;

  const FinanceDestination(this.id);

  /// Whether this destination should appear in visible sidebar navigation groups.
  bool get isVisibleInSidebar => this != FinanceDestination.legacyMore;
}

/// Ordered section groups displayed in the Finance workspace navigation panel.
enum FinanceNavGroup {
  quickAccess('Quick Access'),
  accountsAndMoney('Accounts & Money'),
  planning('Planning'),
  debtsAndParties('Debts & Parties'),
  reviewAndReconciliation('Review & Reconciliation'),
  reportsAndTools('Reports & Tools');

  /// Stable human-readable section header label.
  final String label;

  const FinanceNavGroup(this.label);
}

/// Declarative presentation metadata for a visible Finance sidebar destination.
class FinanceDestinationSpec {
  final FinanceDestination destination;
  final String label;
  final FinanceNavGroup group;
  final IconData icon;

  const FinanceDestinationSpec({
    required this.destination,
    required this.label,
    required this.group,
    required this.icon,
  });
}

/// Four primary sections displayed in Finance phone (`< 840dp`) navigation
/// per Stage 2.3 (`docs/ui-migration/finance-pilot-track.md` §3A).
enum FinancePrimarySection {
  overview('Overview', FinanceDestination.overview),
  transactions('Transactions', FinanceDestination.allTransactions),
  accounts('Accounts', FinanceDestination.accounts),
  plan('Plan', FinanceDestination.budgets);

  final String label;
  final FinanceDestination destination;

  const FinancePrimarySection(this.label, this.destination);
}

/// Returns the [FinancePrimarySection] owning [destination], or `null` when
/// [destination] belongs to `More` / secondary navigation.
FinancePrimarySection? financePrimarySectionForDestination(
  FinanceDestination destination,
) {
  return switch (destination) {
    FinanceDestination.overview => FinancePrimarySection.overview,
    FinanceDestination.allTransactions => FinancePrimarySection.transactions,
    FinanceDestination.accounts => FinancePrimarySection.accounts,
    FinanceDestination.budgets ||
    FinanceDestination.billsCommitments ||
    FinanceDestination.recurringRules ||
    FinanceDestination.savingsGoals =>
      FinancePrimarySection.plan,
    _ => null,
  };
}

/// Returns `true` when [destination] maps directly to one of the four primary
/// phone sections (`Overview`, `Transactions`, `Accounts`, `Plan`).
bool isFinancePrimaryPhoneDestination(FinanceDestination destination) {
  return financePrimarySectionForDestination(destination) != null;
}

/// Ordered registry of the 15 visible Finance workspace destinations.
///
/// [FinanceDestination.legacyMore] is intentionally omitted so callers rendering
/// the sidebar never expose the legacy catch-all tab as a navigation row.
const List<FinanceDestinationSpec> kFinanceVisibleDestinations =
    <FinanceDestinationSpec>[
  // Quick Access
  FinanceDestinationSpec(
    destination: FinanceDestination.overview,
    label: 'Overview',
    group: FinanceNavGroup.quickAccess,
    icon: Icons.account_balance_wallet_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.allTransactions,
    label: 'All Transactions',
    group: FinanceNavGroup.quickAccess,
    icon: Icons.receipt_long_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.smsDrafts,
    label: 'SMS Drafts',
    group: FinanceNavGroup.quickAccess,
    icon: Icons.sms_outlined,
  ),

  // Accounts & Money
  FinanceDestinationSpec(
    destination: FinanceDestination.accounts,
    label: 'Accounts',
    group: FinanceNavGroup.accountsAndMoney,
    icon: Icons.account_balance_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.categories,
    label: 'Categories',
    group: FinanceNavGroup.accountsAndMoney,
    icon: Icons.category_outlined,
  ),

  // Planning
  FinanceDestinationSpec(
    destination: FinanceDestination.budgets,
    label: 'Budgets',
    group: FinanceNavGroup.planning,
    icon: Icons.pie_chart_outline,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.billsCommitments,
    label: 'Bills & Commitments',
    group: FinanceNavGroup.planning,
    icon: Icons.event_note_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.recurringRules,
    label: 'Recurring Rules',
    group: FinanceNavGroup.planning,
    icon: Icons.repeat_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.savingsGoals,
    label: 'Savings Goals',
    group: FinanceNavGroup.planning,
    icon: Icons.savings_outlined,
  ),

  // Debts & Parties
  FinanceDestinationSpec(
    destination: FinanceDestination.debtsParties,
    label: 'People & Balances',
    group: FinanceNavGroup.debtsAndParties,
    icon: Icons.handshake_outlined,
  ),

  // Review & Reconciliation
  FinanceDestinationSpec(
    destination: FinanceDestination.balanceCheck,
    label: 'Balance Check',
    group: FinanceNavGroup.reviewAndReconciliation,
    icon: Icons.balance_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.voidedEntries,
    label: 'Voided Entries',
    group: FinanceNavGroup.reviewAndReconciliation,
    icon: Icons.block,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.legacyArchive,
    label: 'Legacy Archive',
    group: FinanceNavGroup.reviewAndReconciliation,
    icon: Icons.archive_outlined,
  ),

  // Reports & Tools
  FinanceDestinationSpec(
    destination: FinanceDestination.reportsStatements,
    label: 'Reports & Statements',
    group: FinanceNavGroup.reportsAndTools,
    icon: Icons.analytics_outlined,
  ),
  FinanceDestinationSpec(
    destination: FinanceDestination.auditExports,
    label: 'Audit & Exports',
    group: FinanceNavGroup.reportsAndTools,
    icon: Icons.verified_outlined,
  ),
];

/// Returns an unmodifiable list of visible destinations belonging to [group],
/// preserving the declaration order in [kFinanceVisibleDestinations].
List<FinanceDestinationSpec> financeDestinationsForGroup(
  FinanceNavGroup group,
) {
  return List<FinanceDestinationSpec>.unmodifiable(
    kFinanceVisibleDestinations.where((spec) => spec.group == group),
  );
}

/// Returns sidebar metadata for [destination], or `null` for compatibility-only
/// destinations such as [FinanceDestination.legacyMore].
FinanceDestinationSpec? financeDestinationSpecFor(
  FinanceDestination destination,
) {
  for (final spec in kFinanceVisibleDestinations) {
    if (spec.destination == destination) {
      return spec;
    }
  }
  return null;
}

const Map<String, FinanceDestination> _kFinanceDestinationKeyMap =
    <String, FinanceDestination>{
  // Canonical IDs (15 visible destinations + compatibility-only legacy_more).
  'overview': FinanceDestination.overview,
  'all_transactions': FinanceDestination.allTransactions,
  'sms_drafts': FinanceDestination.smsDrafts,
  'accounts': FinanceDestination.accounts,
  'categories': FinanceDestination.categories,
  'budgets': FinanceDestination.budgets,
  'bills_commitments': FinanceDestination.billsCommitments,
  'recurring_rules': FinanceDestination.recurringRules,
  'savings_goals': FinanceDestination.savingsGoals,
  'debts_parties': FinanceDestination.debtsParties,
  'balance_check': FinanceDestination.balanceCheck,
  'voided_entries': FinanceDestination.voidedEntries,
  'legacy_archive': FinanceDestination.legacyArchive,
  'reports_statements': FinanceDestination.reportsStatements,
  'audit_exports': FinanceDestination.auditExports,
  'legacy_more': FinanceDestination.legacyMore,

  // Legacy and Web preview compatibility aliases.
  'transactions': FinanceDestination.allTransactions,
  'reports': FinanceDestination.reportsStatements,
  'plan': FinanceDestination.budgets,
  'advanced': FinanceDestination.legacyMore,
  'more': FinanceDestination.legacyMore,
};

/// Resolves legacy positional Finance tab requests (`0..4`) and side-channel
/// nonce flags into a typed [FinanceDestination].
///
/// Precedence:
/// 1. [openSmsDrafts] → [FinanceDestination.smsDrafts]
/// 2. [showVoided] → [FinanceDestination.voidedEntries]
/// 3. [tabIndex] clamped to `0..4`:
///    - `0` → [FinanceDestination.overview]
///    - `1` → [FinanceDestination.allTransactions]
///    - `2` → [FinanceDestination.accounts]
///    - `3` → [FinanceDestination.reportsStatements]
///    - `4` → [FinanceDestination.legacyMore]
FinanceDestination resolveFinanceDestinationFromLegacyTabIndex(
  int tabIndex, {
  bool showVoided = false,
  bool openSmsDrafts = false,
}) {
  if (openSmsDrafts) {
    return FinanceDestination.smsDrafts;
  }
  if (showVoided) {
    return FinanceDestination.voidedEntries;
  }
  return switch (tabIndex.clamp(0, 4)) {
    0 => FinanceDestination.overview,
    1 => FinanceDestination.allTransactions,
    2 => FinanceDestination.accounts,
    3 => FinanceDestination.reportsStatements,
    _ => FinanceDestination.legacyMore,
  };
}

/// Resolves a canonical destination ID or legacy/Web alias into a
/// [FinanceDestination]. Leading/trailing whitespace and letter casing are
/// normalized. Empty or unknown keys safely fall back to
/// [FinanceDestination.overview].
FinanceDestination resolveFinanceDestinationFromKey(String rawKey) {
  final normalized = rawKey.trim().toLowerCase();
  if (normalized.isEmpty) {
    return FinanceDestination.overview;
  }
  return _kFinanceDestinationKeyMap[normalized] ?? FinanceDestination.overview;
}

/// Headless in-memory back-navigation stack for Finance workspace destinations.
///
/// Mirrors `FinanceView`'s existing tab history rules:
/// - Re-recording the active destination is a no-op (no consecutive duplicates).
/// - Selecting [FinanceDestination.overview] collapses history to `[overview]`.
/// - Revisiting an earlier non-overview destination moves it to the top of the
///   stack so toggling between views does not create back loops.
/// - Calling [pop] at the root returns [FinanceDestination.overview] and keeps
///   the root entry anchored at `[overview]`.
class FinanceDestinationHistory {
  final List<FinanceDestination> _entries;

  FinanceDestinationHistory({
    FinanceDestination initial = FinanceDestination.overview,
  }) : _entries = <FinanceDestination>[initial];

  /// Unmodifiable snapshot of the recorded destination stack (oldest to newest).
  List<FinanceDestination> get entries =>
      List<FinanceDestination>.unmodifiable(_entries);

  /// The currently active destination (top of the stack).
  FinanceDestination get current => _entries.last;

  /// Whether there is a previous destination beneath [current] to pop back to.
  bool get canPop => _entries.length > 1;

  /// Records navigation to [destination].
  void record(FinanceDestination destination) {
    if (_entries.last == destination) {
      return;
    }
    if (destination == FinanceDestination.overview) {
      _entries
        ..clear()
        ..add(FinanceDestination.overview);
      return;
    }
    _entries.remove(destination);
    _entries.add(destination);
  }

  /// Removes the current destination when deeper than root and returns the new
  /// current destination. Returns [FinanceDestination.overview] when already at
  /// the root.
  FinanceDestination pop() {
    if (_entries.length > 1) {
      _entries.removeLast();
      return _entries.last;
    }
    _entries
      ..clear()
      ..add(FinanceDestination.overview);
    return FinanceDestination.overview;
  }

  /// Resets history to a single root [destination] so external entry points
  /// (such as Dashboard -> Transaction Detail) return cleanly on Back.
  void resetTo(FinanceDestination destination) {
    _entries
      ..clear()
      ..add(destination);
  }
}
