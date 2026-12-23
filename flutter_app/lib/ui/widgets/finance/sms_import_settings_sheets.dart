import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/interfaces/platform_service_interfaces.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Opens the focused single-selection provider filter action sheet.
Future<({bool applied, SmsProvider? provider})?> showSmsProviderFilterSheet({
  required BuildContext context,
  required SmsProvider? currentProvider,
}) {
  return showDaywellActionSheet<({bool applied, SmsProvider? provider})>(
    context: context,
    useFinanceTheme: true,
    title: 'Filter by Provider',
    actions: [
      DaywellMenuAction(
        value: (applied: true, provider: null),
        label: 'All Providers',
        selected: currentProvider == null,
      ),
      DaywellMenuAction(
        value: (applied: true, provider: SmsProvider.cbe),
        label: 'CBE',
        selected: currentProvider == SmsProvider.cbe,
      ),
      DaywellMenuAction(
        value: (applied: true, provider: SmsProvider.telebirr),
        label: 'Telebirr',
        selected: currentProvider == SmsProvider.telebirr,
      ),
      DaywellMenuAction(
        value: (applied: true, provider: SmsProvider.boa),
        label: 'Bank of Abyssinia (BOA)',
        selected: currentProvider == SmsProvider.boa,
      ),
    ],
  );
}

/// Opens the focused Import & Scan sheet for SMS Inbox (Stage 2B, ADR-021).
///
/// Reuses existing [FinanceController] scan and paste logic without
/// duplicating parser or permission policy.
Future<void> showSmsImportAndScanSheet({
  required BuildContext context,
  required FinanceController controller,
  required VoidCallback onImportedNeedsReview,
  required VoidCallback onImportedNotices,
}) {
  return showDaywellSheet<void>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    scrollableBuilder: (sheetContext, scrollController) {
      return _SmsImportAndScanSheetBody(
        controller: controller,
        scrollController: scrollController,
        onImportedNeedsReview: onImportedNeedsReview,
        onImportedNotices: onImportedNotices,
      );
    },
  );
}

/// Opens the dedicated SMS Settings sheet containing Android permissions,
/// WorkManager daily scan toggle, checkpoints, last scan result, and sender
/// aliases (Stage 2B, ADR-021).
Future<void> showSmsSettingsSheet({
  required BuildContext context,
  required FinanceController controller,
}) {
  return showDaywellSheet<void>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    scrollableBuilder: (sheetContext, scrollController) {
      return _SmsSettingsSheetBody(
        controller: controller,
        scrollController: scrollController,
      );
    },
  );
}

List<String> _splitBatchSmsMessages(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (normalized.isEmpty) return const [];
  return normalized
      .split(RegExp(r'\n\s*---+\s*\n|\n\s*\n+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
}

String _formatUtcAddisLabel(DateTime? utc) {
  if (utc == null) return 'Never';
  final addis = LocalDateTime.fromUtcInstant(utc);
  final hh = addis.hour.toString().padLeft(2, '0');
  final mm = addis.minute.toString().padLeft(2, '0');
  return '${addis.date.toIsoString()} · $hh:$mm EAT';
}

(String, DaywellStatusTone) _permissionBadgeFor(
  DeviceSmsPermissionStatus status, {
  required String grantedLabel,
}) {
  return switch (status) {
    DeviceSmsPermissionStatus.granted => (
        grantedLabel,
        DaywellStatusTone.success
      ),
    DeviceSmsPermissionStatus.denied ||
    DeviceSmsPermissionStatus.permanentlyDenied =>
      ('Denied', DaywellStatusTone.warning),
    DeviceSmsPermissionStatus.notRequested => (
        'Not Set',
        DaywellStatusTone.info
      ),
    DeviceSmsPermissionStatus.unavailable => (
        'Unavailable',
        DaywellStatusTone.info
      ),
  };
}

class _SmsImportAndScanSheetBody extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final VoidCallback onImportedNeedsReview;
  final VoidCallback onImportedNotices;

  const _SmsImportAndScanSheetBody({
    required this.controller,
    required this.scrollController,
    required this.onImportedNeedsReview,
    required this.onImportedNotices,
  });

  @override
  State<_SmsImportAndScanSheetBody> createState() =>
      _SmsImportAndScanSheetBodyState();
}

class _SmsImportAndScanSheetBodyState
    extends State<_SmsImportAndScanSheetBody> {
  final TextEditingController _pasteCtrl = TextEditingController();
  SmsProvider? _providerHint;
  SmsImportBatchResult? _lastImportResult;
  String? _error;
  bool _isBusy = false;

  @override
  void dispose() {
    _pasteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final permission = state.smsPermissionStatus;
        final busy = _isBusy || state.isSmsScanning;
        final canScanNow = permission == DeviceSmsPermissionStatus.granted;
        final needsReadPermission =
            permission == DeviceSmsPermissionStatus.notRequested;
        final readDenied = permission == DeviceSmsPermissionStatus.denied ||
            permission == DeviceSmsPermissionStatus.permanentlyDenied;
        final lastScan = state.lastSmsScanResult;

        return ListView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXs,
            metrics.screenMarginHorizontal,
            metrics.spacingLg,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Import & Scan',
                    style: DaywellTypography.title3(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            SizedBox(height: metrics.spacingCompact),
            if (_error != null) ...[
              DaywellStatusBanner.finance(
                tone: DaywellStatusTone.error,
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
              SizedBox(height: metrics.spacingCompact),
            ],
            DaywellGroupedSection.finance(
              title: 'Device Inbox',
              children: [
                Padding(
                  padding: EdgeInsets.all(metrics.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (canScanNow)
                        DaywellButton.finance(
                          label: state.isSmsScanning
                              ? 'Scanning SMS Inbox...'
                              : 'Scan Inbox Now',
                          leadingIcon: DaywellIcons.sync,
                          variant: DaywellFinanceButtonVariant.filled,
                          fullWidth: true,
                          isLoading: busy,
                          enabled: !busy,
                          onPressed: () async {
                            setState(() => _error = null);
                            await widget.controller.scanSmsInboxNow();
                          },
                        )
                      else if (needsReadPermission)
                        DaywellButton.finance(
                          label: 'Allow SMS Inbox Reading',
                          leadingIcon: DaywellIcons.shield,
                          variant: DaywellFinanceButtonVariant.tinted,
                          fullWidth: true,
                          isLoading: busy,
                          enabled: !busy,
                          onPressed: () async {
                            setState(() => _error = null);
                            await widget.controller
                                .requestSmsPermissionAndScan();
                          },
                        )
                      else if (readDenied) ...[
                        const DaywellStatusBanner.financeCompact(
                          tone: DaywellStatusTone.warning,
                          message:
                              'SMS inbox access is off. Re-enable it in SMS Settings or paste alerts below.',
                        ),
                        SizedBox(height: metrics.spacingSm),
                        DaywellButton.finance(
                          label: 'Open App Settings',
                          leadingIcon: DaywellIcons.settings,
                          variant: DaywellFinanceButtonVariant.gray,
                          fullWidth: true,
                          enabled: !busy,
                          onPressed: () async {
                            await widget.controller.openSmsPermissionSettings();
                          },
                        ),
                      ] else
                        Text(
                          'Automatic SMS scanning is available on Android builds. Paste bank alerts below anytime.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        ),
                      if (lastScan != null && lastScan.executed) ...[
                        SizedBox(height: metrics.spacingSm),
                        DaywellStatusBanner.finance(
                          tone: lastScan.importedCount > 0
                              ? DaywellStatusTone.success
                              : DaywellStatusTone.info,
                          message: lastScan.trigger ==
                                  SmsScanTrigger.incomingBroadcast
                              ? 'Incoming SMS check: ${lastScan.importedCount} ready · ${lastScan.unrecognizedCount} notices · ${lastScan.duplicateCount} duplicates · ${lastScan.ignoredCount} ignored.'
                              : 'Scan read ${lastScan.scannedMessageCount} SMS · ${lastScan.importedCount} ready · ${lastScan.unrecognizedCount} notices · ${lastScan.duplicateCount} duplicates · ${lastScan.ignoredCount} ignored.',
                        ),
                      ] else if (lastScan != null &&
                          lastScan.errorMessage != null) ...[
                        SizedBox(height: metrics.spacingSm),
                        DaywellStatusBanner.finance(
                          tone: DaywellStatusTone.error,
                          message: lastScan.errorMessage!,
                        ),
                      ],
                    ],
                  ),
                ),
                DaywellListRow(
                  leadingIcon: DaywellIcons.settings,
                  title: 'SMS Settings',
                  subtitle: 'Permissions, daily scan, checkpoints & aliases',
                  showChevron: true,
                  onTap: () => showSmsSettingsSheet(
                    context: context,
                    controller: widget.controller,
                  ),
                ),
              ],
            ),
            SizedBox(height: metrics.spacingLg),
            DaywellGroupedSection.finance(
              title: 'Paste SMS Message(s)',
              children: [
                Padding(
                  padding: EdgeInsets.all(metrics.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellDropdownField<SmsProvider?>.finance(
                        label: 'Provider Hint',
                        value: _providerHint,
                        items: const [
                          DropdownMenuItem<SmsProvider?>(
                            value: null,
                            child: Text('Auto-detect (CBE / Telebirr / BOA)'),
                          ),
                          DropdownMenuItem<SmsProvider?>(
                            value: SmsProvider.cbe,
                            child: Text('CBE'),
                          ),
                          DropdownMenuItem<SmsProvider?>(
                            value: SmsProvider.telebirr,
                            child: Text('Telebirr'),
                          ),
                          DropdownMenuItem<SmsProvider?>(
                            value: SmsProvider.boa,
                            child: Text('Bank of Abyssinia (BOA)'),
                          ),
                        ],
                        onChanged: (SmsProvider? val) =>
                            setState(() => _providerHint = val),
                      ),
                      SizedBox(height: metrics.spacingSm),
                      DaywellTextField.finance(
                        controller: _pasteCtrl,
                        label: 'Paste SMS Message(s)',
                        hintText:
                            'Paste CBE, Telebirr, or BOA SMS text. Separate multiple messages with a blank line or ---',
                        maxLines: 4,
                        minLines: 3,
                      ),
                      SizedBox(height: metrics.spacingCompact),
                      DaywellButton.finance(
                        label: 'Import as Drafts',
                        leadingIcon: DaywellIcons.sms,
                        variant: DaywellFinanceButtonVariant.filled,
                        fullWidth: true,
                        isLoading: _isBusy,
                        enabled: !_isBusy,
                        onPressed: () async {
                          final msgs = _splitBatchSmsMessages(_pasteCtrl.text);
                          if (msgs.isEmpty) {
                            setState(() {
                              _error =
                                  'Paste one or more CBE, Telebirr, or BOA SMS messages first.';
                            });
                            return;
                          }
                          setState(() {
                            _isBusy = true;
                            _error = null;
                          });
                          final res = await widget.controller.importSmsMessages(
                            rawMessages: msgs,
                            providerHint: _providerHint,
                          );
                          if (!mounted) return;
                          setState(() {
                            _isBusy = false;
                            _lastImportResult = res;
                            if (res == null) {
                              _error = widget.controller.state.errorMessage ??
                                  'Failed to import SMS messages.';
                            } else {
                              _pasteCtrl.clear();
                              if (res.importedCount > 0) {
                                widget.onImportedNeedsReview();
                              } else if (res.unrecognizedCount > 0) {
                                widget.onImportedNotices();
                              }
                            }
                          });
                        },
                      ),
                      if (_lastImportResult != null) ...[
                        SizedBox(height: metrics.spacingSm),
                        DaywellStatusBanner.finance(
                          tone: _lastImportResult!.importedCount > 0
                              ? DaywellStatusTone.success
                              : DaywellStatusTone.info,
                          message:
                              '${_lastImportResult!.importedCount} added to Needs Review · ${_lastImportResult!.unrecognizedCount} notices · ${_lastImportResult!.duplicateCount} duplicates skipped · ${_lastImportResult!.ignoredCount} ignored.',
                          onDismiss: () =>
                              setState(() => _lastImportResult = null),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SmsSettingsSheetBody extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;

  const _SmsSettingsSheetBody({
    required this.controller,
    required this.scrollController,
  });

  @override
  State<_SmsSettingsSheetBody> createState() => _SmsSettingsSheetBodyState();
}

class _SmsSettingsSheetBodyState extends State<_SmsSettingsSheetBody> {
  final TextEditingController _aliasSenderCtrl = TextEditingController();
  SmsProvider _aliasProvider = SmsProvider.cbe;
  String? _error;

  @override
  void dispose() {
    _aliasSenderCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final permission = state.smsPermissionStatus;
        final receivePermission = state.smsReceivePermissionStatus;
        final checkpoint = state.smsScanCheckpoint;
        final lastScan = state.lastSmsScanResult;
        final aliases = checkpoint.senderAliases;
        final busy = state.isSmsScanning;

        final bothUnavailable =
            permission == DeviceSmsPermissionStatus.unavailable &&
                receivePermission == DeviceSmsPermissionStatus.unavailable;
        final isReadDenied = permission == DeviceSmsPermissionStatus.denied ||
            permission == DeviceSmsPermissionStatus.permanentlyDenied;
        final isReceiveNotRequested =
            receivePermission == DeviceSmsPermissionStatus.notRequested;
        final isReceiveDenied = receivePermission ==
                DeviceSmsPermissionStatus.denied ||
            receivePermission == DeviceSmsPermissionStatus.permanentlyDenied;
        final isReceiveGranted =
            receivePermission == DeviceSmsPermissionStatus.granted;

        final (readBadgeLabel, readBadgeTone) = _permissionBadgeFor(
          permission,
          grantedLabel: 'Connected',
        );
        final (receiveBadgeLabel, receiveBadgeTone) = _permissionBadgeFor(
          receivePermission,
          grantedLabel: 'Active',
        );

        return ListView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXs,
            metrics.screenMarginHorizontal,
            metrics.spacingLg,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'SMS Settings',
                          style: DaywellTypography.title3(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const FinanceInfoButton(
                        title: 'On-Device SMS Privacy',
                        message:
                            'Optional on-device permissions detect CBE, Telebirr, and BOA alerts locally to create Finance review drafts. Daywell never requests notification access or SMS sending/writing permissions, and never modifies, deletes, or changes SMS read/unread status.',
                      ),
                    ],
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            SizedBox(height: metrics.spacingCompact),
            if (_error != null) ...[
              DaywellStatusBanner.finance(
                tone: DaywellStatusTone.error,
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
              SizedBox(height: metrics.spacingCompact),
            ],
            DaywellGroupedSection.finance(
              title: 'Android SMS Permissions',
              children: [
                Padding(
                  padding: EdgeInsets.all(metrics.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (bothUnavailable)
                        Text(
                          'Automatic device SMS detection is only available on Android builds. Manual SMS paste works in all environments.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '1. Inbox Reading (READ_SMS)',
                                style: DaywellTypography.subhead(
                                  color: semantic.labelPrimary,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            DaywellStatusBadge.finance(
                              label: readBadgeLabel,
                              tone: readBadgeTone,
                              compact: true,
                              showIcon: false,
                            ),
                          ],
                        ),
                        SizedBox(height: metrics.spacingXs),
                        Text(
                          'Used for manual scans, daily WorkManager backup scans, and overdue foreground catch-up.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        ),
                        SizedBox(height: metrics.spacingSm),
                        if (permission ==
                            DeviceSmsPermissionStatus.notRequested)
                          DaywellButton.finance(
                            label: 'Allow SMS Inbox Reading',
                            leadingIcon: DaywellIcons.shield,
                            variant: DaywellFinanceButtonVariant.filled,
                            fullWidth: true,
                            isLoading: busy,
                            enabled: !busy,
                            onPressed: () async {
                              setState(() => _error = null);
                              await widget.controller
                                  .requestSmsPermissionAndScan();
                            },
                          )
                        else if (isReadDenied) ...[
                          DaywellStatusBanner.financeCompact(
                            tone: DaywellStatusTone.warning,
                            message: checkpoint.permissionPreviouslyGranted
                                ? 'SMS inbox access was turned off. Re-enable READ_SMS in App Settings to resume automatic sync.'
                                : 'Inbox reading is not granted. Manual SMS paste remains available.',
                          ),
                          SizedBox(height: metrics.spacingSm),
                          DaywellButton.finance(
                            label: 'Open App Settings',
                            leadingIcon: DaywellIcons.settings,
                            variant: DaywellFinanceButtonVariant.gray,
                            fullWidth: true,
                            enabled: !busy,
                            onPressed: () async {
                              await widget.controller
                                  .openSmsPermissionSettings();
                            },
                          ),
                        ] else if (permission ==
                            DeviceSmsPermissionStatus.granted)
                          DaywellButton.finance(
                            label: state.isSmsScanning
                                ? 'Scanning SMS Inbox...'
                                : 'Scan Inbox Now',
                            leadingIcon: DaywellIcons.sync,
                            variant: DaywellFinanceButtonVariant.filled,
                            fullWidth: true,
                            isLoading: busy,
                            enabled: !busy,
                            onPressed: () async {
                              setState(() => _error = null);
                              await widget.controller.scanSmsInboxNow();
                            },
                          ),
                        SizedBox(height: metrics.spacingMd),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '2. Immediate Incoming SMS (RECEIVE_SMS)',
                                style: DaywellTypography.subhead(
                                  color: semantic.labelPrimary,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            DaywellStatusBadge.finance(
                              label: receiveBadgeLabel,
                              tone: receiveBadgeTone,
                              compact: true,
                              showIcon: false,
                            ),
                          ],
                        ),
                        SizedBox(height: metrics.spacingXs),
                        Text(
                          'Detects newly arriving CBE, Telebirr, and BOA alerts via Android SMS broadcast without continuous polling.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        ),
                        SizedBox(height: metrics.spacingSm),
                        if (isReceiveNotRequested)
                          DaywellButton.finance(
                            label: 'Allow Immediate Incoming SMS',
                            leadingIcon: DaywellIcons.notifications,
                            variant: DaywellFinanceButtonVariant.gray,
                            fullWidth: true,
                            isLoading: busy,
                            enabled: !busy,
                            onPressed: () async {
                              setState(() => _error = null);
                              await widget.controller
                                  .requestReceiveSmsPermission();
                            },
                          )
                        else if (isReceiveDenied) ...[
                          const DaywellStatusBanner.financeCompact(
                            tone: DaywellStatusTone.warning,
                            message:
                                'Immediate incoming SMS detection is not granted. Daily scan and manual paste remain available.',
                          ),
                          SizedBox(height: metrics.spacingSm),
                          DaywellButton.finance(
                            label: 'Open App Settings',
                            leadingIcon: DaywellIcons.settings,
                            variant: DaywellFinanceButtonVariant.gray,
                            fullWidth: true,
                            enabled: !busy,
                            onPressed: () async {
                              await widget.controller
                                  .openSmsPermissionSettings();
                            },
                          ),
                        ] else if (isReceiveGranted)
                          const DaywellStatusBanner.financeCompact(
                            tone: DaywellStatusTone.info,
                            message:
                                'Immediate incoming SMS detection is active.',
                          ),
                      ],
                    ],
                  ),
                ),
                if (permission == DeviceSmsPermissionStatus.granted)
                  DaywellSwitchTile.finance(
                    title: 'Daily background scan (~24h)',
                    subtitle:
                        'Runs one approximate daily WorkManager check on-device.',
                    value: checkpoint.dailyScanEnabled,
                    enabled: !busy,
                    onChanged: (enabled) =>
                        widget.controller.setSmsDailyScanEnabled(enabled),
                  ),
              ],
            ),
            if (permission == DeviceSmsPermissionStatus.granted ||
                lastScan != null) ...[
              SizedBox(height: metrics.spacingLg),
              DaywellGroupedSection.finance(
                title: 'Sync Status & Checkpoints',
                children: [
                  Padding(
                    padding: EdgeInsets.all(metrics.spacingMd),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (permission ==
                            DeviceSmsPermissionStatus.granted) ...[
                          Text(
                            'Sync baseline: ${_formatUtcAddisLabel(checkpoint.syncBaselineUtc)}',
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Text(
                            'Last completed scan: ${_formatUtcAddisLabel(checkpoint.lastSuccessUtc)}',
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Text(
                            'Last SMS checkpoint: ${_formatUtcAddisLabel(checkpoint.lastProcessedReceivedAtUtc)}',
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                          if (checkpoint.scanInProgress ||
                              checkpoint.syncStatus ==
                                  SmsSyncStatus.interrupted) ...[
                            SizedBox(height: metrics.spacingSm),
                            const DaywellStatusBanner.financeCompact(
                              tone: DaywellStatusTone.warning,
                              message:
                                  'Previous SMS sync was interrupted. Tap Scan Inbox Now to continue safely from the saved checkpoint.',
                            ),
                          ] else if (checkpoint.syncStatus ==
                                  SmsSyncStatus.failed &&
                              checkpoint.lastErrorSummary != null) ...[
                            SizedBox(height: metrics.spacingSm),
                            DaywellStatusBanner.financeCompact(
                              tone: DaywellStatusTone.warning,
                              message: checkpoint.lastErrorSummary!,
                            ),
                          ] else if (checkpoint.hasBacklogRemaining ||
                              checkpoint.syncStatus ==
                                  SmsSyncStatus.behind) ...[
                            SizedBox(height: metrics.spacingSm),
                            const DaywellStatusBanner.financeCompact(
                              tone: DaywellStatusTone.info,
                              message:
                                  'Additional SMS messages remain to be synced.',
                            ),
                          ],
                          if (checkpoint.olderHistoryLimited) ...[
                            SizedBox(height: metrics.spacingSm),
                            Text(
                              'Some SMS messages from before the earliest message on this device may no longer be available.',
                              style: DaywellTypography.footnote(
                                color: semantic.labelSecondary,
                              ),
                            ),
                          ],
                        ],
                        if (lastScan != null) ...[
                          if (permission == DeviceSmsPermissionStatus.granted)
                            SizedBox(height: metrics.spacingSm),
                          if (lastScan.errorMessage != null)
                            DaywellStatusBanner.financeCompact(
                              tone: DaywellStatusTone.error,
                              message: lastScan.errorMessage!,
                            )
                          else if (lastScan.executed)
                            DaywellStatusBanner.financeCompact(
                              tone: lastScan.importedCount > 0
                                  ? DaywellStatusTone.success
                                  : DaywellStatusTone.info,
                              message: lastScan.trigger ==
                                      SmsScanTrigger.incomingBroadcast
                                  ? 'Incoming SMS check: ${lastScan.importedCount} drafts ready · ${lastScan.unrecognizedCount} notices · ${lastScan.duplicateCount} duplicates · ${lastScan.ignoredCount} ignored.'
                                  : 'Inbox scan read ${lastScan.scannedMessageCount} SMS · ${lastScan.importedCount} drafts ready · ${lastScan.unrecognizedCount} notices · ${lastScan.duplicateCount} duplicates · ${lastScan.ignoredCount} ignored.',
                            )
                          else if (lastScan.skippedBecauseLocked)
                            const DaywellStatusBanner.financeCompact(
                              tone: DaywellStatusTone.info,
                              message:
                                  'Another SMS inbox scan is already running.',
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: metrics.spacingLg),
            DaywellGroupedSection.finance(
              title: 'Sender Aliases (${aliases.length})',
              footerText:
                  'Map a custom carrier sender label to CBE, Telebirr, or BOA if your carrier alters the sender name.',
              children: [
                Padding(
                  padding: EdgeInsets.all(metrics.spacingMd),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellTextField.finance(
                        controller: _aliasSenderCtrl,
                        label: 'Sender Name or Address',
                        hintText: 'e.g. CBE-ALERT or ETHIOTELE',
                      ),
                      SizedBox(height: metrics.spacingSm),
                      Row(
                        children: [
                          Expanded(
                            child: DaywellDropdownField.finance(
                              label: 'Provider',
                              value: _aliasProvider,
                              items: const [
                                DropdownMenuItem(
                                  value: SmsProvider.cbe,
                                  child: Text('CBE'),
                                ),
                                DropdownMenuItem(
                                  value: SmsProvider.telebirr,
                                  child: Text('Telebirr'),
                                ),
                                DropdownMenuItem(
                                  value: SmsProvider.boa,
                                  child: Text('BOA'),
                                ),
                              ],
                              onChanged: (SmsProvider? val) {
                                if (val != null) {
                                  setState(() => _aliasProvider = val);
                                }
                              },
                            ),
                          ),
                          SizedBox(width: metrics.spacingSm),
                          DaywellButton.finance(
                            label: 'Save Alias',
                            variant: DaywellFinanceButtonVariant.filled,
                            size: DaywellFinanceButtonSize.small,
                            enabled: !busy,
                            onPressed: () async {
                              final rawKey =
                                  FinanceSmsInboxScanner.normalizeSenderKey(
                                _aliasSenderCtrl.text,
                              );
                              if (rawKey.isEmpty) {
                                setState(() {
                                  _error =
                                      'Enter a sender name or address to save an alias.';
                                });
                                return;
                              }
                              setState(() => _error = null);
                              final next =
                                  Map<String, SmsProvider>.from(aliases)
                                    ..[rawKey] = _aliasProvider;
                              _aliasSenderCtrl.clear();
                              await widget.controller
                                  .saveSmsSenderAliases(next);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                for (final entry in aliases.entries)
                  DaywellListRow(
                    title: entry.key,
                    subtitle: entry.value.displayName,
                    trailing: DaywellIconButton(
                      icon: DaywellIcons.delete,
                      tooltip: 'Remove alias ${entry.key}',
                      onPressed: busy
                          ? null
                          : () async {
                              final next =
                                  Map<String, SmsProvider>.from(aliases)
                                    ..remove(entry.key);
                              await widget.controller
                                  .saveSmsSenderAliases(next);
                            },
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
