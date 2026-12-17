import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../application/finance/finance_controller.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../app_state.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/finance/finance_workspace_content_host.dart';
import '../widgets/finance/finance_workspace_nav_panel.dart';
import '../widgets/shared_ui_widgets.dart';
import 'finance/finance_composer_sheet.dart';
import 'finance/finance_navigation.dart';
import 'finance/finance_setup_wizard.dart';
import 'finance/people_balances_workspace.dart'
    show PeopleBalancesBackHandler, PeopleBalancesFocusRequest;

/// Stage F11C redesigned Finance workspace shell integrating
/// [FinanceWorkspaceNavPanel], [FinanceDestinationHistory], and
/// [FinanceWorkspaceContentHost] with responsive wide-sidebar vs. mobile
/// drawer navigation.
class FinanceView extends StatefulWidget {
  static const Key navToggleButtonKey =
      ValueKey<String>('finance_nav_toggle_btn');
  static const Key recordButtonKey = ValueKey<String>('finance_record_btn');
  static const Key quickCaptureButtonKey =
      ValueKey<String>('finance_quick_capture_btn');
  static const Key moreSettingsButtonKey =
      ValueKey<String>('finance_more_settings_btn');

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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<FinanceSetupWizardState> _setupWizardKey =
      GlobalKey<FinanceSetupWizardState>();
  late final FinanceDestinationHistory _destinationHistory;
  bool? _userSidebarCollapsedOverride;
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
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    setState(() {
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
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    setState(() {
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

  void _selectDestination(
    FinanceDestination destination, {
    bool closeDrawer = false,
    bool preserveShowVoidedNonce = false,
    bool preservePeopleFocus = false,
    bool preserveTransactionInspect = false,
    bool preserveSmsDraftInspect = false,
  }) {
    if (closeDrawer && (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    final shouldUpdate = _destinationHistory.current != destination ||
        (!preserveShowVoidedNonce && _pendingShowVoidedNonce != null) ||
        (!preservePeopleFocus && _pendingPeopleFocus != null) ||
        (!preserveTransactionInspect && _pendingTransactionInspect != null) ||
        (!preserveSmsDraftInspect && _pendingSmsDraftInspect != null);
    if (!shouldUpdate) return;
    setState(() {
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
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      return true;
    }
    if (!widget.effectiveController.state.isSetupCompleted) {
      return _setupWizardKey.currentState?.handleBackStep() ?? false;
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
      _selectDestination(FinanceDestination.smsDrafts, closeDrawer: true);
    } else if (peopleFocusUpdated) {
      _lastHandledPeopleFocusNonce = widget.requestedPeopleFocus!.nonce;
      setState(() {
        _pendingShowVoidedNonce = null;
        _pendingTransactionInspect = null;
        _pendingPeopleFocus = widget.requestedPeopleFocus;
        _destinationHistory.record(FinanceDestination.debtsParties);
      });
      if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
        _scaffoldKey.currentState?.closeDrawer();
      }
    } else if (showVoidedUpdated) {
      _lastHandledShowVoidedNonce = widget.requestedShowVoidedNonce;
      setState(() {
        _pendingShowVoidedNonce = null;
        _pendingTransactionInspect = null;
        _destinationHistory.record(FinanceDestination.voidedEntries);
      });
      if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
        _scaffoldKey.currentState?.closeDrawer();
      }
    } else if (transactionInspectUpdated) {
      _lastHandledTransactionInspectNonce =
          widget.requestedTransactionInspect!.nonce;
      setState(() {
        _pendingShowVoidedNonce = null;
        _pendingPeopleFocus = null;
        _pendingTransactionInspect = widget.requestedTransactionInspect;
        _destinationHistory.resetTo(FinanceDestination.allTransactions);
      });
      if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
        _scaffoldKey.currentState?.closeDrawer();
      }
    } else if (requestedTabUpdated) {
      final target = resolveFinanceDestinationFromLegacyTabIndex(
        widget.requestedTab!.tabIndex,
      );
      _selectDestination(target, closeDrawer: true);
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

    Widget buildNavPanel({
      required bool showCloseButton,
      required bool closeOnSelect,
    }) {
      return FinanceWorkspaceNavPanel(
        selectedDestination: activeDestination,
        counts: counts,
        showLegacyArchive: showLegacyArchive,
        showCloseButton: showCloseButton,
        onClose: showCloseButton
            ? () => _scaffoldKey.currentState?.closeDrawer()
            : null,
        onDestinationSelected: (destination) => _selectDestination(
          destination,
          closeDrawer: closeOnSelect,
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
                final bool isSidebarCollapsed =
                    _userSidebarCollapsedOverride ?? false;
                final bool showInlineSidebar = financeState.isSetupCompleted &&
                    isWideLayout &&
                    !isSidebarCollapsed;

                final bool canHandleStandaloneBack =
                    widget.shellController == null &&
                        financeState.isSetupCompleted &&
                        (_destinationHistory.canPop ||
                            (activeDestination ==
                                    FinanceDestination.debtsParties &&
                                (_peopleBackHandler?.hasBackTarget() ??
                                    false)) ||
                            (_scaffoldKey.currentState?.isDrawerOpen ?? false));

                final Widget scaffold = Scaffold(
                  key: _scaffoldKey,
                  drawer: financeState.isSetupCompleted && !isWideLayout
                      ? Drawer(
                          width: (viewportWidth * 0.82)
                              .clamp(248.0, 304.0)
                              .toDouble(),
                          child: buildNavPanel(
                            showCloseButton: true,
                            closeOnSelect: true,
                          ),
                        )
                      : null,
                  appBar: AppBar(
                    toolbarHeight: adaptiveToolbarHeight,
                    automaticallyImplyLeading: false,
                    leading: financeState.isSetupCompleted
                        ? DaywellIconButton(
                            key: FinanceView.navToggleButtonKey,
                            icon: isWideLayout
                                ? (showInlineSidebar
                                    ? Icons.menu_open_rounded
                                    : Icons.menu_rounded)
                                : Icons.menu_rounded,
                            tooltip: isWideLayout
                                ? (showInlineSidebar
                                    ? 'Collapse sidebar'
                                    : 'Expand sidebar')
                                : 'Open workspace navigation',
                            semanticLabel: isWideLayout
                                ? (showInlineSidebar
                                    ? 'Collapse Finance workspace sidebar'
                                    : 'Expand Finance workspace sidebar')
                                : 'Open Finance workspace navigation',
                            onPressed: () {
                              if (isWideLayout) {
                                setState(() {
                                  _userSidebarCollapsedOverride =
                                      !isSidebarCollapsed;
                                });
                              } else {
                                _scaffoldKey.currentState?.openDrawer();
                              }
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
                  body: DaywellContentState(
                    status: status,
                    loadingLabel: 'Loading double-entry ledger...',
                    contentBuilder: (ctx) {
                      if (!financeState.isSetupCompleted) {
                        return FinanceSetupWizard(
                          key: _setupWizardKey,
                          controller: ctrl,
                        );
                      }

                      final Widget mainContent = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (financeState.errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                SharedDesignTokens.spacingMd,
                                SharedDesignTokens.spacingSm,
                                SharedDesignTokens.spacingMd,
                                0,
                              ),
                              child: DaywellStatusBanner(
                                title: 'Finance Action Error',
                                message: financeState.errorMessage!,
                                tone: DaywellStatusTone.error,
                                actionLabel: 'Reload',
                                onActionPressed: ctrl.loadAll,
                                onDismiss: ctrl.clearError,
                              ),
                            ),
                          Expanded(
                            child: FinanceWorkspaceContentHost(
                              controller: ctrl,
                              destination: activeDestination,
                              onSelectDestination: _selectDestination,
                              dailyRhythmController:
                                  widget.effectiveDailyRhythmController,
                              requestedShowVoidedNonce:
                                  _pendingShowVoidedNonce,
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
                            ),
                          ),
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
                            child: buildNavPanel(
                              showCloseButton: false,
                              closeOnSelect: false,
                            ),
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
