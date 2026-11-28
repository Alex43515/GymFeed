package com.flutterflow.gymfeedofficial

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat

class MainActivity: FlutterFragmentActivity() {
    private var cameraPermissionResult: ((Boolean) -> Unit)? = null
    private val cameraPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        cameraPermissionResult?.invoke(granted)
        cameraPermissionResult = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "gymfeed/live_coach", LiveCoachFactory(this, flutterEngine.dartExecutor.binaryMessenger) { callback ->
                if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                    callback(true)
                } else {
                    cameraPermissionResult = callback
                    cameraPermission.launch(Manifest.permission.CAMERA)
                }
            }
        )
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
}
