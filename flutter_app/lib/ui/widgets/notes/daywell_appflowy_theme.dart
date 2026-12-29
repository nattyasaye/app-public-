import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/notes/note_document_codec.dart';
import '../constants/daywell_icon_size.dart';
import 'daywell_table_block.dart';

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
      leadingDistribution: TextLeadingDistribution.even,
    );
    final rawMonoStyle = DaywellTypography.mono(color: colors.textPrimary);
    final scaledMonoFontSize = textScaler.scale(
      rawMonoStyle.fontSize ?? SharedDesignTokens.typeMono.fontSize,
    );
    final monoStyle = rawMonoStyle.copyWith(
      fontSize: scaledMonoFontSize,
      backgroundColor: colors.surfaceSubtle,
      height: 1.5,
    );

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
        // Match Daywell's body line height and Flutter's default line-box
        // behavior so single-line AppFlowyRichText blocks match
        // DaywellNoteBlockMetrics.firstLineHeight and list markers align
        // optically across bullet, numbered, and checklist rows.
        lineHeight: bodyStyle.height ?? 1.55,
        applyHeightToFirstAscent: true,
        applyHeightToLastDescent: true,
        leadingDistribution: TextLeadingDistribution.even,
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

  static BlockComponentBuilder buildParagraphBlockBuilder({
    BlockComponentConfiguration? configuration,
  }) {
    return _DaywellParagraphBlockComponentBuilder(
      configuration: configuration ??
          standardBlockComponentConfiguration.copyWith(
            padding: (Node node) => const EdgeInsets.symmetric(
              vertical: SharedDesignTokens.spacingXs,
            ),
            placeholderText: (Node node) => '',
          ),
    );
  }

  static Map<String, BlockComponentBuilder> buildBlockComponentBuilders(
    BuildContext context, {
    void Function(Node node)? onToggleTodo,
    EditorState Function()? readEditorState,
    bool Function()? isEditable,
    void Function(Selection selection)? onSelectTableCell,
    VoidCallback? onTableCellTapClaimed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final colors = context.daywellColors;
    final textScaler = MediaQuery.textScalerOf(context);

    // AppFlowyRichText renders with TextScaler.noScaling, so heading and code
    // block builders must apply MediaQuery text scaling directly to fontSize
    // to stay in sync with editorStyle.textStyleConfiguration.text (zero double
    // scaling).
    TextStyle scaleTextStyle(TextStyle style, double fallbackFontSize) {
      return style.copyWith(
        fontSize: textScaler.scale(style.fontSize ?? fallbackFontSize),
      );
    }

    TextStyle headingStyleForLevel(int level) {
      switch (level) {
        case 1:
          return scaleTextStyle(
            DaywellTypography.fromToken(
              SharedDesignTokens.typeDisplay,
              color: colors.textPrimary,
            ),
            SharedDesignTokens.typeDisplay.fontSize,
          );
        case 2:
          return scaleTextStyle(
            DaywellTypography.fromToken(
              SharedDesignTokens.typeHeading,
              color: colors.textPrimary,
            ),
            SharedDesignTokens.typeHeading.fontSize,
          );
        case 3:
        default:
          return scaleTextStyle(
            DaywellTypography.fromToken(
              SharedDesignTokens.typeTitle,
              color: colors.textPrimary,
            ),
            SharedDesignTokens.typeTitle.fontSize,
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
      textStyle: scaleTextStyle(
        DaywellTypography.mono(color: colors.textPrimary).copyWith(height: 1.5),
        SharedDesignTokens.typeMono.fontSize,
      ),
    );

    return <String, BlockComponentBuilder>{
      ...standardBlockComponentBuilderMap,
      ParagraphBlockKeys.type: buildParagraphBlockBuilder(),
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
      BulletedListBlockKeys.type: _DaywellBulletedListBlockComponentBuilder(
        configuration: standardBlockComponentConfiguration.copyWith(
          padding: (Node node) => const EdgeInsets.symmetric(
            vertical: 3.0,
          ),
          placeholderText: (Node node) => 'List',
        ),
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
      TableBlockKeys.type: (readEditorState != null && isEditable != null)
          ? DaywellTableBlockComponentBuilder(
              readEditorState: readEditorState,
              isEditable: isEditable,
              onSelectPosition: onSelectTableCell,
              onTapClaimed: onTableCellTapClaimed,
              configuration: standardBlockComponentConfiguration.copyWith(
                padding: (Node node) => const EdgeInsets.symmetric(
                  vertical: SharedDesignTokens.spacingSm,
                ),
              ),
            )
          : TableBlockComponentBuilder(
              tableStyle: TableStyle(
                borderColor: colors.divider,
                borderHoverColor: colorScheme.primary,
              ),
            ),
      NoteDocumentCodec.codeBlockType: codeBlockBuilder,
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
    TextStyle baseTextStyle, {
    TextDirection? textDirection,
    TextHeightBehavior? textHeightBehavior,
  }) {
    final baseFontSize =
        baseTextStyle.fontSize ?? SharedDesignTokens.typeBody.fontSize;
    // AppFlowyRichText renders a Flutter RichText widget using the default
    // TextScaler.noScaling (scaling is applied directly to baseTextStyle in
    // DaywellAppFlowyTheme.buildEditorStyle), so preserve height and line-box
    // metrics while measuring with noScaling to match the exact rendered
    // first-line height at every text scale.
    final painter = TextPainter(
      text: TextSpan(
        text: 'Ag',
        style: TextStyle(
          fontSize: baseFontSize,
          fontFamily: baseTextStyle.fontFamily,
          fontFamilyFallback: baseTextStyle.fontFamilyFallback,
          fontWeight: baseTextStyle.fontWeight,
          letterSpacing: baseTextStyle.letterSpacing,
          height: baseTextStyle.height,
          leadingDistribution: baseTextStyle.leadingDistribution ??
              textHeightBehavior?.leadingDistribution,
        ),
      ),
      textDirection:
          textDirection ?? Directionality.maybeOf(context) ?? TextDirection.ltr,
      textHeightBehavior: textHeightBehavior,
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
    // baseTextStyle may already have MediaQuery text scaling applied (as in
    // editorStyle.textStyleConfiguration.text), so derive the clamped icon
    // scale ratio strictly from the unscaled body token to prevent double
    // scaling under linear or non-linear TextScalers.
    final unscaledBaseFontSize = SharedDesignTokens.typeBody.fontSize;
    final scaledFontSize =
        MediaQuery.textScalerOf(context).scale(unscaledBaseFontSize);
    final scaleRatio = (scaledFontSize / unscaledBaseFontSize).clamp(1.0, 1.3);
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

TextDirection _resolveBlockTextDirection(
  BuildContext context,
  Node node,
) {
  final dynamic explicit = node.attributes[blockComponentTextDirection];
  if (explicit == blockComponentTextDirectionLTR) {
    return TextDirection.ltr;
  }
  if (explicit == blockComponentTextDirectionRTL) {
    return TextDirection.rtl;
  }

  final layoutDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  final plainText = node.delta?.toPlainText() ?? '';
  return _detectFirstStrongTextDirection(plainText) ?? layoutDirection;
}

TextDirection? _detectFirstStrongTextDirection(String text) {
  for (final int rune in text.runes) {
    if (rune == 0x200F) {
      return TextDirection.rtl;
    }
    if (rune == 0x200E) {
      return TextDirection.ltr;
    }
    if (_isStrongRtlCodePoint(rune)) {
      return TextDirection.rtl;
    }
    if (_isStrongLtrCodePoint(rune)) {
      return TextDirection.ltr;
    }
  }
  return null;
}

bool _isStrongRtlCodePoint(int cp) {
  return (cp >= 0x05D0 && cp <= 0x05EA) ||
      (cp >= 0x05EF && cp <= 0x05F2) ||
      (cp >= 0x0620 && cp <= 0x064A) ||
      (cp >= 0x066E && cp <= 0x066F) ||
      (cp >= 0x0671 && cp <= 0x06D3) ||
      cp == 0x06D5 ||
      (cp >= 0x06EE && cp <= 0x06EF) ||
      (cp >= 0x06FA && cp <= 0x06FC) ||
      cp == 0x06FF ||
      (cp >= 0x0710 && cp <= 0x072F) ||
      (cp >= 0x0750 && cp <= 0x077F) ||
      (cp >= 0x0780 && cp <= 0x07A5) ||
      (cp >= 0x07CA && cp <= 0x07EA) ||
      (cp >= 0x0800 && cp <= 0x0815) ||
      (cp >= 0x0840 && cp <= 0x0858) ||
      (cp >= 0x0870 && cp <= 0x088E) ||
      (cp >= 0x08A0 && cp <= 0x08C9) ||
      (cp >= 0xFB1D && cp <= 0xFB4F && cp != 0xFB1E) ||
      (cp >= 0xFB50 && cp <= 0xFD3D) ||
      (cp >= 0xFD50 && cp <= 0xFDFC) ||
      (cp >= 0xFE70 && cp <= 0xFEFC) ||
      (cp >= 0x10800 && cp <= 0x10FFF) ||
      (cp >= 0x1E800 && cp <= 0x1EFFF);
}

bool _isStrongLtrCodePoint(int cp) {
  return (cp >= 0x0041 && cp <= 0x005A) ||
      (cp >= 0x0061 && cp <= 0x007A) ||
      (cp >= 0x00C0 && cp <= 0x00FF && cp != 0x00D7 && cp != 0x00F7) ||
      (cp >= 0x0100 && cp <= 0x02AF) ||
      (cp >= 0x0370 && cp <= 0x058F) ||
      (cp >= 0x0900 && cp <= 0x1FFF) ||
      (cp >= 0x2C00 && cp <= 0xD7AF) ||
      (cp >= 0xF900 && cp <= 0xFAFF) ||
      (cp >= 0xFF21 && cp <= 0xFF3A) ||
      (cp >= 0xFF41 && cp <= 0xFF5A) ||
      (cp >= 0xFF66 && cp <= 0xFFDC) ||
      (cp >= 0x10000 && cp <= 0x107FF) ||
      (cp >= 0x11000 && cp <= 0x1E7FF) ||
      (cp >= 0x20000 && cp <= 0x2FFFF);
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

EdgeInsets _resolveListIndentPadding(
  TextDirection textDirection,
  double leadingWidth,
) {
  return textDirection == TextDirection.rtl
      ? EdgeInsets.only(right: leadingWidth)
      : EdgeInsets.only(left: leadingWidth);
}

Widget _buildDaywellBulletMarker(
  BuildContext context,
  Node node, {
  required double iconSize,
  required double lineHeight,
}) {
  final depth = _listNestingDepth(node);
  final markerSize = depth % 3 == 2 ? 5.0 : 6.0;
  final markerColor = context.daywellColors.textSecondary;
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
    width: iconSize,
    height: lineHeight,
    child: Center(
      child: Container(
        width: markerSize,
        height: markerSize,
        decoration: decoration,
      ),
    ),
  );
}

class _DaywellBulletedListBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellBulletedListBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellBulletedListBlockComponentWidget(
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

class _DaywellBulletedListBlockComponentWidget
    extends BlockComponentStatefulWidget {
  const _DaywellBulletedListBlockComponentWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<_DaywellBulletedListBlockComponentWidget> createState() =>
      _DaywellBulletedListBlockComponentWidgetState();
}

class _DaywellBulletedListBlockComponentWidgetState
    extends State<_DaywellBulletedListBlockComponentWidget>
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
      GlobalKey(debugLabel: 'daywell_bulleted_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: BulletedListBlockKeys.type,
  );

  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  @override
  EdgeInsets get indentPadding {
    if (!mounted) {
      return const EdgeInsets.only(
        left: DaywellIconSize.md + SharedDesignTokens.spacingSm,
      );
    }
    final textDirection = _resolveBlockTextDirection(context, node);
    final baseTextStyle = editorState.editorStyle.textStyleConfiguration.text;
    final leadingWidth = DaywellNoteBlockMetrics.listLeadingWidth(
      context,
      baseTextStyle,
    );
    return _resolveListIndentPadding(textDirection, leadingWidth);
  }

  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final textDirection = _resolveBlockTextDirection(context, node);
    final textStyleConfig = editorState.editorStyle.textStyleConfiguration;
    final baseTextStyle = textStyleConfig.text;
    final resolvedLineHeight =
        baseTextStyle.height ?? textStyleConfig.lineHeight;
    final textHeightBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: textStyleConfig.applyHeightToFirstAscent,
      applyHeightToLastDescent: textStyleConfig.applyHeightToLastDescent,
      leadingDistribution: textStyleConfig.leadingDistribution,
    );
    final firstLineHeight = DaywellNoteBlockMetrics.firstLineHeight(
      context,
      baseTextStyle.copyWith(
        height: resolvedLineHeight,
      ),
      textDirection: textDirection,
      textHeightBehavior: textHeightBehavior,
    );
    final iconSize =
        DaywellNoteBlockMetrics.checkboxIconSize(context, baseTextStyle);

    Widget child = Directionality(
      textDirection: textDirection,
      child: Row(
        textDirection: textDirection,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildDaywellBulletMarker(
            context,
            node,
            iconSize: iconSize,
            lineHeight: firstLineHeight,
          ),
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Expanded(
            child: AppFlowyRichText(
              key: forwardKey,
              delegate: this,
              node: widget.node,
              editorState: editorState,
              lineHeight: resolvedLineHeight,
              textAlign: alignment?.toTextAlign ?? TextAlign.start,
              placeholderText: configuration.placeholderText(widget.node),
              textSpanDecorator: (TextSpan textSpan) =>
                  _applyTextStylePreservingWidgets(
                textSpan,
                TextStyle(
                  height: resolvedLineHeight,
                  leadingDistribution: textStyleConfig.leadingDistribution,
                ),
              ),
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
  EdgeInsets get indentPadding {
    if (!mounted) {
      return const EdgeInsets.only(
        left: DaywellIconSize.md + SharedDesignTokens.spacingSm,
      );
    }
    final textDirection = _resolveBlockTextDirection(context, node);
    final baseTextStyle = editorState.editorStyle.textStyleConfiguration.text;
    final leadingWidth = DaywellNoteBlockMetrics.listLeadingWidth(
      context,
      baseTextStyle,
    );
    return _resolveListIndentPadding(textDirection, leadingWidth);
  }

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
    final textDirection = _resolveBlockTextDirection(context, node);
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
    final textStyleConfig = editorState.editorStyle.textStyleConfiguration;
    final baseTextStyle = textStyleConfig.text;
    final resolvedLineHeight =
        baseTextStyle.height ?? textStyleConfig.lineHeight;
    final textHeightBehavior = TextHeightBehavior(
      applyHeightToFirstAscent: textStyleConfig.applyHeightToFirstAscent,
      applyHeightToLastDescent: textStyleConfig.applyHeightToLastDescent,
      leadingDistribution: textStyleConfig.leadingDistribution,
    );
    final firstLineHeight = DaywellNoteBlockMetrics.firstLineHeight(
      context,
      baseTextStyle.copyWith(
        height: resolvedLineHeight,
      ),
      textDirection: textDirection,
      textHeightBehavior: textHeightBehavior,
    );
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

    Widget child = Directionality(
      textDirection: textDirection,
      child: Row(
        textDirection: textDirection,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: leadingWidth,
            height: checkboxTouchHeight,
            child: Tooltip(
              message:
                  isChecked ? 'Mark item incomplete' : 'Mark item complete',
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
                lineHeight: resolvedLineHeight,
                textAlign: alignment?.toTextAlign ?? TextAlign.start,
                placeholderText: configuration.placeholderText(widget.node),
                textSpanDecorator: (TextSpan textSpan) {
                  final baseLineStyle = TextStyle(
                    height: resolvedLineHeight,
                    leadingDistribution: textStyleConfig.leadingDistribution,
                  );
                  if (!isChecked) {
                    return _applyTextStylePreservingWidgets(
                      textSpan,
                      baseLineStyle,
                    );
                  }
                  return _applyTextStylePreservingWidgets(
                    textSpan,
                    baseLineStyle.copyWith(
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

  @override
  EdgeInsets get indentPadding {
    if (!mounted) {
      return const EdgeInsets.only(
        left: DaywellIconSize.md + SharedDesignTokens.spacingSm,
      );
    }
    final textDirection = _resolveBlockTextDirection(context, node);
    final colors = context.daywellColors;
    final baseTextStyle = editorState.editorStyle.textStyleConfiguration.text;
    final numberStyle = DaywellNoteBlockMetrics.numberedMarkerTextStyle(
      context,
      baseTextStyle,
      color: colors.textSecondary,
    );
    final runInfo = _resolveNumberedListRun(widget.node);
    final leadingWidth = DaywellNoteBlockMetrics.numberedListLeadingWidth(
      context,
      baseTextStyle,
      maxNumber: runInfo.maxNumber,
      numberTextStyle: numberStyle,
      textDirection: textDirection,
    );
    return _resolveListIndentPadding(textDirection, leadingWidth);
  }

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
    final textDirection = _resolveBlockTextDirection(context, node);
    final colors = context.daywellColors;
    final textStyleConfig = editorState.editorStyle.textStyleConfiguration;
    final baseTextStyle = textStyleConfig.text;
    final resolvedLineHeight =
        baseTextStyle.height ?? textStyleConfig.lineHeight;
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
                strutStyle: StrutStyle.fromTextStyle(
                  numberStyle,
                  forceStrutHeight: true,
                ),
                textHeightBehavior: TextHeightBehavior(
                  applyHeightToFirstAscent:
                      textStyleConfig.applyHeightToFirstAscent,
                  applyHeightToLastDescent:
                      textStyleConfig.applyHeightToLastDescent,
                  leadingDistribution: textStyleConfig.leadingDistribution,
                ),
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
              lineHeight: resolvedLineHeight,
              textAlign: alignment?.toTextAlign ?? TextAlign.start,
              placeholderText: configuration.placeholderText(widget.node),
              textSpanDecorator: (TextSpan textSpan) =>
                  _applyTextStylePreservingWidgets(
                textSpan,
                TextStyle(
                  height: resolvedLineHeight,
                  leadingDistribution: textStyleConfig.leadingDistribution,
                ),
              ),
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
    debugLabel: NoteDocumentCodec.codeBlockType,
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
            _applyTextStylePreservingWidgets(textSpan, widget.textStyle),
        placeholderTextSpanDecorator: (TextSpan textSpan) {
          final style = widget.textStyle.copyWith(
            color: context.daywellColors.textMuted,
          );
          return _applyTextStylePreservingWidgets(textSpan, style);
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

class _DaywellParagraphBlockComponentBuilder extends BlockComponentBuilder {
  _DaywellParagraphBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _DaywellParagraphBlockComponentWidget(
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

class _DaywellParagraphBlockComponentWidget
    extends BlockComponentStatefulWidget {
  const _DaywellParagraphBlockComponentWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<_DaywellParagraphBlockComponentWidget> createState() =>
      _DaywellParagraphBlockComponentWidgetState();
}

class _DaywellParagraphBlockComponentWidgetState
    extends State<_DaywellParagraphBlockComponentWidget>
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
      GlobalKey(debugLabel: 'daywell_paragraph_rich_text');

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: ParagraphBlockKeys.type,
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
    final textDirection = _resolveBlockTextDirection(context, node);
    final textStyleConfig = editorState.editorStyle.textStyleConfiguration;
    final baseTextStyle = textStyleConfig.text;
    final resolvedLineHeight =
        baseTextStyle.height ?? textStyleConfig.lineHeight;

    Widget child = Directionality(
      textDirection: textDirection,
      child: SizedBox(
        width: double.infinity,
        child: AppFlowyRichText(
          key: forwardKey,
          delegate: this,
          node: widget.node,
          editorState: editorState,
          lineHeight: resolvedLineHeight,
          textAlign: alignment?.toTextAlign ?? TextAlign.start,
          placeholderText: configuration.placeholderText(widget.node),
          textSpanDecorator: (TextSpan textSpan) =>
              _applyTextStylePreservingWidgets(
            textSpan,
            TextStyle(
              height: resolvedLineHeight,
              leadingDistribution: textStyleConfig.leadingDistribution,
            ),
          ),
          placeholderTextSpanDecorator: (TextSpan textSpan) {
            final style = placeholderTextStyleWithTextSpan(textSpan: textSpan);
            return textSpan.updateTextStyle(style);
          },
          textDirection: textDirection,
          cursorColor: editorState.editorStyle.cursorColor,
          selectionColor: editorState.editorStyle.selectionColor,
          cursorWidth: editorState.editorStyle.cursorWidth,
        ),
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
