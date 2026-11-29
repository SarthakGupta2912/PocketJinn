// What is this file for?
// A Quick Settings tile that opens Pocket Jinn and starts listening. A tile tap
// counts as a user action, so Android allows the activity to open.
package com.Sarthak.pocket_jinn

import android.content.Intent
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

class JinnTileService : TileService() {
    /// Shows whether the background listener is running when the tile opens.
    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        tile.state = if (WakeWordService.isRunning) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Talk to Jinn"
        tile.updateTile()
    }

    /// Opens the app with a pending wake so normal listening starts at once.
    override fun onClick() {
        super.onClick()
        WakeBridge.pendingWake = true
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        startActivityAndCollapse(intent)
    }
}
