// What is this file for?
// A very small Android text-to-speech fallback. The offline sherpa-onnx engine
// generates the audio; this bridge only plays WAV files or, when no offline
// model is installed, asks Android's built-in TextToSpeech to speak.
package com.Sarthak.pocket_jinn

import android.content.Context
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/// Handles the small text-to-speech method channel.
object TtsBridge {
    private const val TAG = "JinnTts"
    private var tts: TextToSpeech? = null
    private var player: MediaPlayer? = null

    // 0 = not started, 1 = ready, -1 = failed.
    private var ttsStatus = 0
    private var pending: PendingSpeech? = null

    private data class PendingSpeech(
        val text: String,
        val speed: Float,
        val language: String,
        val result: MethodChannel.Result,
    )

    /// Runs one TTS method call.
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isTtsAvailable" -> result.success(prepare(context))
            "speakTts" -> {
                val text = call.argument<String>("text").orEmpty()
                val speed = (call.argument<Number>("speed")?.toDouble() ?: 1.0).toFloat()
                val language = call.argument<String>("languageCode").orEmpty()
                speak(context, text, speed, language, result)
            }

            "stopTts" -> {
                stop()
                result.success(true)
            }

            "playTtsWav" -> {
                val path = call.argument<String>("path").orEmpty()
                playWav(path, result)
            }

            else -> result.notImplemented()
        }
    }

    /// Creates Android TextToSpeech once. The engine uses the application
    /// context, so it survives an activity being swiped away while the wake
    /// service keeps the Flutter engine alive.
    private fun prepare(context: Context): Boolean {
        if (ttsStatus != 0) return ttsStatus == 1
        ttsStatus = -1 // Guard against a second call before the listener fires.
        val engine = TextToSpeech(context.applicationContext) { status ->
            ttsStatus = if (status == TextToSpeech.SUCCESS) 1 else -1
            Log.i(TAG, "init status=$status ready=${ttsStatus == 1}")
            val queued = pending
            pending = null
            if (queued == null) return@TextToSpeech
            if (ttsStatus == 1) {
                speakNow(queued.text, queued.speed, queued.language, queued.result)
            } else {
                queued.result.success(false)
            }
        }
        tts = engine
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                Log.i(TAG, "utterance started")
            }

            override fun onDone(utteranceId: String?) {
                Log.i(TAG, "utterance done")
            }

            override fun onError(utteranceId: String?) {
                Log.e(TAG, "utterance error")
            }
        })
        return false
    }

    /// Speaks one short sentence with Android's built-in voice.
    private fun speak(
        context: Context,
        text: String,
        speed: Float,
        language: String,
        result: MethodChannel.Result,
    ) {
        if (text.isBlank()) {
            result.success(false)
            return
        }
        prepare(context)
        if (ttsStatus == 0) {
            // The very first reply often arrives before TextToSpeech finishes
            // initialising. Keep it and say it as soon as the engine is ready
            // instead of dropping the only spoken answer.
            pending?.result?.success(false)
            pending = PendingSpeech(text, speed, language, result)
            Log.i(TAG, "queued until ready: ${text.take(60)}")
            return
        }
        if (ttsStatus < 0) {
            result.success(false)
            return
        }
        speakNow(text, speed, language, result)
    }

    /// Performs the actual speak call once the engine is ready.
    private fun speakNow(
        text: String,
        speed: Float,
        language: String,
        result: MethodChannel.Result,
    ) {
        try {
            val locale = when (language) {
                "hi" -> Locale("hi", "IN")
                else -> Locale.US
            }
            val engine = tts ?: throw IllegalStateException("no engine")
            val available = engine.isLanguageAvailable(locale)
            val languageResult = engine.setLanguage(locale)
            val rateResult = engine.setSpeechRate(speed.coerceIn(0.5f, 2.0f))
            val spoken = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "pocket_jinn_tts")
            Log.i(
                TAG,
                "speak lang=$language available=$available setLanguage=$languageResult " +
                    "rate=$rateResult speak=$spoken text=${text.take(60)}",
            )
            result.success(spoken == TextToSpeech.SUCCESS)
        } catch (error: Exception) {
            Log.e(TAG, "speak failed: ${error.message}")
            result.success(false)
        }
    }

    /// Plays one generated WAV with MediaPlayer.
    private fun playWav(path: String, result: MethodChannel.Result) {
        if (path.isBlank()) {
            result.success(false)
            return
        }
        try {
            stop()
            val mediaPlayer = MediaPlayer()
            mediaPlayer.setDataSource(path)
            mediaPlayer.prepare()
            mediaPlayer.start()
            mediaPlayer.setOnCompletionListener { it.release() }
            player = mediaPlayer
            Log.i(TAG, "playWav ok path=$path")
            result.success(true)
        } catch (error: Exception) {
            Log.e(TAG, "playWav failed: ${error.message}")
            result.success(false)
        }
    }

    /// Stops speech and playback so the global Stop works everywhere.
    fun stop() {
        try {
            tts?.stop()
        } catch (error: Exception) {
            // The engine may already be shutting down.
        }
        try {
            player?.stop()
            player?.release()
        } catch (error: Exception) {
            // The player may already be finished.
        }
        player = null
    }
}
