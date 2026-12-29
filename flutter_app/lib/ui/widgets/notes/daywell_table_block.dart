import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';

/// Shared metrics for Daywell's resizable Notes table block component.
class DaywellTableMetrics {
  const DaywellTableMetrics._();

  /// Touch target width for column resize handles (within the 24-48dp range).
  /// Matches the combined horizontal padding (`12dp` + `12dp`) so handles sit
  /// in the cell padding gutter without overlapping editable text.
  static const double resizeHandleTouchWidth = 24.0;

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
    this.onSelectPosition,
    this.onTapClaimed,
  });

  final EditorState Function() readEditorState;
  final bool Function() isEditable;
  final void Function(Selection selection)? onSelectPosition;
  final VoidCallback? onTapClaimed;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellTableBlockComponentWidget(
      key: node.key,
      node: node,
      readEditorState: readEditorState,
      isEditable: isEditable,
      onSelectPosition: onSelectPosition,
      onTapClaimed: onTapClaimed,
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

  static Node? _firstEditableDescendantNode(Node node) {
    if (node.delta != null) return node;
    for (final child in node.children) {
      final found = _firstEditableDescendantNode(child);
      if (found != null) return found;
    }
    return null;
  }

  static RenderParagraph? _findDescendantRenderParagraph(
    RenderObject? root, {
    String? expectedText,
  }) {
    if (root == null) return null;
    RenderParagraph? exactMatch;
    RenderParagraph? nonEmptyMatch;
    RenderParagraph? firstMatch;

    void visit(RenderObject node) {
      if (exactMatch != null) return;
      if (node is RenderParagraph &&
          node.hasSize &&
          node.size.width > 0 &&
          node.size.height > 0) {
        firstMatch ??= node;
        final plainText = node.text.toPlainText();
        if (expectedText != null && plainText == expectedText) {
          exactMatch = node;
          return;
        }
        if (plainText.isNotEmpty) {
          nonEmptyMatch ??= node;
        }
        return;
      }
      node.visitChildren(visit);
    }

    visit(root);
    if (expectedText != null && expectedText.isNotEmpty) {
      return exactMatch ?? nonEmptyMatch;
    }
    return exactMatch ?? nonEmptyMatch ?? firstMatch;
  }

  /// Resolves the document [Position] inside [cellNode] corresponding to
  /// [globalPosition] using pure Flutter [RenderBox] / [RenderParagraph] layout.
  ///
  /// In Edit mode, Daywell renders inline wiki-links as plain [TextSpan]s
  /// (never `WidgetSpan`s), so [RenderParagraph.getPositionForOffset] maps 1:1
  /// to UTF-16 document offsets in `delta`.
  static Position? resolvePositionInCell(
    Node cellNode,
    Offset globalPosition,
  ) {
    final children = cellNode.children;
    if (children.isEmpty) {
      return null;
    }

    Node? targetChild;
    var bestDistance = double.infinity;
    for (final child in children) {
      final box = child.key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        final top = box.localToGlobal(Offset.zero).dy;
        final bottom = top + box.size.height;
        if (globalPosition.dy >= top && globalPosition.dy <= bottom) {
          targetChild = child;
          break;
        }
        final dist = globalPosition.dy < top
            ? top - globalPosition.dy
            : globalPosition.dy - bottom;
        if (dist < bestDistance) {
          bestDistance = dist;
          targetChild = child;
        }
      }
    }
    targetChild ??= children.first;

    final editableNode = _firstEditableDescendantNode(targetChild);
    final delta = editableNode?.delta;
    if (editableNode == null || delta == null) {
      return null;
    }
    if (delta.isEmpty) {
      return Position(path: List<int>.from(editableNode.path), offset: 0);
    }

    final paragraph = _findDescendantRenderParagraph(
      editableNode.key.currentContext?.findRenderObject(),
      expectedText: delta.toPlainText(),
    );
    var offset = delta.length;
    if (paragraph != null) {
      final localOffset = paragraph.globalToLocal(globalPosition);
      final textPosition = paragraph.getPositionForOffset(localOffset);
      offset = textPosition.offset.clamp(0, delta.length);
    }
    return Position(path: List<int>.from(editableNode.path), offset: offset);
  }

  /// Resolves the document [Position] inside [tableNode] at [globalPosition],
  /// returning `null` when [globalPosition] lies outside the rendered table.
  static Position? resolvePositionAtGlobalOffset(
    Node tableNode,
    Offset globalPosition,
  ) {
    if (tableNode.type != TableBlockKeys.type) return null;
    final tableBox = tableNode.key.currentContext?.findRenderObject();
    if (tableBox is! RenderBox || !tableBox.hasSize) return null;
    final tableRect = tableBox.localToGlobal(Offset.zero) & tableBox.size;
    if (!tableRect.contains(globalPosition)) return null;

    Node? bestCell;
    var bestDistanceSq = double.infinity;
    for (final cell in tableNode.children) {
      final box = cell.key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(globalPosition)) {
        bestCell = cell;
        break;
      }
      final clampedX = globalPosition.dx.clamp(rect.left, rect.right);
      final clampedY = globalPosition.dy.clamp(rect.top, rect.bottom);
      final dx = globalPosition.dx - clampedX;
      final dy = globalPosition.dy - clampedY;
      final distSq = (dx * dx) + (dy * dy);
      if (distSq < bestDistanceSq) {
        bestDistanceSq = distSq;
        bestCell = cell;
      }
    }
    if (bestCell == null) return null;
    return resolvePositionInCell(bestCell, globalPosition);
  }

  /// Returns offset `0` of the topmost, leftmost visible cell inside
  /// [tableNode] overlapping [visibleRect], or `null` if no cell is visible.
  static Position? resolveFirstVisiblePosition(
    Node tableNode,
    Rect visibleRect,
  ) {
    if (tableNode.type != TableBlockKeys.type) return null;
    Node? bestCell;
    var bestRow = 1 << 30;
    var bestCol = 1 << 30;
    for (final cell in tableNode.children) {
      final box = cell.key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final overlapsVertically =
          rect.bottom > visibleRect.top + 4.0 && rect.top < visibleRect.bottom;
      final overlapsHorizontally =
          rect.right > visibleRect.left && rect.left < visibleRect.right;
      if (!overlapsVertically || !overlapsHorizontally) continue;
      if (_firstEditableDescendantNode(cell) == null) continue;
      final row = cell.attributes[TableCellBlockKeys.rowPosition] as int? ?? 0;
      final col = cell.attributes[TableCellBlockKeys.colPosition] as int? ?? 0;
      if (row < bestRow || (row == bestRow && col < bestCol)) {
        bestRow = row;
        bestCol = col;
        bestCell = cell;
      }
    }
    final editable =
        bestCell == null ? null : _firstEditableDescendantNode(bestCell);
    if (editable == null) return null;
    return Position(path: List<int>.from(editable.path), offset: 0);
  }
}

class _DaywellTableBlockComponentWidget extends BlockComponentStatefulWidget {
  const _DaywellTableBlockComponentWidget({
    super.key,
    required super.node,
    required this.readEditorState,
    required this.isEditable,
    this.onSelectPosition,
    this.onTapClaimed,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final EditorState Function() readEditorState;
  final bool Function() isEditable;
  final void Function(Selection selection)? onSelectPosition;
  final VoidCallback? onTapClaimed;

  @override
  State<_DaywellTableBlockComponentWidget> createState() =>
      _DaywellTableBlockComponentWidgetState();
}

class _DaywellTableBlockComponentWidgetState
    extends State<_DaywellTableBlockComponentWidget> {
  EditorState? _subscribedEditorState;
  StreamSubscription<dynamic>? _transactionSub;
  int? _lastLayoutSnapshot;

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

  int _computeLayoutSnapshot(Node tableNode, bool canEdit) {
    final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    final rowsLen = tableNode.attributes[TableBlockKeys.rowsLen] as int? ?? 0;
    final widths = _resolveStoredWidths(tableNode, colsLen);
    var childHash = 0;
    for (final cell in tableNode.children) {
      var grandChildHash = 0;
      for (final child in cell.children) {
        grandChildHash = Object.hash(grandChildHash, identityHashCode(child));
      }
      childHash = Object.hash(
        childHash,
        identityHashCode(cell),
        cell.children.length,
        cell.attributes[TableCellBlockKeys.colPosition],
        cell.attributes[TableCellBlockKeys.rowPosition],
        grandChildHash,
      );
    }
    return Object.hash(
      Object.hashAll(tableNode.path),
      colsLen,
      rowsLen,
      Object.hashAll(widths),
      canEdit,
      childHash,
    );
  }

  void _syncEditorSubscription() {
    final currentEditorState = widget.readEditorState();
    if (identical(_subscribedEditorState, currentEditorState)) {
      return;
    }
    _transactionSub?.cancel();
    _subscribedEditorState = currentEditorState;
    final initialTable = _currentTableNode(currentEditorState);
    final initialCanEdit = widget.isEditable() && currentEditorState.editable;
    _lastLayoutSnapshot = _computeLayoutSnapshot(initialTable, initialCanEdit);
    _transactionSub = currentEditorState.transactionStream.listen((event) {
      if (!mounted ||
          currentEditorState.isDisposed ||
          widget.node.parent == null ||
          _activeBoundaryIndex != null) {
        return;
      }
      if (event.$1 != TransactionTime.after) {
        return;
      }
      final liveTable = _currentTableNode(currentEditorState);
      final canEdit = widget.isEditable() && currentEditorState.editable;
      final nextSnapshot = _computeLayoutSnapshot(liveTable, canEdit);
      if (nextSnapshot != _lastLayoutSnapshot) {
        _lastLayoutSnapshot = nextSnapshot;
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

  Selection? _resolveSelectionInCell(Node cellNode, Offset globalPosition) {
    final position = DaywellTableBlockComponentBuilder.resolvePositionInCell(
      cellNode,
      globalPosition,
    );
    return position == null ? null : Selection.collapsed(position);
  }

  void _dispatchCellSelection(EditorState editorState, Selection selection) {
    final onSelectPosition = widget.onSelectPosition;
    if (onSelectPosition != null) {
      onSelectPosition(selection);
      return;
    }
    if (editorState.isDisposed || !widget.isEditable()) {
      return;
    }
    final keyboardService = editorState.service.keyboardService;
    keyboardService?.enable();
    unawaited(
      editorState.updateSelectionWithReason(
        selection,
        reason: SelectionUpdateReason.uiEvent,
      ),
    );
    final isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (keyboardService != null && isMobile) {
      try {
        keyboardService.enableKeyBoard(selection);
      } on UnimplementedError catch (_) {
        // Ignore on platforms where mobile IME service is stubbed.
      }
      unawaited(
        SystemChannels.textInput
            .invokeMethod<void>('TextInput.show')
            .catchError((Object _) {}),
      );
    }
  }

  void _handleCellTap(
    EditorState editorState,
    Node cellNode,
    Offset globalPosition,
  ) {
    if (!mounted ||
        editorState.isDisposed ||
        cellNode.parent == null ||
        !widget.isEditable() ||
        !editorState.editable) {
      return;
    }
    if (cellNode.children.isEmpty) {
      widget.onTapClaimed?.call();
      final insertPath = <int>[...cellNode.path, 0];
      final selection = Selection.collapsed(
        Position(path: insertPath, offset: 0),
      );
      final tx = editorState.transaction;
      tx.insertNode(insertPath, paragraphNode());
      tx.afterSelection = selection;
      unawaited(
        editorState.apply(tx).then((_) {
          if (mounted && !editorState.isDisposed) {
            _dispatchCellSelection(editorState, selection);
          }
        }),
      );
      return;
    }
    final selection = _resolveSelectionInCell(cellNode, globalPosition);
    if (selection != null) {
      _dispatchCellSelection(editorState, selection);
    }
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
    _lastLayoutSnapshot = _computeLayoutSnapshot(tableNode, canEdit);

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
          final contentWithPadding = Padding(
            padding: DaywellTableMetrics.cellPadding,
            child: Directionality(
              textDirection: hostDirection,
              child: _buildCellContent(context, editorState, cellNode),
            ),
          );
          final paddedContent = cellNode == null
              ? contentWithPadding
              : KeyedSubtree(
                  key: cellNode.key,
                  child: contentWithPadding,
                );
          return Container(
            key: ValueKey<String>(
              'daywell_table_cell_${tableNode.path.join('_')}_${r}_$c',
            ),
            constraints: const BoxConstraints(
              minHeight: NoteDocumentCodec.defaultTableRowHeight,
            ),
            child: (canEdit && cellNode != null)
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (TapUpDetails details) => _handleCellTap(
                      editorState,
                      cellNode,
                      details.globalPosition,
                    ),
                    child: paddedContent,
                  )
                : paddedContent,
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
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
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
