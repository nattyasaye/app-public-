import '../../domain/notifications/notification_models.dart';

class NotificationsState {
  final bool isLoading;
  final bool isRequestingPermission;
  final String? errorMessage;
  final NotificationPreferences preferences;
  final NotificationPermissionSnapshot permissionSnapshot;
  final List<ScheduledNotificationMetadata> scheduledMetadata;
  final NotificationTapRoute? pendingTapRoute;

  NotificationsState({
    this.isLoading = false,
    this.isRequestingPermission = false,
    this.errorMessage,
    this.preferences = const NotificationPreferences(),
    NotificationPermissionSnapshot? permissionSnapshot,
    this.scheduledMetadata = const <ScheduledNotificationMetadata>[],
    this.pendingTapRoute,
  }) : permissionSnapshot =
            permissionSnapshot ?? NotificationPermissionSnapshot.initial();

  NotificationsState copyWith({
    bool? isLoading,
    bool? isRequestingPermission,
    String? errorMessage,
    bool clearError = false,
    NotificationPreferences? preferences,
    NotificationPermissionSnapshot? permissionSnapshot,
    List<ScheduledNotificationMetadata>? scheduledMetadata,
    NotificationTapRoute? pendingTapRoute,
    bool clearPendingTapRoute = false,
  }) {
    return NotificationsState(
      isLoading: isLoading ?? this.isLoading,
      isRequestingPermission:
          isRequestingPermission ?? this.isRequestingPermission,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      preferences: preferences ?? this.preferences,
      permissionSnapshot: permissionSnapshot ?? this.permissionSnapshot,
      scheduledMetadata: scheduledMetadata ?? this.scheduledMetadata,
      pendingTapRoute: clearPendingTapRoute
          ? null
          : (pendingTapRoute ?? this.pendingTapRoute),
    );
  }
}
