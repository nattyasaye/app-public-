import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';

import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_models.dart';
import 'appflowy_markdown_codec.dart';

/// Immutable snapshot of active formatting, block type, checklist state, and
/// wiki-link context derived from an [EditorState] selection.
class DaywellAppFlowyToolbarSnapshot {
  final bool heading1;
  final bool heading2;
  final bool heading3;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final bool bulletList;
  final bool numberedList;
  final bool checklist;
  final bool blockquote;
  final bool inlineCode;
  final bool codeBlock;
  final bool canUndo;
  final bool canRedo;
  final bool canIndent;
  final bool canOutdent;
  final bool inTable;
  final int tableRowIndex;
  final int tableColIndex;
  final int tableRowsLen;
  final int tableColsLen;
  final NoteChecklistLineStatus? activeChecklist;
  final String? activeInternalLinkTarget;
  final String? activeExternalLinkUrl;
  final String? activeExternalLinkText;
  final bool isInsideEmptyWikiBrackets;

  const DaywellAppFlowyToolbarSnapshot({
    this.heading1 = false,
    this.heading2 = false,
    this.heading3 = false,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.bulletList = false,
    this.numberedList = false,
    this.checklist = false,
    this.blockquote = false,
    this.inlineCode = false,
    this.codeBlock = false,
    this.canUndo = false,
    this.canRedo = false,
    this.canIndent = false,
    this.canOutdent = false,
    this.inTable = false,
    this.tableRowIndex = -1,
    this.tableColIndex = -1,
    this.tableRowsLen = 0,
    this.tableColsLen = 0,
    this.activeChecklist,
    this.activeInternalLinkTarget,
    this.activeExternalLinkUrl,
    this.activeExternalLinkText,
    this.isInsideEmptyWikiBrackets = false,
  });

  bool sameUiState(DaywellAppFlowyToolbarSnapshot other) {
    return heading1 == other.heading1 &&
        heading2 == other.heading2 &&
        heading3 == other.heading3 &&
        bold == other.bold &&
        italic == other.italic &&
        underline == other.underline &&
        strikethrough == other.strikethrough &&
        bulletList == other.bulletList &&
        numberedList == other.numberedList &&
        checklist == other.checklist &&
        blockquote == other.blockquote &&
        inlineCode == other.inlineCode &&
        codeBlock == other.codeBlock &&
        canUndo == other.canUndo &&
        canRedo == other.canRedo &&
        canIndent == other.canIndent &&
        canOutdent == other.canOutdent &&
        inTable == other.inTable &&
        tableRowIndex == other.tableRowIndex &&
        tableColIndex == other.tableColIndex &&
        tableRowsLen == other.tableRowsLen &&
        tableColsLen == other.tableColsLen &&
        activeChecklist?.lineIndex == other.activeChecklist?.lineIndex &&
        activeChecklist?.checked == other.activeChecklist?.checked &&
        activeInternalLinkTarget == other.activeInternalLinkTarget &&
        activeExternalLinkUrl == other.activeExternalLinkUrl &&
        activeExternalLinkText == other.activeExternalLinkText &&
        isInsideEmptyWikiBrackets == other.isInsideEmptyWikiBrackets;
  }
}

/// Immutable snapshot of an [EditorState] selection captured before opening a
/// modal route (such as the internal-link picker or external-link dialog) so
/// that focus loss on Android cannot silently drop or misplace the user's
/// original caret or expanded range.
@immutable
class DaywellEditorSelectionSnapshot {
  final EditorState editorState;
  final Selection? selection;

  const DaywellEditorSelectionSnapshot({
    required this.editorState,
    required this.selection,
  });

  /// Captures the current selection of [editorState], copying node paths so
  /// later tree edits cannot mutate the saved coordinates.
  factory DaywellEditorSelectionSnapshot.capture(EditorState editorState) {
    final Selection? raw =
        editorState.isDisposed ? null : editorState.selection;
    final Selection? cloned = raw == null
        ? null
        : Selection(
            start: Position(
              path: List<int>.from(raw.start.path),
              offset: raw.start.offset,
            ),
            end: Position(
              path: List<int>.from(raw.end.path),
              offset: raw.end.offset,
            ),
          );
    return DaywellEditorSelectionSnapshot(
      editorState: editorState,
      selection: cloned,
    );
  }

  /// Returns whether [candidate] still points to valid positions inside
  /// [document].
  static bool isSelectionValidForDocument(
    Document document,
    Selection candidate,
  ) {
    bool isPositionValid(Position pos) {
      if (pos.path.isEmpty || pos.offset < 0) return false;
      final Node? node = document.nodeAtPath(pos.path);
      if (node == null) return false;
      final Delta? delta = node.delta;
      if (delta == null) {
        return pos.offset == 0;
      }
      return pos.offset <= delta.length;
    }

    return isPositionValid(candidate.start) && isPositionValid(candidate.end);
  }

  /// Restores [selection] onto [activeEditorState] only when:
  /// - [activeEditorState] is still the exact same, non-disposed instance,
  /// - [activeEditorState.selection] was cleared (`null`), never overwriting
  ///   a surviving or newer non-null selection made by the user, and
  /// - [selection] is still valid for the current document.
  Future<bool> restoreIfCleared(
    EditorState activeEditorState, {
    SelectionUpdateReason reason = SelectionUpdateReason.uiEvent,
  }) async {
    final Selection? saved = selection;
    if (saved == null ||
        !identical(activeEditorState, editorState) ||
        activeEditorState.isDisposed) {
      return false;
    }
    if (activeEditorState.selection != null) {
      return false;
    }
    if (!isSelectionValidForDocument(activeEditorState.document, saved)) {
      return false;
    }
    await activeEditorState.updateSelectionWithReason(
      saved,
      reason: reason,
    );
    return true;
  }
}

/// Pure UI-layer AppFlowy [EditorState] inspection and transaction commands
/// powering Daywell's Notes formatting toolbar, interactive checklists, and
/// `[[Note Title]]` internal links.
class DaywellAppFlowyEditorCommands {
  const DaywellAppFlowyEditorCommands._();

  static final RegExp wikiLinkPattern = RegExp(r'\[\[([^\]\r\n]+?)\]\]');
  static final RegExp _anyWikiBracketsPattern =
      RegExp(r'\[\[([^\]\r\n]*?)\]\]');
  static const int _maxListIndentDepth = 6;

  /// Inspects [editorState]'s current selection and returns toolbar highlights,
  /// undo/redo readiness, list nesting, active table coordinates, checklist
  /// status, external link status, and active wiki-link context.
  static DaywellAppFlowyToolbarSnapshot inspectSelection(
    EditorState editorState,
  ) {
    final canUndo = editorState.undoManager.undoStack.isNonEmpty;
    final canRedo = editorState.undoManager.redoStack.isNonEmpty;
    final rawSelection = editorState.selection;
    if (rawSelection == null) {
      return DaywellAppFlowyToolbarSnapshot(
        canUndo: canUndo,
        canRedo: canRedo,
      );
    }
    final selection = rawSelection.normalized;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final selectedNodes = _collectSelectedBlockNodes(
      editorState.document,
      selection,
    );

    final bool heading1 = selectedNodes.isNotEmpty &&
        selectedNodes.every(
          (Node n) =>
              n.type == HeadingBlockKeys.type &&
              n.attributes[HeadingBlockKeys.level] == 1,
        );
    final bool heading2 = selectedNodes.isNotEmpty &&
        selectedNodes.every(
          (Node n) =>
              n.type == HeadingBlockKeys.type &&
              n.attributes[HeadingBlockKeys.level] == 2,
        );
    final bool heading3 = selectedNodes.isNotEmpty &&
        selectedNodes.every(
          (Node n) =>
              n.type == HeadingBlockKeys.type &&
              n.attributes[HeadingBlockKeys.level] == 3,
        );
    final bool bulletList = selectedNodes.isNotEmpty &&
        selectedNodes.every((Node n) => n.type == BulletedListBlockKeys.type);
    final bool numberedList = selectedNodes.isNotEmpty &&
        selectedNodes.every((Node n) => n.type == NumberedListBlockKeys.type);
    final bool checklist = selectedNodes.isNotEmpty &&
        selectedNodes.every((Node n) => n.type == TodoListBlockKeys.type);
    final bool blockquote = selectedNodes.isNotEmpty &&
        selectedNodes.every((Node n) => n.type == QuoteBlockKeys.type);
    final bool codeBlock = selectedNodes.isNotEmpty &&
        selectedNodes.every(
          (Node n) => n.type == DaywellAppFlowyMarkdownCodec.codeBlockType,
        );

    NoteChecklistLineStatus? activeChecklist;
    if (startNode != null && startNode.type == TodoListBlockKeys.type) {
      final isTodoChecked =
          startNode.attributes[TodoListBlockKeys.checked] == true;
      activeChecklist = NoteChecklistLineStatus(
        lineIndex: _todoNodeOrderIndex(editorState.document, startNode),
        checked: isTodoChecked,
      );
    }

    final String? activeWikiTarget = startNode != null &&
            startNode.type != DaywellAppFlowyMarkdownCodec.codeBlockType
        ? _resolveActiveInternalLinkTarget(
            startNode,
            selection.start.offset,
          )
        : null;

    final externalLinkSpan = startNode != null &&
            startNode.type != DaywellAppFlowyMarkdownCodec.codeBlockType &&
            startNode.delta != null
        ? _findAttributeSpanAt(
            startNode.delta!,
            BuiltInAttributeKey.href,
            selection,
          )
        : null;
    final String? activeExternalUrl = externalLinkSpan != null
        ? NoteDocumentCodec.sanitizeUrl(externalLinkSpan.value?.toString())
        : null;
    final String? activeExternalText =
        activeExternalUrl != null ? externalLinkSpan?.text : null;

    final bool isInsideEmptyWikiBrackets = startNode != null &&
        selection.isCollapsed &&
        startNode.type != DaywellAppFlowyMarkdownCodec.codeBlockType &&
        _isCursorInsideEmptyWikiBrackets(startNode, selection.start.offset);

    final tableCtx = _findTableContext(startNode);
    final bool inTable = tableCtx != null;

    return DaywellAppFlowyToolbarSnapshot(
      heading1: heading1,
      heading2: heading2,
      heading3: heading3,
      bold: _isInlineAttributeActive(
        editorState,
        selection,
        BuiltInAttributeKey.bold,
      ),
      italic: _isInlineAttributeActive(
        editorState,
        selection,
        BuiltInAttributeKey.italic,
      ),
      underline: _isInlineAttributeActive(
        editorState,
        selection,
        BuiltInAttributeKey.underline,
      ),
      strikethrough: _isInlineAttributeActive(
        editorState,
        selection,
        BuiltInAttributeKey.strikethrough,
      ),
      inlineCode: _isInlineAttributeActive(
        editorState,
        selection,
        BuiltInAttributeKey.code,
      ),
      bulletList: bulletList,
      numberedList: numberedList,
      checklist: checklist,
      blockquote: blockquote,
      codeBlock: codeBlock,
      canUndo: canUndo,
      canRedo: canRedo,
      canIndent: canIndentNode(startNode),
      canOutdent: canOutdentNode(startNode),
      inTable: inTable,
      tableRowIndex: tableCtx?.row ?? -1,
      tableColIndex: tableCtx?.col ?? -1,
      tableRowsLen: tableCtx?.rowsLen ?? 0,
      tableColsLen: tableCtx?.colsLen ?? 0,
      activeChecklist: activeChecklist,
      activeInternalLinkTarget: activeWikiTarget,
      activeExternalLinkUrl: activeExternalUrl,
      activeExternalLinkText: activeExternalText,
      isInsideEmptyWikiBrackets: isInsideEmptyWikiBrackets,
    );
  }

  /// Applies [action] from Daywell's formatting toolbar to [editorState].
  static Future<void> applyAction(
    EditorState editorState,
    NoteToolbarFormatAction action,
  ) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return;

    switch (action) {
      case NoteToolbarFormatAction.bold:
        await _toggleInlineAttribute(
          editorState,
          selection,
          BuiltInAttributeKey.bold,
        );
        return;
      case NoteToolbarFormatAction.italic:
        await _toggleInlineAttribute(
          editorState,
          selection,
          BuiltInAttributeKey.italic,
        );
        return;
      case NoteToolbarFormatAction.strikethrough:
        await _toggleInlineAttribute(
          editorState,
          selection,
          BuiltInAttributeKey.strikethrough,
        );
        return;
      case NoteToolbarFormatAction.inlineCode:
        await _toggleInlineAttribute(
          editorState,
          selection,
          BuiltInAttributeKey.code,
        );
        return;
      case NoteToolbarFormatAction.heading2:
      case NoteToolbarFormatAction.bulletList:
      case NoteToolbarFormatAction.numberedList:
      case NoteToolbarFormatAction.checklist:
      case NoteToolbarFormatAction.blockquote:
      case NoteToolbarFormatAction.codeBlock:
        await _toggleBlockType(editorState, selection, action);
        return;
      case NoteToolbarFormatAction.internalLink:
        await _applyInternalLinkAction(editorState, selection);
        return;
    }
  }

  /// Reverts the most recent edit recorded in [editorState]'s undo stack.
  static bool undo(EditorState editorState) {
    if (!editorState.undoManager.undoStack.isNonEmpty) {
      return false;
    }
    undoCommand.execute(editorState);
    return true;
  }

  /// Re-applies the most recent undone edit in [editorState]'s redo stack.
  static bool redo(EditorState editorState) {
    if (!editorState.undoManager.redoStack.isNonEmpty) {
      return false;
    }
    redoCommand.execute(editorState);
    return true;
  }

  /// Toggles inline underline (`BuiltInAttributeKey.underline`) on the current
  /// selection or cursor toggled style.
  static Future<void> toggleUnderline(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return;
    await _toggleInlineAttribute(
      editorState,
      selection,
      BuiltInAttributeKey.underline,
    );
  }

  /// Toggles Daywell heading [level] (1..3) on selected non-table block(s),
  /// reverting matching headings back to paragraphs while promoting nested list
  /// children cleanly, renumbering split numbered lists, and preserving
  /// selection.
  static Future<void> toggleHeadingLevel(
    EditorState editorState,
    int level,
  ) async {
    final clampedLevel = level.clamp(1, 3);
    final selection = _ensureSelection(editorState);
    if (selection == null) return;

    final targets = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type != TableBlockKeys.type && !_isInsideTableCell(n),
        )
        .toList();
    if (targets.isEmpty) return;

    final alreadyTarget = targets.every(
      (Node n) =>
          n.type == HeadingBlockKeys.type &&
          n.attributes[HeadingBlockKeys.level] == clampedLevel,
    );

    await _applyBlockConversions(
      editorState,
      selection: selection,
      targets: targets,
      buildReplacement: (Node node, int _) => alreadyTarget
          ? _buildReplacementNode(
              node,
              type: ParagraphBlockKeys.type,
              extraAttributes: const <String, dynamic>{},
            )
          : _buildReplacementNode(
              node,
              type: HeadingBlockKeys.type,
              extraAttributes: <String, dynamic>{
                HeadingBlockKeys.level: clampedLevel,
              },
            ),
      targetIsNumberedList: false,
    );
  }

  /// Converts selected heading block(s) (H1-H3) outside tables back to plain
  /// body paragraphs without leaving stale `level` attributes, preserving text
  /// and selection. Leaves paragraphs and all other non-heading block types
  /// unchanged.
  static Future<void> convertSelectionToParagraph(
    EditorState editorState,
  ) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return;

    final targets = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type == HeadingBlockKeys.type && !_isInsideTableCell(n),
        )
        .toList();
    if (targets.isEmpty) return;

    await _applyBlockConversions(
      editorState,
      selection: selection,
      targets: targets,
      buildReplacement: (Node node, int _) => _buildReplacementNode(
        node,
        type: ParagraphBlockKeys.type,
        extraAttributes: const <String, dynamic>{},
      ),
      targetIsNumberedList: false,
    );
  }

  /// Inserts a horizontal divider (`---`) block after the active root-level
  /// block (or replaces an empty root paragraph), ensuring a trailing editable
  /// paragraph exists below the divider.
  static Future<bool> insertDivider(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final rootAnchor = _findRootAncestor(editorState.document, startNode);
    if (rootAnchor == null) return false;

    final rootIdx = rootAnchor.path.first;
    final tx = editorState.transaction;
    final bool isEmptyRootParagraph =
        rootAnchor.type == ParagraphBlockKeys.type &&
            (rootAnchor.delta?.toPlainText() ?? '').isEmpty &&
            rootAnchor.children.isEmpty;

    if (isEmptyRootParagraph) {
      final targetPath = <int>[rootIdx];
      final nextSibling = rootAnchor.next;
      tx.insertNodes(
        targetPath,
        <Node>[
          dividerNode(),
          if (nextSibling == null) paragraphNode(),
        ],
      );
      tx.deleteNode(rootAnchor);
      if (nextSibling == null) {
        final nextPath = <int>[rootIdx + 1];
        tx.afterSelection = Selection.collapsed(
          Position(path: nextPath, offset: 0),
        );
      } else {
        tx.afterSelection = Selection.collapsed(
          Position(
            path: _firstEditableLeafPath(nextSibling, <int>[rootIdx + 1]),
            offset: 0,
          ),
        );
      }
      await editorState.apply(tx);
      return true;
    }

    final dividerPath = <int>[rootIdx + 1];
    final nextSibling = rootAnchor.next;
    tx.insertNode(dividerPath, dividerNode());
    if (rootAnchor.type == NumberedListBlockKeys.type && nextSibling != null) {
      _appendSiblingRenumberUpdates(tx, nextSibling, startNumber: 1);
    }
    if (nextSibling == null) {
      final trailingPath = <int>[rootIdx + 2];
      tx.insertNode(trailingPath, paragraphNode());
      tx.afterSelection = Selection.collapsed(
        Position(path: trailingPath, offset: 0),
      );
    } else {
      tx.afterSelection = Selection.collapsed(
        Position(
          path: _firstEditableLeafPath(nextSibling, <int>[rootIdx + 2]),
          offset: 0,
        ),
      );
    }
    await editorState.apply(tx);
    return true;
  }

  /// Indents the active list item (bulleted, numbered, or checklist) under its
  /// preceding list sibling while preserving child subtrees and cursor offsets.
  static Future<bool> indentSelection(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (!canIndentNode(node)) return false;

    final targetNode = node!;
    final prevSibling = targetNode.previous!;
    final int newChildIndex = prevSibling.children.length;
    final newPath = <int>[...prevSibling.path, newChildIndex];

    final Node replacement;
    if (targetNode.type == NumberedListBlockKeys.type) {
      final childNum = (_lastChildNumberedIndex(prevSibling) ?? 0) + 1;
      replacement = _cloneNodeWithNumber(targetNode, number: childNum);
    } else {
      replacement = _cloneNode(targetNode);
    }

    final tx = editorState.transaction;
    if (targetNode.type == NumberedListBlockKeys.type ||
        prevSibling.type == NumberedListBlockKeys.type) {
      final nextNum = prevSibling.type == NumberedListBlockKeys.type
          ? ((prevSibling.attributes[NumberedListBlockKeys.number] as int?) ??
                  1) +
              1
          : 1;
      _appendSiblingRenumberUpdates(tx, targetNode.next, startNumber: nextNum);
    }

    tx.deleteNode(targetNode);
    tx.insertNode(newPath, replacement);

    if (selection.isSingle) {
      final len = replacement.delta?.length ?? 0;
      tx.afterSelection = Selection(
        start: Position(
          path: newPath,
          offset: selection.start.offset.clamp(0, len),
        ),
        end: Position(
          path: newPath,
          offset: selection.end.offset.clamp(0, len),
        ),
      );
    } else {
      tx.afterSelection = Selection.collapsed(
        Position(path: newPath, offset: 0),
      );
    }

    await editorState.apply(tx);
    return true;
  }

  /// Outdents a nested list item one level toward root while keeping any
  /// trailing nested siblings attached under the outdented item in reading order.
  static Future<bool> outdentSelection(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (!canOutdentNode(node)) return false;

    final targetNode = node!;
    final parent = targetNode.parent!;
    final trailingSiblings = <Node>[];
    Node? cursor = targetNode.next;
    while (cursor != null) {
      trailingSiblings.add(cursor);
      cursor = cursor.next;
    }

    final int parentInsertIdx = parent.path.last + 1;
    final targetPath = List<int>.from(parent.path)
      ..[parent.path.length - 1] = parentInsertIdx;

    final int? outdentedNumber = targetNode.type == NumberedListBlockKeys.type
        ? (parent.type == NumberedListBlockKeys.type
            ? ((parent.attributes[NumberedListBlockKeys.number] as int?) ?? 1) +
                1
            : 1)
        : null;

    final attrs = <String, dynamic>{};
    for (final entry in targetNode.attributes.entries) {
      if (entry.key == blockComponentDelta) {
        attrs[entry.key] = _cloneDelta(targetNode.delta).toJson();
      } else {
        attrs[entry.key] = entry.value;
      }
    }
    if (outdentedNumber != null) {
      attrs[NumberedListBlockKeys.number] = outdentedNumber;
    }

    final clonedChildren = <Node>[
      ...targetNode.children.map(_cloneNode),
      ...trailingSiblings.map(_cloneNode),
    ];
    _normalizeNumberedListSequence(clonedChildren);

    final outdentedNode = Node(
      type: targetNode.type,
      attributes: attrs,
      children: clonedChildren,
    );

    final tx = editorState.transaction;
    if (outdentedNumber != null) {
      var nextNum = outdentedNumber + 1;
      Node? parentSib = parent.next;
      while (
          parentSib != null && parentSib.type == NumberedListBlockKeys.type) {
        tx.updateNode(
          parentSib,
          <String, dynamic>{NumberedListBlockKeys.number: nextNum++},
        );
        parentSib = parentSib.next;
      }
    } else if (parent.type == NumberedListBlockKeys.type) {
      var nextNum = 1;
      Node? parentSib = parent.next;
      while (
          parentSib != null && parentSib.type == NumberedListBlockKeys.type) {
        tx.updateNode(
          parentSib,
          <String, dynamic>{NumberedListBlockKeys.number: nextNum++},
        );
        parentSib = parentSib.next;
      }
    }

    for (final trailing in trailingSiblings.reversed) {
      tx.deleteNode(trailing);
    }
    tx.deleteNode(targetNode);
    tx.insertNode(targetPath, outdentedNode);

    if (selection.isSingle) {
      final len = outdentedNode.delta?.length ?? 0;
      tx.afterSelection = Selection(
        start: Position(
          path: targetPath,
          offset: selection.start.offset.clamp(0, len),
        ),
        end: Position(
          path: targetPath,
          offset: selection.end.offset.clamp(0, len),
        ),
      );
    } else {
      tx.afterSelection = Selection.collapsed(
        Position(path: targetPath, offset: 0),
      );
    }

    await editorState.apply(tx);
    return true;
  }

  /// Returns true when Backspace at offset 0 of a root-leading numbered-list
  /// block should convert that item into a plain paragraph.
  static bool canBackspaceLeadingNumbered(EditorState editorState) {
    final selection = editorState.selection?.normalized;
    if (selection == null ||
        !selection.isCollapsed ||
        selection.start.offset != 0) {
      return false;
    }
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (node == null || node.type != NumberedListBlockKeys.type) {
      return false;
    }
    if (_isInsideTableCell(node)) {
      return false;
    }
    return node.parent == editorState.document.root && node.previous == null;
  }

  /// Converts a root-leading numbered-list item at offset 0 into a plain
  /// paragraph while promoting nested children and resetting trailing siblings.
  static Future<bool> backspaceLeadingNumbered(EditorState editorState) async {
    final selection = editorState.selection?.normalized;
    if (selection == null || !canBackspaceLeadingNumbered(editorState)) {
      return false;
    }
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (node == null) return false;
    await _applyBlockConversions(
      editorState,
      selection: selection,
      targets: <Node>[node],
      targetIsNumberedList: false,
      buildReplacement: (Node target, int _) => _buildReplacementNode(
        target,
        type: ParagraphBlockKeys.type,
        extraAttributes: const <String, dynamic>{},
      ),
    );
    return true;
  }

  /// Inserts a new table with [rows] rows and [cols] columns at root level and
  /// moves focus into cell `(0, 0)`.
  static Future<bool> insertTable(
    EditorState editorState, {
    int rows = 2,
    int cols = 2,
  }) async {
    final safeRows = rows.clamp(1, 20);
    final safeCols = cols.clamp(1, 10);
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;

    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final rootAnchor = _findRootAncestor(editorState.document, startNode);
    if (rootAnchor == null) return false;

    final grid = List<List<Node>>.generate(
      safeCols,
      (_) => List<Node>.generate(safeRows, (_) => paragraphNode()),
    );
    final tableNode = TableNode.fromList<Node>(grid).node;
    final firstCellIdx = _findTableCellIndex(tableNode, row: 0, col: 0);
    final rootIdx = rootAnchor.path.first;
    final tx = editorState.transaction;

    final bool isEmptyRootParagraph =
        rootAnchor.type == ParagraphBlockKeys.type &&
            (rootAnchor.delta?.toPlainText() ?? '').isEmpty &&
            rootAnchor.children.isEmpty;

    if (isEmptyRootParagraph) {
      final tablePath = <int>[rootIdx];
      tx.insertNodes(
        tablePath,
        <Node>[
          tableNode,
          if (rootAnchor.next == null) paragraphNode(),
        ],
      );
      tx.deleteNode(rootAnchor);
      if (firstCellIdx >= 0) {
        tx.afterSelection = Selection.collapsed(
          Position(path: <int>[...tablePath, firstCellIdx, 0], offset: 0),
        );
      }
      await editorState.apply(tx);
      return true;
    }

    final tablePath = <int>[rootIdx + 1];
    final nextSibling = rootAnchor.next;
    tx.insertNode(tablePath, tableNode);
    if (nextSibling == null) {
      tx.insertNode(<int>[rootIdx + 2], paragraphNode());
    } else if (rootAnchor.type == NumberedListBlockKeys.type) {
      _appendSiblingRenumberUpdates(tx, nextSibling, startNumber: 1);
    }
    if (firstCellIdx >= 0) {
      tx.afterSelection = Selection.collapsed(
        Position(path: <int>[...tablePath, firstCellIdx, 0], offset: 0),
      );
    }
    await editorState.apply(tx);
    return true;
  }

  /// Inserts a row into the active table (`below` current row by default).
  static Future<bool> insertTableRow(
    EditorState editorState, {
    bool below = true,
  }) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null) return false;

    final insertRowIdx = below
        ? (ctx.row + 1).clamp(0, ctx.rowsLen)
        : ctx.row.clamp(0, ctx.rowsLen);
    return _rebuildTableGrid(
      editorState,
      ctx: ctx,
      nextRowsLen: ctx.rowsLen + 1,
      nextColsLen: ctx.colsLen,
      sourceCoordsForCell: (int c, int r) {
        if (r == insertRowIdx) return null;
        return (c, r < insertRowIdx ? r : r - 1);
      },
      focusRow: insertRowIdx,
      focusCol: ctx.col,
    );
  }

  /// Removes the active row from the active table (no-op when only 1 row left).
  static Future<bool> removeTableRow(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null || ctx.rowsLen <= 1) return false;

    final removedRow = ctx.row;
    final nextRow =
        removedRow >= ctx.rowsLen - 1 ? ctx.rowsLen - 2 : removedRow;
    return _rebuildTableGrid(
      editorState,
      ctx: ctx,
      nextRowsLen: ctx.rowsLen - 1,
      nextColsLen: ctx.colsLen,
      sourceCoordsForCell: (int c, int r) {
        return (c, r < removedRow ? r : r + 1);
      },
      focusRow: nextRow,
      focusCol: ctx.col,
    );
  }

  /// Inserts a column into the active table (`right` of active col by default).
  static Future<bool> insertTableColumn(
    EditorState editorState, {
    bool right = true,
  }) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null) return false;

    final insertColIdx = right
        ? (ctx.col + 1).clamp(0, ctx.colsLen)
        : ctx.col.clamp(0, ctx.colsLen);
    final hasWidthMeta = ctx.tableNode.attributes
        .containsKey(NoteDocumentCodec.tableColWidthsKey);
    final nextWidths = hasWidthMeta
        ? NoteDocumentCodec.insertTableColumnWidth(
            ctx.tableNode.attributes[NoteDocumentCodec.tableColWidthsKey],
            currentColsLen: ctx.colsLen,
            insertIndex: insertColIdx,
          )
        : null;
    return _rebuildTableGrid(
      editorState,
      ctx: ctx,
      nextRowsLen: ctx.rowsLen,
      nextColsLen: ctx.colsLen + 1,
      nextColumnWidths: nextWidths,
      sourceCoordsForCell: (int c, int r) {
        if (c == insertColIdx) return null;
        return (c < insertColIdx ? c : c - 1, r);
      },
      focusRow: ctx.row,
      focusCol: insertColIdx,
    );
  }

  /// Removes the active column from the active table (no-op when 1 col left).
  static Future<bool> removeTableColumn(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null || ctx.colsLen <= 1) return false;

    final removedCol = ctx.col;
    final nextCol =
        removedCol >= ctx.colsLen - 1 ? ctx.colsLen - 2 : removedCol;
    final hasWidthMeta = ctx.tableNode.attributes
        .containsKey(NoteDocumentCodec.tableColWidthsKey);
    final nextWidths = hasWidthMeta
        ? NoteDocumentCodec.removeTableColumnWidth(
            ctx.tableNode.attributes[NoteDocumentCodec.tableColWidthsKey],
            currentColsLen: ctx.colsLen,
            removeIndex: removedCol,
          )
        : null;
    return _rebuildTableGrid(
      editorState,
      ctx: ctx,
      nextRowsLen: ctx.rowsLen,
      nextColsLen: ctx.colsLen - 1,
      nextColumnWidths: nextWidths,
      sourceCoordsForCell: (int c, int r) {
        return (c < removedCol ? c : c + 1, r);
      },
      focusRow: ctx.row,
      focusCol: nextCol,
    );
  }

  /// Resizes column boundary [boundaryIndex] of [tableNode] by [delta] logical
  /// pixels and commits the resulting widths as a single undoable transaction.
  static Future<bool> resizeTableColumnBoundary(
    EditorState editorState,
    Node tableNode, {
    required int boundaryIndex,
    required double delta,
  }) async {
    if (editorState.isDisposed || tableNode.type != TableBlockKeys.type) {
      return false;
    }
    final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    if (colsLen <= 0 || boundaryIndex < 0 || boundaryIndex >= colsLen) {
      return false;
    }
    final currentWidths = NoteDocumentCodec.normalizeTableColumnWidths(
      tableNode.attributes[NoteDocumentCodec.tableColWidthsKey],
      colsLen: colsLen,
    );
    final nextWidths = NoteDocumentCodec.resizeTableColumnsForBoundary(
      currentWidths,
      boundaryIndex: boundaryIndex,
      delta: delta,
    );
    var changed = false;
    for (var i = 0; i < currentWidths.length; i++) {
      if ((currentWidths[i] - nextWidths[i]).abs() > 0.01) {
        changed = true;
        break;
      }
    }
    if (!changed) return false;
    final tx = editorState.transaction;
    tx.updateNode(
      tableNode,
      <String, dynamic>{
        NoteDocumentCodec.tableColWidthsKey: nextWidths,
      },
    );
    await editorState.apply(tx);
    return true;
  }

  /// Deletes the active table block cleanly (replacing with an empty paragraph
  /// if it is the sole top-level block).
  static Future<bool> deleteTable(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null) return false;

    final tableNode = ctx.tableNode;
    final tablePath = List<int>.from(tableNode.path);
    final tx = editorState.transaction;

    if (tableNode.parent == editorState.document.root &&
        editorState.document.root.children.length <= 1) {
      tx.insertNode(tablePath, paragraphNode());
      tx.deleteNode(tableNode);
      tx.afterSelection = Selection.collapsed(
        Position(path: tablePath, offset: 0),
      );
      await editorState.apply(tx);
      return true;
    }

    final prev = tableNode.previous;
    final next = tableNode.next;
    if (prev != null &&
        prev.type == NumberedListBlockKeys.type &&
        next != null &&
        next.type == NumberedListBlockKeys.type) {
      final startNum =
          ((prev.attributes[NumberedListBlockKeys.number] as int?) ?? 1) + 1;
      _appendSiblingRenumberUpdates(tx, next, startNumber: startNum);
    }
    tx.deleteNode(tableNode);
    if (prev != null) {
      final leaf = _lastEditableLeaf(prev);
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(leaf.path),
          offset: leaf.delta?.length ?? 0,
        ),
      );
    } else if (next != null) {
      tx.afterSelection = Selection.collapsed(
        Position(
          path: _firstEditableLeafPath(next, tablePath),
          offset: 0,
        ),
      );
    }
    await editorState.apply(tx);
    return true;
  }

  /// Moves cursor to the next (`forward: true`) or previous (`forward: false`)
  /// cell inside the active table, or exits to the adjacent block at ends.
  static Future<bool> navigateTableCell(
    EditorState editorState, {
    bool forward = true,
  }) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final ctx = _findTableContext(startNode);
    if (ctx == null) return false;

    final total = ctx.rowsLen * ctx.colsLen;
    if (total <= 0) return false;
    final currentLinear = ctx.row * ctx.colsLen + ctx.col;
    final nextLinear = forward ? currentLinear + 1 : currentLinear - 1;

    if (nextLinear >= 0 && nextLinear < total) {
      final targetRow = nextLinear ~/ ctx.colsLen;
      final targetCol = nextLinear % ctx.colsLen;
      final cellIdx = _findTableCellIndex(
        ctx.tableNode,
        row: targetRow,
        col: targetCol,
      );
      if (cellIdx < 0) return false;
      final cell = ctx.tableNode.children[cellIdx];
      final targetLeaf = cell.children.isNotEmpty
          ? _firstEditableLeaf(cell.children.first)
          : cell;
      final targetLen = targetLeaf.delta?.length ?? 0;
      await editorState.updateSelectionWithReason(
        Selection.collapsed(
          Position(path: List<int>.from(targetLeaf.path), offset: targetLen),
        ),
        reason: SelectionUpdateReason.uiEvent,
      );
      return true;
    }

    if (forward) {
      final nextSibling = ctx.tableNode.next;
      if (nextSibling != null) {
        final leaf = _firstEditableLeaf(nextSibling);
        await editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(path: List<int>.from(leaf.path), offset: 0),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        return true;
      }
      final insertPath = List<int>.from(ctx.tableNode.path)
        ..[ctx.tableNode.path.length - 1] = ctx.tableNode.path.last + 1;
      final tx = editorState.transaction;
      tx.insertNode(insertPath, paragraphNode());
      tx.afterSelection = Selection.collapsed(
        Position(path: insertPath, offset: 0),
      );
      await editorState.apply(tx);
      return true;
    }

    final prevSibling = ctx.tableNode.previous;
    if (prevSibling != null) {
      final leaf = _lastEditableLeaf(prevSibling);
      await editorState.updateSelectionWithReason(
        Selection.collapsed(
          Position(
            path: List<int>.from(leaf.path),
            offset: leaf.delta?.length ?? 0,
          ),
        ),
        reason: SelectionUpdateReason.uiEvent,
      );
      return true;
    }
    return false;
  }

  /// Inserts or updates a structured Daywell internal note link
  /// (`daywell_internal_link` Delta attribute) targeting [targetTitle].
  static Future<bool> insertOrUpdateInternalLink(
    EditorState editorState, {
    required String targetTitle,
  }) async {
    final trimmedTarget = targetTitle.trim();
    if (trimmedTarget.isEmpty) return false;
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null ||
        delta == null ||
        node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
      return false;
    }

    const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
    final tx = editorState.transaction;

    final existingAttrSpan = _findAttributeSpanAt(delta, linkKey, selection);
    if (existingAttrSpan != null) {
      final attrs = Map<String, dynamic>.from(existingAttrSpan.baseAttrs)
        ..[linkKey] = trimmedTarget;
      tx.deleteText(
        node,
        existingAttrSpan.start,
        existingAttrSpan.end - existingAttrSpan.start,
      );
      tx.insertText(
        node,
        existingAttrSpan.start,
        trimmedTarget,
        attributes: attrs,
      );
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: existingAttrSpan.start + trimmedTarget.length,
        ),
      );
      await editorState.apply(tx);
      return true;
    }

    final plain = delta.toPlainText();
    final cursorOffset = selection.start.offset.clamp(0, delta.length);
    for (final match in _anyWikiBracketsPattern.allMatches(plain)) {
      if (cursorOffset >= match.start && cursorOffset <= match.end) {
        tx.deleteText(node, match.start, match.end - match.start);
        tx.insertText(
          node,
          match.start,
          trimmedTarget,
          attributes: <String, dynamic>{linkKey: trimmedTarget},
        );
        tx.afterSelection = Selection.collapsed(
          Position(
            path: List<int>.from(node.path),
            offset: match.start + trimmedTarget.length,
          ),
        );
        await editorState.apply(tx);
        return true;
      }
    }

    if (!selection.isCollapsed && selection.isSingle) {
      final start = selection.start.offset.clamp(0, delta.length);
      final end = selection.end.offset.clamp(0, delta.length);
      if (end > start) {
        tx.deleteText(node, start, end - start);
        tx.insertText(
          node,
          start,
          trimmedTarget,
          attributes: <String, dynamic>{linkKey: trimmedTarget},
        );
        tx.afterSelection = Selection.collapsed(
          Position(
            path: List<int>.from(node.path),
            offset: start + trimmedTarget.length,
          ),
        );
        await editorState.apply(tx);
        return true;
      }
    }

    tx.insertText(
      node,
      cursorOffset,
      trimmedTarget,
      attributes: <String, dynamic>{linkKey: trimmedTarget},
    );
    tx.afterSelection = Selection.collapsed(
      Position(
        path: List<int>.from(node.path),
        offset: cursorOffset + trimmedTarget.length,
      ),
    );
    await editorState.apply(tx);
    return true;
  }

  /// Removes an internal link attribute or unwraps raw `[[...]]` at the
  /// active selection/cursor while preserving plain text.
  static Future<bool> removeInternalLink(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null || delta == null) return false;

    const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
    final span = _findAttributeSpanAt(delta, linkKey, selection);
    if (span != null) {
      final tx = editorState.transaction;
      tx.formatText(
        node,
        span.start,
        span.end - span.start,
        const <String, dynamic>{linkKey: null},
      );
      tx.afterSelection = selection;
      await editorState.apply(tx);
      return true;
    }

    final plain = delta.toPlainText();
    final offset = selection.start.offset.clamp(0, delta.length);
    for (final match in wikiLinkPattern.allMatches(plain)) {
      if (offset >= match.start && offset <= match.end) {
        final inner = (match.group(1) ?? '').trim();
        final tx = editorState.transaction;
        tx.deleteText(node, match.start, match.end - match.start);
        tx.insertText(node, match.start, inner);
        tx.afterSelection = Selection.collapsed(
          Position(
            path: List<int>.from(node.path),
            offset: match.start + inner.length,
          ),
        );
        await editorState.apply(tx);
        return true;
      }
    }
    return false;
  }

  /// Creates or updates a sanitized external hyperlink (`BuiltInAttributeKey.href`).
  ///
  /// Strictly rejects unsafe or malformed URLs via [NoteDocumentCodec.sanitizeUrl].
  static Future<bool> setOrUpdateExternalLink(
    EditorState editorState, {
    required String rawUrl,
    String? label,
  }) async {
    final safeUrl = NoteDocumentCodec.sanitizeUrl(rawUrl);
    if (safeUrl == null) return false;

    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null ||
        delta == null ||
        node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
      return false;
    }

    final trimmedLabel = (label ?? '').trim();
    final tx = editorState.transaction;

    if (selection.isCollapsed) {
      final existingSpan = _findAttributeSpanAt(
        delta,
        BuiltInAttributeKey.href,
        selection,
      );
      if (existingSpan != null) {
        final nextText =
            trimmedLabel.isNotEmpty ? trimmedLabel : existingSpan.text;
        final nextAttrs = Map<String, dynamic>.from(existingSpan.baseAttrs)
          ..[BuiltInAttributeKey.href] = safeUrl;
        tx.deleteText(
          node,
          existingSpan.start,
          existingSpan.end - existingSpan.start,
        );
        tx.insertText(
          node,
          existingSpan.start,
          nextText,
          attributes: nextAttrs,
        );
        tx.afterSelection = Selection.collapsed(
          Position(
            path: List<int>.from(node.path),
            offset: existingSpan.start + nextText.length,
          ),
        );
        await editorState.apply(tx);
        return true;
      }

      final insertOffset = selection.start.offset.clamp(0, delta.length);
      final insertTextValue = trimmedLabel.isNotEmpty ? trimmedLabel : safeUrl;
      tx.insertText(
        node,
        insertOffset,
        insertTextValue,
        attributes: <String, dynamic>{BuiltInAttributeKey.href: safeUrl},
      );
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: insertOffset + insertTextValue.length,
        ),
      );
      await editorState.apply(tx);
      return true;
    }

    if (selection.isSingle) {
      final start = selection.start.offset.clamp(0, delta.length);
      final end = selection.end.offset.clamp(0, delta.length);
      if (end <= start) return false;
      final selectedText = delta.slice(start, end).toPlainText();
      if (trimmedLabel.isNotEmpty && trimmedLabel != selectedText) {
        final preservedAttrs = <String, dynamic>{
          BuiltInAttributeKey.href: safeUrl,
        };
        final firstSliceOp =
            delta.slice(start, end).whereType<TextInsert>().firstOrNull;
        final sourceAttrs = firstSliceOp?.attributes;
        if (sourceAttrs != null) {
          for (final styleKey in <String>[
            BuiltInAttributeKey.bold,
            BuiltInAttributeKey.italic,
            BuiltInAttributeKey.underline,
            BuiltInAttributeKey.strikethrough,
          ]) {
            if (sourceAttrs[styleKey] == true) {
              preservedAttrs[styleKey] = true;
            }
          }
        }
        tx.deleteText(node, start, end - start);
        tx.insertText(
          node,
          start,
          trimmedLabel,
          attributes: preservedAttrs,
        );
        tx.afterSelection = Selection.collapsed(
          Position(
            path: List<int>.from(node.path),
            offset: start + trimmedLabel.length,
          ),
        );
      } else {
        tx.formatText(
          node,
          start,
          end - start,
          <String, dynamic>{BuiltInAttributeKey.href: safeUrl},
        );
        tx.afterSelection = selection;
      }
      await editorState.apply(tx);
      return true;
    }

    final nodes = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type != DaywellAppFlowyMarkdownCodec.codeBlockType,
        )
        .toList();
    if (nodes.isEmpty) return false;
    var mutated = false;
    for (final n in nodes) {
      final d = n.delta;
      if (d == null) continue;
      final start =
          listEquals(n.path, selection.start.path) ? selection.start.offset : 0;
      final end = listEquals(n.path, selection.end.path)
          ? selection.end.offset
          : d.length;
      if (end <= start) continue;
      tx.formatText(
        n,
        start,
        end - start,
        <String, dynamic>{BuiltInAttributeKey.href: safeUrl},
      );
      mutated = true;
    }
    if (!mutated) return false;
    tx.afterSelection = selection;
    await editorState.apply(tx);
    return true;
  }

  /// Removes `BuiltInAttributeKey.href` from the active link span or selection
  /// while keeping its visible text.
  static Future<bool> removeExternalLink(EditorState editorState) async {
    final selection = _ensureSelection(editorState);
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null || delta == null) return false;

    final span = _findAttributeSpanAt(
      delta,
      BuiltInAttributeKey.href,
      selection,
    );
    final tx = editorState.transaction;
    if (span != null) {
      tx.formatText(
        node,
        span.start,
        span.end - span.start,
        <String, dynamic>{BuiltInAttributeKey.href: null},
      );
      tx.afterSelection = selection;
      await editorState.apply(tx);
      return true;
    }

    if (!selection.isCollapsed && selection.isSingle) {
      final start = selection.start.offset.clamp(0, delta.length);
      final end = selection.end.offset.clamp(0, delta.length);
      if (end > start) {
        tx.formatText(
          node,
          start,
          end - start,
          <String, dynamic>{BuiltInAttributeKey.href: null},
        );
        tx.afterSelection = selection;
        await editorState.apply(tx);
        return true;
      }
    }
    return false;
  }

  /// Toggles the `TodoListBlockKeys.checked` flag on [node] in [editorState]
  /// without mutating surrounding blocks or unexpectedly altering editing mode.
  static Future<bool> toggleTodoNode(
    EditorState editorState,
    Node node, {
    bool preserveSelection = true,
  }) async {
    if (editorState.isDisposed) {
      return false;
    }
    final liveNode = editorState.document.nodeAtPath(node.path) ?? node;
    if (liveNode.type != TodoListBlockKeys.type) {
      return false;
    }
    final currentChecked =
        liveNode.attributes[TodoListBlockKeys.checked] == true;
    final tx = editorState.transaction;
    tx.updateNode(
      liveNode,
      <String, dynamic>{TodoListBlockKeys.checked: !currentChecked},
    );
    tx.afterSelection = preserveSelection ? editorState.selection : null;
    final wasEditable = editorState.editable;
    if (!wasEditable) {
      editorState.editable = true;
    }
    final Future<void> applyFuture;
    try {
      applyFuture = editorState.apply(
        tx,
        withUpdateSelection: preserveSelection,
      );
    } finally {
      if (!wasEditable && !editorState.isDisposed) {
        editorState.editable = false;
      }
    }
    await applyFuture;
    return true;
  }

  /// Toggles the `TodoListBlockKeys.checked` flag on the currently focused
  /// checklist block without modifying surrounding Markdown text.
  static Future<bool> toggleActiveChecklist(EditorState editorState) async {
    final selection = editorState.selection?.normalized;
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (node == null || node.type != TodoListBlockKeys.type) {
      return false;
    }
    return toggleTodoNode(editorState, node, preserveSelection: true);
  }

  /// Builds a collapsed selection at the start of the first text-editable node
  /// in [document], falling back to the first node if none carries a [Delta].
  static Selection? buildStartSelection(Document document) {
    final children = document.root.children;
    if (children.isEmpty) return null;

    Node? findFirstEditable(List<Node> nodes) {
      for (final node in nodes) {
        if (node.delta != null) {
          return node;
        }
        if (node.children.isNotEmpty) {
          final nested = findFirstEditable(node.children);
          if (nested != null) return nested;
        }
      }
      return null;
    }

    final Node target = findFirstEditable(children) ?? children.first;
    return Selection.collapsed(
      Position(
        path: List<int>.from(target.path),
        offset: 0,
      ),
    );
  }

  /// Builds a collapsed selection at the end of the last text-editable node in
  /// [document], falling back to the final node if none carries a [Delta].
  static Selection? buildEndSelection(Document document) {
    final children = document.root.children;
    if (children.isEmpty) return null;

    Node? findLastEditable(List<Node> nodes) {
      for (var i = nodes.length - 1; i >= 0; i--) {
        final node = nodes[i];
        if (node.children.isNotEmpty) {
          final nested = findLastEditable(node.children);
          if (nested != null) return nested;
        }
        if (node.delta != null) {
          return node;
        }
      }
      return null;
    }

    final Node target = findLastEditable(children) ?? children.last;
    final len = target.delta?.length ?? 0;
    return Selection.collapsed(
      Position(
        path: List<int>.from(target.path),
        offset: len,
      ),
    );
  }

  static Selection? _ensureSelection(EditorState editorState) {
    final current = editorState.selection;
    if (current != null) {
      return current.normalized;
    }
    final fallback = buildEndSelection(editorState.document);
    if (fallback != null) {
      editorState.updateSelectionWithReason(
        fallback,
        reason: SelectionUpdateReason.uiEvent,
      );
    }
    return fallback;
  }

  static bool _isListNodeType(String type) {
    return type == BulletedListBlockKeys.type ||
        type == NumberedListBlockKeys.type ||
        type == TodoListBlockKeys.type;
  }

  static bool _isInsideTableCell(Node? node) {
    Node? cur = node?.parent;
    while (cur != null) {
      if (cur.type == NoteDocumentCodec.tableCellType ||
          cur.type == TableBlockKeys.type ||
          cur.attributes.containsKey(TableCellBlockKeys.colPosition)) {
        return true;
      }
      cur = cur.parent;
    }
    return false;
  }

  static bool canIndentNode(Node? node) {
    if (node == null || !_isListNodeType(node.type)) return false;
    if (_isInsideTableCell(node)) return false;
    if (node.path.length > _maxListIndentDepth) return false;
    final prev = node.previous;
    return prev != null && _isListNodeType(prev.type);
  }

  static bool canOutdentNode(Node? node) {
    if (node == null || !_isListNodeType(node.type)) return false;
    if (_isInsideTableCell(node)) return false;
    final parent = node.parent;
    if (parent == null || parent.parent == null) return false;
    return parent.type != NoteDocumentCodec.tableCellType &&
        parent.type != TableBlockKeys.type;
  }

  static int? _lastChildNumberedIndex(Node parent) {
    if (parent.children.isEmpty) return null;
    final lastChild = parent.children.last;
    if (lastChild.type == NumberedListBlockKeys.type) {
      return (lastChild.attributes[NumberedListBlockKeys.number] as int?) ?? 1;
    }
    return null;
  }

  static int? _previousSiblingNumber(Node node) {
    final prev = node.previous;
    if (prev != null && prev.type == NumberedListBlockKeys.type) {
      return (prev.attributes[NumberedListBlockKeys.number] as int?) ?? 1;
    }
    return null;
  }

  static void _appendSiblingRenumberUpdates(
    Transaction tx,
    Node? firstSibling, {
    required int startNumber,
  }) {
    var nextNum = startNumber;
    Node? sib = firstSibling;
    while (sib != null && sib.type == NumberedListBlockKeys.type) {
      tx.updateNode(
        sib,
        <String, dynamic>{NumberedListBlockKeys.number: nextNum++},
      );
      sib = sib.next;
    }
  }

  /// Normalizes contiguous numbered-list runs across [editorState]'s document
  /// so stored [NumberedListBlockKeys.number] attributes stay sequential while
  /// preserving legitimate explicit non-1 starts.
  static Future<bool> normalizeNumberedLists(EditorState editorState) {
    return normalizeNumberedListsInternal(editorState);
  }

  static DaywellNumberedListPreMutationState capturePreNumberedListState(
    Document document,
  ) {
    final nonHeadIds = <String>{};
    final allIds = <String>{};

    void visit(List<Node> nodes) {
      for (final node in nodes) {
        if (node.type == NumberedListBlockKeys.type) {
          allIds.add(node.id);
          if (node.previous?.type == NumberedListBlockKeys.type) {
            nonHeadIds.add(node.id);
          }
        }
        if (node.children.isNotEmpty) {
          visit(node.children);
        }
      }
    }

    visit(document.root.children);
    return DaywellNumberedListPreMutationState(
      nonHeadIds: nonHeadIds,
      allIds: allIds,
    );
  }

  static List<({Node node, int number})> _collectNumberedListFixes(
    Document document, {
    DaywellNumberedListPreMutationState? preState,
    Transaction? sourceTransaction,
  }) {
    final deletedNonHeadSignatures = <({int? number, String plainText})>{};
    if (preState != null && sourceTransaction != null) {
      for (final op in sourceTransaction.operations) {
        if (op is DeleteOperation) {
          for (final deleted in op.nodes) {
            if (deleted.type == NumberedListBlockKeys.type &&
                preState.nonHeadIds.contains(deleted.id)) {
              final raw = deleted.attributes[NumberedListBlockKeys.number];
              deletedNonHeadSignatures.add((
                number: raw is int && raw > 0 ? raw : null,
                plainText: deleted.delta?.toPlainText() ?? '',
              ));
            }
          }
        }
      }
    }

    final updates = <({Node node, int number})>[];

    void visit(List<Node> nodes) {
      int? expectedNumber;
      for (final child in nodes) {
        if (child.type != NumberedListBlockKeys.type) {
          expectedNumber = null;
          if (child.children.isNotEmpty) {
            visit(child.children);
          }
          continue;
        }

        final rawNum = child.attributes[NumberedListBlockKeys.number];
        final positiveNum = rawNum is int && rawNum > 0 ? rawNum : null;

        final int targetNum;
        if (expectedNumber == null) {
          var resetToOne = false;
          if (preState != null) {
            if (preState.nonHeadIds.contains(child.id)) {
              resetToOne = true;
            } else if (!preState.allIds.contains(child.id) &&
                deletedNonHeadSignatures.contains((
                  number: positiveNum,
                  plainText: child.delta?.toPlainText() ?? '',
                ))) {
              resetToOne = true;
            }
          }
          targetNum = resetToOne ? 1 : (positiveNum ?? 1);
        } else {
          targetNum = expectedNumber;
        }

        if (rawNum != targetNum) {
          updates.add((node: child, number: targetNum));
        }
        expectedNumber = targetNum + 1;
        if (child.children.isNotEmpty) {
          visit(child.children);
        }
      }
    }

    visit(document.root.children);
    return updates;
  }

  static Future<bool> normalizeNumberedListsInternal(
    EditorState editorState, {
    DaywellNumberedListPreMutationState? preState,
    Transaction? sourceTransaction,
    void Function(Transaction fixTx)? onCreateFixTransaction,
  }) async {
    if (editorState.isDisposed) return false;
    final updates = _collectNumberedListFixes(
      editorState.document,
      preState: preState,
      sourceTransaction: sourceTransaction,
    );
    if (updates.isEmpty) {
      return false;
    }
    final fixTx = editorState.transaction;
    onCreateFixTransaction?.call(fixTx);
    for (final entry in updates) {
      fixTx.updateNode(
        entry.node,
        <String, dynamic>{NumberedListBlockKeys.number: entry.number},
      );
    }
    final Selection? candidateSelection =
        sourceTransaction?.afterSelection ?? editorState.selection;
    if (candidateSelection != null &&
        DaywellEditorSelectionSnapshot.isSelectionValidForDocument(
          editorState.document,
          candidateSelection,
        )) {
      fixTx.afterSelection = candidateSelection;
    }
    await editorState.apply(fixTx);
    return true;
  }

  static Node? _findRootAncestor(Document document, Node? node) {
    if (node == null) {
      return document.root.children.isEmpty
          ? null
          : document.root.children.last;
    }
    Node? cur = node;
    while (cur != null && cur.parent != document.root) {
      cur = cur.parent;
    }
    return cur;
  }

  static Node _firstEditableLeaf(Node node) {
    Node cur = node;
    while (cur.delta == null && cur.children.isNotEmpty) {
      cur = cur.children.first;
    }
    return cur;
  }

  static Node _lastEditableLeaf(Node node) {
    Node cur = node;
    while (cur.children.isNotEmpty) {
      final candidate = _lastEditableLeaf(cur.children.last);
      if (candidate.delta != null) {
        return candidate;
      }
      if (cur.delta != null) return cur;
      return candidate;
    }
    return cur;
  }

  static List<int> _firstEditableLeafPath(Node node, List<int> basePath) {
    final target = _firstEditableLeaf(node);
    if (identical(target, node)) {
      return basePath;
    }
    final rel = target.path.sublist(node.path.length);
    return <int>[...basePath, ...rel];
  }

  static _TableSelectionContext? _findTableContext(Node? node) {
    if (node == null) return null;
    Node? cellNode;
    Node? tableNode;
    Node? cur = node;
    while (cur != null) {
      if (cellNode == null &&
          (cur.type == NoteDocumentCodec.tableCellType ||
              cur.attributes.containsKey(TableCellBlockKeys.colPosition))) {
        cellNode = cur;
      }
      if (cur.type == TableBlockKeys.type) {
        tableNode = cur;
        break;
      }
      cur = cur.parent;
    }
    if (tableNode == null || cellNode == null) return null;

    final rowsLen = tableNode.attributes[TableBlockKeys.rowsLen] as int? ?? 0;
    final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    final row =
        cellNode.attributes[TableCellBlockKeys.rowPosition] as int? ?? 0;
    final col =
        cellNode.attributes[TableCellBlockKeys.colPosition] as int? ?? 0;
    if (rowsLen <= 0 || colsLen <= 0) return null;
    return _TableSelectionContext(
      tableNode: tableNode,
      cellNode: cellNode,
      row: row.clamp(0, rowsLen - 1),
      col: col.clamp(0, colsLen - 1),
      rowsLen: rowsLen,
      colsLen: colsLen,
    );
  }

  static int _findTableCellIndex(
    Node tableNode, {
    required int row,
    required int col,
  }) {
    for (var i = 0; i < tableNode.children.length; i++) {
      final child = tableNode.children[i];
      if (child.attributes[TableCellBlockKeys.rowPosition] == row &&
          child.attributes[TableCellBlockKeys.colPosition] == col) {
        return i;
      }
    }
    return -1;
  }

  static Node? _findTableCellNode(
    Node tableNode, {
    required int row,
    required int col,
  }) {
    final idx = _findTableCellIndex(tableNode, row: row, col: col);
    return idx >= 0 ? tableNode.children[idx] : null;
  }

  static Future<bool> _rebuildTableGrid(
    EditorState editorState, {
    required _TableSelectionContext ctx,
    required int nextRowsLen,
    required int nextColsLen,
    List<double>? nextColumnWidths,
    required (int col, int row)? Function(int col, int row) sourceCoordsForCell,
    required int focusRow,
    required int focusCol,
  }) async {
    if (nextRowsLen <= 0 || nextColsLen <= 0) return false;

    final extraCellChildren = <(int col, int row), List<Node>>{};
    final cols = List<List<Node>>.generate(nextColsLen, (int c) {
      return List<Node>.generate(nextRowsLen, (int r) {
        final srcCoords = sourceCoordsForCell(c, r);
        if (srcCoords == null) {
          return paragraphNode();
        }
        final oldCell = _findTableCellNode(
          ctx.tableNode,
          row: srcCoords.$2,
          col: srcCoords.$1,
        );
        if (oldCell == null || oldCell.children.isEmpty) {
          return paragraphNode();
        }
        if (oldCell.children.length > 1) {
          extraCellChildren[(c, r)] = oldCell.children.map(_cloneNode).toList();
        }
        return _cloneNode(oldCell.children.first);
      });
    });

    final rawTable = TableNode.fromList<Node>(cols).node;
    final rebuiltCells = <Node>[];
    for (final cell in rawTable.children) {
      final col = cell.attributes[TableCellBlockKeys.colPosition] as int? ?? -1;
      final row = cell.attributes[TableCellBlockKeys.rowPosition] as int? ?? -1;
      final fullChildren = extraCellChildren[(col, row)];
      if (fullChildren != null && fullChildren.length > 1) {
        rebuiltCells.add(
          Node(
            type: cell.type,
            attributes: Map<String, dynamic>.from(cell.attributes),
            children: fullChildren,
          ),
        );
      } else {
        rebuiltCells.add(cell);
      }
    }

    final mergedTableAttrs = Map<String, dynamic>.from(ctx.tableNode.attributes)
      ..addAll(rawTable.attributes);
    if (nextColumnWidths != null) {
      mergedTableAttrs[NoteDocumentCodec.tableColWidthsKey] =
          NoteDocumentCodec.normalizeTableColumnWidths(
        nextColumnWidths,
        colsLen: nextColsLen,
      );
    } else if (mergedTableAttrs
        .containsKey(NoteDocumentCodec.tableColWidthsKey)) {
      mergedTableAttrs[NoteDocumentCodec.tableColWidthsKey] =
          NoteDocumentCodec.normalizeTableColumnWidths(
        mergedTableAttrs[NoteDocumentCodec.tableColWidthsKey],
        colsLen: nextColsLen,
      );
    }
    final finalTable = Node(
      type: rawTable.type,
      attributes: mergedTableAttrs,
      children: rebuiltCells,
    );

    final tablePath = List<int>.from(ctx.tableNode.path);
    final tx = editorState.transaction;
    tx.insertNode(tablePath, finalTable);
    tx.deleteNode(ctx.tableNode);

    final clampedRow = focusRow.clamp(0, nextRowsLen - 1);
    final clampedCol = focusCol.clamp(0, nextColsLen - 1);
    final focusCellIdx = _findTableCellIndex(
      finalTable,
      row: clampedRow,
      col: clampedCol,
    );
    if (focusCellIdx >= 0) {
      tx.afterSelection = Selection.collapsed(
        Position(path: <int>[...tablePath, focusCellIdx, 0], offset: 0),
      );
    }

    await editorState.apply(tx);
    return true;
  }

  static bool _isCursorInsideEmptyWikiBrackets(Node node, int offset) {
    final plain = node.delta?.toPlainText() ?? '';
    return offset >= 2 &&
        offset + 2 <= plain.length &&
        plain.substring(offset - 2, offset + 2) == '[[]]';
  }

  static _AttributeSpan? _findAttributeSpanAt(
    Delta delta,
    String key,
    Selection selection,
  ) {
    final startOffset = selection.start.offset.clamp(0, delta.length);
    final endOffset = selection.end.offset.clamp(0, delta.length);

    final spans = <_AttributeSpan>[];
    var pos = 0;
    for (final op in delta) {
      if (op is! TextInsert) continue;
      final len = op.text.length;
      final end = pos + len;
      final val = op.attributes?[key];
      final hasVal = val != null &&
          (val is! String || val.trim().isNotEmpty) &&
          (val is! bool || val == true);
      if (hasVal && len > 0) {
        final baseAttrs = Map<String, dynamic>.from(op.attributes!);
        if (spans.isNotEmpty &&
            spans.last.end == pos &&
            spans.last.value == val) {
          final prev = spans.removeLast();
          spans.add(
            _AttributeSpan(
              start: prev.start,
              end: end,
              text: '${prev.text}${op.text}',
              value: val,
              baseAttrs: prev.baseAttrs,
            ),
          );
        } else {
          spans.add(
            _AttributeSpan(
              start: pos,
              end: end,
              text: op.text,
              value: val,
              baseAttrs: baseAttrs,
            ),
          );
        }
      }
      pos = end;
    }

    for (final span in spans) {
      if (selection.isCollapsed) {
        if (startOffset >= span.start && startOffset <= span.end) {
          return span;
        }
      } else if (selection.isSingle) {
        if (endOffset > span.start && startOffset < span.end) {
          return span;
        }
      }
    }
    return null;
  }

  static int _todoNodeOrderIndex(Document document, Node target) {
    var index = 0;
    var found = 0;
    void visit(List<Node> nodes) {
      for (final node in nodes) {
        if (node.type == TodoListBlockKeys.type) {
          if (identical(node, target) || listEquals(node.path, target.path)) {
            found = index;
            return;
          }
          index += 1;
        }
        if (node.children.isNotEmpty) {
          visit(node.children);
        }
      }
    }

    visit(document.root.children);
    return found;
  }

  static String? _resolveActiveInternalLinkTarget(Node node, int offset) {
    final delta = node.delta;
    if (delta == null) return null;

    const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
    var pos = 0;
    for (final op in delta) {
      if (op is! TextInsert) continue;
      final len = op.text.length;
      final end = pos + len;
      final attrTarget = op.attributes?[linkKey];
      if (attrTarget is String &&
          attrTarget.trim().isNotEmpty &&
          offset >= pos &&
          offset <= end) {
        return attrTarget.trim();
      }
      pos = end;
    }

    final plain = delta.toPlainText();
    for (final match in wikiLinkPattern.allMatches(plain)) {
      if (offset >= match.start && offset <= match.end) {
        final inner = (match.group(1) ?? '').trim();
        if (inner.isNotEmpty) {
          return inner;
        }
      }
    }
    return null;
  }

  static bool _isInlineAttributeActive(
    EditorState editorState,
    Selection selection,
    String key,
  ) {
    if (selection.isCollapsed) {
      final node = editorState.document.nodeAtPath(selection.start.path);
      if (node != null &&
          node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
        return false;
      }
      if (editorState.toggledStyle.containsKey(key)) {
        return editorState.toggledStyle[key] == true;
      }
      final delta = node?.delta;
      if (delta == null || delta.isEmpty) {
        return false;
      }
      final offset = selection.start.offset;
      final probeStart = offset > 0 ? offset - 1 : 0;
      if (probeStart >= delta.length) {
        return false;
      }
      final slice = delta.slice(probeStart, probeStart + 1);
      for (final op in slice) {
        if (op is TextInsert) {
          return op.attributes?[key] == true;
        }
      }
      return false;
    }

    final nodes = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type != DaywellAppFlowyMarkdownCodec.codeBlockType,
        )
        .toList();
    if (nodes.isEmpty) return false;

    var sawText = false;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final delta = node.delta;
      if (delta == null) continue;
      final start = listEquals(node.path, selection.start.path)
          ? selection.start.offset
          : 0;
      final end = listEquals(node.path, selection.end.path)
          ? selection.end.offset
          : delta.length;
      if (end <= start) continue;
      final slice = delta.slice(start, end);
      for (final op in slice) {
        if (op is TextInsert && op.text.isNotEmpty) {
          sawText = true;
          if (op.attributes?[key] != true) {
            return false;
          }
        }
      }
    }
    return sawText;
  }

  static Future<void> _toggleInlineAttribute(
    EditorState editorState,
    Selection selection,
    String key,
  ) async {
    if (selection.isCollapsed) {
      final startNode = editorState.document.nodeAtPath(selection.start.path);
      if (startNode != null &&
          startNode.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
        return;
      }
      final isActive = _isInlineAttributeActive(editorState, selection, key);
      editorState.updateToggledStyle(key, !isActive);
      return;
    }

    final nodes = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type != DaywellAppFlowyMarkdownCodec.codeBlockType,
        )
        .toList();
    if (nodes.isEmpty) return;

    final isActive = _isInlineAttributeActive(editorState, selection, key);
    final nextValue = !isActive;

    final tx = editorState.transaction;
    var mutated = false;
    for (final node in nodes) {
      final delta = node.delta;
      if (delta == null) continue;
      final start = listEquals(node.path, selection.start.path)
          ? selection.start.offset
          : 0;
      final end = listEquals(node.path, selection.end.path)
          ? selection.end.offset
          : delta.length;
      final length = end - start;
      if (length <= 0) continue;
      tx.formatText(node, start, length, <String, dynamic>{key: nextValue});
      mutated = true;
    }
    if (!mutated) return;
    tx.afterSelection = selection;
    await editorState.apply(tx, skipHistoryDebounce: true);
  }

  static Future<void> _toggleBlockType(
    EditorState editorState,
    Selection selection,
    NoteToolbarFormatAction action,
  ) async {
    final targets = _collectSelectedBlockNodes(editorState.document, selection)
        .where(
          (Node n) => n.type != TableBlockKeys.type && !_isInsideTableCell(n),
        )
        .toList();
    if (targets.isEmpty) return;

    final bool alreadyTarget = _areNodesAlreadyTargetBlock(targets, action);
    final bool targetIsNumberedList =
        !alreadyTarget && action == NoteToolbarFormatAction.numberedList;
    final startNumber = targetIsNumberedList
        ? ((_previousSiblingNumber(targets.first) ?? 0) + 1)
        : 1;

    await _applyBlockConversions(
      editorState,
      selection: selection,
      targets: targets,
      targetIsNumberedList: targetIsNumberedList,
      startNumber: startNumber,
      buildReplacement: (Node node, int idx) => alreadyTarget
          ? _buildReplacementNode(
              node,
              type: ParagraphBlockKeys.type,
              extraAttributes: const <String, dynamic>{},
            )
          : _convertNodeForAction(
              node,
              action,
              numberedIndex: startNumber + idx,
            ),
    );
  }

  static Future<void> _applyBlockConversions(
    EditorState editorState, {
    required Selection selection,
    required List<Node> targets,
    required Node Function(Node node, int index) buildReplacement,
    required bool targetIsNumberedList,
    int startNumber = 1,
  }) async {
    if (targets.isEmpty) return;
    final replacements = List<Node>.generate(
      targets.length,
      (int i) => buildReplacement(targets[i], i),
    );
    final promotedPerTarget = List<List<Node>>.generate(
      targets.length,
      (int i) {
        final node = targets[i];
        final replacement = replacements[i];
        if (_isListNodeType(replacement.type) || node.children.isEmpty) {
          return const <Node>[];
        }
        final promoted = node.children.map(_cloneNode).toList();
        _normalizeNumberedListSequence(promoted);
        return promoted;
      },
    );

    final tx = editorState.transaction;
    final lastNode = targets.last;
    final lastReplacement = replacements.last;
    final lastPromoted = promotedPerTarget.last;

    if (lastPromoted.isNotEmpty) {
      if (lastPromoted.last.type == NumberedListBlockKeys.type) {
        final trailingNum = (lastPromoted
                .last.attributes[NumberedListBlockKeys.number] as int?) ??
            1;
        _appendSiblingRenumberUpdates(
          tx,
          lastNode.next,
          startNumber: trailingNum + 1,
        );
      } else if (lastNode.type == NumberedListBlockKeys.type) {
        _appendSiblingRenumberUpdates(tx, lastNode.next, startNumber: 1);
      }
    } else if (targetIsNumberedList) {
      _appendSiblingRenumberUpdates(
        tx,
        lastNode.next,
        startNumber: startNumber + targets.length,
      );
    } else if (lastNode.type == NumberedListBlockKeys.type &&
        lastReplacement.type != NumberedListBlockKeys.type) {
      _appendSiblingRenumberUpdates(tx, lastNode.next, startNumber: 1);
    }

    var promotedBeforeEndSameParent = 0;
    final endParentPath = selection.end.path.length > 1
        ? selection.end.path.sublist(0, selection.end.path.length - 1)
        : const <int>[];

    for (var i = targets.length - 1; i >= 0; i--) {
      final node = targets[i];
      final replacement = replacements[i];
      final targetPath = List<int>.from(node.path);
      final List<Node> promotedChildren = promotedPerTarget[i];

      // Insert replacement and promoted children at targetPath before deleting
      // the old node so DeleteOperation path transformation never shifts the
      // newly inserted block onto the preceding sibling's index.
      tx.insertNodes(
        targetPath,
        <Node>[replacement, ...promotedChildren],
      );
      tx.deleteNode(node);

      if (promotedChildren.isNotEmpty) {
        final parentPrefix = targetPath.sublist(0, targetPath.length - 1);
        final baseIdx = targetPath.last;
        if (i < targets.length - 1 &&
            listEquals(parentPrefix, endParentPath) &&
            baseIdx < selection.end.path.last) {
          promotedBeforeEndSameParent += promotedChildren.length;
        }
      }
    }

    final firstLen = replacements.first.delta?.length ?? 0;
    final lastLen = replacements.last.delta?.length ?? 0;
    if (selection.isSingle) {
      tx.afterSelection = Selection(
        start: Position(
          path: List<int>.from(selection.start.path),
          offset: selection.start.offset.clamp(0, firstLen),
        ),
        end: Position(
          path: List<int>.from(selection.end.path),
          offset: selection.end.offset.clamp(0, lastLen),
        ),
      );
    } else {
      final adjustedEndPath = List<int>.from(selection.end.path);
      if (promotedBeforeEndSameParent > 0 && adjustedEndPath.isNotEmpty) {
        adjustedEndPath[adjustedEndPath.length - 1] +=
            promotedBeforeEndSameParent;
      }
      tx.afterSelection = Selection(
        start: Position(
          path: List<int>.from(selection.start.path),
          offset: selection.start.offset.clamp(0, firstLen),
        ),
        end: Position(
          path: adjustedEndPath,
          offset: selection.end.offset.clamp(0, lastLen),
        ),
      );
    }
    await editorState.apply(tx);
  }

  static void _normalizeNumberedListSequence(List<Node> nodes) {
    var nextNum = 1;
    for (final node in nodes) {
      if (node.type == NumberedListBlockKeys.type) {
        node.updateAttributes(
          <String, dynamic>{NumberedListBlockKeys.number: nextNum++},
        );
      } else {
        nextNum = 1;
      }
      if (node.children.isNotEmpty) {
        _normalizeNumberedListSequence(node.children);
      }
    }
  }

  static bool _areNodesAlreadyTargetBlock(
    List<Node> nodes,
    NoteToolbarFormatAction action,
  ) {
    switch (action) {
      case NoteToolbarFormatAction.heading2:
        return nodes.every(
          (Node n) =>
              n.type == HeadingBlockKeys.type &&
              n.attributes[HeadingBlockKeys.level] == 2,
        );
      case NoteToolbarFormatAction.bulletList:
        return nodes.every((Node n) => n.type == BulletedListBlockKeys.type);
      case NoteToolbarFormatAction.numberedList:
        return nodes.every((Node n) => n.type == NumberedListBlockKeys.type);
      case NoteToolbarFormatAction.checklist:
        return nodes.every((Node n) => n.type == TodoListBlockKeys.type);
      case NoteToolbarFormatAction.blockquote:
        return nodes.every((Node n) => n.type == QuoteBlockKeys.type);
      case NoteToolbarFormatAction.codeBlock:
        return nodes.every(
          (Node n) => n.type == DaywellAppFlowyMarkdownCodec.codeBlockType,
        );
      case NoteToolbarFormatAction.bold:
      case NoteToolbarFormatAction.italic:
      case NoteToolbarFormatAction.strikethrough:
      case NoteToolbarFormatAction.inlineCode:
      case NoteToolbarFormatAction.internalLink:
        return false;
    }
  }

  static Node _convertNodeForAction(
    Node node,
    NoteToolbarFormatAction action, {
    required int numberedIndex,
  }) {
    switch (action) {
      case NoteToolbarFormatAction.heading2:
        return _buildReplacementNode(
          node,
          type: HeadingBlockKeys.type,
          extraAttributes: const <String, dynamic>{HeadingBlockKeys.level: 2},
        );
      case NoteToolbarFormatAction.bulletList:
        return _buildReplacementNode(
          node,
          type: BulletedListBlockKeys.type,
          extraAttributes: const <String, dynamic>{},
        );
      case NoteToolbarFormatAction.numberedList:
        return _buildReplacementNode(
          node,
          type: NumberedListBlockKeys.type,
          extraAttributes: <String, dynamic>{
            NumberedListBlockKeys.number: numberedIndex,
          },
        );
      case NoteToolbarFormatAction.checklist:
        return _buildReplacementNode(
          node,
          type: TodoListBlockKeys.type,
          extraAttributes: const <String, dynamic>{
            TodoListBlockKeys.checked: false,
          },
        );
      case NoteToolbarFormatAction.blockquote:
        return _buildReplacementNode(
          node,
          type: QuoteBlockKeys.type,
          extraAttributes: const <String, dynamic>{},
        );
      case NoteToolbarFormatAction.codeBlock:
        final plainText = node.delta?.toPlainText() ?? '';
        return _buildReplacementNode(
          node,
          type: DaywellAppFlowyMarkdownCodec.codeBlockType,
          extraAttributes: const <String, dynamic>{'language': ''},
          overrideDelta: Delta()..insert(plainText),
        );
      case NoteToolbarFormatAction.bold:
      case NoteToolbarFormatAction.italic:
      case NoteToolbarFormatAction.strikethrough:
      case NoteToolbarFormatAction.inlineCode:
      case NoteToolbarFormatAction.internalLink:
        return _cloneNode(node);
    }
  }

  static Future<void> _applyInternalLinkAction(
    EditorState editorState,
    Selection selection,
  ) async {
    final node = editorState.document.nodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null ||
        delta == null ||
        node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
      return;
    }

    final tx = editorState.transaction;
    if (selection.isCollapsed || !selection.isSingle) {
      final offset = selection.start.offset.clamp(0, delta.length);
      tx.insertText(node, offset, '[[]]');
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: offset + 2,
        ),
      );
      await editorState.apply(tx);
      return;
    }

    final start = selection.start.offset.clamp(0, delta.length);
    final end = selection.end.offset.clamp(0, delta.length);
    if (end <= start) {
      tx.insertText(node, start, '[[]]');
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: start + 2,
        ),
      );
      await editorState.apply(tx);
      return;
    }

    final selectedText = delta.slice(start, end).toPlainText();
    final trimmed = selectedText.trim();
    if (trimmed.isEmpty) {
      tx.insertText(node, start, '[[]]');
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: start + 2,
        ),
      );
      await editorState.apply(tx);
      return;
    }

    final existingAttr = _hasInternalLinkAttrInRange(delta, start, end);
    const key = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
    if (existingAttr) {
      tx.formatText(node, start, end - start, <String, dynamic>{key: null});
      tx.afterSelection = selection;
      await editorState.apply(tx);
      return;
    }

    if (trimmed.startsWith('[[') &&
        trimmed.endsWith(']]') &&
        trimmed.length > 4) {
      final unwrapped = trimmed.substring(2, trimmed.length - 2);
      tx.deleteText(node, start, end - start);
      tx.insertText(node, start, unwrapped);
      tx.afterSelection = Selection(
        start: Position(path: List<int>.from(node.path), offset: start),
        end: Position(
          path: List<int>.from(node.path),
          offset: start + unwrapped.length,
        ),
      );
      await editorState.apply(tx);
      return;
    }

    final leadingWs = selectedText.indexOf(trimmed);
    final targetStart = start + (leadingWs < 0 ? 0 : leadingWs);
    tx.formatText(
      node,
      targetStart,
      trimmed.length,
      <String, dynamic>{key: trimmed},
    );
    tx.afterSelection = selection;
    await editorState.apply(tx);
  }

  static bool _hasInternalLinkAttrInRange(Delta delta, int start, int end) {
    const key = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
    final slice = delta.slice(start, end);
    for (final op in slice) {
      if (op is TextInsert) {
        final target = op.attributes?[key];
        if (target is String && target.trim().isNotEmpty) {
          return true;
        }
      }
    }
    return false;
  }

  static List<Node> _collectSelectedBlockNodes(
    Document document,
    Selection selection,
  ) {
    if (selection.isSingle) {
      final node = document.nodeAtPath(selection.start.path);
      return node == null ? const <Node>[] : <Node>[node];
    }

    final startNode = document.nodeAtPath(selection.start.path);
    final endNode = document.nodeAtPath(selection.end.path);
    if (startNode == null || endNode == null) {
      return const <Node>[];
    }

    final flattened = <Node>[];
    void visit(List<Node> nodes) {
      for (final node in nodes) {
        flattened.add(node);
        if (node.children.isNotEmpty) {
          visit(node.children);
        }
      }
    }

    visit(document.root.children);

    final startIdx = flattened.indexWhere(
      (Node n) => listEquals(n.path, startNode.path),
    );
    final endIdx = flattened.indexWhere(
      (Node n) => listEquals(n.path, endNode.path),
    );
    if (startIdx == -1 || endIdx == -1) {
      return <Node>[startNode];
    }

    final lo = startIdx <= endIdx ? startIdx : endIdx;
    final hi = startIdx <= endIdx ? endIdx : startIdx;
    final raw = flattened.sublist(lo, hi + 1);
    final selected = <Node>[];
    for (final candidate in raw) {
      if (candidate.delta == null) continue;
      final hasSelectedAncestor = selected.any(
        (Node ancestor) => _isDescendantPath(candidate.path, ancestor.path),
      );
      if (!hasSelectedAncestor) {
        selected.add(candidate);
      }
    }
    return selected;
  }

  static bool _isDescendantPath(List<int> path, List<int> ancestorPath) {
    if (path.length <= ancestorPath.length) return false;
    for (var i = 0; i < ancestorPath.length; i++) {
      if (path[i] != ancestorPath[i]) return false;
    }
    return true;
  }

  static Delta _cloneDelta(Delta? delta) {
    if (delta == null) return Delta();
    final cloned = Delta();
    for (final op in delta) {
      if (op is TextInsert) {
        final attrs = op.attributes == null
            ? null
            : Map<String, dynamic>.from(op.attributes!);
        cloned.insert(op.text, attributes: attrs);
      } else {
        cloned.add(op);
      }
    }
    return cloned;
  }

  static Node _cloneNode(Node node) {
    final attrs = <String, dynamic>{};
    for (final entry in node.attributes.entries) {
      if (entry.key == blockComponentDelta) {
        attrs[entry.key] = _cloneDelta(node.delta).toJson();
      } else {
        attrs[entry.key] = entry.value;
      }
    }
    return Node(
      type: node.type,
      attributes: attrs,
      children: node.children.map(_cloneNode).toList(),
    );
  }

  static Node _cloneNodeWithNumber(Node node, {required int number}) {
    final attrs = <String, dynamic>{};
    for (final entry in node.attributes.entries) {
      if (entry.key == blockComponentDelta) {
        attrs[entry.key] = _cloneDelta(node.delta).toJson();
      } else {
        attrs[entry.key] = entry.value;
      }
    }
    attrs[NumberedListBlockKeys.number] = number;
    return Node(
      type: node.type,
      attributes: attrs,
      children: node.children.map(_cloneNode).toList(),
    );
  }

  static Node _buildReplacementNode(
    Node original, {
    required String type,
    required Map<String, dynamic> extraAttributes,
    Delta? overrideDelta,
  }) {
    final deltaToUse = _cloneDelta(overrideDelta ?? original.delta);
    final attrs = <String, dynamic>{
      ...extraAttributes,
      blockComponentDelta: deltaToUse.toJson(),
    };
    final List<Node> retainedChildren = _isListNodeType(type)
        ? original.children.map(_cloneNode).toList()
        : const <Node>[];
    return Node(
      type: type,
      attributes: attrs,
      children: retainedChildren,
    );
  }
}

class DaywellNumberedListPreMutationState {
  final Set<String> nonHeadIds;
  final Set<String> allIds;

  const DaywellNumberedListPreMutationState({
    required this.nonHeadIds,
    required this.allIds,
  });
}

class _TableSelectionContext {
  final Node tableNode;
  final Node cellNode;
  final int row;
  final int col;
  final int rowsLen;
  final int colsLen;

  const _TableSelectionContext({
    required this.tableNode,
    required this.cellNode,
    required this.row,
    required this.col,
    required this.rowsLen,
    required this.colsLen,
  });
}

class _AttributeSpan {
  final int start;
  final int end;
  final String text;
  final dynamic value;
  final Map<String, dynamic> baseAttrs;

  const _AttributeSpan({
    required this.start,
    required this.end,
    required this.text,
    required this.value,
    required this.baseAttrs,
  });
}
