import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_links.dart';
import '../../../domain/notes/note_models.dart';
import 'appflowy_markdown_codec.dart';
import 'daywell_appflowy_editor_commands.dart';
import 'daywell_mobile_clipboard_toolbar.dart';
import 'daywell_table_block.dart';

export 'daywell_appflowy_editor_commands.dart';

/// Unified AppFlowy rich-text reading and editing surface for Daywell Notes
/// (Stage N6.2).
///
/// Wraps [AppFlowyEditor] inside Daywell's canonical theme, custom block
/// builders, English/Amharic localization fallback, safe external link
/// sanitization, interactive checklists, and `[[Note Title]]` internal link
/// resolution while keeping Note title, metadata, and persistence decoupled.
class DaywellAppFlowyNoteEditor extends StatefulWidget {
  final EditorState editorState;
  final bool editable;
  final String placeholderText;
  final String emptyReadMessage;
  final bool autoFocus;
  final int focusRequestToken;
  final int focusDismissToken;
  final EdgeInsets? padding;
  final List<NoteEntity>? notes;
  final FutureOr<void> Function(Node node)? onToggleTodoNode;
  final ValueChanged<NoteEntity>? onOpenInternalNote;
  final void Function(String targetTitle, List<NoteEntity> matches)?
      onOpenAmbiguousInternalLink;
  final ValueChanged<String>? onMissingInternalLink;
  final ValueChanged<String>? onOpenExternalUrl;
  final VoidCallback? onTapBodyToEdit;
  final VoidCallback? onEditableSurfaceTapped;
  final double? viewportHeight;
  final VoidCallback? onPinchStart;
  final ValueChanged<double>? onPinchUpdate;
  final VoidCallback? onPinchEnd;

  const DaywellAppFlowyNoteEditor({
    super.key,
    required this.editorState,
    this.editable = true,
    this.placeholderText = '',
    this.emptyReadMessage = 'Nothing written yet.',
    this.autoFocus = false,
    this.focusRequestToken = 0,
    this.focusDismissToken = 0,
    this.padding,
    this.notes,
    this.onToggleTodoNode,
    this.onOpenInternalNote,
    this.onOpenAmbiguousInternalLink,
    this.onMissingInternalLink,
    this.onOpenExternalUrl,
    this.onTapBodyToEdit,
    this.onEditableSurfaceTapped,
    this.viewportHeight,
    this.onPinchStart,
    this.onPinchUpdate,
    this.onPinchEnd,
  });

  @override
  State<DaywellAppFlowyNoteEditor> createState() =>
      _DaywellAppFlowyNoteEditorState();
}

class _DaywellAppFlowyNoteEditorState extends State<DaywellAppFlowyNoteEditor> {
  static const Set<String> _replacedCommandKeys = <String>{
    'toggle into Heading 1',
    'toggle into Heading 2',
    'toggle into Heading 3',
    'toggle Body',
    'open inline link',
    'open links',
    'link menu',
  };

  static final RegExp _markdownLinkTrailingRe = RegExp(
    r'\[([^\]]+)\]\(([^)\r\n]+)\)$',
  );

  static KeyEventResult _handleHeadingShortcut(
    EditorState editorState,
    int level,
  ) {
    if (editorState.selection == null) {
      return KeyEventResult.ignored;
    }
    unawaited(
      DaywellAppFlowyEditorCommands.toggleHeadingLevel(editorState, level),
    );
    return KeyEventResult.handled;
  }

  static KeyEventResult _handleBodyShortcut(EditorState editorState) {
    if (editorState.selection == null) {
      return KeyEventResult.ignored;
    }
    unawaited(
      DaywellAppFlowyEditorCommands.convertSelectionToParagraph(editorState),
    );
    return KeyEventResult.handled;
  }

  /// Primary cross-platform heading and Body shortcuts.
  ///
  /// Replaces AppFlowy's built-in `toggleHeadingCommands` keys so legacy
  /// `Ctrl/Cmd+Shift+T/G/J/B` aliases (which conflict with browser/OS tab
  /// restore, find-previous, console/downloads, and bookmarks bar shortcuts)
  /// are not registered.
  static final List<CommandShortcutEvent> _daywellHeadingCommandShortcutEvents =
      List<CommandShortcutEvent>.unmodifiable(
    <CommandShortcutEvent>[
      CommandShortcutEvent(
        key: 'toggle into Heading 1',
        getDescription: () => 'Toggle Heading 1',
        command: 'ctrl+alt+1',
        macOSCommand: 'cmd+alt+1',
        handler: (EditorState editorState) =>
            _handleHeadingShortcut(editorState, 1),
      ),
      CommandShortcutEvent(
        key: 'toggle into Heading 2',
        getDescription: () => 'Toggle Heading 2',
        command: 'ctrl+alt+2',
        macOSCommand: 'cmd+alt+2',
        handler: (EditorState editorState) =>
            _handleHeadingShortcut(editorState, 2),
      ),
      CommandShortcutEvent(
        key: 'toggle into Heading 3',
        getDescription: () => 'Toggle Heading 3',
        command: 'ctrl+alt+3',
        macOSCommand: 'cmd+alt+3',
        handler: (EditorState editorState) =>
            _handleHeadingShortcut(editorState, 3),
      ),
      CommandShortcutEvent(
        key: 'toggle Body',
        getDescription: () => 'Convert Heading to Body Paragraph',
        command: 'ctrl+alt+0',
        macOSCommand: 'cmd+alt+0',
        handler: _handleBodyShortcut,
      ),
    ],
  );

  /// Wraps AppFlowy's `# `..`###### ` character shortcut so H4-H6 clamp to H3,
  /// matching Daywell Notes' documented H1-H3 heading schema.
  static final CharacterShortcutEvent _daywellFormatSignToHeading =
      CharacterShortcutEvent(
    key: formatSignToHeading.key,
    character: formatSignToHeading.character,
    handler: (EditorState editorState) async {
      final handled = await formatSignToHeading.handler(editorState);
      if (!handled) return false;
      final selection = editorState.selection;
      if (selection == null) return true;
      final node = editorState.getNodeAtPath(selection.start.path);
      if (node != null && node.type == HeadingBlockKeys.type) {
        final rawLevel = (node.attributes[HeadingBlockKeys.level] as int?) ?? 1;
        if (rawLevel < 1 || rawLevel > 3) {
          final tx = editorState.transaction;
          tx.updateNode(node, <String, dynamic>{
            HeadingBlockKeys.level: rawLevel.clamp(1, 3),
          });
          tx.afterSelection = selection;
          await editorState.apply(tx);
        }
      }
      return true;
    },
  );

  /// Replaces AppFlowy's built-in `formatMarkdownLinkToLink` (`)`) shortcut so
  /// typed `[label](url)` syntax only creates a hyperlink when the target passes
  /// [NoteDocumentCodec.sanitizeUrl]. Unsafe, relative, or malformed URLs stay
  /// plain literal text without writing an unsafe `href` attribute.
  static final CharacterShortcutEvent _daywellFormatMarkdownLinkToLink =
      CharacterShortcutEvent(
    key: 'daywell_format_markdown_link_to_link',
    character: ')',
    handler: (EditorState editorState) async {
      final selection = editorState.selection;
      if (selection == null ||
          !selection.isCollapsed ||
          selection.end.offset < 6) {
        return false;
      }
      final node = editorState.getNodeAtPath(selection.end.path);
      final delta = node?.delta;
      if (node == null ||
          delta == null ||
          node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
        return false;
      }
      final slicedText = delta.slice(0, selection.end.offset).toPlainText();
      final match = _markdownLinkTrailingRe.firstMatch('$slicedText)');
      if (match == null) {
        return false;
      }
      final title = match.group(1) ?? '';
      final rawUrl = match.group(2) ?? '';
      if (title.isEmpty) {
        return false;
      }
      final safeUrl = NoteDocumentCodec.sanitizeUrl(rawUrl);
      if (safeUrl == null) {
        return false;
      }
      final tx = editorState.transaction
        ..deleteText(
          node,
          match.start,
          match.end - match.start - 1,
        )
        ..insertText(
          node,
          match.start,
          title,
          attributes: <String, dynamic>{
            BuiltInAttributeKey.href: safeUrl,
          },
        );
      tx.afterSelection = Selection.collapsed(
        Position(
          path: List<int>.from(node.path),
          offset: match.start + title.length,
        ),
      );
      await editorState.apply(tx);
      return true;
    },
  );

  static CharacterShortcutEvent _wrapNumberedListCharacterShortcut(
    CharacterShortcutEvent event,
  ) {
    return CharacterShortcutEvent(
      key: event.key,
      character: event.character,
      handler: (EditorState editorState) async {
        final preState =
            DaywellAppFlowyEditorCommands.capturePreNumberedListState(
          editorState.document,
        );
        final handled = await event.handler(editorState);
        if (!handled) {
          return false;
        }
        await DaywellAppFlowyEditorCommands.normalizeNumberedListsInternal(
          editorState,
          preState: preState,
        );
        return true;
      },
    );
  }

  static CommandShortcutEvent _wrapCommandShortcutIfNeeded(
    CommandShortcutEvent event,
  ) {
    if (tableCommands.contains(event)) {
      return event;
    }
    if (event.key == indentCommand.key) {
      return event.copyWith(
        handler: (EditorState editorState) {
          final selection = editorState.selection;
          if (selection != null) {
            final node = editorState.document.nodeAtPath(selection.start.path);
            if (DaywellAppFlowyEditorCommands.canIndentNode(node)) {
              unawaited(
                DaywellAppFlowyEditorCommands.indentSelection(editorState),
              );
              return KeyEventResult.handled;
            }
          }
          return event.handler(editorState);
        },
      );
    }
    if (event.key == outdentCommand.key) {
      return event.copyWith(
        handler: (EditorState editorState) {
          final selection = editorState.selection;
          if (selection != null) {
            final node = editorState.document.nodeAtPath(selection.start.path);
            if (DaywellAppFlowyEditorCommands.canOutdentNode(node)) {
              unawaited(
                DaywellAppFlowyEditorCommands.outdentSelection(editorState),
              );
              return KeyEventResult.handled;
            }
          }
          return event.handler(editorState);
        },
      );
    }
    if (event.key == backspaceCommand.key) {
      return event.copyWith(
        handler: (EditorState editorState) {
          final canReset =
              DaywellAppFlowyEditorCommands.canBackspaceLeadingNumbered(
            editorState,
          );
          if (canReset) {
            unawaited(
              DaywellAppFlowyEditorCommands.backspaceLeadingNumbered(
                editorState,
              ),
            );
            return KeyEventResult.handled;
          }
          return event.handler(editorState);
        },
      );
    }
    return event;
  }

  static final List<CharacterShortcutEvent> _editableCharacterShortcutEvents =
      List<CharacterShortcutEvent>.unmodifiable(
    standardCharacterShortcutEvents.map((CharacterShortcutEvent event) {
      if (identical(event, formatSignToHeading) ||
          event.key == formatSignToHeading.key) {
        return _wrapNumberedListCharacterShortcut(_daywellFormatSignToHeading);
      }
      if (identical(event, formatMarkdownLinkToLink)) {
        return _daywellFormatMarkdownLinkToLink;
      }
      if (event.character == '\n' ||
          event.key == formatNumberToNumberedList.key) {
        return _wrapNumberedListCharacterShortcut(event);
      }
      return event;
    }),
  );

  late final List<CommandShortcutEvent> _instanceCommandShortcutEvents =
      List<CommandShortcutEvent>.unmodifiable(
    <CommandShortcutEvent>[
      ..._daywellHeadingCommandShortcutEvents,
      openInlineLinkCommand.copyWith(
        getDescription: () => 'Open inline link safely',
        handler: _handleOpenInlineLinkShortcut,
      ),
      openLinksCommand.copyWith(
        getDescription: () => 'Open links in selection safely',
        handler: _handleOpenLinksShortcut,
      ),
      ...standardCommandShortcutEvents
          .where(
            (CommandShortcutEvent event) =>
                !_replacedCommandKeys.contains(event.key),
          )
          .map(_wrapCommandShortcutIfNeeded),
    ],
  );

  final GlobalKey _editorKey = GlobalKey();
  final Map<String, TapGestureRecognizer> _externalLinkRecognizers =
      <String, TapGestureRecognizer>{};
  late EditorScrollController _editorScrollController;
  late FocusScopeNode _editorFocusScopeNode;
  static const double _minPinchBaselineSpan = 16.0;
  static const double _pinchActivationDeadzoneRatio = 0.06;

  int _activationTicket = 0;
  int? _activePointerId;
  Offset? _pointerDownPosition;
  bool _pointerMovedBeyondSlop = false;
  bool _handledBlankCanvasTap = false;
  bool _suppressNextPointerUpActivation = false;
  bool _focusDismissed = false;
  Offset? _pendingReadToEditTapGlobalPosition;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  bool _multiPointerGestureActive = false;
  bool _isPinching = false;
  bool _pinchExceededDeadzone = false;
  int? _pinchPointerA;
  int? _pinchPointerB;
  double? _pinchBaselineSpan;
  bool _hadFocusAtGestureStart = false;
  bool _focusDismissedAtGestureStart = false;
  Selection? _selectionAtGestureStart;

  Map<String, BlockComponentBuilder>? _cachedBlockBuilders;
  Object? _cachedBuildersSignature;
  EditorStyle? _cachedEditorStyle;
  Object? _cachedStyleSignature;
  int _readMeasurementEpoch = 0;
  ValueNotifier<double?> _readContentHeightNotifier =
      ValueNotifier<double?>(null);
  bool _readModeHasUnboundedHeight = false;
  StreamSubscription<EditorTransactionValue>? _numberedListTransactionSub;
  final Map<Transaction, DaywellNumberedListPreMutationState>
      _pendingPreTxStates =
      Map<Transaction, DaywellNumberedListPreMutationState>.identity();
  final Set<Transaction> _inFlightNormalizationTxs =
      Set<Transaction>.identity();

  void _resetReadContentHeightMeasurement() {
    _readMeasurementEpoch++;
    final oldNotifier = _readContentHeightNotifier;
    _readContentHeightNotifier = ValueNotifier<double?>(null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldNotifier.dispose();
    });
  }

  void _handleReadContentHeightChanged(int epoch, double measuredHeight) {
    if (!mounted ||
        epoch != _readMeasurementEpoch ||
        widget.editable ||
        !_readModeHasUnboundedHeight ||
        !measuredHeight.isFinite ||
        measuredHeight < 0) {
      return;
    }
    final current = _readContentHeightNotifier.value;
    if (current != null && (current - measuredHeight).abs() < 0.5) {
      return;
    }
    _readContentHeightNotifier.value = measuredHeight;
  }

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  void _handleToggleTodoFromBuilder(Node node) {
    final handler = widget.onToggleTodoNode;
    if (handler == null) return;
    // Tapping a checklist checkbox should toggle its completion state without
    // forcing a dismissed soft keyboard back open.
    _suppressNextPointerUpActivation = true;
    unawaited(Future<void>.value(handler(node)));
  }

  void _invalidateRenderCaches() {
    _cachedBlockBuilders = null;
    _cachedBuildersSignature = null;
    _cachedEditorStyle = null;
    _cachedStyleSignature = null;
  }

  EditorScrollController _createScrollController(EditorState editorState) {
    // AppFlowy Editor 6.2.0 registers an unremovable local `updateVisibleRange`
    // closure on `editorState.document.root` when `shrinkWrap: true`, causing
    // disposed `ValueNotifier<(int, int)>` errors on subsequent transactions.
    // Using `shrinkWrap: false` here keeps disposal leak-free. On
    // `AppFlowyEditor`, Read mode disables the scroll service so `SelectionArea`
    // never wraps a `SliverList`/`_SelectionKeepAliveState`, while Edit mode
    // enables it inside our bounded viewport so `Provider<EditorScrollController>`
    // and live item positions are available for selection.
    return EditorScrollController(
      editorState: editorState,
      shrinkWrap: false,
    );
  }

  FocusScopeNode _createFocusScopeNode() {
    return FocusScopeNode(
      debugLabel: 'daywell_note_editor_scope',
      canRequestFocus: widget.editable,
    );
  }

  void _attachNumberedListTransactionListener(EditorState editorState) {
    _numberedListTransactionSub?.cancel();
    _pendingPreTxStates.clear();
    _inFlightNormalizationTxs.clear();
    if (editorState.isDisposed) {
      _numberedListTransactionSub = null;
      return;
    }
    _numberedListTransactionSub = editorState.transactionStream.listen(
      _handleNumberedListTransaction,
    );
  }

  void _handleNumberedListTransaction(EditorTransactionValue event) {
    final (TransactionTime time, Transaction tx, ApplyOptions options) = event;
    if (!mounted || widget.editorState.isDisposed) {
      return;
    }
    if (_inFlightNormalizationTxs.contains(tx)) {
      if (time == TransactionTime.after) {
        _inFlightNormalizationTxs.remove(tx);
      }
      return;
    }
    if (time == TransactionTime.before) {
      if (!options.recordUndo) {
        return;
      }
      if (_pendingPreTxStates.length > 16) {
        _pendingPreTxStates.clear();
      }
      _pendingPreTxStates[tx] =
          DaywellAppFlowyEditorCommands.capturePreNumberedListState(
        widget.editorState.document,
      );
      return;
    }
    if (time == TransactionTime.after) {
      final preState = _pendingPreTxStates.remove(tx);
      if (!options.recordUndo || tx.operations.isEmpty) {
        return;
      }
      final EditorState targetEditorState = widget.editorState;
      unawaited(
        Future<void>.microtask(() async {
          if (!mounted ||
              !identical(widget.editorState, targetEditorState) ||
              targetEditorState.isDisposed) {
            return;
          }
          await DaywellAppFlowyEditorCommands.normalizeNumberedListsInternal(
            targetEditorState,
            preState: preState,
            sourceTransaction: tx,
            onCreateFixTransaction: (Transaction fixTx) {
              if (_inFlightNormalizationTxs.length > 16) {
                _inFlightNormalizationTxs.clear();
              }
              _inFlightNormalizationTxs.add(fixTx);
            },
          );
        }),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _editorScrollController = _createScrollController(widget.editorState);
    _editorFocusScopeNode = _createFocusScopeNode();
    _attachNumberedListTransactionListener(widget.editorState);
    if (widget.editable && (widget.autoFocus || widget.focusRequestToken > 0)) {
      _scheduleActivateEditorSession();
    }
  }

  @override
  void didUpdateWidget(covariant DaywellAppFlowyNoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.editorState, widget.editorState)) {
      _activationTicket++;
      _pendingReadToEditTapGlobalPosition = null;
      _suppressNextPointerUpActivation = false;
      _handledBlankCanvasTap = false;
      _resetPointerAndPinchState(notifyPinchEnd: true);
      _focusDismissed = false;
      _invalidateRenderCaches();
      _resetReadContentHeightMeasurement();
      _releaseEditorFocusAndKeyboard(oldWidget.editorState);
      _attachNumberedListTransactionListener(widget.editorState);
      final oldScrollController = _editorScrollController;
      _editorScrollController = _createScrollController(widget.editorState);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldScrollController.dispose();
      });
      _disposeRecognizers();
      final oldFocusScopeNode = _editorFocusScopeNode;
      oldFocusScopeNode.descendantsAreFocusable = false;
      oldFocusScopeNode.canRequestFocus = false;
      oldFocusScopeNode.unfocus();
      _editorFocusScopeNode = _createFocusScopeNode();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldFocusScopeNode.dispose();
      });
      if (widget.editable &&
          (widget.autoFocus || widget.focusRequestToken > 0)) {
        _scheduleActivateEditorSession(forceKeyboardReopen: true);
      }
    } else if (oldWidget.editable != widget.editable) {
      _disposeRecognizers();
      _suppressNextPointerUpActivation = false;
      _handledBlankCanvasTap = false;
      _resetPointerAndPinchState(notifyPinchEnd: true);
      _focusDismissed = false;
      _resetReadContentHeightMeasurement();
      _editorFocusScopeNode.descendantsAreFocusable = widget.editable;
      _editorFocusScopeNode.canRequestFocus = widget.editable;
      if (widget.editable) {
        final tapPos = _pendingReadToEditTapGlobalPosition;
        _pendingReadToEditTapGlobalPosition = null;
        _scheduleActivateEditorSession(
          pendingGlobalTapPosition: tapPos,
          preserveExistingSelection: tapPos == null,
          forceKeyboardReopen: true,
        );
      } else {
        _pendingReadToEditTapGlobalPosition = null;
        _activationTicket++;
        _releaseEditorFocusAndKeyboard(widget.editorState);
      }
    } else if (widget.editable &&
        (widget.focusRequestToken != oldWidget.focusRequestToken ||
            (widget.autoFocus && !oldWidget.autoFocus))) {
      _focusDismissed = false;
      _editorFocusScopeNode.descendantsAreFocusable = true;
      _editorFocusScopeNode.canRequestFocus = true;
      _scheduleActivateEditorSession(forceKeyboardReopen: true);
    } else if (widget.focusDismissToken != oldWidget.focusDismissToken) {
      _activationTicket++;
      _pendingReadToEditTapGlobalPosition = null;
      _suppressNextPointerUpActivation = false;
      _handledBlankCanvasTap = false;
      _resetPointerAndPinchState(notifyPinchEnd: true);
      _focusDismissed = true;
      _releaseEditorFocusAndKeyboard(widget.editorState);
    }
  }

  @override
  void dispose() {
    _activationTicket++;
    _pendingReadToEditTapGlobalPosition = null;
    _resetPointerAndPinchState(notifyPinchEnd: true);
    _numberedListTransactionSub?.cancel();
    _numberedListTransactionSub = null;
    _pendingPreTxStates.clear();
    _inFlightNormalizationTxs.clear();
    _invalidateRenderCaches();
    _readContentHeightNotifier.dispose();
    _disposeRecognizers();
    _releaseEditorFocusAndKeyboard(widget.editorState);
    _editorFocusScopeNode.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _externalLinkRecognizers.values) {
      recognizer.dispose();
    }
    _externalLinkRecognizers.clear();
  }

  void _releaseEditorFocusAndKeyboard(EditorState editorState) {
    if (!editorState.isDisposed) {
      final keyboardService = editorState.service.keyboardService;
      if (keyboardService != null) {
        try {
          keyboardService.closeKeyboard();
        } on UnimplementedError catch (_) {
          // Mobile-only on some desktop AppFlowy implementations.
        }
        keyboardService.disable();
      }
    }
    _editorFocusScopeNode.descendantsAreFocusable = false;
    _editorFocusScopeNode.canRequestFocus = false;
    _editorFocusScopeNode.unfocus();
  }

  void _focusEditorDescendant() {
    if (!mounted || !widget.editable) return;
    _focusDismissed = false;
    _editorFocusScopeNode.descendantsAreFocusable = true;
    _editorFocusScopeNode.canRequestFocus = true;
    final currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus != null &&
        _editorFocusScopeNode.descendants.contains(currentFocus)) {
      return;
    }
    final focusedChild = _editorFocusScopeNode.focusedChild;
    if (focusedChild != null && focusedChild.canRequestFocus) {
      focusedChild.requestFocus();
      return;
    }
    for (final child in _editorFocusScopeNode.descendants) {
      if (child is! FocusScopeNode && child.canRequestFocus) {
        child.requestFocus();
        return;
      }
    }
    _editorFocusScopeNode.requestFocus();
  }

  void _scheduleActivateEditorSession({
    Selection? preferredSelection,
    Offset? pendingGlobalTapPosition,
    bool preserveExistingSelection = true,
    bool forceKeyboardReopen = false,
  }) {
    final ticket = ++_activationTicket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ticket != _activationTicket ||
          !widget.editable ||
          widget.editorState.isDisposed) {
        return;
      }
      Selection? resolvedSelection = preferredSelection;
      if (resolvedSelection == null && pendingGlobalTapPosition != null) {
        final tappedPosition =
            widget.editorState.service.selectionService.getPositionInOffset(
                  pendingGlobalTapPosition,
                ) ??
                _resolveTablePositionAtGlobalOffset(pendingGlobalTapPosition);
        if (tappedPosition != null) {
          resolvedSelection = Selection.collapsed(tappedPosition);
        }
      }
      _activateEditorSessionNow(
        preferredSelection: resolvedSelection,
        preserveExistingSelection: preserveExistingSelection,
        forceKeyboardReopen: forceKeyboardReopen,
      );
    });
  }

  Node? _firstEditableDescendant(Node node) {
    if (node.delta != null) return node;
    for (final child in node.children) {
      final found = _firstEditableDescendant(child);
      if (found != null) return found;
    }
    return null;
  }

  Position? _resolveTablePositionAtGlobalOffset(Offset globalPosition) {
    for (final node in widget.editorState.document.root.children) {
      if (node.type != TableBlockKeys.type) continue;
      final position =
          DaywellTableBlockComponentBuilder.resolvePositionAtGlobalOffset(
        node,
        globalPosition,
      );
      if (position != null) return position;
    }
    return null;
  }

  Selection? _resolveVisibleOrStartSelection() {
    final Document doc = widget.editorState.document;
    final List<Node> rootChildren = doc.root.children;
    if (rootChildren.isEmpty) return null;

    final BuildContext? editorContext = _editorKey.currentContext;
    final RenderObject? editorRenderObj = editorContext?.findRenderObject();
    if (editorContext == null ||
        editorRenderObj is! RenderBox ||
        !editorRenderObj.hasSize) {
      return DaywellAppFlowyEditorCommands.buildStartSelection(doc) ??
          DaywellAppFlowyEditorCommands.buildEndSelection(doc);
    }

    final Offset editorOrigin = editorRenderObj.localToGlobal(Offset.zero);
    Rect visibleRect = editorOrigin & editorRenderObj.size;

    final ScrollableState? ancestorScrollable =
        Scrollable.maybeOf(editorContext);
    final RenderObject? scrollRenderObj =
        ancestorScrollable?.context.findRenderObject();
    if (scrollRenderObj is RenderBox && scrollRenderObj.hasSize) {
      final Offset scrollOrigin = scrollRenderObj.localToGlobal(Offset.zero);
      visibleRect = visibleRect.intersect(scrollOrigin & scrollRenderObj.size);
    } else {
      final Size mediaSize = MediaQuery.sizeOf(editorContext);
      visibleRect = visibleRect.intersect(Offset.zero & mediaSize);
    }

    if (!visibleRect.isEmpty && visibleRect.height > 8.0) {
      final Node firstNode = rootChildren.first;
      final Node lastNode = rootChildren.last;
      final RenderObject? firstRenderObj =
          firstNode.key.currentContext?.findRenderObject();
      final RenderObject? lastRenderObj =
          lastNode.key.currentContext?.findRenderObject();

      bool firstVisibleFromTop = false;
      if (firstRenderObj is RenderBox && firstRenderObj.hasSize) {
        final double firstTop = firstRenderObj.localToGlobal(Offset.zero).dy;
        firstVisibleFromTop = firstTop >= visibleRect.top - 8.0;
      }
      bool lastFitsInViewport = false;
      if (lastRenderObj is RenderBox && lastRenderObj.hasSize) {
        final double lastTop = lastRenderObj.localToGlobal(Offset.zero).dy;
        final double lastBottom = lastTop + lastRenderObj.size.height;
        lastFitsInViewport = lastBottom <= visibleRect.bottom + 8.0;
      }

      // Only place the cursor at the end of the document when we have verified
      // from live RenderBoxes that the entire document fits inside visibleRect.
      if (firstVisibleFromTop && lastFitsInViewport) {
        return DaywellAppFlowyEditorCommands.buildEndSelection(doc);
      }

      // Otherwise, pick the first mounted editable block overlapping the
      // visible viewport so entering Edit mode never jump-scrolls away.
      for (final node in rootChildren) {
        final RenderObject? nodeRenderObj =
            node.key.currentContext?.findRenderObject();
        if (nodeRenderObj is! RenderBox || !nodeRenderObj.hasSize) continue;
        final double nodeTop = nodeRenderObj.localToGlobal(Offset.zero).dy;
        final double nodeBottom = nodeTop + nodeRenderObj.size.height;
        if (nodeBottom > visibleRect.top + 4.0 &&
            nodeTop < visibleRect.bottom) {
          if (node.type == TableBlockKeys.type) {
            final Position? visibleCellPos =
                DaywellTableBlockComponentBuilder.resolveFirstVisiblePosition(
              node,
              visibleRect,
            );
            if (visibleCellPos != null) {
              return Selection.collapsed(visibleCellPos);
            }
          }
          final Node? editable = _firstEditableDescendant(node);
          if (editable != null) {
            return Selection.collapsed(
              Position(
                path: List<int>.from(editable.path),
                offset: 0,
              ),
            );
          }
        }
      }

      final double probeX =
          visibleRect.left + math.min(48.0, visibleRect.width * 0.5);
      final selectionService = widget.editorState.service.selectionService;
      for (final double inset in const <double>[20.0, 36.0, 56.0, 80.0]) {
        final double probeY = visibleRect.top + inset;
        if (probeY >= visibleRect.bottom) continue;
        final Position? topProbe = selectionService.getPositionInOffset(
          Offset(probeX, probeY),
        );
        if (topProbe != null) {
          return Selection.collapsed(topProbe);
        }
      }
    }

    return DaywellAppFlowyEditorCommands.buildStartSelection(doc) ??
        DaywellAppFlowyEditorCommands.buildEndSelection(doc);
  }

  void _activateEditorSessionNow({
    Selection? preferredSelection,
    bool preserveExistingSelection = true,
    bool forceKeyboardReopen = false,
  }) {
    if (!mounted || !widget.editable || widget.editorState.isDisposed) {
      return;
    }
    final Selection? existingSelection = widget.editorState.selection;
    final Selection? targetSelection = preferredSelection ??
        (preserveExistingSelection ? existingSelection : null) ??
        _resolveVisibleOrStartSelection();

    final keyboardService = widget.editorState.service.keyboardService;
    keyboardService?.enable();
    // Request editor focus directly so focus transfers atomically from sibling
    // inputs (such as the note title field) without dropping through null focus.
    _focusEditorDescendant();

    if (targetSelection != null && existingSelection != targetSelection) {
      unawaited(
        widget.editorState.updateSelectionWithReason(
          targetSelection,
          reason: SelectionUpdateReason.uiEvent,
        ),
      );
    }

    if (targetSelection != null &&
        keyboardService != null &&
        _isMobilePlatform) {
      try {
        keyboardService.enableKeyBoard(targetSelection);
      } on UnimplementedError catch (_) {
        // Ignore on platforms where mobile IME service is stubbed.
      }
      if (forceKeyboardReopen) {
        // Ensure hidden-but-still-attached Android IME connections reappear
        // when the user re-taps the same cursor offset after dismissing.
        unawaited(
          SystemChannels.textInput
              .invokeMethod<void>('TextInput.show')
              .catchError((Object _) {}),
        );
      }
    }
  }

  void _finishPinchGesture({bool notify = true}) {
    final wasPinching = _isPinching;
    _isPinching = false;
    _pinchExceededDeadzone = false;
    _pinchPointerA = null;
    _pinchPointerB = null;
    _pinchBaselineSpan = null;
    if (wasPinching && notify) {
      widget.onPinchEnd?.call();
    }
  }

  void _resetPointerAndPinchState({required bool notifyPinchEnd}) {
    _finishPinchGesture(notify: notifyPinchEnd);
    _activePointers.clear();
    _multiPointerGestureActive = false;
    _activePointerId = null;
    _pointerDownPosition = null;
    _pointerMovedBeyondSlop = false;
    _hadFocusAtGestureStart = false;
    _focusDismissedAtGestureStart = false;
    _selectionAtGestureStart = null;
  }

  void _tryStartPinchGesture() {
    if (_isPinching ||
        widget.onPinchUpdate == null ||
        _activePointers.length < 2) {
      return;
    }
    final keys = _activePointers.keys.toList(growable: false);
    final pointerA = keys[0];
    final pointerB = keys[1];
    final posA = _activePointers[pointerA];
    final posB = _activePointers[pointerB];
    if (posA == null || posB == null) return;
    final span = (posA - posB).distance;
    if (!span.isFinite || span < _minPinchBaselineSpan) return;
    _isPinching = true;
    _pinchExceededDeadzone = false;
    _pinchPointerA = pointerA;
    _pinchPointerB = pointerB;
    _pinchBaselineSpan = span;
    widget.onPinchStart?.call();
  }

  void _restoreGestureStartGuardState() {
    if (_focusDismissedAtGestureStart) {
      _focusDismissed = true;
      _releaseEditorFocusAndKeyboard(widget.editorState);
    } else if (!_hadFocusAtGestureStart) {
      _editorFocusScopeNode.unfocus();
    }
    if (widget.editable &&
        !widget.editorState.isDisposed &&
        widget.editorState.selection != _selectionAtGestureStart) {
      unawaited(
        widget.editorState.updateSelectionWithReason(
          _selectionAtGestureStart,
          reason: SelectionUpdateReason.uiEvent,
        ),
      );
    }
  }

  void _handleEditablePointerDown(PointerDownEvent event) {
    final isFirstPointer = _activePointers.isEmpty;
    if (isFirstPointer) {
      _multiPointerGestureActive = false;
      _hadFocusAtGestureStart = _editorFocusScopeNode.hasFocus;
      _focusDismissedAtGestureStart = _focusDismissed;
      _selectionAtGestureStart =
          widget.editorState.isDisposed ? null : widget.editorState.selection;
      if (widget.editable) {
        _activePointerId = event.pointer;
        _pointerDownPosition = event.position;
        _pointerMovedBeyondSlop = false;
        _handledBlankCanvasTap = false;
        _suppressNextPointerUpActivation = false;
      }
    }
    _activePointers[event.pointer] = event.position;

    if (_activePointers.length >= 2) {
      // Once a second pointer joins, suppress single-pointer tap/activation
      // behavior for the entire remaining gesture sequence so pinches never
      // activate the editor, reopen the keyboard, or move text selection.
      _multiPointerGestureActive = true;
      _suppressNextPointerUpActivation = true;
      _activePointerId = null;
      _pointerDownPosition = null;
      _pointerMovedBeyondSlop = true;
      _handledBlankCanvasTap = false;
      _activationTicket++;
      _restoreGestureStartGuardState();
      _tryStartPinchGesture();
    }
  }

  void _handleEditablePointerMove(PointerMoveEvent event) {
    if (_activePointers.containsKey(event.pointer)) {
      _activePointers[event.pointer] = event.position;
    }
    if (_multiPointerGestureActive) {
      if (!_isPinching) {
        _tryStartPinchGesture();
      }
      if (_isPinching &&
          (event.pointer == _pinchPointerA ||
              event.pointer == _pinchPointerB)) {
        final posA = _activePointers[_pinchPointerA];
        final posB = _activePointers[_pinchPointerB];
        final baseline = _pinchBaselineSpan;
        if (posA == null || posB == null || baseline == null || baseline <= 0) {
          return;
        }
        final currentSpan = (posA - posB).distance;
        if (!currentSpan.isFinite) return;
        final ratio = currentSpan / baseline;
        if (!_pinchExceededDeadzone) {
          if ((ratio - 1.0).abs() < _pinchActivationDeadzoneRatio) {
            return;
          }
          _pinchExceededDeadzone = true;
        }
        widget.onPinchUpdate?.call(ratio);
      }
      return;
    }
    if (!widget.editable ||
        _activePointerId != event.pointer ||
        _pointerDownPosition == null) {
      return;
    }
    if ((event.position - _pointerDownPosition!).distance > kTouchSlop) {
      _pointerMovedBeyondSlop = true;
    }
  }

  void _handleEditablePointerUp(PointerUpEvent event) {
    _activePointers.remove(event.pointer);
    if (_isPinching &&
        (event.pointer == _pinchPointerA ||
            event.pointer == _pinchPointerB ||
            _activePointers.length < 2)) {
      _finishPinchGesture();
    }
    if (_multiPointerGestureActive) {
      _restoreGestureStartGuardState();
      if (_activePointers.isEmpty) {
        _multiPointerGestureActive = false;
        _suppressNextPointerUpActivation = false;
        _handledBlankCanvasTap = false;
        _activePointerId = null;
        _pointerDownPosition = null;
        _pointerMovedBeyondSlop = false;
        _hadFocusAtGestureStart = false;
        _focusDismissedAtGestureStart = false;
        _selectionAtGestureStart = null;
      }
      return;
    }
    if (!widget.editable || _activePointerId != event.pointer) {
      return;
    }
    final movedBeyondSlop = _pointerMovedBeyondSlop ||
        (_pointerDownPosition != null &&
            (event.position - _pointerDownPosition!).distance > kTouchSlop);
    _activePointerId = null;
    _pointerDownPosition = null;
    _pointerMovedBeyondSlop = false;
    if (movedBeyondSlop || widget.editorState.isDisposed) {
      _suppressNextPointerUpActivation = false;
      _selectionAtGestureStart = null;
      return;
    }
    _selectionAtGestureStart = null;
    final ticket = ++_activationTicket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ticket != _activationTicket ||
          !widget.editable ||
          widget.editorState.isDisposed ||
          _multiPointerGestureActive ||
          _isPinching) {
        return;
      }
      if (_suppressNextPointerUpActivation) {
        _suppressNextPointerUpActivation = false;
        return;
      }
      if (_handledBlankCanvasTap) {
        _handledBlankCanvasTap = false;
        return;
      }
      final wasDismissed = _focusDismissed;
      _activateEditorSessionNow(
        preserveExistingSelection: true,
        forceKeyboardReopen: true,
      );
      if (wasDismissed && mounted) {
        setState(() {});
      }
      widget.onEditableSurfaceTapped?.call();
    });
  }

  void _handleEditablePointerCancel(PointerCancelEvent event) {
    _activePointers.remove(event.pointer);
    if (_isPinching &&
        (event.pointer == _pinchPointerA ||
            event.pointer == _pinchPointerB ||
            _activePointers.length < 2)) {
      _finishPinchGesture();
    }
    if (_multiPointerGestureActive) {
      _restoreGestureStartGuardState();
      if (_activePointers.isEmpty) {
        _resetPointerAndPinchState(notifyPinchEnd: false);
        _suppressNextPointerUpActivation = false;
        _handledBlankCanvasTap = false;
      }
      return;
    }
    if (_activePointerId != event.pointer) {
      return;
    }
    _activePointerId = null;
    _pointerDownPosition = null;
    _pointerMovedBeyondSlop = false;
    _handledBlankCanvasTap = false;
    _suppressNextPointerUpActivation = false;
    _selectionAtGestureStart = null;
  }

  void _handleEditableBlankCanvasTap(Offset globalPosition) {
    if (!mounted || !widget.editable || widget.editorState.isDisposed) {
      return;
    }
    if (_multiPointerGestureActive || _isPinching) {
      return;
    }
    if (_suppressNextPointerUpActivation) {
      _suppressNextPointerUpActivation = false;
      return;
    }
    _handledBlankCanvasTap = true;
    if (_focusDismissed) {
      _focusDismissed = false;
      _editorFocusScopeNode.descendantsAreFocusable = true;
      _editorFocusScopeNode.canRequestFocus = true;
      setState(() {});
    }
    final tappedPosition =
        widget.editorState.service.selectionService.getPositionInOffset(
              globalPosition,
            ) ??
            _resolveTablePositionAtGlobalOffset(globalPosition);
    final Selection? targetSelection = tappedPosition != null
        ? Selection.collapsed(tappedPosition)
        : (DaywellAppFlowyEditorCommands.buildEndSelection(
              widget.editorState.document,
            ) ??
            widget.editorState.selection);
    _activateEditorSessionNow(
      preferredSelection: targetSelection,
      preserveExistingSelection: false,
      forceKeyboardReopen: true,
    );
    widget.onEditableSurfaceTapped?.call();
  }

  void _handleTableCellTapClaimed() {
    if (!mounted || !widget.editable || widget.editorState.isDisposed) {
      return;
    }
    if (_multiPointerGestureActive || _isPinching) {
      return;
    }
    _handledBlankCanvasTap = true;
    _activationTicket++;
  }

  void _handleTableCellSelectionRequested(Selection selection) {
    if (!mounted || !widget.editable || widget.editorState.isDisposed) {
      return;
    }
    if (_multiPointerGestureActive || _isPinching) {
      return;
    }
    if (_suppressNextPointerUpActivation) {
      _suppressNextPointerUpActivation = false;
      return;
    }
    _handledBlankCanvasTap = true;
    _activationTicket++;
    if (_focusDismissed) {
      _focusDismissed = false;
      _editorFocusScopeNode.descendantsAreFocusable = true;
      _editorFocusScopeNode.canRequestFocus = true;
      setState(() {});
    }
    _activateEditorSessionNow(
      preferredSelection: selection,
      preserveExistingSelection: false,
      forceKeyboardReopen: true,
    );
    widget.onEditableSurfaceTapped?.call();
  }

  bool _openValidatedExternalUrl(String? rawUrl) {
    final verified = NoteDocumentCodec.sanitizeUrl(rawUrl);
    if (verified == null) {
      return false;
    }
    final callback = widget.onOpenExternalUrl;
    if (callback == null) {
      return false;
    }
    try {
      callback(verified);
      return true;
    } catch (_) {
      return false;
    }
  }

  KeyEventResult _handleOpenInlineLinkShortcut(EditorState editorState) {
    final selection = editorState.selection;
    if (selection == null || selection.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final nodes = editorState.getNodesInSelection(selection);
    final isHref = nodes.allSatisfyInSelection(selection, (Delta delta) {
      return delta.everyAttributes(
        (Attributes attributes) => attributes[BuiltInAttributeKey.href] != null,
      );
    });
    if (isHref) {
      final rawHref = editorState.getDeltaAttributeValueInSelection<dynamic>(
        BuiltInAttributeKey.href,
        selection,
      );
      if (rawHref is String) {
        _openValidatedExternalUrl(rawHref);
      }
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _handleOpenLinksShortcut(EditorState editorState) {
    final selection = editorState.selection;
    if (selection == null || selection.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final nodes = editorState.getNodesInSelection(selection);
    final links = <String>{};
    for (final node in nodes) {
      final delta = node.delta;
      if (delta == null) continue;
      for (final op in delta) {
        final raw = op.attributes?[BuiltInAttributeKey.href];
        if (raw is String) {
          links.add(raw);
        }
      }
    }
    for (final link in links) {
      _openValidatedExternalUrl(link);
    }
    return KeyEventResult.handled;
  }

  TapGestureRecognizer? _obtainExternalLinkRecognizer(String rawUrl) {
    if (widget.editable || widget.onOpenExternalUrl == null) {
      return null;
    }
    final safeUrl = NoteDocumentCodec.sanitizeUrl(rawUrl);
    if (safeUrl == null) {
      return null;
    }
    final existing = _externalLinkRecognizers[safeUrl];
    if (existing != null) {
      existing.onTap = () => _openValidatedExternalUrl(safeUrl);
      return existing;
    }
    final created = TapGestureRecognizer()
      ..onTap = () => _openValidatedExternalUrl(safeUrl);
    _externalLinkRecognizers[safeUrl] = created;
    return created;
  }

  bool _isDocumentEffectivelyEmpty(Document document) {
    final children = document.root.children;
    if (children.isEmpty) return true;
    for (final node in children) {
      if (node.type != ParagraphBlockKeys.type) {
        return false;
      }
      if ((node.delta?.toPlainText() ?? '').trim().isNotEmpty) {
        return false;
      }
      if (node.children.isNotEmpty) {
        return false;
      }
    }
    return true;
  }

  void _collectUnknownBlockTypes(
    List<Node> nodes,
    Set<String> knownTypes,
    Set<String> unknownTypes,
  ) {
    for (final node in nodes) {
      if (!knownTypes.contains(node.type)) {
        unknownTypes.add(node.type);
      }
      if (node.children.isNotEmpty) {
        _collectUnknownBlockTypes(node.children, knownTypes, unknownTypes);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = Localizations.of<AppFlowyEditorLocalizations>(
      context,
      AppFlowyEditorLocalizations,
    );
    if (existing != null) {
      return _buildLocalizedSurface(context);
    }
    final hostDirection = Directionality.maybeOf(context);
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
          final Widget surface = _buildLocalizedSurface(innerContext);
          if (hostDirection == null) {
            return surface;
          }
          return Directionality(
            textDirection: hostDirection,
            child: surface,
          );
        },
      ),
    );
  }

  Widget _buildLocalizedSurface(BuildContext context) {
    final resolvedPadding = widget.padding ??
        const EdgeInsets.symmetric(
          horizontal:
              SharedDesignTokens.spacingMd + SharedDesignTokens.spacingXs,
          vertical: SharedDesignTokens.spacingSm,
        );

    if (!widget.editable &&
        _isDocumentEffectivelyEmpty(widget.editorState.document)) {
      final semantic = context.daywellColors;
      final emptyCanvas = Padding(
        padding: resolvedPadding,
        child: Padding(
          padding: const EdgeInsets.only(
            top: SharedDesignTokens.spacingSm,
            bottom: SharedDesignTokens.spacingXl,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Text(
              widget.emptyReadMessage,
              style: DaywellTypography.fromToken(
                SharedDesignTokens.typeBody,
                color: semantic.textMuted,
              ).copyWith(fontStyle: FontStyle.italic),
            ),
          ),
        ),
      );
      final Widget tappableEmptyCanvas = widget.onTapBodyToEdit != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTapBodyToEdit,
              child: emptyCanvas,
            )
          : emptyCanvas;
      return FocusScope(
        node: _editorFocusScopeNode,
        canRequestFocus: false,
        descendantsAreFocusable: false,
        child: tappableEmptyCanvas,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final hasTodoHandler = widget.onToggleTodoNode != null;

    final baseKnownTypes = <String>{
      ...standardBlockComponentBuilderMap.keys,
      HeadingBlockKeys.type,
      DividerBlockKeys.type,
      QuoteBlockKeys.type,
      TodoListBlockKeys.type,
      TableBlockKeys.type,
      DaywellAppFlowyMarkdownCodec.codeBlockType,
    }..remove(ImageBlockKeys.type);
    final unknownTypes = <String>{};
    _collectUnknownBlockTypes(
      widget.editorState.document.root.children,
      baseKnownTypes,
      unknownTypes,
    );
    final sortedUnknownKey =
        unknownTypes.isEmpty ? '' : (unknownTypes.toList()..sort()).join(',');

    final textScaler = MediaQuery.textScalerOf(context);
    final buildersSignature = Object.hash(
      theme.brightness,
      colorScheme.primary,
      semantic.textPrimary,
      semantic.textSecondary,
      semantic.textMuted,
      semantic.surfaceSubtle,
      semantic.divider,
      semantic.warning,
      semantic.warningContainer,
      semantic.onWarningContainer,
      widget.editable,
      widget.placeholderText,
      hasTodoHandler,
      sortedUnknownKey,
      textScaler,
    );
    Map<String, BlockComponentBuilder> builders;
    if (_cachedBlockBuilders != null &&
        _cachedBuildersSignature == buildersSignature) {
      builders = _cachedBlockBuilders!;
    } else {
      builders = DaywellAppFlowyTheme.buildBlockComponentBuilders(
        context,
        onToggleTodo: hasTodoHandler ? _handleToggleTodoFromBuilder : null,
        readEditorState: () => widget.editorState,
        isEditable: () => widget.editable,
        onSelectTableCell: _handleTableCellSelectionRequested,
        onTableCellTapClaimed: _handleTableCellTapClaimed,
      );
      builders[ParagraphBlockKeys.type] =
          DaywellAppFlowyTheme.buildParagraphBlockBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: SharedDesignTokens.spacingXs,
          ),
          placeholderText: (Node node) {
            if (widget.editable &&
                node.path.length == 1 &&
                node.path.first == 0) {
              return widget.placeholderText;
            }
            return '';
          },
        ),
      );
      if (unknownTypes.isNotEmpty) {
        final unsupportedBuilder =
            DaywellAppFlowyTheme.buildUnsupportedBlockBuilder(context);
        for (final type in unknownTypes) {
          builders[type] = unsupportedBuilder;
        }
      }
      builders[PageBlockKeys.type] = _DaywellAdaptivePageBlockComponentBuilder(
        readEditorState: () => widget.editorState,
        isEditable: () => widget.editable,
        isUnboundedHeightHost: () => _readModeHasUnboundedHeight,
        readMeasurementEpoch: () => _readMeasurementEpoch,
        onReadContentHeightChanged: _handleReadContentHeightChanged,
      );
      _cachedBlockBuilders = builders;
      _cachedBuildersSignature = buildersSignature;
    }

    final horizontalEditorPadding = EdgeInsets.only(
      left: resolvedPadding.left,
      right: resolvedPadding.right,
    );
    final verticalOuterPadding = EdgeInsets.only(
      top: resolvedPadding.top,
      bottom: resolvedPadding.bottom,
    );
    final styleSignature = Object.hash(
      theme.brightness,
      colorScheme.primary,
      semantic.textPrimary,
      semantic.textMuted,
      semantic.surfaceSubtle,
      horizontalEditorPadding,
      textScaler,
    );
    final EditorStyle editorStyle;
    if (_cachedEditorStyle != null && _cachedStyleSignature == styleSignature) {
      editorStyle = _cachedEditorStyle!;
    } else {
      editorStyle = DaywellAppFlowyTheme.buildEditorStyle(
        context,
        padding: horizontalEditorPadding,
        textSpanDecorator: _decorateTextSpan,
      );
      _cachedEditorStyle = editorStyle;
      _cachedStyleSignature = styleSignature;
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final mediaSize = MediaQuery.sizeOf(context);
        final double resolvedWidth = constraints.constrainWidth(
          constraints.hasBoundedWidth
              ? constraints.maxWidth
              : (mediaSize.width.isFinite && mediaSize.width > 0
                  ? mediaSize.width
                  : 360.0),
        );
        final double? preferredHeight = widget.viewportHeight;
        final double resolvedHeight;
        if (preferredHeight != null &&
            preferredHeight.isFinite &&
            preferredHeight > 0) {
          resolvedHeight = constraints.constrainHeight(preferredHeight);
        } else if (constraints.hasBoundedHeight) {
          resolvedHeight = constraints.maxHeight;
        } else {
          resolvedHeight = constraints.constrainHeight(
            (mediaSize.height * 0.65).clamp(240.0, 960.0),
          );
        }

        // AppFlowy Editor 6.2.0 unconditionally wraps its tree in an Overlay
        // whose _RenderTheatre asserts `constraints.biggest.isFinite` even in
        // non-editable shrinkWrap Read mode. When hosted inside an unbounded
        // vertical scroll view (such as NotesView's outer SingleChildScrollView),
        // Read mode must still pass a finite height to AppFlowyEditor while
        // expanding dynamically to the measured document height and disabling
        // inner scroll capture so the outer SingleChildScrollView owns scrolling.
        final bool unboundedReadHost =
            !widget.editable && !constraints.hasBoundedHeight;
        _readModeHasUnboundedHeight = unboundedReadHost;

        final bool shouldAutoFocusOnMount = widget.editable && widget.autoFocus;
        final Selection? mountFocusedSelection =
            shouldAutoFocusOnMount ? widget.editorState.selection : null;

        Widget rawEditor = AppFlowyEditor(
          key: _editorKey,
          editorState: widget.editorState,
          editorScrollController: _editorScrollController,
          editorStyle: editorStyle,
          blockComponentBuilders: builders,
          characterShortcutEvents: widget.editable
              ? _editableCharacterShortcutEvents
              : const <CharacterShortcutEvent>[],
          commandShortcutEvents: widget.editable
              ? _instanceCommandShortcutEvents
              : const <CommandShortcutEvent>[],
          shrinkWrap: !widget.editable,
          disableScrollService: !widget.editable,
          disableKeyboardService: !widget.editable,
          disableSelectionService: !widget.editable,
          disableAutoScroll: !widget.editable,
          autoFocus: shouldAutoFocusOnMount,
          focusedSelection: mountFocusedSelection,
          editable: widget.editable,
        );

        // AppFlowy Editor 6.2.0 does not mount a native selection toolbar in
        // mobile Edit mode. Wrap only editable mobile sessions in the opt-in
        // MobileFloatingToolbar, keyed by (editorState, scrollController) so
        // switching notes disposes and recreates state cleanly (avoiding the
        // upstream didUpdateWidget listener leak on oldEditorState).
        if (widget.editable && _isMobilePlatform) {
          rawEditor = MobileFloatingToolbar(
            key: ValueKey<(EditorState, EditorScrollController)>(
              (widget.editorState, _editorScrollController),
            ),
            editorState: widget.editorState,
            editorScrollController: _editorScrollController,
            floatingToolbarHeight: DaywellMobileClipboardToolbar.toolbarHeight,
            toolbarBuilder: (
              BuildContext overlayContext,
              Offset anchor,
              VoidCallback closeToolbar,
            ) {
              return DaywellMobileClipboardToolbar(
                editorState: widget.editorState,
                anchor: anchor,
                onClose: closeToolbar,
              );
            },
            child: rawEditor,
          );
        }

        final Widget paddedEditor = Padding(
          padding: verticalOuterPadding,
          child: rawEditor,
        );

        final Widget constrainedEditor = unboundedReadHost
            ? ValueListenableBuilder<double?>(
                valueListenable: _readContentHeightNotifier,
                child: paddedEditor,
                builder: (
                  BuildContext context,
                  double? measuredContentHeight,
                  Widget? child,
                ) {
                  final double contentTotalHeight = measuredContentHeight !=
                              null &&
                          measuredContentHeight.isFinite
                      ? measuredContentHeight + verticalOuterPadding.vertical
                      : resolvedHeight;
                  final double targetReadHeight = constraints.constrainHeight(
                    math.max(resolvedHeight, contentTotalHeight),
                  );
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: resolvedWidth,
                      maxWidth: resolvedWidth,
                      minHeight: targetReadHeight,
                      maxHeight: targetReadHeight,
                    ),
                    child: child,
                  );
                },
              )
            : ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: resolvedWidth,
                  maxWidth: resolvedWidth,
                  minHeight: resolvedHeight,
                  maxHeight:
                      widget.editable ? resolvedHeight : constraints.maxHeight,
                ),
                child: paddedEditor,
              );

        Widget editorWidget = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _handleEditablePointerDown,
          onPointerMove: _handleEditablePointerMove,
          onPointerUp: _handleEditablePointerUp,
          onPointerCancel: _handleEditablePointerCancel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.editable
                ? (TapUpDetails details) =>
                    _handleEditableBlankCanvasTap(details.globalPosition)
                : (widget.onTapBodyToEdit != null
                    ? (TapUpDetails details) {
                        if (_multiPointerGestureActive || _isPinching) {
                          return;
                        }
                        _pendingReadToEditTapGlobalPosition =
                            details.globalPosition;
                        widget.onTapBodyToEdit!();
                      }
                    : null),
            child: constrainedEditor,
          ),
        );

        if (!widget.editable) {
          editorWidget = SelectionArea(child: editorWidget);
        }

        final bool allowEditorFocus = widget.editable && !_focusDismissed;
        return FocusScope(
          node: _editorFocusScopeNode,
          canRequestFocus: allowEditorFocus,
          descendantsAreFocusable: allowEditorFocus,
          onFocusChange: (bool hasFocus) {
            if (hasFocus &&
                allowEditorFocus &&
                !widget.editorState.isDisposed) {
              widget.editorState.service.keyboardService?.enable();
            }
          },
          child: editorWidget,
        );
      },
    );
  }

  InlineSpan _decorateTextSpan(
    BuildContext context,
    Node node,
    int index,
    TextInsert text,
    TextSpan before,
    TextSpan after,
  ) {
    if (node.type == DaywellAppFlowyMarkdownCodec.codeBlockType) {
      final editorStyle = _cachedEditorStyle ?? widget.editorState.editorStyle;
      final codeStyle = editorStyle.textStyleConfiguration.code;
      final resolvedCodeStyle = TextStyle(
        color: codeStyle.color,
        fontSize: codeStyle.fontSize,
        fontWeight: codeStyle.fontWeight,
        fontFamily: codeStyle.fontFamily,
        fontFamilyFallback: codeStyle.fontFamilyFallback,
        letterSpacing: codeStyle.letterSpacing,
        fontFeatures: codeStyle.fontFeatures,
        height: codeStyle.height,
      );
      final mergedStyle = after.style == null
          ? resolvedCodeStyle
          : after.style!.merge(resolvedCodeStyle);
      return TextSpan(
        text: after.text,
        children: after.children,
        style: mergedStyle,
      );
    }
    if (text.attributes?[BuiltInAttributeKey.code] == true) {
      if (after.recognizer != null) {
        return TextSpan(
          text: after.text,
          children: after.children,
          style: after.style,
        );
      }
      return after;
    }

    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final baseStyle = after.style ??
        DaywellTypography.fromToken(
          SharedDesignTokens.typeBody,
          color: semantic.textPrimary,
        );

    final rawHref = text.attributes?[BuiltInAttributeKey.href];
    final rawInternalAttr =
        text.attributes?[DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey];
    if (rawHref != null) {
      final safeHref = NoteDocumentCodec.sanitizeUrl(rawHref.toString());
      if (safeHref == null) {
        if (rawInternalAttr is! String || rawInternalAttr.trim().isEmpty) {
          return TextSpan(
            text: after.text ?? text.text,
            style: baseStyle.copyWith(
              color: semantic.textPrimary,
              decoration: TextDecoration.none,
            ),
          );
        }
      } else {
        final isStruck =
            text.attributes?[BuiltInAttributeKey.strikethrough] == true;
        final linkStyle = baseStyle.copyWith(
          color: colorScheme.primary,
          decoration: isStruck
              ? TextDecoration.combine(
                  const <TextDecoration>[
                    TextDecoration.underline,
                    TextDecoration.lineThrough,
                  ],
                )
              : TextDecoration.underline,
          decorationColor: colorScheme.primary,
        );
        return TextSpan(
          text: after.text ?? text.text,
          style: linkStyle,
          recognizer: _obtainExternalLinkRecognizer(safeHref),
        );
      }
    }

    if (rawInternalAttr is String && rawInternalAttr.trim().isNotEmpty) {
      final targetTitle = rawInternalAttr.trim();
      if (!widget.editable) {
        return TextSpan(
          children: <InlineSpan>[
            _buildReadModeInternalLinkSpan(
              context,
              targetTitle: targetTitle,
              baseStyle: baseStyle,
            ),
          ],
        );
      }
      return TextSpan(
        text: text.text,
        style: baseStyle.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.underline,
          decorationColor: colorScheme.primary,
        ),
      );
    }

    final rawText = text.text;
    if (rawText.contains('[[')) {
      final matches =
          DaywellAppFlowyEditorCommands.wikiLinkPattern.allMatches(rawText);
      if (matches.isNotEmpty) {
        final spans = <InlineSpan>[];
        var cursor = 0;
        for (final match in matches) {
          if (match.start > cursor) {
            spans.add(
              TextSpan(
                text: rawText.substring(cursor, match.start),
                style: baseStyle,
              ),
            );
          }
          final innerTitle = (match.group(1) ?? '').trim();
          if (innerTitle.isEmpty) {
            spans.add(
              TextSpan(
                text: rawText.substring(match.start, match.end),
                style: baseStyle,
              ),
            );
          } else if (!widget.editable) {
            spans.add(
              _buildReadModeInternalLinkSpan(
                context,
                targetTitle: innerTitle,
                baseStyle: baseStyle,
              ),
            );
          } else {
            spans.add(
              TextSpan(
                text: rawText.substring(match.start, match.end),
                style: baseStyle.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: colorScheme.primary,
                ),
              ),
            );
          }
          cursor = match.end;
        }
        if (cursor < rawText.length) {
          spans.add(
            TextSpan(
              text: rawText.substring(cursor),
              style: baseStyle,
            ),
          );
        }
        return TextSpan(children: spans);
      }
    }

    return after;
  }

  InlineSpan _buildReadModeInternalLinkSpan(
    BuildContext context, {
    required String targetTitle,
    required TextStyle baseStyle,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final availableWidth = MediaQuery.sizeOf(context).width;
    final maxInlineChipWidth = (availableWidth - 80)
        .clamp(140.0, SharedDesignTokens.breakpointMaxContentWidth)
        .toDouble();

    final resolution = NoteLinksDomain.resolveInternalLink(
      targetTitle,
      widget.notes ?? const <NoteEntity>[],
    );

    if (resolution.status == NoteInternalLinkResolutionStatus.resolved &&
        resolution.note != null) {
      final targetNote = resolution.note!;
      final chip = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxInlineChipWidth),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            onTap: widget.onOpenInternalNote != null
                ? () => widget.onOpenInternalNote!(targetNote)
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                border: Border.all(
                  color: colorScheme.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.description_outlined,
                    size: 13,
                    color: colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      targetTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: baseStyle.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      return WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: widget.onOpenInternalNote != null
              ? Semantics(
                  button: true,
                  label: 'Open note: ${targetNote.displayTitle}',
                  child: Tooltip(
                    message: 'Open "${targetNote.displayTitle}"',
                    child: chip,
                  ),
                )
              : chip,
        ),
      );
    }

    if (resolution.status == NoteInternalLinkResolutionStatus.ambiguous) {
      final count = resolution.matches.length;
      final VoidCallback? onTapAmbiguous =
          widget.onOpenAmbiguousInternalLink != null
              ? () => widget.onOpenAmbiguousInternalLink!(
                    targetTitle,
                    resolution.matches,
                  )
              : null;
      final chip = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxInlineChipWidth),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            onTap: onTapAmbiguous,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: semantic.warningContainer,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                border: Border.all(
                  color: semantic.warning.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 13,
                    color: semantic.onWarningContainer,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '$targetTitle ($count)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: baseStyle.copyWith(
                        color: semantic.onWarningContainer,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dotted,
                        decorationColor: semantic.onWarningContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      return WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: widget.onOpenAmbiguousInternalLink != null
              ? Semantics(
                  button: true,
                  label:
                      'Multiple notes match "$targetTitle" ($count matches). Choose a note.',
                  child: Tooltip(
                    message:
                        'Multiple notes match "$targetTitle". Tap to choose.',
                    child: chip,
                  ),
                )
              : chip,
        ),
      );
    }

    final nonActiveMatches = NoteLinksDomain.findNonActiveInternalLinkMatches(
      targetTitle,
      widget.notes ?? const <NoteEntity>[],
    );
    final bool isArchivedTarget = nonActiveMatches.hasArchived;
    final bool isTrashedTarget =
        !isArchivedTarget && nonActiveMatches.hasTrashed;
    final IconData nonActiveIcon = isArchivedTarget
        ? Icons.inventory_2_outlined
        : isTrashedTarget
            ? Icons.delete_outline_rounded
            : Icons.link_off_rounded;
    final String nonActiveTooltip = isArchivedTarget
        ? 'Archived note: $targetTitle'
        : isTrashedTarget
            ? 'Trashed note: $targetTitle'
            : 'Note not found: $targetTitle';

    final missingChip = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxInlineChipWidth),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          onTap: widget.onMissingInternalLink != null
              ? () => widget.onMissingInternalLink!(targetTitle)
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: isArchivedTarget
                  ? semantic.warningContainer.withValues(alpha: 0.45)
                  : semantic.surfaceSubtle,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              border: Border.all(
                color: isArchivedTarget
                    ? semantic.warning.withValues(alpha: 0.45)
                    : semantic.border,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  nonActiveIcon,
                  size: 13,
                  color: isArchivedTarget
                      ? semantic.onWarningContainer
                      : semantic.textMuted,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    targetTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: baseStyle.copyWith(
                      color: isArchivedTarget
                          ? semantic.onWarningContainer
                          : semantic.textMuted,
                      decoration: TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dashed,
                      decorationColor: isArchivedTarget
                          ? semantic.onWarningContainer
                          : semantic.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Semantics(
          button: widget.onMissingInternalLink != null,
          label: nonActiveTooltip,
          child: Tooltip(
            message: nonActiveTooltip,
            child: missingChip,
          ),
        ),
      ),
    );
  }
}

class _DaywellAdaptivePageBlockComponentBuilder extends BlockComponentBuilder {
  final EditorState Function() readEditorState;
  final bool Function() isEditable;
  final bool Function() isUnboundedHeightHost;
  final int Function() readMeasurementEpoch;
  final void Function(int epoch, double measuredHeight)
      onReadContentHeightChanged;

  _DaywellAdaptivePageBlockComponentBuilder({
    required this.readEditorState,
    required this.isEditable,
    required this.isUnboundedHeightHost,
    required this.readMeasurementEpoch,
    required this.onReadContentHeightChanged,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    return _DaywellAdaptivePageBlockComponentWidget(
      key: blockComponentContext.node.key,
      node: blockComponentContext.node,
      header: blockComponentContext.header,
      footer: blockComponentContext.footer,
      wrapper: blockComponentContext.wrapper,
      readEditorState: readEditorState,
      isEditable: isEditable,
      isUnboundedHeightHost: isUnboundedHeightHost,
      readMeasurementEpoch: readMeasurementEpoch,
      onReadContentHeightChanged: onReadContentHeightChanged,
    );
  }
}

class _DaywellAdaptivePageBlockComponentWidget
    extends BlockComponentStatelessWidget {
  final Widget? header;
  final Widget? footer;
  final BlockComponentWrapper? wrapper;
  final EditorState Function() readEditorState;
  final bool Function() isEditable;
  final bool Function() isUnboundedHeightHost;
  final int Function() readMeasurementEpoch;
  final void Function(int epoch, double measuredHeight)
      onReadContentHeightChanged;

  const _DaywellAdaptivePageBlockComponentWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    this.header,
    this.footer,
    this.wrapper,
    required this.readEditorState,
    required this.isEditable,
    required this.isUnboundedHeightHost,
    required this.readMeasurementEpoch,
    required this.onReadContentHeightChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (isEditable()) {
      return PageBlockComponent(
        node: node,
        header: header,
        footer: footer,
        wrapper: wrapper,
      );
    }

    final EditorState editorState = readEditorState();
    final List<Node> items = node.children;
    final bool unboundedHost = isUnboundedHeightHost();
    final int measurementEpoch = readMeasurementEpoch();

    Widget contentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (header != null) header!,
        ...items.map((Node childNode) {
          Widget child = editorState.renderer.build(context, childNode);
          if (wrapper != null) {
            child = wrapper!(context, node: childNode, child: child);
          }
          return Container(
            constraints: BoxConstraints(
              maxWidth: editorState.editorStyle.maxWidth ?? double.infinity,
            ),
            padding: editorState.editorStyle.padding,
            child: child,
          );
        }),
        if (footer != null) footer!,
      ],
    );

    if (unboundedHost) {
      contentColumn = _DaywellReadContentSizeObserver(
        epoch: measurementEpoch,
        onHeightChanged: onReadContentHeightChanged,
        child: contentColumn,
      );
    }

    return SingleChildScrollView(
      primary: false,
      physics: unboundedHost ? const NeverScrollableScrollPhysics() : null,
      child: Builder(
        builder: (BuildContext scrollContext) {
          final ScrollableState? scroller = Scrollable.maybeOf(scrollContext);
          if (scroller != null) {
            editorState.updateAutoScroller(scroller);
          }
          return contentColumn;
        },
      ),
    );
  }
}

class _DaywellReadContentSizeObserver extends SingleChildRenderObjectWidget {
  final int epoch;
  final void Function(int epoch, double measuredHeight) onHeightChanged;

  const _DaywellReadContentSizeObserver({
    required this.epoch,
    required this.onHeightChanged,
    required super.child,
  });

  @override
  _RenderDaywellReadContentSizeObserver createRenderObject(
    BuildContext context,
  ) {
    return _RenderDaywellReadContentSizeObserver(
      epoch: epoch,
      onHeightChanged: onHeightChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderDaywellReadContentSizeObserver renderObject,
  ) {
    renderObject
      ..onHeightChanged = onHeightChanged
      ..epoch = epoch;
  }
}

class _RenderDaywellReadContentSizeObserver extends RenderProxyBox {
  int _epoch;
  void Function(int epoch, double measuredHeight) _onHeightChanged;
  double? _lastReportedHeight;
  int? _lastNotifiedEpoch;

  _RenderDaywellReadContentSizeObserver({
    required int epoch,
    required void Function(int epoch, double measuredHeight) onHeightChanged,
  })  : _epoch = epoch,
        _onHeightChanged = onHeightChanged;

  set epoch(int value) {
    if (_epoch == value) return;
    _epoch = value;
    _lastReportedHeight = null;
    markNeedsLayout();
  }

  set onHeightChanged(
    void Function(int epoch, double measuredHeight) value,
  ) {
    _onHeightChanged = value;
  }

  @override
  void performLayout() {
    super.performLayout();
    final RenderBox? childBox = child;
    if (childBox == null || !childBox.hasSize) return;
    final double measuredHeight = childBox.size.height;
    if (!measuredHeight.isFinite || measuredHeight < 0) return;
    if (_lastNotifiedEpoch == _epoch &&
        _lastReportedHeight != null &&
        (_lastReportedHeight! - measuredHeight).abs() < 0.5) {
      return;
    }
    _lastNotifiedEpoch = _epoch;
    _lastReportedHeight = measuredHeight;
    final int scheduledEpoch = _epoch;
    final void Function(int epoch, double measuredHeight) callback =
        _onHeightChanged;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      callback(scheduledEpoch, measuredHeight);
    });
  }
}
