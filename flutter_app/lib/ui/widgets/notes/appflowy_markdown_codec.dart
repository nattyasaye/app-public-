import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../../../domain/notes/note_links.dart';
import '../constants/daywell_icon_size.dart';

/// Custom [LocalizationsDelegate] wrapping [AppFlowyEditorLocalizations].
///
/// Preserves Daywell's supported locales (`en_US` and `am_ET`) while falling
/// back cleanly to English strings for untranslated AppFlowy Editor labels
/// such as `am` instead of failing localization resolution.
class DaywellAppFlowyEditorLocalizationsDelegate
    extends LocalizationsDelegate<AppFlowyEditorLocalizations> {
  const DaywellAppFlowyEditorLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return locale.languageCode == 'en' ||
        locale.languageCode == 'am' ||
        AppFlowyEditorLocalizations.delegate.isSupported(locale);
  }

  @override
  Future<AppFlowyEditorLocalizations> load(Locale locale) {
    if (AppFlowyEditorLocalizations.delegate.isSupported(locale)) {
      return AppFlowyEditorLocalizations.delegate.load(locale);
    }
    return AppFlowyEditorLocalizations.load(const Locale('en'));
  }

  @override
  bool shouldReload(
    covariant LocalizationsDelegate<AppFlowyEditorLocalizations> old,
  ) {
    return false;
  }
}

/// Daywell canonical theme and block component builder helpers for [AppFlowyEditor].
///
/// Derives all colors, typography, and spacing strictly from [DaywellTheme],
/// [DaywellTypography], [DaywellSemanticColors], and [SharedDesignTokens].
class DaywellAppFlowyTheme {
  const DaywellAppFlowyTheme._();

  static EditorStyle buildEditorStyle(
    BuildContext context, {
    EdgeInsets? padding,
    double? maxWidth,
    TextSpanDecoratorForAttribute? textSpanDecorator,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final colors = context.daywellColors;

    final textScaler = MediaQuery.textScalerOf(context);
    final rawBodyStyle = DaywellTypography.fromToken(
      SharedDesignTokens.typeBody,
      color: colors.textPrimary,
    );
    final scaledBodyFontSize = textScaler.scale(
      rawBodyStyle.fontSize ?? SharedDesignTokens.typeBody.fontSize,
    );
    final bodyStyle = rawBodyStyle.copyWith(
      fontSize: scaledBodyFontSize,
      height: 1.55,
    );
    final monoStyle = DaywellTypography.mono(color: colors.textPrimary)
        .copyWith(backgroundColor: colors.surfaceSubtle, height: 1.5);

    // AppFlowy's PageBlockComponent applies editorStyle.padding to every
    // top-level block item, so keep its default padding horizontal-only and
    // let each block's own configuration control vertical spacing.
    const defaultPadding = EdgeInsets.symmetric(
      horizontal: SharedDesignTokens.spacingMd + SharedDesignTokens.spacingXs,
    );

    return EditorStyle.mobile(
      padding: padding ?? defaultPadding,
      maxWidth: maxWidth ?? SharedDesignTokens.breakpointMaxContentWidth,
      cursorColor: colorScheme.primary,
      dragHandleColor: colorScheme.primary,
      selectionColor: colorScheme.primary.withValues(alpha: 0.22),
      textSpanDecorator: textSpanDecorator,
      textStyleConfiguration: TextStyleConfiguration(
        text: bodyStyle,
        bold: bodyStyle.copyWith(fontWeight: FontWeight.w700),
        italic: bodyStyle.copyWith(fontStyle: FontStyle.italic),
        underline: bodyStyle.copyWith(decoration: TextDecoration.underline),
        strikethrough: bodyStyle.copyWith(
          decoration: TextDecoration.lineThrough,
          color: colors.textMuted,
        ),
        href: bodyStyle.copyWith(
          color: colorScheme.primary,
          decoration: TextDecoration.underline,
          decorationColor: colorScheme.primary.withValues(alpha: 0.45),
        ),
        code: monoStyle,
        autoComplete: bodyStyle.copyWith(color: colors.textMuted),
      ),
    );
  }

  static BlockComponentBuilder buildUnsupportedBlockBuilder(
    BuildContext context,
  ) {
    final colors = context.daywellColors;
    return _DaywellUnsupportedBlockComponentBuilder(
      backgroundColor: colors.warningContainer.withValues(alpha: 0.4),
      borderColor: colors.warning.withValues(alpha: 0.45),
      badgeColor: colors.onWarningContainer,
      bodyStyle: DaywellTypography.fromToken(
        SharedDesignTokens.typeBodyCompact,
        color: colors.textPrimary,
      ),
      mutedStyle: DaywellTypography.fromToken(
        SharedDesignTokens.typeBodyCompact,
        color: colors.textMuted,
      ),
      captionStyle: DaywellTypography.caption(color: colors.onWarningContainer)
          .copyWith(fontWeight: FontWeight.w600),
    );
  }

  static Map<String, BlockComponentBuilder> buildBlockComponentBuilders(
    BuildContext context, {
    void Function(Node node)? onToggleTodo,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final colors = context.daywellColors;

    TextStyle headingStyleForLevel(int level) {
      switch (level) {
        case 1:
          return DaywellTypography.fromToken(
            SharedDesignTokens.typeDisplay,
            color: colors.textPrimary,
          );
        case 2:
          return DaywellTypography.fromToken(
            SharedDesignTokens.typeHeading,
            color: colors.textPrimary,
          );
        case 3:
        default:
          return DaywellTypography.fromToken(
            SharedDesignTokens.typeTitle,
            color: colors.textPrimary,
          );
      }
    }

    final codeBlockBuilder = _DaywellCodeBlockComponentBuilder(
      configuration: standardBlockComponentConfiguration.copyWith(
        padding: (Node node) => const EdgeInsets.symmetric(
          vertical: SharedDesignTokens.spacingSm,
        ),
      ),
      backgroundColor: colors.surfaceSubtle,
      borderColor: colors.divider,
      textStyle: DaywellTypography.mono(
        color: colors.textPrimary,
      ).copyWith(height: 1.5),
    );

    final bodyStyle = DaywellTypography.fromToken(
      SharedDesignTokens.typeBody,
      color: colors.textPrimary,
    ).copyWith(height: 1.55);

    return <String, BlockComponentBuilder>{
      ...standardBlockComponentBuilderMap,
      HeadingBlockKeys.type: HeadingBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) {
            final isFirstTopLevelBlock =
                node.path.length == 1 && node.path.first == 0;
            final level =
                (node.attributes[HeadingBlockKeys.level] as int?) ?? 1;
            if (isFirstTopLevelBlock) {
              return const EdgeInsets.only(
                top: SharedDesignTokens.spacingXs,
                bottom: SharedDesignTokens.spacingXs,
              );
            }
            if (level <= 1) {
              return const EdgeInsets.only(
                top:
                    SharedDesignTokens.spacingMd + SharedDesignTokens.spacingXs,
                bottom: SharedDesignTokens.spacingXs,
              );
            }
            if (level == 2) {
              return const EdgeInsets.only(
                top: SharedDesignTokens.spacingMd,
                bottom: SharedDesignTokens.spacingXs,
              );
            }
            return const EdgeInsets.only(
              top: SharedDesignTokens.spacingCompact,
              bottom: SharedDesignTokens.spacingXs,
            );
          },
          placeholderText: (Node node) =>
              'Heading ${node.attributes[HeadingBlockKeys.level] ?? 1}',
        ),
        textStyleBuilder: headingStyleForLevel,
      ),
      BulletedListBlockKeys.type: BulletedListBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: 3.0,
          ),
          placeholderText: (Node node) => 'List',
        ),
        iconBuilder: (BuildContext ctx, Node node) {
          final scaledBulletStyle = bodyStyle.copyWith(
            fontSize: MediaQuery.textScalerOf(ctx).scale(
              bodyStyle.fontSize ?? SharedDesignTokens.typeBody.fontSize,
            ),
          );
          final lineHeight = DaywellNoteBlockMetrics.firstLineHeight(
            ctx,
            scaledBulletStyle,
          );
          final leadingWidth =
              DaywellNoteBlockMetrics.listLeadingWidth(ctx, bodyStyle);
          final iconSize =
              DaywellNoteBlockMetrics.checkboxIconSize(ctx, bodyStyle);
          final depth = _listNestingDepth(node);
          final markerSize = depth % 3 == 2 ? 5.0 : 6.0;
          final palette = ctx.daywellColors;
          final markerColor = palette.textSecondary;
          final BoxDecoration decoration;
          if (depth % 3 == 0) {
            decoration = BoxDecoration(
              color: markerColor,
              shape: BoxShape.circle,
            );
          } else if (depth % 3 == 1) {
            decoration = BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: markerColor,
                width: 1.4,
              ),
            );
          } else {
            decoration = BoxDecoration(
              color: markerColor,
              borderRadius: BorderRadius.circular(1.5),
            );
          }
          return SizedBox(
            width: leadingWidth,
            height: lineHeight,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: (iconSize - markerSize) / 2.0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  width: markerSize,
                  height: markerSize,
                  decoration: decoration,
                ),
              ),
            ),
          );
        },
      ),
      NumberedListBlockKeys.type: _DaywellNumberedListBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: 3.0,
          ),
          placeholderText: (Node node) => 'List',
        ),
      ),
      DividerBlockKeys.type: DividerBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: SharedDesignTokens.spacingCompact,
          ),
        ),
        lineColor: colors.divider,
      ),
      QuoteBlockKeys.type: QuoteBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: SharedDesignTokens.spacingSm,
          ),
          placeholderText: (Node node) => 'Quote',
        ),
        iconBuilder: (BuildContext ctx, Node node) {
          return Container(
            width: 3,
            margin: const EdgeInsets.only(
              top: 2,
              bottom: 2,
              right: SharedDesignTokens.spacingCompact,
            ),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            ),
          );
        },
      ),
      TodoListBlockKeys.type: _DaywellTodoListBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: 2.0,
          ),
          placeholderText: (Node node) => 'To-do',
        ),
        onToggleTodo: onToggleTodo,
      ),
      TableBlockKeys.type: TableBlockComponentBuilder(
        tableStyle: TableStyle(
          borderColor: colors.divider,
          borderHoverColor: colorScheme.primary,
        ),
      ),
      DaywellAppFlowyMarkdownCodec.codeBlockType: codeBlockBuilder,
      // Enforce Daywell's offline non-image contract: never inherit AppFlowy's
      // built-in ImageBlockComponentBuilder (which fetches remote URLs).
      ImageBlockKeys.type: buildUnsupportedBlockBuilder(context),
    };
  }
}

/// Pure layout metric helpers shared by checklist and list block components
/// so leading markers align optically with the first line of text at every
/// accessibility text scale and share one consistent text start column.
class DaywellNoteBlockMetrics {
  const DaywellNoteBlockMetrics._();

  /// Minimum interactive height for checklist checkbox hit targets without
  /// bloating consecutive single-line rows to Material's 48dp padded height.
  static const double minCheckboxTouchHeight = 32.0;

  static double firstLineHeight(
    BuildContext context,
    TextStyle baseTextStyle,
  ) {
    final baseFontSize =
        baseTextStyle.fontSize ?? SharedDesignTokens.typeBody.fontSize;
    // AppFlowyRichText renders a Flutter RichText widget using the default
    // TextScaler.noScaling (scaling is applied directly to baseTextStyle in
    // DaywellAppFlowyTheme.buildEditorStyle), so measure with noScaling to
    // match the exact rendered first-line glyph height at every text scale.
    final painter = TextPainter(
      text: TextSpan(
        text: 'Ag',
        style: TextStyle(
          fontSize: baseFontSize,
          fontFamily: baseTextStyle.fontFamily,
          fontFamilyFallback: baseTextStyle.fontFamilyFallback,
          fontWeight: baseTextStyle.fontWeight,
        ),
      ),
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  static double checkboxIconSize(
    BuildContext context,
    TextStyle baseTextStyle,
  ) {
    final baseFontSize =
        baseTextStyle.fontSize ?? SharedDesignTokens.typeBody.fontSize;
    final scaledFontSize = MediaQuery.textScalerOf(context).scale(baseFontSize);
    final scaleRatio = (scaledFontSize / baseFontSize).clamp(1.0, 1.3);
    return DaywellIconSize.md * scaleRatio;
  }

  static double listLeadingWidth(
    BuildContext context,
    TextStyle baseTextStyle,
  ) {
    return checkboxIconSize(context, baseTextStyle) +
        SharedDesignTokens.spacingSm;
  }

  static TextStyle numberedMarkerTextStyle(
    BuildContext context,
    TextStyle baseTextStyle, {
    required Color color,
  }) {
    final resolvedFontSize = baseTextStyle.fontSize ??
        MediaQuery.textScalerOf(context).scale(
          SharedDesignTokens.typeBody.fontSize,
        );
    return baseTextStyle.copyWith(
      fontSize: resolvedFontSize,
      color: color,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }

  static double measureNumberedMarkerWidth(
    BuildContext context, {
    required int maxNumber,
    required TextStyle numberTextStyle,
    TextDirection? textDirection,
  }) {
    final normalizedMax = math.max(1, maxNumber.abs());
    final digitCount = normalizedMax.toString().length;
    final probes = <String>['${'8' * digitCount}.', '$normalizedMax.'];
    final direction =
        textDirection ?? Directionality.maybeOf(context) ?? TextDirection.ltr;
    var maxWidth = 0.0;
    for (final probe in probes) {
      final painter = TextPainter(
        text: TextSpan(
          text: probe,
          style: numberTextStyle,
        ),
        textDirection: direction,
        textScaler: TextScaler.noScaling,
        maxLines: 1,
      )..layout();
      if (painter.width > maxWidth) {
        maxWidth = painter.width;
      }
      painter.dispose();
    }
    return maxWidth;
  }

  static double numberedListSlotWidth(
    BuildContext context,
    TextStyle baseTextStyle, {
    required int maxNumber,
    required TextStyle numberTextStyle,
    TextDirection? textDirection,
  }) {
    return math.max(
      checkboxIconSize(context, baseTextStyle),
      measureNumberedMarkerWidth(
        context,
        maxNumber: maxNumber,
        numberTextStyle: numberTextStyle,
        textDirection: textDirection,
      ),
    );
  }

  static double numberedListLeadingWidth(
    BuildContext context,
    TextStyle baseTextStyle, {
    required int maxNumber,
    required TextStyle numberTextStyle,
    TextDirection? textDirection,
  }) {
    return numberedListSlotWidth(
          context,
          baseTextStyle,
          maxNumber: maxNumber,
          numberTextStyle: numberTextStyle,
          textDirection: textDirection,
        ) +
        SharedDesignTokens.spacingSm;
  }
}

bool _isListBlockType(String type) {
  return type == BulletedListBlockKeys.type ||
      type == NumberedListBlockKeys.type ||
      type == TodoListBlockKeys.type;
}

int _listNestingDepth(Node node) {
  var depth = 0;
  var current = node.parent;
  while (current != null && _isListBlockType(current.type)) {
    depth++;
    current = current.parent;
  }
  return depth;
}

({int number, int maxNumber}) _resolveNumberedListRun(Node targetNode) {
  final parent = targetNode.parent;
  if (parent == null) {
    final explicit = targetNode.attributes[NumberedListBlockKeys.number];
    final resolved = explicit is int && explicit > 0 ? explicit : 1;
    return (number: resolved, maxNumber: resolved);
  }

  Node firstInRun = targetNode;
  while (firstInRun.previous != null &&
      firstInRun.previous!.type == NumberedListBlockKeys.type) {
    firstInRun = firstInRun.previous!;
  }

  var nextFallback = 1;
  var resolvedTargetNumber = 1;
  var maxRunNumber = 1;
  Node? cursor = firstInRun;
  while (cursor != null && cursor.type == NumberedListBlockKeys.type) {
    final raw = cursor.attributes[NumberedListBlockKeys.number];
    final currentNumber = raw is int && raw > 0 ? raw : nextFallback;
    if (identical(cursor, targetNode)) {
      resolvedTargetNumber = currentNumber;
    }
    if (currentNumber > maxRunNumber) {
      maxRunNumber = currentNumber;
    }
    nextFallback = currentNumber + 1;
    cursor = cursor.next;
  }

  return (number: resolvedTargetNumber, maxNumber: maxRunNumber);
}

TextSpan _applyTextStylePreservingWidgets(TextSpan span, TextStyle style) {
  final mergedStyle = span.style == null ? style : span.style!.merge(style);
  final children = span.children;
  if (children == null || children.isEmpty) {
    return TextSpan(
      text: span.text,
      style: mergedStyle,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: span.semanticsLabel,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }
  return TextSpan(
    text: span.text,
    style: mergedStyle,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: span.semanticsLabel,
    locale: span.locale,
    spellOut: span.spellOut,
    children: children.map((InlineSpan child) {
      if (child is TextSpan) {
        return _applyTextStylePreservingWidgets(child, style);
      }
      return child;
    }).toList(),
  );
}

class _DaywellTodoListBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellTodoListBlockComponentBuilder({
    super.configuration,
    this.onToggleTodo,
  });

  final void Function(Node node)? onToggleTodo;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellTodoListBlockComponentWidget(
      key: node.key,
      node: node,
      onToggleTodo: onToggleTodo,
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
  BlockComponentValidate get validate => (Node node) => node.delta != null;
}

class _DaywellTodoListBlockComponentWidget
    extends BlockComponentStatefulWidget {
  const _DaywellTodoListBlockComponentWidget({
    super.key,
    required super.node,
    this.onToggleTodo,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final void Function(Node node)? onToggleTodo;

  @override
  State<_DaywellTodoListBlockComponentWidget> createState() =>
      _DaywellTodoListBlockComponentWidgetState();
}

class _DaywellTodoListBlockComponentWidgetState
    extends State<_DaywellTodoListBlockComponentWidget>
    with
        SelectableMixin,
        DefaultSelectableMixin,
        BlockComponentConfigurable,
        BlockComponentBackgroundColorMixin,
        NestedBlockComponentStatefulWidgetMixin,
        BlockComponentTextDirectionMixin,
        BlockComponentAlignMixin {
  @override
  final GlobalKey forwardKey = GlobalKey(debugLabel: 'daywell_todo_rich_text');

  late final FocusNode _checkboxFocusNode = FocusNode(canRequestFocus: false);

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: TodoListBlockKeys.type,
  );

  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  @override
  void dispose() {
    _checkboxFocusNode.dispose();
    super.dispose();
  }

  void _handleCheckboxPressed() {
    if (widget.onToggleTodo != null) {
      widget.onToggleTodo!(node);
      return;
    }
    if (editorState.isDisposed) {
      return;
    }
    final currentChecked = node.attributes[TodoListBlockKeys.checked] == true;
    final tx = editorState.transaction;
    tx.updateNode(
      node,
      <String, dynamic>{TodoListBlockKeys.checked: !currentChecked},
    );
    final wasEditable = editorState.editable;
    if (!wasEditable) {
      tx.afterSelection = null;
      editorState.editable = true;
    } else if (editorState.selection != null) {
      tx.afterSelection = editorState.selection;
    }
    try {
      unawaited(
        editorState.apply(
          tx,
          withUpdateSelection: wasEditable,
        ),
      );
    } finally {
      if (!wasEditable && !editorState.isDisposed) {
        editorState.editable = false;
      }
    }
  }

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final isChecked = node.attributes[TodoListBlockKeys.checked] == true;
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );
    final plainLabel = (node.delta?.toPlainText() ?? '').trim();
    final semanticsLabel = isChecked
        ? (plainLabel.isNotEmpty
            ? 'Mark item incomplete: $plainLabel'
            : 'Mark item incomplete')
        : (plainLabel.isNotEmpty
            ? 'Mark item complete: $plainLabel'
            : 'Mark item complete');

    final checkedIconColor = Theme.of(context).colorScheme.primary;
    final colors = context.daywellColors;
    final mutedColor = colors.textMuted;
    final baseTextStyle = editorState.editorStyle.textStyleConfiguration.text;
    final firstLineHeight =
        DaywellNoteBlockMetrics.firstLineHeight(context, baseTextStyle);
    final iconSize =
        DaywellNoteBlockMetrics.checkboxIconSize(context, baseTextStyle);
    final leadingWidth =
        DaywellNoteBlockMetrics.listLeadingWidth(context, baseTextStyle);
    final checkboxTouchHeight = math.max(
      DaywellNoteBlockMetrics.minCheckboxTouchHeight,
      firstLineHeight,
    );
    final textVerticalInset = math.max(
      0.0,
      (checkboxTouchHeight - firstLineHeight) / 2.0,
    );

    Widget child = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: leadingWidth,
          height: checkboxTouchHeight,
          child: Tooltip(
            message: isChecked ? 'Mark item incomplete' : 'Mark item complete',
            child: Semantics(
              button: true,
              checked: isChecked,
              label: semanticsLabel,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  focusNode: _checkboxFocusNode,
                  canRequestFocus: false,
                  onTap: _handleCheckboxPressed,
                  borderRadius: BorderRadius.circular(
                    SharedDesignTokens.radiusSm,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Icon(
                      isChecked
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: iconSize,
                      color: isChecked ? checkedIconColor : mutedColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: textVerticalInset),
            child: AppFlowyRichText(
              key: forwardKey,
              delegate: this,
              node: widget.node,
              editorState: editorState,
              textAlign: alignment?.toTextAlign ?? textAlign,
              placeholderText: configuration.placeholderText(widget.node),
              textSpanDecorator: (TextSpan textSpan) {
                if (!isChecked) return textSpan;
                return _applyTextStylePreservingWidgets(
                  textSpan,
                  TextStyle(
                    color: mutedColor,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: mutedColor,
                  ),
                );
              },
              placeholderTextSpanDecorator: (TextSpan textSpan) {
                final style =
                    placeholderTextStyleWithTextSpan(textSpan: textSpan);
                return textSpan.updateTextStyle(style);
              },
              textDirection: textDirection,
              cursorColor: editorState.editorStyle.cursorColor,
              selectionColor: editorState.editorStyle.selectionColor,
              cursorWidth: editorState.editorStyle.cursorWidth,
            ),
          ),
        ),
      ],
    );

    child = Padding(
      key: blockComponentKey,
      padding: padding,
      child: child,
    );

    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const <BlockSelectionType>[BlockSelectionType.block],
      child: child,
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return child;
  }
}

class _DaywellNumberedListBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellNumberedListBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellNumberedListBlockComponentWidget(
      key: node.key,
      node: node,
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
  BlockComponentValidate get validate => (Node node) => node.delta != null;
}

class _DaywellNumberedListBlockComponentWidget
    extends BlockComponentStatefulWidget {
  const _DaywellNumberedListBlockComponentWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<_DaywellNumberedListBlockComponentWidget> createState() =>
      _DaywellNumberedListBlockComponentWidgetState();
}

class _DaywellNumberedListBlockComponentWidgetState
    extends State<_DaywellNumberedListBlockComponentWidget>
    with
        SelectableMixin,
        DefaultSelectableMixin,
        BlockComponentConfigurable,
        BlockComponentBackgroundColorMixin,
        NestedBlockComponentStatefulWidgetMixin,
        BlockComponentTextDirectionMixin,
        BlockComponentAlignMixin {
  @override
  final GlobalKey forwardKey =
      GlobalKey(debugLabel: 'daywell_numbered_rich_text');

  EditorState? _subscribedEditorState;
  StreamSubscription<dynamic>? _transactionSub;
  int _lastResolvedNumber = 1;
  int _lastRunMaxNumber = 1;

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: NumberedListBlockKeys.type,
  );

  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  void _syncNumberRunSnapshot() {
    final runInfo = _resolveNumberedListRun(widget.node);
    _lastResolvedNumber = runInfo.number;
    _lastRunMaxNumber = runInfo.maxNumber;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentEditorState = editorState;
    if (!identical(_subscribedEditorState, currentEditorState)) {
      _transactionSub?.cancel();
      _subscribedEditorState = currentEditorState;
      _syncNumberRunSnapshot();
      _transactionSub = currentEditorState.transactionStream.listen((_) {
        if (!mounted ||
            currentEditorState.isDisposed ||
            widget.node.parent == null) {
          return;
        }
        final prevNumber = _lastResolvedNumber;
        final prevMaxNumber = _lastRunMaxNumber;
        _syncNumberRunSnapshot();
        if (prevNumber != _lastResolvedNumber ||
            prevMaxNumber != _lastRunMaxNumber) {
          setState(() {});
        }
      });
    }
  }

  @override
  void didUpdateWidget(
    covariant _DaywellNumberedListBlockComponentWidget oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    _syncNumberRunSnapshot();
  }

  @override
  void dispose() {
    _transactionSub?.cancel();
    _transactionSub = null;
    _subscribedEditorState = null;
    super.dispose();
  }

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );
    final colors = context.daywellColors;
    final baseTextStyle = editorState.editorStyle.textStyleConfiguration.text;
    final numberStyle = DaywellNoteBlockMetrics.numberedMarkerTextStyle(
      context,
      baseTextStyle,
      color: colors.textSecondary,
    );
    final runInfo = _resolveNumberedListRun(widget.node);
    final numberSlotWidth = DaywellNoteBlockMetrics.numberedListSlotWidth(
      context,
      baseTextStyle,
      maxNumber: runInfo.maxNumber,
      numberTextStyle: numberStyle,
      textDirection: textDirection,
    );
    final numberLabel = '${runInfo.number}.';

    Widget child = Directionality(
      textDirection: textDirection,
      child: Row(
        textDirection: textDirection,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: numberSlotWidth,
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Text(
                numberLabel,
                textDirection: textDirection,
                textScaler: TextScaler.noScaling,
                softWrap: false,
                maxLines: 1,
                overflow: TextOverflow.visible,
                style: numberStyle,
              ),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Expanded(
            child: AppFlowyRichText(
              key: forwardKey,
              delegate: this,
              node: widget.node,
              editorState: editorState,
              textAlign: alignment?.toTextAlign ?? textAlign,
              placeholderText: configuration.placeholderText(widget.node),
              textSpanDecorator: (TextSpan textSpan) => textSpan,
              placeholderTextSpanDecorator: (TextSpan textSpan) {
                final style =
                    placeholderTextStyleWithTextSpan(textSpan: textSpan);
                return textSpan.updateTextStyle(style);
              },
              textDirection: textDirection,
              cursorColor: editorState.editorStyle.cursorColor,
              selectionColor: editorState.editorStyle.selectionColor,
              cursorWidth: editorState.editorStyle.cursorWidth,
            ),
          ),
        ],
      ),
    );

    child = Padding(
      key: blockComponentKey,
      padding: padding,
      child: child,
    );

    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const <BlockSelectionType>[BlockSelectionType.block],
      child: child,
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return child;
  }
}

class _DaywellUnsupportedBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellUnsupportedBlockComponentBuilder({
    required this.backgroundColor,
    required this.borderColor,
    required this.badgeColor,
    required this.bodyStyle,
    required this.mutedStyle,
    required this.captionStyle,
  });

  final Color backgroundColor;
  final Color borderColor;
  final Color badgeColor;
  final TextStyle bodyStyle;
  final TextStyle mutedStyle;
  final TextStyle captionStyle;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellUnsupportedBlockComponentWidget(
      key: node.key,
      node: node,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      badgeColor: badgeColor,
      bodyStyle: bodyStyle,
      mutedStyle: mutedStyle,
      captionStyle: captionStyle,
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
  BlockComponentValidate get validate => (Node node) => true;
}

class _DaywellUnsupportedBlockComponentWidget
    extends BlockComponentStatefulWidget {
  const _DaywellUnsupportedBlockComponentWidget({
    super.key,
    required super.node,
    required this.backgroundColor,
    required this.borderColor,
    required this.badgeColor,
    required this.bodyStyle,
    required this.mutedStyle,
    required this.captionStyle,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final Color backgroundColor;
  final Color borderColor;
  final Color badgeColor;
  final TextStyle bodyStyle;
  final TextStyle mutedStyle;
  final TextStyle captionStyle;

  @override
  State<_DaywellUnsupportedBlockComponentWidget> createState() =>
      _DaywellUnsupportedBlockComponentWidgetState();
}

class _DaywellUnsupportedBlockComponentWidgetState
    extends State<_DaywellUnsupportedBlockComponentWidget> {
  String _extractReadableText(Node current) {
    final parts = <String>[];
    void visit(Node n) {
      final deltaText = n.delta?.toPlainText().trim() ?? '';
      if (deltaText.isNotEmpty) {
        parts.add(deltaText);
      }
      for (final child in n.children) {
        visit(child);
      }
    }

    visit(current);
    return parts.join('\n').trim();
  }

  @override
  Widget build(BuildContext context) {
    final isMalformedRecovery =
        widget.node.type == NoteDocumentCodec.malformedRecoveryBlockType;
    final extractedText =
        isMalformedRecovery ? '' : _extractReadableText(widget.node);
    final headerText = isMalformedRecovery
        ? 'Recovered unparsed note block'
        : 'Unsupported block (${widget.node.type})';
    final bodyText = isMalformedRecovery
        ? 'Original unparsed note payload preserved safely in storage.'
        : (extractedText.isNotEmpty
            ? extractedText
            : 'Content preserved in note storage.');
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SharedDesignTokens.spacingXs,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          border: Border.all(color: widget.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: DaywellIconSize.xs,
                  color: widget.badgeColor,
                ),
                const SizedBox(width: SharedDesignTokens.spacingXs),
                Flexible(
                  child: Text(
                    headerText,
                    style: widget.captionStyle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              bodyText,
              style: extractedText.isNotEmpty
                  ? widget.bodyStyle
                  : widget.mutedStyle,
            ),
          ],
        ),
      ),
    );
  }
}

class _DaywellCodeBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellCodeBlockComponentBuilder({
    super.configuration,
    required this.backgroundColor,
    required this.borderColor,
    required this.textStyle,
  });

  final Color backgroundColor;
  final Color borderColor;
  final TextStyle textStyle;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellCodeBlockComponentWidget(
      key: node.key,
      node: node,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      textStyle: textStyle,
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
  BlockComponentValidate get validate => (Node node) => node.delta != null;
}

class _DaywellCodeBlockComponentWidget extends BlockComponentStatefulWidget {
  const _DaywellCodeBlockComponentWidget({
    super.key,
    required super.node,
    required this.backgroundColor,
    required this.borderColor,
    required this.textStyle,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final Color backgroundColor;
  final Color borderColor;
  final TextStyle textStyle;

  @override
  State<_DaywellCodeBlockComponentWidget> createState() =>
      _DaywellCodeBlockComponentWidgetState();
}

class _DaywellCodeBlockComponentWidgetState
    extends State<_DaywellCodeBlockComponentWidget>
    with
        SelectableMixin,
        DefaultSelectableMixin,
        BlockComponentConfigurable,
        BlockComponentBackgroundColorMixin,
        NestedBlockComponentStatefulWidgetMixin,
        BlockComponentTextDirectionMixin,
        BlockComponentAlignMixin {
  @override
  final GlobalKey forwardKey = GlobalKey(debugLabel: 'daywell_code_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: DaywellAppFlowyMarkdownCodec.codeBlockType,
  );

  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final textDirection = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );

    Widget child = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        border: Border.all(color: widget.borderColor),
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
      ),
      child: AppFlowyRichText(
        key: forwardKey,
        delegate: this,
        node: widget.node,
        editorState: editorState,
        textAlign: alignment?.toTextAlign ?? textAlign,
        placeholderText: ' ',
        textSpanDecorator: (TextSpan textSpan) =>
            textSpan.updateTextStyle(widget.textStyle),
        placeholderTextSpanDecorator: (TextSpan textSpan) {
          final style = placeholderTextStyleWithTextSpan(textSpan: textSpan);
          return textSpan.updateTextStyle(style);
        },
        textDirection: textDirection,
        cursorColor: editorState.editorStyle.cursorColor,
        selectionColor: editorState.editorStyle.selectionColor,
        cursorWidth: editorState.editorStyle.cursorWidth,
      ),
    );

    child = Padding(
      key: blockComponentKey,
      padding: padding,
      child: child,
    );

    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const <BlockSelectionType>[BlockSelectionType.block],
      child: child,
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return child;
  }
}

/// AppFlowy [Document] <-> canonical Document JSON adapter (Stage N6.1).
///
/// Single UI-layer bridge between AppFlowy Editor [Document] instances and
/// Daywell's pure-Dart [NoteDocumentCodec], handling Markdown conversion,
/// canonical JSON serialization, plain text, internal `[[Note Title]]` links,
/// checklist inspection, and malformed/unsupported content detection without
/// losing user text.
class DaywellAppFlowyDocumentAdapter {
  const DaywellAppFlowyDocumentAdapter._();

  /// Decodes Markdown or plain text directly into an AppFlowy [Document].
  static Document fromMarkdown(String rawMarkdown) {
    return DaywellAppFlowyMarkdownCodec.decode(rawMarkdown);
  }

  /// Decodes a canonical AppFlowy Document JSON map into a live [Document],
  /// safely falling back to recoverable Markdown/text if the map is malformed.
  static Document fromJson(Map<String, dynamic> jsonMap) {
    return decodeDocument(jsonEncode(jsonMap));
  }

  /// Decodes either canonical AppFlowy Document JSON or legacy Markdown into
  /// a live AppFlowy [Document] instance.
  static Document decodeDocument(String rawContent) {
    final parsed = NoteDocumentCodec.tryParseDocumentMap(rawContent);
    if (parsed != null) {
      try {
        final doc = Document.fromJson(parsed);
        if (doc.root.children.isEmpty) {
          return Document.blank(withInitialText: true);
        }
        return doc;
      } catch (_) {
        final recoveredMarkdown = NoteDocumentCodec.toMarkdown(rawContent);
        if (recoveredMarkdown.trim().isNotEmpty) {
          return DaywellAppFlowyMarkdownCodec.decode(recoveredMarkdown);
        }
        return Document.blank(withInitialText: true);
      }
    }
    if (NoteDocumentCodec.inspectContent(rawContent).isMalformed) {
      final recoveredJson = NoteDocumentCodec.ensureDocumentJson(rawContent);
      final recoveredMap = NoteDocumentCodec.tryParseDocumentMap(recoveredJson);
      if (recoveredMap != null) {
        try {
          final doc = Document.fromJson(recoveredMap);
          if (doc.root.children.isNotEmpty) {
            return doc;
          }
        } catch (_) {
          // Fall through to safe Markdown/plain-text decoding below.
        }
      }
    }
    return DaywellAppFlowyMarkdownCodec.decode(rawContent);
  }

  /// Serializes a live AppFlowy [Document] into a validated canonical JSON map.
  static Map<String, dynamic> toJsonMap(Document document) {
    final canonical = encodeDocumentJson(document);
    return NoteDocumentCodec.tryParseDocumentMap(canonical) ??
        NoteDocumentCodec.blankDocumentMap();
  }

  /// Serializes a live AppFlowy [Document] into normalized canonical Document
  /// JSON suitable for Drift SQLite `notes.content` persistence.
  static String encodeDocumentJson(Document document) {
    return NoteDocumentCodec.ensureDocumentJson(
      jsonEncode(document.toJson()),
    );
  }

  /// Exports a live AppFlowy [Document] to normalized Daywell UTF-8 Markdown.
  static String toMarkdown(Document document) {
    return NoteDocumentCodec.toMarkdown(encodeDocumentJson(document));
  }

  /// Extracts readable plain text from a live AppFlowy [Document] without
  /// leaking JSON structure keys or Markdown syntax.
  static String toPlainText(Document document) {
    return NoteDocumentCodec.toPlainText(encodeDocumentJson(document));
  }

  /// Extracts all `[[Note Title]]` internal links from a live AppFlowy [Document].
  static List<ParsedNoteInternalLink> extractInternalLinks(Document document) {
    return NoteDocumentCodec.extractInternalLinks(
      encodeDocumentJson(document),
    );
  }

  /// Inspects depth-first checklist items (`index`, `checked`, `text`,
  /// `indentLevel`) inside a live AppFlowy [Document].
  static NoteChecklistSummary inspectChecklists(Document document) {
    return NoteDocumentCodec.inspectChecklists(encodeDocumentJson(document));
  }

  /// Inspects raw stored or imported content for canonical JSON validity,
  /// malformed AppFlowy JSON payloads, or unsupported node/Markdown constructs.
  static NoteDocumentInspection inspectContent(String? rawContent) {
    return NoteDocumentCodec.inspectContent(rawContent);
  }

  /// Normalizes arbitrary legacy Markdown, plain text, or AppFlowy Document
  /// JSON directly to canonical Document JSON.
  static String normalizeStoredContent(String rawContent) {
    return NoteDocumentCodec.ensureDocumentJson(rawContent);
  }
}

/// Dedicated Daywell canonical Markdown <-> AppFlowy [Document] codec (Stage N6B).
///
/// Keeps all `appflowy_editor` and `package:markdown` imports inside the UI
/// layer while preserving Daywell's canonical UTF-8 Markdown format:
/// - Paragraphs, headings H1-H3, bold, italic (`*text*`), underline (`<u>...</u>`),
///   and strikethrough (`~~text~~`).
/// - Bulleted lists, numbered lists, nested lists, and checklists (`- [ ]` / `- [x]`).
/// - Multi-line blockquotes, horizontal dividers (`---`), hyperlinks, fenced code
///   blocks, GFM tables, UTF-8 Amharic/Ge'ez text, and `[[Note Title]]` links.
/// - Documented limitation: CommonMark has no native underline token, so
///   underline uses inline HTML `<u>...</u>` rather than being discarded.
class DaywellAppFlowyMarkdownCodec {
  const DaywellAppFlowyMarkdownCodec._();

  static const String codeBlockType = 'code';

  /// Custom AppFlowy Delta attribute identifying a Daywell `[[Note Title]]`
  /// internal wiki link so it never degrades into plain unattributed text or an
  /// external `href` URL.
  static const String internalLinkAttributeKey = 'daywell_internal_link';

  static const List<String> supportedConstructs = <String>[
    'paragraphs',
    'headings_h1_to_h3',
    'bold',
    'italic',
    'underline_html_tag',
    'strikethrough',
    'bullet_list',
    'ordered_list',
    'checklist',
    'blockquote',
    'horizontal_rule',
    'hyperlink',
    'inline_code',
    'fenced_code_block',
    'gfm_table',
    'utf8_amharic_and_geez',
    'daywell_internal_wiki_link',
  ];

  /// Documented format boundaries where AppFlowy / CommonMark cannot directly
  /// represent a construct natively without a controlled representation.
  static const Map<String, String> documentedLimitations = <String, String>{
    'underline':
        'CommonMark/GFM has no native underline token; underline is preserved via inline <u>...</u> HTML tags.',
    'headings_h4_to_h6':
        'Headings deeper than H3 are clamped to H3 (level 3) to match Daywell Notes H1-H3 schema.',
    'daywell_internal_wiki_link':
        'Represented in AppFlowy Delta with custom attribute daywell_internal_link (not href or plain text) and serialized unescaped as [[Note Title]].',
    'images':
        'Daywell Notes do not embed remote/unbounded image blocks; ![alt](url) is preserved as readable literal fallback text.',
    'raw_html_and_footnotes':
        'Arbitrary raw HTML blocks and footnote markers are preserved safely as readable paragraph text rather than executed or discarded.',
    'malformed_document_json':
        'Damaged or non-canonical JSON strings are detected by NoteDocumentCodec.inspectContent and preserved cleanly as readable paragraph text instead of data loss.',
    'hard_line_breaks':
        'Trailing two-space hard line breaks normalize to single newline characters inside paragraphs and blockquotes.',
  };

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

  /// Pre-normalizes Daywell Markdown before decoding into an AppFlowy [Document].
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

  /// Decodes canonical Daywell UTF-8 Markdown into an AppFlowy [Document].
  static Document decode(String markdown) {
    final prepared = prepareInputMarkdown(markdown);
    if (prepared.trim().isEmpty) {
      return Document.blank(withInitialText: true);
    }

    final mdNodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: _buildInlineSyntaxes(),
      encodeHtml: false,
    ).parse(prepared);

    const parsers = <CustomMarkdownParser>[
      _DaywellMarkdownCodeBlockParser(),
      _DaywellMarkdownHeadingParser(),
      _DaywellMarkdownTodoListParser(),
      _DaywellMarkdownUnorderedListParser(),
      _DaywellMarkdownOrderedListParser(),
      _DaywellMarkdownUnorderedListItemParser(),
      _DaywellMarkdownOrderedListItemParser(),
      _DaywellMarkdownBlockQuoteParser(),
      _DaywellMarkdownTableParser(),
      _DaywellMarkdownDividerParser(),
      _DaywellMarkdownParagraphParser(),
    ];

    final nodes = <Node>[];
    for (final mdNode in mdNodes) {
      for (final parser in parsers) {
        final parsed = parser.transform(mdNode, parsers);
        if (parsed.isNotEmpty) {
          nodes.addAll(parsed);
          break;
        }
      }
    }

    if (nodes.isEmpty) {
      return Document.blank(withInitialText: true);
    }

    final document = Document.blank(withInitialText: false);
    document.insert(<int>[0], nodes);
    return document;
  }

  /// Encodes an AppFlowy [Document] into normalized canonical Daywell Markdown.
  static String encode(Document document) {
    const encoder = _DaywellDocumentMarkdownEncoder();
    final raw = encoder.encodeDocument(document);
    return _normalizeOutputMarkdown(raw);
  }

  /// Convenience round-trip helper that decodes [markdown] into an AppFlowy
  /// [Document] and serializes it back to canonical Markdown.
  static String normalize(String markdown) {
    return encode(decode(markdown));
  }

  static List<md.InlineSyntax> _buildInlineSyntaxes() {
    return <md.InlineSyntax>[
      _DaywellInternalLinkInlineSyntax(),
      _DaywellUnderlineInlineSyntax(),
    ];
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
}

/// Preserves `[[Note Title]]` as an identifiable Daywell internal link node
/// (including underscores or Amharic text) before emphasis/link syntaxes can
/// split or alter it, without converting it into an external URL or plain text.
class _DaywellInternalLinkInlineSyntax extends md.InlineSyntax {
  _DaywellInternalLinkInlineSyntax() : super(r'\[\[([^\]\r\n]+?)\]\]');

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

/// Non-greedy underline inline syntax (`<u>...</u>`) avoiding greedy capture
/// across multiple underlined spans on the same line.
class _DaywellUnderlineInlineSyntax extends md.InlineSyntax {
  _DaywellUnderlineInlineSyntax() : super(r'<u>(.*?)</u>');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final text = match.group(1) ?? '';
    final nestedNodes = md.InlineParser(text, parser.document).parse();
    parser.addNode(md.Element('u', nestedNodes));
    return true;
  }
}

class _DaywellDeltaMarkdownDecoder extends Converter<String, Delta>
    implements md.NodeVisitor {
  final Delta _delta = Delta();
  final Attributes _attributes = <String, dynamic>{};

  @override
  Delta convert(String input) {
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubWeb,
      inlineSyntaxes: DaywellAppFlowyMarkdownCodec._buildInlineSyntaxes(),
      encodeHtml: false,
    ).parseInline(input);
    for (final node in nodes) {
      node.accept(this);
    }
    return _delta;
  }

  Delta convertNodes(List<md.Node>? nodes) {
    if (nodes == null || nodes.isEmpty) {
      return Delta();
    }
    for (final node in nodes) {
      node.accept(this);
    }
    return _delta;
  }

  @override
  bool visitElementBefore(md.Element element) {
    if (element.tag == 'br') {
      _delta.add(TextInsert('\n'));
      return false;
    }
    if (element.tag == 'p' && _delta.isNotEmpty) {
      final last = _delta.last;
      if (last is TextInsert && !last.text.endsWith('\n')) {
        _delta.add(TextInsert('\n'));
      }
    }
    _addAttributeKey(element);
    return true;
  }

  @override
  void visitElementAfter(md.Element element) {
    if (element.tag == 'br') {
      return;
    }
    _removeAttributeKey(element);
  }

  @override
  void visitText(md.Text text) {
    if (text.text.isEmpty) return;
    final decoded = _attributes[BuiltInAttributeKey.code] == true
        ? text.text
        : _decodeHtmlEntities(text.text);
    _delta.add(
      TextInsert(
        decoded,
        attributes:
            _attributes.isEmpty ? null : <String, dynamic>{..._attributes},
      ),
    );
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
        _attributes[BuiltInAttributeKey.bold] = true;
        break;
      case 'em':
        _attributes[BuiltInAttributeKey.italic] = true;
        break;
      case 'code':
        _attributes[BuiltInAttributeKey.code] = true;
        break;
      case 'del':
        _attributes[BuiltInAttributeKey.strikethrough] = true;
        break;
      case 'a':
        final safeHref =
            NoteDocumentCodec.sanitizeUrl(element.attributes['href']);
        if (safeHref != null) {
          _attributes[BuiltInAttributeKey.href] = safeHref;
        }
        break;
      case 'u':
        _attributes[BuiltInAttributeKey.underline] = true;
        break;
      case 'daywell-internal-link':
        final rawTarget =
            element.attributes['data-target-title'] ?? element.textContent;
        final target = rawTarget.trim();
        if (target.isNotEmpty) {
          _attributes[DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey] =
              target;
        }
        break;
      default:
        break;
    }
  }

  void _removeAttributeKey(md.Element element) {
    switch (element.tag) {
      case 'strong':
        _attributes.remove(BuiltInAttributeKey.bold);
        break;
      case 'em':
        _attributes.remove(BuiltInAttributeKey.italic);
        break;
      case 'code':
        _attributes.remove(BuiltInAttributeKey.code);
        break;
      case 'del':
        _attributes.remove(BuiltInAttributeKey.strikethrough);
        break;
      case 'a':
        _attributes.remove(BuiltInAttributeKey.href);
        break;
      case 'u':
        _attributes.remove(BuiltInAttributeKey.underline);
        break;
      case 'daywell-internal-link':
        _attributes.remove(
          DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey,
        );
        break;
      default:
        break;
    }
  }
}

class _DaywellDeltaMarkdownEncoder extends Converter<Delta, String> {
  const _DaywellDeltaMarkdownEncoder();

  static final RegExp _backtickRunRe = RegExp(r'`+');

  @override
  String convert(Delta input) {
    final buffer = StringBuffer();
    for (final op in input) {
      if (op is TextInsert) {
        final attributes = op.attributes;
        if (attributes != null && attributes.isNotEmpty) {
          final isCode = attributes[BuiltInAttributeKey.code] == true;
          final codeFence = isCode ? _inlineCodeDelimiter(op.text) : '';
          final body = isCode ? _padInlineCodeBody(op.text) : op.text;
          final wrapInternal = _shouldWrapInternalLink(attributes, op.text);
          buffer.write(
            _prefixSyntax(
              attributes,
              codeFence: codeFence,
              wrapInternalLink: wrapInternal,
            ),
          );
          buffer.write(body);
          buffer.write(
            _suffixSyntax(
              attributes,
              codeFence: codeFence,
              wrapInternalLink: wrapInternal,
            ),
          );
        } else {
          buffer.write(op.text);
        }
      }
    }
    return buffer.toString();
  }

  static String? _safeHref(Attributes attributes) {
    final rawHref = attributes[BuiltInAttributeKey.href];
    if (rawHref == null) return null;
    return NoteDocumentCodec.sanitizeUrl(rawHref.toString());
  }

  static bool _shouldWrapInternalLink(Attributes attributes, String text) {
    if (attributes[BuiltInAttributeKey.code] == true) return false;
    if (_safeHref(attributes) != null) return false;
    final target =
        attributes[DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey];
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

  String _prefixSyntax(
    Attributes attributes, {
    required String codeFence,
    required bool wrapInternalLink,
  }) {
    final buffer = StringBuffer();
    final bold = attributes[BuiltInAttributeKey.bold] == true;
    final italic = attributes[BuiltInAttributeKey.italic] == true;
    if (bold && italic) {
      buffer.write('***');
    } else if (bold) {
      buffer.write('**');
    } else if (italic) {
      // Emit `*text*` rather than `_text_` so Daywell NoteDocumentCodec
      // and TipTap v3 both recognize italics identically.
      buffer.write('*');
    }
    if (attributes[BuiltInAttributeKey.strikethrough] == true) {
      buffer.write('~~');
    }
    if (attributes[BuiltInAttributeKey.underline] == true) {
      buffer.write('<u>');
    }
    if (codeFence.isNotEmpty) {
      buffer.write(codeFence);
    }
    if (_safeHref(attributes) != null) {
      buffer.write('[');
    } else if (wrapInternalLink) {
      buffer.write('[[');
    }
    return buffer.toString();
  }

  String _suffixSyntax(
    Attributes attributes, {
    required String codeFence,
    required bool wrapInternalLink,
  }) {
    final buffer = StringBuffer();
    final safeHref = _safeHref(attributes);
    if (safeHref != null) {
      buffer.write(']($safeHref)');
    } else if (wrapInternalLink) {
      buffer.write(']]');
    }
    if (codeFence.isNotEmpty) {
      buffer.write(codeFence);
    }
    if (attributes[BuiltInAttributeKey.underline] == true) {
      buffer.write('</u>');
    }
    if (attributes[BuiltInAttributeKey.strikethrough] == true) {
      buffer.write('~~');
    }
    final bold = attributes[BuiltInAttributeKey.bold] == true;
    final italic = attributes[BuiltInAttributeKey.italic] == true;
    if (bold && italic) {
      buffer.write('***');
    } else if (bold) {
      buffer.write('**');
    } else if (italic) {
      buffer.write('*');
    }
    return buffer.toString();
  }
}

class _DaywellMarkdownCodeBlockParser extends CustomMarkdownParser {
  const _DaywellMarkdownCodeBlockParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'pre') {
      return const <Node>[];
    }
    final children = element.children;
    if (children == null || children.isEmpty) {
      return const <Node>[];
    }
    final elements = children.whereType<md.Element>();
    final codeElement = elements.firstWhere(
      (md.Element e) => e.tag == 'code',
      orElse: () => md.Element.empty(''),
    );
    if (codeElement.tag != 'code') {
      return const <Node>[];
    }

    final className = codeElement.attributes['class'] ?? '';
    final language = className.startsWith('language-')
        ? className.substring('language-'.length).trim()
        : '';

    var code = codeElement.textContent.replaceAll('\r\n', '\n');
    if (code.endsWith('\n')) {
      code = code.substring(0, code.length - 1);
    }

    return <Node>[
      Node(
        type: DaywellAppFlowyMarkdownCodec.codeBlockType,
        attributes: <String, dynamic>{
          'language': language,
          blockComponentDelta: (Delta()..insert(code)).toJson(),
        },
      ),
    ];
  }
}

class _DaywellMarkdownHeadingParser extends CustomMarkdownParser {
  const _DaywellMarkdownHeadingParser();

  static const List<String> _headingTags = <String>[
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  ];

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element) {
      return const <Node>[];
    }
    final tagIdx = _headingTags.indexOf(element.tag);
    if (tagIdx == -1) {
      return const <Node>[];
    }
    final level = (tagIdx + 1).clamp(1, 3);
    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(element.children);
    return <Node>[headingNode(level: level, delta: delta)];
  }
}

class _DaywellMarkdownTodoListParser extends CustomMarkdownParser {
  const _DaywellMarkdownTodoListParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element ||
        element.tag != 'li' ||
        element.attributes['class'] != 'task-list-item') {
      return const <Node>[];
    }
    final children = element.children;
    if (children == null || children.isEmpty) {
      return const <Node>[];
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
    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(inlineNodes);

    List<Node>? nestedChildren;
    if (nestedList != null) {
      nestedChildren = parseElementChildren(
        <md.Node>[nestedList],
        parsers,
        listType: MarkdownListType.unknown,
      );
    }

    return <Node>[
      todoListNode(
        checked: checked,
        delta: delta,
        children: nestedChildren,
      ),
    ];
  }
}

class _DaywellMarkdownUnorderedListParser extends CustomMarkdownParser {
  const _DaywellMarkdownUnorderedListParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'ul') {
      return const <Node>[];
    }
    return parseElementChildren(
      element.children,
      parsers,
      listType: MarkdownListType.unordered,
    );
  }
}

class _DaywellMarkdownUnorderedListItemParser extends CustomMarkdownParser {
  const _DaywellMarkdownUnorderedListItemParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element ||
        element.tag != 'li' ||
        element.attributes.isNotEmpty ||
        listType != MarkdownListType.unordered) {
      return const <Node>[];
    }
    final children = element.children ?? const <md.Node>[];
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
    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(inlineNodes);

    return <Node>[
      bulletedListNode(
        delta: delta,
        children: parseElementChildren(
          nestedLists.reversed.toList(),
          parsers,
          listType: MarkdownListType.unknown,
        ),
      ),
    ];
  }
}

class _DaywellMarkdownOrderedListParser extends CustomMarkdownParser {
  const _DaywellMarkdownOrderedListParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'ol') {
      return const <Node>[];
    }
    final startAttr = element.attributes['start'];
    var nextNumber = startAttr != null ? (int.tryParse(startAttr) ?? 1) : 1;

    final result = <Node>[];
    for (final child in element.children ?? const <md.Node>[]) {
      final isListItem = child is md.Element && child.tag == 'li';
      final itemNumber = isListItem ? nextNumber : null;
      for (final parser in parsers) {
        final parsed = parser.transform(
          child,
          parsers,
          listType: MarkdownListType.ordered,
          startNumber: itemNumber,
        );
        if (parsed.isNotEmpty) {
          result.addAll(parsed);
          break;
        }
      }
      if (isListItem) {
        nextNumber += 1;
      }
    }
    return result;
  }
}

class _DaywellMarkdownOrderedListItemParser extends CustomMarkdownParser {
  const _DaywellMarkdownOrderedListItemParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element ||
        element.tag != 'li' ||
        element.attributes.isNotEmpty ||
        listType != MarkdownListType.ordered) {
      return const <Node>[];
    }
    final children = element.children ?? const <md.Node>[];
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
    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(inlineNodes);

    return <Node>[
      numberedListNode(
        number: startNumber ?? 1,
        delta: delta,
        children: parseElementChildren(
          nestedLists.reversed.toList(),
          parsers,
          listType: MarkdownListType.unknown,
        ),
      ),
    ];
  }
}

class _DaywellMarkdownBlockQuoteParser extends CustomMarkdownParser {
  const _DaywellMarkdownBlockQuoteParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'blockquote') {
      return const <Node>[];
    }
    final children = element.children ?? const <md.Node>[];
    if (children.isEmpty) {
      return <Node>[quoteNode(delta: Delta())];
    }
    final paragraphChildren = <md.Element>[];
    for (final child in children) {
      if (child is md.Element && child.tag == 'p') {
        paragraphChildren.add(child);
      }
    }
    if (paragraphChildren.length > 1) {
      final quotes = <Node>[];
      for (final p in paragraphChildren) {
        final delta = _DaywellDeltaMarkdownDecoder().convertNodes(p.children);
        quotes.add(quoteNode(delta: delta));
      }
      return quotes;
    }
    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(children);
    return <Node>[quoteNode(delta: delta)];
  }
}

class _DaywellMarkdownTableParser extends CustomMarkdownParser {
  const _DaywellMarkdownTableParser();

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

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'table') {
      return const <Node>[];
    }
    final rawSections = element.children ?? const <md.Node>[];
    final sections = <md.Element>[];
    for (final node in rawSections) {
      if (node is md.Element) {
        sections.add(node);
      }
    }
    if (sections.isEmpty) {
      return const <Node>[];
    }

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
    final theadChildren = thead?.children ?? const <md.Node>[];
    for (final child in theadChildren) {
      if (child is md.Element && child.tag == 'tr') {
        headerCells.addAll(_extractTableRowCells(child));
      }
    }

    if (headerCells.isEmpty) {
      return const <Node>[];
    }

    final bodyRows = <List<md.Element>>[];
    final tbodyChildren = tbody?.children ?? const <md.Node>[];
    for (final child in tbodyChildren) {
      if (child is md.Element && child.tag == 'tr') {
        bodyRows.add(_extractTableRowCells(child));
      }
    }

    final colsLen = headerCells.length;
    final cols = List<List<Node>>.generate(colsLen, (int colIdx) {
      final headerDelta = _DaywellDeltaMarkdownDecoder().convertNodes(
        headerCells[colIdx].children,
      );
      final colNodes = <Node>[paragraphNode(delta: headerDelta)];
      for (final row in bodyRows) {
        if (colIdx < row.length) {
          final cellDelta = _DaywellDeltaMarkdownDecoder().convertNodes(
            row[colIdx].children,
          );
          colNodes.add(paragraphNode(delta: cellDelta));
        } else {
          colNodes.add(paragraphNode(delta: Delta()));
        }
      }
      return colNodes;
    });

    return <Node>[TableNode.fromList<Node>(cols).node];
  }
}

class _DaywellMarkdownDividerParser extends CustomMarkdownParser {
  const _DaywellMarkdownDividerParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'hr') {
      return const <Node>[];
    }
    return <Node>[dividerNode()];
  }
}

class _DaywellMarkdownParagraphParser extends CustomMarkdownParser {
  const _DaywellMarkdownParagraphParser();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element || element.tag != 'p') {
      return const <Node>[];
    }
    final children = element.children;
    if (children == null || children.isEmpty) {
      return <Node>[paragraphNode()];
    }
    // Preserve Daywell's explicit non-image contract: image tags are treated
    // as inert alt text rather than creating unsupported image blocks.
    if (children.length == 1 &&
        children.first is md.Element &&
        (children.first as md.Element).tag == 'img') {
      final img = children.first as md.Element;
      final alt = img.attributes['alt'] ?? '';
      return alt.trim().isEmpty
          ? const <Node>[]
          : <Node>[paragraphNode(text: alt)];
    }

    final delta = _DaywellDeltaMarkdownDecoder().convertNodes(children);
    return <Node>[paragraphNode(delta: delta)];
  }
}

class _DaywellDocumentMarkdownEncoder {
  const _DaywellDocumentMarkdownEncoder();

  static const _DaywellDeltaMarkdownEncoder _deltaEncoder =
      _DaywellDeltaMarkdownEncoder();

  static bool _isListType(String type) {
    return type == BulletedListBlockKeys.type ||
        type == NumberedListBlockKeys.type ||
        type == TodoListBlockKeys.type;
  }

  String encodeDocument(Document document) {
    return _encodeNodes(document.root.children);
  }

  String _encodeNodes(List<Node> nodes, {String indent = ''}) {
    final buffer = StringBuffer();
    var nextOrderedNumber = 1;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      int? resolvedOrderedNumber;
      if (node.type == NumberedListBlockKeys.type) {
        final prevType = i > 0 ? nodes[i - 1].type : '';
        if (prevType != NumberedListBlockKeys.type) {
          nextOrderedNumber = 1;
        }
        final rawNum = node.attributes[NumberedListBlockKeys.number];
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
        final prevType = i > 0 ? nodes[i - 1].type : '';
        final consecutiveSameList =
            _isListType(node.type) && prevType == node.type;
        final consecutiveQuote =
            node.type == QuoteBlockKeys.type && prevType == QuoteBlockKeys.type;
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

  String _encodeNode(Node node, {int? orderedNumberOverride}) {
    switch (node.type) {
      case HeadingBlockKeys.type:
        final level =
            (node.attributes[HeadingBlockKeys.level] as int? ?? 1).clamp(1, 3);
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        return '${'#' * level} $text';

      case ParagraphBlockKeys.type:
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final children = node.children.isEmpty
            ? ''
            : _encodeNodes(node.children, indent: '  ');
        if (text.isEmpty && children.isEmpty) {
          return '';
        }
        return children.isEmpty ? text : '$text\n$children';

      case BulletedListBlockKeys.type:
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final children = node.children.isEmpty
            ? ''
            : _encodeNodes(node.children, indent: '  ');
        return children.isEmpty ? '- $text' : '- $text\n$children';

      case TodoListBlockKeys.type:
        final checked = node.attributes[TodoListBlockKeys.checked] == true;
        final prefix = checked ? '- [x]' : '- [ ]';
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final children = node.children.isEmpty
            ? ''
            : _encodeNodes(node.children, indent: '  ');
        return children.isEmpty ? '$prefix $text' : '$prefix $text\n$children';

      case NumberedListBlockKeys.type:
        final rawNum = node.attributes[NumberedListBlockKeys.number];
        final number = orderedNumberOverride ?? (rawNum is int ? rawNum : 1);
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final childIndent = ' ' * '$number. '.length;
        final children = node.children.isEmpty
            ? ''
            : _encodeNodes(node.children, indent: childIndent);
        return children.isEmpty
            ? '$number. $text'
            : '$number. $text\n$children';

      case QuoteBlockKeys.type:
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final quoteLines =
            text.split('\n').map((String line) => '> $line').join('\n');
        final children = node.children.isEmpty
            ? ''
            : _encodeNodes(node.children, indent: '> ');
        return children.isEmpty ? quoteLines : '$quoteLines\n$children';

      case DividerBlockKeys.type:
        return '---';

      case DaywellAppFlowyMarkdownCodec.codeBlockType:
        final language = (node.attributes['language'] as String? ?? '').trim();
        final rawCode = (node.delta ?? Delta()).toPlainText();
        var code = rawCode.replaceAll('\r\n', '\n');
        if (code.endsWith('\n')) {
          code = code.substring(0, code.length - 1);
        }
        final fence = _fenceForCodeBlock(code);
        return '$fence$language\n$code\n$fence';

      case TableBlockKeys.type:
        return _encodeTable(node);

      case NoteDocumentCodec.malformedRecoveryBlockType:
        return '';

      default:
        final text = _deltaEncoder.convert(node.delta ?? Delta());
        final children =
            node.children.isEmpty ? '' : _encodeNodes(node.children);
        if (text.isEmpty && children.isEmpty) {
          return '';
        }
        return children.isEmpty
            ? text
            : (text.isEmpty ? children : '$text\n$children');
    }
  }

  static String _fenceForCodeBlock(String code) {
    var maxRun = 0;
    for (final match in RegExp(r'`+').allMatches(code)) {
      final len = match.group(0)?.length ?? 0;
      if (len > maxRun) maxRun = len;
    }
    final fenceLen = maxRun >= 3 ? maxRun + 1 : 3;
    return '`' * fenceLen;
  }

  String _encodeTable(Node node) {
    final colsLen = node.attributes[TableBlockKeys.colsLen] as int? ?? 0;
    final rowsLen = node.attributes[TableBlockKeys.rowsLen] as int? ?? 0;
    if (colsLen <= 0 || rowsLen <= 0) {
      return '';
    }

    final rowLines = <String>[];
    for (var r = 0; r < rowsLen; r++) {
      final cells = <String>[];
      for (var c = 0; c < colsLen; c++) {
        Node? cellNode;
        for (final n in node.children) {
          if (n.attributes[TableCellBlockKeys.colPosition] == c &&
              n.attributes[TableCellBlockKeys.rowPosition] == r) {
            cellNode = n;
            break;
          }
        }
        var cellText = '';
        if (cellNode != null && cellNode.children.isNotEmpty) {
          final cellParts = <String>[];
          for (final child in cellNode.children) {
            cellParts.add(_deltaEncoder.convert(child.delta ?? Delta()));
          }
          cellText = cellParts.join(' ').replaceAll('\n', ' ').trim();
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

  String _escapeTablePipes(String input) {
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
}
