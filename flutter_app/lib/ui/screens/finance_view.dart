import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../application/finance/finance_controller.dart';
import '../../application/finance/finance_state.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../app_state.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/finance/finance_modal_theme.dart';
import '../widgets/finance/finance_phone_navigation.dart';
import '../widgets/finance/finance_shared_widgets.dart';
import '../widgets/finance/finance_workspace_content_host.dart';
import '../widgets/finance/finance_workspace_nav_panel.dart';
import '../widgets/shared_ui_widgets.dart';
import 'finance/finance_account_management_screen.dart';
import 'finance/finance_navigation.dart';
import 'finance/finance_setup_wizard.dart';
import 'finance/finance_sms_drafts_sheet.dart';
import 'finance/people_balances_workspace.dart'
    show PeopleBalancesBackHandler, PeopleBalancesFocusRequest;

/// Finance workspace shell integrating [FinanceWorkspaceNavPanel] on wide
/// screens (`>= 840dp`) and Stage 2.3 phone navigation (4 primary sections +
/// dedicated `More` screen on `< 840dp`) on top of [FinanceDestinationHistory]
/// and [FinanceWorkspaceContentHost].
class FinanceView extends StatefulWidget {
  static const Key navToggleButtonKey =
      ValueKey<String>('finance_nav_toggle_btn');
  static const Key recordButtonKey = ValueKey<String>('finance_record_btn');
  static const Key quickCaptureButtonKey =
      ValueKey<String>('finance_quick_capture_btn');
  static const Key moreSettingsButtonKey =
      ValueKey<String>('finance_more_settings_btn');
  static const Key phoneMoreButtonKey =
      ValueKey<String>('finance_phone_more_btn');
  static const Key phoneBackButtonKey =
      ValueKey<String>('finance_phone_back_btn');
  static const Key accountManagementButtonKey =
      ValueKey<String>('finance_account_management_btn');
  static const Key phoneSmsInboxButtonKey =
      ValueKey<String>('finance_phone_sms_inbox_btn');
  static const Key phoneSmsInboxBadgeKey =
      ValueKey<String>('finance_phone_sms_inbox_badge');
  static const Key phoneMoreMenuButtonKey =
      ValueKey<String>('finance_phone_more_menu_btn');
  static const Key wideSearchButtonKey =
      ValueKey<String>('finance_wide_search_btn');

  final AppStateManager? state;
  final FinanceController? controller;
  final DailyRhythmController? dailyRhythmController;
  final DaywellShellController? shellController;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;
  final ({int tabIndex, int nonce})? requestedTab;
  final int? requestedShowVoidedNonce;
  final int? requestedSmsDraftsNonce;
  final int? requestedDailyReviewNonce;
  final ({String entryId, int nonce})? requestedTransactionInspect;
  final PeopleBalancesFocusRequest? requestedPeopleFocus;
  final ValueChanged<bool>? onDailyReviewPopoverVisibilityChanged;

  const FinanceView({
    super.key,
    this.state,
    this.controller,
    this.dailyRhythmController,
    this.shellController,
    this.onOpenQuickCapture,
    this.onOpenMore,
    this.requestedTab,
    this.requestedShowVoidedNonce,
    this.requestedSmsDraftsNonce,
    this.requestedDailyReviewNonce,
    this.requestedTransactionInspect,
    this.requestedPeopleFocus,
    this.onDailyReviewPopoverVisibilityChanged,
  }) : assert(
          state != null || controller != null,
          'Either state or controller must be provided to FinanceView',
        );

  FinanceController get effectiveController =>
      controller ?? state!.financeController;

  DailyRhythmController? get effectiveDailyRhythmController =>
      dailyRhythmController ?? state?.dailyRhythmController;

  @override
  State<FinanceView> createState() => _FinanceViewState();
}

class _FinanceViewState extends State<FinanceView> {
  final GlobalKey<FinanceSetupWizardState> _setupWizardKey =
      GlobalKey<FinanceSetupWizardState>();
  late final FinanceDestinationHistory _destinationHistory;
  bool? _userSidebarCollapsedOverride;
  bool _showingPhoneMore = false;
  int? _moreReturnAnchorLength;
  bool _lastViewportWasWide = false;
  int? _pendingShowVoidedNonce;
  int? _lastHandledShowVoidedNonce;
  int? _lastHandledSmsDraftsNonce;
  ({String entryId, int nonce})? _pendingTransactionInspect;
  int? _lastHandledTransactionInspectNonce;
  ({String draftId, int nonce})? _pendingSmsDraftInspect;
  PeopleBalancesBackHandler? _peopleBackHandler;
  PeopleBalancesFocusRequest? _pendingPeopleFocus;
  int _peopleFocusNonce = 0;
  int? _lastHandledPeopleFocusNonce;
  String? _selectedAccountId;
  int _transactionsSearchNonce = 0;
  int? _pendingTransactionsSearchNonce;
  int? _lastHandledDailyReviewNonce;
  int? _pendingDailyReviewNonce;

  bool _isTransactionsDestination(FinanceDestination destination) {
    return destination == FinanceDestination.allTransactions ||
        destination == FinanceDestination.voidedEntries ||
        destination == FinanceDestination.legacyArchive;
  }

  void _requestTransactionsSearch() {
    if (!mounted) return;
    setState(() {
      _transactionsSearchNonce += 1;
      _pendingTransactionsSearchNonce = _transactionsSearchNonce;
    });
  }

  void _handleTransactionsSearchHandled(int nonce) {
    if (!mounted || _pendingTransactionsSearchNonce != nonce) return;
    setState(() {
      _pendingTransactionsSearchNonce = null;
    });
  }

  @override
  void initState() {
    super.initState();
    final initialDestination = _resolveInitialDestination();
    _destinationHistory =
        FinanceDestinationHistory(initial: initialDestination);
    widget.effectiveController.addListener(_onControllerChanged);
    widget.shellController
        ?.registerTabBackHandler(DaywellTabId.finance, _handleModuleBack);
  }

  FinanceDestination _resolveInitialDestination() {
    if (widget.requestedSmsDraftsNonce != null) {
      _lastHandledSmsDraftsNonce = widget.requestedSmsDraftsNonce;
      return _lastViewportWasWide
          ? FinanceDestination.smsDrafts
          : FinanceDestination.allTransactions;
    }
    if (widget.requestedPeopleFocus != null) {
      _lastHandledPeopleFocusNonce = widget.requestedPeopleFocus!.nonce;
      _pendingPeopleFocus = widget.requestedPeopleFocus;
      return FinanceDestination.debtsParties;
    }
    if (widget.requestedShowVoidedNonce != null) {
      _lastHandledShowVoidedNonce = widget.requestedShowVoidedNonce;
      _pendingShowVoidedNonce = null;
      return FinanceDestination.voidedEntries;
    }
    if (widget.requestedTransactionInspect != null) {
      _lastHandledTransactionInspectNonce =
          widget.requestedTransactionInspect!.nonce;
      _pendingTransactionInspect = widget.requestedTransactionInspect;
      return FinanceDestination.allTransactions;
    }
    if (widget.requestedDailyReviewNonce != null) {
      _lastHandledDailyReviewNonce = widget.requestedDailyReviewNonce;
      _pendingDailyReviewNonce = widget.requestedDailyReviewNonce;
      return FinanceDestination.allTransactions;
    }
    if (widget.requestedTab != null) {
      return resolveFinanceDestinationFromLegacyTabIndex(
        widget.requestedTab!.tabIndex,
      );
    }
    return FinanceDestination.overview;
  }

  void _registerPeopleBackHandler(PeopleBalancesBackHandler? handler) {
    _peopleBackHandler = handler;
  }

  void _onPeopleBackNavigationStateChanged() {
    if (mounted) setState(() {});
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _openPeopleBalances({String? partyId, String? debtId}) {
    setState(() {
      _showingPhoneMore = false;
      _moreReturnAnchorLength = null;
      _peopleFocusNonce += 1;
      _pendingPeopleFocus = (
        partyId: partyId,
        debtId: debtId,
        nonce: _peopleFocusNonce,
      );
      _pendingShowVoidedNonce = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
      _pendingTransactionsSearchNonce = null;
      _pendingDailyReviewNonce = null;
      _destinationHistory.record(FinanceDestination.debtsParties);
    });
  }

  void _openAccount({String? accountId}) {
    final trimmed = accountId?.trim();
    final normalized = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    setState(() {
      _showingPhoneMore = false;
      _moreReturnAnchorLength = null;
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
      _pendingTransactionsSearchNonce = null;
      _pendingDailyReviewNonce = null;
      if (normalized != null) {
        _selectedAccountId = normalized;
      }
      _destinationHistory.record(FinanceDestination.accounts);
    });
  }

  void _openSmsDraftDetail(String draftId) {
    if (!mounted) return;
    unawaited(
      FinanceSmsDraftsSheet.openReviewScreen(
        context,
        controller: widget.effectiveController,
        initialInspectDraftId: draftId,
        startInSingleDraftReview: true,
        onOpenPeopleBalances: _openPeopleBalances,
      ),
    );
  }

  void _openSmsImportScreen() {
    if (!mounted || !widget.effectiveController.state.isSetupCompleted) return;
    unawaited(
      FinanceSmsDraftsSheet.openReviewScreen(
        context,
        controller: widget.effectiveController,
        startInSingleDraftReview: false,
        onOpenPeopleBalances: _openPeopleBalances,
      ),
    );
  }

  void _openSmsReviewInTransactions() {
    _selectDestination(
      FinanceDestination.allTransactions,
      resetPhoneMoreAnchor: true,
    );
  }

  void _openAccountManagement(BuildContext scopedContext) {
    if (!mounted) return;
    final ctrl = widget.effectiveController;
    unawaited(
      FinanceAccountManagementScreen.open(
        scopedContext,
        controller: ctrl,
        initialSelectedAccountId: _selectedAccountId,
        onSelectedAccountChanged: (String accountId) {
          if (mounted && _selectedAccountId != accountId) {
            setState(() => _selectedAccountId = accountId);
          }
        },
        onOpenBalanceCheck: () => _selectDestination(
          FinanceDestination.balanceCheck,
          resetPhoneMoreAnchor: true,
        ),
        onOpenTransactions: () => _selectDestination(
          FinanceDestination.allTransactions,
          resetPhoneMoreAnchor: true,
        ),
        onOpenSmsDrafts: _openSmsImportScreen,
        onInspectSmsDraft: _openSmsDraftDetail,
        onOpenLegacyArchive: () => _selectDestination(
          FinanceDestination.legacyArchive,
          resetPhoneMoreAnchor: true,
        ),
        onOpenPeopleBalances: _openPeopleBalances,
      ),
    );
  }

  void _selectPrimarySection(FinancePrimarySection section) {
    final currentPrimary =
        financePrimarySectionForDestination(_destinationHistory.current);
    if (!_showingPhoneMore &&
        currentPrimary == section &&
        _moreReturnAnchorLength == null &&
        _pendingShowVoidedNonce == null &&
        _pendingPeopleFocus == null &&
        _pendingTransactionInspect == null &&
        _pendingSmsDraftInspect == null &&
        _pendingTransactionsSearchNonce == null &&
        _pendingDailyReviewNonce == null) {
      return;
    }
    setState(() {
      _showingPhoneMore = false;
      _moreReturnAnchorLength = null;
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
      _pendingTransactionsSearchNonce = null;
      _pendingDailyReviewNonce = null;
      _destinationHistory.resetTo(section.destination);
    });
  }

  void _openPhoneMore() {
    if (_showingPhoneMore) return;
    setState(() {
      _showingPhoneMore = true;
      _moreReturnAnchorLength = null;
      _pendingTransactionsSearchNonce = null;
      _pendingDailyReviewNonce = null;
    });
  }

  void _selectSecondaryFromMore(FinanceDestination destination) {
    if (destination == FinanceDestination.smsDrafts) {
      _openSmsImportScreen();
      return;
    }
    final anchorLength = _destinationHistory.entries.length;
    setState(() {
      _showingPhoneMore = false;
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
      _pendingTransactionsSearchNonce = null;
      _pendingDailyReviewNonce = null;
      if (_destinationHistory.current == destination) {
        _moreReturnAnchorLength = null;
      } else {
        _moreReturnAnchorLength = anchorLength;
        _destinationHistory.record(destination);
      }
    });
  }

  Future<void> _confirmAndReopenSetup(BuildContext scopedContext) async {
    final confirmed = await showFinanceConfirmationDialog(
      scopedContext,
      title: 'Re-open Account Setup?',
      message:
          'Open the guided account setup flow again. Your existing accounts and transactions stay safe.',
      confirmLabel: 'Open Setup',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _showingPhoneMore = false;
      _moreReturnAnchorLength = null;
    });
    await widget.effectiveController.resetSetup();
  }

  Future<void> _confirmAndResetTodayFinanceReview(
    BuildContext scopedContext,
  ) async {
    final drCtrl = widget.effectiveDailyRhythmController;
    if (drCtrl == null) return;
    final today = CalendarDate.today();
    final todayIso = today.toIsoString();
    final record = drCtrl.state.dayFor(todayIso);
    final isConfirmed =
        DailyRhythmFinanceCloseStatuses.isClosed(record.financeCloseStatus);
    final confirmed = await showFinanceConfirmationDialog(
      scopedContext,
      title: "Reset Today's Finance Review?",
      message: isConfirmed
          ? "This reverses today's daily Finance review confirmation so the review card will appear again in Transactions after 20:00 (Africa/Addis_Ababa time). No transactions, accounts, or balances are changed or deleted."
          : "Today's daily Finance review is not currently confirmed. It will appear automatically in Transactions after 20:00 (Africa/Addis_Ababa time). No transactions, accounts, or balances are changed.",
      confirmLabel: isConfirmed ? 'Reset Review' : 'OK',
    );
    if (!confirmed || !isConfirmed || !mounted) return;
    final res = await drCtrl.reopenFinanceDay(dateIso: todayIso, today: today);
    if (!scopedContext.mounted) return;
    if (res.applied) {
      DaywellFinanceFeedback.info(
        scopedContext,
        message:
            "Today's Finance review was reset and will appear after 20:00.",
      );
    }
  }

  void _selectDestination(
    FinanceDestination destination, {
    bool preserveShowVoidedNonce = false,
    bool preservePeopleFocus = false,
    bool preserveTransactionInspect = false,
    bool preserveSmsDraftInspect = false,
    bool resetPhoneMoreAnchor = false,
  }) {
    final shouldUpdate = _showingPhoneMore ||
        _destinationHistory.current != destination ||
        (!preserveShowVoidedNonce && _pendingShowVoidedNonce != null) ||
        (!preservePeopleFocus && _pendingPeopleFocus != null) ||
        (!preserveTransactionInspect && _pendingTransactionInspect != null) ||
        (!preserveSmsDraftInspect && _pendingSmsDraftInspect != null) ||
        _pendingTransactionsSearchNonce != null;
    if (!shouldUpdate) return;
    setState(() {
      _showingPhoneMore = false;
      if (resetPhoneMoreAnchor ||
          isFinancePrimaryPhoneDestination(destination)) {
        _moreReturnAnchorLength = null;
      }
      if (!preserveShowVoidedNonce) {
        _pendingShowVoidedNonce = null;
      }
      if (!preservePeopleFocus) {
        _pendingPeopleFocus = null;
      }
      if (!preserveTransactionInspect) {
        _pendingTransactionInspect = null;
      }
      if (!preserveSmsDraftInspect) {
        _pendingSmsDraftInspect = null;
      }
      _pendingTransactionsSearchNonce = null;
      _destinationHistory.record(destination);
    });
  }

  Future<bool> _handleModuleBack() async {
    if (!mounted) return false;
    if (!widget.effectiveController.state.isSetupCompleted) {
      return _setupWizardKey.currentState?.handleBackStep() ?? false;
    }
    if (_showingPhoneMore && !_lastViewportWasWide) {
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
      });
      return true;
    }
    if (_destinationHistory.current == FinanceDestination.debtsParties &&
        (_peopleBackHandler?.handleBack() ?? false)) {
      return true;
    }
    if (_destinationHistory.canPop) {
      setState(() {
        _pendingShowVoidedNonce = null;
        _pendingPeopleFocus = null;
        _pendingTransactionInspect = null;
        _pendingSmsDraftInspect = null;
        _pendingTransactionsSearchNonce = null;
        _pendingDailyReviewNonce = null;
        _destinationHistory.pop();
        if (_moreReturnAnchorLength != null &&
            _destinationHistory.entries.length <= _moreReturnAnchorLength!) {
          _showingPhoneMore = !_lastViewportWasWide;
          _moreReturnAnchorLength = null;
        }
      });
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant FinanceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.effectiveController != widget.effectiveController) {
      oldWidget.effectiveController.removeListener(_onControllerChanged);
      widget.effectiveController.addListener(_onControllerChanged);
    }
    if (oldWidget.shellController != widget.shellController) {
      oldWidget.shellController
          ?.unregisterTabBackHandler(DaywellTabId.finance, _handleModuleBack);
      widget.shellController
          ?.registerTabBackHandler(DaywellTabId.finance, _handleModuleBack);
    }

    final smsDraftsUpdated = widget.requestedSmsDraftsNonce != null &&
        widget.requestedSmsDraftsNonce != _lastHandledSmsDraftsNonce &&
        widget.requestedSmsDraftsNonce != oldWidget.requestedSmsDraftsNonce;
    final peopleFocusUpdated = widget.requestedPeopleFocus != null &&
        widget.requestedPeopleFocus!.nonce != _lastHandledPeopleFocusNonce;
    final showVoidedUpdated = widget.requestedShowVoidedNonce != null &&
        widget.requestedShowVoidedNonce != _lastHandledShowVoidedNonce &&
        widget.requestedShowVoidedNonce != oldWidget.requestedShowVoidedNonce;
    final transactionInspectUpdated =
        widget.requestedTransactionInspect != null &&
            widget.requestedTransactionInspect!.nonce !=
                _lastHandledTransactionInspectNonce;
    final dailyReviewUpdated = widget.requestedDailyReviewNonce != null &&
        widget.requestedDailyReviewNonce != _lastHandledDailyReviewNonce &&
        widget.requestedDailyReviewNonce != oldWidget.requestedDailyReviewNonce;
    final requestedTabUpdated = widget.requestedTab != null &&
        widget.requestedTab != oldWidget.requestedTab;

    if (smsDraftsUpdated) {
      _lastHandledSmsDraftsNonce = widget.requestedSmsDraftsNonce;
      if (widget.effectiveController.state.isSetupCompleted) {
        if (_lastViewportWasWide) {
          _selectDestination(
            FinanceDestination.smsDrafts,
            resetPhoneMoreAnchor: true,
          );
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.effectiveController.state.isSetupCompleted) {
              _openSmsImportScreen();
            }
          });
        }
      }
    } else if (peopleFocusUpdated) {
      _lastHandledPeopleFocusNonce = widget.requestedPeopleFocus!.nonce;
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
        _pendingShowVoidedNonce = null;
        _pendingTransactionInspect = null;
        _pendingTransactionsSearchNonce = null;
        _pendingDailyReviewNonce = null;
        _pendingPeopleFocus = widget.requestedPeopleFocus;
        _destinationHistory.record(FinanceDestination.debtsParties);
      });
    } else if (showVoidedUpdated) {
      _lastHandledShowVoidedNonce = widget.requestedShowVoidedNonce;
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
        _pendingShowVoidedNonce = null;
        _pendingTransactionInspect = null;
        _pendingTransactionsSearchNonce = null;
        _pendingDailyReviewNonce = null;
        _destinationHistory.record(FinanceDestination.voidedEntries);
      });
    } else if (transactionInspectUpdated) {
      _lastHandledTransactionInspectNonce =
          widget.requestedTransactionInspect!.nonce;
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
        _pendingShowVoidedNonce = null;
        _pendingPeopleFocus = null;
        _pendingTransactionsSearchNonce = null;
        _pendingDailyReviewNonce = null;
        _pendingTransactionInspect = widget.requestedTransactionInspect;
        _destinationHistory.resetTo(FinanceDestination.allTransactions);
      });
    } else if (dailyReviewUpdated) {
      _lastHandledDailyReviewNonce = widget.requestedDailyReviewNonce;
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
        _pendingShowVoidedNonce = null;
        _pendingPeopleFocus = null;
        _pendingTransactionInspect = null;
        _pendingTransactionsSearchNonce = null;
        _pendingDailyReviewNonce = widget.requestedDailyReviewNonce;
        _destinationHistory.resetTo(FinanceDestination.allTransactions);
      });
    } else if (requestedTabUpdated) {
      final target = resolveFinanceDestinationFromLegacyTabIndex(
        widget.requestedTab!.tabIndex,
      );
      _selectDestination(target, resetPhoneMoreAnchor: true);
    }
  }

  @override
  void dispose() {
    widget.shellController
        ?.unregisterTabBackHandler(DaywellTabId.finance, _handleModuleBack);
    widget.effectiveController.removeListener(_onControllerChanged);
    super.dispose();
  }

  String _titleForDestination(FinanceDestination destination) {
    final spec = financeDestinationSpecFor(destination);
    if (spec != null) {
      return spec.label;
    }
    return 'Finance & SMS Settings';
  }

  List<Widget> _buildTrailingActionBar(
    BuildContext scopedContext, {
    required FinanceModuleState financeState,
    required FinanceDestination activeDestination,
    required bool includePrimaryHeaderActions,
  }) {
    final semantic = scopedContext.daywellColors;
    final metrics = scopedContext.daywellMetrics;
    final bool canSearchTransactions =
        _isTransactionsDestination(activeDestination);

    if (includePrimaryHeaderActions) {
      return <Widget>[
        _FinanceHeaderSmsButton(
          buttonKey: FinanceView.phoneSmsInboxButtonKey,
          badgeKey: FinanceView.phoneSmsInboxBadgeKey,
          pendingCount: financeState.pendingSmsDraftCount,
          onPressed: _openSmsImportScreen,
        ),
        FinanceOverflowMenuButton<_FinanceHeaderMenuAction>(
          key: FinanceView.phoneMoreMenuButtonKey,
          tooltip: 'More',
          onSelected: (_FinanceHeaderMenuAction action) {
            switch (action) {
              case _FinanceHeaderMenuAction.searchTransactions:
                _requestTransactionsSearch();
              case _FinanceHeaderMenuAction.financeTools:
                _openPhoneMore();
              case _FinanceHeaderMenuAction.moreSettings:
                widget.onOpenMore?.call();
            }
          },
          itemBuilder: (BuildContext menuCtx) {
            final menuSemantic = menuCtx.daywellColors;
            Widget buildMenuRow(IconData icon, String label) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: DaywellIconSize.sm,
                    color: menuSemantic.labelSecondary,
                  ),
                  SizedBox(width: metrics.spacingSm),
                  Flexible(
                    child: Text(
                      label,
                      style: DaywellTypography.subhead(
                        color: menuSemantic.labelPrimary,
                      ),
                    ),
                  ),
                ],
              );
            }

            return <PopupMenuEntry<_FinanceHeaderMenuAction>>[
              if (canSearchTransactions)
                PopupMenuItem<_FinanceHeaderMenuAction>(
                  value: _FinanceHeaderMenuAction.searchTransactions,
                  height: metrics.minTouchTarget,
                  child: buildMenuRow(
                    DaywellIcons.search,
                    'Search transactions',
                  ),
                ),
              PopupMenuItem<_FinanceHeaderMenuAction>(
                value: _FinanceHeaderMenuAction.financeTools,
                height: metrics.minTouchTarget,
                child: buildMenuRow(
                  DaywellIcons.dashboard,
                  'Finance Tools',
                ),
              ),
              if (widget.onOpenMore != null)
                PopupMenuItem<_FinanceHeaderMenuAction>(
                  value: _FinanceHeaderMenuAction.moreSettings,
                  height: metrics.minTouchTarget,
                  child: buildMenuRow(
                    DaywellIcons.navMoreSelected,
                    'More & Settings',
                  ),
                ),
            ];
          },
        ),
      ];
    }

    return <Widget>[
      if (canSearchTransactions)
        DaywellIconButton(
          key: FinanceView.wideSearchButtonKey,
          icon: DaywellIcons.search,
          tooltip: 'Search transactions',
          semanticLabel: 'Search transactions',
          foregroundColor: semantic.labelPrimary,
          onPressed: _requestTransactionsSearch,
        ),
      if (widget.onOpenMore != null)
        DaywellIconButton(
          key: FinanceView.moreSettingsButtonKey,
          icon: DaywellIcons.navMoreSelected,
          tooltip: 'More & Settings',
          semanticLabel: 'Open More and Settings',
          foregroundColor: semantic.labelSecondary,
          onPressed: widget.onOpenMore,
        ),
    ];
  }

  Widget _buildPhoneHeader(
    BuildContext scopedContext,
    FinanceModuleState financeState,
    FinanceDestination activeDestination,
  ) {
    final primarySection =
        financePrimarySectionForDestination(activeDestination);
    final bool isPrimaryView = !_showingPhoneMore && primarySection != null;

    if (!isPrimaryView && !_showingPhoneMore) {
      return DaywellNavBar.finance(
        leading: DaywellIconButton(
          key: FinanceView.phoneBackButtonKey,
          icon: DaywellIcons.back,
          tooltip: 'Back',
          semanticLabel: _moreReturnAnchorLength != null
              ? 'Back to Finance Tools'
              : 'Back',
          onPressed: () => unawaited(_handleModuleBack()),
        ),
        title: _titleForDestination(activeDestination),
        actions: _buildTrailingActionBar(
          scopedContext,
          financeState: financeState,
          activeDestination: activeDestination,
          includePrimaryHeaderActions: false,
        ),
      );
    }

    final semantic = scopedContext.daywellColors;
    final String headerTitle = _showingPhoneMore ? 'Finance Tools' : 'Finance';

    return DaywellNavBar.finance(
      largeTitle: false,
      leading: _showingPhoneMore
          ? DaywellIconButton(
              key: FinanceView.phoneBackButtonKey,
              icon: DaywellIcons.back,
              tooltip: 'Back',
              semanticLabel: 'Back to ${primarySection?.label ?? 'Finance'}',
              onPressed: () => unawaited(_handleModuleBack()),
            )
          : null,
      titleWidget: Semantics(
        header: true,
        child: Text(
          headerTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.title2(
            color: semantic.labelPrimary,
          ).copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      actions: _buildTrailingActionBar(
        scopedContext,
        financeState: financeState,
        activeDestination: activeDestination,
        includePrimaryHeaderActions: !_showingPhoneMore,
      ),
      bottom: (!_showingPhoneMore && primarySection != null)
          ? FinancePhoneSectionControl(
              selectedSection: primarySection,
              onSectionSelected: _selectPrimarySection,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.effectiveController;
    final financeState = ctrl.state;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double? adaptiveToolbarHeight = textScale > 1.3
        ? (kToolbarHeight * textScale.clamp(1.0, 1.85)).ceilToDouble()
        : null;

    final status = financeState.isLoading
        ? DaywellContentStatus.loading
        : DaywellContentStatus.content;

    final activeDestination = _destinationHistory.current;
    final showLegacyArchive = financeState.hasLegacyNonEtbRecords ||
        activeDestination == FinanceDestination.legacyArchive;
    final counts = <FinanceDestination, int>{
      FinanceDestination.smsDrafts: financeState.pendingSmsDraftCount,
      FinanceDestination.billsCommitments:
          financeState.pendingCommitments.length,
      if (showLegacyArchive)
        FinanceDestination.legacyArchive: financeState.legacyNonEtbEntryCount,
    };

    Widget buildNavPanel() {
      return FinanceWorkspaceNavPanel(
        selectedDestination: activeDestination,
        counts: counts,
        showLegacyArchive: showLegacyArchive,
        showCloseButton: false,
        onDestinationSelected: (destination) => _selectDestination(
          destination,
          resetPhoneMoreAnchor: true,
        ),
      );
    }

    return FinanceThemeScope(
      child: ScaffoldMessenger(
        child: Builder(
          builder: (scopedContext) {
            final semantic = scopedContext.daywellColors;
            final metrics = scopedContext.daywellMetrics;
            final hairline = scopedContext.daywellHairline;

            return LayoutBuilder(
              builder: (context, viewportConstraints) {
                final double viewportWidth = viewportConstraints.maxWidth;
                final bool isWideLayout =
                    viewportWidth >= SharedDesignTokens.breakpointExpanded;
                _lastViewportWasWide = isWideLayout;

                final bool isSidebarCollapsed =
                    _userSidebarCollapsedOverride ?? false;
                final bool showInlineSidebar = financeState.isSetupCompleted &&
                    isWideLayout &&
                    !isSidebarCollapsed;
                final bool usePhoneHeader =
                    financeState.isSetupCompleted && !isWideLayout;

                final bool hasPeopleBack =
                    activeDestination == FinanceDestination.debtsParties &&
                        (_peopleBackHandler?.hasBackTarget() ?? false);
                final bool hasBackTarget =
                    (!isWideLayout && _showingPhoneMore) ||
                        _destinationHistory.canPop ||
                        hasPeopleBack;
                final bool canHandleStandaloneBack =
                    widget.shellController == null &&
                        financeState.isSetupCompleted &&
                        hasBackTarget;

                final Widget scaffold = Scaffold(
                  appBar: usePhoneHeader
                      ? null
                      : AppBar(
                          toolbarHeight: adaptiveToolbarHeight,
                          automaticallyImplyLeading: false,
                          backgroundColor: semantic.groupedBackground,
                          foregroundColor: semantic.labelPrimary,
                          surfaceTintColor: Colors.transparent,
                          elevation: 0,
                          scrolledUnderElevation: 0,
                          shape: Border(
                            bottom: BorderSide(
                              color: semantic.separator,
                              width: hairline,
                            ),
                          ),
                          leading: financeState.isSetupCompleted
                              ? DaywellIconButton(
                                  key: FinanceView.navToggleButtonKey,
                                  icon: showInlineSidebar
                                      ? DaywellIcons.menuOpen
                                      : DaywellIcons.menu,
                                  tooltip: showInlineSidebar
                                      ? 'Collapse sidebar'
                                      : 'Expand sidebar',
                                  semanticLabel: showInlineSidebar
                                      ? 'Collapse Finance workspace sidebar'
                                      : 'Expand Finance workspace sidebar',
                                  onPressed: () {
                                    setState(() {
                                      _userSidebarCollapsedOverride =
                                          !isSidebarCollapsed;
                                    });
                                  },
                                )
                              : null,
                          title: Text(
                            financeState.isSetupCompleted
                                ? _titleForDestination(activeDestination)
                                : 'Finance',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.title3(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                          actions: [
                            if (financeState.isSetupCompleted &&
                                _isTransactionsDestination(activeDestination))
                              DaywellIconButton(
                                key: FinanceView.wideSearchButtonKey,
                                icon: DaywellIcons.search,
                                tooltip: 'Search transactions',
                                semanticLabel: 'Search transactions',
                                foregroundColor: semantic.labelPrimary,
                                onPressed: _requestTransactionsSearch,
                              ),
                            if (financeState.isSetupCompleted &&
                                activeDestination ==
                                    FinanceDestination.accounts)
                              DaywellIconButton(
                                key: FinanceView.accountManagementButtonKey,
                                icon: DaywellIcons.settings,
                                tooltip: 'Account Management',
                                semanticLabel: 'Open Account Management',
                                foregroundColor: semantic.labelSecondary,
                                onPressed: () =>
                                    _openAccountManagement(scopedContext),
                              ),
                            if (widget.onOpenMore != null)
                              DaywellIconButton(
                                key: FinanceView.moreSettingsButtonKey,
                                icon: DaywellIcons.navMoreSelected,
                                tooltip: 'More & Settings',
                                semanticLabel: 'Open More and Settings',
                                foregroundColor: semantic.labelSecondary,
                                onPressed: widget.onOpenMore,
                              ),
                          ],
                        ),
                  body: DaywellContentState.finance(
                    status: status,
                    loadingLabel: 'Loading double-entry ledger...',
                    contentBuilder: (ctx) {
                      if (!financeState.isSetupCompleted) {
                        return FinanceSetupWizard(
                          key: _setupWizardKey,
                          controller: ctrl,
                        );
                      }

                      final showPhoneMore = !isWideLayout && _showingPhoneMore;
                      final Widget activeBody = showPhoneMore
                          ? FinancePhoneMoreScreen(
                              financeState: financeState,
                              showLegacyArchive: showLegacyArchive,
                              onSelectDestination: _selectSecondaryFromMore,
                              onOpenAccountManagement: () =>
                                  _openAccountManagement(scopedContext),
                              onReopenSetup: () => unawaited(
                                _confirmAndReopenSetup(scopedContext),
                              ),
                              onResetTodayFinanceReview:
                                  widget.effectiveDailyRhythmController != null
                                      ? () => unawaited(
                                            _confirmAndResetTodayFinanceReview(
                                              scopedContext,
                                            ),
                                          )
                                      : null,
                            )
                          : FinanceWorkspaceContentHost(
                              controller: ctrl,
                              destination: activeDestination,
                              onSelectDestination: _selectDestination,
                              dailyRhythmController:
                                  widget.effectiveDailyRhythmController,
                              requestedShowVoidedNonce: _pendingShowVoidedNonce,
                              requestedTransactionInspect: activeDestination ==
                                      FinanceDestination.allTransactions
                                  ? _pendingTransactionInspect
                                  : null,
                              requestedSmsDraftInspect: activeDestination ==
                                      FinanceDestination.smsDrafts
                                  ? _pendingSmsDraftInspect
                                  : null,
                              requestedTransactionsSearchNonce:
                                  _isTransactionsDestination(activeDestination)
                                      ? _pendingTransactionsSearchNonce
                                      : null,
                              onTransactionsSearchHandled:
                                  _handleTransactionsSearchHandled,
                              requestedDailyReviewNonce: activeDestination ==
                                      FinanceDestination.allTransactions
                                  ? _pendingDailyReviewNonce
                                  : null,
                              onDailyReviewPopoverVisibilityChanged: widget
                                      .onDailyReviewPopoverVisibilityChanged ??
                                  widget.state
                                      ?.setDailyFinanceReviewPopoverVisible,
                              onInspectSmsDraft: _openSmsDraftDetail,
                              onOpenSmsImport: _openSmsImportScreen,
                              onOpenSmsReviewInTransactions:
                                  _openSmsReviewInTransactions,
                              showPeopleErrorBanner: false,
                              onRegisterPeopleBackHandler:
                                  _registerPeopleBackHandler,
                              onPeopleBackNavigationStateChanged:
                                  _onPeopleBackNavigationStateChanged,
                              requestedPeopleFocus: _pendingPeopleFocus,
                              onOpenPeopleBalances: _openPeopleBalances,
                              onOpenAccount: _openAccount,
                              selectedAccountId: _selectedAccountId,
                              onOpenAccountManagement: () =>
                                  _openAccountManagement(scopedContext),
                              onSelectedAccountChanged: (String accountId) {
                                if (_selectedAccountId != accountId) {
                                  setState(
                                    () => _selectedAccountId = accountId,
                                  );
                                }
                              },
                            );

                      final Widget mainContent = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (usePhoneHeader)
                            _buildPhoneHeader(
                              scopedContext,
                              financeState,
                              activeDestination,
                            ),
                          if (financeState.errorMessage != null)
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                metrics.spacingMd,
                                metrics.spacingSm,
                                metrics.spacingMd,
                                0,
                              ),
                              child: DaywellStatusBanner.finance(
                                title: 'Finance Action Error',
                                message:
                                    DaywellErrorState.sanitizeDisplayMessage(
                                  financeState.errorMessage!,
                                ),
                                tone: DaywellStatusTone.error,
                                actionLabel: 'Reload',
                                onActionPressed: ctrl.loadAll,
                                onDismiss: ctrl.clearError,
                              ),
                            ),
                          Expanded(child: activeBody),
                        ],
                      );

                      if (!showInlineSidebar) {
                        return mainContent;
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: FinanceWorkspaceNavPanel.sidebarWidth,
                            child: buildNavPanel(),
                          ),
                          VerticalDivider(
                            width: 1,
                            thickness: hairline,
                            color: semantic.separator,
                          ),
                          Expanded(child: mainContent),
                        ],
                      );
                    },
                  ),
                );

                if (widget.shellController != null) {
                  return scaffold;
                }
                return PopScope<Object?>(
                  canPop: !canHandleStandaloneBack,
                  onPopInvokedWithResult: (bool didPop, Object? _) {
                    if (!didPop) {
                      unawaited(_handleModuleBack());
                    }
                  },
                  child: scaffold,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

enum _FinanceHeaderMenuAction {
  searchTransactions,
  financeTools,
  moreSettings,
}

class _FinanceHeaderSmsButton extends StatelessWidget {
  final Key buttonKey;
  final Key badgeKey;
  final int pendingCount;
  final VoidCallback onPressed;

  const _FinanceHeaderSmsButton({
    required this.buttonKey,
    required this.badgeKey,
    required this.pendingCount,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final colorScheme = Theme.of(context).colorScheme;
    final bool showBadge = pendingCount > 0;
    final String badgeText = pendingCount > 99 ? '99+' : '$pendingCount';

    return Stack(
      clipBehavior: Clip.none,
      children: [
        DaywellIconButton(
          key: buttonKey,
          icon: DaywellIcons.sms,
          tooltip: showBadge ? 'SMS Inbox ($pendingCount)' : 'SMS Inbox',
          semanticLabel: showBadge
              ? 'SMS Inbox, $pendingCount awaiting review'
              : 'SMS Inbox',
          foregroundColor: semantic.labelPrimary,
          onPressed: onPressed,
        ),
        if (showBadge)
          PositionedDirectional(
            top: 4,
            end: 4,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Container(
                  key: badgeKey,
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.spacingXs,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.tint,
                    borderRadius:
                        BorderRadius.circular(metrics.smallRadius + 6),
                    border: Border.all(
                      color: semantic.groupedBackground,
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    badgeText,
                    style: DaywellTypography.caption2(
                      color: colorScheme.onPrimary,
                    ).copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
