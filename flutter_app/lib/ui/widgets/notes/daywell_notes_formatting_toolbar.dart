import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_models.dart';
import '../constants/daywell_icon_size.dart';
import 'daywell_appflowy_note_editor.dart';

/// Mobile-first formatting dock for Daywell Notes (Stage N7.1).
///
/// Surfaces everyday actions (`Undo`, `Redo`, `Bold`, `Italic`, `Checklist`,
/// `Bulleted list`, `Numbered list`, `Link note`, `External link`, and `Format`)
/// directly in the primary row, while organizing headings, inline formatting,
/// structural blocks, indentation, and tables in a clear labeled secondary tray.
class DaywellNotesFormattingToolbar extends StatefulWidget {
  final DaywellAppFlowyToolbarSnapshot snapshot;
  final NoteChecklistLineStatus? activeChecklist;
  final bool showBottomSafeArea;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final ValueChanged<NoteToolbarFormatAction> onApplyFormat;
  final ValueChanged<int> onToggleHeadingLevel;
  final VoidCallback? onConvertToBody;
  final VoidCallback onToggleUnderline;
  final VoidCallback onInsertDivider;
  final VoidCallback onInsertTable;
  final VoidCallback onIndentList;
  final VoidCallback onOutdentList;
  final VoidCallback onPreviousTableCell;
  final VoidCallback onNextTableCell;
  final VoidCallback onInsertTableRow;
  final VoidCallback onRemoveTableRow;
  final VoidCallback onInsertTableColumn;
  final VoidCallback onRemoveTableColumn;
  final VoidCallback onDeleteTable;
  final VoidCallback onOpenInternalLinkPicker;
  final VoidCallback onSmartInternalLink;
  final ValueChanged<String> onOpenActiveInternalLink;
  final VoidCallback onRemoveInternalLink;
  final VoidCallback onOpenExternalLinkDialog;
  final ValueChanged<String>? onOpenActiveExternalLink;
  final VoidCallback onToggleActiveChecklist;

  const DaywellNotesFormattingToolbar({
    super.key,
    required this.snapshot,
    required this.activeChecklist,
    required this.showBottomSafeArea,
    required this.onUndo,
    required this.onRedo,
    required this.onApplyFormat,
    required this.onToggleHeadingLevel,
    this.onConvertToBody,
    required this.onToggleUnderline,
    required this.onInsertDivider,
    required this.onInsertTable,
    required this.onIndentList,
    required this.onOutdentList,
    required this.onPreviousTableCell,
    required this.onNextTableCell,
    required this.onInsertTableRow,
    required this.onRemoveTableRow,
    required this.onInsertTableColumn,
    required this.onRemoveTableColumn,
    required this.onDeleteTable,
    required this.onOpenInternalLinkPicker,
    required this.onSmartInternalLink,
    required this.onOpenActiveInternalLink,
    required this.onRemoveInternalLink,
    required this.onOpenExternalLinkDialog,
    this.onOpenActiveExternalLink,
    required this.onToggleActiveChecklist,
  });

  @override
  State<DaywellNotesFormattingToolbar> createState() =>
      _DaywellNotesFormattingToolbarState();
}

class _DaywellNotesFormattingToolbarState
    extends State<DaywellNotesFormattingToolbar> {
  bool _showMoreFormatting = false;

  bool get _hasActiveSecondaryFormat {
    final s = widget.snapshot;
    return s.heading1 ||
        s.heading2 ||
        s.heading3 ||
        s.underline ||
        s.strikethrough ||
        s.inlineCode ||
        s.blockquote ||
        s.codeBlock ||
        s.inTable;
  }

  bool get _hasContextualItems {
    final s = widget.snapshot;
    return s.isInsideEmptyWikiBrackets ||
        s.activeInternalLinkTarget != null ||
        s.activeExternalLinkUrl != null ||
        widget.activeChecklist != null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.daywellColors;
    final snapshot = widget.snapshot;

    final bool applyBottomSafeArea = widget.showBottomSafeArea &&
        MediaQuery.viewInsetsOf(context).bottom == 0;

    return Container(
      decoration: BoxDecoration(
        color: semantic.card,
        border: Border(
          top: BorderSide(color: semantic.divider),
        ),
      ),
      child: SafeArea(
        top: false,
        bottom: applyBottomSafeArea,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (snapshot.inTable)
              _buildTableControlsStrip(
                snapshot: snapshot,
                colorScheme: colorScheme,
                semantic: semantic,
              ),
            if (_hasContextualItems)
              _buildContextualStrip(
                snapshot: snapshot,
                colorScheme: colorScheme,
                semantic: semantic,
              ),
            if (_showMoreFormatting)
              _buildSecondaryFormattingDrawer(
                snapshot: snapshot,
                colorScheme: colorScheme,
                semantic: semantic,
              ),
            _buildPrimaryToolbarRow(
              snapshot: snapshot,
              colorScheme: colorScheme,
              semantic: semantic,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryToolbarRow({
    required DaywellAppFlowyToolbarSnapshot snapshot,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
  }) {
    final moreActive = _showMoreFormatting || _hasActiveSecondaryFormat;
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SharedDesignTokens.spacingXs,
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(
                left: SharedDesignTokens.spacingSm,
              ),
              child: Row(
                children: [
                  _ToolbarIconButton(
                    icon: Icons.undo_rounded,
                    tooltip: 'Undo',
                    isSelected: false,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: snapshot.canUndo ? widget.onUndo : null,
                  ),
                  _ToolbarIconButton(
                    icon: Icons.redo_rounded,
                    tooltip: 'Redo',
                    isSelected: false,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: snapshot.canRedo ? widget.onRedo : null,
                  ),
                  _ToolbarDivider(semantic: semantic),
                  _ToolbarIconButton(
                    icon: Icons.format_bold,
                    tooltip: 'Bold',
                    isSelected: snapshot.bold,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: () =>
                        widget.onApplyFormat(NoteToolbarFormatAction.bold),
                  ),
                  _ToolbarIconButton(
                    icon: Icons.format_italic,
                    tooltip: 'Italic',
                    isSelected: snapshot.italic,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: () =>
                        widget.onApplyFormat(NoteToolbarFormatAction.italic),
                  ),
                  _ToolbarDivider(semantic: semantic),
                  _ToolbarIconButton(
                    icon: Icons.check_box_outlined,
                    tooltip: 'Checklist',
                    isSelected: snapshot.checklist,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: () =>
                        widget.onApplyFormat(NoteToolbarFormatAction.checklist),
                  ),
                  _ToolbarIconButton(
                    icon: Icons.format_list_bulleted,
                    tooltip: 'Bulleted list',
                    isSelected: snapshot.bulletList,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: () => widget
                        .onApplyFormat(NoteToolbarFormatAction.bulletList),
                  ),
                  _ToolbarIconButton(
                    icon: Icons.format_list_numbered,
                    tooltip: 'Numbered list',
                    isSelected: snapshot.numberedList,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: () => widget
                        .onApplyFormat(NoteToolbarFormatAction.numberedList),
                  ),
                  _ToolbarDivider(semantic: semantic),
                  _ToolbarIconButton(
                    icon: Icons.link,
                    tooltip: 'Link note',
                    isSelected: snapshot.activeInternalLinkTarget != null,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: widget.onSmartInternalLink,
                  ),
                  _ToolbarIconButton(
                    icon: Icons.open_in_new_rounded,
                    tooltip: 'External link',
                    isSelected: snapshot.activeExternalLinkUrl != null,
                    colorScheme: colorScheme,
                    semantic: semantic,
                    onPressed: widget.onOpenExternalLinkDialog,
                  ),
                ],
              ),
            ),
          ),
          _ToolbarDivider(semantic: semantic),
          Padding(
            padding: const EdgeInsets.only(
              right: SharedDesignTokens.spacingSm,
            ),
            child: _ToolbarPillToggle(
              icon: Icons.text_fields_rounded,
              label: 'Format',
              tooltip: 'More formatting',
              isSelected: moreActive,
              isExpanded: _showMoreFormatting,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed: () =>
                  setState(() => _showMoreFormatting = !_showMoreFormatting),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecondaryFormattingDrawer({
    required DaywellAppFlowyToolbarSnapshot snapshot,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        SharedDesignTokens.spacingCompact,
        SharedDesignTokens.spacingSm,
        SharedDesignTokens.spacingCompact,
        SharedDesignTokens.spacingSm,
      ),
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        border: Border(
          bottom: BorderSide(color: semantic.divider),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: SharedDesignTokens.spacingXs,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              _ToolbarDrawerAction(
                label: 'H1',
                tooltip: 'Heading 1',
                isSelected: snapshot.heading1,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () => widget.onToggleHeadingLevel(1),
              ),
              _ToolbarDrawerAction(
                label: 'H2',
                tooltip: 'Heading 2',
                isSelected: snapshot.heading2,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () => widget.onToggleHeadingLevel(2),
              ),
              _ToolbarDrawerAction(
                label: 'H3',
                tooltip: 'Heading 3',
                isSelected: snapshot.heading3,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () => widget.onToggleHeadingLevel(3),
              ),
              if (widget.onConvertToBody != null)
                _ToolbarDrawerAction(
                  label: 'Body',
                  tooltip: 'Body text',
                  isSelected: false,
                  colorScheme: colorScheme,
                  semantic: semantic,
                  onPressed: (snapshot.heading1 ||
                          snapshot.heading2 ||
                          snapshot.heading3)
                      ? widget.onConvertToBody
                      : null,
                ),
              _ToolbarDrawerAction(
                icon: Icons.format_underlined,
                label: 'Underline',
                tooltip: 'Underline',
                isSelected: snapshot.underline,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: widget.onToggleUnderline,
              ),
              _ToolbarDrawerAction(
                icon: Icons.strikethrough_s,
                label: 'Strike',
                tooltip: 'Strikethrough',
                isSelected: snapshot.strikethrough,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () =>
                    widget.onApplyFormat(NoteToolbarFormatAction.strikethrough),
              ),
              _ToolbarDrawerAction(
                icon: Icons.code,
                label: 'Code',
                tooltip: 'Inline code',
                isSelected: snapshot.inlineCode,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () =>
                    widget.onApplyFormat(NoteToolbarFormatAction.inlineCode),
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Wrap(
            spacing: SharedDesignTokens.spacingXs,
            runSpacing: SharedDesignTokens.spacingXs,
            children: [
              _ToolbarDrawerAction(
                icon: Icons.format_quote,
                label: 'Quote',
                tooltip: 'Blockquote',
                isSelected: snapshot.blockquote,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () =>
                    widget.onApplyFormat(NoteToolbarFormatAction.blockquote),
              ),
              _ToolbarDrawerAction(
                icon: Icons.data_object,
                label: 'Code block',
                tooltip: 'Code block',
                isSelected: snapshot.codeBlock,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: () =>
                    widget.onApplyFormat(NoteToolbarFormatAction.codeBlock),
              ),
              _ToolbarDrawerAction(
                icon: Icons.horizontal_rule_rounded,
                label: 'Divider',
                tooltip: 'Divider',
                isSelected: false,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: widget.onInsertDivider,
              ),
              _ToolbarDrawerAction(
                icon: Icons.table_chart_outlined,
                label: 'Table',
                tooltip: 'Insert table',
                isSelected: snapshot.inTable,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: widget.onInsertTable,
              ),
              if (snapshot.canOutdent || snapshot.canIndent) ...[
                _ToolbarDrawerAction(
                  icon: Icons.format_indent_decrease_rounded,
                  label: 'Outdent',
                  tooltip: 'Outdent list item',
                  isSelected: false,
                  colorScheme: colorScheme,
                  semantic: semantic,
                  onPressed: snapshot.canOutdent ? widget.onOutdentList : null,
                ),
                _ToolbarDrawerAction(
                  icon: Icons.format_indent_increase_rounded,
                  label: 'Indent',
                  tooltip: 'Indent list item',
                  isSelected: false,
                  colorScheme: colorScheme,
                  semantic: semantic,
                  onPressed: snapshot.canIndent ? widget.onIndentList : null,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTableControlsStrip({
    required DaywellAppFlowyToolbarSnapshot snapshot,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
  }) {
    final dims = '${snapshot.tableRowsLen}×${snapshot.tableColsLen}';
    final cellPos =
        '${snapshot.tableRowIndex + 1},${snapshot.tableColIndex + 1}';
    return Container(
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        border: Border(
          bottom: BorderSide(color: semantic.divider),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingSm,
          vertical: SharedDesignTokens.spacingXs,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingSm,
                vertical: SharedDesignTokens.spacingXs,
              ),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
              ),
              child: Text(
                'Table $cellPos ($dims)',
                style: DaywellTypography.caption(
                  color: colorScheme.onPrimaryContainer,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingXs),
            _ToolbarIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Previous cell',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed: widget.onPreviousTableCell,
            ),
            _ToolbarIconButton(
              icon: Icons.arrow_forward_rounded,
              tooltip: 'Next cell',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed: widget.onNextTableCell,
            ),
            _ToolbarDivider(semantic: semantic),
            _ToolbarTextButton(
              label: '+Row',
              tooltip: 'Add row below',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed: widget.onInsertTableRow,
            ),
            _ToolbarTextButton(
              label: '-Row',
              tooltip: 'Remove row',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed:
                  snapshot.tableRowsLen > 1 ? widget.onRemoveTableRow : null,
            ),
            _ToolbarTextButton(
              label: '+Col',
              tooltip: 'Add column right',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed: widget.onInsertTableColumn,
            ),
            _ToolbarTextButton(
              label: '-Col',
              tooltip: 'Remove column',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              onPressed:
                  snapshot.tableColsLen > 1 ? widget.onRemoveTableColumn : null,
            ),
            _ToolbarDivider(semantic: semantic),
            _ToolbarIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Delete table',
              isSelected: false,
              colorScheme: colorScheme,
              semantic: semantic,
              foregroundColor: colorScheme.error,
              onPressed: widget.onDeleteTable,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContextualStrip({
    required DaywellAppFlowyToolbarSnapshot snapshot,
    required ColorScheme colorScheme,
    required DaywellSemanticColors semantic,
  }) {
    final target = snapshot.activeInternalLinkTarget;
    final checklist = widget.activeChecklist;
    return Container(
      decoration: BoxDecoration(
        color: semantic.surfaceSubtle,
        border: Border(
          bottom: BorderSide(color: semantic.divider),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingCompact,
          vertical: SharedDesignTokens.spacingXs,
        ),
        child: Row(
          children: [
            if (snapshot.isInsideEmptyWikiBrackets) ...[
              _ToolbarContextChip(
                icon: Icons.find_in_page_outlined,
                label: 'Pick note',
                tooltip: 'Choose note to link',
                colorScheme: colorScheme,
                onTap: widget.onOpenInternalLinkPicker,
              ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
            ],
            if (target != null) ...[
              _ToolbarContextChip(
                icon: Icons.arrow_outward_rounded,
                label: 'Open $target',
                tooltip: 'Open linked note "$target"',
                maxWidth: 190,
                colorScheme: colorScheme,
                onTap: () => widget.onOpenActiveInternalLink(target),
              ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              _ToolbarIconButton(
                icon: Icons.swap_horiz_rounded,
                tooltip: 'Change internal link',
                isSelected: false,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: widget.onOpenInternalLinkPicker,
              ),
              _ToolbarIconButton(
                icon: Icons.link_off_rounded,
                tooltip: 'Remove internal link',
                isSelected: false,
                colorScheme: colorScheme,
                semantic: semantic,
                onPressed: widget.onRemoveInternalLink,
              ),
            ],
            if (snapshot.activeExternalLinkUrl != null) ...[
              if (target != null)
                const SizedBox(width: SharedDesignTokens.spacingXs),
              if (widget.onOpenActiveExternalLink != null) ...[
                _ToolbarContextChip(
                  icon: Icons.open_in_new_rounded,
                  label: 'Open link',
                  tooltip: 'Open external link',
                  maxWidth: 160,
                  colorScheme: colorScheme,
                  onTap: () => widget.onOpenActiveExternalLink!(
                    snapshot.activeExternalLinkUrl!,
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingXs),
              ],
              _ToolbarContextChip(
                icon: Icons.edit_outlined,
                label: 'Edit link',
                tooltip: 'Edit external link',
                maxWidth: 160,
                colorScheme: colorScheme,
                onTap: widget.onOpenExternalLinkDialog,
              ),
            ],
            if (checklist != null) ...[
              if (snapshot.isInsideEmptyWikiBrackets ||
                  target != null ||
                  snapshot.activeExternalLinkUrl != null)
                _ToolbarDivider(semantic: semantic),
              _ChecklistStatusChip(
                checklist: checklist,
                colorScheme: colorScheme,
                onTap: widget.onToggleActiveChecklist,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToolbarDivider extends StatelessWidget {
  final DaywellSemanticColors semantic;

  const _ToolbarDivider({required this.semantic});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 20,
      child: VerticalDivider(
        width: SharedDesignTokens.spacingCompact,
        thickness: 1,
        color: semantic.divider,
      ),
    );
  }
}

class _ToolbarIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final Color? foregroundColor;
  final VoidCallback? onPressed;

  const _ToolbarIconButton({
    required this.icon,
    required this.tooltip,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    this.foregroundColor,
    required this.onPressed,
  });

  @override
  State<_ToolbarIconButton> createState() => _ToolbarIconButtonState();
}

class _ToolbarIconButtonState extends State<_ToolbarIconButton> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final resolvedColor = widget.isSelected
        ? widget.colorScheme.primary
        : enabled
            ? (widget.foregroundColor ?? widget.semantic.textSecondary)
            : widget.semantic.textMuted.withValues(alpha: 0.45);
    return IconButton(
      focusNode: _focusNode,
      icon: Icon(widget.icon, size: DaywellIconSize.md),
      color: resolvedColor,
      tooltip: widget.tooltip,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(
        backgroundColor:
            widget.isSelected ? widget.colorScheme.primaryContainer : null,
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        ),
      ),
      onPressed: widget.onPressed,
    );
  }
}

class _ToolbarTextButton extends StatefulWidget {
  final String label;
  final String tooltip;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final VoidCallback? onPressed;

  const _ToolbarTextButton({
    required this.label,
    required this.tooltip,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    required this.onPressed,
  });

  @override
  State<_ToolbarTextButton> createState() => _ToolbarTextButtonState();
}

class _ToolbarTextButtonState extends State<_ToolbarTextButton> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final fgColor = widget.isSelected
        ? widget.colorScheme.primary
        : enabled
            ? widget.semantic.textSecondary
            : widget.semantic.textMuted.withValues(alpha: 0.45);
    return Tooltip(
      message: widget.tooltip,
      child: TextButton(
        focusNode: _focusNode,
        onPressed: widget.onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fgColor,
          backgroundColor:
              widget.isSelected ? widget.colorScheme.primaryContainer : null,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingXs,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
        ),
        child: Text(
          widget.label,
          style: DaywellTypography.label(color: fgColor)
              .copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _ToolbarPillToggle extends StatefulWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final bool isSelected;
  final bool isExpanded;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final VoidCallback onPressed;

  const _ToolbarPillToggle({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.isSelected,
    required this.isExpanded,
    required this.colorScheme,
    required this.semantic,
    required this.onPressed,
  });

  @override
  State<_ToolbarPillToggle> createState() => _ToolbarPillToggleState();
}

class _ToolbarPillToggleState extends State<_ToolbarPillToggle> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fgColor = widget.isSelected
        ? widget.colorScheme.onPrimaryContainer
        : widget.semantic.textSecondary;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        toggled: widget.isExpanded,
        child: TextButton(
          focusNode: _focusNode,
          onPressed: widget.onPressed,
          style: TextButton.styleFrom(
            foregroundColor: fgColor,
            backgroundColor: widget.isSelected
                ? widget.colorScheme.primaryContainer
                : widget.semantic.surfaceSubtle,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingSm,
              vertical: SharedDesignTokens.spacingXs,
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: DaywellIconSize.sm, color: fgColor),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              Text(
                widget.label,
                maxLines: 1,
                softWrap: false,
                style: DaywellTypography.label(color: fgColor),
              ),
              const SizedBox(width: 2),
              Icon(
                widget.isExpanded
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
                size: DaywellIconSize.xs,
                color: fgColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarDrawerAction extends StatefulWidget {
  final IconData? icon;
  final String label;
  final String tooltip;
  final bool isSelected;
  final ColorScheme colorScheme;
  final DaywellSemanticColors semantic;
  final VoidCallback? onPressed;

  const _ToolbarDrawerAction({
    this.icon,
    required this.label,
    required this.tooltip,
    required this.isSelected,
    required this.colorScheme,
    required this.semantic,
    required this.onPressed,
  });

  @override
  State<_ToolbarDrawerAction> createState() => _ToolbarDrawerActionState();
}

class _ToolbarDrawerActionState extends State<_ToolbarDrawerAction> {
  late final FocusNode _focusNode = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final fgColor = widget.isSelected
        ? widget.colorScheme.onPrimaryContainer
        : enabled
            ? widget.semantic.textPrimary
            : widget.semantic.textMuted.withValues(alpha: 0.45);
    return Tooltip(
      message: widget.tooltip,
      child: TextButton(
        focusNode: _focusNode,
        onPressed: widget.onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fgColor,
          backgroundColor: widget.isSelected
              ? widget.colorScheme.primaryContainer
              : widget.semantic.card,
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            side: BorderSide(
              color: widget.isSelected
                  ? widget.colorScheme.primary.withValues(alpha: 0.4)
                  : widget.semantic.divider,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[
              Icon(widget.icon, size: DaywellIconSize.sm, color: fgColor),
              const SizedBox(width: SharedDesignTokens.spacingXs),
            ],
            Text(
              widget.label,
              style: DaywellTypography.label(color: fgColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarContextChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final double? maxWidth;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  const _ToolbarContextChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.maxWidth,
    required this.colorScheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: maxWidth != null
                ? BoxConstraints(
                    minWidth: 48,
                    maxWidth: maxWidth!,
                    minHeight: 48,
                  )
                : const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1.0,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingCompact,
                  vertical: SharedDesignTokens.spacingXs,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: DaywellIconSize.sm,
                      color: colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.label(
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChecklistStatusChip extends StatelessWidget {
  final NoteChecklistLineStatus checklist;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  const _ChecklistStatusChip({
    required this.checklist,
    required this.colorScheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final statusLabel =
        checklist.checked ? 'Mark item incomplete' : 'Mark item complete';
    return Tooltip(
      message: statusLabel,
      child: Semantics(
        button: true,
        checked: checklist.checked,
        label: statusLabel,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1.0,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingCompact,
                  vertical: SharedDesignTokens.spacingXs,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      checklist.checked
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: DaywellIconSize.sm,
                      color: colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingXs),
                    Text(
                      checklist.checked ? 'Checked' : 'Check item',
                      style: DaywellTypography.label(
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
