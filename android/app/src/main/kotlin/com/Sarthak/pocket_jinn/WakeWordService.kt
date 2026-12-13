// What is this file for?
// Keeps Pocket Jinn alive in the background with a small microphone
// notification, so the offline "Hey Jinn" detector can keep listening. It also
// remembers the user's choice, watches for a silent stop and helps after a
// reboot.
package com.Sarthak.pocket_jinn

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.LauncherApps
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.UserHandle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import androidx.core.content.ContextCompat

class WakeWordService : Service() {
    companion object {
        /// Low-importance channel for the ongoing service notification.
        private const val SERVICE_CHANNEL_ID = "pocket_jinn_wake_service"

        /// High-importance channel for the "I heard you" notification.
        private const val ALERT_CHANNEL_ID = "pocket_jinn_wake_alert"

        /// Medium-importance channel for "listening stopped" reminders.
        private const val STATUS_CHANNEL_ID = "pocket_jinn_wake_status"

        /// Extra that tells MainActivity a wake notification was tapped.
        const val WAKE_EXTRA = "wake_pending"

        private const val SERVICE_NOTIFICATION_ID = 4104
        private const val ALERT_NOTIFICATION_ID = 4105
        private const val RESUME_NOTIFICATION_ID = 4106

        private const val PREFS_NAME = "pocket_jinn_wake"
        private const val KEY_ENABLED = "wake_enabled"
        private const val KEY_OVERLAY = "overlay_enabled"
        private const val WATCHDOG_REQUEST = 4107
        private const val OVERLAY_ACTION =
            "com.Sarthak.pocket_jinn.TOGGLE_OVERLAY"

        /// How often the watchdog checks that the detector is still alive.
        private const val WATCHDOG_INTERVAL_MS = 15 * 60 * 1000L

        /// How long the detector may stay silent after a swipe-away.
        private const val HEARTBEAT_GRACE_MS = 25_000L

        /// True while the foreground service is running.
        @Volatile
        var isRunning = false
            private set

        /// When the current listening session began, in wall-clock millis.
        @Volatile
        var startedAtMillis = 0L
            private set

        /// Last time the Dart detector reported that it was still alive.
        @Volatile
        private var lastHeartbeatMillis = 0L

        /// True while a voice command is recording through the microphone.
        @Volatile
        var isCommandListening = false
            private set

        /// Updates the ongoing notification so the user can see that Jinn is
        /// recording a command right now, even when the app is in the
        /// background.
        fun setCommandListening(context: Context, listening: Boolean) {
            isCommandListening = listening
            if (!isRunning) return
            val manager =
                context.getSystemService(NotificationManager::class.java) ?: return
            try {
                manager.notify(SERVICE_NOTIFICATION_ID, buildService(context))
            } catch (error: Exception) {
                // The notification permission may have been revoked.
            }
        }

        /// Starts the foreground service from the visible app.
        fun start(context: Context) {
            val intent = Intent(context, WakeWordService::class.java)
            ContextCompat.startForegroundService(context, intent)
        }

        /// Stops the foreground service and its ongoing notification.
        fun stop(context: Context) {
            context.stopService(Intent(context, WakeWordService::class.java))
        }

        /// True when the user left the wake word switched on.
        fun wantsEnabled(context: Context): Boolean {
            return prefs(context).getBoolean(KEY_ENABLED, false)
        }

        /// Saves the user's choice and starts or stops the watchdog.
        fun setWantsEnabled(context: Context, enabled: Boolean) {
            prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
            if (enabled) {
                scheduleWatchdog(context)
            } else {
                cancelWatchdog(context)
            }
        }

        /// True when the user wants the floating Jinn button.
        fun isOverlayEnabled(context: Context): Boolean {
            return prefs(context).getBoolean(KEY_OVERLAY, false)
        }

        /// Saves the floating-button choice and updates a running service.
        fun setOverlayEnabled(context: Context, enabled: Boolean): Boolean {
            prefs(context).edit().putBoolean(KEY_OVERLAY, enabled).apply()
            if (enabled && !Settings.canDrawOverlays(context)) return false
            context.sendBroadcast(Intent(OVERLAY_ACTION).setPackage(context.packageName))
            return true
        }

        /// True when Android already allows drawing over other apps.
        fun canDrawOverlay(context: Context): Boolean {
            return Settings.canDrawOverlays(context)
        }

        /// Marks the Dart detector as alive.
        fun noteHeartbeat() {
            lastHeartbeatMillis = System.currentTimeMillis()
        }

        /// Shows the tap-to-speak notification after a background wake.
        fun showWakeNotification(context: Context) {
            ensureChannels(context)
            val manager =
                context.getSystemService(NotificationManager::class.java) ?: return
            manager.notify(ALERT_NOTIFICATION_ID, buildAlert(context))
        }

        /// Tells the user that listening stopped and how to start it again.
        fun showResumeNotification(context: Context) {
            ensureChannels(context)
            val manager =
                context.getSystemService(NotificationManager::class.java) ?: return
            manager.notify(RESUME_NOTIFICATION_ID, buildResume(context))
        }

        /// Creates the quiet, loud and reminder channels when needed.
        fun ensureChannels(context: Context) {
            val manager =
                context.getSystemService(NotificationManager::class.java) ?: return
            val serviceChannel = NotificationChannel(
                SERVICE_CHANNEL_ID,
                "Wake word",
                NotificationManager.IMPORTANCE_LOW,
            )
            serviceChannel.description =
                "Keeps the offline \"Hey Jinn\" detector running."
            manager.createNotificationChannel(serviceChannel)

            val alertChannel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "Wake word alerts",
                NotificationManager.IMPORTANCE_HIGH,
            )
            alertChannel.description = "Tells you when \"Hey Jinn\" was heard."
            manager.createNotificationChannel(alertChannel)

            val statusChannel = NotificationChannel(
                STATUS_CHANNEL_ID,
                "Wake word reminders",
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            statusChannel.description = "Tells you when listening stopped."
            manager.createNotificationChannel(statusChannel)
        }

        /// Schedules a repeating check that the detector did not stop silently.
        fun scheduleWatchdog(context: Context) {
            val alarm = context.getSystemService(AlarmManager::class.java) ?: return
            val intent = Intent(context, WatchdogReceiver::class.java)
            val pending = PendingIntent.getBroadcast(
                context,
                WATCHDOG_REQUEST,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarm.setInexactRepeating(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + WATCHDOG_INTERVAL_MS,
                WATCHDOG_INTERVAL_MS,
                pending,
            )
        }

        /// Stops the repeating watchdog.
        fun cancelWatchdog(context: Context) {
            val alarm = context.getSystemService(AlarmManager::class.java) ?: return
            val intent = Intent(context, WatchdogReceiver::class.java)
            val pending = PendingIntent.getBroadcast(
                context,
                WATCHDOG_REQUEST,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarm.cancel(pending)
        }

        /// Returns the small private file that remembers the switch.
        private fun prefs(context: Context) =
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        /// Builds an intent that opens the app, with a flag only for the alert.
        private fun openApp(context: Context, isWake: Boolean): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                if (isWake) putExtra(WAKE_EXTRA, true)
            }
            return PendingIntent.getActivity(
                context,
                if (isWake) ALERT_NOTIFICATION_ID else SERVICE_NOTIFICATION_ID,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /// The small ongoing notification that keeps the detector alive. It
        /// changes to a red "listening to you" title while a command records.
        private fun buildService(context: Context): Notification {
            val builder = Notification.Builder(context, SERVICE_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentIntent(openApp(context, isWake = false))
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
            if (isCommandListening) {
                return builder
                    .setContentTitle("Listening to you now")
                    .setContentText("Speak your command. Tap to open Pocket Jinn.")
                    .setColor(Color.parseColor("#B3261E"))
                    .build()
            }
            return builder
                .setContentTitle("Listening for \"Hey Jinn\"")
                .setContentText("Say the wake name, or tap to speak.")
                .addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_btn_speak_now,
                        "Talk now",
                        openApp(context, isWake = true),
                    ).build(),
                )
                .build()
        }

        /// The alert shown when a wake happens while the app is hidden.
        private fun buildAlert(context: Context): Notification {
            return Notification.Builder(context, ALERT_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentTitle("Pocket Jinn heard you")
                .setContentText("Tap to speak your command.")
                .setContentIntent(openApp(context, isWake = true))
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_MESSAGE)
                .build()
        }

        /// The reminder shown after a silent stop or a reboot.
        private fun buildResume(context: Context): Notification {
            return Notification.Builder(context, STATUS_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setContentTitle("Wake word is off")
                .setContentText("Tap to start listening for \"Hey Jinn\" again.")
                .setContentIntent(openApp(context, isWake = false))
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_REMINDER)
                .build()
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private var overlayButton: View? = null
    private val overlayReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (isOverlayEnabled(context)) addOverlay() else removeOverlay()
        }
    }

    // Package changes for this profile. Registered dynamically here (not in
    // the manifest) because manifest receivers cannot reliably receive
    // PACKAGE_ADDED/REMOVED/REPLACED while the app is stopped; this service
    // is exactly when Pocket Jinn is alive in the background.
    private val packageReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val packageName = intent.data?.schemeSpecificPart ?: return
            val removed = intent.action == Intent.ACTION_PACKAGE_REMOVED
            AppInventoryBridge.notifyPackageChanged(
                packageName,
                removed,
                AppInventoryHelper.currentSerial(context),
            )
        }
    }

    // Package changes in work/cloned profiles never arrive as broadcasts
    // (PackageManager does not deliver them), so LauncherApps covers those.
    private val launcherAppsCallback = object : LauncherApps.Callback() {
        override fun onPackageAdded(packageName: String, user: UserHandle) {
            notifyProfileChange(packageName, user, removed = false)
        }

        override fun onPackageRemoved(packageName: String, user: UserHandle) {
            notifyProfileChange(packageName, user, removed = true)
        }

        override fun onPackageChanged(packageName: String, user: UserHandle) {
            notifyProfileChange(packageName, user, removed = false)
        }

        override fun onPackagesAvailable(
            packageNames: Array<out String>,
            user: UserHandle,
            replacing: Boolean,
        ) {
            for (packageName in packageNames) {
                notifyProfileChange(packageName, user, removed = false)
            }
        }

        override fun onPackagesUnavailable(
            packageNames: Array<out String>,
            user: UserHandle,
            replacing: Boolean,
        ) {
            if (!replacing) {
                for (packageName in packageNames) {
                    notifyProfileChange(packageName, user, removed = true)
                }
            }
        }

        private fun notifyProfileChange(
            packageName: String,
            user: UserHandle,
            removed: Boolean,
        ) {
            AppInventoryBridge.notifyPackageChanged(
                packageName,
                removed,
                AppInventoryHelper.serialFor(this@WakeWordService, user),
            )
        }
    }
    private var launcherAppsRegistered = false

    /// Creates the channels, holds the CPU awake and shows the notification.
    override fun onCreate() {
        super.onCreate()
        isCommandListening = false
        ensureChannels(this)
        ContextCompat.registerReceiver(
            this,
            overlayReceiver,
            IntentFilter(OVERLAY_ACTION),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        val packageFilter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addDataScheme("package")
        }
        // System package broadcasts are protected, so EXPORTED is correct
        // here and required by Android 13+ for context-registered receivers.
        ContextCompat.registerReceiver(
            this,
            packageReceiver,
            packageFilter,
            ContextCompat.RECEIVER_EXPORTED,
        )
        try {
            getSystemService(LauncherApps::class.java)
                ?.registerCallback(launcherAppsCallback, handler)
            launcherAppsRegistered = true
        } catch (error: Exception) {
            launcherAppsRegistered = false
        }
        if (isOverlayEnabled(this) && canDrawOverlay(this)) addOverlay()
        startedAtMillis = System.currentTimeMillis()
        lastHeartbeatMillis = startedAtMillis
        wakeLock = getSystemService(PowerManager::class.java)
            ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PocketJinn:wake")
            ?.apply {
                setReferenceCounted(false)
                acquire()
            }
        try {
            startForeground(
                SERVICE_NOTIFICATION_ID,
                buildService(this),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
            )
            isRunning = true
        } catch (error: Exception) {
            isRunning = false
            showResumeNotification(this)
            stopSelf()
        }
    }

    /// Keeps the service alive, but never pretends after a cold restart.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!isRunning) return START_NOT_STICKY
        if (intent == null) {
            // Android restarted the service after the app process died, so the
            // Flutter detector is gone. Ask the user to open the app again.
            showResumeNotification(this)
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    /// Checks shortly after a swipe-away that the detector is still alive.
    /// A service started only for a voice command sends no wake heartbeat,
    /// so while that command is listening (or finishing in the background)
    /// the service must stay up until Dart releases it.
    override fun onTaskRemoved(rootIntent: Intent?) {
        val service = this
        val check = object : Runnable {
            override fun run() {
                if (!isRunning) return
                if (isCommandListening) {
                    // Dart releases the service when the command finishes;
                    // keep checking in case it never gets the chance.
                    service.handler.postDelayed(this, HEARTBEAT_GRACE_MS)
                    return
                }
                // A service started only for a command (wake word off) sends
                // no wake heartbeat and is owned by Dart, so the heartbeat
                // age must never stop it during background processing.
                if (!wantsEnabled(service)) return
                val age = System.currentTimeMillis() - lastHeartbeatMillis
                if (age > HEARTBEAT_GRACE_MS) {
                    showResumeNotification(service)
                    service.stopSelf()
                }
            }
        }
        handler.postDelayed(check, HEARTBEAT_GRACE_MS)
        super.onTaskRemoved(rootIntent)
    }

    /// Releases the CPU lock and remembers that the service stopped.
    override fun onDestroy() {
        isRunning = false
        isCommandListening = false
        handler.removeCallbacksAndMessages(null)
        removeOverlay()
        try {
            unregisterReceiver(overlayReceiver)
        } catch (error: Exception) {
            // The receiver may already be gone.
        }
        try {
            unregisterReceiver(packageReceiver)
        } catch (error: Exception) {
            // The receiver may already be gone.
        }
        if (launcherAppsRegistered) {
            try {
                getSystemService(LauncherApps::class.java)
                    ?.unregisterCallback(launcherAppsCallback)
            } catch (error: Exception) {
                // The callback may already be gone.
            }
            launcherAppsRegistered = false
        }
        wakeLock?.let { lock ->
            if (lock.isHeld) lock.release()
        }
        wakeLock = null
        super.onDestroy()
    }

    /// Adds a small clickable "Jinn" button over other apps.
    private fun addOverlay() {
        if (overlayButton != null || !canDrawOverlay(this)) return
        val button = TextView(this).apply {
            text = "Jinn"
            textSize = 15f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            val background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#6750A4"))
            }
            this.background = background
            setPadding(24, 16, 24, 16)
            setOnClickListener {
                WakeBridge.pendingWake = true
                val intent = Intent(this@WakeWordService, MainActivity::class.java)
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                try {
                    startActivity(intent)
                } catch (error: Exception) {
                    showResumeNotification(this@WakeWordService)
                }
            }
        }
        val density = resources.displayMetrics.density
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            android.graphics.PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = (16 * density).toInt()
            y = (120 * density).toInt()
        }
        try {
            val manager = getSystemService(WindowManager::class.java)
            manager?.addView(button, params)
            overlayButton = button
        } catch (error: Exception) {
            // The user may have revoked the overlay permission.
        }
    }

    /// Removes the floating button when it is no longer wanted.
    private fun removeOverlay() {
        val button = overlayButton ?: return
        overlayButton = null
        try {
            getSystemService(WindowManager::class.java)?.removeView(button)
        } catch (error: Exception) {
            // The view may already be gone.
        }
    }

    /// The service is not bound.
    override fun onBind(intent: Intent?): IBinder? = null
}
