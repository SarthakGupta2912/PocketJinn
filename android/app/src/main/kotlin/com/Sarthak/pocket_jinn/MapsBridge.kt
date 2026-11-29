// What is this file for?
// Hands map and location-share requests to whatever Android app can handle
// them. It uses the application context, so a background service can call it.
//
// Paste these exact cases into MainActivity.handleMethodCall, just before its
// `else -> result.notImplemented()` line. Dart already sends `latin` only for
// non-Latin place names, so Kotlin uses it when present and keeps the spoken
// text otherwise:
//
//   "navigateTo" -> {
//       val destination = call.argument<String>("latin")?.takeIf { it.isNotBlank() }
//           ?: call.argument<String>("destination").orEmpty()
//       val mode = call.argument<String>("mode") ?: "d"
//       try {
//           result.success(MapsBridge.navigate(this, destination, mode))
//       } catch (error: Exception) {
//           result.error("MAP_FAILED", error.message ?: "Directions could not open.", null)
//       }
//   }
//
//   "searchNearby" -> {
//       val query = call.argument<String>("latin")?.takeIf { it.isNotBlank() }
//           ?: call.argument<String>("query").orEmpty()
//       try {
//           result.success(MapsBridge.search(this, query))
//       } catch (error: Exception) {
//           result.error("MAP_FAILED", error.message ?: "Search could not open.", null)
//       }
//   }
//
//   "showOnMap" -> {
//       val place = call.argument<String>("latin")?.takeIf { it.isNotBlank() }
//           ?: call.argument<String>("place").orEmpty()
//       try {
//           result.success(MapsBridge.show(this, place))
//       } catch (error: Exception) {
//           result.error("MAP_FAILED", error.message ?: "The map could not open.", null)
//       }
//   }
//
//   "shareLocation" -> {
//       try {
//           result.success(MapsBridge.share(this))
//       } catch (error: Exception) {
//           result.error("SHARE_FAILED", error.message ?: "Location could not be shared.", null)
//       }
//   }
package com.Sarthak.pocket_jinn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri

/// Opens map intents with three fallbacks, so a device without Google Maps
/// still gets directions from another map app or from the browser.
object MapsBridge {
    private const val CHANNEL_ID = "pocket_jinn_maps"
    private const val NOTIFICATION_ID = 4110

    /// Short Android travel modes. Anything else falls back to driving.
    private val modes = setOf("d", "w", "r", "b")

    /// Opens directions to [destination] using [mode] (d, w, r or b).
    /// Returns a short message only after an app actually accepts the intent.
    fun navigate(context: Context, destination: String, mode: String): String {
        val target = destination.trim()
        if (target.isEmpty()) {
            throw IllegalArgumentException("Say the destination first.")
        }
        val safeMode = if (modes.contains(mode)) mode else "d"
        val encoded = Uri.encode(target)

        val navIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("google.navigation:q=$encoded&mode=$safeMode"),
        )
        if (canHandle(context, navIntent)) {
            return openOrNotify(
                context,
                navIntent,
                "Opening directions to $target.",
                "Directions to $target are ready.",
            )
        }

        val geoIntent = Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=$encoded"))
        if (canHandle(context, geoIntent)) {
            return openOrNotify(
                context,
                geoIntent,
                "Showing $target on the map.",
                "A map for $target is ready.",
            )
        }

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/dir/?api=1&destination=$encoded"),
        )
        if (canHandle(context, webIntent)) {
            return openOrNotify(
                context,
                webIntent,
                "Opening directions in the browser.",
                "Browser directions to $target are ready.",
            )
        }

        throw IllegalStateException("No app can show directions.")
    }

    /// Searches for [query] near the current place.
    fun search(context: Context, query: String): String {
        val text = query.trim()
        if (text.isEmpty()) {
            throw IllegalArgumentException("Say what to search for first.")
        }
        val encoded = Uri.encode(text)

        val geoIntent = Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=$encoded"))
        if (canHandle(context, geoIntent)) {
            return openOrNotify(
                context,
                geoIntent,
                "Searching for $text on the map.",
                "Map search for $text is ready.",
            )
        }

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/search/?api=1&query=$encoded"),
        )
        if (canHandle(context, webIntent)) {
            return openOrNotify(
                context,
                webIntent,
                "Searching for $text in the browser.",
                "Browser search for $text is ready.",
            )
        }

        throw IllegalStateException("No app can search the map.")
    }

    /// Shows one [place] on a map without starting navigation.
    fun show(context: Context, place: String): String {
        val text = place.trim()
        if (text.isEmpty()) {
            throw IllegalArgumentException("Say the place to show first.")
        }
        val encoded = Uri.encode(text)

        val geoIntent = Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=$encoded"))
        if (canHandle(context, geoIntent)) {
            return openOrNotify(
                context,
                geoIntent,
                "Showing $text on the map.",
                "A map for $text is ready.",
            )
        }

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/search/?api=1&query=$encoded"),
        )
        if (canHandle(context, webIntent)) {
            return openOrNotify(
                context,
                webIntent,
                "Showing $text in the browser.",
                "Browser map for $text is ready.",
            )
        }

        throw IllegalStateException("No app can show the place.")
    }

    /// Opens the Android share sheet with a geo: link as the shared text.
    /// It never claims the location was sent, only that the sheet was opened.
    fun share(context: Context): String {
        val geoUri = "geo:0,0?q=" + Uri.encode("My location")
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, "My location")
            putExtra(Intent.EXTRA_TEXT, geoUri)
        }
        val chooser = Intent.createChooser(sendIntent, "Share location")
        if (!launch(context, chooser)) {
            throw IllegalStateException("No app can share location.")
        }
        return "Share sheet opened. Choose an app to send your location."
    }

    /// Starts [intent] only when an app can handle it (used for share sheets).
    private fun launch(context: Context, intent: Intent): Boolean {
        if (!canHandle(context, intent)) return false
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        return true
    }

    /// True when at least one installed app can open this intent.
    private fun canHandle(context: Context, intent: Intent): Boolean {
        return context.packageManager.resolveActivity(intent, 0) != null
    }

    /// Launches now when on screen; otherwise posts a tap-to-open notification.
    /// Android 12 blocks a background app from opening another app's activity.
    ///
    /// The optional channel, title and id let the app tool reuse the same
    /// background-safe handoff without sharing the map notification.
    fun openOrNotify(
        context: Context,
        intent: Intent,
        onScreenMessage: String,
        backgroundMessage: String,
        channelId: String = CHANNEL_ID,
        channelName: String = "Map links",
        channelDescription: String = "Opens the map you asked for.",
        notificationTitle: String = "Tap to open the map",
        notificationId: Int = NOTIFICATION_ID,
        notificationIcon: Int = android.R.drawable.ic_menu_mylocation,
        tapMessage: String = "Tap the map notification to open it.",
    ): String {
        if (context.packageManager.resolveActivity(intent, 0) == null) {
            throw IllegalStateException("No app can open this link.")
        }
        if (WakeBridge.isVisible) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            return onScreenMessage
        }
        val manager = context.getSystemService(NotificationManager::class.java)
            ?: throw IllegalStateException("Notifications are unavailable.")
        val channel = NotificationChannel(
            channelId,
            channelName,
            NotificationManager.IMPORTANCE_HIGH,
        )
        channel.description = channelDescription
        manager.createNotificationChannel(channel)
        val tap = PendingIntent.getActivity(
            context,
            notificationId,
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(context, channelId)
            .setSmallIcon(notificationIcon)
            .setContentTitle(notificationTitle)
            .setContentText(backgroundMessage)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        manager.notify(notificationId, notification)
        return tapMessage
    }
}
