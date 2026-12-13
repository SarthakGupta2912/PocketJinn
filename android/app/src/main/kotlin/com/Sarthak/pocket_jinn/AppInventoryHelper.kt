// What is this file for?
// Reads the launchable apps on this device for the on-device inventory.
// Personal-profile apps come from a MAIN+LAUNCHER query (made visible by
// the manifest <queries> block — see AndroidManifest.xml for why); other
// profiles (work/cloned) come from LauncherApps. Icons are deliberately
// not part of this data: they are loaded one at a time for the UI only.
package com.Sarthak.pocket_jinn

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.LauncherApps
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.UserHandle
import android.os.UserManager
import java.io.ByteArrayOutputStream
import java.io.File

/// Collects launchable-app facts and basic device facts, all on-device.
object AppInventoryHelper {
    /// Scans every launchable app in this profile and visible other
    /// profiles, sorted by label. Returns plain maps for the bridge.
    fun scan(context: Context): List<Map<String, Any?>> {
        val packageManager = context.packageManager
        val entries = LinkedHashMap<String, Map<String, Any?>>()
        val launcherIntent = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = packageManager.queryIntentActivities(
            launcherIntent,
            PackageManager.MATCH_ALL,
        )
        for (info in resolved) {
            val appInfo = info.activityInfo?.applicationInfo ?: continue
            val entry = buildEntry(packageManager, appInfo, currentSerial(context))
            entries[key(entry)] = entry
        }
        addProfileApps(context, packageManager, entries)
        return entries.values.sortedBy {
            (it[KEY_LABEL] as? String ?: "").lowercase()
        }
    }

    /// Reads one app again after a package-change broadcast, or null when
    /// it is gone or has no launcher activity in that profile.
    fun getApp(
        context: Context,
        packageName: String,
        profileSerial: Int,
    ): Map<String, Any?>? {
        val packageManager = context.packageManager
        if (profileSerial != currentSerial(context)) {
            val user = userForSerial(context, profileSerial) ?: return null
            val launcherApps = launcherApps(context) ?: return null
            val activities = launcherApps.getActivityList(packageName, user)
            val first = activities.firstOrNull() ?: return null
            // A synthesized details-page-only entry is not a launchable app.
            if (first.activityInfo.name.contains("Synthetic")) return null
            return buildEntry(packageManager, first.applicationInfo, profileSerial)
        }
        val launchable = packageManager.queryIntentActivities(
            Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setPackage(packageName),
            PackageManager.MATCH_ALL,
        )
        if (launchable.isEmpty()) return null
        val appInfo = packageManager.getApplicationInfo(packageName, 0)
        return buildEntry(packageManager, appInfo, profileSerial)
    }

    /// PNG bytes for one app icon, made only when the UI asks for it.
    fun iconPng(
        context: Context,
        packageName: String,
        profileSerial: Int,
    ): ByteArray? {
        val packageManager = context.packageManager
        val drawable = try {
            if (profileSerial != currentSerial(context)) {
                val user = userForSerial(context, profileSerial) ?: return null
                val launcherApps = launcherApps(context) ?: return null
                val activity = launcherApps.getActivityList(packageName, user)
                    .firstOrNull() ?: return null
                activity.getIcon(0)
            } else {
                packageManager.getApplicationIcon(packageName)
            }
        } catch (error: Exception) {
            null
        } ?: return null
        val size = 96
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        val output = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
        bitmap.recycle()
        return output.toByteArray()
    }

    /// Basic device facts for device_info. Network here is the transport
    /// kind only (Wi-Fi / mobile / none); the Wi-Fi name needs location
    /// permission and is never read.
    fun deviceInfo(context: Context): Map<String, Any?> {
        val battery = DeviceTools.batteryLevel(context)
        val activityManager = context.getSystemService(ActivityManager::class.java)
        val memory = ActivityManager.MemoryInfo()
        activityManager?.getMemoryInfo(memory)
        val dataStat = StatFs(Environment.getDataDirectory().path)
        return mapOf(
            "model" to (Build.MODEL ?: "this device"),
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "androidVersion" to (Build.VERSION.RELEASE ?: ""),
            "sdkInt" to Build.VERSION.SDK_INT,
            "batteryPercent" to (battery?.get("percent") ?: -1),
            "isCharging" to (battery?.get("charging") ?: false),
            "totalStorageBytes" to dataStat.totalBytes,
            "freeStorageBytes" to dataStat.availableBytes,
            "totalRamBytes" to if (activityManager == null) 0L else memory.totalMem,
            "availableRamBytes" to if (activityManager == null) 0L else memory.availMem,
            "networkType" to networkType(context),
        )
    }

    /// Adds launchable apps from other visible profiles (work/cloned).
    private fun addProfileApps(
        context: Context,
        packageManager: PackageManager,
        entries: MutableMap<String, Map<String, Any?>>,
    ) {
        val launcherApps = launcherApps(context) ?: return
        val mine = currentSerial(context)
        for (user in launcherApps.profiles) {
            val serial = serialFor(context, user)
            if (serial == mine) continue
            val activities = try {
                launcherApps.getActivityList(null, user)
            } catch (error: Exception) {
                continue
            }
            for (activity in activities) {
                val entry = buildEntry(packageManager, activity.applicationInfo, serial)
                entries.putIfAbsent(key(entry), entry)
            }
        }
    }

    /// Builds one inventory row from an ApplicationInfo.
    private fun buildEntry(
        packageManager: PackageManager,
        appInfo: ApplicationInfo,
        profileSerial: Int,
    ): Map<String, Any?> {
        val label = try {
            packageManager.getApplicationLabel(appInfo).toString()
        } catch (error: Exception) {
            appInfo.packageName
        }
        val packageInfo = try {
            packageManager.getPackageInfo(appInfo.packageName, 0)
        } catch (error: Exception) {
            null
        }
        val isSystem = appInfo.flags and ApplicationInfo.FLAG_SYSTEM != 0 ||
            appInfo.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP != 0
        val enabledSetting = try {
            packageManager.getApplicationEnabledSetting(appInfo.packageName)
        } catch (error: Exception) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        }
        val enabled = appInfo.enabled &&
            enabledSetting != PackageManager.COMPONENT_ENABLED_STATE_DISABLED &&
            enabledSetting != PackageManager.COMPONENT_ENABLED_STATE_DISABLED_USER
        return mapOf(
            KEY_LABEL to label,
            KEY_PACKAGE to appInfo.packageName,
            "versionName" to (packageInfo?.versionName ?: ""),
            "firstInstallTime" to (packageInfo?.firstInstallTime ?: 0L),
            "lastUpdateTime" to (packageInfo?.lastUpdateTime ?: 0L),
            "isSystemApp" to isSystem,
            "category" to appInfo.category,
            "isEnabled" to enabled,
            "sizeBytes" to sizeBytes(appInfo),
            "profileSerial" to profileSerial,
        )
    }

    /// APK file sizes from the public source/split paths, 0 when unreadable.
    private fun sizeBytes(appInfo: ApplicationInfo): Long {
        var total = 0L
        try {
            total += File(appInfo.sourceDir).length()
        } catch (error: Exception) {
            // Missing file simply counts as unknown.
        }
        try {
            for (split in appInfo.splitSourceDirs ?: emptyArray<String>()) {
                total += File(split).length()
            }
        } catch (error: Exception) {
            // Missing splits simply count as unknown.
        }
        return total
    }

    /// Rung 1 probe (Stage 11): AppFunctions needs Android 16 (API 36) and
    /// EXECUTE_APP_FUNCTIONS, a privileged permission only authorized
    /// system assistants receive (official docs: developer.android.com/ai/
    /// appfunctions). A sideloaded app can only call its OWN functions even
    /// there. This probe reports the honest answer for this device without
    /// adding the experimental Jetpack dependency.
    fun probeAppFunctions(context: Context): Map<String, Any?> {
        val sdk = Build.VERSION.SDK_INT
        if (sdk < 36) {
            return mapOf(
                "available" to false,
                "sdkInt" to sdk,
                "androidVersion" to (Build.VERSION.RELEASE ?: ""),
                "reason" to "AppFunctions needs Android 16 or newer; this device is Android ${Build.VERSION.RELEASE ?: "?"} (API $sdk)",
            )
        }
        val managerPresent = try {
            Class.forName("android.app.appfunctions.AppFunctionManager")
            true
        } catch (error: Exception) {
            false
        }
        val permitted = try {
            context.checkSelfPermission("android.permission.EXECUTE_APP_FUNCTIONS") ==
                PackageManager.PERMISSION_GRANTED
        } catch (error: Exception) {
            false
        }
        return mapOf(
            "available" to (managerPresent && permitted),
            "sdkInt" to sdk,
            "androidVersion" to (Build.VERSION.RELEASE ?: ""),
            "reason" to (when {
                !managerPresent ->
                    "AppFunctionManager is not present on this Android 16 build"
                !permitted ->
                    "EXECUTE_APP_FUNCTIONS is not granted to this app (system-assistant only)"
                else -> "AppFunctions obtainable on this device"
            }),
        )
    }

    /// Transport kind of the active network, or "none"/"unknown".
    private fun networkType(context: Context): String {
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
            ?: return "unknown"
        val network = connectivity.activeNetwork ?: return "none"
        val capabilities = connectivity.getNetworkCapabilities(network) ?: return "unknown"
        return when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ->
                "mobile data"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ->
                "Ethernet"
            else -> "unknown"
        }
    }

    private fun launcherApps(context: Context): LauncherApps? {
        return context.getSystemService(LauncherApps::class.java)
    }

    /// Serial number for a profile handle, or -1 when the system hides it.
    fun serialFor(context: Context, user: UserHandle): Int {
        return try {
            context.getSystemService(UserManager::class.java)
                ?.getSerialNumberForUser(user)?.toInt() ?: -1
        } catch (error: Exception) {
            -1
        }
    }

    /// The serial number of the profile this app process runs in.
    fun currentSerial(context: Context): Int = serialFor(context, android.os.Process.myUserHandle())

    /// Finds the profile handle for a serial number, if still present.
    fun userForSerial(context: Context, serial: Int): UserHandle? {
        if (serial < 0) return null
        return try {
            context.getSystemService(UserManager::class.java)
                ?.getUserForSerialNumber(serial.toLong())
        } catch (error: Exception) {
            null
        }
    }

    private fun key(entry: Map<String, Any?>): String {
        return "${entry[KEY_PACKAGE]}#${entry["profileSerial"]}"
    }

    private const val KEY_LABEL = "label"
    private const val KEY_PACKAGE = "packageName"
}
