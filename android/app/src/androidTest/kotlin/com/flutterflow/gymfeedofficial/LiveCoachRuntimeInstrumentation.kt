package com.flutterflow.gymfeedofficial

import android.app.Activity
import android.app.Instrumentation
import android.graphics.Bitmap
import android.os.Bundle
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
            putString("class", javaClass.name)
            putString("test", "releaseModelCanInitializeProcessFramesAndReopen")
            putInt("numtests", 1)
            putInt("current", 1)
            putString("id", "GymFeedNativeRuntime")
        }
        sendStatus(1, status)
        try {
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
                putString("stream", "\nGYMFEED_LIVE_COACH_RUNTIME_OK\nTwo model initializations and six video frames passed.\n")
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
