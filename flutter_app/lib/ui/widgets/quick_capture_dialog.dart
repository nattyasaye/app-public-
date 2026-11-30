import 'dart:async';
import 'package:flutter/material.dart';
import '../../application/inbox/inbox_controller.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../app_state.dart';
import 'shared_ui_widgets.dart';

class QuickCaptureDialog extends StatefulWidget {
  final AppStateManager? state;
  final InboxController? controller;
  final String? initialText;
  final void Function(String rawText)? onOpenExpenseComposer;

  const QuickCaptureDialog({
    super.key,
    this.state,
    this.controller,
    this.initialText,
    this.onOpenExpenseComposer,
  }) : assert(state != null || controller != null,
            'Either state or controller must be provided to QuickCaptureDialog');

  InboxController get effectiveController =>
      controller ?? state!.inboxController;

  @override
  State<QuickCaptureDialog> createState() => _QuickCaptureDialogState();
}

class _QuickCaptureDialogState extends State<QuickCaptureDialog> {
  late TextEditingController _controller;
  String _category = 'general';
  String? _errorText;
  bool _didSave = false;
  bool _isPromptingDiscard = false;
  bool _lastHasUnsaved = false;

  bool get _hasUnsavedUserInput =>
      !_didSave &&
      _controller.text.trim().isNotEmpty &&
      _controller.text.trim() != (widget.initialText ?? '').trim();

  String get _destinationSummary {
    switch (_category) {
      case 'note':
        return 'Saves directly as an active Note.';
      case 'expense':
        return 'Logs an ETB expense to Finance, or open the full Expense form.';
      case 'task':
        return 'Stages in Tasks > Inbox as a Task draft until you convert it.';
      case 'idea':
        return 'Stages in Tasks > Inbox tagged as an Idea until you review it.';
      case 'general':
      default:
        return 'Saves straight to Tasks > Inbox so you can decide later.';
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    if (_category == 'expense') {
      final rejected =
          AppStateManager.detectQuickCaptureUnsupportedCurrency(text);
      if (rejected != null) {
        setState(() {
          _errorText =
              'Daywell Finance supports ETB only. Please enter this amount in ETB (detected $rejected).';
        });
        return;
      }
    }

    await widget.effectiveController.captureQuickThought(
      text,
      category: _category,
    );

    if (!mounted) return;
    _didSave = true;
    Navigator.pop(context);
    final confirmation = _category == 'note'
        ? 'Saved to Notes'
        : _category == 'expense'
            ? 'Captured into Inbox & Expense'
            : (_category == 'task' || _category == 'idea')
                ? 'Saved to Inbox — organize in Tasks anytime'
                : 'Saved to Inbox for triage';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(confirmation),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openInComposer() {
    final text = _controller.text.trim();
    final rejected =
        AppStateManager.detectQuickCaptureUnsupportedCurrency(text);
    if (rejected != null) {
      setState(() {
        _errorText =
            'Daywell Finance supports ETB only. Please enter this amount in ETB (detected $rejected).';
      });
      return;
    }
    final callback = widget.onOpenExpenseComposer;
    if (callback == null) return;
    _didSave = true;
    Navigator.pop(context);
    callback(text);
  }

  Future<void> _handleDiscardPrompt() async {
    if (_isPromptingDiscard || !mounted) return;
    _isPromptingDiscard = true;
    try {
      final action = await DaywellUnsavedChangesDialog.show(
        context,
        title: 'Discard Quick Capture?',
        message: 'Capture this thought before closing, or discard your edits?',
        saveLabel: 'Capture',
        discardLabel: 'Discard',
      );
      if (!mounted) return;
      if (action == DaywellUnsavedChangesAction.save) {
        await _save();
      } else if (action == DaywellUnsavedChangesAction.discard) {
        setState(() => _didSave = true);
        Navigator.of(context).pop();
      }
    } finally {
      _isPromptingDiscard = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;

    const options = <(String, String)>[
      ('general', 'Inbox'),
      ('task', 'Task'),
      ('idea', 'Idea'),
      ('note', 'Note'),
      ('expense', 'Expense'),
    ];

    return PopScope<Object?>(
      canPop: !_hasUnsavedUserInput,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) {
          unawaited(_handleDiscardPrompt());
        }
      },
      child: Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusXl),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd + 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.flash_on_rounded,
                    color: colorScheme.primary,
                    size: DaywellIconSize.md,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(
                    child: Text(
                      'Quick Capture',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              TextField(
                controller: _controller,
                autofocus: true,
                textInputAction: TextInputAction.newline,
                onChanged: (_) {
                  final nextHasUnsaved = _hasUnsavedUserInput;
                  if (_errorText != null || nextHasUnsaved != _lastHasUnsaved) {
                    setState(() {
                      _errorText = null;
                      _lastHasUnsaved = nextHasUnsaved;
                    });
                  }
                },
                decoration: const InputDecoration(
                  hintText: "What's on your mind? (Task, note, expense...)",
                  border: OutlineInputBorder(),
                ),
                minLines: 2,
                maxLines: 4,
              ),
              if (_errorText != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellStatusBanner(
                  tone: DaywellStatusTone.error,
                  message: _errorText!,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Text(
                'Destination (optional)',
                style: DaywellTypography.label(
                  color: semantic.textSecondary,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                children: [
                  for (final option in options)
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _category == option.$1,
                      onSelected: (_) => setState(() {
                        _category = option.$1;
                        _errorText = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Text(
                _destinationSummary,
                style: DaywellTypography.caption(
                  color: semantic.textMuted,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingMd),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingSm,
                  children: [
                    DaywellButton(
                      label: 'Cancel',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    if (_category == 'expense' &&
                        widget.onOpenExpenseComposer != null)
                      DaywellButton(
                        label: 'Open in Composer',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        leadingIcon: Icons.account_balance_wallet_outlined,
                        onPressed: _openInComposer,
                      ),
                    DaywellButton(
                      label: 'Capture',
                      variant: DaywellButtonVariant.primary,
                      size: DaywellButtonSize.compact,
                      onPressed: _save,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
