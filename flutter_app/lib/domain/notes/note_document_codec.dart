import 'dart:convert';

import 'package:markdown/markdown.dart' as md;

import 'note_links.dart';

/// Classification of raw persisted or imported note content inspected by
/// [NoteDocumentCodec.inspectContent].
enum NoteDocumentFormatKind {
  blank,
  canonicalJson,
  canonicalJsonWithUnsupportedContent,
  malformedDocumentJson,
  legacyMarkdown,
}

/// Ordered checklist item state extracted from a canonical AppFlowy document
/// (or legacy Markdown fallback).
class NoteChecklistItemState {
  final int index;
  final bool checked;
  final String text;
  final int indentLevel;

  const NoteChecklistItemState({
    required this.index,
    required this.checked,
    required this.text,
    this.indentLevel = 0,
  });
}

/// Summary of checklist state across a note document.
class NoteChecklistSummary {
  final List<NoteChecklistItemState> items;

  const NoteChecklistSummary({
    this.items = const <NoteChecklistItemState>[],
  });

  int get totalCount => items.length;
  int get checkedCount => items.where((item) => item.checked).length;
  int get uncheckedCount => items.where((item) => !item.checked).length;
  bool get hasChecklists => items.isNotEmpty;
}

/// Selection/cursor status for an active checklist block inside the editor.
class NoteChecklistLineStatus {
  final int lineIndex;
  final bool checked;

  const NoteChecklistLineStatus({
    required this.lineIndex,
    required this.checked,
  });
}

/// Pure-Dart structural and capability inspection report for Note content.
class NoteDocumentInspection {
  final NoteDocumentFormatKind format;
  final List<String> unsupportedNodeTypes;
  final List<String> unsupportedAttributes;
  final List<String> unsupportedMarkdownConstructs;
  final List<String> issues;
  final bool hasRecoveredMalformedPayload;

  NoteDocumentInspection({
    required this.format,
    List<String> unsupportedNodeTypes = const <String>[],
    List<String> unsupportedAttributes = const <String>[],
    List<String> unsupportedMarkdownConstructs = const <String>[],
    List<String> issues = const <String>[],
    this.hasRecoveredMalformedPayload = false,
  })  : unsupportedNodeTypes = List<String>.unmodifiable(unsupportedNodeTypes),
        unsupportedAttributes =
            List<String>.unmodifiable(unsupportedAttributes),
        unsupportedMarkdownConstructs =
            List<String>.unmodifiable(unsupportedMarkdownConstructs),
        issues = List<String>.unmodifiable(issues);

  bool get isCanonicalJson =>
      format == NoteDocumentFormatKind.canonicalJson ||
      format == NoteDocumentFormatKind.canonicalJsonWithUnsupportedContent;

  bool get isMalformed =>
      format == NoteDocumentFormatKind.malformedDocumentJson;

  bool get hasUnsupportedContent =>
      unsupportedNodeTypes.isNotEmpty ||
      unsupportedAttributes.isNotEmpty ||
      unsupportedMarkdownConstructs.isNotEmpty ||
      hasRecoveredMalformedPayload;
}

/// Canonical AppFlowy Document JSON codec and pure-Dart inspection engine for
/// Daywell Notes (Stage N6.1+).
///
/// Strict domain-layer isolation: depends ONLY on `dart:convert`,
/// `package:markdown`, and pure-Dart sibling `note_links.dart` — zero
/// Flutter, Drift SQLite, or `appflowy_editor` imports.
///
/// Canonical persisted Notes body schema (SQLite v15+, compatible with
/// `appflowy_editor ^6.2.0` `Document.fromJson` / `Document.toJson`):
/// ```json
/// {
///   "document": {
///     "type": "page",
///     "children": [
///       {
///         "type": "paragraph",
///         "data": { "delta": [] }
///       }
///     ]
///   }
/// }
/// ```
class NoteDocumentCodec {
  const NoteDocumentCodec._();

  static const String rootDocumentKey = 'document';
  static const String pageNodeType = 'page';
  static const String paragraphType = 'paragraph';
  static const String headingType = 'heading';
  static const String bulletedListType = 'bulleted_list';
  static const String numberedListType = 'numbered_list';
  static const String todoListType = 'todo_list';
  static const String quoteType = 'quote';
  static const String dividerType = 'divider';
  static const String codeBlockType = 'code';
  static const String tableType = 'table';
  static const String tableCellType = 'table/cell';
  static const String malformedRecoveryBlockType = 'daywell_malformed_recovery';

  static const String malformedRecoveryPayloadKey = 'rawPayload';
  static const String internalLinkAttributeKey = 'daywell_internal_link';

  static const String tableColWidthsKey = 'daywell_col_widths';

  static const double defaultTableColWidth = 120.0;
  static const double minTableColWidth = 72.0;
  static const double maxTableColWidth = 600.0;
  static const double defaultTableRowHeight = 44.0;

  /// Normalizes persisted `table.data['daywell_col_widths']` into a list of
  /// exactly [colsLen] finite widths clamped to
  /// `[minTableColWidth, maxTableColWidth]`. Missing or malformed entries fall
  /// back to [defaultTableColWidth].
  static List<double> normalizeTableColumnWidths(
    dynamic rawWidths, {
    required int colsLen,
  }) {
    if (colsLen <= 0) return const <double>[];
    final result = List<double>.filled(colsLen, defaultTableColWidth);
    if (rawWidths is List) {
      final limit = rawWidths.length < colsLen ? rawWidths.length : colsLen;
      for (var i = 0; i < limit; i++) {
        final entry = rawWidths[i];
        if (entry is num) {
          final value = entry.toDouble();
          if (value.isFinite) {
            result[i] = value.clamp(minTableColWidth, maxTableColWidth);
          }
        }
      }
    }
    return result;
  }

  /// Computes updated column widths when dragging boundary [boundaryIndex] by
  /// [delta] logical pixels.
  ///
  /// - For internal boundaries (`0 <= boundaryIndex < colsLen - 1`), column
  ///   [boundaryIndex] and column `boundaryIndex + 1` trade width so their sum
  ///   and total table width remain unchanged while respecting
  ///   `[minTableColWidth, maxTableColWidth]`.
  /// - For the trailing boundary (`boundaryIndex == colsLen - 1`), the last
  ///   column adjusts independently within `[minTableColWidth, maxTableColWidth]`.
  static List<double> resizeTableColumnsForBoundary(
    List<double> currentWidths, {
    required int boundaryIndex,
    required double delta,
  }) {
    if (currentWidths.isEmpty ||
        boundaryIndex < 0 ||
        boundaryIndex >= currentWidths.length ||
        !delta.isFinite) {
      return List<double>.from(currentWidths);
    }

    final next = normalizeTableColumnWidths(
      currentWidths,
      colsLen: currentWidths.length,
    );

    if (boundaryIndex == next.length - 1) {
      next[boundaryIndex] = (next[boundaryIndex] + delta).clamp(
        minTableColWidth,
        maxTableColWidth,
      );
      return next;
    }

    final left = next[boundaryIndex];
    final right = next[boundaryIndex + 1];
    final lowerBoundA = minTableColWidth - left;
    final lowerBoundB = right - maxTableColWidth;
    final minDelta = lowerBoundA > lowerBoundB ? lowerBoundA : lowerBoundB;
    final upperBoundA = maxTableColWidth - left;
    final upperBoundB = right - minTableColWidth;
    final maxDelta = upperBoundA < upperBoundB ? upperBoundA : upperBoundB;
    final appliedDelta =
        minDelta <= maxDelta ? delta.clamp(minDelta, maxDelta) : 0.0;

    next[boundaryIndex] = (left + appliedDelta).clamp(
      minTableColWidth,
      maxTableColWidth,
    );
    next[boundaryIndex + 1] = (right - appliedDelta).clamp(
      minTableColWidth,
      maxTableColWidth,
    );
    return next;
  }

  /// Inserts [defaultTableColWidth] at [insertIndex] into normalized widths.
  static List<double> insertTableColumnWidth(
    dynamic rawWidths, {
    required int currentColsLen,
    required int insertIndex,
  }) {
    final normalized = normalizeTableColumnWidths(
      rawWidths,
      colsLen: currentColsLen,
    );
    final safeIdx = insertIndex.clamp(0, normalized.length);
    return List<double>.from(normalized)..insert(safeIdx, defaultTableColWidth);
  }

  /// Removes the entry at [removeIndex] from normalized widths.
  static List<double> removeTableColumnWidth(
    dynamic rawWidths, {
    required int currentColsLen,
    required int removeIndex,
  }) {
    final normalized = normalizeTableColumnWidths(
      rawWidths,
      colsLen: currentColsLen,
    );
    if (removeIndex < 0 || removeIndex >= normalized.length) {
      return normalized;
    }
    return List<double>.from(normalized)..removeAt(removeIndex);
  }

  static final RegExp _fenceOpenRe = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final RegExp _clampH4H6Re = RegExp(r'^( {0,3})#{4,6}([ \t]+.*)$');
  static final RegExp _taskMarkerRe =
      RegExp(r'^([ \t]*)[-*][ \t]+\[([ xX])\]([ \t]+.*)?$');
  static final RegExp _footnoteDefLineRe =
      RegExp(r'^( {0,3})(\[\^[^\]\s]+\]:.*)$');
  static final RegExp _backslashInternalLinkRe =
      RegExp(r'\\\[\\\[([^\]\r\n]+?)\\\]\\\]');
  static final RegExp _internalLinkRe = RegExp(r'\[\[([^\]\r\n]+?)\]\]');
  static final RegExp _escapedSpecialsInLinkRe = RegExp(r'\\([\\`*_[\]~<>&])');
  static final RegExp _backtickRunRe = RegExp(r'`+');
  static final RegExp _multiWhitespaceRe = RegExp(r'\s+');
  static final RegExp _whitespaceRe = RegExp(r'\s');
  static final RegExp _schemeRe = RegExp(r'^[a-z][a-z0-9+.-]*$');
  static final RegExp _authorityDelimRe = RegExp(r'[/?#]');
  static final RegExp _mailtoForbiddenRe = RegExp(r'''[<>"']''');
  static final RegExp _insertJsonLiteralRe = RegExp(
    r'"insert"\s*:\s*("(?:\\.|[^"\\])*")',
  );
  static const Set<String> _allowedUrlSchemes = <String>{
    'http',
    'https',
    'mailto',
  };

  static bool _hasControlChars(String value) {
    for (var i = 0; i < value.length; i++) {
      final code = value.codeUnitAt(i);
      if (code <= 0x1f || code == 0x7f) {
        return true;
      }
    }
    return false;
  }

  static final RegExp _urlForbiddenCharsRe = RegExp(r'''[\\<>"']''');

  /// Validates a link URL using a strict fail-closed scheme allowlist and
  /// structural URI parsing. Permits only explicit `http:`, `https:`, and
  /// `mailto:` URLs with no control characters, whitespace, backslashes, or
  /// angle brackets/quotes. Returns null for unsafe, relative, or malformed URLs.
  static String? sanitizeUrl(String? rawUrl) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty ||
        _hasControlChars(trimmed) ||
        _whitespaceRe.hasMatch(trimmed) ||
        _urlForbiddenCharsRe.hasMatch(trimmed)) {
      return null;
    }
    if (trimmed.startsWith('//')) {
      return null;
    }
    final colonIdx = trimmed.indexOf(':');
    if (colonIdx <= 0) {
      return null;
    }
    final scheme = trimmed.substring(0, colonIdx).toLowerCase();
    if (!_schemeRe.hasMatch(scheme) || !_allowedUrlSchemes.contains(scheme)) {
      return null;
    }

    if (scheme == 'http' || scheme == 'https') {
      final prefix = '$scheme://';
      if (!trimmed.toLowerCase().startsWith(prefix)) {
        return null;
      }
      final rest = trimmed.substring(prefix.length);
      final authorityEnd = rest.indexOf(_authorityDelimRe);
      final authority =
          authorityEnd == -1 ? rest : rest.substring(0, authorityEnd);
      if (authority.isEmpty || authority.startsWith('@')) {
        return null;
      }
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null ||
          !parsed.hasScheme ||
          (parsed.scheme != 'http' && parsed.scheme != 'https') ||
          !parsed.hasAuthority ||
          parsed.host.isEmpty) {
        return null;
      }
      if (parsed.hasPort && (parsed.port < 1 || parsed.port > 65535)) {
        return null;
      }
      return trimmed;
    }

    final target = trimmed.substring('mailto:'.length);
    if (target.isEmpty || _mailtoForbiddenRe.hasMatch(target)) {
      return null;
    }
    final parsedMailto = Uri.tryParse(trimmed);
    if (parsedMailto == null ||
        parsedMailto.scheme != 'mailto' ||
        parsedMailto.path.isEmpty) {
      return null;
    }
    return trimmed;
  }

  /// Canonical blank AppFlowy document map (`type: 'page'` with one empty paragraph).
  static Map<String, dynamic> blankDocumentMap() {
    return <String, dynamic>{
      rootDocumentKey: <String, dynamic>{
        'type': pageNodeType,
        'children': <Map<String, dynamic>>[
          _blankParagraphMap(),
        ],
      },
    };
  }

  /// Canonical blank AppFlowy document JSON string.
  static String blankDocumentJson() {
    return jsonEncode(blankDocumentMap());
  }

  static Map<String, dynamic> _blankParagraphMap() {
    return <String, dynamic>{
      'type': paragraphType,
      'data': <String, dynamic>{
        'delta': <Map<String, dynamic>>[],
      },
    };
  }

  /// Strict structural check verifying [raw] is canonical AppFlowy Document JSON.
  ///
  /// Returns `false` for empty strings, Markdown/plain text, or arbitrary user
  /// JSON notes (e.g. `{"key": "value"}`, `[1, 2, 3]`, or non-page roots).
  static bool isCanonicalDocumentJson(String? raw) {
    return tryParseDocumentMap(raw) != null;
  }

  /// Parses [raw] into a normalized canonical AppFlowy document map if valid,
  /// otherwise returns `null`.
  static Map<String, dynamic>? tryParseDocumentMap(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('{')) {
      return null;
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) {
      return null;
    }
    final rawDocument = decoded[rootDocumentKey];
    if (rawDocument is! Map) {
      return null;
    }
    if (rawDocument['type'] != pageNodeType) {
      return null;
    }
    final rawChildren = rawDocument['children'];
    if (rawChildren is! List) {
      return null;
    }

    final normalizedChildren = <Map<String, dynamic>>[];
    for (final child in rawChildren) {
      final normalized = _normalizeValidNodeMap(child);
      if (normalized == null) {
        return null;
      }
      normalizedChildren.add(normalized);
    }

    if (normalizedChildren.isEmpty) {
      normalizedChildren.add(_blankParagraphMap());
    }

    final rootAttributes = _normalizeDataMap(rawDocument['data']);
    final pageMap = <String, dynamic>{
      'type': pageNodeType,
      if (rootAttributes != null && rootAttributes.isNotEmpty)
        'data': rootAttributes,
      'children': normalizedChildren,
    };

    return <String, dynamic>{
      rootDocumentKey: pageMap,
    };
  }

  static Map<String, dynamic>? _normalizeDataMap(dynamic rawData) {
    if (rawData == null) return null;
    if (rawData is! Map) return null;
    final out = <String, dynamic>{};
    for (final entry in rawData.entries) {
      if (entry.key is! String) return null;
      final key = entry.key as String;
      if (key == 'delta') {
        final rawDelta = entry.value;
        if (rawDelta is! List) return null;
        final normalizedOps = <Map<String, dynamic>>[];
        for (final rawOp in rawDelta) {
          if (rawOp is! Map) return null;
          final insertVal = rawOp['insert'];
          if (insertVal is! String) return null;
          final opMap = <String, dynamic>{
            'insert': insertVal,
          };
          final rawAttrs = rawOp['attributes'];
          if (rawAttrs != null) {
            if (rawAttrs is! Map) return null;
            final attrs = <String, dynamic>{};
            for (final attrEntry in rawAttrs.entries) {
              if (attrEntry.key is! String) return null;
              attrs[attrEntry.key as String] = attrEntry.value;
            }
            if (attrs.isNotEmpty) {
              opMap['attributes'] = attrs;
            }
          }
          normalizedOps.add(opMap);
        }
        out['delta'] = normalizedOps;
      } else {
        out[key] = entry.value;
      }
    }
    return out;
  }

  static Map<String, dynamic>? _normalizeValidNodeMap(dynamic rawNode) {
    if (rawNode is! Map) return null;
    final type = rawNode['type'];
    if (type is! String || type.trim().isEmpty) return null;

    final rawData = rawNode['data'];
    Map<String, dynamic>? normalizedData;
    if (rawData != null) {
      normalizedData = _normalizeDataMap(rawData);
      if (normalizedData == null) return null;
    }

    final rawChildren = rawNode['children'];
    List<Map<String, dynamic>>? normalizedChildren;
    if (rawChildren != null) {
      if (rawChildren is! List) return null;
      if (rawChildren.isNotEmpty) {
        normalizedChildren = <Map<String, dynamic>>[];
        for (final child in rawChildren) {
          final normalizedChild = _normalizeValidNodeMap(child);
          if (normalizedChild == null) return null;
          normalizedChildren.add(normalizedChild);
        }
      }
    }

    return <String, dynamic>{
      'type': type,
      if (normalizedData != null) 'data': normalizedData,
      if (normalizedChildren != null && normalizedChildren.isNotEmpty)
        'children': normalizedChildren,
    };
  }

  /// Ensures [raw] is canonical AppFlowy Document JSON.
  ///
  /// - Valid canonical AppFlowy Document JSON is normalized and returned cleanly.
  /// - Malformed AppFlowy Document JSON recovers intact sibling nodes and
  ///   readable delta insert text into canonical blocks while preserving the
  ///   exact original malformed payload inside a [malformedRecoveryBlockType]
  ///   node so raw JSON never leaks into user-facing text and no original
  ///   payload is discarded or silently blanked.
  /// - Legacy Markdown, plain text, empty strings, or literal user-written
  ///   non-AppFlowy text are deterministically converted via [fromMarkdown].
  static String ensureDocumentJson(String? raw) {
    final existing = tryParseDocumentMap(raw);
    if (existing != null) {
      return jsonEncode(existing);
    }
    final trimmed = raw?.trim() ?? '';
    if (_looksLikeDocumentJsonPayload(trimmed)) {
      return _recoverMalformedDocumentJson(trimmed);
    }
    return fromMarkdown(raw);
  }

  static String _recoverMalformedDocumentJson(String trimmed) {
    final recoveredNodes = <Map<String, dynamic>>[];

    void appendRecoveredTextNodes(String text) {
      if (text.trim().isEmpty) return;
      final parsed = tryParseDocumentMap(fromMarkdown(text));
      if (parsed == null) return;
      final page = parsed[rootDocumentKey] as Map<String, dynamic>;
      final children =
          (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final node in children) {
        if (!_isBlankParagraphNode(node)) {
          recoveredNodes.add(node);
        }
      }
    }

    var handledStructuredChildren = false;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final rawDoc = decoded[rootDocumentKey];
        if (rawDoc is Map && rawDoc['children'] is List) {
          handledStructuredChildren = true;
          final rawChildren = rawDoc['children'] as List<dynamic>;
          for (final child in rawChildren) {
            final normalized = _normalizeValidNodeMap(child);
            if (normalized != null) {
              if (!_isBlankParagraphNode(normalized)) {
                recoveredNodes.add(normalized);
              }
            } else {
              final parts = <String>[];
              _collectDeltaInsertTextRecursively(child, parts);
              appendRecoveredTextNodes(parts.join('\n'));
            }
          }
        }
      }
    } catch (_) {
      // Truncated or syntactically invalid JSON falls through to delta extraction.
    }

    if (!handledStructuredChildren) {
      final recoveredText =
          _extractInsertTextFromMalformedDocumentPayload(trimmed);
      appendRecoveredTextNodes(recoveredText);
    }

    recoveredNodes.add(<String, dynamic>{
      'type': malformedRecoveryBlockType,
      'data': <String, dynamic>{
        malformedRecoveryPayloadKey: trimmed,
      },
    });
    recoveredNodes.add(_blankParagraphMap());

    return jsonEncode(<String, dynamic>{
      rootDocumentKey: <String, dynamic>{
        'type': pageNodeType,
        'children': recoveredNodes,
      },
    });
  }

  /// Extracts any preserved original raw payloads stored inside
  /// [malformedRecoveryBlockType] nodes of a canonical document.
  static List<String> extractPreservedMalformedPayloads(String? rawContent) {
    final parsed = tryParseDocumentMap(rawContent);
    if (parsed == null) return const <String>[];
    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final payloads = <String>[];
    _collectPreservedMalformedPayloads(children, payloads);
    return List<String>.unmodifiable(payloads);
  }

  static void _collectPreservedMalformedPayloads(
    List<Map<String, dynamic>> nodes,
    List<String> out,
  ) {
    for (final node in nodes) {
      final type = node['type'] as String? ?? '';
      if (type == malformedRecoveryBlockType) {
        final rawPayload = _nodeData(node)[malformedRecoveryPayloadKey];
        if (rawPayload is String && rawPayload.isNotEmpty) {
          out.add(rawPayload);
        }
      }
      final children = _nodeChildren(node);
      if (children.isNotEmpty) {
        _collectPreservedMalformedPayloads(children, out);
      }
    }
  }

  /// Pre-normalizes Daywell Markdown identically to `DaywellAppFlowyMarkdownCodec`.
  static String prepareInputMarkdown(String markdown) {
    final lf = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = lf.split('\n');
    final out = <String>[];

    String? fenceChar;
    var fenceLen = 0;

    for (final line in lines) {
      if (fenceChar == null) {
        final fenceMatch = _fenceOpenRe.firstMatch(line);
        if (fenceMatch != null) {
          final marker = fenceMatch.group(1)!;
          final rest = fenceMatch.group(2) ?? '';
          if (marker[0] != '`' || !rest.contains('`')) {
            fenceChar = marker[0];
            fenceLen = marker.length;
            out.add(line);
            continue;
          }
        }
        final headingMatch = _clampH4H6Re.firstMatch(line);
        if (headingMatch != null) {
          out.add('${headingMatch.group(1)}###${headingMatch.group(2)}');
          continue;
        }
        final taskMatch = _taskMarkerRe.firstMatch(line);
        if (taskMatch != null) {
          final mark = taskMatch.group(2)!.toLowerCase() == 'x' ? 'x' : ' ';
          final tail = taskMatch.group(3) ?? ' ';
          out.add('${taskMatch.group(1)}- [$mark]$tail');
          continue;
        }
        final footnoteMatch = _footnoteDefLineRe.firstMatch(line);
        if (footnoteMatch != null) {
          out.add('${footnoteMatch.group(1)}\\${footnoteMatch.group(2)}');
          continue;
        }
        out.add(line);
      } else {
        out.add(line);
        final closeRe = RegExp('^ {0,3}$fenceChar{$fenceLen,}\\s*\$');
        if (closeRe.hasMatch(line)) {
          fenceChar = null;
          fenceLen = 0;
        }
      }
    }

    return out.join('\n');
  }

  /// Converts Daywell Markdown or plain text deterministically into canonical
  /// AppFlowy Document JSON.
  ///
  /// Never throws on malformed or adversarial inputs; falls back cleanly to a
  /// plain-text paragraph node so zero user data can ever be discarded.
  static String fromMarkdown(String? rawMarkdown) {
    if (rawMarkdown == null) {
      return blankDocumentJson();
    }
    final prepared = prepareInputMarkdown(rawMarkdown);
    if (prepared.trim().isEmpty) {
      return blankDocumentJson();
    }

    try {
      final mdNodes = md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        inlineSyntaxes: _buildInlineSyntaxes(),
        encodeHtml: false,
      ).parse(prepared);

      final blocks = _transformBlockNodes(
        mdNodes,
        listType: _ListContextType.none,
      );
      if (blocks.isEmpty) {
        return jsonEncode(_singleParagraphDocument(prepared));
      }
      return jsonEncode(<String, dynamic>{
        rootDocumentKey: <String, dynamic>{
          'type': pageNodeType,
          'children': blocks,
        },
      });
    } catch (_) {
      return jsonEncode(_singleParagraphDocument(rawMarkdown));
    }
  }

  /// Encodes literal plain text deterministically into canonical AppFlowy
  /// Document JSON without interpreting Markdown syntax.
  static String fromPlainText(String? rawText) {
    if (rawText == null) {
      return blankDocumentJson();
    }
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (normalized.trim().isEmpty) {
      return blankDocumentJson();
    }
    final children = <Map<String, dynamic>>[];
    for (final line in normalized.split('\n')) {
      if (line.isEmpty) {
        children.add(_blankParagraphMap());
      } else {
        children.add(<String, dynamic>{
          'type': paragraphType,
          'data': <String, dynamic>{
            'delta': <Map<String, dynamic>>[
              <String, dynamic>{'insert': line},
            ],
          },
        });
      }
    }
    return jsonEncode(<String, dynamic>{
      rootDocumentKey: <String, dynamic>{
        'type': pageNodeType,
        'children': children,
      },
    });
  }

  static Map<String, dynamic> _singleParagraphDocument(String text) {
    final trimmedLines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final delta = trimmedLines.isEmpty
        ? <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[
            <String, dynamic>{'insert': trimmedLines},
          ];
    return <String, dynamic>{
      rootDocumentKey: <String, dynamic>{
        'type': pageNodeType,
        'children': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': paragraphType,
            'data': <String, dynamic>{
              'delta': delta,
            },
          },
        ],
      },
    };
  }

  static List<md.InlineSyntax> _buildInlineSyntaxes() {
    return <md.InlineSyntax>[
      _PureInternalLinkInlineSyntax(),
      _PureUnderlineInlineSyntax(),
    ];
  }

  static List<Map<String, dynamic>> _transformBlockNodes(
    List<md.Node>? mdNodes, {
    required _ListContextType listType,
  }) {
    if (mdNodes == null || mdNodes.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final result = <Map<String, dynamic>>[];
    for (final node in mdNodes) {
      result.addAll(_transformSingleBlockNode(node, listType: listType));
    }
    return result;
  }

  static List<Map<String, dynamic>> _transformSingleBlockNode(
    md.Node node, {
    required _ListContextType listType,
    int? orderedNumber,
  }) {
    if (node is! md.Element) {
      final text = node.textContent;
      if (text.trim().isEmpty) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': paragraphType,
          'data': <String, dynamic>{
            'delta': <Map<String, dynamic>>[
              <String, dynamic>{'insert': text},
            ],
          },
        },
      ];
    }

    switch (node.tag) {
      case 'pre':
        return _parseCodeBlock(node);
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag.substring(1)).clamp(1, 3);
        return <Map<String, dynamic>>[
          <String, dynamic>{
            'type': headingType,
            'data': <String, dynamic>{
              'level': level,
              'delta': _buildDeltaFromInlineNodes(node.children),
            },
          },
        ];
      case 'ul':
        return _transformBlockNodes(
          node.children,
          listType: _ListContextType.unordered,
        );
      case 'ol':
        final startAttr = node.attributes['start'];
        var nextNum = startAttr != null ? (int.tryParse(startAttr) ?? 1) : 1;
        final items = <Map<String, dynamic>>[];
        for (final child in node.children ?? const <md.Node>[]) {
          final isLi = child is md.Element && child.tag == 'li';
          final parsed = _transformSingleBlockNode(
            child,
            listType: _ListContextType.ordered,
            orderedNumber: isLi ? nextNum : null,
          );
          items.addAll(parsed);
          if (isLi) nextNum += 1;
        }
        return items;
      case 'li':
        if (node.attributes['class'] == 'task-list-item') {
          return _parseTodoListItem(node);
        }
        return _parseStandardListItem(
          node,
          listType: listType,
          startNumber: orderedNumber ?? 1,
        );
      case 'blockquote':
        return _parseBlockquote(node);
      case 'table':
        return _parseTable(node);
      case 'hr':
        return <Map<String, dynamic>>[
          <String, dynamic>{
            'type': dividerType,
            'data': <String, dynamic>{},
          },
        ];
      case 'p':
        return _parseParagraph(node);
      default:
        final children = node.children;
        if (children == null || children.isEmpty) {
          final raw = node.textContent;
          if (raw.trim().isEmpty) return const <Map<String, dynamic>>[];
          return <Map<String, dynamic>>[
            <String, dynamic>{
              'type': paragraphType,
              'data': <String, dynamic>{
                'delta': <Map<String, dynamic>>[
                  <String, dynamic>{'insert': raw},
                ],
              },
            },
          ];
        }
        final delta = _buildDeltaFromInlineNodes(children);
        if (delta.isEmpty) return const <Map<String, dynamic>>[];
        return <Map<String, dynamic>>[
          <String, dynamic>{
            'type': paragraphType,
            'data': <String, dynamic>{
              'delta': delta,
            },
          },
        ];
    }
  }

  static List<Map<String, dynamic>> _parseCodeBlock(md.Element preElement) {
    final children = preElement.children;
    if (children == null || children.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    md.Element? codeElement;
    for (final child in children) {
      if (child is md.Element && child.tag == 'code') {
        codeElement = child;
        break;
      }
    }
    if (codeElement == null) {
      return const <Map<String, dynamic>>[];
    }
    final className = codeElement.attributes['class'] ?? '';
    final language = className.startsWith('language-')
        ? className.substring('language-'.length).trim()
        : '';
    var code = codeElement.textContent.replaceAll('\r\n', '\n');
    if (code.endsWith('\n')) {
      code = code.substring(0, code.length - 1);
    }
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': codeBlockType,
        'data': <String, dynamic>{
          'language': language,
          'delta': code.isEmpty
              ? <Map<String, dynamic>>[]
              : <Map<String, dynamic>>[
                  <String, dynamic>{'insert': code},
                ],
        },
      },
    ];
  }

  static List<Map<String, dynamic>> _parseTodoListItem(md.Element liElement) {
    final children = liElement.children;
    if (children == null || children.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    md.Element? nestedList;
    if (children.last is md.Element) {
      final candidate = children.last as md.Element;
      if (candidate.tag == 'ul' || candidate.tag == 'ol') {
        nestedList = candidate;
      }
    }

    final contentChildren = children.sublist(
      0,
      children.length - (nestedList != null ? 1 : 0),
    );
    var checked = false;
    final inlineNodes = <md.Node>[];
    if (contentChildren.isNotEmpty) {
      final first = contentChildren.first;
      if (first is md.Element && first.tag == 'input') {
        checked = first.attributes['checked'] == 'true';
        inlineNodes.addAll(contentChildren.skip(1));
      } else if (first is md.Element &&
          first.tag == 'p' &&
          (first.children?.isNotEmpty ?? false) &&
          first.children!.first is md.Element &&
          (first.children!.first as md.Element).tag == 'input') {
        final firstParagraphChildren = first.children!;
        final checkbox = firstParagraphChildren.first as md.Element;
        checked = checkbox.attributes['checked'] == 'true';
        final remaining = firstParagraphChildren.skip(1).toList();
        if (remaining.isNotEmpty) {
          inlineNodes.add(md.Element('p', remaining));
        }
        inlineNodes.addAll(contentChildren.skip(1));
      } else {
        inlineNodes.addAll(contentChildren);
      }
    }

    final delta = _buildDeltaFromInlineNodes(inlineNodes);
    final nestedChildren = nestedList != null
        ? _transformBlockNodes(
            <md.Node>[nestedList],
            listType: _ListContextType.none,
          )
        : const <Map<String, dynamic>>[];

    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': todoListType,
        'data': <String, dynamic>{
          'checked': checked,
          'delta': delta,
        },
        if (nestedChildren.isNotEmpty) 'children': nestedChildren,
      },
    ];
  }

  static List<Map<String, dynamic>> _parseStandardListItem(
    md.Element liElement, {
    required _ListContextType listType,
    required int startNumber,
  }) {
    if (listType == _ListContextType.none) {
      return const <Map<String, dynamic>>[];
    }
    final children = liElement.children ?? const <md.Node>[];
    final nestedLists = <md.Node>[];
    for (final child in children.reversed) {
      if (child is md.Element && (child.tag == 'ol' || child.tag == 'ul')) {
        nestedLists.add(child);
      } else {
        break;
      }
    }
    final sliceIdx = children.length - nestedLists.length;
    final inlineNodes = children.sublist(0, sliceIdx);
    final delta = _buildDeltaFromInlineNodes(inlineNodes);
    final nestedChildren = _transformBlockNodes(
      nestedLists.reversed.toList(),
      listType: _ListContextType.none,
    );

    if (listType == _ListContextType.ordered) {
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': numberedListType,
          'data': <String, dynamic>{
            'number': startNumber,
            'delta': delta,
          },
          if (nestedChildren.isNotEmpty) 'children': nestedChildren,
        },
      ];
    }

    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': bulletedListType,
        'data': <String, dynamic>{
          'delta': delta,
        },
        if (nestedChildren.isNotEmpty) 'children': nestedChildren,
      },
    ];
  }

  static List<Map<String, dynamic>> _parseBlockquote(md.Element quoteElement) {
    final children = quoteElement.children ?? const <md.Node>[];
    if (children.isEmpty) {
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': quoteType,
          'data': <String, dynamic>{'delta': <Map<String, dynamic>>[]},
        },
      ];
    }
    final paragraphChildren = <md.Element>[];
    for (final child in children) {
      if (child is md.Element && child.tag == 'p') {
        paragraphChildren.add(child);
      }
    }
    if (paragraphChildren.length > 1) {
      return paragraphChildren
          .map(
            (md.Element p) => <String, dynamic>{
              'type': quoteType,
              'data': <String, dynamic>{
                'delta': _buildDeltaFromInlineNodes(p.children),
              },
            },
          )
          .toList();
    }
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': quoteType,
        'data': <String, dynamic>{
          'delta': _buildDeltaFromInlineNodes(children),
        },
      },
    ];
  }

  static List<md.Element> _extractTableRowCells(md.Element tr) {
    final cells = <md.Element>[];
    final children = tr.children ?? const <md.Node>[];
    for (final child in children) {
      if (child is md.Element && (child.tag == 'td' || child.tag == 'th')) {
        cells.add(child);
      }
    }
    return cells;
  }

  static List<Map<String, dynamic>> _parseTable(md.Element tableElement) {
    final rawSections = tableElement.children ?? const <md.Node>[];
    final sections = <md.Element>[];
    for (final node in rawSections) {
      if (node is md.Element) {
        sections.add(node);
      }
    }
    if (sections.isEmpty) return const <Map<String, dynamic>>[];

    md.Element? thead;
    md.Element? tbody;
    for (final section in sections) {
      if (thead == null && section.tag == 'thead') {
        thead = section;
      } else if (tbody == null && section.tag == 'tbody') {
        tbody = section;
      }
    }

    final headerCells = <md.Element>[];
    for (final child in thead?.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'tr') {
        headerCells.addAll(_extractTableRowCells(child));
      }
    }
    if (headerCells.isEmpty) return const <Map<String, dynamic>>[];

    final bodyRows = <List<md.Element>>[];
    for (final child in tbody?.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'tr') {
        bodyRows.add(_extractTableRowCells(child));
      }
    }

    final colsLen = headerCells.length;
    final rowsLen = 1 + bodyRows.length;
    final cellNodes = <Map<String, dynamic>>[];

    // Column-major cell list matching AppFlowy TableNode.fromList<Node>(cols).
    for (var colIdx = 0; colIdx < colsLen; colIdx++) {
      final headerDelta =
          _buildDeltaFromInlineNodes(headerCells[colIdx].children);
      cellNodes.add(_buildTableCellNode(colIdx, 0, headerDelta));
      for (var rowIdx = 0; rowIdx < bodyRows.length; rowIdx++) {
        final row = bodyRows[rowIdx];
        final cellDelta = colIdx < row.length
            ? _buildDeltaFromInlineNodes(row[colIdx].children)
            : const <Map<String, dynamic>>[];
        cellNodes.add(_buildTableCellNode(colIdx, rowIdx + 1, cellDelta));
      }
    }

    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': tableType,
        'data': <String, dynamic>{
          'colsLen': colsLen,
          'rowsLen': rowsLen,
          'colDefaultWidth': defaultTableColWidth,
          'rowDefaultHeight': defaultTableRowHeight,
        },
        'children': cellNodes,
      },
    ];
  }

  static Map<String, dynamic> _buildTableCellNode(
    int colPosition,
    int rowPosition,
    List<Map<String, dynamic>> delta,
  ) {
    return <String, dynamic>{
      'type': tableCellType,
      'data': <String, dynamic>{
        'colPosition': colPosition,
        'rowPosition': rowPosition,
      },
      'children': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': paragraphType,
          'data': <String, dynamic>{
            'delta': delta,
          },
        },
      ],
    };
  }

  static String _formatImageFallbackText(md.Element img) {
    final alt = (img.attributes['alt'] ?? '').trim();
    final src = (img.attributes['src'] ?? '').trim();
    if (alt.isNotEmpty && src.isNotEmpty) {
      return '![$alt]($src)';
    }
    if (alt.isNotEmpty) {
      return alt;
    }
    if (src.isNotEmpty) {
      return '![]($src)';
    }
    return '[image]';
  }

  static List<Map<String, dynamic>> _parseParagraph(md.Element pElement) {
    final children = pElement.children;
    if (children == null || children.isEmpty) {
      return <Map<String, dynamic>>[_blankParagraphMap()];
    }
    if (children.length == 1 &&
        children.first is md.Element &&
        (children.first as md.Element).tag == 'img') {
      final fallback = _formatImageFallbackText(children.first as md.Element);
      return <Map<String, dynamic>>[
        <String, dynamic>{
          'type': paragraphType,
          'data': <String, dynamic>{
            'delta': <Map<String, dynamic>>[
              <String, dynamic>{'insert': fallback},
            ],
          },
        },
      ];
    }

    return <Map<String, dynamic>>[
      <String, dynamic>{
        'type': paragraphType,
        'data': <String, dynamic>{
          'delta': _buildDeltaFromInlineNodes(children),
        },
      },
    ];
  }

  static List<Map<String, dynamic>> _buildDeltaFromInlineNodes(
    List<md.Node>? nodes,
  ) {
    if (nodes == null || nodes.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final builder = _PureDeltaBuilder();
    builder.visitAll(nodes);
    return builder.ops;
  }

  /// Decodes canonical AppFlowy Document JSON back into normalized Daywell UTF-8
  /// Markdown (used at export boundaries, clipboard copy, legacy compatibility,
  /// and Reading View parsing).
  ///
  /// If [rawContent] is already legacy Markdown / plain text (not canonical
  /// AppFlowy JSON), returns `rawContent ?? ''`.
  static String toMarkdown(String? rawContent) {
    if (rawContent == null || rawContent.isEmpty) {
      return '';
    }
    final parsed = tryParseDocumentMap(rawContent);
    if (parsed == null) {
      final trimmed = rawContent.trim();
      if (_looksLikeDocumentJsonPayload(trimmed)) {
        return _extractInsertTextFromMalformedDocumentPayload(trimmed);
      }
      return rawContent;
    }
    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final encoded = _encodeNodes(children);
    return _normalizeOutputMarkdown(encoded);
  }

  static bool _isListType(String type) {
    return type == bulletedListType ||
        type == numberedListType ||
        type == todoListType;
  }

  static String _encodeNodes(
    List<Map<String, dynamic>> nodes, {
    String indent = '',
  }) {
    final buffer = StringBuffer();
    var nextOrderedNumber = 1;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final type = node['type'] as String? ?? '';
      final prevType = i > 0 ? (nodes[i - 1]['type'] as String? ?? '') : '';
      int? resolvedOrderedNumber;
      if (type == numberedListType) {
        if (prevType != numberedListType) {
          nextOrderedNumber = 1;
        }
        final rawNum = _nodeData(node)['number'];
        final explicit = rawNum is int ? rawNum : null;
        final resolved = explicit ?? nextOrderedNumber;
        resolvedOrderedNumber = resolved;
        nextOrderedNumber = resolved + 1;
      } else {
        nextOrderedNumber = 1;
      }

      final encoded = _encodeNode(
        node,
        orderedNumberOverride: resolvedOrderedNumber,
      );
      if (encoded.isEmpty) {
        continue;
      }

      if (buffer.isNotEmpty) {
        final consecutiveSameList = _isListType(type) && prevType == type;
        final consecutiveQuote = type == quoteType && prevType == quoteType;
        if (consecutiveSameList) {
          buffer.write('\n');
        } else if (consecutiveQuote) {
          buffer.write('\n>\n');
        } else {
          buffer.write('\n\n');
        }
      }

      if (indent.isEmpty) {
        buffer.write(encoded);
      } else {
        final lines = encoded.split('\n');
        final indented = lines
            .map((String line) => line.isEmpty ? line : '$indent$line')
            .join('\n');
        buffer.write(indented);
      }
    }
    return buffer.toString();
  }

  static List<Map<String, dynamic>> _nodeChildren(Map<String, dynamic> node) {
    final raw = node['children'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw.cast<Map<String, dynamic>>();
  }

  static Map<String, dynamic> _nodeData(Map<String, dynamic> node) {
    final raw = node['data'];
    if (raw is Map<String, dynamic>) return raw;
    return const <String, dynamic>{};
  }

  static List<Map<String, dynamic>> _nodeDeltaOps(Map<String, dynamic> node) {
    final data = _nodeData(node);
    final rawDelta = data['delta'];
    if (rawDelta is! List) return const <Map<String, dynamic>>[];
    return rawDelta.cast<Map<String, dynamic>>();
  }

  static String _encodeNode(
    Map<String, dynamic> node, {
    int? orderedNumberOverride,
  }) {
    final type = node['type'] as String? ?? '';
    final data = _nodeData(node);
    final childrenList = _nodeChildren(node);

    switch (type) {
      case headingType:
        final rawLevel = data['level'];
        final level = (rawLevel is int ? rawLevel : 1).clamp(1, 3);
        final text = _encodeDelta(_nodeDeltaOps(node));
        return '${'#' * level} $text';

      case paragraphType:
        final text = _encodeDelta(_nodeDeltaOps(node));
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: '  ');
        if (text.isEmpty && children.isEmpty) {
          return '';
        }
        return children.isEmpty ? text : '$text\n$children';

      case bulletedListType:
        final text = _encodeDelta(_nodeDeltaOps(node));
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: '  ');
        return children.isEmpty ? '- $text' : '- $text\n$children';

      case todoListType:
        final checked = data['checked'] == true;
        final prefix = checked ? '- [x]' : '- [ ]';
        final text = _encodeDelta(_nodeDeltaOps(node));
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: '  ');
        return children.isEmpty ? '$prefix $text' : '$prefix $text\n$children';

      case numberedListType:
        final rawNum = data['number'];
        final number = orderedNumberOverride ?? (rawNum is int ? rawNum : 1);
        final text = _encodeDelta(_nodeDeltaOps(node));
        final childIndent = ' ' * '$number. '.length;
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: childIndent);
        return children.isEmpty
            ? '$number. $text'
            : '$number. $text\n$children';

      case quoteType:
        final text = _encodeDelta(_nodeDeltaOps(node));
        final quoteLines =
            text.split('\n').map((String line) => '> $line').join('\n');
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: '> ');
        return children.isEmpty ? quoteLines : '$quoteLines\n$children';

      case dividerType:
        return '---';

      case codeBlockType:
        final language = ((data['language'] as String?) ?? '').trim();
        final rawCode = _deltaPlainText(_nodeDeltaOps(node));
        var code = rawCode.replaceAll('\r\n', '\n');
        if (code.endsWith('\n')) {
          code = code.substring(0, code.length - 1);
        }
        final fence = _fenceForCodeBlock(code);
        return '$fence$language\n$code\n$fence';

      case tableType:
        return _encodeTable(data, childrenList);

      case malformedRecoveryBlockType:
        return '';

      default:
        // Safe generic fallback for any unrecognized node type with delta/children
        final text = _encodeDelta(_nodeDeltaOps(node));
        final children = childrenList.isEmpty
            ? ''
            : _encodeNodes(childrenList, indent: '  ');
        if (text.isEmpty) return children;
        return children.isEmpty ? text : '$text\n$children';
    }
  }

  static String _fenceForCodeBlock(String code) {
    var maxRun = 0;
    for (final match in _backtickRunRe.allMatches(code)) {
      final len = match.group(0)?.length ?? 0;
      if (len > maxRun) maxRun = len;
    }
    final fenceLen = maxRun >= 3 ? maxRun + 1 : 3;
    return '`' * fenceLen;
  }

  static String _encodeTable(
    Map<String, dynamic> data,
    List<Map<String, dynamic>> cellNodes,
  ) {
    final colsLen = data['colsLen'] is int ? data['colsLen'] as int : 0;
    final rowsLen = data['rowsLen'] is int ? data['rowsLen'] as int : 0;
    if (colsLen <= 0 || rowsLen <= 0) {
      return '';
    }

    final rowLines = <String>[];
    for (var r = 0; r < rowsLen; r++) {
      final cells = <String>[];
      for (var c = 0; c < colsLen; c++) {
        Map<String, dynamic>? cellNode;
        for (final n in cellNodes) {
          final cellData = _nodeData(n);
          if (cellData['colPosition'] == c && cellData['rowPosition'] == r) {
            cellNode = n;
            break;
          }
        }
        var cellText = '';
        if (cellNode != null) {
          final cellChildren = _nodeChildren(cellNode);
          if (cellChildren.isNotEmpty) {
            final cellParts = <String>[];
            for (final child in cellChildren) {
              cellParts.add(_encodeDelta(_nodeDeltaOps(child)));
            }
            cellText = cellParts.join(' ').replaceAll('\n', ' ').trim();
          }
        }
        cellText = _escapeTablePipes(cellText);
        cells.add(cellText.isEmpty ? ' ' : cellText);
      }
      rowLines.add('| ${cells.join(' | ')} |');
    }

    final separator = '| ${List<String>.filled(colsLen, '---').join(' | ')} |';
    rowLines.insert(1, separator);
    return rowLines.join('\n');
  }

  static String _escapeTablePipes(String input) {
    if (!input.contains('|')) return input;
    final buffer = StringBuffer();
    var idx = 0;
    while (idx < input.length) {
      if (input[idx] == '\\' && idx + 1 < input.length) {
        buffer.write(input.substring(idx, idx + 2));
        idx += 2;
        continue;
      }
      if (input[idx] == '|') {
        buffer.write(r'\|');
      } else {
        buffer.write(input[idx]);
      }
      idx += 1;
    }
    return buffer.toString();
  }

  static String _encodeDelta(List<Map<String, dynamic>> ops) {
    final buffer = StringBuffer();
    for (final op in ops) {
      final text = op['insert'] as String? ?? '';
      final attrs = op['attributes'] as Map<String, dynamic>?;
      if (attrs != null && attrs.isNotEmpty) {
        final isCode = attrs['code'] == true;
        final codeFence = isCode ? _inlineCodeDelimiter(text) : '';
        final body = isCode ? _padInlineCodeBody(text) : text;
        final wrapInternal = _shouldWrapInternalLink(attrs, text);
        buffer.write(
          _prefixSyntax(
            attrs,
            codeFence: codeFence,
            wrapInternalLink: wrapInternal,
          ),
        );
        buffer.write(body);
        buffer.write(
          _suffixSyntax(
            attrs,
            codeFence: codeFence,
            wrapInternalLink: wrapInternal,
          ),
        );
      } else {
        buffer.write(text);
      }
    }
    return buffer.toString();
  }

  static String? _safeHref(Map<String, dynamic> attrs) {
    final rawHref = attrs['href'];
    if (rawHref == null) return null;
    return sanitizeUrl(rawHref.toString());
  }

  static bool _shouldWrapInternalLink(Map<String, dynamic> attrs, String text) {
    if (attrs['code'] == true) return false;
    if (_safeHref(attrs) != null) return false;
    final target = attrs[internalLinkAttributeKey];
    if (target is! String || target.trim().isEmpty) return false;
    return !(text.startsWith('[[') && text.endsWith(']]'));
  }

  static String _inlineCodeDelimiter(String text) {
    var maxRun = 0;
    for (final match in _backtickRunRe.allMatches(text)) {
      final len = match.group(0)?.length ?? 0;
      if (len > maxRun) maxRun = len;
    }
    return '`' * (maxRun + 1);
  }

  static String _padInlineCodeBody(String text) {
    if (text.isEmpty) return text;
    if (text.startsWith('`') || text.endsWith('`')) {
      return ' $text ';
    }
    return text;
  }

  static String _prefixSyntax(
    Map<String, dynamic> attrs, {
    required String codeFence,
    required bool wrapInternalLink,
  }) {
    final buffer = StringBuffer();
    final bold = attrs['bold'] == true;
    final italic = attrs['italic'] == true;
    if (bold && italic) {
      buffer.write('***');
    } else if (bold) {
      buffer.write('**');
    } else if (italic) {
      buffer.write('*');
    }
    if (attrs['strikethrough'] == true) {
      buffer.write('~~');
    }
    if (attrs['underline'] == true) {
      buffer.write('<u>');
    }
    if (codeFence.isNotEmpty) {
      buffer.write(codeFence);
    }
    if (_safeHref(attrs) != null) {
      buffer.write('[');
    } else if (wrapInternalLink) {
      buffer.write('[[');
    }
    return buffer.toString();
  }

  static String _suffixSyntax(
    Map<String, dynamic> attrs, {
    required String codeFence,
    required bool wrapInternalLink,
  }) {
    final buffer = StringBuffer();
    final safeHref = _safeHref(attrs);
    if (safeHref != null) {
      buffer.write(']($safeHref)');
    } else if (wrapInternalLink) {
      buffer.write(']]');
    }
    if (codeFence.isNotEmpty) {
      buffer.write(codeFence);
    }
    if (attrs['underline'] == true) {
      buffer.write('</u>');
    }
    if (attrs['strikethrough'] == true) {
      buffer.write('~~');
    }
    final bold = attrs['bold'] == true;
    final italic = attrs['italic'] == true;
    if (bold && italic) {
      buffer.write('***');
    } else if (bold) {
      buffer.write('**');
    } else if (italic) {
      buffer.write('*');
    }
    return buffer.toString();
  }

  static String _normalizeOutputMarkdown(String markdown) {
    final lf = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = lf.split('\n');
    final out = <String>[];

    String? fenceChar;
    var fenceLen = 0;
    var blankRun = 0;

    for (final line in lines) {
      if (fenceChar == null) {
        final fenceMatch = _fenceOpenRe.firstMatch(line);
        if (fenceMatch != null) {
          final marker = fenceMatch.group(1)!;
          final rest = fenceMatch.group(2) ?? '';
          if (marker[0] != '`' || !rest.contains('`')) {
            fenceChar = marker[0];
            fenceLen = marker.length;
            blankRun = 0;
            out.add(line);
            continue;
          }
        }
        if (line.trim().isEmpty) {
          blankRun += 1;
          if (blankRun <= 1 && out.isNotEmpty) {
            out.add('');
          }
          continue;
        }
        blankRun = 0;
        final normalized = _normalizeLineOutsideCodeSpans(line);
        out.add(normalized.replaceFirst(RegExp(r'[ \t]+$'), ''));
      } else {
        out.add(line);
        final closeRe = RegExp('^ {0,3}$fenceChar{$fenceLen,}\\s*\$');
        if (closeRe.hasMatch(line)) {
          fenceChar = null;
          fenceLen = 0;
        }
      }
    }

    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }

    return out.join('\n');
  }

  static int _findClosingBackticks(String line, int startIndex) {
    var runLen = 0;
    while (
        startIndex + runLen < line.length && line[startIndex + runLen] == '`') {
      runLen += 1;
    }
    var idx = startIndex + runLen;
    while (idx < line.length) {
      if (line[idx] == '`') {
        var closeLen = 0;
        while (idx + closeLen < line.length && line[idx + closeLen] == '`') {
          closeLen += 1;
        }
        if (closeLen == runLen) {
          return idx + closeLen;
        }
        idx += closeLen;
        continue;
      }
      idx += 1;
    }
    return -1;
  }

  static String _normalizeLineOutsideCodeSpans(String line) {
    final buffer = StringBuffer();
    final prose = StringBuffer();
    var idx = 0;

    void flushProse() {
      if (prose.isEmpty) return;
      var text = prose.toString();
      text = text.replaceAllMapped(_backslashInternalLinkRe, (Match m) {
        final inner = m.group(1) ?? '';
        final clean = inner.replaceAllMapped(
          _escapedSpecialsInLinkRe,
          (Match e) => e.group(1) ?? '',
        );
        return '[[$clean]]';
      });
      text = text.replaceAllMapped(_internalLinkRe, (Match m) {
        final inner = m.group(1) ?? '';
        final clean = inner.replaceAllMapped(
          _escapedSpecialsInLinkRe,
          (Match e) => e.group(1) ?? '',
        );
        return '[[$clean]]';
      });
      buffer.write(text);
      prose.clear();
    }

    while (idx < line.length) {
      if (line[idx] == '`') {
        final closeEnd = _findClosingBackticks(line, idx);
        if (closeEnd != -1) {
          flushProse();
          buffer.write(line.substring(idx, closeEnd));
          idx = closeEnd;
          continue;
        }
      }
      prose.write(line[idx]);
      idx += 1;
    }

    flushProse();
    return buffer.toString();
  }

  static String _deltaPlainText(List<Map<String, dynamic>> ops) {
    final buffer = StringBuffer();
    for (final op in ops) {
      buffer.write(op['insert'] as String? ?? '');
    }
    return buffer.toString();
  }

  /// Extracts clean readable plain text from either canonical AppFlowy Document
  /// JSON or legacy Markdown without leaking JSON structure keys (`document`,
  /// `page`, `paragraph`, `delta`, `type`, `table/cell`) or Markdown markers.
  static String toPlainText(String? rawContent) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return '';
    }
    final parsed = tryParseDocumentMap(rawContent);
    if (parsed != null) {
      return _plainTextFromDocumentMap(parsed);
    }
    final trimmed = rawContent.trim();
    if (_looksLikeDocumentJsonPayload(trimmed)) {
      return _extractInsertTextFromMalformedDocumentPayload(trimmed);
    }
    final normalizedMap = tryParseDocumentMap(fromMarkdown(rawContent));
    if (normalizedMap == null) {
      return '';
    }
    return _plainTextFromDocumentMap(normalizedMap);
  }

  static String _plainTextFromDocumentMap(Map<String, dynamic> parsed) {
    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final parts = <String>[];
    _collectPlainTextParts(children, parts);
    return parts.join('\n');
  }

  static String _extractInsertTextFromMalformedDocumentPayload(String trimmed) {
    final parts = <String>[];
    try {
      final decoded = jsonDecode(trimmed);
      _collectDeltaInsertTextRecursively(decoded, parts);
      return parts.join('\n');
    } catch (_) {
      for (final match in _insertJsonLiteralRe.allMatches(trimmed)) {
        final rawLiteral = match.group(1);
        if (rawLiteral == null) continue;
        try {
          final decoded = jsonDecode(rawLiteral);
          if (decoded is String && decoded.trim().isNotEmpty) {
            parts.add(decoded.trim());
          }
        } catch (_) {
          // Skip incomplete or invalid JSON string fragment.
        }
      }
      return parts.join('\n');
    }
  }

  static void _collectDeltaInsertTextRecursively(
    dynamic value,
    List<String> parts,
  ) {
    if (value is List) {
      for (final item in value) {
        _collectDeltaInsertTextRecursively(item, parts);
      }
      return;
    }
    if (value is! Map) {
      return;
    }

    final rawDelta = value['delta'];
    if (rawDelta is List) {
      final deltaBuf = StringBuffer();
      for (final rawOp in rawDelta) {
        if (rawOp is Map) {
          final insertVal = rawOp['insert'];
          if (insertVal is String) {
            deltaBuf.write(insertVal);
          }
        }
      }
      final extracted = deltaBuf.toString().trim();
      if (extracted.isNotEmpty) {
        parts.add(extracted);
      }
    }

    for (final entry in value.entries) {
      final key = entry.key;
      if (key == 'delta' ||
          key == 'type' ||
          key == 'attributes' ||
          key == 'level' ||
          key == 'checked' ||
          key == 'language' ||
          key == 'colsLen' ||
          key == 'rowsLen' ||
          key == 'colDefaultWidth' ||
          key == 'rowDefaultHeight' ||
          key == tableColWidthsKey ||
          key == 'colPosition' ||
          key == 'rowPosition' ||
          key == malformedRecoveryPayloadKey) {
        continue;
      }
      _collectDeltaInsertTextRecursively(entry.value, parts);
    }
  }

  static void _collectPlainTextParts(
    List<Map<String, dynamic>> nodes,
    List<String> parts,
  ) {
    for (final node in nodes) {
      final type = node['type'] as String? ?? '';
      final data = _nodeData(node);
      final children = _nodeChildren(node);

      if (type == dividerType || type == malformedRecoveryBlockType) {
        continue;
      }
      if (type == tableType) {
        final colsLen = data['colsLen'] is int ? data['colsLen'] as int : 0;
        final rowsLen = data['rowsLen'] is int ? data['rowsLen'] as int : 0;
        for (var r = 0; r < rowsLen; r++) {
          final rowTexts = <String>[];
          for (var c = 0; c < colsLen; c++) {
            for (final n in children) {
              final cellData = _nodeData(n);
              if (cellData['colPosition'] == c &&
                  cellData['rowPosition'] == r) {
                final cellParts = <String>[];
                _collectPlainTextParts(_nodeChildren(n), cellParts);
                final cellText = cellParts.join(' ').trim();
                if (cellText.isNotEmpty) {
                  rowTexts.add(cellText);
                }
                break;
              }
            }
          }
          if (rowTexts.isNotEmpty) {
            parts.add(rowTexts.join(' '));
          }
        }
        continue;
      }

      if (type == codeBlockType) {
        final rawCode = _deltaPlainText(_nodeDeltaOps(node));
        if (rawCode.trim().isNotEmpty) {
          parts.add(rawCode);
        }
      } else {
        final ownText = _deltaPlainText(_nodeDeltaOps(node)).trim();
        if (ownText.isNotEmpty) {
          parts.add(ownText);
        }
      }

      if (children.isNotEmpty) {
        _collectPlainTextParts(children, parts);
      }
    }
  }

  /// Returns `true` when [rawContent] represents an empty note (blank string or
  /// canonical AppFlowy JSON containing only blank paragraph block(s)).
  static bool isEffectivelyEmpty(String? rawContent) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return true;
    }
    final parsed = tryParseDocumentMap(rawContent);
    if (parsed == null) {
      return false;
    }
    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    for (final node in children) {
      if (!_isBlankParagraphNode(node)) {
        return false;
      }
    }
    return true;
  }

  static bool _isBlankParagraphNode(Map<String, dynamic> node) {
    final type = node['type'] as String? ?? '';
    if (type != paragraphType) return false;
    if (_deltaPlainText(_nodeDeltaOps(node)).trim().isNotEmpty) {
      return false;
    }
    for (final child in _nodeChildren(node)) {
      if (!_isBlankParagraphNode(child)) {
        return false;
      }
    }
    return true;
  }

  /// Extracts all `[[Note Title]]` internal links from either canonical AppFlowy
  /// Document JSON or legacy Markdown outside code blocks and inline code.
  static List<ParsedNoteInternalLink> extractInternalLinks(String? rawContent) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return const <ParsedNoteInternalLink>[];
    }
    final direct = tryParseDocumentMap(rawContent);
    if (direct == null && _looksLikeDocumentJsonPayload(rawContent.trim())) {
      return const <ParsedNoteInternalLink>[];
    }
    final parsed = direct ?? tryParseDocumentMap(fromMarkdown(rawContent));
    if (parsed == null) {
      return const <ParsedNoteInternalLink>[];
    }
    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final links = <ParsedNoteInternalLink>[];
    _collectLinksFromNodes(children, links);
    return List<ParsedNoteInternalLink>.unmodifiable(links);
  }

  static void _collectLinksFromNodes(
    List<Map<String, dynamic>> nodes,
    List<ParsedNoteInternalLink> out,
  ) {
    for (final node in nodes) {
      final type = node['type'] as String? ?? '';
      if (type == codeBlockType || type == malformedRecoveryBlockType) {
        continue;
      }
      _collectLinksFromNodeDelta(_nodeDeltaOps(node), out);
      final children = _nodeChildren(node);
      if (children.isNotEmpty) {
        _collectLinksFromNodes(children, out);
      }
    }
  }

  static void _collectLinksFromNodeDelta(
    List<Map<String, dynamic>> ops,
    List<ParsedNoteInternalLink> out,
  ) {
    final proseBuffer = StringBuffer();

    void flushProseBuffer() {
      if (proseBuffer.isEmpty) return;
      final prose = proseBuffer.toString();
      proseBuffer.clear();
      for (final match in _internalLinkRe.allMatches(prose)) {
        final rawMatch = match.group(0) ?? '';
        final inner = match.group(1) ?? '';
        if (inner.contains('[[')) continue;
        final trimmed = inner.trim();
        final key = NoteLinksDomain.normalizeTitleKey(trimmed);
        if (key.isEmpty) continue;
        out.add(
          ParsedNoteInternalLink(
            targetTitle: trimmed,
            rawText: rawMatch,
            normalizedKey: key,
          ),
        );
      }
    }

    String? lastContiguousAttrKey;
    for (final op in ops) {
      final text = op['insert'] as String? ?? '';
      final attrs = op['attributes'] as Map<String, dynamic>?;
      final isCode = attrs?['code'] == true;
      if (isCode) {
        lastContiguousAttrKey = null;
        flushProseBuffer();
        continue;
      }
      final safeHref = attrs != null ? _safeHref(attrs) : null;
      final rawInternal = attrs?[internalLinkAttributeKey];
      if (safeHref == null &&
          rawInternal is String &&
          rawInternal.trim().isNotEmpty) {
        flushProseBuffer();
        final trimmed = rawInternal.trim();
        final key = NoteLinksDomain.normalizeTitleKey(trimmed);
        if (key.isNotEmpty && lastContiguousAttrKey != key) {
          lastContiguousAttrKey = key;
          out.add(
            ParsedNoteInternalLink(
              targetTitle: trimmed,
              rawText: '[[$trimmed]]',
              normalizedKey: key,
            ),
          );
        }
        continue;
      }
      lastContiguousAttrKey = null;
      proseBuffer.write(text);
    }

    flushProseBuffer();
  }

  /// Finds a clean contextual snippet from the first non-code block containing an
  /// internal link targeting [normalizedTargetKey].
  static String extractBacklinkSnippet(
    String? rawContent,
    String normalizedTargetKey, {
    int maxLength = 110,
  }) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return '';
    }
    final direct = tryParseDocumentMap(rawContent);
    if (direct == null && _looksLikeDocumentJsonPayload(rawContent.trim())) {
      return _truncateSnippet(
        _extractInsertTextFromMalformedDocumentPayload(rawContent.trim()),
        maxLength: maxLength,
      );
    }
    final parsed = direct ?? tryParseDocumentMap(fromMarkdown(rawContent));
    if (parsed == null) {
      return '';
    }

    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final candidateBlockTexts = <String>[];
    _collectMatchingBlockSnippets(
      children,
      normalizedTargetKey,
      candidateBlockTexts,
    );

    for (final blockPlain in candidateBlockTexts) {
      final subLines = blockPlain
          .split('\n')
          .map((String l) => l.trim())
          .where((String l) => l.isNotEmpty);
      for (final subLine in subLines) {
        if (subLine
            .replaceAll(_multiWhitespaceRe, ' ')
            .toLowerCase()
            .contains(normalizedTargetKey)) {
          return _truncateSnippet(subLine, maxLength: maxLength);
        }
      }
      final truncated = _truncateSnippet(blockPlain, maxLength: maxLength);
      if (truncated.isNotEmpty) {
        return truncated;
      }
    }

    return _truncateSnippet(
      _plainTextFromDocumentMap(parsed),
      maxLength: maxLength,
    );
  }

  static void _collectMatchingBlockSnippets(
    List<Map<String, dynamic>> nodes,
    String normalizedTargetKey,
    List<String> out,
  ) {
    for (final node in nodes) {
      final type = node['type'] as String? ?? '';
      if (type == codeBlockType || type == malformedRecoveryBlockType) continue;
      final ops = _nodeDeltaOps(node);
      final links = <ParsedNoteInternalLink>[];
      _collectLinksFromNodeDelta(ops, links);
      if (links.any((l) => l.normalizedKey == normalizedTargetKey)) {
        final plain = _deltaPlainText(ops).trim();
        if (plain.isNotEmpty) {
          out.add(plain);
        }
      }
      final children = _nodeChildren(node);
      if (children.isNotEmpty) {
        _collectMatchingBlockSnippets(children, normalizedTargetKey, out);
      }
    }
  }

  static String _truncateSnippet(String raw, {required int maxLength}) {
    final collapsed = raw.replaceAll(_multiWhitespaceRe, ' ').trim();
    if (collapsed.isEmpty) return '';
    if (collapsed.length <= maxLength) return collapsed;
    final limit = maxLength <= 3 ? maxLength : maxLength - 3;
    return '${collapsed.substring(0, limit).trimRight()}...';
  }

  /// Toggles the 0-based [checklistIndex]-th `todo_list` block in canonical
  /// AppFlowy Document JSON (or legacy Markdown normalized into canonical JSON),
  /// preserving all inline delta formatting, nested lists, tables, code blocks,
  /// and document attributes.
  static ({String content, bool checked})? toggleChecklistAtIndex(
    String? rawContent,
    int checklistIndex,
  ) {
    if (rawContent == null || checklistIndex < 0) return null;
    final direct = tryParseDocumentMap(rawContent);
    if (direct == null && _looksLikeDocumentJsonPayload(rawContent.trim())) {
      return null;
    }
    final parsed = direct ?? tryParseDocumentMap(fromMarkdown(rawContent));
    if (parsed == null) {
      return null;
    }

    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final counter = _Counter();
    final toggledChecked = _toggleTodoAtDepthFirstIndex(
      children,
      checklistIndex,
      counter,
    );
    if (toggledChecked == null) {
      return null;
    }
    return (content: jsonEncode(parsed), checked: toggledChecked);
  }

  static bool? _toggleTodoAtDepthFirstIndex(
    List<Map<String, dynamic>> nodes,
    int targetIndex,
    _Counter counter,
  ) {
    for (final node in nodes) {
      if (node['type'] == todoListType) {
        if (counter.value == targetIndex) {
          final data = (node['data'] as Map<String, dynamic>?) ??
              <String, dynamic>{'delta': <Map<String, dynamic>>[]};
          final nextChecked = !(data['checked'] == true);
          data['checked'] = nextChecked;
          node['data'] = data;
          return nextChecked;
        }
        counter.value += 1;
      }
      final childrenRaw = node['children'];
      if (childrenRaw is List && childrenRaw.isNotEmpty) {
        final hit = _toggleTodoAtDepthFirstIndex(
          childrenRaw.cast<Map<String, dynamic>>(),
          targetIndex,
          counter,
        );
        if (hit != null) return hit;
      }
    }
    return null;
  }

  static const Set<String> _supportedBlockNodeTypes = <String>{
    pageNodeType,
    paragraphType,
    headingType,
    bulletedListType,
    numberedListType,
    todoListType,
    quoteType,
    dividerType,
    codeBlockType,
    tableType,
    tableCellType,
  };

  static const Set<String> _supportedInlineAttributeKeys = <String>{
    'bold',
    'italic',
    'underline',
    'strikethrough',
    'code',
    'href',
    internalLinkAttributeKey,
  };

  static final RegExp _markdownImageRe = RegExp(r'!\[[^\]]*\]\([^)]+\)');
  static final RegExp _htmlBlockLineRe = RegExp(
    r'^ {0,3}(?:<!--|</?([a-zA-Z][a-zA-Z0-9-]*)(?:\s[^>]*)?/?>)',
  );
  static final RegExp _footnoteDefRe = RegExp(r'^\s*\[\^[^\]\s]+\]:');

  /// Inspects raw note content for canonical AppFlowy Document JSON validity,
  /// malformed document JSON payloads, or unsupported node/Markdown constructs.
  static NoteDocumentInspection inspectContent(String? rawContent) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return NoteDocumentInspection(format: NoteDocumentFormatKind.blank);
    }

    final parsed = tryParseDocumentMap(rawContent);
    if (parsed != null) {
      final unsupportedNodes = <String>{};
      final unsupportedAttrs = <String>{};
      final issues = <String>[];
      var hasRecoveredMalformedPayload = false;
      final page = parsed[rootDocumentKey] as Map<String, dynamic>;
      _inspectDocumentNode(
        page,
        unsupportedNodes: unsupportedNodes,
        unsupportedAttrs: unsupportedAttrs,
        issues: issues,
        onMalformedRecoveryNode: () => hasRecoveredMalformedPayload = true,
      );
      if (unsupportedNodes.isEmpty &&
          unsupportedAttrs.isEmpty &&
          issues.isEmpty &&
          !hasRecoveredMalformedPayload) {
        return NoteDocumentInspection(
          format: NoteDocumentFormatKind.canonicalJson,
        );
      }
      return NoteDocumentInspection(
        format: NoteDocumentFormatKind.canonicalJsonWithUnsupportedContent,
        unsupportedNodeTypes: unsupportedNodes.toList()..sort(),
        unsupportedAttributes: unsupportedAttrs.toList()..sort(),
        issues: issues,
        hasRecoveredMalformedPayload: hasRecoveredMalformedPayload,
      );
    }

    final trimmed = rawContent.trim();
    if (_looksLikeDocumentJsonPayload(trimmed)) {
      final issues = _diagnoseMalformedDocumentJson(trimmed);
      return NoteDocumentInspection(
        format: NoteDocumentFormatKind.malformedDocumentJson,
        issues: issues,
      );
    }

    final unsupportedMarkdown =
        _detectUnsupportedMarkdownConstructs(rawContent);
    return NoteDocumentInspection(
      format: NoteDocumentFormatKind.legacyMarkdown,
      unsupportedMarkdownConstructs: unsupportedMarkdown,
    );
  }

  static void _inspectDocumentNode(
    Map<String, dynamic> node, {
    required Set<String> unsupportedNodes,
    required Set<String> unsupportedAttrs,
    required List<String> issues,
    required void Function() onMalformedRecoveryNode,
  }) {
    final type = node['type'] as String? ?? '';
    if (type == malformedRecoveryBlockType) {
      onMalformedRecoveryNode();
      issues
          .add('Original unparsed note payload preserved safely for recovery.');
    } else if (!_supportedBlockNodeTypes.contains(type)) {
      unsupportedNodes.add(type);
      issues.add('Unsupported AppFlowy block type "$type".');
    }

    final data = _nodeData(node);
    if (type == headingType) {
      final rawLevel = data['level'];
      if (rawLevel is! int || rawLevel < 1 || rawLevel > 3) {
        issues.add(
          'Heading level $rawLevel is outside Daywell supported range H1..H3.',
        );
      }
    }

    for (final op in _nodeDeltaOps(node)) {
      final attrs = op['attributes'];
      if (attrs is Map) {
        for (final key in attrs.keys) {
          if (key is String && !_supportedInlineAttributeKeys.contains(key)) {
            unsupportedAttrs.add(key);
            issues.add('Unsupported inline attribute "$key".');
          }
        }
      }
    }

    for (final child in _nodeChildren(node)) {
      _inspectDocumentNode(
        child,
        unsupportedNodes: unsupportedNodes,
        unsupportedAttrs: unsupportedAttrs,
        issues: issues,
        onMalformedRecoveryNode: onMalformedRecoveryNode,
      );
    }
  }

  static bool _looksLikeDocumentJsonPayload(String trimmed) {
    if (!trimmed.startsWith('{')) return false;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return decoded.containsKey(rootDocumentKey) ||
            (decoded['type'] == pageNodeType &&
                decoded.containsKey('children'));
      }
    } catch (_) {
      return trimmed.contains('"document"') ||
          (trimmed.contains('"type"') && trimmed.contains('"children"'));
    }
    return false;
  }

  static List<String> _diagnoseMalformedDocumentJson(String trimmed) {
    final issues = <String>[];
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (e) {
      issues.add('Invalid AppFlowy document JSON syntax: ${e.message}');
      return issues;
    }
    if (decoded is! Map) {
      issues.add('AppFlowy document root must be a JSON object.');
      return issues;
    }
    final rawDoc = decoded[rootDocumentKey];
    if (rawDoc is! Map) {
      issues.add('Missing or non-object "document" root key.');
      return issues;
    }
    if (rawDoc['type'] != pageNodeType) {
      issues.add(
        'Document root type must be "$pageNodeType" (got ${rawDoc['type']}).',
      );
    }
    final rawChildren = rawDoc['children'];
    if (rawChildren is! List) {
      issues.add('Document "children" field must be a JSON array.');
      return issues;
    }
    for (var i = 0; i < rawChildren.length; i++) {
      if (_normalizeValidNodeMap(rawChildren[i]) == null) {
        issues.add('Invalid child node structure at children[$i].');
      }
    }
    if (issues.isEmpty) {
      issues.add('Malformed AppFlowy document structure.');
    }
    return issues;
  }

  static List<String> _detectUnsupportedMarkdownConstructs(String markdown) {
    final found = <String>{};
    final lf = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = lf.split('\n');
    String? fenceChar;
    var fenceLen = 0;

    for (final line in lines) {
      if (fenceChar == null) {
        final fenceMatch = _fenceOpenRe.firstMatch(line);
        if (fenceMatch != null) {
          final marker = fenceMatch.group(1)!;
          final rest = fenceMatch.group(2) ?? '';
          if (marker[0] != '`' || !rest.contains('`')) {
            fenceChar = marker[0];
            fenceLen = marker.length;
            continue;
          }
        }
        if (_clampH4H6Re.hasMatch(line)) {
          found.add('headings_h4_to_h6');
        }
        if (_markdownImageRe.hasMatch(line)) {
          found.add('images');
        }
        final htmlMatch = _htmlBlockLineRe.firstMatch(line);
        if (htmlMatch != null) {
          final tagName = htmlMatch.group(1)?.toLowerCase();
          if (tagName != 'u') {
            found.add('raw_html_block');
          }
        }
        if (_footnoteDefRe.hasMatch(line)) {
          found.add('footnotes');
        }
      } else {
        final closeRe = RegExp('^ {0,3}$fenceChar{$fenceLen,}\\s*\$');
        if (closeRe.hasMatch(line)) {
          fenceChar = null;
          fenceLen = 0;
        }
      }
    }
    return found.toList()..sort();
  }

  /// Extracts ordered checklist item states (`index`, `checked`, `text`,
  /// `indentLevel`) from canonical AppFlowy Document JSON (or legacy Markdown
  /// normalized via [fromMarkdown]).
  static NoteChecklistSummary inspectChecklists(String? rawContent) {
    if (rawContent == null || rawContent.trim().isEmpty) {
      return const NoteChecklistSummary();
    }
    final direct = tryParseDocumentMap(rawContent);
    if (direct == null && _looksLikeDocumentJsonPayload(rawContent.trim())) {
      return const NoteChecklistSummary();
    }
    final parsed = direct ?? tryParseDocumentMap(fromMarkdown(rawContent));
    if (parsed == null) {
      return const NoteChecklistSummary();
    }

    final page = parsed[rootDocumentKey] as Map<String, dynamic>;
    final children =
        (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
    final items = <NoteChecklistItemState>[];
    _collectChecklistsFromNodes(children, items, indentLevel: 0);
    return NoteChecklistSummary(
      items: List<NoteChecklistItemState>.unmodifiable(items),
    );
  }

  static void _collectChecklistsFromNodes(
    List<Map<String, dynamic>> nodes,
    List<NoteChecklistItemState> out, {
    required int indentLevel,
  }) {
    for (final node in nodes) {
      final type = node['type'] as String? ?? '';
      final children = _nodeChildren(node);
      if (type == todoListType) {
        final data = _nodeData(node);
        out.add(
          NoteChecklistItemState(
            index: out.length,
            checked: data['checked'] == true,
            text: _deltaPlainText(_nodeDeltaOps(node)),
            indentLevel: indentLevel,
          ),
        );
      }
      if (children.isNotEmpty) {
        final nextIndent = type == pageNodeType ? indentLevel : indentLevel + 1;
        _collectChecklistsFromNodes(
          children,
          out,
          indentLevel: nextIndent,
        );
      }
    }
  }
}

enum _ListContextType { none, unordered, ordered }

class _Counter {
  int value = 0;
}

class _PureInternalLinkInlineSyntax extends md.InlineSyntax {
  _PureInternalLinkInlineSyntax() : super(r'\[\[([^\]\r\n]+?)\]\]');

  @override
  bool tryMatch(md.InlineParser parser, [int? startMatchPos]) {
    final pos = startMatchPos ?? parser.pos;
    final startMatch = pattern.matchAsPrefix(parser.source, pos);
    if (startMatch == null) {
      return false;
    }
    final inner = startMatch.group(1) ?? '';
    if (inner.contains('[[') || inner.trim().isEmpty) {
      return false;
    }
    return super.tryMatch(parser, startMatchPos);
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final inner = match.group(1) ?? '';
    final trimmed = inner.trim();
    if (inner.contains('[[') || trimmed.isEmpty) {
      parser.addNode(md.Text(match.group(0) ?? ''));
      return true;
    }
    final element = md.Element(
      'daywell-internal-link',
      <md.Node>[md.Text(trimmed)],
    );
    element.attributes['data-target-title'] = trimmed;
    parser.addNode(element);
    return true;
  }
}

class _PureUnderlineInlineSyntax extends md.InlineSyntax {
  _PureUnderlineInlineSyntax() : super(r'<u>(.*?)</u>');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final text = match.group(1) ?? '';
    final nestedNodes = md.InlineParser(text, parser.document).parse();
    parser.addNode(md.Element('u', nestedNodes));
    return true;
  }
}

class _PureDeltaBuilder implements md.NodeVisitor {
  final List<Map<String, dynamic>> ops = <Map<String, dynamic>>[];
  final Map<String, dynamic> _attributes = <String, dynamic>{};

  void visitAll(List<md.Node> nodes) {
    for (final node in nodes) {
      node.accept(this);
    }
  }

  @override
  bool visitElementBefore(md.Element element) {
    if (element.tag == 'br') {
      ops.add(const <String, dynamic>{'insert': '\n'});
      return false;
    }
    if (element.tag == 'img') {
      ops.add(<String, dynamic>{
        'insert': NoteDocumentCodec._formatImageFallbackText(element),
      });
      return false;
    }
    if (element.tag == 'p' && ops.isNotEmpty) {
      final lastInsert = ops.last['insert'] as String? ?? '';
      if (!lastInsert.endsWith('\n')) {
        ops.add(const <String, dynamic>{'insert': '\n'});
      }
    }
    _addAttributeKey(element);
    return true;
  }

  @override
  void visitElementAfter(md.Element element) {
    if (element.tag == 'br') return;
    _removeAttributeKey(element);
  }

  @override
  void visitText(md.Text text) {
    if (text.text.isEmpty) return;
    final decoded = _attributes['code'] == true
        ? text.text
        : _decodeHtmlEntities(text.text);
    ops.add(<String, dynamic>{
      'insert': decoded,
      if (_attributes.isNotEmpty)
        'attributes': <String, dynamic>{..._attributes},
    });
  }

  static String _decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    return input
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
  }

  void _addAttributeKey(md.Element element) {
    switch (element.tag) {
      case 'strong':
        _attributes['bold'] = true;
        break;
      case 'em':
        _attributes['italic'] = true;
        break;
      case 'code':
        _attributes['code'] = true;
        break;
      case 'del':
        _attributes['strikethrough'] = true;
        break;
      case 'a':
        final safeHref =
            NoteDocumentCodec.sanitizeUrl(element.attributes['href']);
        if (safeHref != null) {
          _attributes['href'] = safeHref;
        }
        break;
      case 'u':
        _attributes['underline'] = true;
        break;
      case 'daywell-internal-link':
        final rawTarget =
            element.attributes['data-target-title'] ?? element.textContent;
        final target = rawTarget.trim();
        if (target.isNotEmpty) {
          _attributes[NoteDocumentCodec.internalLinkAttributeKey] = target;
        }
        break;
      default:
        break;
    }
  }

  void _removeAttributeKey(md.Element element) {
    switch (element.tag) {
      case 'strong':
        _attributes.remove('bold');
        break;
      case 'em':
        _attributes.remove('italic');
        break;
      case 'code':
        _attributes.remove('code');
        break;
      case 'del':
        _attributes.remove('strikethrough');
        break;
      case 'a':
        _attributes.remove('href');
        break;
      case 'u':
        _attributes.remove('underline');
        break;
      case 'daywell-internal-link':
        _attributes.remove(NoteDocumentCodec.internalLinkAttributeKey);
        break;
      default:
        break;
    }
  }
}
