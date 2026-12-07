package com.example.personalmanagement

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

object NotificationPlatformBridge {
    const val CHANNEL_NAME = "com.example.personalmanagement/notifications"
    const val REQUEST_POST_NOTIFICATIONS = 9106

    private const val PREFS_NAME = "daywell_notifications_prefs"
    private const val KEY_PERMISSION_REQUESTED_ONCE = "post_notifications_requested_once"

    fun hasPostNotificationsPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return true
        }
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun markPermissionRequested(context: Context) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_PERMISSION_REQUESTED_ONCE, true)
            .apply()
    }

    fun wasPermissionRequestedBefore(context: Context): Boolean {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_PERMISSION_REQUESTED_ONCE, false)
    }

    fun getBlockedChannelIds(context: Context): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return emptyList()
        }
        return try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return emptyList()
            manager.notificationChannels
                .filter { it.importance == NotificationManager.IMPORTANCE_NONE }
                .map { it.id }
                .sorted()
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        return try {
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            powerManager?.isIgnoringBatteryOptimizations(context.packageName) ?: true
        } catch (_: Exception) {
            true
        }
    }

    fun isBackgroundRestricted(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return false
        }
        return try {
            val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            activityManager?.isBackgroundRestricted ?: false
        } catch (_: Exception) {
            false
        }
    }

    fun getPermissionDiagnostics(context: Context, activity: Activity? = null): Map<String, Any?> {
        val areEnabled = try {
            NotificationManagerCompat.from(context).areNotificationsEnabled()
        } catch (_: Exception) {
            true
        }
        val postGranted = hasPostNotificationsPermission(context)
        val requestedBefore = wasPermissionRequestedBefore(context)
        val shouldShowRationale = if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            activity != null &&
            !postGranted
        ) {
            try {
                ActivityCompat.shouldShowRequestPermissionRationale(
                    activity,
                    Manifest.permission.POST_NOTIFICATIONS
                )
            } catch (_: Exception) {
                false
            }
        } else {
            false
        }

        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "areNotificationsEnabled" to areEnabled,
            "postNotificationsGranted" to postGranted,
            "requestedBefore" to requestedBefore,
            "shouldShowRationale" to shouldShowRationale,
            "isIgnoringBatteryOptimizations" to isIgnoringBatteryOptimizations(context),
            "isBackgroundRestricted" to isBackgroundRestricted(context),
            "blockedChannelIds" to getBlockedChannelIds(context)
        )
    }

    fun openNotificationSettings(context: Context, channelId: String? = null): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !channelId.isNullOrBlank()) {
            try {
                val channelIntent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                    if (context !is Activity) {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                }
                context.startActivity(channelIntent)
                return true
            } catch (_: Exception) {
                // Fall back to app notification settings
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val appNotifIntent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    if (context !is Activity) {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                }
                context.startActivity(appNotifIntent)
                return true
            } catch (_: Exception) {
                // Fall back to application details settings
            }
        }

        return try {
            val detailsIntent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", context.packageName, null)
            ).apply {
                if (context !is Activity) {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            }
            context.startActivity(detailsIntent)
            true
        } catch (_: Exception) {
            false
        }
    }
}
