package com.flutterflow.gymfeedofficial

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.util.Log
import android.view.View
import android.view.Surface
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class LiveCoachFactory(
    private val activity: FlutterFragmentActivity,
    private val messenger: BinaryMessenger,
    private val permission: ((Boolean) -> Unit) -> Unit
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        LiveCoachView(activity, messenger, viewId, permission)
}

/** Camera and pose processing stay native; only sampled landmarks/JPEGs cross the channel.
 * No microphone, recording, storage upload, or file write is used here. */
private class LiveCoachView(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
    id: Int,
    private val permission: ((Boolean) -> Unit) -> Unit
) : PlatformView, DefaultLifecycleObserver {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val root = FrameLayout(activity)
    private val previewView = PreviewView(activity).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FIT_CENTER
    }
    private val overlay = PoseOverlay(activity)
    private val methods = MethodChannel(messenger, "gymfeed/live_coach/$id")
    private val events = EventChannel(messenger, "gymfeed/live_coach/$id/events")
    private var sink: EventChannel.EventSink? = null
    private var provider: ProcessCameraProvider? = null
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    private var detector: PoseLandmarker? = null
    @Volatile private var running = false
    @Volatile private var disposed = false
    @Volatile private var generation = 0
    private var front = true
    private var lastFrame = 0L
    private var lastEvent = 0L
    private var lastJpeg = 0L
    private var ownsScreenFlag = false
    private val voice = LiveCoachVoice(activity) { info -> emit(mapOf("voice" to info)) }

    init {
        root.setBackgroundColor(Color.BLACK)
        root.addView(previewView, FrameLayout.LayoutParams(-1, -1))
        root.addView(overlay, FrameLayout.LayoutParams(-1, -1))
        activity.lifecycle.addObserver(this)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, eventSink: EventChannel.EventSink) {
                sink = eventSink; eventSink.success(mapOf("voice" to voice.status()))
            }
            override fun onCancel(arguments: Any?) { sink = null }
        })
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> permission { granted ->
                    if (!granted) result.error("camera_permission", "Camera permission is required. Enable it in Android settings.", null)
                    else if (disposed) result.error("closed", "Session closed", null)
                    else { start(); result.success(null) }
                }
                "pause" -> { pause(); result.success(null) }
                "switchCamera" -> { pause(); front = !front; start(); result.success(null) }
                "speak" -> {
                    val text = call.argument<String>("text")?.take(280) ?: ""
                    val spoken = running && voice.speak(text, call.argument<Boolean>("advice") != false)
                    result.success(spoken)
                }
                "speakAudio" -> {
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    result.success(running && voice.speakAudio(bytes,
                        call.argument<Boolean>("advice") != false, call.argument<String>("text")?.take(280) ?: ""))
                }
                "setCloudVoiceEnabled" -> { voice.setCloudEnabled(call.argument<Boolean>("enabled") == true); result.success(null) }
                "stopSpeech" -> { voice.stopSpeech(); result.success(null) }
                "stopAdvice" -> { voice.stopAdvice(); result.success(null) }
                "testVoice" -> { result.success(voice.testVoice()) }
                "voiceStatus" -> { voice.refresh(); result.success(voice.status()) }
                "setVoiceEnabled" -> { voice.setEnabled(call.argument<Boolean>("enabled") != false); result.success(null) }
                "openVoiceSettings" -> {
                    try { activity.startActivity(Intent("com.android.settings.TTS_SETTINGS")); result.success(true) }
                    catch (_: Exception) { result.success(false) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun emit(value: Map<String, Any?>) {
        main.post { if (!disposed) sink?.success(value) }
    }

    private fun keepScreenAwake(enabled: Boolean) {
        root.keepScreenOn = enabled
        // Use the real Activity window too: a platform view can be hosted in
        // a virtual display whose keepScreenOn property alone is insufficient.
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (enabled && (activity.window.attributes.flags and flag) == 0) {
            activity.window.addFlags(flag); ownsScreenFlag = true
        } else if (!enabled && ownsScreenFlag) {
            activity.window.clearFlags(flag); ownsScreenFlag = false
        }
    }

    private fun start() {
        if (disposed || running) return
        running = true
        keepScreenAwake(true)
        val token = ++generation
        lastFrame = 0; lastEvent = 0; lastJpeg = 0
        worker.execute {
            try {
                if (detector == null) {
                    detector = PoseLandmarker.createFromOptions(activity,
                        PoseLandmarker.PoseLandmarkerOptions.builder()
                            .setBaseOptions(BaseOptions.builder().setModelAssetPath("pose_landmarker_lite.task").build())
                            .setRunningMode(RunningMode.VIDEO).setNumPoses(2)
                            .setMinPoseDetectionConfidence(0.6f)
                            .setMinPosePresenceConfidence(0.6f)
                            .setMinTrackingConfidence(0.6f).build())
                }
                main.post {
                    if (running && !disposed && generation == token) bindCamera(token)
                }
            } catch (_: Exception) {
                running = false
                main.post { keepScreenAwake(false) }
                emit(mapOf("error" to "Pose tracking could not start. Pause and try again."))
            } catch (error: LinkageError) {
                // ExceptionInInitializerError/UnsatisfiedLinkError do not extend
                // Exception. Letting either escape this worker kills the app.
                running = false
                main.post { keepScreenAwake(false) }
                Log.e("GymFeedLiveCoach", "Body tracking runtime could not initialize", error)
                emit(mapOf("error" to "Body tracking could not load on this device (LC-POSE-START). Close Live Coach and try again after updating the app."))
            }
        }
    }

    private fun bindCamera(token: Int) {
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (!running || disposed || generation != token) return@addListener
            try {
                val cameraProvider = future.get()
                provider = cameraProvider
                val selector = if (front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                if (!cameraProvider.hasCamera(selector)) throw IllegalStateException("Camera unavailable")
                val rotation = previewView.display?.rotation ?: Surface.ROTATION_0
                val newPreview = Preview.Builder().setTargetResolution(Size(640, 480)).setTargetRotation(rotation).build()
                val newAnalysis = ImageAnalysis.Builder().setTargetResolution(Size(640, 480))
                    .setTargetRotation(rotation)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
                preview = newPreview; analysis = newAnalysis
                newPreview.setSurfaceProvider(previewView.surfaceProvider)
                val mirrored = front
                newAnalysis.setAnalyzer(worker) { image -> analyze(image, token, mirrored) }
                cameraProvider.bindToLifecycle(activity, selector, newPreview, newAnalysis)
                voice.startSession()
                emit(mapOf("ready" to true))
            } catch (_: Exception) {
                pause()
                emit(mapOf("error" to "Camera is unavailable. Close other camera apps and try again."))
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    private fun analyze(image: ImageProxy, token: Int, mirrored: Boolean) {
        val now = SystemClock.uptimeMillis()
        if (!running || disposed || token != generation || now - lastFrame < 100) { image.close(); return }
        lastFrame = now
        var upright: Bitmap? = null
        var mpImage: MPImage? = null
        try {
            val rotation = image.imageInfo.rotationDegrees
            // Respect row stride; RGBA planes can contain padding on physical cameras.
            val plane = image.planes[0]
            val pixels = ByteBuffer.allocate(image.width * image.height * 4)
            val source = plane.buffer.duplicate()
            for (row in 0 until image.height) {
                source.limit(source.capacity())
                source.position(row * plane.rowStride)
                source.limit(row * plane.rowStride + image.width * 4)
                pixels.put(source)
            }
            pixels.rewind()
            val cropped = Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888)
            cropped.copyPixelsFromBuffer(pixels)
            upright = Bitmap.createBitmap(cropped, 0, 0, cropped.width, cropped.height,
                Matrix().apply { postRotate(rotation.toFloat()) }, true)
            if (upright !== cropped) cropped.recycle()
            mpImage = BitmapImageBuilder(upright).build()
            val pose = detector?.detectForVideo(mpImage, now)
            if (!running || disposed || token != generation || pose == null) return
            val points = pose.landmarks().firstOrNull()?.map { point ->
                listOf(point.x(), point.y(), point.z(), point.visibility().orElse(0f))
            } ?: emptyList()
            val w = upright.width; val h = upright.height
            main.post {
                if (running && !disposed && token == generation) overlay.update(points, w, h, mirrored)
            }
            if (now - lastEvent < 250) return
            lastEvent = now
            val payload = mutableMapOf<String, Any?>("timestampMs" to now, "landmarks" to points,
                "people" to pose.landmarks().size, "mirroredPreview" to mirrored)
            val clearBody = points.size == 33 && pose.landmarks().size == 1 &&
                listOf(11, 12, 23, 24, 25, 26, 27, 28).all { i ->
                    val p = points[i]
                    p[3] >= 0.6f && p[0] in 0.02f..0.98f && p[1] in 0.02f..0.98f
                }
            // Do not spend the snapshot interval on a frame Dart must reject.
            if (clearBody && now - lastJpeg >= 750) {
                lastJpeg = now
                val output = ByteArrayOutputStream()
                upright.compress(Bitmap.CompressFormat.JPEG, 85, output)
                payload["jpeg"] = output.toByteArray()
            }
            // Recheck the generation on the main thread, after a possible pause/switch.
            main.post { if (running && !disposed && token == generation) sink?.success(payload) }
        } catch (_: Exception) {
            if (running && token == generation) emit(mapOf("error" to "Tracking interrupted. Pause and try again."))
        } catch (error: LinkageError) {
            Log.e("GymFeedLiveCoach", "Body tracking runtime failed", error)
            if (running && token == generation) {
                emit(mapOf("error" to "Body tracking is unavailable on this device (LC-POSE-FRAME)."))
            }
        } finally {
            image.close()
            mpImage?.close()
            upright?.recycle()
        }
    }

    private fun pause() {
        running = false; generation++
        keepScreenAwake(false)
        analysis?.clearAnalyzer()
        val owned = listOfNotNull(preview, analysis)
        if (owned.isNotEmpty()) provider?.unbind(*owned.toTypedArray())
        preview = null; analysis = null
        voice.pause()
        overlay.update(emptyList(), 1, 1, false)
    }

    override fun onPause(owner: LifecycleOwner) { pause() }
    override fun getView(): View = root
    override fun dispose() {
        if (disposed) return
        pause(); disposed = true
        activity.lifecycle.removeObserver(this)
        methods.setMethodCallHandler(null); events.setStreamHandler(null); sink = null
        voice.dispose()
        worker.execute { detector?.close(); detector = null }
        worker.shutdown()
    }
}

private class PoseOverlay(context: Context) : View(context) {
    private var points: List<List<Float>> = emptyList()
    private var frameWidth = 1; private var frameHeight = 1
    private var mirrored = false
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(31, 226, 118); strokeWidth = 4f }
    private val edges = listOf(11 to 12, 11 to 13, 13 to 15, 12 to 14, 14 to 16,
        11 to 23, 12 to 24, 23 to 24, 23 to 25, 25 to 27, 24 to 26, 26 to 28,
        27 to 29, 29 to 31, 28 to 30, 30 to 32)
    fun update(value: List<List<Float>>, w: Int, h: Int, mirror: Boolean) {
        points = value; frameWidth = w; frameHeight = h; mirrored = mirror; invalidate()
    }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (points.size != 33) return
        val scale = minOf(width.toFloat() / frameWidth, height.toFloat() / frameHeight)
        val dx = (width - frameWidth * scale) / 2; val dy = (height - frameHeight * scale) / 2
        fun x(p: List<Float>) = dx + (if (mirrored) 1 - p[0] else p[0]) * frameWidth * scale
        fun y(p: List<Float>) = dy + p[1] * frameHeight * scale
        for ((a, b) in edges) {
            val p = points[a]; val q = points[b]
            if (p[3] >= 0.5f && q[3] >= 0.5f) canvas.drawLine(x(p), y(p), x(q), y(q), paint)
        }
    }
}
