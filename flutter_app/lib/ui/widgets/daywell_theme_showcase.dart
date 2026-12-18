import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import 'finance/daywell_finance_showcase.dart';
import 'shared_ui_widgets.dart';

/// Development and automated widget-testing showcase for the Stage 3.3 theme
/// foundation, Stage 3.4 primitive components, and Stage 3.5 composed patterns.
/// Not registered as a production route.
class DaywellThemeShowcase extends StatefulWidget {
  static const Key financeShowcaseButtonKey = ValueKey<String>(
    'open_finance_showcase_button',
  );

  const DaywellThemeShowcase({super.key});

  @override
  State<DaywellThemeShowcase> createState() => _DaywellThemeShowcaseState();
}

class _DaywellThemeShowcaseState extends State<DaywellThemeShowcase> {
  final TextEditingController _sampleController = TextEditingController();
  final TextEditingController _primitiveSearchController =
      TextEditingController();
  final TextEditingController _primitiveTextController =
      TextEditingController();
  final TextEditingController _patternSearchController =
      TextEditingController();
  int _navIndex = 0;
  String _selectedMenuAction = 'Default';
  String _searchQuery = '';
  String? _selectedFrequency = 'daily';
  bool _notificationsEnabled = true;
  bool _includeArchived = false;
  String _calendarMode = 'ethiopian';
  bool _showDismissibleBanner = true;
  String _patternFilter = 'all';
  String _patternQuery = '';
  DaywellContentStatus _contentStatus = DaywellContentStatus.content;
  String _lastConfirmationOutcome = 'None yet';

  @override
  void dispose() {
    _sampleController.dispose();
    _primitiveSearchController.dispose();
    _primitiveTextController.dispose();
    _patternSearchController.dispose();
    super.dispose();
  }

  void _openSampleDialog() {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Theme Dialog Preview'),
          content: const Text(
            'Centralized DialogTheme styling for Latin and Ethiopic copy: '
            'መረጃው በትክክል ተቀምጧል።',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSampleSnackBar() {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Theme SnackBar preview — ተግባሩ ተጠናቋል።'),
      ),
    );
  }

  Future<void> _openPatternConfirmation({required bool isDestructive}) async {
    final confirmed = await DaywellConfirmationDialog.show(
      context,
      title: isDestructive ? 'Delete Sample Entry?' : 'Archive Sample Entry?',
      message: isDestructive
          ? 'This permanently removes the preview item from local state.'
          : 'Archiving keeps history intact while hiding it from active lists.',
      icon: isDestructive ? Icons.delete_outline : Icons.archive_outlined,
      confirmLabel: isDestructive ? 'Confirm Delete' : 'Archive',
      isDestructive: isDestructive,
    );
    if (!mounted) return;
    setState(() {
      _lastConfirmationOutcome = confirmed
          ? (isDestructive ? 'Destructive confirmed' : 'Archive confirmed')
          : 'Cancelled';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Daywell Theme Showcase'),
        actions: [
          IconButton(
            key: DaywellThemeShowcase.financeShowcaseButtonKey,
            tooltip: 'Finance Pilot Showcase',
            icon: const Icon(DaywellIcons.wallet),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DaywellFinanceShowcase(),
                ),
              );
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'Showcase menu',
            onSelected: (value) {
              setState(() => _selectedMenuAction = value);
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'Latin',
                child: Text('Latin sample'),
              ),
              PopupMenuItem<String>(
                value: 'Ethiopic',
                child: Text('አማርኛ ናሙና'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        children: [
          Text(
            'Brightness: ${theme.brightness.name} · Scale: ${textScale.toStringAsFixed(1)}x · Menu: $_selectedMenuAction',
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          _SectionTitle(
              label: 'Brand & Semantic Color Pairs',
              style: textTheme.titleMedium),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            children: [
              _ColorPairChip(
                label: 'Primary',
                background: colorScheme.primary,
                foreground: colorScheme.onPrimary,
              ),
              _ColorPairChip(
                label: 'Primary Container',
                background: colorScheme.primaryContainer,
                foreground: colorScheme.onPrimaryContainer,
              ),
              _ColorPairChip(
                label: 'Income',
                background: semantic.incomeContainer,
                foreground: semantic.onIncomeContainer,
              ),
              _ColorPairChip(
                label: 'Expense',
                background: semantic.expenseContainer,
                foreground: semantic.onExpenseContainer,
              ),
              _ColorPairChip(
                label: 'Transfer',
                background: semantic.transferContainer,
                foreground: semantic.onTransferContainer,
              ),
              _ColorPairChip(
                label: 'Success',
                background: semantic.successContainer,
                foreground: semantic.onSuccessContainer,
              ),
              _ColorPairChip(
                label: 'Error',
                background: semantic.errorContainer,
                foreground: semantic.onErrorContainer,
              ),
              _ColorPairChip(
                label: 'Warning',
                background: semantic.warningContainer,
                foreground: semantic.onWarningContainer,
              ),
              _ColorPairChip(
                label: 'Info',
                background: semantic.infoContainer,
                foreground: semantic.onInfoContainer,
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const Divider(),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          _SectionTitle(
              label: 'Typography & Bilingual Script',
              style: textTheme.titleMedium),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Display · ዕለታዊ ዕቅድ', style: textTheme.displaySmall),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text('Heading · አጠቃላይ እይታ', style: textTheme.headlineMedium),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text('Title · ንዑስ ርዕስ', style: textTheme.titleMedium),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    'Body · Daywell Personal System — ቀንዎን በአግባቡ ያደራጁ።',
                    style: textTheme.bodyMedium,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    'Body Small · ጥቅምት 2019 ዓ.ም. (2026-11-14)',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Text(
                    '1,250.00 ETB',
                    style: DaywellTypography.numericHero(
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    '+450.00 ብር',
                    style: DaywellTypography.numericBody(
                      color: semantic.onIncomeContainer,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    'schemaVersion: 5 · UTF-8 / Ge\'ez',
                    style: DaywellTypography.mono(
                      color: semantic.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          _SectionTitle(
            label: 'Stage 1.2 · Semantic Type Scale & Tabular ETB Specimen',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _Stage12TypographySpecimenCard(semantic: semantic),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          _SectionTitle(
              label: 'Material Buttons & Interactive Targets',
              style: textTheme.titleMedium),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            children: [
              ElevatedButton(
                onPressed: _openSampleDialog,
                child: const Text('Open Dialog'),
              ),
              FilledButton(
                onPressed: _showSampleSnackBar,
                child: const Text('Show SnackBar'),
              ),
              OutlinedButton(
                onPressed: () {},
                child: const Text('Outlined Action'),
              ),
              TextButton(
                onPressed: () {},
                child: const Text('Text Action'),
              ),
              const ElevatedButton(
                onPressed: null,
                child: Text('Disabled'),
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          _SectionTitle(
              label: 'Material Input Themes', style: textTheme.titleMedium),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          TextField(
            controller: _sampleController,
            decoration: const InputDecoration(
              labelText: 'Task or Note Title',
              hintText: 'Enter Latin or አማርኛ text',
              helperText: 'Uses centralized InputDecorationTheme',
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          const TextField(
            enabled: true,
            decoration: InputDecoration(
              labelText: 'Amount (ETB)',
              errorText: 'Amount must be greater than zero',
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const Divider(),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          _SectionTitle(
            label: 'Stage 3.4 · Primitive Shared UI Components',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Primitive Buttons & Actions',
            count: 5,
            actionLabel: 'Reset Demo',
            onActionPressed: () {
              setState(() {
                _showDismissibleBanner = true;
                _searchQuery = '';
                _primitiveSearchController.clear();
              });
            },
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DaywellButton(
                label: 'Primary',
                leadingIcon: Icons.check,
                onPressed: _showSampleSnackBar,
              ),
              DaywellButton(
                label: 'Secondary',
                variant: DaywellButtonVariant.secondary,
                leadingIcon: Icons.bookmark_border,
                onPressed: () {},
              ),
              DaywellButton(
                label: 'Outlined',
                variant: DaywellButtonVariant.outlined,
                onPressed: () {},
              ),
              DaywellButton(
                label: 'Text',
                variant: DaywellButtonVariant.text,
                onPressed: () {},
              ),
              DaywellButton(
                label: 'Delete',
                variant: DaywellButtonVariant.destructive,
                leadingIcon: Icons.delete_outline,
                onPressed: () {},
              ),
              const DaywellButton(
                label: 'Saving',
                isLoading: true,
                onPressed: null,
              ),
              DaywellIconButton(
                icon: Icons.tune,
                tooltip: 'Filter options',
                onPressed: () {},
              ),
              DaywellIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete item',
                isDestructive: true,
                onPressed: () {},
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const DaywellSectionHeader(title: 'Primitive Inputs'),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          DaywellSearchField(
            controller: _primitiveSearchController,
            hintText: 'Search tasks, notes, or መዝገብ...',
            onChanged: (value) => setState(() => _searchQuery = value),
            onCleared: () => setState(() => _searchQuery = ''),
          ),
          if (_searchQuery.isNotEmpty) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              'Active search: $_searchQuery',
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellTextField(
            controller: _primitiveTextController,
            label: 'Category Name',
            hintText: 'e.g. Utilities · መብራት',
            helperText: 'Supports Latin and Ethiopic text',
            isRequired: true,
            prefixIcon: const Icon(Icons.label_outline),
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellDropdownField<String>(
            label: 'Recurrence',
            value: _selectedFrequency,
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('Daily')),
              DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
              DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
            ],
            onChanged: (val) => setState(() => _selectedFrequency = val),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const DaywellSectionHeader(title: 'Selection Controls'),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          DaywellCard(
            padding: const EdgeInsets.symmetric(
              vertical: SharedDesignTokens.spacingXs,
            ),
            child: Column(
              children: [
                DaywellSwitchTile(
                  title: 'Daily reminder alerts',
                  subtitle: 'Local offline notifications only',
                  value: _notificationsEnabled,
                  onChanged: (val) =>
                      setState(() => _notificationsEnabled = val),
                ),
                const Divider(),
                DaywellCheckboxTile(
                  title: 'Include archived records',
                  subtitle: 'Show completed items in summaries',
                  value: _includeArchived,
                  onChanged: (val) =>
                      setState(() => _includeArchived = val ?? false),
                ),
                const Divider(),
                DaywellRadioTile<String>(
                  title: 'Ethiopian Calendar (ዓ.ም.)',
                  value: 'ethiopian',
                  groupValue: _calendarMode,
                  onChanged: (val) {
                    if (val != null) setState(() => _calendarMode = val);
                  },
                ),
                DaywellRadioTile<String>(
                  title: 'Gregorian Calendar',
                  value: 'gregorian',
                  groupValue: _calendarMode,
                  onChanged: (val) {
                    if (val != null) setState(() => _calendarMode = val);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const DaywellSectionHeader(title: 'Feedback & Status Indicators'),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          const Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            children: [
              DaywellStatusBadge(label: 'Synced', tone: DaywellStatusTone.info),
              DaywellStatusBadge(
                label: 'Balanced',
                tone: DaywellStatusTone.success,
              ),
              DaywellStatusBadge(
                label: 'Due Soon',
                tone: DaywellStatusTone.warning,
              ),
              DaywellStatusBadge(
                label: 'Overdue',
                tone: DaywellStatusTone.error,
              ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          if (_showDismissibleBanner) ...[
            DaywellStatusBanner(
              title: 'Offline Backup Ready',
              message:
                  'Your local .daywell backup can be exported offline at any time.',
              tone: DaywellStatusTone.success,
              actionLabel: 'Inspect',
              onActionPressed: _openSampleDialog,
              onDismiss: () => setState(() => _showDismissibleBanner = false),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
          const DaywellStatusBanner(
            title: 'Unreconciled Entry',
            message: 'Verify cash balance before closing the monthly period.',
            tone: DaywellStatusTone.warning,
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          const DaywellProgressBar(
            label: 'Monthly Budget Used',
            valueText: '68%',
            value: 0.68,
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          const DaywellLoadingIndicator(
            inline: true,
            label: 'Reconciling local ledger...',
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellCard(
            child: DaywellEmptyState(
              icon: Icons.inbox_outlined,
              message: 'No sample items queued',
              subtitle: 'Tap below to preview empty state CTA styling.',
              actionLabel: 'Add Sample',
              onActionPressed: () {},
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
          const Divider(),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          _SectionTitle(
            label: 'Stage 3.5 · Composed Shared UI Patterns',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionContainer(
            title: 'Search & Filter Pattern',
            subtitle:
                'Composes DaywellSearchField, chip filters, and summary reset.',
            useCard: true,
            contentPadding: EdgeInsets.zero,
            child: DaywellSearchFilterBar(
              searchController: _patternSearchController,
              searchHintText: 'Filter tasks, ledger, or መዝገብ...',
              onSearchChanged: (value) => setState(() => _patternQuery = value),
              onSearchCleared: () => setState(() => _patternQuery = ''),
              trailingAction: DaywellIconButton(
                icon: Icons.filter_list,
                tooltip: 'Toggle archived filter',
                isSelected: _patternFilter == 'active',
                onPressed: () {
                  setState(() {
                    _patternFilter = _patternFilter == 'all' ? 'active' : 'all';
                  });
                },
              ),
              filterControls: [
                for (final key in ['all', 'active', 'done'])
                  ChoiceChip(
                    label: Text(key.toUpperCase()),
                    selected: _patternFilter == key,
                    onSelected: (_) => setState(() => _patternFilter = key),
                  ),
              ],
              hasActiveFilters:
                  _patternQuery.isNotEmpty || _patternFilter != 'all',
              activeSummary:
                  'Filter: $_patternFilter${_patternQuery.isNotEmpty ? ' · "$_patternQuery"' : ''}',
              onClearFilters: () {
                _patternSearchController.clear();
                setState(() {
                  _patternQuery = '';
                  _patternFilter = 'all';
                });
              },
              showBottomDivider: false,
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionContainer(
            title: 'Content State Pattern',
            count: DaywellContentStatus.values.length,
            actionLabel: 'Reset State',
            onActionPressed: () {
              setState(() => _contentStatus = DaywellContentStatus.content);
            },
            subtitle:
                'Switch between loading, empty, error, and content views.',
            useCard: true,
            footer: Text(
              'Active state: ${_contentStatus.name}',
              style: textTheme.bodySmall?.copyWith(color: semantic.textMuted),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingSm,
                  children: [
                    for (final status in DaywellContentStatus.values)
                      ChoiceChip(
                        label: Text(status.name),
                        selected: _contentStatus == status,
                        onSelected: (_) =>
                            setState(() => _contentStatus = status),
                      ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellContentState(
                  status: _contentStatus,
                  loadingLabel: 'Loading sample module records...',
                  emptyIcon: Icons.note_alt_outlined,
                  emptyMessage: 'No records match current filter',
                  emptySubtitle: 'Try clearing filters or adding a new entry.',
                  emptyActionLabel: 'Restore Content',
                  onEmptyAction: () => setState(
                      () => _contentStatus = DaywellContentStatus.content),
                  errorTitle: 'Sync Check Failed',
                  errorMessage: 'Unable to verify sample ledger totals.',
                  onRetry: () => setState(
                      () => _contentStatus = DaywellContentStatus.content),
                  child: const DaywellStatusBanner(
                    title: 'Content Ready',
                    message: 'Loaded 3 verified sample entries.',
                    tone: DaywellStatusTone.info,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionContainer(
            title: 'Confirmation Dialog Pattern',
            subtitle: 'Last outcome: $_lastConfirmationOutcome',
            child: Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingSm,
              children: [
                DaywellButton(
                  label: 'Confirm Archive',
                  variant: DaywellButtonVariant.secondary,
                  leadingIcon: Icons.archive_outlined,
                  onPressed: () =>
                      unawaited(_openPatternConfirmation(isDestructive: false)),
                ),
                DaywellButton(
                  label: 'Destructive Confirm',
                  variant: DaywellButtonVariant.destructive,
                  leadingIcon: Icons.delete_outline,
                  onPressed: () =>
                      unawaited(_openPatternConfirmation(isDestructive: true)),
                ),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingLg),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) => setState(() => _navIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.palette_outlined),
            selectedIcon: Icon(Icons.palette_rounded),
            label: 'Tokens',
          ),
          NavigationDestination(
            icon: Icon(Icons.text_fields_outlined),
            selectedIcon: Icon(Icons.text_fields_rounded),
            label: 'Type',
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String label;
  final TextStyle? style;

  const _SectionTitle({
    required this.label,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(label, style: style),
    );
  }
}

class _ColorPairChip extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _ColorPairChip({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingCompact,
        vertical: SharedDesignTokens.spacingSm,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
      ),
      child: Text(
        label,
        style: DaywellTypography.label(color: foreground),
      ),
    );
  }
}

class _Stage12TypographySpecimenCard extends StatelessWidget {
  final DaywellSemanticColors semantic;

  const _Stage12TypographySpecimenCard({required this.semantic});

  @override
  Widget build(BuildContext context) {
    final roleSamples = <(String, String, String, TextStyle)>[
      (
        'Large title',
        '34 / 42 Regular',
        'Finance Overview · የገንዘብ እይታ',
        DaywellTypography.largeTitle(color: semantic.labelPrimary),
      ),
      (
        'Title 1',
        '28 / 35 Regular',
        'Monthly Balance · ወርሃዊ ሚዛን',
        DaywellTypography.title1(color: semantic.labelPrimary),
      ),
      (
        'Title 2',
        '22 / 28 Regular',
        'Accounts & Vaults · ሂሳቦች',
        DaywellTypography.title2(color: semantic.labelPrimary),
      ),
      (
        'Title 3',
        '20 / 26 Regular',
        'Recent Ledger · የቅርብ ግብይቶች',
        DaywellTypography.title3(color: semantic.labelPrimary),
      ),
      (
        'Headline',
        '17 / 24 Semibold',
        'Commercial Bank of Ethiopia · የኢትዮጵያ ንግድ ባንክ',
        DaywellTypography.headline(color: semantic.labelPrimary),
      ),
      (
        'Body',
        '17 / 24 Regular',
        'Daily ledger review stays offline on your device.\nዕለታዊ የሂሳብ መዝገብ ከመስመር ውጭ በስልክዎ ላይ ይቀመጣል።',
        DaywellTypography.semanticBody(color: semantic.labelPrimary),
      ),
      (
        'Callout',
        '16 / 22 Regular',
        'Pending SMS drafts wait for your approval before affecting balances.\nበመጠባበቅ ላይ ያሉ የSMS ረቂቆች እስኪፈቀዱ ድረስ ሚዛን አይቀይሩም።',
        DaywellTypography.callout(color: semantic.labelPrimary),
      ),
      (
        'Subhead',
        '15 / 21 Regular',
        'Reconciled ETB entries preserve balanced debits and credits.\nየተረጋገጡ የብር ግብይቶች ሚዛናዊ መዝገብ ይጠብቃሉ።',
        DaywellTypography.subhead(color: semantic.labelSecondary),
      ),
      (
        'Footnote',
        '13 / 18 Regular',
        'Voided entries remain visible in audit history without altering net cashflow.\nየተሰረዙ ግብይቶች ለኦዲት ታሪክ ተቀምጠው ይቆያሉ።',
        DaywellTypography.footnote(color: semantic.labelSecondary),
      ),
      (
        'Caption',
        '12 / 16 Regular',
        'Updated Ethiopia UTC+3 · የኢትዮጵያ ሰዓት አቆጣጠር',
        DaywellTypography.caption1(color: semantic.labelSecondary),
      ),
      (
        'Caption 2',
        '11 / 15 Regular',
        'ETB minor units (cents) · የብር ሳንቲም ትክክለኛነት',
        DaywellTypography.caption2(color: semantic.labelTertiary),
      ),
    ];

    final ethiopianSamples = <EthiopianDate>[
      EthiopianDate(year: 2019, month: 1, day: 1),
      EthiopianDate(year: 2019, month: 4, day: 29),
      EthiopianDate(year: 2019, month: 7, day: 15),
      EthiopianDate(year: 2019, month: 10, day: 30),
      EthiopianDate(year: 2019, month: 13, day: 6),
    ];

    final allMonthNames = List<String>.generate(
      CalendarMetadata.ethiopianAmharicMonths.length,
      (i) =>
          '${CalendarMetadata.ethiopianAmharicMonths[i]} (${CalendarMetadata.ethiopianEnglishMonths[i]})',
    ).join(' · ');

    final tabularAmounts = <(String, String, Color)>[
      ('Zero check', '0.00 ETB', semantic.labelSecondary),
      ('Tea', '8.50 ETB', semantic.labelPrimary),
      ('Transit', '-45.00 ETB', semantic.onExpenseContainer),
      ('Utilities', '-310.25 ETB', semantic.onExpenseContainer),
      ('Groceries', '1,250.00 ETB', semantic.labelPrimary),
      ('Salary', '+12,480.75 ETB', semantic.onIncomeContainer),
      ('Vault goal', '125,000.00 ETB', semantic.tint),
      ('Annual net', '1,250,480.90 ETB', semantic.labelPrimary),
      ('Narrow digit check', '1,111,111.11 ETB', semantic.labelPrimary),
      ('Wide digit check', '8,888,888.88 ETB', semantic.labelPrimary),
      ('Amharic unit', '+45,670.50 ብር', semantic.onIncomeContainer),
    ];

    return Container(
      decoration: BoxDecoration(
        color: semantic.groupedSecondaryBackground,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusLg),
        border: Border.all(color: semantic.opaqueSeparator),
      ),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Android System Sans Scale (${Theme.of(context).brightness.name})',
            style: DaywellTypography.headline(color: semantic.labelPrimary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Text(
            'Zero bundled font assets — Latin + Ge\'ez system fallback with preserved Newsreader/serif editorial headings in Notes.',
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          for (int i = 0; i < roleSamples.length; i++) ...[
            if (i > 0) ...[
              Divider(color: semantic.separator, height: 1),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ],
            Text(
              '${roleSamples[i].$1} · ${roleSamples[i].$2}',
              style: DaywellTypography.caption1(color: semantic.tint),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(roleSamples[i].$3, style: roleSamples[i].$4),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
          Divider(color: semantic.opaqueSeparator, height: 1),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          Text(
            'Ethiopian Calendar Formatting Specimen',
            style: DaywellTypography.headline(color: semantic.labelPrimary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          for (final ethDate in ethiopianSamples) ...[
            Text(
              '${SharedDateFormatter.formatEthiopian(ethDate, useAmharic: true)} · '
              '${SharedDateFormatter.formatEthiopian(ethDate, useAmharic: false)}',
              style: DaywellTypography.subhead(color: semantic.labelPrimary),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
          ],
          Text(
            allMonthNames,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          Divider(color: semantic.opaqueSeparator, height: 1),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          Text(
            'Tabular ETB Amount Alignment',
            style: DaywellTypography.headline(color: semantic.labelPrimary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          Text(
            'Uses FontFeature.tabularFigures() via DaywellTypography.amountTabular() so 1s and 8s align vertically across rows.',
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Container(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            decoration: BoxDecoration(
              color: semantic.groupedBackground,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
              border: Border.all(color: semantic.separator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in tabularAmounts)
                  _TabularAmountRow(
                    label: row.$1,
                    amount: row.$2,
                    amountColor: row.$3,
                    labelColor: semantic.labelSecondary,
                    amountStyle: DaywellTypography.amountTabular(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TabularAmountRow extends StatelessWidget {
  final String label;
  final String amount;
  final Color amountColor;
  final Color labelColor;
  final TextStyle amountStyle;

  const _TabularAmountRow({
    required this.label,
    required this.amount,
    required this.amountColor,
    required this.labelColor,
    required this.amountStyle,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    if (textScale >= 1.5) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          vertical: SharedDesignTokens.spacingXs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: DaywellTypography.footnote(color: labelColor),
            ),
            Text(
              amount,
              textAlign: TextAlign.end,
              style: amountStyle.copyWith(color: amountColor),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SharedDesignTokens.spacingXs,
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: DaywellTypography.footnote(color: labelColor),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Expanded(
            flex: 3,
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: amountStyle.copyWith(color: amountColor),
            ),
          ),
        ],
      ),
    );
  }
}
