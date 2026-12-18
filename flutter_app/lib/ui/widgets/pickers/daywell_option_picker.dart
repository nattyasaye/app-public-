import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../cards/daywell_empty_state.dart';
import '../cards/daywell_grouped_section.dart';
import '../cards/daywell_list_row.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import '../inputs/daywell_search_field.dart';
import '../patterns/daywell_sheet.dart';

/// Descriptor for an option displayed inside [DaywellOptionPicker] or
/// [showDaywellOptionPicker].
@immutable
class DaywellOptionItem<T> {
  final Key? key;
  final T value;
  final String title;
  final String? subtitle;
  final String? supportingText;
  final String? trailingText;
  final Widget? leading;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final List<String> searchTerms;

  const DaywellOptionItem({
    required this.value,
    required this.title,
    this.key,
    this.subtitle,
    this.supportingText,
    this.trailingText,
    this.leading,
    this.leadingIcon,
    this.leadingIconColor,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.searchTerms = const <String>[],
  });
}

/// Reusable grouped option selector built over [DaywellGroupedSection],
/// [DaywellListRow], and optional [DaywellSearchField] filtering.
///
/// Designed additively under ADR-021 Stage 3.5 for Finance lists and modal
/// option sheets while preserving caller-owned selection state and non-Finance
/// module compatibility.
class DaywellOptionPicker<T> extends StatefulWidget {
  final List<DaywellOptionItem<T>> options;
  final T? selectedValue;
  final ValueChanged<T>? onSelected;
  final String? title;
  final String? subtitle;
  final String? sectionTitle;
  final String? footerText;
  final bool enableSearch;
  final TextEditingController? searchController;
  final String searchHintText;
  final String emptyMessage;
  final String emptySearchMessage;
  final String emptySearchSubtitle;
  final bool allowClear;
  final String clearLabel;
  final VoidCallback? onCleared;
  final ScrollController? scrollController;
  final bool showSeparators;
  final EdgeInsetsGeometry? padding;
  final bool _useFinanceStyle;

  const DaywellOptionPicker({
    super.key,
    required this.options,
    this.selectedValue,
    this.onSelected,
    this.title,
    this.subtitle,
    this.sectionTitle,
    this.footerText,
    this.enableSearch = false,
    this.searchController,
    this.searchHintText = 'Search options...',
    this.emptyMessage = 'No options available',
    this.emptySearchMessage = 'No matching options',
    this.emptySearchSubtitle = 'Try a different search term.',
    this.allowClear = false,
    this.clearLabel = 'Clear selection',
    this.onCleared,
    this.scrollController,
    this.showSeparators = true,
    this.padding,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped [DaywellOptionPicker] styled via
  /// [DaywellFinanceTheme].
  const DaywellOptionPicker.finance({
    super.key,
    required this.options,
    this.selectedValue,
    this.onSelected,
    this.title,
    this.subtitle,
    this.sectionTitle,
    this.footerText,
    this.enableSearch = false,
    this.searchController,
    this.searchHintText = 'Search options...',
    this.emptyMessage = 'No options available',
    this.emptySearchMessage = 'No matching options',
    this.emptySearchSubtitle = 'Try a different search term.',
    this.allowClear = false,
    this.clearLabel = 'Clear selection',
    this.onCleared,
    this.scrollController,
    this.showSeparators = true,
    this.padding,
  }) : _useFinanceStyle = true;

  @override
  State<DaywellOptionPicker<T>> createState() => _DaywellOptionPickerState<T>();
}

class _DaywellOptionPickerState<T> extends State<DaywellOptionPicker<T>> {
  TextEditingController? _internalSearchController;
  late TextEditingController _activeSearchController;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _attachSearchController(widget.searchController);
  }

  @override
  void didUpdateWidget(covariant DaywellOptionPicker<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchController != oldWidget.searchController) {
      _detachSearchController(oldWidget.searchController);
      _attachSearchController(widget.searchController);
    }
  }

  @override
  void dispose() {
    _detachSearchController(widget.searchController);
    super.dispose();
  }

  void _attachSearchController(TextEditingController? externalController) {
    if (externalController == null) {
      _internalSearchController = TextEditingController();
      _activeSearchController = _internalSearchController!;
    } else {
      _internalSearchController = null;
      _activeSearchController = externalController;
    }
    _query = _activeSearchController.text;
    _activeSearchController.addListener(_handleSearchChanged);
  }

  void _detachSearchController(TextEditingController? externalController) {
    _activeSearchController.removeListener(_handleSearchChanged);
    if (externalController == null) {
      _internalSearchController?.dispose();
      _internalSearchController = null;
    }
  }

  void _handleSearchChanged() {
    final nextQuery = _activeSearchController.text;
    if (nextQuery != _query && mounted) {
      setState(() => _query = nextQuery);
    }
  }

  void _clearSearch() {
    if (_activeSearchController.text.isEmpty) return;
    _activeSearchController.clear();
  }

  List<DaywellOptionItem<T>> _filterOptions() {
    final normalized = _query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return widget.options;
    }
    return widget.options.where((option) {
      if (option.title.toLowerCase().contains(normalized)) return true;
      final sub = option.subtitle;
      if (sub != null && sub.toLowerCase().contains(normalized)) return true;
      final support = option.supportingText;
      if (support != null && support.toLowerCase().contains(normalized)) {
        return true;
      }
      final trailing = option.trailingText;
      if (trailing != null && trailing.toLowerCase().contains(normalized)) {
        return true;
      }
      for (final term in option.searchTerms) {
        if (term.toLowerCase().contains(normalized)) return true;
      }
      return false;
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final bool useFinance =
        widget._useFinanceStyle || DaywellFinanceTheme.isActive(context);
    final ThemeData resolvedTheme = useFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);

    Widget buildBody(BuildContext themedContext) {
      final semantic = themedContext.daywellColors;
      final metrics = themedContext.daywellMetrics;
      final filtered = _filterOptions();
      final hasLeadingVisual = filtered.any(
        (item) => item.leading != null || item.leadingIcon != null,
      );
      final hasHeaderTitle =
          widget.title != null && widget.title!.trim().isNotEmpty;
      final hasHeaderSubtitle =
          widget.subtitle != null && widget.subtitle!.trim().isNotEmpty;
      final showClearAction = widget.allowClear &&
          widget.selectedValue != null &&
          widget.onCleared != null;

      final Widget? clearButton = showClearAction
          ? (useFinance
              ? DaywellButton.finance(
                  label: widget.clearLabel,
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: widget.onCleared,
                )
              : DaywellButton(
                  label: widget.clearLabel,
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: widget.onCleared,
                ))
          : null;

      final Widget? headerSection =
          (hasHeaderTitle || hasHeaderSubtitle || clearButton != null)
              ? _buildHeader(
                  themedContext,
                  semantic: semantic,
                  metrics: metrics,
                  hasTitle: hasHeaderTitle,
                  hasSubtitle: hasHeaderSubtitle,
                  clearButton: clearButton,
                )
              : null;

      final Widget? searchField = widget.enableSearch
          ? (useFinance
              ? DaywellSearchField.finance(
                  controller: _activeSearchController,
                  hintText: widget.searchHintText,
                )
              : DaywellSearchField(
                  controller: _activeSearchController,
                  hintText: widget.searchHintText,
                ))
          : null;

      final Widget optionsContent;
      if (widget.options.isEmpty) {
        optionsContent = useFinance
            ? DaywellEmptyState.finance(
                icon: DaywellIcons.filter,
                message: widget.emptyMessage,
                compact: true,
                grouped: true,
              )
            : DaywellEmptyState(
                icon: DaywellIcons.filter,
                message: widget.emptyMessage,
              );
      } else if (filtered.isEmpty) {
        optionsContent = useFinance
            ? DaywellEmptyState.finance(
                icon: DaywellIcons.search,
                message: widget.emptySearchMessage,
                subtitle: widget.emptySearchSubtitle,
                actionLabel: 'Clear search',
                actionIcon: DaywellIcons.clear,
                onActionPressed: _clearSearch,
                compact: true,
                grouped: true,
              )
            : DaywellEmptyState(
                icon: DaywellIcons.search,
                message: widget.emptySearchMessage,
                subtitle: widget.emptySearchSubtitle,
                actionLabel: 'Clear search',
                onActionPressed: _clearSearch,
              );
      } else {
        final double? separatorIndent = hasLeadingVisual
            ? DaywellGroupedSection.leadingIconSeparatorIndent(themedContext)
            : null;
        optionsContent = DaywellGroupedSection(
          title: widget.sectionTitle,
          footerText: widget.footerText,
          showSeparators: widget.showSeparators,
          separatorIndent: separatorIndent,
          children: [
            for (final option in filtered)
              _buildOptionRow(
                themedContext,
                option: option,
                semantic: semantic,
              ),
          ],
        );
      }

      if (widget.scrollController != null) {
        return ListView(
          controller: widget.scrollController,
          padding: widget.padding ??
              EdgeInsets.symmetric(
                horizontal: metrics.screenMarginHorizontal,
                vertical: metrics.spacingSm,
              ),
          children: [
            if (headerSection != null) ...[
              headerSection,
              SizedBox(height: metrics.spacingSm),
            ],
            if (searchField != null) ...[
              searchField,
              SizedBox(height: metrics.spacingCompact),
            ],
            optionsContent,
          ],
        );
      }

      Widget column = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (headerSection != null) ...[
            headerSection,
            SizedBox(height: metrics.spacingSm),
          ],
          if (searchField != null) ...[
            searchField,
            SizedBox(height: metrics.spacingCompact),
          ],
          optionsContent,
        ],
      );

      if (widget.padding != null) {
        column = Padding(padding: widget.padding!, child: column);
      }
      return column;
    }

    if (useFinance && !DaywellFinanceTheme.isActive(context)) {
      return Theme(
        data: resolvedTheme,
        child: Builder(builder: buildBody),
      );
    }
    return buildBody(context);
  }

  Widget _buildHeader(
    BuildContext context, {
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required bool hasTitle,
    required bool hasSubtitle,
    required Widget? clearButton,
  }) {
    final Widget copyColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasTitle)
          Semantics(
            header: true,
            child: Text(
              widget.title!,
              style: DaywellTypography.headline(color: semantic.labelPrimary),
            ),
          ),
        if (hasSubtitle) ...[
          if (hasTitle) SizedBox(height: metrics.spacingXxs),
          Text(
            widget.subtitle!,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
        ],
      ],
    );

    if (!hasTitle && !hasSubtitle && clearButton != null) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: clearButton,
      );
    }
    if (clearButton == null) {
      return copyColumn;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              copyColumn,
              SizedBox(width: metrics.spacingSm),
              clearButton,
            ],
          );
        }
        final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final bool shouldStack = constraints.maxWidth < 260.0 ||
            (constraints.maxWidth < 360.0 && textScale >= 1.6);
        if (shouldStack) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              copyColumn,
              SizedBox(height: metrics.spacingXs),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: clearButton,
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: copyColumn),
            SizedBox(width: metrics.spacingSm),
            clearButton,
          ],
        );
      },
    );
  }

  Widget _buildOptionRow(
    BuildContext context, {
    required DaywellOptionItem<T> option,
    required DaywellSemanticColors semantic,
  }) {
    final bool isSelected =
        widget.selectedValue != null && widget.selectedValue == option.value;
    final String effectiveSemanticLabel = option.semanticLabel ?? option.title;
    final String? effectiveSemanticHint =
        option.semanticHint ?? (isSelected ? 'Selected' : null);

    return DaywellListRow(
      key: option.key,
      leading: option.leading,
      leadingIcon: option.leadingIcon,
      leadingIconColor: option.leadingIconColor,
      title: option.title,
      subtitle: option.subtitle,
      supportingText: option.supportingText,
      trailingValue: option.trailingText,
      selected: isSelected,
      enabled: option.enabled,
      semanticLabel: effectiveSemanticLabel,
      semanticHint: effectiveSemanticHint,
      trailingAccessory: isSelected
          ? Icon(
              DaywellIcons.check,
              size: DaywellIconSize.md,
              color: option.enabled ? semantic.tint : semantic.labelQuaternary,
            )
          : null,
      onTap: option.enabled && widget.onSelected != null
          ? () => widget.onSelected!(option.value)
          : null,
    );
  }
}

/// Presents a [DaywellOptionPicker] inside a token-driven [showDaywellSheet].
///
/// Selecting an enabled option closes the sheet and resolves with that
/// option's value. Dismissing via barrier tap, drag-down, Android Back, or the
/// Cancel action closes the sheet and returns `null` without mutating caller
/// state or invoking [onCleared]. Tapping [clearLabel] invokes [onCleared] and
/// closes the sheet with `null`.
Future<T?> showDaywellOptionPicker<T>({
  required BuildContext context,
  required List<DaywellOptionItem<T>> options,
  T? selectedValue,
  String? title,
  String? subtitle,
  String? sectionTitle,
  String? footerText,
  bool enableSearch = false,
  String searchHintText = 'Search options...',
  String emptyMessage = 'No options available',
  String emptySearchMessage = 'No matching options',
  String emptySearchSubtitle = 'Try a different search term.',
  bool allowClear = false,
  String clearLabel = 'Clear selection',
  VoidCallback? onCleared,
  String cancelLabel = 'Cancel',
  DaywellSheetDetent? detent,
  bool? useFinanceTheme,
  bool isDismissible = true,
}) {
  final bool resolvedFinance =
      useFinanceTheme ?? DaywellFinanceTheme.isActive(context);
  final DaywellSheetDetent resolvedDetent = detent ??
      ((enableSearch || options.length > 6)
          ? DaywellSheetDetent.medium
          : DaywellSheetDetent.fit);

  Widget buildSheetHeader(BuildContext sheetContext) {
    final semantic = sheetContext.daywellColors;
    final metrics = sheetContext.daywellMetrics;
    final hasTitle = title != null && title.trim().isNotEmpty;
    final hasSubtitle = subtitle != null && subtitle.trim().isNotEmpty;

    final Widget cancelButton = resolvedFinance
        ? DaywellButton.finance(
            label: cancelLabel,
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => Navigator.of(sheetContext).pop(null),
          )
        : DaywellButton(
            label: cancelLabel,
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            onPressed: () => Navigator.of(sheetContext).pop(null),
          );

    final Widget copyColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasTitle)
          Semantics(
            header: true,
            child: Text(
              title,
              style: DaywellTypography.title3(
                color: semantic.labelPrimary,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        if (hasSubtitle) ...[
          if (hasTitle) SizedBox(height: metrics.spacingXxs),
          Text(
            subtitle,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
        ],
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingXs,
        metrics.screenMarginHorizontal,
        metrics.spacingSm,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final bool stackHeader = constraints.hasBoundedWidth &&
              (hasTitle || hasSubtitle) &&
              (constraints.maxWidth < 260.0 ||
                  (constraints.maxWidth < 360.0 && textScale >= 1.6));
          if (stackHeader) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                copyColumn,
                SizedBox(height: metrics.spacingXs),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: cancelButton,
                ),
              ],
            );
          }
          if (!hasTitle && !hasSubtitle) {
            return Align(
              alignment: AlignmentDirectional.centerEnd,
              child: cancelButton,
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: copyColumn),
              SizedBox(width: metrics.spacingSm),
              cancelButton,
            ],
          );
        },
      ),
    );
  }

  Widget buildPickerContent(
    BuildContext sheetContext, {
    ScrollController? scrollController,
  }) {
    final metrics = sheetContext.daywellMetrics;
    final EdgeInsetsGeometry contentPadding = EdgeInsets.fromLTRB(
      metrics.screenMarginHorizontal,
      0.0,
      metrics.screenMarginHorizontal,
      metrics.spacingMd,
    );
    final VoidCallback? handleClear = onCleared == null
        ? null
        : () {
            onCleared();
            Navigator.of(sheetContext).pop(null);
          };

    if (resolvedFinance) {
      return DaywellOptionPicker<T>.finance(
        options: options,
        selectedValue: selectedValue,
        sectionTitle: sectionTitle,
        footerText: footerText,
        enableSearch: enableSearch,
        searchHintText: searchHintText,
        emptyMessage: emptyMessage,
        emptySearchMessage: emptySearchMessage,
        emptySearchSubtitle: emptySearchSubtitle,
        allowClear: allowClear && onCleared != null,
        clearLabel: clearLabel,
        scrollController: scrollController,
        padding: contentPadding,
        onSelected: (value) => Navigator.of(sheetContext).pop(value),
        onCleared: handleClear,
      );
    }

    return DaywellOptionPicker<T>(
      options: options,
      selectedValue: selectedValue,
      sectionTitle: sectionTitle,
      footerText: footerText,
      enableSearch: enableSearch,
      searchHintText: searchHintText,
      emptyMessage: emptyMessage,
      emptySearchMessage: emptySearchMessage,
      emptySearchSubtitle: emptySearchSubtitle,
      allowClear: allowClear && onCleared != null,
      clearLabel: clearLabel,
      scrollController: scrollController,
      padding: contentPadding,
      onSelected: (value) => Navigator.of(sheetContext).pop(value),
      onCleared: handleClear,
    );
  }

  if (resolvedDetent == DaywellSheetDetent.fit) {
    return showDaywellSheet<T>(
      context: context,
      detent: DaywellSheetDetent.fit,
      isDismissible: isDismissible,
      useFinanceTheme: resolvedFinance,
      builder: (BuildContext sheetContext) {
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildSheetHeader(sheetContext),
              buildPickerContent(sheetContext),
            ],
          ),
        );
      },
    );
  }

  return showDaywellSheet<T>(
    context: context,
    detent: resolvedDetent,
    isDismissible: isDismissible,
    useFinanceTheme: resolvedFinance,
    scrollableBuilder: (
      BuildContext sheetContext,
      ScrollController scrollController,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildSheetHeader(sheetContext),
          Expanded(
            child: buildPickerContent(
              sheetContext,
              scrollController: scrollController,
            ),
          ),
        ],
      );
    },
  );
}
