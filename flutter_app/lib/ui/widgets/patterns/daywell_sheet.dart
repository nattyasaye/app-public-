import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import 'daywell_unsaved_changes_dialog.dart';

/// Sizing preset for sheets presented by [showDaywellSheet].
enum DaywellSheetDetent {
  /// Wraps intrinsic content height cleanly up to the available viewport height.
  fit,

  /// Starts at a medium sheet height (~58%) and can expand to large (~92%).
  medium,

  /// Starts near full sheet height (~92%) and supports scrollable drag resizing.
  large,
}

/// Builder receiving the [DraggableScrollableSheet] [ScrollController] for
/// medium and large detents.
typedef DaywellSheetScrollableBuilder = Widget Function(
  BuildContext context,
  ScrollController scrollController,
);

/// Stable widget keys exposed by [showDaywellSheet] for semantic and widget
/// verification without coupling to localized copy.
class DaywellSheetKeys {
  const DaywellSheetKeys._();

  static const ValueKey<String> surfaceKey = ValueKey<String>(
    'daywell_sheet_surface',
  );
  static const ValueKey<String> grabberKey = ValueKey<String>(
    'daywell_sheet_grabber',
  );
}

/// Subtle pill-shaped drag indicator shown at the top of sheets presented by
/// [showDaywellSheet], styled solely from canonical [DaywellSemanticColors] and
/// [DaywellLayoutMetrics].
class DaywellSheetGrabber extends StatelessWidget {
  static const double grabberWidth = 36.0;
  static const double grabberHeight = 4.0;

  const DaywellSheetGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.only(
          top: metrics.spacingSm,
          bottom: metrics.spacingXs,
        ),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: semantic.labelQuaternary,
              borderRadius: BorderRadius.circular(metrics.pillRadius),
            ),
            child: const SizedBox(
              width: grabberWidth,
              height: grabberHeight,
            ),
          ),
        ),
      ),
    );
  }
}

/// Presents a rounded, token-driven bottom sheet with consistent top grabber,
/// barrier scrim, SafeArea handling, keyboard inset adaptation, optional
/// [DraggableScrollableSheet] detents, preserved [Future<T?>] return contract,
/// and unified unsaved-changes interception across Android Back, barrier tap,
/// and downward drag gestures.
///
/// Theme isolation under ADR-021:
/// - When [useFinanceTheme] is `true` (or omitted inside an active
///   [FinanceThemeScope]), applies [DaywellFinanceTheme] and uses
///   `semantic.groupedElevatedBackground`.
/// - When [useFinanceTheme] is `false` (or omitted outside Finance), retains
///   the caller's ambient [ThemeData] without altering global [DaywellTheme] or
///   other modules' sheets.
Future<T?> showDaywellSheet<T>({
  required BuildContext context,
  WidgetBuilder? builder,
  DaywellSheetScrollableBuilder? scrollableBuilder,
  DaywellSheetDetent detent = DaywellSheetDetent.fit,
  double? initialChildSize,
  double? minChildSize,
  double? maxChildSize,
  bool showGrabber = true,
  bool useSafeArea = true,
  bool applyBottomSafeArea = true,
  bool handleKeyboardInsets = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? useFinanceTheme,
  bool Function()? hasUnsavedChanges,
  Future<bool> Function(BuildContext sheetContext)? onConfirmDismiss,
  Future<void> Function(BuildContext sheetContext)? onSaveUnsavedChanges,
  T? discardResult,
  String unsavedChangesTitle = 'Unsaved Changes',
  String unsavedChangesMessage =
      'You have unsaved changes. Save before leaving?',
  String unsavedChangesSaveLabel = 'Save',
  String unsavedChangesDiscardLabel = 'Discard',
  String unsavedChangesCancelLabel = 'Cancel',
}) {
  assert(
    builder != null || scrollableBuilder != null,
    'showDaywellSheet requires either builder or scrollableBuilder.',
  );

  final shouldUseFinanceTheme =
      useFinanceTheme ?? DaywellFinanceTheme.isActive(context);
  final resolvedTheme = shouldUseFinanceTheme
      ? DaywellFinanceTheme.fromContext(context)
      : Theme.of(context);
  final semantic = resolvedTheme.extension<DaywellSemanticColors>() ??
      (resolvedTheme.brightness == Brightness.dark
          ? const DaywellSemanticColors.dark()
          : const DaywellSemanticColors.light());
  final metrics = resolvedTheme.extension<DaywellLayoutMetrics>() ??
      (resolvedTheme.brightness == Brightness.dark
          ? const DaywellLayoutMetrics.dark()
          : const DaywellLayoutMetrics.light());
  final isDark = resolvedTheme.brightness == Brightness.dark;
  final surfaceColor = shouldUseFinanceTheme
      ? semantic.groupedElevatedBackground
      : semantic.elevated;
  final barrierColor =
      resolvedTheme.colorScheme.scrim.withValues(alpha: isDark ? 0.52 : 0.36);
  final topRadius = BorderRadius.vertical(
    top: Radius.circular(metrics.sheetTopRadius),
  );
  final sheetShape = RoundedRectangleBorder(borderRadius: topRadius);
  final hasDismissGuard = hasUnsavedChanges != null || onConfirmDismiss != null;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag && !hasDismissGuard,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: barrierColor,
    elevation: metrics.elevationNone,
    builder: (BuildContext modalContext) => Theme(
      data: resolvedTheme,
      child: _DaywellSheetHost<T>(
        sheetTheme: resolvedTheme,
        surfaceColor: surfaceColor,
        sheetShape: sheetShape,
        useFinanceTheme: shouldUseFinanceTheme,
        detent: detent,
        initialChildSize: initialChildSize,
        minChildSize: minChildSize,
        maxChildSize: maxChildSize,
        showGrabber: showGrabber,
        applyBottomSafeArea: applyBottomSafeArea,
        handleKeyboardInsets: handleKeyboardInsets,
        enableDrag: enableDrag,
        hasUnsavedChanges: hasUnsavedChanges,
        onConfirmDismiss: onConfirmDismiss,
        onSaveUnsavedChanges: onSaveUnsavedChanges,
        discardResult: discardResult,
        unsavedChangesTitle: unsavedChangesTitle,
        unsavedChangesMessage: unsavedChangesMessage,
        unsavedChangesSaveLabel: unsavedChangesSaveLabel,
        unsavedChangesDiscardLabel: unsavedChangesDiscardLabel,
        unsavedChangesCancelLabel: unsavedChangesCancelLabel,
        builder: builder,
        scrollableBuilder: scrollableBuilder,
      ),
    ),
  );
}

class _DaywellSheetHost<T> extends StatefulWidget {
  final ThemeData sheetTheme;
  final Color surfaceColor;
  final ShapeBorder sheetShape;
  final bool useFinanceTheme;
  final DaywellSheetDetent detent;
  final double? initialChildSize;
  final double? minChildSize;
  final double? maxChildSize;
  final bool showGrabber;
  final bool applyBottomSafeArea;
  final bool handleKeyboardInsets;
  final bool enableDrag;
  final bool Function()? hasUnsavedChanges;
  final Future<bool> Function(BuildContext sheetContext)? onConfirmDismiss;
  final Future<void> Function(BuildContext sheetContext)? onSaveUnsavedChanges;
  final T? discardResult;
  final String unsavedChangesTitle;
  final String unsavedChangesMessage;
  final String unsavedChangesSaveLabel;
  final String unsavedChangesDiscardLabel;
  final String unsavedChangesCancelLabel;
  final WidgetBuilder? builder;
  final DaywellSheetScrollableBuilder? scrollableBuilder;

  const _DaywellSheetHost({
    required this.sheetTheme,
    required this.surfaceColor,
    required this.sheetShape,
    required this.useFinanceTheme,
    required this.detent,
    required this.initialChildSize,
    required this.minChildSize,
    required this.maxChildSize,
    required this.showGrabber,
    required this.applyBottomSafeArea,
    required this.handleKeyboardInsets,
    required this.enableDrag,
    required this.hasUnsavedChanges,
    required this.onConfirmDismiss,
    required this.onSaveUnsavedChanges,
    required this.discardResult,
    required this.unsavedChangesTitle,
    required this.unsavedChangesMessage,
    required this.unsavedChangesSaveLabel,
    required this.unsavedChangesDiscardLabel,
    required this.unsavedChangesCancelLabel,
    required this.builder,
    required this.scrollableBuilder,
  });

  @override
  State<_DaywellSheetHost<T>> createState() => _DaywellSheetHostState<T>();
}

class _DaywellSheetHostState<T> extends State<_DaywellSheetHost<T>> {
  static const double _dismissDragThreshold = 72.0;
  static const double _dismissFlingVelocity = 350.0;

  ScrollController? _fallbackScrollController;
  bool _isPromptingDismiss = false;
  bool _allowImmediatePop = false;
  double _dragOffset = 0.0;
  double _overscrollDistance = 0.0;
  bool _dismissHandledForOverscroll = false;
  late double _currentExtent;

  bool get _hasDismissGuard =>
      widget.hasUnsavedChanges != null || widget.onConfirmDismiss != null;

  double get _effectiveMinSize {
    final fallback = switch (widget.detent) {
      DaywellSheetDetent.fit => 0.25,
      DaywellSheetDetent.medium => 0.36,
      DaywellSheetDetent.large => 0.50,
    };
    return (widget.minChildSize ?? fallback).clamp(0.1, 0.95);
  }

  double get _effectiveMaxSize {
    final fallback = switch (widget.detent) {
      DaywellSheetDetent.fit => 0.94,
      DaywellSheetDetent.medium => 0.92,
      DaywellSheetDetent.large => 0.96,
    };
    return (widget.maxChildSize ?? fallback).clamp(_effectiveMinSize, 1.0);
  }

  double get _effectiveInitialSize {
    final fallback = switch (widget.detent) {
      DaywellSheetDetent.fit => 0.58,
      DaywellSheetDetent.medium => 0.58,
      DaywellSheetDetent.large => 0.92,
    };
    return (widget.initialChildSize ?? fallback)
        .clamp(_effectiveMinSize, _effectiveMaxSize);
  }

  @override
  void initState() {
    super.initState();
    _currentExtent = _effectiveInitialSize;
    if (widget.detent == DaywellSheetDetent.fit &&
        widget.scrollableBuilder != null) {
      _fallbackScrollController = ScrollController();
    }
  }

  @override
  void dispose() {
    _fallbackScrollController?.dispose();
    super.dispose();
  }

  bool _isDirty() => widget.hasUnsavedChanges?.call() ?? false;

  Future<DaywellUnsavedChangesAction> _showUnsavedChangesPrompt() async {
    final result = await showDialog<DaywellUnsavedChangesAction>(
      context: context,
      builder: (BuildContext dialogContext) {
        final VoidCallback? handleSave = widget.onSaveUnsavedChanges != null
            ? () => Navigator.of(dialogContext).pop(
                  DaywellUnsavedChangesAction.save,
                )
            : null;
        void handleDiscard() => Navigator.of(dialogContext).pop(
              DaywellUnsavedChangesAction.discard,
            );
        void handleCancel() => Navigator.of(dialogContext).pop(
              DaywellUnsavedChangesAction.cancel,
            );
        return Theme(
          data: widget.sheetTheme,
          child: widget.useFinanceTheme
              ? DaywellUnsavedChangesDialog.finance(
                  title: widget.unsavedChangesTitle,
                  message: widget.unsavedChangesMessage,
                  showSave: widget.onSaveUnsavedChanges != null,
                  saveLabel: widget.unsavedChangesSaveLabel,
                  discardLabel: widget.unsavedChangesDiscardLabel,
                  cancelLabel: widget.unsavedChangesCancelLabel,
                  onSave: handleSave,
                  onDiscard: handleDiscard,
                  onCancel: handleCancel,
                )
              : DaywellUnsavedChangesDialog(
                  title: widget.unsavedChangesTitle,
                  message: widget.unsavedChangesMessage,
                  showSave: widget.onSaveUnsavedChanges != null,
                  saveLabel: widget.unsavedChangesSaveLabel,
                  discardLabel: widget.unsavedChangesDiscardLabel,
                  cancelLabel: widget.unsavedChangesCancelLabel,
                  onSave: handleSave,
                  onDiscard: handleDiscard,
                  onCancel: handleCancel,
                ),
        );
      },
    );
    return result ?? DaywellUnsavedChangesAction.cancel;
  }

  Future<void> _attemptDismiss() async {
    if (_isPromptingDismiss || _allowImmediatePop || !mounted) return;
    final hasCustomConfirm = widget.onConfirmDismiss != null;
    final isDirty = _isDirty();

    if (!isDirty && !hasCustomConfirm) {
      _allowImmediatePop = true;
      Navigator.of(context).pop(widget.discardResult);
      return;
    }

    _isPromptingDismiss = true;
    try {
      if (hasCustomConfirm) {
        final allow = await widget.onConfirmDismiss!(context);
        if (!mounted) return;
        if (allow) {
          _allowImmediatePop = true;
          Navigator.of(context).pop(widget.discardResult);
        }
        return;
      }

      final action = await _showUnsavedChangesPrompt();
      if (!mounted) return;
      if (action == DaywellUnsavedChangesAction.save) {
        final onSave = widget.onSaveUnsavedChanges;
        if (onSave != null) {
          await onSave(context);
        }
      } else if (action == DaywellUnsavedChangesAction.discard) {
        _allowImmediatePop = true;
        Navigator.of(context).pop(widget.discardResult);
      }
    } finally {
      if (mounted) {
        _isPromptingDismiss = false;
      }
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!widget.enableDrag || !_hasDismissGuard) return;
    if (details.delta.dy > 0 || _dragOffset > 0) {
      setState(() {
        _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, 220.0);
      });
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!widget.enableDrag || !_hasDismissGuard) return;
    final shouldDismiss = _dragOffset >= _dismissDragThreshold ||
        details.velocity.pixelsPerSecond.dy >= _dismissFlingVelocity;
    if (_dragOffset != 0.0) {
      setState(() {
        _dragOffset = 0.0;
      });
    }
    if (shouldDismiss) {
      unawaited(_attemptDismiss());
    }
  }

  void _handleDragCancel() {
    if (_dragOffset != 0.0) {
      setState(() {
        _dragOffset = 0.0;
      });
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!widget.enableDrag) return false;
    final canDismissAtExtent = widget.detent == DaywellSheetDetent.fit ||
        _currentExtent <= _effectiveMinSize + 0.01;

    if (notification is ScrollStartNotification) {
      _overscrollDistance = 0.0;
      _dismissHandledForOverscroll = false;
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && canDismissAtExtent) {
        _overscrollDistance += -notification.overscroll;
        if (_overscrollDistance >= _dismissDragThreshold * 1.4 &&
            !_dismissHandledForOverscroll) {
          _dismissHandledForOverscroll = true;
          _overscrollDistance = 0.0;
          unawaited(_attemptDismiss());
        }
      } else if (notification.overscroll > 0) {
        _overscrollDistance = 0.0;
      }
    } else if (notification is ScrollEndNotification) {
      if (_overscrollDistance >= _dismissDragThreshold &&
          !_dismissHandledForOverscroll) {
        _dismissHandledForOverscroll = true;
        _overscrollDistance = 0.0;
        unawaited(_attemptDismiss());
      } else {
        _overscrollDistance = 0.0;
        _dismissHandledForOverscroll = false;
      }
    }
    return false;
  }

  Widget _buildSurfaceContainer(
    BuildContext context, {
    required WidgetBuilder childBuilder,
  }) {
    final viewInsetsBottom = widget.handleKeyboardInsets
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;
    final applyBottomSafe =
        widget.applyBottomSafeArea && viewInsetsBottom == 0.0;

    return Material(
      key: DaywellSheetKeys.surfaceKey,
      color: widget.surfaceColor,
      shape: widget.sheetShape,
      clipBehavior: Clip.antiAlias,
      elevation: context.daywellMetrics.elevationNone,
      child: SafeArea(
        top: false,
        bottom: applyBottomSafe,
        child: MediaQuery.removeViewInsets(
          removeBottom: widget.handleKeyboardInsets,
          context: context,
          child: Builder(
            builder: (BuildContext innerContext) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.showGrabber)
                  const DaywellSheetGrabber(
                    key: DaywellSheetKeys.grabberKey,
                  ),
                childBuilder(innerContext),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewInsetsBottom = widget.handleKeyboardInsets
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;

    Widget content;
    if (widget.detent == DaywellSheetDetent.fit) {
      content = _buildSurfaceContainer(
        context,
        childBuilder: (BuildContext innerContext) {
          final body = widget.scrollableBuilder != null
              ? widget.scrollableBuilder!(
                  innerContext,
                  _fallbackScrollController!,
                )
              : widget.builder!(innerContext);
          return Flexible(child: body);
        },
      );
    } else {
      final initialSize = _effectiveInitialSize;
      final minSize = _effectiveMinSize;
      final maxSize = _effectiveMaxSize;
      final snapSizes = maxSize > initialSize
          ? <double>[initialSize, maxSize]
          : <double>[initialSize];

      content = NotificationListener<DraggableScrollableNotification>(
        onNotification: (notification) {
          _currentExtent = notification.extent;
          return false;
        },
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: initialSize,
          minChildSize: minSize,
          maxChildSize: maxSize,
          snap: true,
          snapSizes: snapSizes,
          builder: (
            BuildContext sheetContext,
            ScrollController scrollController,
          ) {
            return _buildSurfaceContainer(
              sheetContext,
              childBuilder: (BuildContext innerContext) {
                final innerChild = widget.scrollableBuilder != null
                    ? widget.scrollableBuilder!(innerContext, scrollController)
                    : SingleChildScrollView(
                        controller: scrollController,
                        child: widget.builder!(innerContext),
                      );
                return Expanded(child: innerChild);
              },
            );
          },
        ),
      );
    }

    Widget wrapped = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: content,
    );

    if (_hasDismissGuard && widget.enableDrag) {
      wrapped = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: _handleDragUpdate,
        onVerticalDragEnd: _handleDragEnd,
        onVerticalDragCancel: _handleDragCancel,
        child: Transform.translate(
          offset: Offset(0, _dragOffset),
          child: wrapped,
        ),
      );
    }

    if (viewInsetsBottom > 0) {
      wrapped = Padding(
        padding: EdgeInsets.only(bottom: viewInsetsBottom),
        child: wrapped,
      );
    }

    return PopScope<T?>(
      canPop: !_hasDismissGuard || _allowImmediatePop,
      onPopInvokedWithResult: (bool didPop, T? _) {
        if (didPop || !_hasDismissGuard) return;
        if (!_isDirty() && widget.onConfirmDismiss == null) {
          final navigator = Navigator.of(context);
          Future<void>.microtask(() {
            if (mounted && !_allowImmediatePop && navigator.mounted) {
              _allowImmediatePop = true;
              navigator.pop(widget.discardResult);
            }
          });
          return;
        }
        unawaited(_attemptDismiss());
      },
      child: wrapped,
    );
  }
}
