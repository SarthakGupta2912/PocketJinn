// What is this file for?
// Connects the accessibility channel to JinnAccessibilityService. Uses
// the shared Pocket Jinn engine so agent runs keep working after the
// activity is swiped away. The service itself is enabled by the user in
// Android Settings — this bridge never enables it behind their back.
package com.Sarthak.pocket_jinn

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Runs accessibility observations/actions for Dart.
object AccessibilityBridge {
    private const val CHANNEL_NAME = "com.Sarthak.pocket_jinn/accessibility"

    private var channel: MethodChannel? = null
    private var engine: FlutterEngine? = null
    private var appContext: Context? = null
    private var activity: MainActivity? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    /// Registers the channel once for the shared engine.
    fun attach(newEngine: FlutterEngine, newActivity: MainActivity) {
        appContext = newActivity.applicationContext
        activity = newActivity
        if (engine === newEngine && channel != null) return
        engine = newEngine
        channel = MethodChannel(newEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        channel?.setMethodCallHandler { call, result -> handle(call, result) }
    }

    /// Forgets the activity when destroyed, but keeps the channel alive.
    fun detachActivity(activity: MainActivity) {
        if (this.activity === activity) this.activity = null
    }

    /// The overlay STOP button was pressed.
    fun notifyAgentStop() {
        postToDart("onAgentStopRequested", null)
    }

    /// Teach mode finished via the pill Stop button.
    fun notifyTeachStop() {
        postToDart("onTeachStop", null)
    }

    /// Teach mode was cancelled via the pill.
    fun notifyTeachCancel() {
        postToDart("onTeachCancel", null)
    }

    /// Teach mode hit a blocked app and stopped itself.
    fun notifyTeachBlocked(packageName: String) {
        postToDart("onTeachBlocked", mapOf("packageName" to packageName))
    }

    private fun postToDart(method: String, arguments: Any?) {
        val current = channel ?: return
        mainHandler.post { current.invokeMethod(method, arguments) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("NO_CONTEXT", "The app is not ready yet.", null)
            return
        }
        when (call.method) {
            "isEnabled" -> result.success(isServiceEnabled(context))

            "launchAppFresh" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                try {
                    if (packageName.isBlank()) {
                        throw IllegalArgumentException("Missing package name.")
                    }
                    val intent = context.packageManager
                        .getLaunchIntentForPackage(packageName)
                        ?: throw IllegalStateException("That app is not installed.")
                    intent.addFlags(
                        Intent.FLAG_ACTIVITY_CLEAR_TASK or
                            Intent.FLAG_ACTIVITY_NEW_TASK,
                    )
                    context.startActivity(intent)
                    result.success(true)
                } catch (error: Exception) {
                    result.success(false)
                }
            }

            "bringToFront" -> {
                try {
                    val intent = Intent(context, MainActivity::class.java).apply {
                        addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT,
                        )
                    }
                    context.startActivity(intent)
                    result.success(true)
                } catch (error: Exception) {
                    result.error(
                        "BRING_FAILED",
                        error.message ?: "The app could not come forward.",
                        null,
                    )
                }
            }

            "openAccessibilitySettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    result.success(
                        MapsBridge.openOrNotify(
                            context,
                            intent,
                            "Opening accessibility settings.",
                            "Accessibility settings are ready.",
                            channelId = "pocket_jinn_accessibility",
                            channelName = "Accessibility settings",
                            channelDescription = "Turn on Pocket Jinn screen control.",
                            notificationTitle = "Tap to open accessibility settings",
                            notificationId = 4117,
                            notificationIcon = android.R.drawable.ic_menu_manage,
                            tapMessage = "Tap the notification to open accessibility settings.",
                        ),
                    )
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "Settings could not open.", null)
                }
            }

            "observe" -> {
                val service = JinnAccessibilityService.instance
                if (service == null) {
                    result.success(null)
                } else {
                    result.success(service.observe())
                }
            }

            "act" -> {
                val service = JinnAccessibilityService.instance
                val request = call.argument<Map<*, *>>("request") ?: emptyMap<Any, Any>()
                if (service == null) {
                    result.success(mapOf("ok" to false, "message" to "Screen control is off."))
                } else {
                    result.success(service.act(request))
                }
            }

            "showAgentOverlay" -> {
                val text = call.argument<String>("text").orEmpty()
                    .ifBlank { "Jinn is controlling your phone — STOP" }
                JinnAccessibilityService.instance?.showAgentOverlay(text)
                result.success(true)
            }

            "hideAgentOverlay" -> {
                JinnAccessibilityService.instance?.hideAgentOverlay()
                result.success(true)
            }

            "isStopRequested" -> {
                result.success(JinnAccessibilityService.stopRequested)
            }

            "clearStopRequest" -> {
                JinnAccessibilityService.stopRequested = false
                result.success(true)
            }

            "startTeach" -> {
                val service = JinnAccessibilityService.instance
                if (service == null) {
                    result.error(
                        "SERVICE_OFF",
                        "Screen control is not connected yet.",
                        null,
                    )
                } else {
                    service.startTeachRecording()
                    result.success(true)
                }
            }

            "stopTeach" -> {
                JinnAccessibilityService.instance?.stopTeachRecording()
                result.success(true)
            }

            "getTeachEvents" -> {
                result.success(
                    JinnAccessibilityService.instance?.drainTeachEvents()
                        ?: emptyList<Map<String, Any?>>(),
                )
            }

            else -> result.notImplemented()
        }
    }

    /// True when our service is listed among enabled accessibility services.
    private fun isServiceEnabled(context: Context): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        val component = "${context.packageName}/${JinnAccessibilityService::class.java.name}"
        return enabled.split(':').any { it.equals(component, ignoreCase = true) }
    }
}
