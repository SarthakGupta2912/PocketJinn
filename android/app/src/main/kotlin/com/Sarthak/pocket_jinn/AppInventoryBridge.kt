// What is this file for?
// Connects the app inventory channel to AppInventoryHelper. It uses the
// application context with the shared Pocket Jinn engine, so inventory
// questions keep working after the activity is swiped away.
package com.Sarthak.pocket_jinn

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Runs inventory reads and app-opening intents for Dart.
object AppInventoryBridge {
    private const val CHANNEL_NAME = "com.Sarthak.pocket_jinn/app_inventory"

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

    /// Tells Dart that one package was added, replaced or removed, so the
    /// cached inventory can update just that entry.
    fun notifyPackageChanged(packageName: String, removed: Boolean, profileSerial: Int) {
        val current = channel ?: return
        mainHandler.post {
            current.invokeMethod(
                "onPackageChanged",
                mapOf(
                    "packageName" to packageName,
                    "removed" to removed,
                    "profileSerial" to profileSerial,
                ),
            )
        }
    }

    /// Chooses the action for one inventory method call.
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val context = appContext
        if (context == null) {
            result.error("NO_CONTEXT", "The app is not ready yet.", null)
            return
        }
        when (call.method) {
            "scanApps" -> {
                // Reading ~100 packages can take a few hundred ms; keep it
                // off the main thread so startup never janks.
                Thread {
                    try {
                        val apps = AppInventoryHelper.scan(context)
                        mainHandler.post { result.success(apps) }
                    } catch (error: Exception) {
                        mainHandler.post {
                            result.error(
                                "SCAN_FAILED",
                                error.message ?: "Apps could not be read.",
                                null,
                            )
                        }
                    }
                }.start()
            }

            "getApp" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                val profileSerial = call.argument<Int>("profileSerial") ?: 0
                try {
                    result.success(
                        AppInventoryHelper.getApp(context, packageName, profileSerial),
                    )
                } catch (error: Exception) {
                    result.error("READ_FAILED", error.message ?: "App could not be read.", null)
                }
            }

            "getAppIcon" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                val profileSerial = call.argument<Int>("profileSerial") ?: 0
                result.success(
                    AppInventoryHelper.iconPng(context, packageName, profileSerial),
                )
            }

            "openAppPackage" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                val profileSerial = call.argument<Int>("profileSerial") ?: 0
                val freshStart = call.argument<Boolean>("freshStart") ?: false
                try {
                    result.success(openApp(context, packageName, profileSerial, freshStart))
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "The app could not open.", null)
                }
            }

            "openAppSettings" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                try {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName"),
                    )
                    result.success(
                        MapsBridge.openOrNotify(
                            context,
                            intent,
                            "Opening app settings.",
                            "App settings are ready.",
                            channelId = "pocket_jinn_app_settings",
                            channelName = "App settings",
                            channelDescription = "Opens an app's settings page.",
                            notificationTitle = "Tap to open app settings",
                            notificationId = 4112,
                            notificationIcon = android.R.drawable.ic_menu_manage,
                            tapMessage = "Tap the notification to open app settings.",
                        ),
                    )
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "Settings could not open.", null)
                }
            }

            "uninstallApp" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                try {
                    // The system uninstall dialog stays fully user-controlled.
                    val intent = Intent(
                        Intent.ACTION_DELETE,
                        Uri.parse("package:$packageName"),
                    )
                    result.success(
                        MapsBridge.openOrNotify(
                            context,
                            intent,
                            "Opening the uninstall confirmation.",
                            "Uninstall confirmation is ready.",
                            channelId = "pocket_jinn_uninstall",
                            channelName = "Uninstall",
                            channelDescription = "Opens the system uninstall dialog.",
                            notificationTitle = "Tap to uninstall",
                            notificationId = 4113,
                            notificationIcon = android.R.drawable.ic_delete,
                            tapMessage = "Tap the notification to uninstall.",
                        ),
                    )
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "Uninstall could not open.", null)
                }
            }

            "openPlayStore" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                val query = call.argument<String>("query").orEmpty()
                try {
                    val uri = if (packageName.isNotBlank()) {
                        Uri.parse("https://play.google.com/store/apps/details?id=$packageName")
                    } else {
                        Uri.parse(
                            "https://play.google.com/store/search?q=" +
                                Uri.encode(query) + "&c=apps",
                        )
                    }
                    val intent = Intent(Intent.ACTION_VIEW, uri)
                    // Prefer the Play Store app itself, per official linking
                    // docs; fall back to any browser when it is missing.
                    intent.setPackage("com.android.vending")
                    if (context.packageManager.resolveActivity(intent, 0) == null) {
                        intent.setPackage(null)
                    }
                    result.success(
                        MapsBridge.openOrNotify(
                            context,
                            intent,
                            "Opening the Play Store.",
                            "The Play Store page is ready.",
                            channelId = "pocket_jinn_store",
                            channelName = "Play Store",
                            channelDescription = "Opens a Play Store page.",
                            notificationTitle = "Tap to open the Play Store",
                            notificationId = 4114,
                            notificationIcon = android.R.drawable.ic_menu_search,
                            tapMessage = "Tap the notification to open the Play Store.",
                        ),
                    )
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message ?: "Play Store could not open.", null)
                }
            }

            "runSkillIntent" -> {
                try {
                    result.success(runSkillIntent(context, call))
                } catch (error: Exception) {
                    result.error("INTENT_FAILED", error.message ?: "That could not open.", null)
                }
            }

            "deviceInfo" -> {
                result.success(AppInventoryHelper.deviceInfo(context))
            }

            "appFunctionsProbe" -> {
                result.success(AppInventoryHelper.probeAppFunctions(context))
            }

            "scanAppCapabilities" -> {
                val packageName = call.argument<String>("packageName").orEmpty()
                Thread {
                    try {
                        val scanned = AppCapabilityHelper.scanPackage(context, packageName)
                        mainHandler.post { result.success(scanned) }
                    } catch (error: Exception) {
                        mainHandler.post {
                            result.error(
                                "SCAN_FAILED",
                                error.message ?: "Capabilities could not be read.",
                                null,
                            )
                        }
                    }
                }.start()
            }

            else -> result.notImplemented()
        }
    }

    /// Opens one app by package, using LauncherApps for other profiles.
    /// [freshStart] clears the existing task first (recipe replay needs
    /// the app's home screen, not wherever the user left it).
    private fun openApp(
        context: Context,
        packageName: String,
        profileSerial: Int,
        freshStart: Boolean = false,
    ): String {
        val mine = AppInventoryHelper.currentSerial(context)
        if (profileSerial != mine && profileSerial >= 0) {
            val user = AppInventoryHelper.userForSerial(context, profileSerial)
                ?: throw IllegalStateException("That app profile is no longer available.")
            val launcherApps = context.getSystemService(
                android.content.pm.LauncherApps::class.java,
            ) ?: throw IllegalStateException("That app could not open.")
            val activity = launcherApps.getActivityList(packageName, user).firstOrNull()
                ?: throw IllegalStateException("That app is not installed there.")
            launcherApps.startMainActivity(activity.componentName, user, null, null)
            return "Opening ${activity.label}."
        }
        val intent = context.packageManager.getLaunchIntentForPackage(packageName)
            ?: throw IllegalStateException("That app is not installed.")
        if (freshStart) {
            intent.addFlags(
                Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_ACTIVITY_NEW_TASK,
            )
        }
        val label = try {
            context.packageManager.getApplicationLabel(
                context.packageManager.getApplicationInfo(packageName, 0),
            ).toString()
        } catch (error: Exception) {
            packageName
        }
        return MapsBridge.openOrNotify(
            context,
            intent,
            "Opening $label.",
            "$label is ready.",
            channelId = "pocket_jinn_app_open",
            channelName = "Open app",
            channelDescription = "Opens the app you asked for.",
            notificationTitle = "Tap to open $label",
            notificationId = 4115,
            notificationIcon = android.R.drawable.ic_menu_view,
            tapMessage = "Tap the notification to open $label.",
        )
    }

    /// Runs one documented skill intent built in Dart (VIEW/DIAL/SENDTO…).
    /// String extras pass through; keys ending in _TIME_MS become longs
    /// (calendar begin/end), matching the Dart skill definitions.
    private fun runSkillIntent(context: Context, call: MethodCall): String {
        val action = call.argument<String>("action").orEmpty()
        if (action.isBlank()) throw IllegalArgumentException("Missing action.")
        val uriText = call.argument<String>("uri").orEmpty()
        val intent = Intent(action)
        if (uriText.isNotBlank()) intent.data = Uri.parse(uriText)
        val type = call.argument<String>("type").orEmpty()
        if (type.isNotBlank()) intent.type = type
        val packageName = call.argument<String>("packageName").orEmpty()
        if (packageName.isNotBlank()) intent.setPackage(packageName)
        val componentClass = call.argument<String>("componentClass").orEmpty()
        if (componentClass.isNotBlank()) {
            val pkg = packageName.ifBlank {
                call.argument<String>("targetPackage").orEmpty()
            }
            if (pkg.isNotBlank()) intent.setClassName(pkg, componentClass)
        }
        val extras = call.argument<Map<*, *>>("extras") ?: emptyMap<Any, Any>()
        for ((key, value) in extras) {
            val name = key.toString()
            when (value) {
                is Boolean -> intent.putExtra(name, value)
                is Int -> intent.putExtra(name, value)
                is Long -> intent.putExtra(name, value)
                is Double -> intent.putExtra(name, value)
                is Float -> intent.putExtra(name, value)
                else -> {
                    val text = value?.toString() ?: continue
                    if (name.endsWith("_TIME_MS") || name == "beginTime" || name == "endTime") {
                        text.toLongOrNull()?.let { intent.putExtra(name, it) }
                    } else {
                        intent.putExtra(name, text)
                    }
                }
            }
        }
        return MapsBridge.openOrNotify(
            context,
            intent,
            "Opening that for you.",
            "Ready when you tap.",
            channelId = "pocket_jinn_skills",
            channelName = "App actions",
            channelDescription = "Opens the app action you asked for.",
            notificationTitle = "Tap to continue",
            notificationId = 4116,
            notificationIcon = android.R.drawable.ic_menu_view,
            tapMessage = "Tap the notification to continue.",
        )
    }
}
