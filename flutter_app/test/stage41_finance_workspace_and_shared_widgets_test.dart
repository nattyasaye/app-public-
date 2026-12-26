import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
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

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapFinanceWidgetHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  double devicePixelRatio = 2.0,
  bool wrapInFinanceScope = true,
  double? constrainedWidth,
}) {
  Widget body = Scaffold(
    body: SafeArea(
      child: constrainedWidth != null
          ? Align(
              alignment: Alignment.topCenter,
              child: SizedBox(width: constrainedWidth, child: child),
            )
          : child,
    ),
  );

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
          devicePixelRatio: devicePixelRatio,
        ),
        child: widget!,
      );
    },
    home: body,
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFinanceFixture(
  WidgetTester tester, {
  bool seedPendingSms = false,
  bool seedNonEtb = false,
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
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    if (seedPendingSms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****5678 was debited with ETB 120.00 for Coffee. Available Balance: ETB 24,880.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S41SMS',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
      );
    }
    if (seedNonEtb) {
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd',
              name: 'Legacy USD Account',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(50000),
              openingBalanceDate: const Value('2026-10-01'),
              createdAt: DateTime.utc(2026, 10, 1),
            ),
          );
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

Future<({AppStateManager state, Directory tempDir})> _createShellFixture(
  WidgetTester tester,
) async {
  final result = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_stage41_');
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
    await db.ensureInitialized().timeout(const Duration(seconds: 20));
    await state.initialize().timeout(const Duration(seconds: 20));
    await state.financeController.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 1500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    return (state: state, tempDir: tempDir);
  });

  final created = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    if (!created.state.isDisposed) {
      await tester.runAsync(
        () => created.state.disposeAsync().timeout(const Duration(seconds: 10)),
      );
    }
    if (created.tempDir.existsSync()) {
      created.tempDir.deleteSync(recursive: true);
    }
  });
  return created;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.1 — DaywellNavBar.finance & Finance Workspace Navigation', () {
    testWidgets(
      'DaywellNavBar.finance renders compact and large-title modes with '
      'DPR hairline divider across Light/Dark and 320dp + 2.0x text scale',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        var backTapped = false;
        var selectedSection = FinancePrimarySection.overview;

        await tester.pumpWidget(
          _wrapFinanceWidgetHost(
            StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DaywellNavBar.finance(
                      largeTitle: true,
                      title: 'Finance',
                      actions: [
                        DaywellButton.finance(
                          label: '+ Record',
                          variant: DaywellFinanceButtonVariant.filled,
                          size: DaywellFinanceButtonSize.small,
                          onPressed: () {},
                        ),
                        DaywellIconButton(
                          icon: DaywellIcons.quickCapture,
                          tooltip: 'Quick Capture',
                          onPressed: () {},
                        ),
                      ],
                      bottom: FinancePhoneSectionControl(
                        selectedSection: selectedSection,
                        onSectionSelected: (FinancePrimarySection next) {
                          setState(() => selectedSection = next);
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    DaywellNavBar.finance(
                      title: 'People & Balances',
                      leading: DaywellIconButton(
                        icon: DaywellIcons.back,
                        tooltip: 'Back',
                        onPressed: () => backTapped = true,
                      ),
                      actions: [
                        DaywellButton.finance(
                          label: '+ Record',
                          variant: DaywellFinanceButtonVariant.filled,
                          size: DaywellFinanceButtonSize.small,
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            themeMode: ThemeMode.dark,
            textScale: 2.0,
            devicePixelRatio: 3.0,
          ),
        );
        await _settle(tester);

        expect(find.byType(DaywellNavBar), findsNWidgets(2));
        expect(find.text('Finance'), findsOneWidget);
        expect(find.text('People & Balances'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byIcon(DaywellIcons.back));
        await _settle(tester);
        expect(backTapped, isTrue);

        // DPR-aware hairline divider present (1 / 3.0 ~= 0.333dp).
        final dividers = tester.widgetList<Divider>(find.byType(Divider));
        expect(
          dividers.any((d) => d.thickness != null && d.thickness! < 0.5),
          isTrue,
        );
      },
    );

    testWidgets(
      'FinanceView adopts DaywellNavBar.finance on phone (<840dp), hides '
      '+ Record / Quick Capture while keeping More & Settings, switches '
      'sections via DaywellSegmentedControl.finance, and unwinds More cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(
          tester,
          seedPendingSms: true,
          seedNonEtb: true,
        );
        var quickCaptureOpened = 0;
        var moreSettingsOpened = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            darkTheme: DaywellTheme.dark,
            home: FinanceView(
              controller: fixture.controller,
              onOpenQuickCapture: () => quickCaptureOpened += 1,
              onOpenMore: () => moreSettingsOpened += 1,
            ),
          ),
        );
        await _settle(tester);

        expect(find.byType(DaywellNavBar), findsOneWidget);
        expect(find.byType(DaywellSegmentedControl<FinancePrimarySection>),
            findsOneWidget);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Stage C7: primary phone header keeps strictly SMS Inbox + More menu
        // (housing Finance Tools and global More & Settings); no + Record or Quick Capture.
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byKey(FinanceView.phoneSmsInboxButtonKey), findsOneWidget);
        expect(find.byKey(FinanceView.phoneMoreMenuButtonKey), findsOneWidget);

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('More & Settings'));
        await _settle(tester);
        expect(quickCaptureOpened, 0);
        expect(moreSettingsOpened, 1);

        // Switch primary sections via Stage 3 segmented control.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(FinancePrimarySection.plan),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinancePlanTab), findsOneWidget);

        // Open Finance Tools screen via Stage C7 header overflow menu.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        final moreScrollable = find
            .descendant(
              of: find.byType(FinancePhoneMoreScreen),
              matching: find.byType(Scrollable),
            )
            .first;
        expect(find.text('Review & People'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Ledger & Reconciliation'),
          200,
          scrollable: moreScrollable,
        );
        expect(find.text('Ledger & Reconciliation'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Audit, Backup & Setup'),
          200,
          scrollable: moreScrollable,
        );
        expect(find.text('Audit, Backup & Setup'), findsOneWidget);
        expect(find.byType(DaywellGroupedSection), findsAtLeastNWidgets(1));

        // Open SMS Inbox under Review & People and unwind back to Finance Tools.
        final smsDraftsRow = find.byKey(
          FinancePhoneMoreScreen.destinationKey(FinanceDestination.smsDrafts),
        );
        await tester.scrollUntilVisible(
          smsDraftsRow,
          -120,
          scrollable: moreScrollable,
        );
        await tester.ensureVisible(smsDraftsRow);
        await _settle(tester);
        await tester.tap(smsDraftsRow);
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FinancePhoneMoreScreen and narrow 320dp + 2.0x FinanceView render '
      'cleanly in Dark mode without overflow',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(
          tester,
          seedPendingSms: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            darkTheme: DaywellTheme.dark,
            themeMode: ThemeMode.dark,
            builder: (BuildContext context, Widget? child) {
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              );
            },
            home: FinanceView(
              controller: fixture.controller,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await _settle(tester);

        expect(
          find.byKey(FinancePhoneSectionControl.pickerButtonKey),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        final darkMoreScrollable = find
            .descendant(
              of: find.byType(FinancePhoneMoreScreen),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Review & People'),
          200,
          scrollable: darkMoreScrollable,
        );
        expect(find.text('Review & People'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Ledger & Reconciliation'),
          200,
          scrollable: darkMoreScrollable,
        );
        expect(find.text('Ledger & Reconciliation'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Audit, Backup & Setup'),
          200,
          scrollable: darkMoreScrollable,
        );
        expect(find.text('Audit, Backup & Setup'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Wide (>= 840dp) FinanceView keeps FinanceWorkspaceNavPanel collapsible '
      'and switches destinations cleanly alongside non-Finance isolation',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        // Non-Finance Today screen remains outside DaywellFinanceTheme scope.
        final todayContext = tester.element(find.text('Today').first);
        expect(DaywellFinanceTheme.isActive(todayContext), isFalse);

        // Open Finance workspace.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);

        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byType(DaywellNavBar), findsNothing);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        expect(find.byKey(FinanceView.quickCaptureButtonKey), findsNothing);
        expect(find.byKey(FinanceView.moreSettingsButtonKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.byTooltip('Quick Capture'),
          ),
          findsNothing,
        );

        await tester.tap(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.accounts),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        // Collapse and re-expand sidebar.
        await tester.tap(find.byKey(FinanceView.navToggleButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceWorkspaceNavPanel), findsNothing);

        await tester.tap(find.byKey(FinanceView.navToggleButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 4.1 — Shared Finance Widgets', () {
    testWidgets(
      'FinanceAmountText enforces tabularFigures across hero/prominent/'
      'standard and applies semantic income/expense/transfer/muted tones',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapFinanceWidgetHost(
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FinanceAmountText(
                  text: 'ETB 12,450.00',
                  isHero: true,
                ),
                FinanceAmountText(
                  text: '+ETB 4,200.00',
                  isProminent: true,
                  tone: FinanceAmountTone.income,
                ),
                FinanceAmountText(
                  text: '-ETB 850.50',
                  tone: FinanceAmountTone.expense,
                ),
                FinanceAmountText(
                  text: 'ETB 1,000.00',
                  tone: FinanceAmountTone.transfer,
                  strikethrough: true,
                ),
                FinanceAmountText(
                  text: 'ETB 0.00',
                  isMuted: true,
                ),
              ],
            ),
          ),
        );
        await _settle(tester);

        final texts = tester.widgetList<Text>(find.byType(Text)).toList();
        expect(texts.length, 5);
        for (final t in texts) {
          expect(
            t.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
        }
        expect(texts[1].style?.color, SharedDesignTokens.semanticIncome);
        expect(texts[2].style?.color, SharedDesignTokens.semanticExpense);
        expect(texts[3].style?.color, SharedDesignTokens.semanticTransfer);
        expect(texts[3].style?.decoration, TextDecoration.lineThrough);
        expect(texts[4].style?.color, SharedDesignTokens.labelSecondaryLight);
      },
    );

    testWidgets(
      'FinanceMetricRow, FinanceStatCell, FinanceSummaryTile, '
      'FinanceSectionBar, FinanceCollapsibleCard, and '
      'FinanceOverflowMenuButton render cleanly across 320dp + 2.0x scale',
      (WidgetTester tester) async {
        var expanded = false;
        var summaryTapped = false;
        String? selectedMenuAction;

        await tester.pumpWidget(
          _wrapFinanceWidgetHost(
            StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    FinanceSectionBar(
                      title: 'Account Summary',
                      subtitle: 'ETB ledger reconciliation',
                      count: 3,
                      infoTitle: 'About Summary',
                      infoMessage: 'Verified ETB ledger totals.',
                      trailing: FinanceOverflowMenuButton<String>(
                        tooltip: 'Section actions',
                        onSelected: (String value) {
                          setState(() => selectedMenuAction = value);
                        },
                        itemBuilder: (BuildContext menuContext) => const [
                          PopupMenuItem<String>(
                            value: 'export',
                            child: Text('Export CSV'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    FinanceSummaryTile(
                      label: 'Net Balance',
                      value: 'ETB 24,880.00',
                      supportingText: 'All active ETB accounts',
                      icon: DaywellIcons.wallet,
                      tone: FinanceAmountTone.income,
                      statusBadge: DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.approved,
                        compact: true,
                      ),
                      onTap: () => setState(() => summaryTapped = true),
                    ),
                    const SizedBox(height: 8),
                    const FinanceMetricRow(
                      label: 'Total inflows this month',
                      value: 'ETB 32,000.00',
                      valueTone: FinanceAmountTone.income,
                      leadingIcon: DaywellIcons.incomeArrow,
                      showDivider: true,
                    ),
                    const FinanceMetricRow(
                      label: 'Total outflows this month',
                      value: 'ETB 7,120.00',
                      valueTone: FinanceAmountTone.expense,
                      emphasize: true,
                    ),
                    const SizedBox(height: 8),
                    FinanceCollapsibleCard(
                      title: 'Double-entry breakdown',
                      subtitle: 'Tap to inspect postings',
                      leadingIcon: DaywellIcons.balanceScale,
                      badge: const DaywellStatusBadge.finance(
                        label: 'Balanced',
                        tone: DaywellStatusTone.success,
                        compact: true,
                      ),
                      isExpanded: expanded,
                      onToggle: () => setState(() => expanded = !expanded),
                      child: const FinanceMetricRow(
                        label: 'CBE Checking 5678',
                        value: 'ETB 24,880.00',
                      ),
                    ),
                    // Verify unbounded width inside a horizontal Row does not throw.
                    const SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          FinanceSectionBar(
                            title: 'Unbounded Header',
                            count: 2,
                          ),
                          SizedBox(width: 12),
                          FinanceMetricRow(
                            label: 'Unbounded',
                            value: 'ETB 100.00',
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            constrainedWidth: 320,
            textScale: 2.0,
            themeMode: ThemeMode.dark,
          ),
        );
        await _settle(tester);

        final listScrollable = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;

        expect(find.byType(FinanceSectionBar), findsAtLeastNWidgets(1));
        expect(find.text('Account Summary'), findsOneWidget);
        expect(find.byType(FinanceSummaryTile), findsOneWidget);
        expect(find.byType(FinanceStatCell), findsOneWidget);
        expect(find.byType(FinanceOverflowMenuButton<String>), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap FinanceSummaryTile
        await tester.ensureVisible(find.byType(FinanceSummaryTile));
        await _settle(tester);
        await tester.tap(find.byType(FinanceSummaryTile));
        await _settle(tester);
        expect(summaryTapped, isTrue);

        // Scroll to & verify both FinanceMetricRow widgets
        await tester.scrollUntilVisible(
          find.text('Total inflows this month'),
          150,
          scrollable: listScrollable,
        );
        expect(find.text('Total inflows this month'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Total outflows this month'),
          150,
          scrollable: listScrollable,
        );
        expect(find.text('Total outflows this month'), findsOneWidget);
        expect(find.byType(FinanceMetricRow), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);

        // Scroll to & expand FinanceCollapsibleCard
        await tester.scrollUntilVisible(
          find.text('Double-entry breakdown'),
          150,
          scrollable: listScrollable,
        );
        expect(find.byType(FinanceCollapsibleCard), findsOneWidget);
        expect(find.text('CBE Checking 5678'), findsNothing);
        await tester.ensureVisible(find.text('Double-entry breakdown'));
        await _settle(tester);
        await tester.tap(find.text('Double-entry breakdown'));
        await _settle(tester);
        expect(find.text('CBE Checking 5678'), findsOneWidget);

        // Scroll to unbounded horizontal Row at the bottom
        await tester.scrollUntilVisible(
          find.text('Unbounded Header'),
          150,
          scrollable: listScrollable,
        );
        expect(find.text('Unbounded Header'), findsOneWidget);
        expect(find.text('Unbounded'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Scroll back to top for FinanceInfoButton dialog & overflow menu
        await tester.scrollUntilVisible(
          find.byIcon(DaywellIcons.infoRounded),
          -150,
          scrollable: listScrollable,
        );
        await tester.ensureVisible(find.byIcon(DaywellIcons.infoRounded));
        await _settle(tester);
        await tester.tap(find.byIcon(DaywellIcons.infoRounded));
        await _settle(tester);
        expect(find.text('About Summary'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await _settle(tester);

        // Open FinanceOverflowMenuButton & select action
        final overflowFinder = find.byType(FinanceOverflowMenuButton<String>);
        await tester.ensureVisible(overflowFinder);
        await _settle(tester);
        expect(
          tester.getSize(overflowFinder).height,
          greaterThanOrEqualTo(48.0),
        );
        await tester.tap(overflowFinder);
        await _settle(tester);
        await tester.tap(find.text('Export CSV').last);
        await _settle(tester);
        expect(selectedMenuAction, 'export');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
