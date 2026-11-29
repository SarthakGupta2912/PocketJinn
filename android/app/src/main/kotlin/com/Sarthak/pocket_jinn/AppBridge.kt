// What is this file for?
// Opens one app from a short allowlist for the open_app tool. It tries the
// installed package first, then a standard Android intent, and reuses the
// background-safe notification handoff from MapsBridge.
package com.Sarthak.pocket_jinn

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.AlarmClock
import android.provider.ContactsContract
import android.provider.MediaStore
import android.provider.Settings

/// Resolves a spoken app name and opens it, or explains why it cannot.
object AppBridge {
    private const val CHANNEL_ID = "pocket_jinn_apps"
    private const val NOTIFICATION_ID = 4111

    /// One app the tool may open: its label, packages to try and a fallback.
    private class Target(
        val label: String,
        val packages: List<String>,
        val fallback: (() -> Intent)? = null,
    )

    /// Aliases the model or the user may say, mapped to one safe target.
    private val targets: List<Pair<Set<String>, Target>> = listOf(
        setOf("maps", "map", "google maps", "gmaps", "navigation", "navigate") to
            Target(
                "Google Maps",
                listOf("com.google.android.apps.maps"),
            ) { Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=")) },
        setOf("youtube", "you tube") to Target(
            "YouTube",
            listOf("com.google.android.youtube"),
        ) { Intent(Intent.ACTION_VIEW, Uri.parse("https://www.youtube.com")) },
        setOf("chrome", "browser", "internet", "google chrome") to Target(
            "Chrome",
            listOf("com.android.chrome"),
        ) { Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com")) },
        setOf("camera") to Target(
            "Camera",
            listOf(
                "com.sec.android.app.camera",
                "com.android.camera2",
                "com.google.android.GoogleCamera",
            ),
        ) { Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA) },
        setOf("clock", "alarm", "alarms", "clock app") to Target(
            "Clock",
            listOf(
                "com.sec.android.app.clockpackage",
                "com.google.android.deskclock",
                "com.android.deskclock",
            ),
        ) { Intent(AlarmClock.ACTION_SHOW_ALARMS) },
        setOf("calculator", "calc") to Target(
            "Calculator",
            listOf(
                "com.sec.android.app.popupcalculator",
                "com.google.android.calculator",
                "com.android.calculator2",
            ),
        ),
        setOf("settings", "setting", "system settings") to Target(
            "Settings",
            listOf("com.android.settings"),
        ) { Intent(Settings.ACTION_SETTINGS) },
        setOf("phone", "dialer", "dial", "calls") to Target(
            "Phone",
            listOf("com.android.phone", "com.samsung.android.dialer"),
        ) { Intent(Intent.ACTION_DIAL) },
        setOf("messages", "messaging", "sms", "texts") to Target(
            "Messages",
            listOf(
                "com.samsung.android.messaging",
                "com.google.android.apps.messaging",
            ),
        ) {
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_MESSAGING)
        },
        setOf("gallery", "photos", "photo gallery") to Target(
            "Gallery",
            listOf(
                "com.sec.android.gallery3d",
                "com.google.android.apps.photos",
            ),
        ) { Intent(Intent.ACTION_VIEW).setType("image/*") },
        setOf("contacts", "contact book") to Target(
            "Contacts",
            listOf(
                "com.samsung.android.app.contacts",
                "com.google.android.contacts",
            ),
        ) {
            Intent(Intent.ACTION_VIEW, ContactsContract.Contacts.CONTENT_URI)
        },
        setOf("calendar", "calender") to Target(
            "Calendar",
            listOf(
                "com.samsung.android.calendar",
                "com.google.android.calendar",
            ),
        ) {
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_CALENDAR)
        },
    )

    /// Opens the app matching [name], or throws a short spoken-style error.
    fun open(context: Context, name: String): String {
        val key = normalise(name)
        if (key.isEmpty()) throw IllegalArgumentException("Say which app to open.")
        val target = targets.firstOrNull { key in it.first }?.second
            ?: throw IllegalArgumentException(
                "I do not know how to open $name. Try Google Maps, YouTube, " +
                    "Chrome, Camera, Clock, Calculator, Settings, Phone, " +
                    "Messages, Gallery, Contacts or Calendar.",
            )
        val intent = launchIntent(context, target)
            ?: throw IllegalStateException("${target.label} is not installed.")
        return MapsBridge.openOrNotify(
            context,
            intent,
            "Opening ${target.label}.",
            "${target.label} is ready.",
            channelId = CHANNEL_ID,
            channelName = "App links",
            channelDescription = "Opens the app you asked for.",
            notificationTitle = "Tap to open ${target.label}",
            notificationId = NOTIFICATION_ID,
            notificationIcon = android.R.drawable.ic_menu_view,
            tapMessage = "Tap the app notification to open ${target.label}.",
        )
    }

    /// Tries each package's launcher, then the standard fallback intent.
    private fun launchIntent(context: Context, target: Target): Intent? {
        for (packageName in target.packages) {
            val launch = context.packageManager.getLaunchIntentForPackage(
                packageName,
            )
            if (launch != null) return launch
        }
        return target.fallback?.invoke()
    }

    /// Folds case, punctuation and filler words into one lookup key.
    private fun normalise(name: String): String {
        return name.trim()
            .lowercase()
            .replace(Regex("[^a-z0-9 ]"), " ")
            .replace(Regex("\\s+"), " ")
            .removePrefix("open ")
            .removePrefix("the ")
            .removeSuffix(" app")
            .trim()
    }
}
