import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../app_state.dart';
import '../shell/daywell_shell_routes.dart';
import '../shell/daywell_theme_controller.dart';
import '../widgets/daily_rhythm_workflow_widgets.dart';
import '../widgets/shared_ui_widgets.dart';

class MoreView extends StatelessWidget {
  final AppStateManager state;
  final Function(String route)? onNavigateSubScreen;
  final void Function(DaywellTabId tab)? onSelectTab;
  final VoidCallback? onOpenProjects;
  final VoidCallback? onOpenInbox;
  final VoidCallback? onOpenNotesTrash;
  final VoidCallback? onOpenBackup;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onBack;
  final DaywellThemeController? themeController;

  const MoreView({
    super.key,
    required this.state,
    this.onNavigateSubScreen,
    this.onSelectTab,
    this.onOpenProjects,
    this.onOpenInbox,
    this.onOpenNotesTrash,
    this.onOpenBackup,
    this.onOpenQuickCapture,
    this.onBack,
    this.themeController,
  });

  void _goToTab(DaywellTabId tab, String routeKey) {
    if (onSelectTab != null) {
      onSelectTab!(tab);
    } else {
      onNavigateSubScreen?.call(routeKey);
    }
  }

  void _openProjects() {
    if (onOpenProjects != null) {
      onOpenProjects!();
    } else {
      onNavigateSubScreen?.call('projects');
    }
  }

  void _openInbox() {
    if (onOpenInbox != null) {
      onOpenInbox!();
    } else {
      _goToTab(DaywellTabId.tasks, 'tasks');
    }
  }

  void _openNotesTrash() {
    if (onOpenNotesTrash != null) {
      onOpenNotesTrash!();
    } else {
      state.notesController.setSectionFilter('trash');
      _goToTab(DaywellTabId.notes, 'notes');
    }
  }

  void _openBackup() {
    if (onOpenBackup != null) {
      onOpenBackup!();
    } else {
      onNavigateSubScreen?.call('backup');
    }
  }

  void _openAppearancePicker(BuildContext context) {
    final controller = themeController;
    if (controller == null) return;

    unawaited(
      showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) {
          return ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? _) {
              final currentMode = controller.themeMode;
              return AlertDialog(
                title: const Text('Appearance'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DaywellRadioTile<ThemeMode>(
                        title: 'System default',
                        subtitle: 'Match device display setting',
                        value: ThemeMode.system,
                        groupValue: currentMode,
                        onChanged: (ThemeMode? mode) {
                          if (mode != null) controller.setThemeMode(mode);
                        },
                      ),
                      DaywellRadioTile<ThemeMode>(
                        title: 'Light',
                        subtitle: 'Always use light appearance',
                        value: ThemeMode.light,
                        groupValue: currentMode,
                        onChanged: (ThemeMode? mode) {
                          if (mode != null) controller.setThemeMode(mode);
                        },
                      ),
                      DaywellRadioTile<ThemeMode>(
                        title: 'Dark',
                        subtitle: 'Always use dark appearance',
                        value: ThemeMode.dark,
                        groupValue: currentMode,
                        onChanged: (ThemeMode? mode) {
                          if (mode != null) controller.setThemeMode(mode);
                        },
                      ),
                    ],
                  ),
                ),
                actions: [
                  DaywellButton(
                    label: 'Done',
                    variant: DaywellButtonVariant.text,
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  void _openNotificationsInfoDialog(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final activeTaskReminders = state.tasksController.state.activeReminderCount;
    final totalTaskReminders = state.tasksController.state.reminders
        .where((r) => r.targetType == 'task')
        .length;
    final activeCalendarReminders =
        state.calendarController.scheduledReminderCount;
    final totalCalendarEventReminders = state.calendarController.state.events
        .where((e) => e.hasReminder)
        .length;

    unawaited(
      showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: const Text('Notifications & Reminders'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DaywellStatusBanner(
                    tone: DaywellStatusTone.info,
                    title:
                        '$activeTaskReminders active task reminder(s) · $activeCalendarReminders upcoming event alert(s)',
                    message: (totalTaskReminders > activeTaskReminders ||
                            totalCalendarEventReminders >
                                activeCalendarReminders)
                        ? '$totalTaskReminders task reminder(s) and $totalCalendarEventReminders calendar event reminder(s) saved.'
                        : 'Shared local notifications run 100% offline with zero external push servers.',
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  Text(
                    'Configured local channels:',
                    style: Theme.of(dialogContext)
                        .textTheme
                        .labelLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Text(
                    '• Task Reminders (task_reminders_channel)\n'
                    '• Calendar Event Reminders (calendar_reminders_channel)\n'
                    '• Financial Commitment Alerts (commitment_reminders_channel)\n'
                    '• General Reminders (custom_reminders_channel)',
                    style: Theme.of(dialogContext)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: semantic.textSecondary),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Text(
                    'Calendar event reminders schedule persistently through Android (Africa/Addis_Ababa) so alerts survive closing Daywell and device reboots, unless force-stopped in Android settings. Task reminders continue scheduling in-session via LocalNotificationService.',
                    style:
                        Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                  ),
                ],
              ),
            ),
            actions: [
              DaywellButton(
                label: 'Allow Notifications',
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                leadingIcon: Icons.notifications_active_outlined,
                onPressed: () async {
                  final granted = await state.requestNotificationPermission();
                  if (!context.mounted) return;
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                  ScaffoldMessenger.of(context).clearSnackBars();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        granted
                            ? 'Local notifications permitted for Daywell reminders.'
                            : 'Notification permission was not granted. Check Android app settings if needed.',
                      ),
                    ),
                  );
                },
              ),
              DaywellButton(
                label: 'Done',
                variant: DaywellButtonVariant.text,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double? adaptiveToolbarHeight = textScale > 1.3
        ? (kToolbarHeight * textScale.clamp(1.0, 2.1)).ceilToDouble()
        : null;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: adaptiveToolbarHeight,
        leading: onBack != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: onBack,
              )
            : null,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'DAYWELL / MORE & SETTINGS',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.caption(
                color: semantic.textMuted,
              ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2),
            ),
            Text(
              'More & Settings',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        actions: [
          if (onOpenQuickCapture != null)
            DaywellIconButton(
              icon: Icons.flash_on_rounded,
              tooltip: 'Quick Capture',
              semanticLabel: 'Open Quick Capture',
              foregroundColor: colorScheme.primary,
              onPressed: onOpenQuickCapture,
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (BuildContext context, Widget? _) {
          final activeProjectsCount = state.projectsController.state.projects
              .where((p) => !p.isArchived)
              .length;
          final inboxCount = state.inboxController.state.unprocessedCount;
          final trashedNotesCount =
              state.notesController.state.trashedNotesCount;

          return ListView(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            children: [
              // Workspace Profile Card
              DaywellCard(
                borderRadius: SharedDesignTokens.radiusXl,
                padding:
                    const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: colorScheme.primaryContainer,
                      child: Text(
                        'DW',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingCompact),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Daywell Workspace',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '100% offline personal workspace & settings.',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // Workspaces & Triage (Frequently used secondary destinations)
              const DaywellSectionHeader(title: 'Workspaces'),
              const SizedBox(height: SharedDesignTokens.spacingSm),

              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: SharedDesignTokens.spacingCompact,
                mainAxisSpacing: SharedDesignTokens.spacingCompact,
                childAspectRatio: textScale > 1.2 ? 1.25 : 1.5,
                children: [
                  _AreaCard(
                    icon: Icons.layers_rounded,
                    title: 'Projects',
                    subtitle: '$activeProjectsCount active',
                    onTap: _openProjects,
                  ),
                  _AreaCard(
                    icon: Icons.inbox_outlined,
                    title: 'Inbox triage',
                    subtitle: '$inboxCount unorganized',
                    onTap: _openInbox,
                  ),
                ],
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // Daily Rhythm Faith Check-In
              Builder(
                builder: (BuildContext context) {
                  final todayIso = CalendarDate.today().toIsoString();
                  final drCtrl = state.dailyRhythmController;
                  final todayRecord = drCtrl.state.dayFor(todayIso);
                  return DailyFaithCheckInCard(
                    dateIso: todayIso,
                    record: todayRecord,
                    isToday: true,
                    isSaving: drCtrl.state.isSaving,
                    errorMessage: drCtrl.state.errorMessage,
                    onToggleBibleStudy: (val) => unawaited(
                      drCtrl.updateFaith(
                        dateIso: todayIso,
                        bibleStudyDone: val,
                      ),
                    ),
                    onTogglePrayer: (val) => unawaited(
                      drCtrl.updateFaith(
                        dateIso: todayIso,
                        prayerDone: val,
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // Recovery & Archive (Occasional)
              const DaywellSectionHeader(title: 'Recovery & archive'),
              const SizedBox(height: SharedDesignTokens.spacingSm),

              DaywellCard(
                borderRadius: SharedDesignTokens.radiusLg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        size: DaywellIconSize.lg,
                        color: colorScheme.primary,
                      ),
                      title: Text(
                        'Notes Trash',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        trashedNotesCount > 0
                            ? '$trashedNotesCount trashed note${trashedNotesCount == 1 ? '' : 's'} ready to restore or empty'
                            : 'Restore or permanently remove trashed notes',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        size: DaywellIconSize.md,
                        color: semantic.textMuted,
                      ),
                      onTap: _openNotesTrash,
                    ),
                    Divider(height: 1, color: semantic.divider),
                    Padding(
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingCompact,
                      ),
                      child: Text(
                        'Tasks, Projects, and Finance use Archive, Void, and Undo inside their workspaces rather than a separate Trash bin.',
                        style: DaywellTypography.caption(
                          color: semantic.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: SharedDesignTokens.spacingLg),

              // Settings & Data (Administrative)
              const DaywellSectionHeader(title: 'Settings & data'),
              const SizedBox(height: SharedDesignTokens.spacingSm),

              DaywellCard(
                borderRadius: SharedDesignTokens.radiusLg,
                child: Column(
                  children: [
                    if (themeController != null)
                      ListenableBuilder(
                        listenable: themeController!,
                        builder: (BuildContext context, Widget? _) {
                          return ListTile(
                            leading: Icon(
                              Icons.brightness_medium_rounded,
                              size: DaywellIconSize.lg,
                              color: colorScheme.primary,
                            ),
                            title: Text(
                              'Appearance',
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              themeController!.displayLabel,
                              style: textTheme.bodySmall?.copyWith(
                                color: semantic.textSecondary,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right,
                              size: DaywellIconSize.md,
                              color: semantic.textMuted,
                            ),
                            onTap: () => _openAppearancePicker(context),
                          );
                        },
                      )
                    else
                      ListTile(
                        leading: Icon(
                          Icons.brightness_medium_rounded,
                          size: DaywellIconSize.lg,
                          color: colorScheme.primary,
                        ),
                        title: Text(
                          'Appearance',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          'System · Light / Dark',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          size: DaywellIconSize.md,
                          color: semantic.textMuted,
                        ),
                        onTap: () {},
                      ),
                    Divider(height: 1, color: semantic.divider),
                    ListTile(
                      leading: Icon(
                        Icons.notifications_outlined,
                        size: DaywellIconSize.lg,
                        color: colorScheme.primary,
                      ),
                      title: Text(
                        'Notifications & reminders',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Schedules, sound & Android permissions',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        size: DaywellIconSize.md,
                        color: semantic.textMuted,
                      ),
                      onTap: () => _openNotificationsInfoDialog(context),
                    ),
                    Divider(height: 1, color: semantic.divider),
                    ListTile(
                      leading: Icon(
                        Icons.security_rounded,
                        size: DaywellIconSize.lg,
                        color: colorScheme.primary,
                      ),
                      title: Text(
                        'Sync & backup',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'AES-GCM-256 .daywell export, restore & JSON exchange',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        size: DaywellIconSize.md,
                        color: semantic.textMuted,
                      ),
                      onTap: _openBackup,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: SharedDesignTokens.spacingXl),
              Text(
                'Daywell · A considered place for everyday life.',
                textAlign: TextAlign.center,
                style: DaywellTypography.caption(color: semantic.textMuted),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXl),
            ],
          );
        },
      ),
    );
  }
}

class _AreaCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AreaCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final semantic = context.daywellColors;

    return DaywellCard(
      onTap: onTap,
      borderRadius: SharedDesignTokens.radiusLg,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: DaywellIconSize.md,
            color: colorScheme.primary,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Text(
            title,
            style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: DaywellTypography.caption(color: semantic.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
