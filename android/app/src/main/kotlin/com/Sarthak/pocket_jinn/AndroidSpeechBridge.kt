// What is this file for?
// Wraps Android's SpeechRecognizer in offline mode and the debug broadcast so
// the Flutter speech engine does not need to know any Android API details.
package com.Sarthak.pocket_jinn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.media.MediaPlayer
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel

/// Runs offline Android speech recognition and reports results to Dart.
class AndroidSpeechBridge(
    private val activity: android.app.Activity,
    private val channel: MethodChannel,
    private val debugChannel: MethodChannel,
) {
    companion object {
        /// Kept at app level so debug audio still works after a swipe-away.
        private var debugReceiver: BroadcastReceiver? = null
    }

    private var recognizer: SpeechRecognizer? = null

    /// True when the device has a speech recognition service.
    fun isAvailable(): Boolean = SpeechRecognizer.isRecognitionAvailable(activity)

    /// Starts listening, preferring offline recognition on the device.
    fun start(languageCode: String) {
        stop()
        recognizer = SpeechRecognizer.createSpeechRecognizer(activity)
        recognizer?.setRecognitionListener(buildListener())
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        intent.putExtra(
            RecognizerIntent.EXTRA_LANGUAGE_MODEL,
            RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
        )
        intent.putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        // Ask Android to end sooner after the user stops talking. Dart also
        // watches the level itself and stops at the chosen pause, so these
        // are a fast fallback for recognizers that honour them.
        intent.putExtra(
            RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
            1000L,
        )
        intent.putExtra(
            RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS,
            700L,
        )
        intent.putExtra(
            RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS,
            400L,
        )
        if (languageCode.isNotBlank()) {
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageCode)
        }
        recognizer?.startListening(intent)
    }

    /// Asks Android to finish the current recording.
    fun stop() {
        recognizer?.stopListening()
    }

    /// Registers the DEBUG_COMMAND broadcast used by adb tests.
    ///
    /// It is app-scoped and debug-only, so a test can still feed audio after
    /// the activity has been swiped away.
    fun registerDebugReceiver() {
        val debuggable =
            (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!debuggable) return
        val context = activity.applicationContext
        debugReceiver?.let { old ->
            try {
                context.unregisterReceiver(old)
            } catch (error: Exception) {
                // The old receiver was already removed with the process.
            }
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val text = intent.getStringExtra("text")
                val audioPath = intent.getStringExtra("audio_path")
                val name = intent.getStringExtra("name")
                val playPath = intent.getStringExtra("play_path")
                val wakePlayPath = intent.getStringExtra("wake_play_path")
                val recordWakePath = intent.getStringExtra("record_wake_path")
                val recordSeconds = intent.getIntExtra("record_seconds", 8)
                val wakePath = intent.getStringExtra("wake_path")
                val toolCall = intent.getStringExtra("tool_call")
                when {
                    !toolCall.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugToolCall",
                            mapOf("call" to toolCall),
                        )
                    !wakePath.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugWakeFile",
                            mapOf("path" to wakePath),
                        )
                    !playPath.isNullOrBlank() -> playTestAudio(playPath)
                    !wakePlayPath.isNullOrBlank() -> playTestAudio(wakePlayPath)
                    !recordWakePath.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugRecordWake",
                            mapOf(
                                "path" to recordWakePath,
                                "seconds" to recordSeconds,
                            ),
                        )
                    !audioPath.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugAudioFile",
                            mapOf("path" to audioPath),
                        )
                    !text.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugCommand",
                            mapOf("text" to text),
                        )
                    !name.isNullOrBlank() ->
                        debugChannel.invokeMethod(
                            "onDebugName",
                            mapOf("name" to name),
                        )
                }
            }
        }
        val filter = IntentFilter("${activity.packageName}.DEBUG_COMMAND")
        ContextCompat.registerReceiver(
            context,
            receiver,
            filter,
            ContextCompat.RECEIVER_EXPORTED,
        )
        debugReceiver = receiver
    }

    /// Plays a pushed WAV through the tablet speaker for mic-path testing.
    private fun playTestAudio(path: String) {
        try {
            val player = MediaPlayer()
            player.setDataSource(path)
            player.prepare()
            player.start()
            Log.d("PocketJinnDebug", "play start")
            player.setOnCompletionListener { it.release() }
        } catch (error: Exception) {
            debugChannel.invokeMethod(
                "onDebugError",
                mapOf("message" to (error.message ?: "Playback failed")),
            )
        }
    }

    /// Releases the recognizer. The app-scoped debug receiver stays alive so
    /// background tests still work after the activity is destroyed.
    fun dispose() {
        stop()
        recognizer?.destroy()
        recognizer = null
    }

    /// Builds the callback that sends recognition events back to Dart.
    private fun buildListener(): RecognitionListener =
        object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}

            override fun onRmsChanged(rmsdB: Float) {
                // Android reports -2 to 10 dB; Dart expects a 0 to 1 level
                // for its fast endpoint detector.
                val level = ((rmsdB + 2f) / 12f).coerceIn(0f, 1f)
                channel.invokeMethod("onSpeechRms", mapOf("level" to level.toDouble()))
            }

            override fun onBufferReceived(buffer: ByteArray?) {}

            override fun onPartialResults(partialResults: Bundle?) {
                val matches = partialResults?.getStringArrayList(
                    SpeechRecognizer.RESULTS_RECOGNITION,
                )
                val text = matches?.firstOrNull().orEmpty()
                if (text.isNotBlank()) {
                    channel.invokeMethod(
                        "onSpeechPartial",
                        mapOf("text" to text),
                    )
                }
            }

            override fun onEvent(eventType: Int, params: Bundle?) {}

            override fun onEndOfSpeech() {
                channel.invokeMethod("onSpeechEnd", null)
            }

            override fun onResults(results: Bundle?) {
                val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                val text = matches?.firstOrNull().orEmpty()
                channel.invokeMethod("onSpeechResult", mapOf("text" to text))
            }

            override fun onError(error: Int) {
                channel.invokeMethod("onSpeechError", mapOf("code" to error))
            }
        }
}
