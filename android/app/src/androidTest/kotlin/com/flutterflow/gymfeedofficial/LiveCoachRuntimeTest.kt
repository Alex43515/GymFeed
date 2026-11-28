package com.flutterflow.gymfeedofficial

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Must run against release, not debug: the reported startup failure occurs
 * inside a native/static initializer after R8 has optimized the application. */
@RunWith(AndroidJUnit4::class)
class LiveCoachRuntimeTest {
    @Test
    fun releaseModelCanInitializeProcessFramesAndReopen() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        repeat(2) {
            val detector = PoseLandmarker.createFromOptions(context,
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
                        assertTrue("A blank frame must not invent a body", result.landmarks().isEmpty())
                    } finally {
                        image.close()
                        bitmap.recycle()
                    }
                }
            } finally {
                detector.close()
            }
        }
    }
}
