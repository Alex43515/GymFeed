package com.flutterflow.gymfeedofficial

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice

/** Also exercised by the release instrumentation harness. */
object LiveCoachVoiceSelection {
    fun choose(voices: Set<Voice>): Voice? = voices.filter {
        it.locale.language == "en" && !it.isNetworkConnectionRequired &&
            it.features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) != true
    }.sortedWith(compareBy<Voice> { if (it.locale.country == "GB") 0 else 1 }
        .thenByDescending { it.quality }.thenBy { it.latency }).firstOrNull()
}

/** In-memory cloud speech with offline device fallback. No camera data reaches TTS. */
class LiveCoachVoice(private val context: Context, private val changed: (Map<String, Any?>) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
        .setAudioAttributes(attributes).setOnAudioFocusChangeListener { change ->
            if (change < 0 && utterance != null) stopSpeech()
        }.build()
    private var engine: TextToSpeech? = null
    private var player: MediaPlayer? = null
    private var audioSource: LiveCoachAudio? = null
    private var cloudPreferred = false
    private var offlineAvailable = false
    private var disposed = false
    private var initialized = false
    private var active = false
    private var enabled = true
    private var greetingPending = false
    private var sequence = 0
    private var utterance: String? = null
    private var speechTimeout: Runnable? = null
    private var speakingAdvice = false
    private var state = "loading"
    private var message = "Loading offline voice…"

    init {
        engine = TextToSpeech(context) { result -> main.post {
            if (!disposed) {
                initialized = result == TextToSpeech.SUCCESS
                if (initialized) {
                    engine?.setAudioAttributes(attributes)
                    engine?.setSpeechRate(0.95f)
                    refresh()
                } else if (cloudPreferred) ready()
                else update("unavailable", "Text-to-speech could not start. Open Voice settings.")
            }
        } }
        engine?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) { main.post {
                if (!disposed && id == utterance) update("speaking", "Speaking")
            } }
            override fun onDone(id: String?) { main.post {
                if (!disposed && id == utterance) { releaseSpeech(); ready() }
            } }
            override fun onError(id: String?) { main.post {
                if (!disposed && id == utterance) {
                    releaseSpeech(); update("error", "Voice playback failed. Try Test voice or open Voice settings.")
                }
            } }
        })
    }

    fun status(): Map<String, Any?> = mapOf("state" to state, "message" to message,
        "muted" to (audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0))

    private fun update(value: String, text: String) {
        if (disposed) return
        state = value; message = text; changed(status())
    }

    fun refresh() {
        if (disposed || utterance != null) return
        try {
            val selected = if (initialized) LiveCoachVoiceSelection.choose(engine?.voices.orEmpty()) else null
            offlineAvailable = selected != null && engine?.setVoice(selected) == TextToSpeech.SUCCESS
            if (cloudPreferred) { ready(); return }
            if (!offlineAvailable) {
                if (!initialized) return
                update("unavailable", "No installed offline English voice. Add one in Voice settings.")
                return
            }
            engine?.setAudioAttributes(attributes)
            update("ready", "Offline voice ready (${selected!!.locale.toLanguageTag()})")
            greetIfReady()
        } catch (_: Exception) { update("error", "Voice is unavailable. Open Voice settings.") }
    }

    fun startSession() { active = true; greetingPending = true; refresh(); greetIfReady() }
    fun setCloudEnabled(value: Boolean) { cloudPreferred = value; refresh() }
    private fun ready() {
        update("ready", if (cloudPreferred) "OpenAI British voice · AI-generated" else "Offline voice ready")
    }
    fun setEnabled(value: Boolean) { enabled = value; if (!value) stopSpeech() }
    private fun greetIfReady() {
        if (greetingPending && active && enabled && state == "ready" && !cloudPreferred) {
            greetingPending = false
            speak("Live Coach is ready. Keep your whole body in view.", advice = false)
        }
    }

    fun speak(text: String, advice: Boolean = true): Boolean {
        if (disposed || !enabled || !active || utterance != null) return false
        if (state != "ready") refresh()
        return play(text, advice)
    }

    fun speakAudio(bytes: ByteArray, advice: Boolean, fallbackText: String): Boolean {
        if (disposed || !enabled || !active || utterance != null ||
            bytes.isEmpty() || bytes.size > 1024 * 1024) return false
        if (audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) {
            update("muted", "Media volume is muted. Turn up media volume and tap Test voice.")
            return false
        }
        try {
            if (audio.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                update("error", "Audio is in use. Try Test voice when it is available.")
                return false
            }
            val id = "live-coach-cloud-${++sequence}"
            utterance = id; speakingAdvice = advice
            val source = LiveCoachAudio(bytes)
            audioSource = source
            val next = MediaPlayer()
            player = next
            next.setAudioAttributes(attributes)
            next.setDataSource(source)
            next.setOnPreparedListener { prepared ->
                if (!disposed && active && enabled && id == utterance && prepared === player) {
                    try { prepared.start(); update("speaking", "OpenAI British voice speaking · AI-generated") }
                    catch (_: Exception) { fallback(fallbackText, advice) }
                }
            }
            next.setOnCompletionListener { if (id == utterance) { releaseSpeech(); ready() } }
            next.setOnErrorListener { _, _, _ ->
                if (id == utterance) fallback(fallbackText, advice)
                true
            }
            update("loading", "Preparing OpenAI British voice…")
            speechTimeout = Runnable {
                if (!disposed && utterance == id) {
                    stopSpeech(); fallback(fallbackText, advice)
                }
            }.also { main.postDelayed(it, 20000) }
            next.prepareAsync()
            return true
        } catch (_: Exception) {
            releaseSpeech(); update("error", "AI voice playback failed. Using offline fallback.")
            return false
        }
    }

    private fun fallback(text: String, advice: Boolean) {
        releaseSpeech()
        if (disposed || !active || !enabled) return
        if (text.isEmpty() || !speak(text, advice))
            update("error", "Voice playback failed. The cue remains on screen. Try Test voice.")
    }

    fun testVoice(): Boolean {
        if (disposed) return false
        greetingPending = false; stopSpeech(); refresh()
        return play("Live Coach voice is working. You can adjust your media volume.", false)
    }

    private fun play(text: String, advice: Boolean): Boolean {
        if (!initialized || !offlineAvailable || utterance != null) return false
        if (audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) {
            update("muted", "Media volume is muted. Turn up media volume and tap Test voice.")
            return false
        }
        try {
            if (audio.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                update("error", "Audio is in use. Try Test voice when it is available."); return false
            }
            val id = "live-coach-${++sequence}"
            utterance = id; speakingAdvice = advice
            if (cloudPreferred) update("speaking", "Using offline voice fallback")
            if (engine?.speak(text.take(280), TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) {
                releaseSpeech(); update("error", "Voice playback failed. Open Voice settings."); return false
            }
            speechTimeout = Runnable {
                if (!disposed && utterance == id) {
                    stopSpeech(); update("error", "Voice did not finish playing. Try Test voice or open Voice settings.")
                }
            }.also { main.postDelayed(it, 15000) }
            return true
        } catch (_: Exception) {
            releaseSpeech(); update("error", "Voice playback failed. Open Voice settings."); return false
        }
    }

    fun stopAdvice() { if (speakingAdvice) stopSpeech() }
    fun stopSpeech() {
        speechTimeout?.let { main.removeCallbacks(it) }; speechTimeout = null
        utterance = null; speakingAdvice = false
        releaseAudio()
        try { engine?.stop(); audio.abandonAudioFocusRequest(focus) } catch (_: Exception) {}
        if (state == "speaking" || state == "loading") ready()
    }
    private fun releaseSpeech() {
        speechTimeout?.let { main.removeCallbacks(it) }; speechTimeout = null
        utterance = null; speakingAdvice = false
        releaseAudio()
        audio.abandonAudioFocusRequest(focus)
    }
    private fun releaseAudio() {
        try { player?.release() } catch (_: Exception) {}
        player = null
        try { audioSource?.close() } catch (_: Exception) {}
        audioSource = null
    }
    fun pause() { active = false; greetingPending = false; stopSpeech() }
    fun dispose() {
        pause(); disposed = true
        try { engine?.shutdown() } catch (_: Exception) {}
        engine = null
    }
}
