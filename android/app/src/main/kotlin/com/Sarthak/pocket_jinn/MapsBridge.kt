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

import android.content.Context
import android.content.Intent
import android.net.Uri

/// Opens map intents with three fallbacks, so a device without Google Maps
/// still gets directions from another map app or from the browser.
object MapsBridge {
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
        if (launch(context, navIntent)) return "Opening directions to $target."

        val geoIntent = Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=$encoded"))
        if (launch(context, geoIntent)) return "Showing $target on the map."

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/dir/?api=1&destination=$encoded"),
        )
        if (launch(context, webIntent)) return "Opening directions in the browser."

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
        if (launch(context, geoIntent)) return "Searching for $text on the map."

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/search/?api=1&query=$encoded"),
        )
        if (launch(context, webIntent)) return "Searching for $text in the browser."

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
        if (launch(context, geoIntent)) return "Showing $text on the map."

        val webIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://www.google.com/maps/search/?api=1&query=$encoded"),
        )
        if (launch(context, webIntent)) return "Showing $text in the browser."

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

    /// Starts [intent] only when an app can handle it. The new-task flag lets
    /// this work from the background wake service as well as the activity.
    private fun launch(context: Context, intent: Intent): Boolean {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (context.packageManager.resolveActivity(intent, 0) == null) {
            return false
        }
        context.startActivity(intent)
        return true
    }
}
