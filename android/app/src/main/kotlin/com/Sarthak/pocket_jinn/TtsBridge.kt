// What is this file for?
// A very small Android text-to-speech fallback. The offline sherpa-onnx engine
// generates the audio; this bridge only plays WAV files or, when no offline
// model is installed, asks Android's built-in TextToSpeech to speak.
package com.Sarthak.pocket_jinn

import android.content.Context
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/// Handles the small text-to-speech method channel.
object TtsBridge {
    private var tts: TextToSpeech? = null
    private var player: MediaPlayer? = null

    /// Runs one TTS method call.
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isTtsAvailable" -> result.success(tts != null || prepare(context))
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

    /// Creates Android TextToSpeech once and reports whether it succeeded.
    private fun prepare(context: Context): Boolean {
        if (tts != null) return true
        val engine = TextToSpeech(context.applicationContext) { }
        tts = engine
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) {}
            override fun onError(utteranceId: String?) {}
        })
        tts = engine
        return true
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
        if (!prepare(context)) {
            result.success(false)
            return
        }
        try {
            val locale = when (language) {
                "hi" -> Locale("hi", "IN")
                else -> Locale.US
            }
            tts?.setLanguage(locale)
            tts?.setSpeechRate(speed.coerceIn(0.5f, 2.0f))
            tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "pocket_jinn_tts")
            result.success(true)
        } catch (error: Exception) {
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
            result.success(true)
        } catch (error: Exception) {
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

    /// Releases the engine when the activity is destroyed.
    fun dispose() {
        stop()
        tts?.shutdown()
        tts = null
    }
}
