// What is this file for?
// Rung 2 discovery: for one installed app, list its EXPORTED activities
// with their intent filters, its static shortcuts (the
// android.app.shortcuts meta-data XML), and any "Jinn App Contract"
// actions (the jinn.actions meta-data XML — see
// docs/JINN_APP_CONTRACT.md). Everything is read with documented
// PackageManager APIs only. Nothing here ever starts a component:
// a capability is marked exported only when its target activity really
// is exported, so private components are never attempted.
package com.Sarthak.pocket_jinn

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Resources
import android.net.Uri
import android.content.res.XmlResourceParser
import android.os.Build
import org.xmlpull.v1.XmlPullParser

/// Collects one app's declared capabilities as plain maps for Dart.
object AppCapabilityHelper {
    private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"

    /// Actions worth probing when discovering intent filters. There is no
    /// public API to list a component's filters directly, so filters are
    /// collected from queryIntentActivities results for these actions.
    // Keep this list short: every probe is a PackageManager query over
    // the package, and a cold scan must stay near a second or two.
    // Each probe intent carries the data/category a real filter needs to
    // match at all (implicit resolution checks action + data + type).
    private fun probeIntents(packageName: String): List<Intent> {
        fun base(action: String) = Intent(action).setPackage(packageName)
        return listOf(
            base(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER),
            base(Intent.ACTION_VIEW).setData(Uri.parse("https://example.com")),
            base(Intent.ACTION_VIEW).setData(Uri.parse("geo:0,0?q=paris")),
            base(Intent.ACTION_EDIT).setData(Uri.parse("content://example/item")),
            base(Intent.ACTION_INSERT).setType("vnd.android.cursor.dir/event"),
            base(Intent.ACTION_PICK).setType("*/*"),
            base(Intent.ACTION_GET_CONTENT).setType("*/*"),
            base(Intent.ACTION_DIAL).setData(Uri.parse("tel:123")),
            base(Intent.ACTION_SEND).setType("text/plain"),
            base(Intent.ACTION_SENDTO).setData(Uri.parse("mailto:test@example.com")),
        )
    }

    /// Scans one package. Never throws: failures degrade to empty lists.
    fun scanPackage(context: Context, packageName: String): Map<String, Any?> {
        val packageManager = context.packageManager
        val packageInfo = try {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.GET_ACTIVITIES or PackageManager.GET_META_DATA,
            )
        } catch (error: Exception) {
            null
        }
        val activities = packageInfo?.activities?.toList() ?: emptyList()
        val exportedByClass = HashMap<String, Boolean>()
        for (activity in activities) {
            exportedByClass[activity.name] = isExported(activity, hasFilterGuess(activity))
        }
        val filtersByClass = collectFilters(packageManager, packageName)
        // Below API 31 there is no exported field: an intent filter made
        // a component exported by default, so discovered filters decide.
        if (Build.VERSION.SDK_INT < 31) {
            for (activity in activities) {
                exportedByClass[activity.name] =
                    filtersByClass.containsKey(activity.name)
            }
        }
        val exportedActivities = ArrayList<Map<String, Any?>>()
        for (activity in activities) {
            if (exportedByClass[activity.name] != true) continue
            exportedActivities.add(
                mapOf(
                    "className" to activity.name,
                    "filters" to (filtersByClass[activity.name] ?: emptyList()),
                ),
            )
        }
        return mapOf(
            "packageName" to packageName,
            "versionName" to (packageInfo?.versionName ?: ""),
            "lastUpdateTime" to (packageInfo?.lastUpdateTime ?: 0L),
            "exportedActivities" to exportedActivities,
            "nonExportedCount" to activities.count {
                exportedByClass[it.name] != true
            },
            "shortcuts" to readShortcuts(context, packageManager, packageName, exportedByClass),
            "jinnActions" to readJinnActions(context, packageManager, packageName, exportedByClass),
        )
    }

    /// Exported means the field says so (API 31+), or it has an intent
    /// filter on older versions where that implied exported=true.
    private fun isExported(activity: ActivityInfo, hasFilter: Boolean): Boolean {
        return if (Build.VERSION.SDK_INT >= 31) {
            activity.exported
        } else {
            hasFilter
        }
    }

    private fun hasFilterGuess(activity: ActivityInfo): Boolean {
        // PackageInfo without GET_INTENT_FILTERS carries no filter list;
        // the query pass below discovers real filters. Before that pass,
        // assume activities may have filters so API < 31 does not hide all.
        return true
    }

    /// Discovers intent filters per activity class via resolve queries.
    /// Best effort: on some Android versions ResolveInfo.filter is null
    /// for query results, leaving filters empty while exported activity
    /// names, shortcuts and contract actions still scan correctly
    /// (observed on the Android 12 test tablet for Chrome).
    private fun collectFilters(
        packageManager: PackageManager,
        packageName: String,
    ): Map<String, List<Map<String, Any?>>> {
        val byClass = LinkedHashMap<String, MutableList<Map<String, Any?>>>()
        val seen = HashSet<String>()
        for (intent in probeIntents(packageName)) {
            val resolved = try {
                packageManager.queryIntentActivities(intent, PackageManager.MATCH_ALL)
            } catch (error: Exception) {
                continue
            }
            for (info in resolved) {
                val filter = info.filter ?: continue
                val className = info.activityInfo?.name ?: continue
                val key = "$className|${filter.describe()}"
                if (!seen.add(key)) continue
                byClass.getOrPut(className) { ArrayList() }.add(filterToMap(filter))
            }
        }
        return byClass
    }

    private fun IntentFilter.describe(): String {
        return actionsListOf(this).joinToString(",") + "|" +
            schemesListOf(this).joinToString(",") + "|" +
            typesListOf(this).joinToString(",")
    }

    private fun filterToMap(filter: IntentFilter): Map<String, Any?> {
        val hosts = ArrayList<String>()
        try {
            for (index in 0 until filter.countDataAuthorities()) {
                val authority = filter.getDataAuthority(index)
                val host = authority.host
                if (host != null) {
                    hosts.add(
                        if (authority.port > 0) "$host:${authority.port}" else host,
                    )
                }
            }
        } catch (error: Exception) {
            // Authorities are a nice-to-have; actions/schemes still count.
        }
        return mapOf(
            "actions" to actionsListOf(filter),
            "categories" to categoriesListOf(filter),
            "schemes" to schemesListOf(filter),
            "hosts" to hosts,
            "mimeTypes" to typesListOf(filter),
        )
    }

    // Documented indexed IntentFilter accessors (the Iterator forms are
    // not in the public SDK stubs).
    private fun actionsListOf(filter: IntentFilter): List<String> {
        val values = ArrayList<String>()
        try {
            for (index in 0 until filter.countActions()) {
                filter.getAction(index)?.let { values.add(it) }
            }
        } catch (error: Exception) {
            // Keep whatever was collected before the failure.
        }
        return values
    }

    private fun categoriesListOf(filter: IntentFilter): List<String> {
        val values = ArrayList<String>()
        try {
            for (index in 0 until filter.countCategories()) {
                filter.getCategory(index)?.let { values.add(it) }
            }
        } catch (error: Exception) {
            // Keep whatever was collected before the failure.
        }
        return values
    }

    private fun schemesListOf(filter: IntentFilter): List<String> {
        val values = ArrayList<String>()
        try {
            for (index in 0 until filter.countDataSchemes()) {
                filter.getDataScheme(index)?.let { values.add(it) }
            }
        } catch (error: Exception) {
            // Keep whatever was collected before the failure.
        }
        return values
    }

    private fun typesListOf(filter: IntentFilter): List<String> {
        val values = ArrayList<String>()
        try {
            for (index in 0 until filter.countDataTypes()) {
                filter.getDataType(index)?.let { values.add(it) }
            }
        } catch (error: Exception) {
            // Keep whatever was collected before the failure.
        }
        return values
    }

    /// Reads static shortcuts from the android.app.shortcuts meta-data.
    private fun readShortcuts(
        context: Context,
        packageManager: PackageManager,
        packageName: String,
        exportedByClass: Map<String, Boolean>,
    ): List<Map<String, Any?>> {
        val shortcuts = ArrayList<Map<String, Any?>>()
        try {
            val resources = packageScreenshotResources(packageManager, packageName)
            for (activity in activitiesWithMeta(packageManager, packageName)) {
                val metaData = activity.metaData ?: continue
                val resId = metaData.getInt("android.app.shortcuts", 0)
                if (resId == 0) continue
                val parser = resources.getXml(resId)
                parseShortcuts(parser, resources, packageName, exportedByClass, shortcuts)
                parser.close()
            }
        } catch (error: Exception) {
            // Missing or invalid shortcut XML must never break the scan.
        }
        return shortcuts
    }

    private fun packageScreenshotResources(
        packageManager: PackageManager,
        packageName: String,
    ): Resources {
        return packageManager.getResourcesForApplication(packageName)
    }

    /// All activities of a package that carry any meta-data.
    private fun activitiesWithMeta(
        packageManager: PackageManager,
        packageName: String,
    ): List<ActivityInfo> {
        val info = try {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.GET_ACTIVITIES or PackageManager.GET_META_DATA,
            )
        } catch (error: Exception) {
            return emptyList()
        }
        return info.activities?.filter { it.metaData != null } ?: emptyList()
    }

    private fun parseShortcuts(
        parser: XmlResourceParser,
        resources: Resources,
        packageName: String,
        exportedByClass: Map<String, Boolean>,
        out: MutableList<Map<String, Any?>>,
    ) {
        var event = parser.eventType
        var current: MutableMap<String, Any?>? = null
        var intentAttrs: Map<String, String>? = null
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.START_TAG) {
                when (parser.name) {
                    "shortcut" -> {
                        current = mutableMapOf(
                            "id" to attr(parser, resources, "shortcutId"),
                            "shortLabel" to attr(parser, resources, "shortcutShortLabel"),
                            "longLabel" to attr(parser, resources, "shortcutLongLabel"),
                            "enabled" to (attr(parser, resources, "enabled") != "false"),
                        )
                        intentAttrs = null
                    }

                    "intent" -> {
                        intentAttrs = mapOf(
                            "action" to attr(parser, resources, "action"),
                            "data" to attr(parser, resources, "data"),
                            "targetPackage" to attr(parser, resources, "targetPackage"),
                            "targetClass" to attr(parser, resources, "targetClass"),
                        )
                    }
                }
            } else if (event == XmlPullParser.END_TAG && parser.name == "shortcut") {
                val shortcut = current
                if (shortcut != null) {
                    val intent = intentAttrs ?: emptyMap()
                    val targetPackage = intent["targetPackage"]
                        ?.takeIf { it.isNotBlank() } ?: packageName
                    val targetClass = expandClass(
                        targetPackage,
                        intent["targetClass"] ?: "",
                    )
                    shortcut["intentAction"] = intent["action"] ?: ""
                    shortcut["intentData"] = intent["data"] ?: ""
                    shortcut["targetPackage"] = targetPackage
                    shortcut["targetClass"] = targetClass
                    shortcut["exported"] = if (targetClass.isBlank()) {
                        true
                    } else {
                        isExportedBySuffix(exportedByClass, targetClass)
                    }
                    if ((shortcut["id"] as? String).isNullOrBlank().not()) {
                        out.add(shortcut)
                    }
                }
                current = null
                intentAttrs = null
            }
            event = parser.next()
        }
    }

    private fun isExportedBySuffix(
        exportedByClass: Map<String, Boolean>,
        targetClass: String,
    ): Boolean {
        return exportedByClass.entries.any { (name, exported) ->
            exported && (targetClass.endsWith(name) || name.endsWith(targetClass))
        }
    }

    /// Reads the Jinn App Contract (jinn.actions application meta-data).
    private fun readJinnActions(
        context: Context,
        packageManager: PackageManager,
        packageName: String,
        exportedByClass: Map<String, Boolean>,
    ): List<Map<String, Any?>> {
        val actions = ArrayList<Map<String, Any?>>()
        try {
            val appInfo = packageManager.getApplicationInfo(
                packageName,
                PackageManager.GET_META_DATA,
            )
            val resId = appInfo.metaData?.getInt("jinn.actions", 0) ?: 0
            if (resId == 0) return actions
            val resources = packageManager.getResourcesForApplication(packageName)
            val parser = resources.getXml(resId)
            parseJinnActions(parser, resources, packageName, exportedByClass, actions)
            parser.close()
        } catch (error: Exception) {
            // A broken contract file must never break the scan.
        }
        return actions
    }

    private fun parseJinnActions(
        parser: XmlResourceParser,
        resources: Resources,
        packageName: String,
        exportedByClass: Map<String, Boolean>,
        out: MutableList<Map<String, Any?>>,
    ) {
        var event = parser.eventType
        var current: MutableMap<String, Any?>? = null
        var parameters = ArrayList<Map<String, Any?>>()
        var extras = ArrayList<Map<String, Any?>>()
        var intentMap: MutableMap<String, Any?>? = null
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.START_TAG) {
                when (parser.name) {
                    "action" -> {
                        current = mutableMapOf(
                            "id" to attr(parser, resources, "id"),
                            "title" to attr(parser, resources, "title"),
                            "description" to attr(parser, resources, "description"),
                            "descriptionHi" to attr(parser, resources, "descriptionHi"),
                            "risky" to (attr(parser, resources, "risky") == "true"),
                        )
                        parameters = ArrayList()
                        extras = ArrayList()
                        intentMap = null
                    }

                    "parameter" -> {
                        parameters.add(
                            mapOf(
                                "name" to attr(parser, resources, "name"),
                                "type" to attr(parser, resources, "type")
                                    .ifBlank { "string" },
                                "required" to (attr(parser, resources, "required") != "false"),
                                "description" to attr(parser, resources, "description"),
                            ),
                        )
                    }

                    "intent" -> {
                        intentMap = mutableMapOf(
                            "action" to attr(parser, resources, "action"),
                            "data" to attr(parser, resources, "data"),
                            "targetPackage" to attr(parser, resources, "targetPackage")
                                .ifBlank { packageName },
                            "targetClass" to expandClass(
                                attr(parser, resources, "targetPackage")
                                    .ifBlank { packageName },
                                attr(parser, resources, "targetClass"),
                            ),
                            "type" to attr(parser, resources, "type"),
                        )
                    }

                    "extra" -> {
                        extras.add(
                            mapOf(
                                "name" to attr(parser, resources, "name"),
                                "from" to attr(parser, resources, "from"),
                                "type" to attr(parser, resources, "type")
                                    .ifBlank { "string" },
                                "value" to attr(parser, resources, "value"),
                            ),
                        )
                    }
                }
            } else if (event == XmlPullParser.END_TAG && parser.name == "action") {
                val action = current
                if (action != null) {
                    val intent = intentMap ?: mutableMapOf<String, Any?>()
                    intent["extras"] = extras
                    action["parameters"] = parameters
                    action["intent"] = intent
                    val targetClass = intent["targetClass"] as? String ?: ""
                    action["exported"] = if (targetClass.isBlank()) {
                        true
                    } else {
                        isExportedBySuffix(exportedByClass, targetClass)
                    }
                    if ((action["id"] as? String).isNullOrBlank().not()) {
                        out.add(action)
                    }
                }
                current = null
            }
            event = parser.next()
        }
    }

    /// Reads one android-namespaced XML attribute, resolving @string refs.
    private fun attr(
        parser: XmlResourceParser,
        resources: Resources,
        name: String,
    ): String {
        val raw = parser.getAttributeValue(ANDROID_NS, name)
            ?: parser.getAttributeValue(null, name)
            ?: return ""
        if (!raw.startsWith("@")) return raw
        // Resource references here are decimal ids (@2132020383), though
        // hex (@0x7f...) forms exist too — try decimal first.
        val idText = raw.substring(1)
        val id = idText.toIntOrNull(10) ?: idText.toIntOrNull(16) ?: return raw
        return try {
            resources.getString(id)
        } catch (error: Exception) {
            raw
        }
    }

    /// Expands a relative class (".MainActivity") against its package.
    private fun expandClass(packageName: String, className: String): String {
        val trimmed = className.trim()
        return if (trimmed.startsWith(".")) packageName + trimmed else trimmed
    }
}
