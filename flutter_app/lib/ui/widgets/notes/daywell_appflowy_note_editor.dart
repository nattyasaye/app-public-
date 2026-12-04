import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../domain/notes/note_editor_formatting.dart';
import '../../../domain/notes/note_markdown.dart';
import 'appflowy_markdown_codec.dart';

/// Immutable snapshot of active formatting, block type, checklist state, and
/// wiki-link context derived from an [EditorState] selection.
class DaywellAppFlowyToolbarSnapshot {
  final bool heading2;
  final bool bold;
  final bool italic;
  final bool strikethrough;
  final bool bulletList;
  final bool numberedList;
  final bool checklist;
  final bool blockquote;
  final bool inlineCode;
  final bool codeBlock;
  final NoteChecklistLineStatus? activeChecklist;
  final String? activeInternalLinkTarget;

  const DaywellAppFlowyToolbarSnapshot({
    this.heading2 = false,
    this.bold = false,
    this.italic = false,
    this.strikethrough = false,
    this.bulletList = false,
    this.numberedList = false,
    this.checklist = false,
    this.blockquote = false,
    this.inlineCode = false,
    this.codeBlock = false,
    this.activeChecklist,
    this.activeInternalLinkTarget,
  });

  bool sameUiState(DaywellAppFlowyToolbarSnapshot other) {
    return heading2 == other.heading2 &&
        bold == other.bold &&
        italic == other.italic &&
        strikethrough == other.strikethrough &&
        bulletList == other.bulletList &&
        numberedList == other.numberedList &&
        checklist == other.checklist &&
        blockquote == other.blockquote &&
        inlineCode == other.inlineCode &&
        codeBlock == other.codeBlock &&
        activeChecklist?.lineIndex == other.activeChecklist?.lineIndex &&
        activeChecklist?.checked == other.activeChecklist?.checked &&
        activeInternalLinkTarget == other.activeInternalLinkTarget;
  }
}

/// Active AppFlowy rich-text body surface for Daywell Notes (Stage N6C.1).
///
/// Wraps [AppFlowyEditor] inside Daywell's theme, block builders, and
/// English/Amharic localization fallback while keeping Notes title, metadata,
/// and canonical Markdown persistence decoupled from the widget.
class DaywellAppFlowyNoteEditor extends StatelessWidget {
  final EditorState editorState;
  final String placeholderText;
  final bool autoFocus;
  final EdgeInsets? padding;

  const DaywellAppFlowyNoteEditor({
    super.key,
    required this.editorState,
    this.placeholderText = '',
    this.autoFocus = false,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final existingLocalizations = Localizations.of<AppFlowyEditorLocalizations>(
      context,
      AppFlowyEditorLocalizations,
    );
    if (existingLocalizations != null) {
      return _buildEditor(context);
    }
    return Localizations.override(
      context: context,
      delegates: const <LocalizationsDelegate<dynamic>>[
        DaywellAppFlowyEditorLocalizationsDelegate(),
      ],
      child: Builder(
        builder: (BuildContext innerContext) {
          final resolved = Localizations.of<AppFlowyEditorLocalizations>(
            innerContext,
            AppFlowyEditorLocalizations,
          );
          if (resolved == null) {
            return const SizedBox(height: 240);
          }
          return _buildEditor(innerContext);
        },
      ),
    );
  }

  Widget _buildEditor(BuildContext context) {
    final builders = DaywellAppFlowyTheme.buildBlockComponentBuilders(context);
    builders[ParagraphBlockKeys.type] = ParagraphBlockComponentBuilder(
      configuration: standardBlockComponentConfiguration.copyWith(
        placeholderText: (Node node) {
          if (node.path.length == 1 && node.path.first == 0) {
            return placeholderText;
          }
          return '';
        },
      ),
    );

    final resolvedPadding = padding ??
        const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingMd,
          vertical: SharedDesignTokens.spacingCompact,
        );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 240),
      child: AppFlowyEditor(
        editorState: editorState,
        editorStyle: DaywellAppFlowyTheme.buildEditorStyle(
          context,
          padding: resolvedPadding,
        ),
        blockComponentBuilders: builders,
        characterShortcutEvents: standardCharacterShortcutEvents,
        commandShortcutEvents: standardCommandShortcutEvents,
        shrinkWrap: true,
        disableScrollService: true,
        autoFocus: autoFocus,
        editable: true,
      ),
    );
  }
}

/// Pure UI-layer AppFlowy [EditorState] inspection and transaction commands
/// powering Daywell's Notes formatting toolbar, interactive checklists, and
/// `[[Note Title]]` internal links.
class DaywellAppFlowyEditorCommands {
  const DaywellAppFlowyEditorCommands._();

  static final RegExp _wikiLinkPattern = RegExp(r'\[\[([^\]\r\n]+?)\]\]');

  /// Inspects [editorState]'s current selection and returns toolbar highlights,
  /// active checklist status, and active wiki-link target if any.
  static DaywellAppFlowyToolbarSnapshot inspectSelection(
    EditorState editorState,
  ) {
    final rawSelection = editorState.selection;
    if (rawSelection == null) {
      return const DaywellAppFlowyToolbarSnapshot();
    }
    final selection = rawSelection.normalized;
    final startNode = editorState.document.nodeAtPath(selection.start.path);
    final selectedNodes = _collectSelectedBlockNodes(
      editorState.document,
      selection,
    );

    final bool heading2 = selectedNodes.isNotEmpty &&
        selectedNodes.every(
          (Node n) =>
              n.type == HeadingBlockKeys.type &&
              n.attributes[HeadingBlockKeys.level] == 2,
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

    final NoteChecklistLineStatus? activeChecklist =
        startNode != null && startNode.type == TodoListBlockKeys.type
            ? NoteChecklistLineStatus(
                lineIndex: _todoNodeOrderIndex(editorState.document, startNode),
                checked:
                    startNode.attributes[TodoListBlockKeys.checked] == true,
              )
            : null;

    final String? activeWikiTarget = startNode != null
        ? _resolveActiveInternalLinkTarget(
            startNode,
            selection.start.offset,
          )
        : null;

    return DaywellAppFlowyToolbarSnapshot(
      heading2: heading2,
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
      activeChecklist: activeChecklist,
      activeInternalLinkTarget: activeWikiTarget,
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

  /// Toggles the `TodoListBlockKeys.checked` flag on the currently focused
  /// checklist block without modifying surrounding Markdown text.
  static Future<bool> toggleActiveChecklist(EditorState editorState) async {
    final selection = editorState.selection?.normalized;
    if (selection == null) return false;
    final node = editorState.document.nodeAtPath(selection.start.path);
    if (node == null || node.type != TodoListBlockKeys.type) {
      return false;
    }
    final currentChecked = node.attributes[TodoListBlockKeys.checked] == true;
    final tx = editorState.transaction;
    tx.updateNode(
      node,
      <String, dynamic>{TodoListBlockKeys.checked: !currentChecked},
    );
    tx.afterSelection = selection;
    await editorState.apply(tx);
    return true;
  }

  /// Builds a collapsed selection at the end of the last node in [document].
  static Selection? buildEndSelection(Document document) {
    final children = document.root.children;
    if (children.isEmpty) return null;
    Node cursor = children.last;
    while (cursor.children.isNotEmpty && cursor.delta == null) {
      cursor = cursor.children.last;
    }
    final len = cursor.delta?.length ?? 0;
    return Selection.collapsed(
      Position(
        path: List<int>.from(cursor.path),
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

    var pos = 0;
    for (final op in delta) {
      if (op is! TextInsert) continue;
      final len = op.text.length;
      final end = pos + len;
      final attrTarget =
          op.attributes?[DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey];
      if (attrTarget is String &&
          attrTarget.trim().isNotEmpty &&
          offset >= pos &&
          offset <= end) {
        return attrTarget.trim();
      }
      pos = end;
    }

    final plain = delta.toPlainText();
    for (final match in _wikiLinkPattern.allMatches(plain)) {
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
      if (editorState.toggledStyle.containsKey(key)) {
        return editorState.toggledStyle[key] == true;
      }
      final node = editorState.document.nodeAtPath(selection.start.path);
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

    final nodes = _collectSelectedBlockNodes(editorState.document, selection);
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
    final isActive = _isInlineAttributeActive(editorState, selection, key);
    final nextValue = !isActive;

    if (selection.isCollapsed) {
      editorState.updateToggledStyle(key, nextValue);
      return;
    }

    final nodes = _collectSelectedBlockNodes(editorState.document, selection);
    if (nodes.isEmpty) return;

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
    await editorState.apply(tx);
  }

  static Future<void> _toggleBlockType(
    EditorState editorState,
    Selection selection,
    NoteToolbarFormatAction action,
  ) async {
    final targets = _collectSelectedBlockNodes(editorState.document, selection);
    if (targets.isEmpty) return;

    final bool alreadyTarget = _areNodesAlreadyTargetBlock(targets, action);
    final tx = editorState.transaction;
    var nextNumber = 1;

    for (final node in targets) {
      final targetPath = List<int>.from(node.path);
      final Node replacement = alreadyTarget
          ? _buildReplacementNode(
              node,
              type: ParagraphBlockKeys.type,
              extraAttributes: const <String, dynamic>{},
            )
          : _convertNodeForAction(
              node,
              action,
              numberedIndex: nextNumber++,
            );
      // Delete before inserting at targetPath so node.path never shifts to
      // point at the newly inserted sibling.
      tx.deleteNode(node);
      tx.insertNode(targetPath, replacement);
    }

    tx.afterSelection = selection;
    await editorState.apply(tx);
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
    if (node == null || delta == null) return;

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
    return Node(
      type: type,
      attributes: attrs,
      children: original.children.map(_cloneNode).toList(),
    );
  }
}
