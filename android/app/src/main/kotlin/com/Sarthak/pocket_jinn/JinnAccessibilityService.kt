// What is this file for?
// Rung 4/5 foundation: Pocket Jinn's accessibility service. It can
// observe the current screen as a compact node list and perform simple
// actions (tap, type, scroll, back…) for the agent loop, and it can
// record the user's own taps/typing in teach mode. It is heavily
// guarded: password fields are never read or recorded, banking/payment
// and credential screens are refused, and a big STOP overlay is always
// available while the agent works. The user enables this service in
// Android Settings themselves — the app never enables it for them.
package com.Sarthak.pocket_jinn

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/// The screen-control accessibility service.
class JinnAccessibilityService : AccessibilityService() {
    companion object {
        /// The running instance, or null when Android has not connected it.
        @Volatile
        var instance: JinnAccessibilityService? = null

        /// Set by the overlay STOP button or the "stop" voice/debug path.
        @Volatile
        var stopRequested: Boolean = false

        /// Packages the agent must never touch. Keep in sync with the
        /// Dart deny list in agent_safety.dart.
        val blockedPackages = setOf(
            "com.google.android.apps.nbu.paisa.user",
            "com.phonepe.app",
            "net.one97.paytm",
            "in.npci.bhim",
            "com.google.android.apps.walletnfcrel",
            "com.keepassdroid",
            "com.x8bit.bitwarden",
            "com.onepassword.android",
            "com.google.android.apps.authenticator2",
            "com.azure.authenticator",
            "org.thoughtcrime.securesms",
        )

        /// Words that mean a payment, PIN or password screen: seeing one
        /// stops the agent immediately.
        val blockedKeywords = listOf(
            "enter pin", "enter otp", "password", "pay now", "buy now",
            "purchase", "upi pin", "cvv",
        )
    }

    private var lastNodes: List<AccessibilityNodeInfo> = emptyList()
    private var overlayView: android.view.View? = null
    private var teachPillView: android.view.View? = null

    /// Last window that Android told us about. The accessibility root
    /// node's own class is usually a layout, so this is the only reliable
    /// way to know which Settings page is showing (for the security
    /// screen safety rule).
    @Volatile
    private var lastWindowPackage = ""

    @Volatile
    private var lastWindowClass = ""

    // ---- Teach-mode recording state -------------------------------------
    @Volatile
    private var teachRecording = false
    private val teachEvents = ArrayList<Map<String, Any?>>()

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onDestroy() {
        // If Android turns screen control off while we are recording, tell
        // Dart so the teach flow ends with a message instead of waiting.
        val wasRecording = teachRecording
        stopTeachRecording()
        hideOverlays()
        recycleLastNodes()
        if (instance === this) instance = null
        if (wasRecording) AccessibilityBridge.notifyTeachCancel()
        super.onDestroy()
    }

    override fun onInterrupt() {
        // Android interrupted the service; the Dart loop sees no progress
        // and fails honestly instead of guessing.
        stopRequested = true
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            lastWindowPackage = event.packageName?.toString() ?: ""
            lastWindowClass = event.className?.toString() ?: ""
        }
        if (!teachRecording) return
        val packageName = event.packageName?.toString() ?: ""
        if (isBlockedPackage(packageName)) {
            stopTeachRecording()
            AccessibilityBridge.notifyTeachBlocked(packageName)
            return
        }
        val source = event.source
        if (source == null) {
            // Some clicks arrive without a source node. Keep the tap if
            // the event itself carries a label; typing without a source
            // is skipped because it could be sensitive.
            if (event.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED) {
                val description = event.contentDescription?.toString().orEmpty()
                val text = event.text?.joinToString(" ").orEmpty()
                if (description.isNotBlank() || text.isNotBlank()) {
                    teachEvents.add(
                        mapOf(
                            "action" to "tap",
                            "packageName" to packageName,
                            "viewId" to "",
                            "text" to short(text),
                            "description" to short(description),
                            "className" to shortClass(event.className?.toString() ?: ""),
                            "isPassword" to false,
                            "parentPath" to emptyList<Int>(),
                            "centerX" to 0,
                            "centerY" to 0,
                        ),
                    )
                }
            }
            return
        }
        try {
            when (event.eventType) {
                AccessibilityEvent.TYPE_VIEW_CLICKED -> {
                    if (!source.isPassword) {
                        teachEvents.add(
                            locatorStep("tap", source, packageName),
                        )
                    }
                }

                AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED -> {
                    if (!source.isPassword) {
                        val text = event.text?.firstOrNull()?.toString() ?: ""
                        val step = locatorStep("type", source, packageName)
                            .toMutableMap()
                        step["text"] = text
                        teachEvents.add(step)
                    }
                }

                AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                    teachEvents.add(
                        mapOf(
                            "action" to "window",
                            "packageName" to packageName,
                            "activity" to (source.className?.toString() ?: ""),
                        ),
                    )
                }

                AccessibilityEvent.TYPE_VIEW_SCROLLED -> {
                    // Scrolls are part of the flow in long lists (Settings):
                    // without recording them, replay cannot reach items
                    // that were below the fold while teaching.
                    teachEvents.add(
                        mapOf(
                            "action" to "scroll",
                            "direction" to "down",
                            "packageName" to packageName,
                        ),
                    )
                }
            }
        } catch (error: Exception) {
            // Recording must never crash the system service.
        } finally {
            source.recycle()
        }
    }

    /// Builds one teach step from a live node (locator, never coordinates
    /// alone — centre bounds are stored only as a last-resort fallback).
    ///
    /// Clicked nodes are often bare containers: the visible label lives
    /// on a child text node, or the meaningful id/text is on a clickable
    /// ancestor. So the locator is enriched from ancestors first, then
    /// from descendants, and gains the parent-child index path — that is
    /// what makes replay find the same row again instead of failing on
    /// an anonymous container.
    private fun locatorStep(
        action: String,
        node: AccessibilityNodeInfo,
        packageName: String,
    ): Map<String, Any?> {
        val bounds = Rect()
        node.getBoundsInScreen(bounds)
        val obtained = ArrayList<AccessibilityNodeInfo>()
        var effective: AccessibilityNodeInfo = node
        var text = node.text?.toString().orEmpty()
        var description = node.contentDescription?.toString().orEmpty()
        var viewId = node.viewIdResourceName ?: ""
        try {
            var ancestor = node.parent
            var depth = 0
            while (ancestor != null && depth < 5) {
                obtained.add(ancestor)
                if (text.isBlank()) text = ancestor.text?.toString().orEmpty()
                if (description.isBlank()) {
                    description = ancestor.contentDescription?.toString().orEmpty()
                }
                if (viewId.isBlank()) viewId = ancestor.viewIdResourceName ?: ""
                if (text.isNotBlank() || description.isNotBlank()) {
                    effective = ancestor
                    break
                }
                depth++
                ancestor = ancestor.parent
            }
            if (text.isBlank() && description.isBlank()) {
                val found = findLabelInDescendants(node, depthLeft = 3, obtained)
                if (found != null) {
                    text = found.first
                    description = found.second
                }
            }
            val path = parentPathOf(node, obtained)
            return mapOf(
                "action" to action,
                "packageName" to packageName,
                "viewId" to viewId,
                "text" to short(text),
                "description" to short(description),
                "className" to shortClass(effective.className?.toString() ?: ""),
                "isPassword" to node.isPassword,
                "parentPath" to path,
                "centerX" to bounds.centerX(),
                "centerY" to bounds.centerY(),
            )
        } finally {
            for (copy in obtained) {
                try {
                    copy.recycle()
                } catch (error: Exception) {
                    // Already recycled; harmless.
                }
            }
        }
    }

    /// First text/description found below [node], BFS to [depthLeft] levels.
    private fun findLabelInDescendants(
        node: AccessibilityNodeInfo,
        depthLeft: Int,
        obtained: MutableList<AccessibilityNodeInfo>,
    ): Pair<String, String>? {
        if (depthLeft <= 0) return null
        for (index in 0 until node.childCount) {
            val child = node.getChild(index) ?: continue
            obtained.add(child)
            val text = child.text?.toString().orEmpty()
            val description = child.contentDescription?.toString().orEmpty()
            if (text.isNotBlank() || description.isNotBlank()) {
                return text to description
            }
            val deeper = findLabelInDescendants(child, depthLeft - 1, obtained)
            if (deeper != null) return deeper
        }
        return null
    }

    /// Child-index path from the window root down to [node].
    private fun parentPathOf(
        node: AccessibilityNodeInfo,
        obtained: MutableList<AccessibilityNodeInfo>,
    ): List<Int> {
        val reversed = ArrayList<Int>()
        var child: AccessibilityNodeInfo = node
        var guard = 0
        while (guard < 12) {
            guard++
            val parent = child.parent ?: break
            obtained.add(parent)
            var foundIndex = -1
            val childBounds = Rect()
            child.getBoundsInScreen(childBounds)
            for (index in 0 until parent.childCount) {
                val candidate = parent.getChild(index) ?: continue
                obtained.add(candidate)
                val candidateBounds = Rect()
                candidate.getBoundsInScreen(candidateBounds)
                val sameClass = (candidate.className?.toString() ?: "") ==
                    (child.className?.toString() ?: "")
                if (sameClass && candidateBounds == childBounds) {
                    foundIndex = index
                    break
                }
            }
            if (foundIndex < 0) break
            reversed.add(foundIndex)
            child = parent
        }
        return reversed.reversed()
    }

    // ---- Observation ----------------------------------------------------

    /// Compact snapshot of the current screen for Dart. Node ids are the
    /// indexes into the returned list (and into [lastNodes]).
    fun observe(): Map<String, Any?> {
        recycleLastNodes()
        val root = rootInActiveWindow
            ?: return mapOf(
                "packageName" to "",
                "activity" to "",
                "nodes" to emptyList<Any>(),
                "blocked" to true,
                "blockReason" to "No active window could be read.",
            )
        val collected = ArrayList<RawNode>()
        collect(root, emptyList(), collected)
        val screenWidth = resources.displayMetrics.widthPixels.toFloat()
        val screenHeight = resources.displayMetrics.heightPixels.toFloat()
        val centreX = screenWidth / 2f
        val centreY = screenHeight / 2f
        val kept = collected
            .sortedWith(
                compareByDescending<RawNode> { it.priority }
                    .thenBy {
                        abs(it.bounds.exactCenterX() - centreX) +
                            abs(it.bounds.exactCenterY() - centreY)
                    },
            )
            .take(90)
            .sortedWith(compareBy({ it.bounds.top }, { it.bounds.left }))
        lastNodes = kept.map { it.node }
        val nodes = kept.mapIndexed { index, raw ->
            nodeToMap(index, raw.node, raw.path)
        }
        // The root is owned by collect(): it either went into lastNodes
        // (kept) or was already recycled there. Recycling it again here
        // threw "Already in the pool!" and broke every observation on
        // screens whose root node is not itself interesting.
        var rootPackage = root.packageName?.toString() ?: ""
        // Some split-pane windows report no package on the root but do on
        // the nodes inside, so fall back to the first child that has one.
        if (rootPackage.isEmpty()) {
            for (raw in kept) {
                val candidate = raw.node.packageName?.toString() ?: ""
                if (candidate.isNotEmpty()) {
                    rootPackage = candidate
                    break
                }
            }
        }
        // Root nodes are layouts, not activities. Use the last window
        // Android reported when it belongs to the same package, so the
        // safety rules can tell Settings' home from its security pages.
        val activity = if (rootPackage.isNotEmpty() &&
            rootPackage == lastWindowPackage &&
            lastWindowClass.isNotEmpty()
        ) {
            lastWindowClass
        } else {
            root.className?.toString() ?: ""
        }
        return mapOf<String, Any?>(
            "packageName" to rootPackage,
            "activity" to activity,
            "nodes" to nodes,
            "moreCount" to maxOf(0, collected.size - kept.size),
            "blocked" to isBlockedPackage(rootPackage),
            "blockReason" to blockedReason(rootPackage, kept),
        )
    }

    private data class RawNode(
        val node: AccessibilityNodeInfo,
        val path: List<Int>,
        val bounds: Rect,
        val priority: Int,
    )

    private fun collect(
        node: AccessibilityNodeInfo,
        path: List<Int>,
        out: MutableList<RawNode>,
    ) {
        val kept = node.isVisibleToUser && interesting(node)
        if (kept) {
            val bounds = Rect()
            node.getBoundsInScreen(bounds)
            out.add(RawNode(node, path, bounds, priorityOf(node)))
        }
        for (index in 0 until node.childCount) {
            val child = node.getChild(index) ?: continue
            collect(child, path + index, out)
        }
        // Kept nodes stay alive in lastNodes until the next observation;
        // every other obtained copy is returned to the pool right away.
        if (!kept) {
            try {
                node.recycle()
            } catch (error: Exception) {
                // Already recycled; harmless.
            }
        }
    }

    private fun interesting(node: AccessibilityNodeInfo): Boolean {
        if (!node.isImportantForAccessibility) {
            return false
        }
        return node.isClickable || node.isLongClickable || node.isEditable ||
            node.isScrollable || node.isCheckable ||
            !node.text.isNullOrBlank() || !node.contentDescription.isNullOrBlank()
    }

    private fun priorityOf(node: AccessibilityNodeInfo): Int {
        var score = 0
        if (node.isClickable) score += 3
        if (node.isEditable) score += 3
        if (node.isLongClickable) score += 2
        if (node.isScrollable) score += 2
        if (node.isCheckable) score += 1
        if (!node.text.isNullOrBlank()) score += 1
        if (!node.contentDescription.isNullOrBlank()) score += 1
        return score
    }

    private fun nodeToMap(
        id: Int,
        node: AccessibilityNodeInfo,
        path: List<Int>,
    ): Map<String, Any?> {
        val bounds = Rect()
        node.getBoundsInScreen(bounds)
        return mapOf(
            "id" to id,
            "role" to shortClass(node.className?.toString() ?: ""),
            "className" to (node.className?.toString() ?: ""),
            "text" to if (node.isPassword) "[password field]" else short(node.text?.toString() ?: ""),
            "description" to short(node.contentDescription?.toString() ?: ""),
            "viewId" to viewIdSuffix(node.viewIdResourceName ?: ""),
            "viewIdFull" to (node.viewIdResourceName ?: ""),
            "checked" to node.isChecked,
            "enabled" to node.isEnabled,
            "focused" to node.isFocused,
            "selected" to node.isSelected,
            "editable" to node.isEditable,
            "scrollable" to node.isScrollable,
            "clickable" to node.isClickable,
            "longClickable" to node.isLongClickable,
            "checkable" to node.isCheckable,
            "password" to node.isPassword,
            "parentPath" to path,
            "centerX" to bounds.centerX(),
            "centerY" to bounds.centerY(),
        )
    }

    private fun recycleLastNodes() {
        for (node in lastNodes) {
            try {
                node.recycle()
            } catch (error: Exception) {
                // Already recycled by Android; harmless.
            }
        }
        lastNodes = emptyList()
    }

    // ---- Blocking --------------------------------------------------------

    fun isBlockedPackage(packageName: String): Boolean {
        return blockedPackages.contains(packageName)
    }

    private fun blockedReason(packageName: String, kept: List<RawNode>): String {
        if (isBlockedPackage(packageName)) {
            return "This looks like a banking, payment or credential app, so I will not touch it."
        }
        for (raw in kept) {
            val haystack = (
                (raw.node.text?.toString() ?: "") + " " +
                    (raw.node.contentDescription?.toString() ?: "")
                ).lowercase()
            for (keyword in blockedKeywords) {
                if (keyword == "password" && raw.node.isPassword) continue
                if (haystack.contains(keyword)) {
                    return "This screen mentions a password, PIN or payment, so I stopped."
                }
            }
            if (raw.node.isPassword) {
                return "This screen has a password field, so I stopped."
            }
        }
        return ""
    }

    // ---- Actions ----------------------------------------------------------

    /// Performs one agent action by node id from the last observation.
    fun act(request: Map<*, *>): Map<String, Any?> {
        val action = request["action"]?.toString() ?: ""
        return try {
            when (action) {
                "tap" -> tapNode(nodeFor(request), longPress = false)
                "long_press" -> tapNode(nodeFor(request), longPress = true)
                "type" -> typeInto(nodeFor(request), request["text"]?.toString() ?: "")
                "scroll" -> scrollBy(request["direction"]?.toString() ?: "down")
                "swipe_up" -> swipe(vertical = true, up = true)
                "swipe_down" -> swipe(vertical = true, up = false)
                "back" -> performed(performGlobalAction(GLOBAL_ACTION_BACK))
                "home" -> performed(performGlobalAction(GLOBAL_ACTION_HOME))
                "recents" -> performed(performGlobalAction(GLOBAL_ACTION_RECENTS))
                else -> failure("Unknown action: $action")
            }
        } catch (error: Exception) {
            failure(error.message ?: "Action failed")
        }
    }

    private fun nodeFor(request: Map<*, *>): AccessibilityNodeInfo {
        val id = (request["nodeId"] as? Number)?.toInt() ?: -1
        val node = lastNodes.getOrNull(id)
            ?: throw IllegalArgumentException("That screen item is gone. Please look again.")
        return node
    }

    private fun tapNode(node: AccessibilityNodeInfo, longPress: Boolean): Map<String, Any?> {
        if (node.isPassword) {
            return failure("I will not touch password fields.")
        }
        val acted = if (longPress) {
            node.performAction(AccessibilityNodeInfo.ACTION_LONG_CLICK)
        } else {
            node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
        if (acted) return performed(true)
        // Gesture fallback only when the node itself cannot be clicked.
        val bounds = Rect()
        node.getBoundsInScreen(bounds)
        return performed(
            dispatchTap(
                bounds.centerX().toFloat(),
                bounds.centerY().toFloat(),
                if (longPress) 600L else 120L,
            ),
        )
    }

    private fun typeInto(node: AccessibilityNodeInfo, text: String): Map<String, Any?> {
        if (node.isPassword) {
            return failure("I will not type into password fields.")
        }
        val bundle = Bundle().apply {
            putCharSequence(
                AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                text,
            )
        }
        if (node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, bundle)) {
            return performed(true)
        }
        // Fallback: paste via clipboard.
        return try {
            node.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
            val clipboard = getSystemService(ClipboardManager::class.java)
            clipboard?.setPrimaryClip(ClipData.newPlainText("jinn", text))
            performed(
                node.performAction(AccessibilityNodeInfo.ACTION_PASTE),
            )
        } catch (error: Exception) {
            failure("Typing did not work on that field.")
        }
    }

    private fun scrollBy(direction: String): Map<String, Any?> {
        // Scroll the first scrollable node in the last observation.
        for (node in lastNodes) {
            if (!node.isScrollable) continue
            val scrollAction = when (direction) {
                "up" -> AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
                "left" -> AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
                "right" -> AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
                else -> AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
            }
            if (node.performAction(scrollAction)) return performed(true)
        }
        return swipe(vertical = direction != "left" && direction != "right",
            up = direction == "up" || direction == "left")
    }

    private fun swipe(vertical: Boolean, up: Boolean): Map<String, Any?> {
        val metrics = resources.displayMetrics
        val cx = metrics.widthPixels / 2f
        val cy = metrics.heightPixels / 2f
        val span = metrics.heightPixels / 3f
        val fromY = if (up) cy + span / 2 else cy - span / 2
        val toY = if (up) cy - span / 2 else cy + span / 2
        return performed(
            if (vertical) dispatchSwipe(cx, fromY, cx, toY) else {
                val fromX = if (up) cx + span / 2 else cx - span / 2
                val toX = if (up) cx - span / 2 else cx + span / 2
                dispatchSwipe(fromX, cy, toX, cy)
            },
        )
    }

    private fun dispatchTap(x: Float, y: Float, durationMs: Long): Boolean {
        return dispatchSwipe(x, y, x, y, durationMs)
    }

    private fun dispatchSwipe(
        fromX: Float,
        fromY: Float,
        toX: Float,
        toY: Float,
        durationMs: Long = 300L,
    ): Boolean {
        if (Build.VERSION.SDK_INT < 24) return false
        val path = Path().apply {
            moveTo(fromX, fromY)
            lineTo(toX, toY)
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, durationMs))
            .build()
        return dispatchGesture(gesture, null, null)
    }

    private fun performed(ok: Boolean): Map<String, Any?> {
        return mapOf("ok" to ok, "message" to if (ok) "Done." else "That did not work.")
    }

    private fun failure(reason: String): Map<String, Any?> {
        return mapOf("ok" to false, "message" to reason)
    }

    // ---- Overlays ---------------------------------------------------------

    /// Shows the agent STOP overlay (also the visible control indicator).
    fun showAgentOverlay(text: String) {
        hideAgentOverlay()
        stopRequested = false
        val button = Button(this).apply {
            this.text = text
            contentDescription = "Stop Jinn controlling the phone"
            setOnClickListener {
                stopRequested = true
                AccessibilityBridge.notifyAgentStop()
            }
        }
        overlayView = addOverlay(button)
    }

    fun hideAgentOverlay() {
        removeOverlay(overlayView)
        overlayView = null
    }

    /// Shows the teach-mode pill with Stop/Cancel buttons.
    fun showTeachPill() {
        hideTeachPill()
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        val label = TextView(this).apply {
            text = "Recording…"
            contentDescription = "Jinn is recording your taps for learning"
            setTextColor(android.graphics.Color.WHITE)
        }
        val stop = Button(this).apply {
            text = "Stop"
            contentDescription = "Stop recording and save the recipe"
            setOnClickListener {
                stopTeachRecording()
                AccessibilityBridge.notifyTeachStop()
            }
        }
        val cancel = Button(this).apply {
            text = "Cancel"
            contentDescription = "Cancel recording"
            setOnClickListener {
                stopTeachRecording()
                teachEvents.clear()
                AccessibilityBridge.notifyTeachCancel()
            }
        }
        row.addView(label)
        row.addView(stop)
        row.addView(cancel)
        teachPillView = addOverlay(row)
    }

    fun hideTeachPill() {
        removeOverlay(teachPillView)
        teachPillView = null
    }

    private fun hideOverlays() {
        hideAgentOverlay()
        hideTeachPill()
    }

    private fun addOverlay(view: android.view.View): android.view.View {
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 24
            y = 120
        }
        (getSystemService(WINDOW_SERVICE) as WindowManager).addView(view, params)
        return view
    }

    private fun removeOverlay(view: android.view.View?) {
        if (view == null) return
        try {
            (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(view)
        } catch (error: Exception) {
            // Already removed.
        }
    }

    // ---- Teach mode --------------------------------------------------------

    fun startTeachRecording() {
        teachEvents.clear()
        teachRecording = true
        showTeachPill()
    }

    fun stopTeachRecording() {
        teachRecording = false
        hideTeachPill()
    }

    fun isTeachRecording(): Boolean = teachRecording

    fun drainTeachEvents(): List<Map<String, Any?>> {
        val copy = ArrayList(teachEvents)
        teachEvents.clear()
        return copy
    }

    // ---- Small helpers ------------------------------------------------------

    private fun short(text: String): String {
        val cleaned = text.replace(Regex("\\s+"), " ").trim()
        return if (cleaned.length <= 60) cleaned else cleaned.substring(0, 60)
    }

    private fun shortClass(className: String): String {
        return className.substringAfterLast('.')
    }

    private fun viewIdSuffix(viewId: String): String {
        return viewId.substringAfterLast('/')
    }
}
