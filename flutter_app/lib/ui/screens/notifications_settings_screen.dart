import 'dart:async';
import 'package:flutter/material.dart';

import '../../application/notifications/notifications_controller.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../../domain/notifications/notification_models.dart';
import '../widgets/shared_ui_widgets.dart';

/// Centralized Settings screen for Daywell's unified Android notification
/// system (`More & Settings -> Notifications & reminders`).
class NotificationsSettingsScreen extends StatelessWidget {
  final NotificationsController controller;
  final VoidCallback onBack;
  final VoidCallback? onOpenTaskReminders;

  const NotificationsSettingsScreen({
    super.key,
    required this.controller,
    required this.onBack,
    this.onOpenTaskReminders,
  });

  DaywellStatusTone _bannerToneFor(NotificationPermissionSnapshot snapshot) {
    if (!snapshot.status.isEnabled) {
      switch (snapshot.status) {
        case NotificationPermissionStatus.notRequested:
          return DaywellStatusTone.info;
        case NotificationPermissionStatus.denied:
        case NotificationPermissionStatus.disabledInSettings:
          return DaywellStatusTone.warning;
        case NotificationPermissionStatus.permanentlyDenied:
          return DaywellStatusTone.error;
        case NotificationPermissionStatus.enabled:
          return DaywellStatusTone.success;
      }
    }
    if (snapshot.needsDeliveryAttention) {
      return DaywellStatusTone.warning;
    }
    return DaywellStatusTone.success;
  }

  String _permissionTitle(NotificationPermissionSnapshot snapshot) {
    if (snapshot.status.isEnabled && snapshot.hasBlockedChannels) {
      return 'Some notification channels are turned off';
    }
    if (snapshot.status.isEnabled && snapshot.deliveryRestricted) {
      return 'Notifications enabled (battery restricted)';
    }
    return snapshot.status.titleLabel;
  }

  String _permissionMessage(NotificationPermissionSnapshot snapshot) {
    switch (snapshot.status) {
      case NotificationPermissionStatus.enabled:
        if (snapshot.hasBlockedChannels) {
          return 'Daywell has notification permission, but one or more Android channels are silenced (${snapshot.blockedChannelIds.join(', ')}). Open Android settings to re-enable them.';
        }
        if (snapshot.deliveryRestricted) {
          return 'Android battery or background restrictions may delay offline reminders. Adjust app settings if scheduled alerts arrive late.';
        }
        return 'Daywell can deliver offline reminders for tasks, calendar events, finance alerts, SMS drafts, and daily rhythm check-ins.';
      case NotificationPermissionStatus.notRequested:
        return 'Daywell uses local offline notifications so you do not miss tasks, calendar events, finance check-ins, SMS drafts, or daily rhythm prompts.';
      case NotificationPermissionStatus.denied:
        return 'Notification permission is currently off. Allow notifications so Daywell can deliver reminders you turn on.';
      case NotificationPermissionStatus.permanentlyDenied:
        return 'Notification permission was blocked on this device. Open Android notification settings to enable alerts for Daywell.';
      case NotificationPermissionStatus.disabledInSettings:
        return 'Notifications are turned off in Android settings. Enable them in system settings to receive local reminders.';
    }
  }

  String _formatHhMmDisplay(String hhMm) {
    final parsed = DayTimeOfDay.tryParse(hhMm);
    if (parsed == null) return hhMm;
    return '${parsed.toIsoString()} (${parsed.toDisplay12Hour()})';
  }

  Future<void> _pickTime({
    required BuildContext context,
    required String currentHhMm,
    required Future<void> Function(String nextHhMm) onSelected,
  }) async {
    final parsed =
        DayTimeOfDay.tryParse(currentHhMm) ?? DayTimeOfDay(hour: 20, minute: 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parsed.hour, minute: parsed.minute),
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await onSelected(formatted);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        final state = controller.state;
        final prefs = state.preferences;
        final snapshot = state.permissionSnapshot;
        final semantic = context.daywellColors;
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final quietHours = prefs.quietHours;

        return Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: onBack),
            title: const Text('Notifications & reminders'),
            actions: [
              DaywellIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh permission status',
                onPressed: state.isLoading
                    ? null
                    : () => unawaited(controller.refreshPermissionStatus()),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              children: [
                DaywellStatusBanner(
                  tone: _bannerToneFor(snapshot),
                  title: _permissionTitle(snapshot),
                  message: _permissionMessage(snapshot),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingSm,
                  children: [
                    if (snapshot.status.canPromptInApp)
                      DaywellButton(
                        label: 'Request permission',
                        leadingIcon: Icons.notifications_active_outlined,
                        size: DaywellButtonSize.compact,
                        isLoading: state.isRequestingPermission,
                        onPressed: () =>
                            unawaited(controller.requestPermission()),
                      ),
                    if (snapshot.status.requiresSettingsRedirect ||
                        snapshot.needsDeliveryAttention ||
                        snapshot.status.isEnabled)
                      DaywellButton(
                        label: 'Open Android settings',
                        leadingIcon: Icons.settings_outlined,
                        variant: snapshot.status.requiresSettingsRedirect ||
                                snapshot.needsDeliveryAttention
                            ? DaywellButtonVariant.primary
                            : DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => unawaited(
                          controller.openAndroidNotificationSettings(),
                        ),
                      ),
                    if (onOpenTaskReminders != null)
                      DaywellButton(
                        label: 'Open Task Reminders',
                        variant: DaywellButtonVariant.secondary,
                        size: DaywellButtonSize.compact,
                        onPressed: onOpenTaskReminders,
                      ),
                  ],
                ),
                if (state.errorMessage != null &&
                    state.errorMessage!.isNotEmpty) ...[
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellStatusBanner(
                    tone: DaywellStatusTone.error,
                    message: state.errorMessage!,
                  ),
                ],
                const SizedBox(height: SharedDesignTokens.spacingLg),
                const DaywellSectionHeader(
                  title: 'Categories',
                ),
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Text(
                  'Turning off a category pauses future notifications from that area.',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0;
                          i < NotificationCategory.values.length;
                          i++) ...[
                        if (i > 0) Divider(height: 1, color: semantic.divider),
                        Builder(
                          builder: (BuildContext context) {
                            final category = NotificationCategory.values[i];
                            final isBlocked = snapshot.blockedChannelIds
                                .contains(category.channelId);
                            final subtitleText = isBlocked
                                ? '${category.description} Channel silenced in Android settings.'
                                : category.description;
                            return DaywellSwitchTile(
                              title: category.label,
                              subtitle: subtitleText,
                              value: prefs.isCategoryEnabled(category),
                              onChanged: (bool next) => unawaited(
                                controller.setCategoryEnabled(category, next),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingLg),
                const DaywellSectionHeader(
                  title: 'Quiet hours',
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DaywellSwitchTile(
                        title: 'Enable quiet hours',
                        subtitle:
                            'Silence alerts during quiet hours (Addis Ababa time). Alerts suppressed during quiet hours will not flood when they end.',
                        value: prefs.quietHoursEnabled,
                        onChanged: (bool enabled) => unawaited(
                          controller.setQuietHours(enabled: enabled),
                        ),
                      ),
                      Divider(height: 1, color: semantic.divider),
                      ListTile(
                        leading: Icon(
                          Icons.bedtime_outlined,
                          size: DaywellIconSize.lg,
                          color: prefs.quietHoursEnabled
                              ? colorScheme.primary
                              : semantic.textMuted,
                        ),
                        title: Text(
                          'Start time',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          _formatHhMmDisplay(prefs.quietHoursStart),
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          size: DaywellIconSize.md,
                          color: semantic.textMuted,
                        ),
                        onTap: () => unawaited(
                          _pickTime(
                            context: context,
                            currentHhMm: prefs.quietHoursStart,
                            onSelected: (next) =>
                                controller.setQuietHours(startTime: next),
                          ),
                        ),
                      ),
                      Divider(height: 1, color: semantic.divider),
                      ListTile(
                        leading: Icon(
                          Icons.wb_sunny_outlined,
                          size: DaywellIconSize.lg,
                          color: prefs.quietHoursEnabled
                              ? colorScheme.primary
                              : semantic.textMuted,
                        ),
                        title: Text(
                          'End time',
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${_formatHhMmDisplay(prefs.quietHoursEnd)}'
                          '${quietHours.crossesMidnight ? ' · Crosses midnight' : ''}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          size: DaywellIconSize.md,
                          color: semantic.textMuted,
                        ),
                        onTap: () => unawaited(
                          _pickTime(
                            context: context,
                            currentHhMm: prefs.quietHoursEnd,
                            onSelected: (next) =>
                                controller.setQuietHours(endTime: next),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingLg),
                const DaywellSectionHeader(
                  title: 'Finance daily reminder',
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(
                      Icons.schedule_rounded,
                      size: DaywellIconSize.lg,
                      color: colorScheme.primary,
                    ),
                    title: Text(
                      'Daily reminder time',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${_formatHhMmDisplay(prefs.financeReminderTime)} · Africa/Addis_Ababa (UTC+3). Used for daily Finance check-ins once enabled.',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: DaywellIconSize.md,
                      color: semantic.textMuted,
                    ),
                    onTap: () => unawaited(
                      _pickTime(
                        context: context,
                        currentHhMm: prefs.financeReminderTime,
                        onSelected: controller.setFinanceReminderTime,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingLg),
                const DaywellSectionHeader(
                  title: 'Daily Rhythm reminder',
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(
                      Icons.wb_twilight_rounded,
                      size: DaywellIconSize.lg,
                      color: prefs.dailyRhythmEnabled
                          ? colorScheme.primary
                          : semantic.textMuted,
                    ),
                    title: Text(
                      'Daily reminder time',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${_formatHhMmDisplay(prefs.dailyRhythmReminderTime)} · Africa/Addis_Ababa (UTC+3). Default 08:00; skipped once today is complete.',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: DaywellIconSize.md,
                      color: semantic.textMuted,
                    ),
                    onTap: () => unawaited(
                      _pickTime(
                        context: context,
                        currentHhMm: prefs.dailyRhythmReminderTime,
                        onSelected: controller.setDailyRhythmReminderTime,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingLg),
                const DaywellSectionHeader(
                  title: 'Android channels',
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellCard(
                  padding:
                      const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'All notifications use restrained local channels with zero external push servers.',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      for (final spec in NotificationChannelCatalog.allChannels)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: SharedDesignTokens.spacingXs,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  spec.name,
                                  style: textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: semantic.textPrimary,
                                  ),
                                ),
                              ),
                              DaywellStatusBadge(
                                label: snapshot.blockedChannelIds
                                        .contains(spec.id)
                                    ? 'Silenced'
                                    : spec.importance ==
                                            NotificationChannelImportanceLevel
                                                .low
                                        ? 'Quiet'
                                        : 'Standard',
                                tone:
                                    snapshot.blockedChannelIds.contains(spec.id)
                                        ? DaywellStatusTone.warning
                                        : DaywellStatusTone.neutral,
                                showIcon: false,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingXl),
              ],
            ),
          ),
        );
      },
    );
  }
}
