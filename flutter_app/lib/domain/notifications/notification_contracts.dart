import 'dart:async';

import '../../core/interfaces/platform_service_interfaces.dart';
import 'notification_models.dart';

/// Pure domain gateway interface implemented by [LocalNotificationService] and
/// test doubles without coupling `application/` to Flutter plugins or Android APIs.
abstract class INotificationCoordinator implements INotificationService {
  @override
  Future<void> initialize();

  Stream<String> get tapPayloadStream;

  Future<String?> consumeInitialTapPayload();

  Future<NotificationPermissionSnapshot> getPermissionSnapshot();

  Future<NotificationPermissionSnapshot> requestPermissionWithSnapshot();

  Future<bool> openNotificationSettings({String? channelId});

  void syncPolicyState({
    required NotificationPreferences preferences,
    required List<ScheduledNotificationMetadata> trackedMetadata,
    NotificationPermissionSnapshot? permissionSnapshot,
    void Function(List<ScheduledNotificationMetadata> updated)?
        onMetadataChanged,
  });

  List<ScheduledNotificationMetadata> get trackedMetadata;

  Future<NotificationScheduleDecision> scheduleCategorizedNotification(
    NotificationScheduleRequest request,
  );

  Future<void> cancelNotificationByKey(String notificationKey);

  Future<void> cancelStaleTaskReminders(Set<String> activeTaskIds);

  Future<void> cancelStaleCalendarReminders(
    Set<String> activeEventIds, {
    Set<String>? activeNotificationKeys,
  });

  Future<void> cancelStaleFinanceDailyReminders(
    Set<String> activeNotificationKeys,
  );

  Future<void> cancelStaleDailyRhythmReminders(
    Set<String> activeNotificationKeys,
  );

  Future<void> cancelCategoryNotifications(NotificationCategory category);

  Future<void> cancelAllCategorizedNotifications();
}
