import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';

/// Viewport width preset used inside [DaywellFinanceShowcase].
enum DaywellFinanceShowcaseWidth {
  full,
  phone390,
  narrow320,
}

/// Developer-only showcase demonstrating the Stage 3.1–3.7 Finance pilot
/// component library under [DaywellFinanceTheme].
///
/// Uses only static local preview state with zero database, controller, or
/// network access, and stays outside ordinary user navigation.
class DaywellFinanceShowcase extends StatefulWidget {
  static const Key themeToggleKey = ValueKey<String>(
    'finance_showcase_theme_toggle',
  );
  static const Key scaleToggleKey = ValueKey<String>(
    'finance_showcase_scale_toggle',
  );
  static const Key widthToggleKey = ValueKey<String>(
    'finance_showcase_width_toggle',
  );

  const DaywellFinanceShowcase({super.key});

  @override
  State<DaywellFinanceShowcase> createState() => _DaywellFinanceShowcaseState();
}

class _DaywellFinanceShowcaseState extends State<DaywellFinanceShowcase> {
  Brightness? _overrideBrightness;
  double _textScale = 1.0;
  DaywellFinanceShowcaseWidth _widthPreset = DaywellFinanceShowcaseWidth.full;

  final TextEditingController _merchantController = TextEditingController(
    text: 'Kaldi Coffee',
  );
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  bool _buttonLoading = false;
  String? _dropdownCategory = 'food';
  String? _pickerAccount = 'cbe';
  bool _smsAutoScan = true;
  bool? _reconcileChecked = true;
  String _selectedCurrencyMode = 'etb';
  String _selectedSegment = 'month';
  int _stepperCount = 3;

  CalendarDate? _selectedDate = CalendarDate(year: 2026, month: 9, day: 10);
  DayTimeOfDay? _selectedTime = const DayTimeOfDay(hour: 14, minute: 30);
  CalendarSystem _calendarSystem = CalendarSystem.ethiopian;
  int _calendarYear = 2019;
  int _calendarMonth = 1;
  String? _sheetOptionValue = 'groceries';

  String _lastMenuAction = 'None';
  String _lastDialogOutcome = 'None';
  bool _showDismissibleBanner = true;
  DaywellContentStatus _contentStatus = DaywellContentStatus.content;

  static const List<DaywellOptionItem<String>> _sampleAccountOptions =
      <DaywellOptionItem<String>>[
    DaywellOptionItem<String>(
      value: 'cbe',
      title: 'CBE Savings',
      subtitle: 'ETB •• 4412',
      trailingText: '12,450.00 ETB',
      leadingIcon: DaywellIcons.bank,
      searchTerms: <String>['bank', 'cbe', 'savings'],
    ),
    DaywellOptionItem<String>(
      value: 'telebirr',
      title: 'Telebirr Wallet',
      subtitle: 'Mobile Money • ETB',
      trailingText: '1,820.50 ETB',
      leadingIcon: DaywellIcons.smartphone,
      searchTerms: <String>['mobile', 'wallet', 'telebirr'],
    ),
    DaywellOptionItem<String>(
      value: 'cash',
      title: 'Cash Wallet',
      subtitle: 'Physical Cash • ETB',
      trailingText: '950.00 ETB',
      leadingIcon: DaywellIcons.payments,
      searchTerms: <String>['cash', 'notes'],
    ),
    DaywellOptionItem<String>(
      value: 'frozen',
      title: 'Archived Vault',
      subtitle: 'Read-only historical account',
      leadingIcon: DaywellIcons.archive,
      enabled: false,
    ),
  ];

  static const List<DaywellOptionItem<String>> _sampleBudgetOptions =
      <DaywellOptionItem<String>>[
    DaywellOptionItem<String>(
      value: 'groceries',
      title: 'Groceries & Produce',
      subtitle: 'Monthly household limit',
      trailingText: '3,200 ETB',
      leadingIcon: DaywellIcons.category,
    ),
    DaywellOptionItem<String>(
      value: 'transport',
      title: 'Transport & Fuel',
      subtitle: 'Commute and ride shares',
      trailingText: '1,400 ETB',
      leadingIcon: DaywellIcons.transfer,
    ),
    DaywellOptionItem<String>(
      value: 'utilities',
      title: 'Utilities & Airtime',
      subtitle: 'Electric, water, mobile data',
      trailingText: '980 ETB',
      leadingIcon: DaywellIcons.receipt,
    ),
  ];

  @override
  void dispose() {
    _merchantController.dispose();
    _noteController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Brightness _effectiveBrightness(BuildContext context) {
    return _overrideBrightness ?? Theme.of(context).brightness;
  }

  String _accountLabel(String? value) {
    for (final DaywellOptionItem<String> item in _sampleAccountOptions) {
      if (item.value == value) {
        return item.title;
      }
    }
    return 'Select account';
  }

  Future<void> _openAccountOptionPicker(BuildContext context) async {
    final String? result = await showDaywellOptionPicker<String>(
      context: context,
      title: 'Choose Account',
      subtitle: 'Static showcase options (no ledger writes)',
      sectionTitle: 'Active ETB Accounts',
      options: _sampleAccountOptions,
      selectedValue: _pickerAccount,
      enableSearch: true,
      allowClear: true,
      clearLabel: 'Clear account',
      useFinanceTheme: true,
    );
    if (!mounted) return;
    setState(() {
      if (result == '') {
        _pickerAccount = null;
        _lastDialogOutcome = 'Account cleared';
      } else if (result != null) {
        _pickerAccount = result;
        _lastDialogOutcome = 'Picked account: ${_accountLabel(result)}';
      } else {
        _lastDialogOutcome = 'Option picker cancelled';
      }
    });
  }

  Future<void> _openConfirmation(
    BuildContext context, {
    required bool destructive,
  }) async {
    final bool confirmed = await DaywellConfirmationDialog.showFinance(
      context,
      title: destructive ? 'Void Sample Entry?' : 'Approve Sample Draft?',
      message: destructive
          ? 'Voiding marks this local preview entry voided without deletion.'
          : 'This static preview simulates confirming an entry action.',
      confirmLabel: destructive ? 'Void Entry' : 'Approve',
      isDestructive: destructive,
      icon: destructive ? DaywellIcons.voided : DaywellIcons.checkCircleOutline,
    );
    if (!mounted) return;
    setState(() {
      _lastDialogOutcome = confirmed
          ? (destructive ? 'Destructive confirmed' : 'Standard confirmed')
          : 'Confirmation cancelled';
    });
  }

  Future<void> _openUnsavedChanges(BuildContext context) async {
    final DaywellUnsavedChangesAction action =
        await DaywellUnsavedChangesDialog.showFinance(
      context,
      title: 'Discard Preview Edits?',
      message: 'Save or discard your local showcase edits before closing.',
    );
    if (!mounted) return;
    setState(() {
      _lastDialogOutcome = 'Unsaved prompt: ${action.name}';
    });
  }

  Future<void> _openActionSheet(BuildContext context) async {
    final String? action = await showDaywellActionSheet<String>(
      context: context,
      title: 'Sample Entry Actions',
      message: 'Grouped standard actions above destructive void option.',
      useFinanceTheme: true,
      actions: const <DaywellMenuAction<String>>[
        DaywellMenuAction<String>(
          value: 'edit',
          label: 'Edit Details',
          subtitle: 'Adjust local preview amount or category',
          icon: DaywellIcons.edit,
        ),
        DaywellMenuAction<String>(
          value: 'duplicate',
          label: 'Duplicate Template',
          icon: DaywellIcons.copy,
        ),
        DaywellMenuAction<String>(
          value: 'locked',
          label: 'Locked Action',
          subtitle: 'Unavailable in current state',
          icon: DaywellIcons.lock,
          enabled: false,
        ),
        DaywellMenuAction<String>(
          value: 'void',
          label: 'Void Sample Entry',
          subtitle: 'Immutable reversal preview',
          icon: DaywellIcons.voided,
          isDestructive: true,
        ),
      ],
    );
    if (!mounted) return;
    setState(() {
      _lastDialogOutcome =
          action != null ? 'Action sheet: $action' : 'Action sheet cancelled';
    });
  }

  void _switchCalendarSystem(CalendarSystem nextSystem) {
    if (nextSystem == _calendarSystem) return;
    setState(() {
      _calendarSystem = nextSystem;
      if (nextSystem == CalendarSystem.ethiopian) {
        _calendarYear = 2019;
        _calendarMonth = 1;
      } else {
        _calendarYear = 2026;
        _calendarMonth = 9;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = _effectiveBrightness(context);
    final double dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final ThemeData financeTheme = DaywellFinanceTheme.forBrightness(
      brightness,
      devicePixelRatio: dpr,
    );
    final DaywellSemanticColors semantic =
        financeTheme.extension<DaywellSemanticColors>() ??
            context.daywellColors;
    final DaywellLayoutMetrics metrics =
        financeTheme.extension<DaywellLayoutMetrics>() ??
            context.daywellMetrics;

    return Theme(
      data: financeTheme,
      child: FinanceThemeScope(
        child: ScaffoldMessenger(
          child: Builder(
            builder: (BuildContext scopedContext) {
              final MediaQueryData media = MediaQuery.of(scopedContext);
              final double? maxPreviewWidth = switch (_widthPreset) {
                DaywellFinanceShowcaseWidth.full => null,
                DaywellFinanceShowcaseWidth.phone390 => 390.0,
                DaywellFinanceShowcaseWidth.narrow320 => 320.0,
              };

              return Scaffold(
                backgroundColor: semantic.groupedBackground,
                appBar: AppBar(
                  title: const Text('Finance Component Showcase'),
                  actions: <Widget>[
                    DaywellIconButton(
                      icon: brightness == Brightness.dark
                          ? DaywellIcons.streak
                          : DaywellIcons.palette,
                      tooltip: 'Toggle Light/Dark preview',
                      onPressed: () {
                        setState(() {
                          _overrideBrightness = brightness == Brightness.dark
                              ? Brightness.light
                              : Brightness.dark;
                        });
                      },
                    ),
                  ],
                ),
                body: SafeArea(
                  child: LayoutBuilder(
                    builder: (
                      BuildContext layoutContext,
                      BoxConstraints constraints,
                    ) {
                      final double? boundedWidth = maxPreviewWidth != null
                          ? math.min(maxPreviewWidth, constraints.maxWidth)
                          : null;

                      final Widget listContent = MediaQuery(
                        data: media.copyWith(
                          textScaler: TextScaler.linear(_textScale),
                        ),
                        child: ListView(
                          padding: EdgeInsets.symmetric(
                            horizontal: metrics.screenMarginHorizontal,
                            vertical: metrics.spacingMd,
                          ),
                          children: <Widget>[
                            _buildDeveloperControlsSection(
                              scopedContext,
                              brightness: brightness,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildGroupedListsSection(
                              scopedContext,
                              semantic: semantic,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildButtonsSection(
                              scopedContext,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildInputsAndSelectionSection(
                              scopedContext,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildPickersSection(
                              scopedContext,
                              semantic: semantic,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildDialogsMenusFeedbackSection(
                              scopedContext,
                              semantic: semantic,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingLg),
                            _buildStatesSection(
                              scopedContext,
                              metrics: metrics,
                            ),
                            SizedBox(height: metrics.spacingXl),
                          ],
                        ),
                      );

                      if (boundedWidth == null) {
                        return listContent;
                      }
                      return Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: boundedWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.symmetric(
                                vertical: BorderSide(
                                  color: semantic.separator,
                                  width: metrics.hairlineThickness(
                                    layoutContext,
                                  ),
                                ),
                              ),
                            ),
                            child: listContent,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDeveloperControlsSection(
    BuildContext context, {
    required Brightness brightness,
    required DaywellLayoutMetrics metrics,
  }) {
    final DaywellSemanticColors semantic = context.daywellColors;
    return DaywellGroupedSection(
      title: 'Developer Preview Controls',
      subtitle: 'Stage 3.8 Finance-only library showcase (local static state)',
      footerText: 'Preview controls are isolated to this developer route and '
          'never change saved app preferences or non-Finance modules.',
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(metrics.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Finance Theme Brightness',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w600, inherit: false),
              ),
              SizedBox(height: metrics.spacingXs),
              DaywellSegmentedControl<Brightness>.finance(
                key: DaywellFinanceShowcase.themeToggleKey,
                semanticLabel: 'Finance Theme Brightness',
                selectedValue: brightness,
                options: const <DaywellSegmentOption<Brightness>>[
                  DaywellSegmentOption<Brightness>(
                    value: Brightness.light,
                    label: 'Light',
                  ),
                  DaywellSegmentOption<Brightness>(
                    value: Brightness.dark,
                    label: 'Dark',
                  ),
                ],
                onChanged: (Brightness value) {
                  setState(() => _overrideBrightness = value);
                },
              ),
              SizedBox(height: metrics.spacingCompact),
              Text(
                'Preview Text Scale',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w600, inherit: false),
              ),
              SizedBox(height: metrics.spacingXs),
              DaywellSegmentedControl<double>.finance(
                key: DaywellFinanceShowcase.scaleToggleKey,
                semanticLabel: 'Preview Text Scale',
                selectedValue: _textScale,
                options: const <DaywellSegmentOption<double>>[
                  DaywellSegmentOption<double>(value: 1.0, label: '1.0x'),
                  DaywellSegmentOption<double>(value: 2.0, label: '2.0x'),
                ],
                onChanged: (double value) {
                  setState(() => _textScale = value);
                },
              ),
              SizedBox(height: metrics.spacingCompact),
              Text(
                'Preview Viewport Width',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w600, inherit: false),
              ),
              SizedBox(height: metrics.spacingXs),
              DaywellSegmentedControl<DaywellFinanceShowcaseWidth>.finance(
                key: DaywellFinanceShowcase.widthToggleKey,
                semanticLabel: 'Preview Viewport Width',
                selectedValue: _widthPreset,
                options:
                    const <DaywellSegmentOption<DaywellFinanceShowcaseWidth>>[
                  DaywellSegmentOption<DaywellFinanceShowcaseWidth>(
                    value: DaywellFinanceShowcaseWidth.full,
                    label: 'Full',
                  ),
                  DaywellSegmentOption<DaywellFinanceShowcaseWidth>(
                    value: DaywellFinanceShowcaseWidth.phone390,
                    label: '390dp',
                  ),
                  DaywellSegmentOption<DaywellFinanceShowcaseWidth>(
                    value: DaywellFinanceShowcaseWidth.narrow320,
                    label: '320dp',
                  ),
                ],
                onChanged: (DaywellFinanceShowcaseWidth value) {
                  setState(() => _widthPreset = value);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGroupedListsSection(
    BuildContext context, {
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    final double iconIndent = DaywellGroupedSection.leadingIconSeparatorIndent(
      context,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const DaywellSectionHeader(
          title: '1. Grouped Lists & Cards',
          subtitle: 'Stage 3.1 inset-grouped sections, list rows, and cards',
          count: 5,
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          title: 'Sample Ledgers',
          subtitle: 'Indented hairline separators aligned to row copy',
          actionLabel: 'Action',
          onActionPressed: () {
            DaywellFinanceFeedback.info(
              context,
              message: 'Grouped section header action tapped.',
              hideCurrent: true,
            );
          },
          separatorIndent: iconIndent,
          footerText: 'Monetary values always keep tabular ETB figures.',
          children: <Widget>[
            DaywellListRow(
              leadingIcon: DaywellIcons.bank,
              leadingIconColor: semantic.tint,
              title: 'CBE Household Account',
              subtitle: 'Updated today • Tabular ETB',
              supportingText: 'Matched balance check',
              trailingValue: '12,450.00 ETB',
              trailingSubtitle: 'ETB •• 4412',
              statusIndicator: DaywellStatusBadge.financeStatus(
                kind: DaywellFinanceStatusKind.approved,
                compact: true,
              ),
              showChevron: true,
              onTap: () {
                DaywellFinanceFeedback.success(
                  context,
                  message: 'Tapped sample DaywellListRow.',
                  hideCurrent: true,
                );
              },
            ),
            DaywellListRow(
              leadingIcon: DaywellIcons.sms,
              leadingIconColor: semantic.warning,
              title: 'Pending Bank Alert',
              subtitle: 'Tap review row preview',
              trailingValue: '-480.00 ETB',
              trailingValueColor: semantic.expense,
              statusIndicator: DaywellStatusBadge.financeStatus(
                kind: DaywellFinanceStatusKind.needsReview,
                compact: true,
              ),
              showChevron: true,
              onTap: () {},
            ),
            const DaywellListRow(
              leadingIcon: DaywellIcons.lock,
              title: 'Archived Foreign Ledger',
              subtitle: 'Disabled row presentation',
              trailingValue: '0.00 ETB',
              enabled: false,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellSectionContainer(
          title: 'DaywellSectionContainer & DaywellCard',
          subtitle: 'Stage 2/3 container wrapping interactive DaywellCard',
          useCard: true,
          footer: Text(
            'Compatibility Note: Existing non-Finance DaywellCard surfaces '
            'keep their global Material defaults outside FinanceThemeScope.',
            style: DaywellTypography.caption1(color: semantic.labelTertiary)
                .copyWith(inherit: false),
          ),
          child: DaywellCard(
            padding: EdgeInsets.all(metrics.spacingCompact),
            semanticLabel: 'Sample Finance summary DaywellCard',
            onTap: () {
              DaywellFinanceFeedback.info(
                context,
                message: 'Sample DaywellCard tapped.',
                hideCurrent: true,
              );
            },
            child: Row(
              children: <Widget>[
                Icon(
                  DaywellIcons.wallet,
                  size: DaywellIconSize.lg,
                  color: semantic.tint,
                ),
                SizedBox(width: metrics.spacingCompact),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Interactive DaywellCard',
                        style: DaywellTypography.headline(
                          color: semantic.labelPrimary,
                        ).copyWith(inherit: false),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        'Flat hairline border under DaywellFinanceTheme',
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ).copyWith(inherit: false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildButtonsSection(
    BuildContext context, {
    required DaywellLayoutMetrics metrics,
  }) {
    return DaywellGroupedSection(
      title: '2. Finance Buttons & Icon Buttons',
      subtitle: 'Stage 3.2 variants, sizes, loading, disabled, and icon CTAs',
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(metrics.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingSm,
                children: <Widget>[
                  DaywellButton.finance(
                    label: 'Filled',
                    variant: DaywellFinanceButtonVariant.filled,
                    leadingIcon: DaywellIcons.check,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Tinted',
                    variant: DaywellFinanceButtonVariant.tinted,
                    leadingIcon: DaywellIcons.add,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Gray',
                    variant: DaywellFinanceButtonVariant.gray,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Plain',
                    variant: DaywellFinanceButtonVariant.plain,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Destructive',
                    variant: DaywellFinanceButtonVariant.destructive,
                    leadingIcon: DaywellIcons.delete,
                    onPressed: () {},
                  ),
                ],
              ),
              SizedBox(height: metrics.spacingMd),
              Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  DaywellButton.finance(
                    label: 'Large',
                    size: DaywellFinanceButtonSize.large,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Medium',
                    size: DaywellFinanceButtonSize.medium,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: 'Small',
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () {},
                  ),
                ],
              ),
              SizedBox(height: metrics.spacingMd),
              Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  DaywellButton.finance(
                    label: 'Disabled',
                    enabled: false,
                    onPressed: () {},
                  ),
                  DaywellButton.finance(
                    label: _buttonLoading ? 'Saving Entry' : 'Toggle Loading',
                    isLoading: _buttonLoading,
                    onPressed: () {
                      setState(() => _buttonLoading = !_buttonLoading);
                    },
                  ),
                  DaywellButton.finance(
                    label: _buttonLoading ? 'Stop Loading' : 'Simulate Busy',
                    variant: DaywellFinanceButtonVariant.tinted,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () {
                      setState(() => _buttonLoading = !_buttonLoading);
                    },
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.edit,
                    tooltip: 'Edit sample',
                    onPressed: () {},
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.delete,
                    tooltip: 'Delete sample',
                    isDestructive: true,
                    onPressed: () {},
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInputsAndSelectionSection(
    BuildContext context, {
    required DaywellLayoutMetrics metrics,
  }) {
    final DaywellSemanticColors semantic = context.daywellColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const DaywellSectionHeader(
          title: '3. Text Fields & Selection Controls',
          subtitle: 'Stage 3.3 inputs and Stage 3.4 Finance selection tiles',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          title: 'Grouped Form Rows (Borderless)',
          children: <Widget>[
            DaywellTextField.finance(
              controller: _merchantController,
              label: 'Payee / Merchant',
              hintText: 'Enter merchant name',
              style: DaywellFinanceTextFieldStyle.borderless,
              isRequired: true,
            ),
            DaywellDropdownField<String>.finance(
              label: 'Expense Category',
              value: _dropdownCategory,
              style: DaywellFinanceDropdownStyle.borderless,
              leadingIcon: DaywellIcons.category,
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(
                  value: 'food',
                  child: Text('Food & Coffee'),
                ),
                DropdownMenuItem<String>(
                  value: 'housing',
                  child: Text('Housing & Rent'),
                ),
                DropdownMenuItem<String>(
                  value: 'utilities',
                  child: Text('Utilities'),
                ),
              ],
              onChanged: (String? next) {
                setState(() => _dropdownCategory = next);
              },
            ),
            DaywellDropdownField<String>.finance(
              label: 'Source Account (Option Picker)',
              value: _pickerAccount,
              selectedLabel: _pickerAccount != null
                  ? _accountLabel(_pickerAccount)
                  : null,
              hintText: 'Select account',
              style: DaywellFinanceDropdownStyle.borderless,
              leadingIcon: DaywellIcons.bank,
              allowClear: true,
              onCleared: () {
                setState(() => _pickerAccount = null);
              },
              onTap: () => unawaited(_openAccountOptionPicker(context)),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Standalone Inputs & Search',
          children: <Widget>[
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DaywellSearchField.finance(
                    controller: _searchController,
                    hintText: 'Search payees or accounts',
                    showCancelButton: true,
                    onChanged: (_) => setState(() {}),
                    onCancelled: () {
                      setState(() {
                        _lastDialogOutcome = 'Search Cancel tapped';
                      });
                    },
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  DaywellTextField.finance(
                    controller: _noteController,
                    label: 'Reference Note (Filled)',
                    hintText: 'Optional memo for audit trail',
                    helperText: 'Visible in transaction detail view',
                    style: DaywellFinanceTextFieldStyle.filled,
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Selection Tiles, Segments & Stepper',
          children: <Widget>[
            DaywellSwitchTile.finance(
              title: 'Flag Possible Duplicate SMS',
              subtitle: 'Local offline heuristic check',
              leadingIcon: DaywellIcons.shield,
              value: _smsAutoScan,
              onChanged: (bool next) {
                setState(() => _smsAutoScan = next);
              },
            ),
            DaywellCheckboxTile.finance(
              title: 'Verified Against Statement (Tristate)',
              subtitle:
                  'Current state: ${_reconcileChecked?.toString() ?? "null"}',
              leadingIcon: DaywellIcons.taskReview,
              tristate: true,
              value: _reconcileChecked,
              onChanged: (bool? next) {
                setState(() => _reconcileChecked = next);
              },
            ),
            DaywellRadioTile<String>.finance(
              title: 'Strict ETB Currency Mode',
              subtitle: 'Stage 2.2 first-release ETB isolation',
              value: 'etb',
              groupValue: _selectedCurrencyMode,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _selectedCurrencyMode = value);
                }
              },
            ),
            DaywellRadioTile<String>.finance(
              title: 'Legacy Multi-Currency Archive View',
              subtitle: 'Read-only historical inspection',
              value: 'archive',
              groupValue: _selectedCurrencyMode,
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _selectedCurrencyMode = value);
                }
              },
            ),
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Period Scope',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(fontWeight: FontWeight.w600, inherit: false),
                  ),
                  SizedBox(height: metrics.spacingXs),
                  DaywellSegmentedControl<String>.finance(
                    selectedValue: _selectedSegment,
                    options: const <DaywellSegmentOption<String>>[
                      DaywellSegmentOption<String>(
                        value: 'week',
                        label: 'Week',
                      ),
                      DaywellSegmentOption<String>(
                        value: 'month',
                        label: 'Month',
                      ),
                      DaywellSegmentOption<String>(
                        value: 'year',
                        label: 'Year',
                      ),
                    ],
                    onChanged: (String next) {
                      setState(() => _selectedSegment = next);
                    },
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellStepper.finance(
                    label: 'Planning Horizon',
                    supportingText: 'Months included in commitment check',
                    value: _stepperCount,
                    min: 1,
                    max: 12,
                    valueFormatter: (int v) => '$v mo',
                    onChanged: (int next) {
                      setState(() => _stepperCount = next);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPickersSection(
    BuildContext context, {
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    final bool isEthLeap =
        CalendarDate.isLeapYearFor(_calendarSystem, _calendarYear);
    final int monthDays = CalendarDate.daysInMonthFor(
      _calendarSystem,
      _calendarYear,
      _calendarMonth,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const DaywellSectionHeader(
          title: '4. Date, Time & Option Pickers',
          subtitle: 'Stage 3.5 Ethiopia UTC+3 date/time & 13-month calendar',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          title: 'Civil Date & Ethiopia Time Fields',
          children: <Widget>[
            DaywellDatePickerField.finance(
              label: 'Transaction Civil Date',
              value: _selectedDate,
              allowClear: true,
              helperText: 'Stores YYYY-MM-DD under Africa/Addis_Ababa UTC+3',
              onChanged: (CalendarDate? next) {
                setState(() => _selectedDate = next);
              },
            ),
            DaywellTimePickerField.finance(
              label: 'Reminder Cutoff Time',
              value: _selectedTime,
              showEthiopiaTimeZone: true,
              allowClear: true,
              onChanged: (DayTimeOfDay? next) {
                setState(() => _selectedTime = next);
              },
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        Padding(
          padding: EdgeInsets.only(bottom: metrics.spacingSm),
          child: Row(
            children: <Widget>[
              Expanded(
                child: DaywellSegmentedControl<CalendarSystem>.finance(
                  semanticLabel: 'Showcase Calendar System',
                  selectedValue: _calendarSystem,
                  options: const <DaywellSegmentOption<CalendarSystem>>[
                    DaywellSegmentOption<CalendarSystem>(
                      value: CalendarSystem.ethiopian,
                      label: 'Ethiopian (13m)',
                    ),
                    DaywellSegmentOption<CalendarSystem>(
                      value: CalendarSystem.gregorian,
                      label: 'Gregorian',
                    ),
                  ],
                  onChanged: _switchCalendarSystem,
                ),
              ),
              SizedBox(width: metrics.spacingSm),
              DaywellButton.finance(
                label: 'Pagume',
                variant: DaywellFinanceButtonVariant.tinted,
                size: DaywellFinanceButtonSize.small,
                onPressed: () {
                  setState(() {
                    _calendarSystem = CalendarSystem.ethiopian;
                    _calendarYear = 2019;
                    _calendarMonth = 13;
                  });
                },
              ),
            ],
          ),
        ),
        DaywellCalendarMonthSelector.finance(
          system: _calendarSystem,
          year: _calendarYear,
          month: _calendarMonth,
          showYearControls: true,
          showSecondaryDateRange: true,
          onChanged: (int nextYear, int nextMonth) {
            setState(() {
              _calendarYear = nextYear;
              _calendarMonth = nextMonth;
            });
          },
        ),
        Padding(
          padding: EdgeInsets.only(
            top: metrics.spacingXs,
            bottom: metrics.spacingMd,
            left: metrics.spacingXs,
            right: metrics.spacingXs,
          ),
          child: Text(
            'Active month metadata: ${_calendarSystem.name} $_calendarYear-'
            '$_calendarMonth ($monthDays days'
            '${isEthLeap ? ", leap year" : ""})',
            style: DaywellTypography.caption1(color: semantic.labelSecondary)
                .copyWith(inherit: false),
          ),
        ),
        DaywellGroupedSection(
          title: 'DaywellOptionPicker (Inline & Modal Sheet)',
          actionLabel: 'Open Sheet',
          onActionPressed: () => unawaited(_openAccountOptionPicker(context)),
          children: <Widget>[
            DaywellOptionPicker<String>.finance(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              enableSearch: false,
              options: _sampleBudgetOptions,
              selectedValue: _sheetOptionValue,
              allowClear: true,
              onChanged: (String? next) {
                setState(() => _sheetOptionValue = next);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDialogsMenusFeedbackSection(
    BuildContext context, {
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const DaywellSectionHeader(
          title: '5. Dialogs, Menus & Feedback',
          subtitle: 'Stage 3.6 dialogs, menus, sheets, toasts, badges, banners',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          title: 'Interactive Modals & Context Menu',
          footerText:
              'Last outcome: $_lastDialogOutcome · Last menu: $_lastMenuAction',
          children: <Widget>[
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: metrics.spacingSm,
                    runSpacing: metrics.spacingSm,
                    children: <Widget>[
                      DaywellButton.finance(
                        label: 'Confirm Dialog',
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(
                          _openConfirmation(context, destructive: false),
                        ),
                      ),
                      DaywellButton.finance(
                        label: 'Destructive Dialog',
                        variant: DaywellFinanceButtonVariant.destructive,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(
                          _openConfirmation(context, destructive: true),
                        ),
                      ),
                      DaywellButton.finance(
                        label: 'Unsaved Prompt',
                        variant: DaywellFinanceButtonVariant.tinted,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(
                          _openUnsavedChanges(context),
                        ),
                      ),
                      DaywellButton.finance(
                        label: 'Info Dialog',
                        variant: DaywellFinanceButtonVariant.gray,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(
                          DaywellMessageDialog.showFinanceInfo(
                            context,
                            title: 'Safe Harbor Overview',
                            message: 'Committed bills and savings goals are '
                                'reserved before computing Available to Spend.',
                          ),
                        ),
                      ),
                      DaywellButton.finance(
                        label: 'Error Dialog',
                        variant: DaywellFinanceButtonVariant.gray,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(
                          DaywellMessageDialog.showFinanceError(
                            context,
                            title: 'Validation Guard',
                            message: 'Transfer source and destination must be '
                                'distinct ETB accounts.',
                          ),
                        ),
                      ),
                      DaywellButton.finance(
                        label: 'Action Sheet',
                        variant: DaywellFinanceButtonVariant.tinted,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () => unawaited(_openActionSheet(context)),
                      ),
                      DaywellContextMenuButton<String>.finance(
                        tooltip: 'Open Context Menu',
                        actions: const <DaywellMenuAction<String>>[
                          DaywellMenuAction<String>(
                            value: 'reconcile',
                            label: 'Mark Reconciled',
                            icon: DaywellIcons.checkCircleOutline,
                            selected: true,
                          ),
                          DaywellMenuAction<String>(
                            value: 'export',
                            label: 'Export Preview CSV',
                            icon: DaywellIcons.share,
                          ),
                          DaywellMenuAction<String>(
                            value: 'void',
                            label: 'Void Sample Row',
                            icon: DaywellIcons.voided,
                            isDestructive: true,
                          ),
                        ],
                        onSelected: (String value) {
                          setState(() => _lastMenuAction = value);
                        },
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  Wrap(
                    spacing: metrics.spacingSm,
                    runSpacing: metrics.spacingSm,
                    children: <Widget>[
                      DaywellButton.finance(
                        label: 'Success Toast',
                        size: DaywellFinanceButtonSize.small,
                        variant: DaywellFinanceButtonVariant.tinted,
                        onPressed: () {
                          DaywellFinanceFeedback.success(
                            context,
                            message: 'Sample entry saved locally.',
                            clearCurrent: true,
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Warning Toast',
                        size: DaywellFinanceButtonSize.small,
                        variant: DaywellFinanceButtonVariant.gray,
                        onPressed: () {
                          DaywellFinanceFeedback.warning(
                            context,
                            message: 'Unassigned counterparty needs review.',
                            clearCurrent: true,
                          );
                        },
                      ),
                      DaywellButton.finance(
                        label: 'Error Toast',
                        size: DaywellFinanceButtonSize.small,
                        variant: DaywellFinanceButtonVariant.gray,
                        onPressed: () {
                          DaywellFinanceFeedback.error(
                            context,
                            message: 'Could not balance local entry sample.',
                            clearCurrent: true,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        const DaywellFinanceFeedbackToast(
          message: 'Inline DaywellFinanceFeedbackToast preview',
          tone: DaywellStatusTone.info,
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Status Badges & Banners',
          children: <Widget>[
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Wrap(
                    spacing: metrics.spacingSm,
                    runSpacing: metrics.spacingSm,
                    children: <Widget>[
                      DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.draft,
                      ),
                      DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.needsReview,
                      ),
                      DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.approved,
                      ),
                      DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.warning,
                      ),
                      DaywellStatusBadge.financeStatus(
                        kind: DaywellFinanceStatusKind.error,
                      ),
                      const DaywellStatusBadge.finance(
                        label: 'Neutral Token',
                        neutral: true,
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellStatusBanner.finance(
                    title: 'Safe Harbor Updated',
                    message: 'Reserved ETB commitments stay separate from '
                        'Available to Spend.',
                    tone: DaywellStatusTone.info,
                    actionLabel: 'Inspect',
                    onActionPressed: () {
                      DaywellFinanceFeedback.info(
                        context,
                        message: 'Banner action invoked.',
                        hideCurrent: true,
                      );
                    },
                  ),
                  if (_showDismissibleBanner) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      title: 'Pending Bank Drafts',
                      message: '2 parsed SMS items await explicit approval.',
                      tone: DaywellStatusTone.warning,
                      onDismiss: () {
                        setState(() => _showDismissibleBanner = false);
                      },
                    ),
                  ] else ...[
                    SizedBox(height: metrics.spacingSm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: DaywellButton.finance(
                        label: 'Restore Warning Banner',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () {
                          setState(() => _showDismissibleBanner = true);
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatesSection(
    BuildContext context, {
    required DaywellLayoutMetrics metrics,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const DaywellSectionHeader(
          title: '6. Loading, Empty & Error States',
          subtitle: 'Stage 3.7 quiet progress, zero states, and error recovery',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          title: 'Loading & Progress Indicators',
          children: <Widget>[
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const DaywellLoadingIndicator.finance(
                    presentation: DaywellFinanceLoadingPresentation.inline,
                    label: 'Inline balance check...',
                  ),
                  SizedBox(height: metrics.spacingMd),
                  const DaywellLoadingIndicator.finance(
                    presentation: DaywellFinanceLoadingPresentation.section,
                    grouped: true,
                    label: 'Loading Ledger Summary',
                    subtitle: 'Preparing local ETB postings',
                  ),
                  SizedBox(height: metrics.spacingMd),
                  const DaywellLoadingIndicator.finance(
                    presentation:
                        DaywellFinanceLoadingPresentation.fullContent,
                    label: 'Loading Workspace',
                    subtitle: 'Full-content quiet indicator',
                  ),
                  SizedBox(height: metrics.spacingMd),
                  const DaywellProgressBar.finance(
                    label: 'Setup Progress',
                    value: 0.65,
                    valueText: '65%',
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  const DaywellProgressBar.finance(
                    label: 'Exporting Local Archive',
                    valueText: 'Working',
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellEmptyState.finance(
          icon: DaywellIcons.wallet,
          message: 'No Sample Transactions Yet',
          subtitle: 'Full-content Finance empty state with primary & secondary '
              'actions.',
          actionLabel: 'Add Entry',
          actionIcon: DaywellIcons.add,
          onActionPressed: () {
            DaywellFinanceFeedback.info(
              context,
              message: 'Empty primary action tapped.',
              hideCurrent: true,
            );
          },
          secondaryActionLabel: 'Learn More',
          onSecondaryActionPressed: () {
            DaywellFinanceFeedback.info(
              context,
              message: 'Empty secondary action tapped.',
              hideCurrent: true,
            );
          },
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellEmptyState.finance(
          icon: DaywellIcons.people,
          message: 'No Unassigned Receivables',
          subtitle: 'Compact grouped variant for card subsections.',
          compact: true,
          grouped: true,
          actionLabel: 'Refresh',
          actionIcon: DaywellIcons.refresh,
          onActionPressed: () {},
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellErrorState.finance(
          title: 'Recoverable Preview Error',
          message: 'SqliteException(1): internal detail sanitized cleanly',
          onRetry: () {
            DaywellFinanceFeedback.success(
              context,
              message: 'Retry callback invoked.',
              hideCurrent: true,
            );
          },
          secondaryActionLabel: 'View Details',
          onSecondaryAction: () {},
        ),
        SizedBox(height: metrics.spacingMd),
        const DaywellErrorState.finance(
          title: 'Unsupported Backup Version',
          message: 'This non-recoverable error hides Retry automatically.',
          compact: true,
        ),
        SizedBox(height: metrics.spacingMd),
        DaywellGroupedSection(
          title: 'Interactive DaywellContentState.finance',
          children: <Widget>[
            Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DaywellSegmentedControl<DaywellContentStatus>.finance(
                    selectedValue: _contentStatus,
                    options:
                        const <DaywellSegmentOption<DaywellContentStatus>>[
                      DaywellSegmentOption<DaywellContentStatus>(
                        value: DaywellContentStatus.content,
                        label: 'Ready',
                      ),
                      DaywellSegmentOption<DaywellContentStatus>(
                        value: DaywellContentStatus.loading,
                        label: 'Loading',
                      ),
                      DaywellSegmentOption<DaywellContentStatus>(
                        value: DaywellContentStatus.empty,
                        label: 'Empty',
                      ),
                      DaywellSegmentOption<DaywellContentStatus>(
                        value: DaywellContentStatus.error,
                        label: 'Error',
                      ),
                    ],
                    onChanged: (DaywellContentStatus next) {
                      setState(() => _contentStatus = next);
                    },
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellContentState.finance(
                    status: _contentStatus,
                    loadingLabel: 'Refreshing local preview...',
                    inlineLoading: true,
                    emptyMessage: 'Preview list is empty',
                    emptyActionLabel: 'Load Sample',
                    onEmptyAction: () {
                      setState(
                        () => _contentStatus = DaywellContentStatus.content,
                      );
                    },
                    errorTitle: 'Sample Load Failed',
                    errorMessage: 'Could not read sample state.',
                    onRetry: () {
                      setState(
                        () => _contentStatus = DaywellContentStatus.content,
                      );
                    },
                    child: const DaywellListRow(
                      leadingIcon: DaywellIcons.checkCircleOutline,
                      title: 'Loaded Showcase Row',
                      subtitle: 'Content rendered inside DaywellContentState',
                      trailingValue: '2,500.00 ETB',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
