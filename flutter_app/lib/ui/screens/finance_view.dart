import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../application/finance/finance_controller.dart';
import '../../application/finance/finance_state.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../app_state.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/finance/finance_modal_theme.dart';
import '../widgets/finance/finance_phone_navigation.dart';
import '../widgets/finance/finance_workspace_content_host.dart';
import '../widgets/finance/finance_workspace_nav_panel.dart';
import '../widgets/shared_ui_widgets.dart';
import 'finance/finance_composer_sheet.dart';
import 'finance/finance_navigation.dart';
import 'finance/finance_setup_wizard.dart';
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

  final AppStateManager? state;
  final FinanceController? controller;
  final DailyRhythmController? dailyRhythmController;
  final DaywellShellController? shellController;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;
  final ({int tabIndex, int nonce})? requestedTab;
  final int? requestedShowVoidedNonce;
  final int? requestedSmsDraftsNonce;
  final ({String entryId, int nonce})? requestedTransactionInspect;
  final PeopleBalancesFocusRequest? requestedPeopleFocus;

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
    this.requestedTransactionInspect,
    this.requestedPeopleFocus,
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
  int _smsDraftInspectNonce = 0;
  PeopleBalancesBackHandler? _peopleBackHandler;
  PeopleBalancesFocusRequest? _pendingPeopleFocus;
  int _peopleFocusNonce = 0;
  int? _lastHandledPeopleFocusNonce;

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
      return FinanceDestination.smsDrafts;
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
      _peopleFocusNonce += 1;
      _pendingPeopleFocus = (
        partyId: partyId,
        debtId: debtId,
        nonce: _peopleFocusNonce,
      );
      _pendingShowVoidedNonce = null;
      _pendingTransactionInspect = null;
      _destinationHistory.record(FinanceDestination.debtsParties);
    });
  }

  void _openSmsDraftDetail(String draftId) {
    setState(() {
      _showingPhoneMore = false;
      _smsDraftInspectNonce += 1;
      _pendingSmsDraftInspect = (
        draftId: draftId,
        nonce: _smsDraftInspectNonce,
      );
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _destinationHistory.record(FinanceDestination.smsDrafts);
    });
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
        _pendingSmsDraftInspect == null) {
      return;
    }
    setState(() {
      _showingPhoneMore = false;
      _moreReturnAnchorLength = null;
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
      _destinationHistory.resetTo(section.destination);
    });
  }

  void _openPhoneMore() {
    if (_showingPhoneMore) return;
    setState(() {
      _showingPhoneMore = true;
      _moreReturnAnchorLength = null;
    });
  }

  void _selectSecondaryFromMore(FinanceDestination destination) {
    final anchorLength = _destinationHistory.entries.length;
    setState(() {
      _showingPhoneMore = false;
      _pendingShowVoidedNonce = null;
      _pendingPeopleFocus = null;
      _pendingTransactionInspect = null;
      _pendingSmsDraftInspect = null;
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
        (!preserveSmsDraftInspect && _pendingSmsDraftInspect != null);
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
    final requestedTabUpdated = widget.requestedTab != null &&
        widget.requestedTab != oldWidget.requestedTab;

    if (smsDraftsUpdated) {
      _lastHandledSmsDraftsNonce = widget.requestedSmsDraftsNonce;
      _selectDestination(
        FinanceDestination.smsDrafts,
        resetPhoneMoreAnchor: true,
      );
    } else if (peopleFocusUpdated) {
      _lastHandledPeopleFocusNonce = widget.requestedPeopleFocus!.nonce;
      setState(() {
        _showingPhoneMore = false;
        _moreReturnAnchorLength = null;
        _pendingShowVoidedNonce = null;
        _pendingTransactionInspect = null;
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
        _pendingTransactionInspect = widget.requestedTransactionInspect;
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
    BuildContext scopedContext,
    FinanceController ctrl, {
    required bool includePhoneMore,
    required int pendingSmsCount,
  }) {
    final semantic = scopedContext.daywellColors;
    final metrics = scopedContext.daywellMetrics;
    final colorScheme = Theme.of(scopedContext).colorScheme;

    return <Widget>[
      if (includePhoneMore)
        Semantics(
          button: true,
          label: pendingSmsCount > 0
              ? 'More Finance sections, $pendingSmsCount pending SMS drafts'
              : 'More Finance sections',
          child: Material(
            color: semantic.groupedSecondaryBackground,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            child: InkWell(
              key: FinanceView.phoneMoreButtonKey,
              borderRadius: BorderRadius.circular(metrics.smallRadius),
              onTap: _openPhoneMore,
              child: Container(
                constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingXs,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(metrics.smallRadius),
                  border: Border.all(
                    color: semantic.separator,
                    width: scopedContext.daywellHairline,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      DaywellIcons.moreActions,
                      size: DaywellIconSize.sm,
                      color: semantic.tint,
                    ),
                    SizedBox(width: metrics.spacingXs),
                    Text(
                      'More',
                      style: DaywellTypography.subhead(
                        color: semantic.tint,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      DaywellButton(
        key: FinanceView.recordButtonKey,
        label: '+ Record',
        size: DaywellButtonSize.compact,
        onPressed: () => FinanceComposerSheet.show(
          scopedContext,
          controller: ctrl,
        ),
      ),
      if (widget.onOpenQuickCapture != null)
        DaywellIconButton(
          key: FinanceView.quickCaptureButtonKey,
          icon: DaywellIcons.quickCapture,
          tooltip: 'Quick Capture',
          semanticLabel: 'Open Quick Capture',
          foregroundColor: colorScheme.primary,
          onPressed: widget.onOpenQuickCapture,
        ),
      if (widget.onOpenMore != null)
        DaywellIconButton(
          key: FinanceView.moreSettingsButtonKey,
          icon: DaywellIcons.navMoreSelected,
          tooltip: 'More & Settings',
          semanticLabel: 'Open More and Settings',
          onPressed: widget.onOpenMore,
        ),
    ];
  }

  Widget _buildPhoneHeader(
    BuildContext scopedContext,
    FinanceController ctrl,
    FinanceModuleState financeState,
    FinanceDestination activeDestination,
  ) {
    final semantic = scopedContext.daywellColors;
    final metrics = scopedContext.daywellMetrics;
    final hairline = scopedContext.daywellHairline;
    final primarySection =
        financePrimarySectionForDestination(activeDestination);
    final bool isPrimaryView = !_showingPhoneMore && primarySection != null;

    if (!isPrimaryView && !_showingPhoneMore) {
      // Secondary destination bar: Back button, destination title, + Record & shell actions
      return Material(
        color: semantic.groupedBackground,
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  metrics.spacingXs,
                  metrics.spacingXs,
                  metrics.spacingSm,
                  metrics.spacingXs,
                ),
                child: ConstrainedBox(
                  constraints:
                      BoxConstraints(minHeight: metrics.minTouchTarget),
                  child: Row(
                    children: [
                      DaywellIconButton(
                        key: FinanceView.phoneBackButtonKey,
                        icon: DaywellIcons.back,
                        tooltip: 'Back',
                        semanticLabel: _moreReturnAnchorLength != null
                            ? 'Back to More'
                            : 'Back',
                        onPressed: () => unawaited(_handleModuleBack()),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            _titleForDestination(activeDestination),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.headline(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      SizedBox(width: metrics.spacingXs),
                      Flexible(
                        flex: 0,
                        child: Wrap(
                          spacing: metrics.spacingXs,
                          runSpacing: metrics.spacingXs,
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: _buildTrailingActionBar(
                            scopedContext,
                            ctrl,
                            includePhoneMore: false,
                            pendingSmsCount: financeState.pendingSmsDraftCount,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(
                height: hairline,
                thickness: hairline,
                color: semantic.separator,
              ),
            ],
          ),
        ),
      );
    }

    // Large Title Header for Primary Sections & Dedicated `More` Screen
    return Material(
      color: semantic.groupedBackground,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                _showingPhoneMore
                    ? metrics.spacingXs
                    : metrics.screenMarginHorizontal,
                metrics.spacingXs,
                metrics.screenMarginHorizontal,
                metrics.spacingXxs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_showingPhoneMore)
                    DaywellIconButton(
                      key: FinanceView.phoneBackButtonKey,
                      icon: DaywellIcons.back,
                      tooltip: 'Back',
                      semanticLabel:
                          'Back to ${primarySection?.label ?? 'Finance'}',
                      onPressed: () => unawaited(_handleModuleBack()),
                    ),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Wrap(
                        spacing: metrics.spacingXs,
                        runSpacing: metrics.spacingXs,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: _buildTrailingActionBar(
                          scopedContext,
                          ctrl,
                          includePhoneMore: !_showingPhoneMore,
                          pendingSmsCount: financeState.pendingSmsDraftCount,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingXxs,
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  _showingPhoneMore ? 'More' : 'Finance',
                  style: DaywellTypography.largeTitle(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            if (!_showingPhoneMore && primarySection != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  metrics.screenMarginHorizontal,
                  0,
                  metrics.screenMarginHorizontal,
                  metrics.spacingCompact,
                ),
                child: FinancePhoneSectionControl(
                  selectedSection: primarySection,
                  onSectionSelected: _selectPrimarySection,
                ),
              ),
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator,
            ),
          ],
        ),
      ),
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
            final theme = Theme.of(scopedContext);
            final colorScheme = theme.colorScheme;
            final textTheme = theme.textTheme;
            final semantic = scopedContext.daywellColors;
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
                          leading: financeState.isSetupCompleted
                              ? DaywellIconButton(
                                  key: FinanceView.navToggleButtonKey,
                                  icon: showInlineSidebar
                                      ? Icons.menu_open_rounded
                                      : Icons.menu_rounded,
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
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          actions: [
                            if (financeState.isSetupCompleted)
                              Padding(
                                padding: const EdgeInsets.only(
                                  right: SharedDesignTokens.spacingSm,
                                ),
                                child: DaywellButton(
                                  key: FinanceView.recordButtonKey,
                                  label: '+ Record',
                                  size: DaywellButtonSize.compact,
                                  onPressed: () => FinanceComposerSheet.show(
                                    scopedContext,
                                    controller: ctrl,
                                  ),
                                ),
                              ),
                            if (widget.onOpenQuickCapture != null)
                              DaywellIconButton(
                                key: FinanceView.quickCaptureButtonKey,
                                icon: Icons.flash_on_rounded,
                                tooltip: 'Quick Capture',
                                semanticLabel: 'Open Quick Capture',
                                foregroundColor: colorScheme.primary,
                                onPressed: widget.onOpenQuickCapture,
                              ),
                            if (widget.onOpenMore != null)
                              DaywellIconButton(
                                key: FinanceView.moreSettingsButtonKey,
                                icon: Icons.tune_rounded,
                                tooltip: 'More & Settings',
                                semanticLabel: 'Open More and Settings',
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
                              onReopenSetup: () => unawaited(
                                _confirmAndReopenSetup(scopedContext),
                              ),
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
                              onInspectSmsDraft: _openSmsDraftDetail,
                              showPeopleErrorBanner: false,
                              onRegisterPeopleBackHandler:
                                  _registerPeopleBackHandler,
                              onPeopleBackNavigationStateChanged:
                                  _onPeopleBackNavigationStateChanged,
                              requestedPeopleFocus: _pendingPeopleFocus,
                              onOpenPeopleBalances: _openPeopleBalances,
                            );

                      final Widget mainContent = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (usePhoneHeader)
                            _buildPhoneHeader(
                              scopedContext,
                              ctrl,
                              financeState,
                              activeDestination,
                            ),
                          if (financeState.errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                SharedDesignTokens.spacingMd,
                                SharedDesignTokens.spacingSm,
                                SharedDesignTokens.spacingMd,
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
                            color: semantic.divider,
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
