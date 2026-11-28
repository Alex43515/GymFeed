package com.flutterflow.gymfeedofficial

import android.app.Activity
import android.app.Instrumentation
import android.graphics.Bitmap
import android.media.MediaPlayer
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import java.util.Locale
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker

/** An offline, framework-only smoke test of the distributed native runtime.
 * No AndroidX runner/discovery dependency, login, camera, AI call or user data. */
class LiveCoachRuntimeInstrumentation : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val status = Bundle().apply {
            putString("class", this@LiveCoachRuntimeInstrumentation.javaClass.name)
            putString("test", "releaseModelCanInitializeProcessFramesAndReopen")
            putInt("numtests", 1)
            putInt("current", 1)
            putString("id", "GymFeedNativeRuntime")
        }
        sendStatus(1, status)
        try {
            val gb = Voice("offline-gb", Locale.UK, 300, 200, false, java.util.Collections.emptySet())
            val usNetwork = Voice("network-us", Locale.US, 500, 100, true, java.util.Collections.emptySet())
            val usMissing = Voice("missing-us", Locale.US, 500, 100, false,
                java.util.Collections.singleton(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED))
            val voices = java.util.HashSet<Voice>().apply { add(gb); add(usNetwork); add(usMissing) }
            check(LiveCoachVoiceSelection.choose(voices)?.name == "offline-gb") { "Offline GB voice must be usable without an installed US voice" }
            val usOffline = Voice("offline-us", Locale.US, 500, 100, false, java.util.Collections.emptySet())
            voices.add(usOffline)
            check(LiveCoachVoiceSelection.choose(voices)?.name == "offline-gb") { "Prefer British offline fallback" }
            voices.remove(gb)
            check(LiveCoachVoiceSelection.choose(voices)?.name == "offline-us") { "Other offline English remains usable" }
            voices.remove(usOffline)
            check(LiveCoachVoiceSelection.choose(voices) == null) { "Do not use network or uninstalled voices" }
            val speech = context.assets.open("live_coach_speech.mp3").use { it.readBytes() }
            val source = LiveCoachAudio(speech)
            val player = MediaPlayer()
            try {
                player.setDataSource(source)
                player.prepare()
                check(player.duration > 0) { "Generated MP3 must decode from memory" }
            } finally { player.release(); source.close() }
            check(source.getSize() == 0L) { "Speech bytes must be cleared on close" }
            repeat(2) {
                val detector = PoseLandmarker.createFromOptions(targetContext,
                    PoseLandmarker.PoseLandmarkerOptions.builder()
                        .setBaseOptions(BaseOptions.builder()
                            .setModelAssetPath("pose_landmarker_lite.task").build())
                        .setRunningMode(RunningMode.VIDEO).setNumPoses(2)
                        .setMinPoseDetectionConfidence(0.6f)
                        .setMinPosePresenceConfidence(0.6f)
                        .setMinTrackingConfidence(0.6f).build())
                try {
                    repeat(3) { frame ->
                        val bitmap = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888)
                        val image = BitmapImageBuilder(bitmap).build()
                        try {
                            val result = detector.detectForVideo(image, (frame + 1) * 1000L)
                            check(result.landmarks().isEmpty()) { "A blank frame must not invent a body" }
                        } finally {
                            image.close()
                            bitmap.recycle()
                        }
                    }
                } finally {
                    detector.close()
                }
            }
            sendStatus(0, status)
            finish(Activity.RESULT_OK, Bundle().apply {
                putString("stream", "\nGYMFEED_LIVE_COACH_RUNTIME_OK\nTwo model initializations, six video frames, British offline voice selection and in-memory MP3 decoding passed.\n")
            })
        } catch (error: Throwable) {
            status.putString("stack", error.stackTraceToString())
            sendStatus(-2, status)
            finish(Activity.RESULT_CANCELED, Bundle().apply {
                putString("shortMsg", "Live Coach native runtime failed")
                putString("stream", "\n${error.stackTraceToString()}\n")
            })
        }
    }
}
