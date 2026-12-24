package com.flutterflow.gymfeedofficial

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.provider.MediaStore
import java.io.File

class MainActivity: FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gymfeed/reminders")
            .setMethodCallHandler { call, result ->
                if (call.method == "timeZone") {
                    result.success(java.util.TimeZone.getDefault().id)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gymfeed/gallery")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                if (call.method != "savePhoto" || path == null || name == null) {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    // Older phones need a permission for it; sharing does not.
                    result.success("share")
                } else {
                    Thread {
                        val answer = try {
                            savePhoto(File(path), name)
                            null
                        } catch (error: Exception) {
                            error.message ?: "failed"
                        }
                        runOnUiThread {
                            if (answer == null) result.success("saved")
                            else result.error("failed", answer, null)
                        }
                    }.start()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gymfeed/health_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "openSettings") {
                    result.notImplemented()
                } else {
                    try {
                        val intent = if (android.os.Build.VERSION.SDK_INT >= 34) {
                            Intent("android.health.connect.action.MANAGE_HEALTH_PERMISSIONS")
                                .putExtra(Intent.EXTRA_PACKAGE_NAME, packageName)
                        } else {
                            Intent("androidx.health.ACTION_HEALTH_CONNECT_SETTINGS")
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
            }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    private fun savePhoto(file: File, name: String) {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/GymFeed")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val place = contentResolver.insert(
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values
        ) ?: throw IllegalStateException("No place in the gallery")
        try {
            contentResolver.openOutputStream(place)!!.use { out ->
                file.inputStream().use { it.copyTo(out) }
            }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(place, values, null, null)
        } catch (error: Exception) {
            contentResolver.delete(place, null, null)
            throw error
        }
    }
}
