import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';

/// Lightweight, non-focus-stealing floating clipboard toolbar for Android/iOS
/// Edit mode, hosted inside AppFlowy's [MobileFloatingToolbar] overlay entry.
class DaywellMobileClipboardToolbar extends StatelessWidget {
  static const Key toolbarKey = Key('daywell_mobile_clipboard_toolbar');
  static const double toolbarHeight = 48.0;
  static const double _edgePadding = SharedDesignTokens.spacingSm;
  static const double _fallbackLineHeight = 24.0;

  final EditorState editorState;
  final Offset anchor;
  final VoidCallback onClose;

  const DaywellMobileClipboardToolbar({
    super.key,
    required this.editorState,
    required this.anchor,
    required this.onClose,
  });

  static bool _hasNonEmptyTextSelection(EditorState editorState) {
    if (editorState.isDisposed) return false;
    final Selection? selection = editorState.selection?.normalized;
    if (selection == null || selection.isCollapsed) return false;
    return editorState.getTextInSelection(selection).join('\n').isNotEmpty;
  }

  void _handleCopy() {
    if (!_hasNonEmptyTextSelection(editorState)) return;
    copyCommand.execute(editorState);
    onClose();
  }

  void _handleCut() {
    if (!_hasNonEmptyTextSelection(editorState)) return;
    cutCommand.execute(editorState);
    onClose();
  }

  void _handlePaste() {
    if (editorState.isDisposed || editorState.selection == null) return;
    onClose();
    unawaited(_pasteSafely(editorState));
  }

  static Future<void> _pasteSafely(EditorState editorState) async {
    try {
      final AppFlowyClipboardData data = await AppFlowyClipboard.getData();
      final bool hasHtml = data.html != null && data.html!.isNotEmpty;
      final bool hasText = data.text != null && data.text!.isNotEmpty;
      if (!hasHtml && !hasText) return;
      if (editorState.isDisposed || editorState.selection == null) return;
      pasteCommand.execute(editorState);
    } catch (_) {
      // Ignore platform clipboard access failures safely without mutating.
    }
  }

  void _handleSelectAll() {
    if (editorState.isDisposed || editorState.document.root.children.isEmpty) {
      return;
    }
    selectAllCommand.execute(editorState);
    final Selection? updated = editorState.selection;
    if (updated == null || updated.isCollapsed) {
      onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (editorState.isDisposed || editorState.selection == null) {
      return const SizedBox.shrink();
    }

    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final DaywellSemanticColors semantic = context.daywellColors;
    final MediaQueryData mediaQuery = MediaQuery.of(context);

    final bool canCopyOrCut = _hasNonEmptyTextSelection(editorState);
    final bool canSelectAll = editorState.document.root.children.isNotEmpty;

    double lineBottom = anchor.dy + _fallbackLineHeight;
    final List<Rect> rects = editorState.selectionRects();
    for (final Rect rect in rects) {
      if ((rect.top - anchor.dy).abs() < 1.0 && rect.bottom > anchor.dy) {
        lineBottom = rect.bottom;
        break;
      }
    }

    final double padLeft = mediaQuery.padding.left + _edgePadding;
    final double padTop = mediaQuery.padding.top + _edgePadding;
    final double padRight = mediaQuery.padding.right + _edgePadding;
    final double padBottom = math.max(
          mediaQuery.padding.bottom,
          mediaQuery.viewInsets.bottom,
        ) +
        _edgePadding;

    final Offset localAnchorAbove = Offset(
      anchor.dx - padLeft,
      anchor.dy - _edgePadding - padTop,
    );
    final Offset localAnchorBelow = Offset(
      anchor.dx - padLeft,
      lineBottom + _edgePadding - padTop,
    );

    final BorderRadius radius = BorderRadius.circular(
      SharedDesignTokens.radiusMd,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(padLeft, padTop, padRight, padBottom),
      child: CustomSingleChildLayout(
        delegate: TextSelectionToolbarLayoutDelegate(
          anchorAbove: localAnchorAbove,
          anchorBelow: localAnchorBelow,
        ),
        child: Focus(
          canRequestFocus: false,
          descendantsAreFocusable: false,
          child: Semantics(
            key: toolbarKey,
            container: true,
            label: 'Text selection actions',
            child: Material(
              color: semantic.elevated,
              elevation: 4,
              shadowColor: colorScheme.shadow.withValues(alpha: 0.24),
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: semantic.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: toolbarHeight,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      _DaywellMobileClipboardButton(
                        label: 'Copy',
                        enabled: canCopyOrCut,
                        onPressed: _handleCopy,
                      ),
                      SizedBox(
                        height: 24.0,
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: semantic.divider,
                        ),
                      ),
                      _DaywellMobileClipboardButton(
                        label: 'Cut',
                        enabled: canCopyOrCut,
                        onPressed: _handleCut,
                      ),
                      SizedBox(
                        height: 24.0,
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: semantic.divider,
                        ),
                      ),
                      _DaywellMobileClipboardButton(
                        label: 'Paste',
                        enabled: true,
                        onPressed: _handlePaste,
                      ),
                      SizedBox(
                        height: 24.0,
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: semantic.divider,
                        ),
                      ),
                      _DaywellMobileClipboardButton(
                        label: 'Select all',
                        enabled: canSelectAll,
                        onPressed: _handleSelectAll,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DaywellMobileClipboardButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  const _DaywellMobileClipboardButton({
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final DaywellSemanticColors semantic = context.daywellColors;
    final TextStyle baseStyle = Theme.of(context).textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w500);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        canRequestFocus: false,
        onTap: enabled ? onPressed : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 48.0,
            minHeight: DaywellMobileClipboardToolbar.toolbarHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingCompact,
            ),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: baseStyle.copyWith(
                  color: enabled ? semantic.textPrimary : semantic.textDisabled,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
