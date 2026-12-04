import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../core/shared_foundation.dart';
import '../../core/shared_foundation_bridge.dart';
import '../../core/theme/daywell_theme.dart';
import '../../services/backup/encryption_backup_service.dart';
import '../app_state.dart';
import '../widgets/shared_ui_widgets.dart';

class BackupView extends StatefulWidget {
  final AppStateManager state;
  final VoidCallback? onBack;

  const BackupView({
    super.key,
    required this.state,
    this.onBack,
  });

  @override
  State<BackupView> createState() => _BackupViewState();
}

class _BackupViewState extends State<BackupView> {
  final _passphraseController = TextEditingController();
  final _restorePayloadController = TextEditingController();
  final _restorePassphraseController = TextEditingController();
  final _canonicalJsonController = TextEditingController();

  bool _obscureExport = true;
  bool _obscureRestore = true;
  bool _isProcessing = false;
  String? _activeOperationLabel;
  String? _exportedPayload;
  String? _exportedFilename;
  bool _showAllCounts = false;
  bool _showTechnicalEnvelopePreview = false;
  bool _showAdvancedBridge = false;
  DaywellStatusTone? _statusTone;
  String? _statusTitle;
  String? _statusMessage;

  ValidatedBackupEnvelope? _inspectedEnvelope;
  bool _restorePayloadHasInvalidDraft = false;

  @override
  void initState() {
    super.initState();
    _restorePayloadController.addListener(_inspectRestorePayloadDraft);
  }

  @override
  void dispose() {
    _restorePayloadController.removeListener(_inspectRestorePayloadDraft);
    _passphraseController.dispose();
    _restorePayloadController.dispose();
    _restorePassphraseController.dispose();
    _canonicalJsonController.dispose();
    super.dispose();
  }

  void _inspectRestorePayloadDraft() {
    final raw = _restorePayloadController.text.trim();
    if (raw.isEmpty) {
      if (_inspectedEnvelope != null || _restorePayloadHasInvalidDraft) {
        setState(() {
          _inspectedEnvelope = null;
          _restorePayloadHasInvalidDraft = false;
        });
      }
      return;
    }

    try {
      final envelope = EncryptionBackupService.validateAndParseEnvelope(raw);
      setState(() {
        _inspectedEnvelope = envelope;
        _restorePayloadHasInvalidDraft = false;
      });
    } on BackupValidationException {
      setState(() {
        _inspectedEnvelope = null;
        _restorePayloadHasInvalidDraft = true;
      });
    }
  }

  void _setInlineStatus(
    DaywellStatusTone tone,
    String title,
    String message,
  ) {
    setState(() {
      _statusTone = tone;
      _statusTitle = title;
      _statusMessage = message;
    });
  }

  Future<void> _handleExportCanonical() async {
    setState(() {
      _isProcessing = true;
      _activeOperationLabel = 'Preparing cross-device JSON snapshot...';
    });
    try {
      final json = await SharedFoundationBridge.exportCanonicalSnapshotJson(
        widget.state,
      );
      if (!mounted) return;
      setState(() {
        _canonicalJsonController.text = json;
        _isProcessing = false;
        _activeOperationLabel = null;
      });
      unawaited(Clipboard.setData(ClipboardData(text: json)));
      _setInlineStatus(
        DaywellStatusTone.success,
        'Cross-device snapshot copied',
        'Canonical JSON snapshot was copied to your clipboard.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Canonical Shared Database copied to clipboard!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _activeOperationLabel = null;
      });
      _setInlineStatus(
        DaywellStatusTone.error,
        'Snapshot export failed',
        'Could not create the JSON snapshot.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Canonical export failed: $e')),
      );
    }
  }

  Future<void> _handleImportCanonical() async {
    final text = _canonicalJsonController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please paste a shared foundation JSON payload.'),
        ),
      );
      return;
    }
    setState(() {
      _isProcessing = true;
      _activeOperationLabel = 'Validating and importing JSON snapshot...';
    });
    final result = await SharedFoundationBridge.importFromCanonicalJsonDetailed(
      widget.state,
      text,
    );
    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _activeOperationLabel = null;
    });

    if (result.success) {
      final warningSuffix = result.warnings.isNotEmpty
          ? ' (${result.warnings.length} non-fatal warning(s))'
          : '';
      _setInlineStatus(
        DaywellStatusTone.success,
        'Snapshot imported',
        'Your device data was updated from the canonical JSON snapshot$warningSuffix.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Successfully loaded shared foundation state!$warningSuffix',
          ),
        ),
      );
    } else {
      _setInlineStatus(
        DaywellStatusTone.error,
        'Snapshot import rejected',
        'No local data was changed. Check that the JSON snapshot is valid and compatible.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Import rejected (existing data preserved): '
            '${result.message ?? 'Invalid canonical payload.'}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _handleExport() async {
    final pass = _passphraseController.text.trim();
    if (pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a secret passphrase')),
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _activeOperationLabel = 'Encrypting local database (.daywell)...';
    });
    try {
      final encrypted = await widget.state.exportEncryptedBackup(pass);
      if (!mounted) return;
      final dateStamp = CalendarDate.today().toIsoString();
      setState(() {
        _exportedPayload = encrypted;
        _exportedFilename = 'daywell_backup_$dateStamp.daywell';
        _showTechnicalEnvelopePreview = false;
        _isProcessing = false;
        _activeOperationLabel = null;
      });
      _setInlineStatus(
        DaywellStatusTone.success,
        'Encrypted backup ready',
        'Save or share $_exportedFilename and keep your passphrase somewhere safe.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Encrypted backup generated (AES-GCM-256)!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _activeOperationLabel = null;
      });
      _setInlineStatus(
        DaywellStatusTone.error,
        'Backup creation failed',
        'Could not generate encrypted backup. Your local data was not changed.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  Future<void> _handleShareExportedFile() async {
    final payload = _exportedPayload;
    if (payload == null) return;
    final filename = _exportedFilename ??
        'daywell_backup_${CalendarDate.today().toIsoString()}.daywell';
    try {
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, filename));
      await file.writeAsString(payload, flush: true);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: filename,
      );
    } on MissingPluginException {
      await Share.share(payload, subject: filename);
    } on PlatformException {
      await Share.share(payload, subject: filename);
    } catch (_) {
      if (!mounted) return;
      unawaited(Clipboard.setData(ClipboardData(text: payload)));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'File share unavailable here — encrypted backup copied to clipboard.',
          ),
        ),
      );
    }
  }

  Future<void> _handlePasteRestoreFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    _restorePayloadController.text = text;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pasted backup text from clipboard.')),
    );
  }

  Future<void> _handleRestore() async {
    final payload = _restorePayloadController.text.trim();
    final pass = _restorePassphraseController.text.trim();

    if (payload.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter both encrypted backup payload and passphrase'),
        ),
      );
      return;
    }

    final ValidatedBackupEnvelope parsedEnvelope;
    try {
      parsedEnvelope =
          EncryptionBackupService.validateAndParseEnvelope(payload);
    } on BackupValidationException catch (e) {
      _setInlineStatus(
        DaywellStatusTone.error,
        'Backup file could not be accepted',
        'Existing data on this phone was preserved.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restore failed (original database preserved): ${e.message}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final confirmed = await DaywellConfirmationDialog.show(
      context,
      title: 'Quarantine & Restore Backup?',
      message:
          'This replaces your current local data with the backup from Daywell ${parsedEnvelope.appVersion} (schema v${parsedEnvelope.schemaVersion}).\n\nYour current database files are quarantined safely first — if decryption or verification fails, your previous data is restored automatically.',
      confirmLabel: 'Quarantine & Restore',
      cancelLabel: 'Cancel',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _isProcessing = true;
      _activeOperationLabel =
          'Decrypting, verifying, and restoring database...';
    });
    final result =
        await widget.state.restoreFromEncryptedBackupDetailed(payload, pass);
    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _activeOperationLabel = null;
    });

    if (result.success) {
      _restorePayloadController.clear();
      _restorePassphraseController.clear();
      final warningSuffix = result.warnings.isNotEmpty
          ? ' (${result.warnings.length} non-fatal warning(s))'
          : '';
      _setInlineStatus(
        DaywellStatusTone.success,
        'Backup restored and verified',
        'Your workspace was restored cleanly$warningSuffix.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Database restored cleanly via quarantine swap and verified!$warningSuffix',
          ),
        ),
      );
    } else {
      _setInlineStatus(
        DaywellStatusTone.error,
        'Could not unlock or verify backup',
        'Check your passphrase and backup text. Your previous database was restored safely.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restore failed (original database preserved): '
            '${result.message ?? 'Verification failed.'}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;

    final tasksCount = widget.state.tasksController.state.tasks.length;
    final projectsCount = widget.state.tasksController.state.projects.length;
    final notesCount = widget.state.notesController.state.notes.length;
    final financeEntriesCount =
        widget.state.financeController.state.activeJournalEntries.length;
    final eventsCount = widget.state.calendarController.state.events.length;

    return Scaffold(
      appBar: AppBar(
        leading:
            widget.onBack != null ? BackButton(onPressed: widget.onBack) : null,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SETTINGS / BACKUP & DATA',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.caption(
                color: semantic.textMuted,
              ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2),
            ),
            Text(
              'Backup & Restore',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: widget.state,
        builder: (BuildContext context, Widget? _) {
          return ListView(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            children: [
              // 1. Offline Privacy & Current Data Summary
              DaywellCard(
                color: colorScheme.primaryContainer,
                borderColor: colorScheme.primary.withValues(alpha: 0.24),
                borderRadius: SharedDesignTokens.radiusXl,
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusMd,
                            ),
                          ),
                          child: Icon(
                            Icons.verified_user_rounded,
                            color: colorScheme.onPrimary,
                            size: DaywellIconSize.md,
                          ),
                        ),
                        const SizedBox(
                          width: SharedDesignTokens.spacingCompact,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Saved offline on this device',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Your tasks, notes, projects, calendar events, and finances stay locally in SQLite with zero cloud servers.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingXs,
                      runSpacing: SharedDesignTokens.spacingXs,
                      children: [
                        _SummaryChip(label: '$tasksCount tasks'),
                        _SummaryChip(label: '$projectsCount projects'),
                        _SummaryChip(label: '$notesCount notes'),
                        _SummaryChip(label: '$financeEntriesCount entries'),
                        _SummaryChip(label: '$eventsCount events'),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    InkWell(
                      onTap: () =>
                          setState(() => _showAllCounts = !_showAllCounts),
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusSm,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _showAllCounts
                                    ? 'Hide detailed record counts'
                                    : 'See everything included in a backup',
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _showAllCounts
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: DaywellIconSize.sm,
                              color: colorScheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showAllCounts) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Divider(height: 1, color: semantic.divider),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      _StatRow(label: 'Total Tasks', value: '$tasksCount'),
                      _StatRow(label: 'Projects', value: '$projectsCount'),
                      _StatRow(
                        label: 'Finance Accounts',
                        value:
                            '${widget.state.financeController.state.activeUserAccounts.length}',
                      ),
                      _StatRow(
                        label: 'Active Ledger Entries',
                        value: '$financeEntriesCount',
                      ),
                      _StatRow(
                        label: 'Ledger Postings',
                        value:
                            '${widget.state.financeController.state.postings.length}',
                      ),
                      _StatRow(
                        label: 'Category Budgets',
                        value:
                            '${widget.state.financeController.state.budgets.length}',
                      ),
                      _StatRow(
                        label: 'Recurring Rules',
                        value:
                            '${widget.state.financeController.state.recurringRules.length}',
                      ),
                      _StatRow(
                        label: 'Commitments & Bills',
                        value:
                            '${widget.state.financeController.state.commitments.length}',
                      ),
                      _StatRow(
                        label: 'Savings Goals',
                        value:
                            '${widget.state.financeController.state.savingsGoals.length}',
                      ),
                      _StatRow(
                        label: 'Notes & Reflections',
                        value: '$notesCount',
                      ),
                      _StatRow(
                        label: 'Calendar Events',
                        value: '$eventsCount',
                      ),
                    ],
                  ],
                ),
              ),

              if (_activeOperationLabel != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.info,
                  title: 'Working...',
                  message: _activeOperationLabel!,
                ),
              ] else if (_statusTone != null && _statusMessage != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellStatusBanner(
                  tone: _statusTone!,
                  title: _statusTitle,
                  message: _statusMessage!,
                  onDismiss: () => setState(() {
                    _statusTone = null;
                    _statusTitle = null;
                    _statusMessage = null;
                  }),
                ),
              ],

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // 2. Create Encrypted Backup (.daywell)
              const DaywellSectionHeader(title: 'Create a backup'),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellCard(
                borderRadius: SharedDesignTokens.radiusLg,
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Export an encrypted .daywell backup protected by a passphrase you choose. Keep both the backup and your passphrase somewhere safe — Daywell never stores your passphrase.',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: _passphraseController,
                      label: 'Master Passphrase',
                      isRequired: true,
                      hintText: 'Choose a secret passphrase',
                      obscureText: _obscureExport,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureExport
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        tooltip: _obscureExport
                            ? 'Show passphrase'
                            : 'Hide passphrase',
                        onPressed: () =>
                            setState(() => _obscureExport = !_obscureExport),
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellButton(
                      label: 'Generate Encrypted Backup',
                      leadingIcon: Icons.lock_outline,
                      variant: DaywellButtonVariant.primary,
                      fullWidth: true,
                      isLoading: _isProcessing,
                      onPressed: _isProcessing ? null : _handleExport,
                    ),
                    if (_exportedPayload != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingMd),
                      Container(
                        padding: const EdgeInsets.all(
                          SharedDesignTokens.spacingCompact,
                        ),
                        decoration: BoxDecoration(
                          color: semantic.surfaceSubtle,
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusMd,
                          ),
                          border: Border.all(color: semantic.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  size: DaywellIconSize.sm,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Expanded(
                                  child: Text(
                                    'Backup ready (${_exportedFilename ?? 'encrypted .daywell'})',
                                    style: textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Save this file to Downloads, another folder, or copy the encrypted text to store safely.',
                              style: textTheme.bodySmall?.copyWith(
                                color: semantic.textSecondary,
                              ),
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingCompact,
                            ),
                            Wrap(
                              spacing: SharedDesignTokens.spacingSm,
                              runSpacing: SharedDesignTokens.spacingSm,
                              children: [
                                DaywellButton(
                                  label: 'Save / Share File',
                                  leadingIcon: Icons.ios_share_rounded,
                                  variant: DaywellButtonVariant.secondary,
                                  size: DaywellButtonSize.compact,
                                  onPressed: _handleShareExportedFile,
                                ),
                                DaywellButton(
                                  label: 'Copy Backup Text',
                                  leadingIcon: Icons.copy_rounded,
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () {
                                    unawaited(
                                      Clipboard.setData(
                                        ClipboardData(text: _exportedPayload!),
                                      ),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Backup envelope copied to clipboard!',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(
                                height: SharedDesignTokens.spacingXs),
                            TextButton(
                              onPressed: () => setState(
                                () => _showTechnicalEnvelopePreview =
                                    !_showTechnicalEnvelopePreview,
                              ),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 36),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                _showTechnicalEnvelopePreview
                                    ? 'Hide raw envelope preview'
                                    : 'Show raw envelope preview',
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ),
                            if (_showTechnicalEnvelopePreview)
                              Text(
                                '${_exportedPayload!.substring(0, _exportedPayload!.length > 140 ? 140 : _exportedPayload!.length)}...',
                                style: DaywellTypography.caption(
                                  color: semantic.textMuted,
                                ).copyWith(fontFamily: 'monospace'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // 3. Restore from Encrypted Backup (.daywell)
              const DaywellSectionHeader(title: 'Restore from a backup'),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellCard(
                borderRadius: SharedDesignTokens.radiusLg,
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Restoring replaces your current phone data after moving existing files to safe quarantine. If decryption or verification fails, your previous data stays untouched.',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Encrypted Backup (.daywell)',
                            style: textTheme.labelMedium?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                        ),
                        DaywellButton(
                          label: 'Paste',
                          leadingIcon: Icons.content_paste_rounded,
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: _isProcessing
                              ? null
                              : _handlePasteRestoreFromClipboard,
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    DaywellTextField(
                      controller: _restorePayloadController,
                      hintText: 'Paste Encrypted Backup JSON',
                      maxLines: 3,
                    ),
                    if (_inspectedEnvelope != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        tone: DaywellStatusTone.info,
                        title: 'Valid .daywell backup detected',
                        message:
                            'Daywell ${_inspectedEnvelope!.appVersion} · Schema v${_inspectedEnvelope!.schemaVersion} · Ready to unlock with passphrase.',
                      ),
                    ] else if (_restorePayloadHasInvalidDraft) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      const DaywellStatusBanner(
                        tone: DaywellStatusTone.warning,
                        title: 'Backup needs attention',
                        message:
                            'This text is not recognized as a compatible .daywell backup yet.',
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: _restorePassphraseController,
                      label: 'Passphrase',
                      isRequired: true,
                      hintText: 'Enter backup passphrase',
                      obscureText: _obscureRestore,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureRestore
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        tooltip: _obscureRestore
                            ? 'Show passphrase'
                            : 'Hide passphrase',
                        onPressed: () =>
                            setState(() => _obscureRestore = !_obscureRestore),
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellButton(
                      label: 'Decrypt & Restore State',
                      leadingIcon: Icons.restore_rounded,
                      variant: DaywellButtonVariant.primary,
                      fullWidth: true,
                      isLoading: _isProcessing,
                      onPressed: _isProcessing ? null : _handleRestore,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // 4. Advanced Technical & Cross-Device JSON Exchange (Collapsed by Default)
              DaywellCard(
                borderRadius: SharedDesignTokens.radiusLg,
                padding:
                    const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () => setState(
                        () => _showAdvancedBridge = !_showAdvancedBridge,
                      ),
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusSm,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.sync_alt_rounded,
                              size: DaywellIconSize.md,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(
                              width: SharedDesignTokens.spacingCompact,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Cross-device JSON exchange & technical details',
                                    style: textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Move unencrypted JSON snapshots with Web Preview or inspect security specs',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _showAdvancedBridge
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              color: semantic.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showAdvancedBridge) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      Divider(height: 1, color: semantic.divider),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      Text(
                        'Security specification: PBKDF2-HMAC-SHA256 (100,000 iterations), AES-GCM-256 encryption, SHA-256 payload digest, atomic quarantine swap, SQLite v14.',
                        style: DaywellTypography.caption(
                          color: semantic.textSecondary,
                        ),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      Text(
                        'Canonical JSON Snapshot (Web Preview <-> Android)',
                        style: textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      DaywellTextField(
                        controller: _canonicalJsonController,
                        hintText: 'Paste shared canonical JSON payload here...',
                        maxLines: 3,
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      Row(
                        children: [
                          Expanded(
                            child: DaywellButton(
                              label: 'Export & Copy JSON',
                              leadingIcon: Icons.copy_rounded,
                              variant: DaywellButtonVariant.secondary,
                              size: DaywellButtonSize.compact,
                              onPressed:
                                  _isProcessing ? null : _handleExportCanonical,
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
                          Expanded(
                            child: DaywellButton(
                              label: 'Import Pasted JSON',
                              leadingIcon: Icons.download_rounded,
                              variant: DaywellButtonVariant.outlined,
                              size: DaywellButtonSize.compact,
                              onPressed:
                                  _isProcessing ? null : _handleImportCanonical,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXl),
            ],
          );
        },
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;

  const _StatRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final semantic = context.daywellColors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style:
                  textTheme.bodySmall?.copyWith(color: semantic.textSecondary),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Text(
            value,
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;

  const _SummaryChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final semantic = context.daywellColors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingCompact,
        vertical: SharedDesignTokens.spacingXs,
      ),
      decoration: BoxDecoration(
        color: semantic.card,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusFull),
        border: Border.all(color: semantic.border),
      ),
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(
          color: semantic.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
