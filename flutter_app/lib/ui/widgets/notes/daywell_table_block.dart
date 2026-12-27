import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';

/// Shared metrics for Daywell's resizable Notes table block component.
class DaywellTableMetrics {
  const DaywellTableMetrics._();

  /// Touch target width for column resize handles (within the 24-48dp range).
  static const double resizeHandleTouchWidth = 32.0;

  /// Step size used by accessible (TalkBack / Switch Access) resize actions.
  static const double accessibleResizeStep = 24.0;

  /// Visible hairline thickness of the active drag guide indicator.
  static const double activeGuideWidth = 2.0;

  /// Cell content padding that keeps editable text clear of handle edges.
  static const EdgeInsets cellPadding = EdgeInsets.symmetric(
    horizontal: SharedDesignTokens.spacingSm + SharedDesignTokens.spacingXs,
    vertical: SharedDesignTokens.spacingSm,
  );
}

/// Builds Daywell's custom table block with touch-friendly column resizing,
/// live drag preview, single-transaction commit, and TalkBack/Switch Access
/// resize actions.
///
/// Uses [readEditorState] and [isEditable] callbacks matching
/// `_DaywellAdaptivePageBlockComponentBuilder` so the block never depends on
/// unverified `appflowy_editor` internal mixins or `table/cell` builders.
class DaywellTableBlockComponentBuilder extends BlockComponentBuilder {
  DaywellTableBlockComponentBuilder({
    super.configuration,
    required this.readEditorState,
    required this.isEditable,
  });

  final EditorState Function() readEditorState;
  final bool Function() isEditable;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellTableBlockComponentWidget(
      key: node.key,
      node: node,
      readEditorState: readEditorState,
      isEditable: isEditable,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (BuildContext context, BlockComponentActionState state) =>
          actionBuilder(blockComponentContext, state),
      actionTrailingBuilder: (
        BuildContext context,
        BlockComponentActionState state,
      ) {
        return actionTrailingBuilder(blockComponentContext, state);
      },
    );
  }

  @override
  BlockComponentValidate get validate =>
      (Node node) => node.children.isNotEmpty;
}

class _DaywellTableBlockComponentWidget extends BlockComponentStatefulWidget {
  const _DaywellTableBlockComponentWidget({
    super.key,
    required super.node,
    required this.readEditorState,
    required this.isEditable,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final EditorState Function() readEditorState;
  final bool Function() isEditable;

  @override
  State<_DaywellTableBlockComponentWidget> createState() =>
      _DaywellTableBlockComponentWidgetState();
}

class _DaywellTableBlockComponentWidgetState
    extends State<_DaywellTableBlockComponentWidget> {
  EditorState? _subscribedEditorState;
  StreamSubscription<dynamic>? _transactionSub;

  int? _activeBoundaryIndex;
  List<double>? _dragBaseWidths;
  List<double>? _previewWidths;
  double _cumulativeDragDx = 0.0;

  @override
  void initState() {
    super.initState();
    _syncEditorSubscription();
  }

  @override
  void didUpdateWidget(covariant _DaywellTableBlockComponentWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncEditorSubscription();
    if (!identical(oldWidget.node, widget.node) ||
        !widget.isEditable() ||
        !widget.readEditorState().editable) {
      _clearDragPreview();
    }
  }

  @override
  void dispose() {
    _transactionSub?.cancel();
    _transactionSub = null;
    _subscribedEditorState = null;
    super.dispose();
  }

  void _syncEditorSubscription() {
    final currentEditorState = widget.readEditorState();
    if (identical(_subscribedEditorState, currentEditorState)) {
      return;
    }
    _transactionSub?.cancel();
    _subscribedEditorState = currentEditorState;
    _transactionSub = currentEditorState.transactionStream.listen((_) {
      if (!mounted ||
          currentEditorState.isDisposed ||
          widget.node.parent == null) {
        return;
      }
      if (_activeBoundaryIndex == null) {
        setState(() {});
      }
    });
  }

  Node _currentTableNode(EditorState editorState) {
    if (widget.node.path.isNotEmpty) {
      final live = editorState.document.nodeAtPath(widget.node.path);
      if (live != null && live.type == TableBlockKeys.type) {
        return live;
      }
    }
    return widget.node;
  }

  List<double> _resolveStoredWidths(Node tableNode, int colsLen) {
    return NoteDocumentCodec.normalizeTableColumnWidths(
      tableNode.attributes[NoteDocumentCodec.tableColWidthsKey],
      colsLen: colsLen,
    );
  }

  bool _widthsDiffer(List<double> a, List<double> b) {
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.01) {
        return true;
      }
    }
    return false;
  }

  void _clearDragPreview() {
    _activeBoundaryIndex = null;
    _dragBaseWidths = null;
    _previewWidths = null;
    _cumulativeDragDx = 0.0;
  }

  void _commitWidths(
    EditorState editorState,
    Node tableNode,
    List<double> baseWidths,
    List<double> nextWidths,
  ) {
    if (editorState.isDisposed ||
        !widget.isEditable() ||
        !editorState.editable) {
      return;
    }
    if (!_widthsDiffer(baseWidths, nextWidths)) {
      return;
    }
    final tx = editorState.transaction;
    tx.updateNode(
      tableNode,
      <String, dynamic>{
        NoteDocumentCodec.tableColWidthsKey: List<double>.from(nextWidths),
      },
    );
    unawaited(editorState.apply(tx));
  }

  void _handleDragStart(int boundaryIndex, List<double> currentWidths) {
    final editorState = widget.readEditorState();
    if (!widget.isEditable() || !editorState.editable) {
      return;
    }
    setState(() {
      _activeBoundaryIndex = boundaryIndex;
      _dragBaseWidths = List<double>.from(currentWidths);
      _previewWidths = List<double>.from(currentWidths);
      _cumulativeDragDx = 0.0;
    });
  }

  void _handleDragUpdate(int boundaryIndex, double deltaDx) {
    final baseWidths = _dragBaseWidths;
    final preview = _previewWidths;
    if (_activeBoundaryIndex != boundaryIndex ||
        baseWidths == null ||
        preview == null) {
      return;
    }
    _cumulativeDragDx += deltaDx;
    final updated = NoteDocumentCodec.resizeTableColumnsForBoundary(
      baseWidths,
      boundaryIndex: boundaryIndex,
      delta: _cumulativeDragDx,
    );
    if (_widthsDiffer(preview, updated)) {
      setState(() {
        _previewWidths = updated;
      });
    }
  }

  void _handleDragEnd(int boundaryIndex) {
    final wasActive = _activeBoundaryIndex == boundaryIndex;
    final editorState = widget.readEditorState();
    final tableNode = _currentTableNode(editorState);
    final baseWidths = _dragBaseWidths;
    final finalWidths = _previewWidths;
    setState(_clearDragPreview);
    if (wasActive && baseWidths != null && finalWidths != null) {
      _commitWidths(editorState, tableNode, baseWidths, finalWidths);
    }
  }

  void _handleDragCancel() {
    if (_activeBoundaryIndex != null || _previewWidths != null) {
      setState(_clearDragPreview);
    }
  }

  void _handleAccessibleAdjust(int boundaryIndex, double delta) {
    final editorState = widget.readEditorState();
    final tableNode = _currentTableNode(editorState);
    final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    if (colsLen <= 0) return;
    final baseWidths = _resolveStoredWidths(tableNode, colsLen);
    final nextWidths = NoteDocumentCodec.resizeTableColumnsForBoundary(
      baseWidths,
      boundaryIndex: boundaryIndex,
      delta: delta,
    );
    _commitWidths(editorState, tableNode, baseWidths, nextWidths);
  }

  Node? _findCellNode(Node tableNode, int col, int row) {
    for (final child in tableNode.children) {
      if (child.attributes[TableCellBlockKeys.colPosition] == col &&
          child.attributes[TableCellBlockKeys.rowPosition] == row) {
        return child;
      }
    }
    return null;
  }

  Widget _buildCellContent(
    BuildContext context,
    EditorState editorState,
    Node? cellNode,
  ) {
    if (cellNode == null || cellNode.children.isEmpty) {
      return const SizedBox(
        height: NoteDocumentCodec.defaultTableRowHeight -
            (SharedDesignTokens.spacingSm * 2),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: cellNode.children
          .map(
            (Node child) => editorState.renderer.build(context, child),
          )
          .toList(),
    );
  }

  Widget _buildResizeHandle(
    BuildContext context, {
    required Node tableNode,
    required int boundaryIndex,
    required int colsLen,
    required double centerX,
    required List<double> effectiveWidths,
    required Color activeGuideColor,
  }) {
    final isLastEdge = boundaryIndex == colsLen - 1;
    final isActive = _activeBoundaryIndex == boundaryIndex;
    final leftColNum = boundaryIndex + 1;
    final rightColNum = boundaryIndex + 2;
    final leftWidthPx = effectiveWidths[boundaryIndex].round();
    final label = isLastEdge
        ? 'Resize column $leftColNum width'
        : 'Resize column $leftColNum and column $rightColNum boundary';
    final value = isLastEdge
        ? 'Column $leftColNum: $leftWidthPx px'
        : 'Column $leftColNum: $leftWidthPx px, '
            'Column $rightColNum: ${effectiveWidths[boundaryIndex + 1].round()} px';
    final widenLabel = 'Widen column $leftColNum';
    final narrowLabel = 'Narrow column $leftColNum';

    final actions = <CustomSemanticsAction, VoidCallback>{
      CustomSemanticsAction(label: widenLabel): () => _handleAccessibleAdjust(
            boundaryIndex,
            DaywellTableMetrics.accessibleResizeStep,
          ),
      CustomSemanticsAction(label: narrowLabel): () => _handleAccessibleAdjust(
            boundaryIndex,
            -DaywellTableMetrics.accessibleResizeStep,
          ),
    };

    const touchWidth = DaywellTableMetrics.resizeHandleTouchWidth;

    return Positioned(
      key: ValueKey<String>(
        'daywell_table_resize_handle_${tableNode.path.join('_')}_$boundaryIndex',
      ),
      left: centerX - (touchWidth / 2.0),
      top: 0,
      bottom: 0,
      width: touchWidth,
      child: Semantics(
        label: label,
        value: value,
        customSemanticsActions: actions,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) =>
              _handleDragStart(boundaryIndex, effectiveWidths),
          onHorizontalDragUpdate: (DragUpdateDetails details) =>
              _handleDragUpdate(boundaryIndex, details.delta.dx),
          onHorizontalDragEnd: (_) => _handleDragEnd(boundaryIndex),
          onHorizontalDragCancel: _handleDragCancel,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              width: isActive ? DaywellTableMetrics.activeGuideWidth : 1.0,
              color: isActive ? activeGuideColor : Colors.transparent,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editorState = widget.readEditorState();
    final tableNode = _currentTableNode(editorState);
    final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    final rowsLen = tableNode.attributes[TableBlockKeys.rowsLen] as int? ?? 0;
    if (colsLen <= 0 || rowsLen <= 0) {
      return const SizedBox.shrink();
    }

    final colors = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final hostDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final canEdit = widget.isEditable() && editorState.editable;

    final storedWidths = _resolveStoredWidths(tableNode, colsLen);
    final effectiveWidths =
        (_previewWidths != null && _previewWidths!.length == colsLen)
            ? _previewWidths!
            : storedWidths;

    var totalTableWidth = 0.0;
    final columnWidths = <int, TableColumnWidth>{};
    final boundaryCenters = <double>[];
    for (var c = 0; c < colsLen; c++) {
      columnWidths[c] = FixedColumnWidth(effectiveWidths[c]);
      totalTableWidth += effectiveWidths[c];
      boundaryCenters.add(totalTableWidth);
    }

    final tableRows = List<TableRow>.generate(rowsLen, (int r) {
      final isHeader = r == 0;
      return TableRow(
        decoration:
            isHeader ? BoxDecoration(color: colors.surfaceSubtle) : null,
        children: List<Widget>.generate(colsLen, (int c) {
          final cellNode = _findCellNode(tableNode, c, r);
          return Container(
            key: ValueKey<String>(
              'daywell_table_cell_${tableNode.path.join('_')}_${r}_$c',
            ),
            constraints: const BoxConstraints(
              minHeight: NoteDocumentCodec.defaultTableRowHeight,
            ),
            padding: DaywellTableMetrics.cellPadding,
            child: Directionality(
              textDirection: hostDirection,
              child: _buildCellContent(context, editorState, cellNode),
            ),
          );
        }),
      );
    });

    final trailingHandleSpace =
        canEdit ? DaywellTableMetrics.resizeHandleTouchWidth / 2.0 : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SharedDesignTokens.spacingSm,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: totalTableWidth + trailingHandleSpace,
            child: Stack(
              children: <Widget>[
                SizedBox(
                  width: totalTableWidth,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      SharedDesignTokens.radiusSm,
                    ),
                    child: Table(
                      key: ValueKey<String>(
                        'daywell_table_grid_${tableNode.path.join('_')}',
                      ),
                      columnWidths: columnWidths,
                      defaultVerticalAlignment: TableCellVerticalAlignment.top,
                      border: TableBorder.all(
                        color: colors.divider,
                        width: 1.0,
                      ),
                      children: tableRows,
                    ),
                  ),
                ),
                if (canEdit)
                  for (var b = 0; b < colsLen; b++)
                    _buildResizeHandle(
                      context,
                      tableNode: tableNode,
                      boundaryIndex: b,
                      colsLen: colsLen,
                      centerX: boundaryCenters[b],
                      effectiveWidths: effectiveWidths,
                      activeGuideColor: colorScheme.primary,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
