import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';

/// Calm top navigation bar supporting both compact bar mode and classic
/// iOS 15–18 large-title mode with optional bottom section controls and a
/// DPR-aware physical-pixel bottom hairline separator.
///
/// Use [DaywellNavBar.finance] for Stage 4.1 Finance workspace headers without
/// modifying global [DaywellTheme] `AppBarTheme` defaults on non-Finance screens.
class DaywellNavBar extends StatelessWidget {
  final String? title;
  final Widget? titleWidget;
  final bool largeTitle;
  final Widget? leading;
  final List<Widget> actions;
  final Widget? bottom;
  final Color? backgroundColor;
  final bool showBottomDivider;
  final bool includeSafeAreaTop;
  final EdgeInsetsGeometry? contentPadding;
  final bool _useFinanceStyle;

  const DaywellNavBar({
    super.key,
    this.title,
    this.titleWidget,
    this.largeTitle = false,
    this.leading,
    this.actions = const <Widget>[],
    this.bottom,
    this.backgroundColor,
    this.showBottomDivider = true,
    this.includeSafeAreaTop = true,
    this.contentPadding,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped [DaywellNavBar] consuming [DaywellFinanceTheme]
  /// grouped background, label hierarchy, typography, and hairline separators.
  const DaywellNavBar.finance({
    super.key,
    this.title,
    this.titleWidget,
    this.largeTitle = false,
    this.leading,
    this.actions = const <Widget>[],
    this.bottom,
    this.backgroundColor,
    this.showBottomDivider = true,
    this.includeSafeAreaTop = true,
    this.contentPadding,
  }) : _useFinanceStyle = true;

  @override
  Widget build(BuildContext context) {
    final bool useFinance =
        _useFinanceStyle || DaywellFinanceTheme.isActive(context);
    final ThemeData resolvedTheme = useFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final DaywellSemanticColors semantic =
        resolvedTheme.extension<DaywellSemanticColors>() ??
            context.daywellColors;
    final DaywellLayoutMetrics metrics =
        resolvedTheme.extension<DaywellLayoutMetrics>() ??
            context.daywellMetrics;
    final double hairline = metrics.hairlineThickness(context);

    final Color resolvedBg = backgroundColor ??
        (useFinance ? semantic.groupedBackground : semantic.surfaceSubtle);
    final Color titleColor =
        useFinance ? semantic.labelPrimary : semantic.textPrimary;
    final Color separatorColor = useFinance
        ? semantic.separator.withValues(alpha: 0.72)
        : semantic.divider;

    final bool hasTitle =
        titleWidget != null || (title != null && title!.trim().isNotEmpty);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final double textScale = textScaler.scale(1.0);

    Widget buildCompactTitle() {
      if (titleWidget != null) {
        return titleWidget!;
      }
      if (title == null || title!.trim().isEmpty) {
        return const SizedBox.shrink();
      }
      return Semantics(
        header: true,
        child: Text(
          title!,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.headline(color: titleColor).copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    Widget buildLargeTitleNode() {
      if (titleWidget != null) {
        return titleWidget!;
      }
      if (title == null || title!.trim().isEmpty) {
        return const SizedBox.shrink();
      }
      return Semantics(
        header: true,
        child: Text(
          title!,
          style: (useFinance
                  ? DaywellTypography.title1(color: titleColor)
                  : DaywellTypography.largeTitle(color: titleColor))
              .copyWith(fontWeight: FontWeight.w700),
        ),
      );
    }

    Widget buildActionsWrap() {
      return Wrap(
        spacing: metrics.spacingXs,
        runSpacing: metrics.spacingXs,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: actions,
      );
    }

    final Widget headerBody = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool isBounded = constraints.hasBoundedWidth;

        if (largeTitle) {
          final EdgeInsetsGeometry topPadding = contentPadding ??
              EdgeInsets.fromLTRB(
                leading != null
                    ? metrics.spacingXs
                    : metrics.screenMarginHorizontal,
                metrics.spacingXs,
                metrics.screenMarginHorizontal,
                metrics.spacingXxs,
              );
          final bool stackTopRow = isBounded &&
              leading != null &&
              actions.isNotEmpty &&
              (constraints.maxWidth < 280.0 || textScale >= 1.85);

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (leading != null || actions.isNotEmpty)
                Padding(
                  padding: topPadding,
                  child: stackTopRow
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: leading!,
                            ),
                            SizedBox(height: metrics.spacingXxs),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: buildActionsWrap(),
                            ),
                          ],
                        )
                      : ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: metrics.minTouchTarget,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (leading != null) leading!,
                              if (actions.isNotEmpty)
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: buildActionsWrap(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
              if (hasTitle)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    metrics.screenMarginHorizontal,
                    useFinance ? 0.0 : metrics.spacingXxs,
                    metrics.screenMarginHorizontal,
                    useFinance ? metrics.spacingXs : metrics.spacingSm,
                  ),
                  child: buildLargeTitleNode(),
                ),
              if (bottom != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    metrics.screenMarginHorizontal,
                    0,
                    metrics.screenMarginHorizontal,
                    useFinance ? metrics.spacingSm : metrics.spacingCompact,
                  ),
                  child: bottom!,
                ),
            ],
          );
        }

        final EdgeInsetsGeometry compactPadding = contentPadding ??
            EdgeInsets.fromLTRB(
              leading != null
                  ? metrics.spacingXs
                  : metrics.screenMarginHorizontal,
              useFinance ? metrics.spacingXxs : metrics.spacingXs,
              metrics.spacingSm,
              useFinance ? metrics.spacingXxs : metrics.spacingXs,
            );
        final bool stackCompact = isBounded &&
            hasTitle &&
            actions.isNotEmpty &&
            (constraints.maxWidth < 300.0 ||
                (textScale >= 1.6 && actions.length > 1));

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: compactPadding,
              child: stackCompact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: metrics.minTouchTarget,
                          ),
                          child: Row(
                            children: [
                              if (leading != null) leading!,
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: buildActionsWrap(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            leading != null ? metrics.spacingSm : 0,
                            metrics.spacingXxs,
                            metrics.spacingXs,
                            metrics.spacingXxs,
                          ),
                          child: buildCompactTitle(),
                        ),
                      ],
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: metrics.minTouchTarget,
                      ),
                      child: Row(
                        children: [
                          if (leading != null) leading!,
                          if (hasTitle)
                            Expanded(child: buildCompactTitle())
                          else
                            const Spacer(),
                          if (actions.isNotEmpty) ...[
                            SizedBox(width: metrics.spacingXs),
                            Flexible(
                              flex: 0,
                              child: isBounded
                                  ? ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: constraints.maxWidth * 0.62,
                                      ),
                                      child: buildActionsWrap(),
                                    )
                                  : buildActionsWrap(),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
            if (bottom != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  metrics.screenMarginHorizontal,
                  0,
                  metrics.screenMarginHorizontal,
                  useFinance ? metrics.spacingSm : metrics.spacingCompact,
                ),
                child: bottom!,
              ),
          ],
        );
      },
    );

    final Widget barColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        headerBody,
        if (showBottomDivider)
          Divider(
            height: hairline,
            thickness: hairline,
            color: separatorColor,
          ),
      ],
    );

    return Material(
      color: resolvedBg,
      surfaceTintColor: Colors.transparent,
      child: includeSafeAreaTop
          ? SafeArea(bottom: false, child: barColumn)
          : barColumn,
    );
  }
}
