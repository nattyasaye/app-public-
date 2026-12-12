import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';

void main() {
  group('FinanceDestination and visible sidebar metadata', () {
    test(
      'all destination enum values have unique canonical snake_case IDs',
      () {
        const expectedIds = <FinanceDestination, String>{
          FinanceDestination.overview: 'overview',
          FinanceDestination.allTransactions: 'all_transactions',
          FinanceDestination.smsDrafts: 'sms_drafts',
          FinanceDestination.accounts: 'accounts',
          FinanceDestination.categories: 'categories',
          FinanceDestination.budgets: 'budgets',
          FinanceDestination.billsCommitments: 'bills_commitments',
          FinanceDestination.recurringRules: 'recurring_rules',
          FinanceDestination.savingsGoals: 'savings_goals',
          FinanceDestination.debtsParties: 'debts_parties',
          FinanceDestination.balanceCheck: 'balance_check',
          FinanceDestination.voidedEntries: 'voided_entries',
          FinanceDestination.legacyArchive: 'legacy_archive',
          FinanceDestination.reportsStatements: 'reports_statements',
          FinanceDestination.auditExports: 'audit_exports',
          FinanceDestination.legacyMore: 'legacy_more',
        };

        expect(FinanceDestination.values.length, expectedIds.length);
        for (final entry in expectedIds.entries) {
          expect(entry.key.id, entry.value);
        }

        final uniqueIds = FinanceDestination.values.map((d) => d.id).toSet();
        expect(uniqueIds.length, FinanceDestination.values.length);
      },
    );

    test('lists all 15 visible destinations under the expected groups', () {
      expect(kFinanceVisibleDestinations.length, 15);
      expect(
        kFinanceVisibleDestinations.map((s) => s.destination).toSet().length,
        15,
      );

      expect(
        financeDestinationsForGroup(FinanceNavGroup.quickAccess)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.overview,
          FinanceDestination.allTransactions,
          FinanceDestination.smsDrafts,
        ],
      );
      expect(
        financeDestinationsForGroup(FinanceNavGroup.accountsAndMoney)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.accounts,
          FinanceDestination.categories,
        ],
      );
      expect(
        financeDestinationsForGroup(FinanceNavGroup.planning)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.budgets,
          FinanceDestination.billsCommitments,
          FinanceDestination.recurringRules,
          FinanceDestination.savingsGoals,
        ],
      );
      expect(
        financeDestinationsForGroup(FinanceNavGroup.debtsAndParties)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.debtsParties,
        ],
      );
      expect(
        financeDestinationsForGroup(FinanceNavGroup.reviewAndReconciliation)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.balanceCheck,
          FinanceDestination.voidedEntries,
          FinanceDestination.legacyArchive,
        ],
      );
      expect(
        financeDestinationsForGroup(FinanceNavGroup.reportsAndTools)
            .map((s) => s.destination)
            .toList(),
        <FinanceDestination>[
          FinanceDestination.reportsStatements,
          FinanceDestination.auditExports,
        ],
      );

      for (final spec in kFinanceVisibleDestinations) {
        expect(spec.label.trim(), isNotEmpty);
        expect(spec.destination.isVisibleInSidebar, isTrue);
        expect(financeDestinationSpecFor(spec.destination), same(spec));
      }

      expect(
        FinanceNavGroup.values.map((g) => g.label).toList(),
        <String>[
          'Quick Access',
          'Accounts & Money',
          'Planning',
          'Debts & Parties',
          'Review & Reconciliation',
          'Reports & Tools',
        ],
      );
    });

    test('excludes legacy_more from visible sidebar metadata and groups', () {
      expect(FinanceDestination.legacyMore.isVisibleInSidebar, isFalse);
      expect(
        kFinanceVisibleDestinations
            .any((s) => s.destination == FinanceDestination.legacyMore),
        isFalse,
      );
      expect(
        financeDestinationSpecFor(FinanceDestination.legacyMore),
        isNull,
      );
      for (final group in FinanceNavGroup.values) {
        expect(
          financeDestinationsForGroup(group)
              .any((s) => s.destination == FinanceDestination.legacyMore),
          isFalse,
        );
      }
    });
  });

  group('resolveFinanceDestinationFromLegacyTabIndex', () {
    test('maps positional tab indexes 0 through 4 accurately', () {
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(0),
        FinanceDestination.overview,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(1),
        FinanceDestination.allTransactions,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(2),
        FinanceDestination.accounts,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(3),
        FinanceDestination.reportsStatements,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(4),
        FinanceDestination.legacyMore,
      );
    });

    test('clamps negative and oversized tab indexes to 0..4', () {
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(-1),
        FinanceDestination.overview,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(-999),
        FinanceDestination.overview,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(5),
        FinanceDestination.legacyMore,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(42),
        FinanceDestination.legacyMore,
      );
    });

    test('gives openSmsDrafts precedence over showVoided and tabIndex', () {
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(
          0,
          showVoided: true,
          openSmsDrafts: true,
        ),
        FinanceDestination.smsDrafts,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(
          4,
          showVoided: true,
          openSmsDrafts: true,
        ),
        FinanceDestination.smsDrafts,
      );
      expect(
        resolveFinanceDestinationFromLegacyTabIndex(
          2,
          openSmsDrafts: true,
        ),
        FinanceDestination.smsDrafts,
      );
    });

    test('gives showVoided precedence over ordinary tab indexes', () {
      for (final index in <int>[-1, 0, 1, 2, 3, 4, 10]) {
        expect(
          resolveFinanceDestinationFromLegacyTabIndex(index, showVoided: true),
          FinanceDestination.voidedEntries,
        );
      }
    });
  });

  group('resolveFinanceDestinationFromKey', () {
    test('resolves every canonical destination ID including legacy_more', () {
      for (final destination in FinanceDestination.values) {
        expect(resolveFinanceDestinationFromKey(destination.id), destination);
      }
    });

    test('resolves all legacy and Web compatibility aliases', () {
      expect(
        resolveFinanceDestinationFromKey('transactions'),
        FinanceDestination.allTransactions,
      );
      expect(
        resolveFinanceDestinationFromKey('reports'),
        FinanceDestination.reportsStatements,
      );
      expect(
        resolveFinanceDestinationFromKey('plan'),
        FinanceDestination.budgets,
      );
      expect(
        resolveFinanceDestinationFromKey('advanced'),
        FinanceDestination.legacyMore,
      );
      expect(
        resolveFinanceDestinationFromKey('more'),
        FinanceDestination.legacyMore,
      );
    });

    test('normalizes leading/trailing whitespace and letter casing', () {
      expect(
        resolveFinanceDestinationFromKey('  SMS_DRAFTS \n'),
        FinanceDestination.smsDrafts,
      );
      expect(
        resolveFinanceDestinationFromKey('\tAll_Transactions  '),
        FinanceDestination.allTransactions,
      );
      expect(
        resolveFinanceDestinationFromKey('  LEGACY_MORE '),
        FinanceDestination.legacyMore,
      );
      expect(
        resolveFinanceDestinationFromKey('  Plan  '),
        FinanceDestination.budgets,
      );
      expect(
        resolveFinanceDestinationFromKey(' ADVANCED '),
        FinanceDestination.legacyMore,
      );
      expect(
        resolveFinanceDestinationFromKey(' MoRe '),
        FinanceDestination.legacyMore,
      );
    });

    test('falls back safely to overview for empty or unknown keys', () {
      for (final raw in <String>[
        '',
        '   ',
        '\t\n',
        'unknown',
        'settings',
        'all-transactions',
        'legacy more',
      ]) {
        expect(
          resolveFinanceDestinationFromKey(raw),
          FinanceDestination.overview,
        );
      }
    });
  });

  group('FinanceDestinationHistory', () {
    test('starts anchored at overview by default', () {
      final history = FinanceDestinationHistory();
      expect(history.current, FinanceDestination.overview);
      expect(history.canPop, isFalse);
      expect(
        history.entries,
        <FinanceDestination>[FinanceDestination.overview],
      );
    });

    test('records destinations and ignores consecutive duplicates', () {
      final history = FinanceDestinationHistory();
      history.record(FinanceDestination.accounts);
      history.record(FinanceDestination.accounts);
      history.record(FinanceDestination.budgets);
      history.record(FinanceDestination.budgets);

      expect(history.current, FinanceDestination.budgets);
      expect(history.canPop, isTrue);
      expect(
        history.entries,
        <FinanceDestination>[
          FinanceDestination.overview,
          FinanceDestination.accounts,
          FinanceDestination.budgets,
        ],
      );
    });

    test('moves revisited non-overview destination to the top like FinanceView',
        () {
      final history = FinanceDestinationHistory();
      history.record(FinanceDestination.accounts);
      history.record(FinanceDestination.budgets);
      history.record(FinanceDestination.accounts);

      expect(
        history.entries,
        <FinanceDestination>[
          FinanceDestination.overview,
          FinanceDestination.budgets,
          FinanceDestination.accounts,
        ],
      );
    });

    test('resets history to [overview] when overview is selected', () {
      final history = FinanceDestinationHistory();
      history.record(FinanceDestination.accounts);
      history.record(FinanceDestination.reportsStatements);
      history.record(FinanceDestination.overview);

      expect(history.current, FinanceDestination.overview);
      expect(history.canPop, isFalse);
      expect(
        history.entries,
        <FinanceDestination>[FinanceDestination.overview],
      );
    });

    test('pops back through prior destinations and returns overview at root',
        () {
      final history = FinanceDestinationHistory();
      history.record(FinanceDestination.allTransactions);
      history.record(FinanceDestination.balanceCheck);

      expect(history.pop(), FinanceDestination.allTransactions);
      expect(history.current, FinanceDestination.allTransactions);
      expect(history.canPop, isTrue);

      expect(history.pop(), FinanceDestination.overview);
      expect(history.current, FinanceDestination.overview);
      expect(history.canPop, isFalse);

      // Popping at root remains anchored at overview.
      expect(history.pop(), FinanceDestination.overview);
      expect(history.current, FinanceDestination.overview);
      expect(
        history.entries,
        <FinanceDestination>[FinanceDestination.overview],
      );
    });

    test('returns overview when popping from a non-overview single-entry root',
        () {
      final history = FinanceDestinationHistory(
        initial: FinanceDestination.legacyMore,
      );
      expect(history.current, FinanceDestination.legacyMore);
      expect(history.canPop, isFalse);

      expect(history.pop(), FinanceDestination.overview);
      expect(history.current, FinanceDestination.overview);
      expect(
        history.entries,
        <FinanceDestination>[FinanceDestination.overview],
      );
    });

    test('exposes unmodifiable history snapshots', () {
      final history = FinanceDestinationHistory();
      history.record(FinanceDestination.accounts);

      final snapshot = history.entries;
      expect(
        () => snapshot.add(FinanceDestination.budgets),
        throwsUnsupportedError,
      );
      expect(snapshot.clear, throwsUnsupportedError);
      expect(
        history.entries,
        <FinanceDestination>[
          FinanceDestination.overview,
          FinanceDestination.accounts,
        ],
      );
    });
  });
}
