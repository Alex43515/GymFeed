package com.flutterflow.gymfeedofficial

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import io.flutter.plugin.common.MethodChannel

// All terminal paths run on the main thread, including timeout and disconnect.
internal fun readPlayInstall(context: Context, result: MethodChannel.Result) {
    val main = Handler(Looper.getMainLooper())
    val client = try {
        InstallReferrerClient.newBuilder(context).build()
    } catch (_: Exception) {
        result.error("unavailable", null, null)
        return
    }
    var finished = false
    lateinit var timeout: Runnable
    fun finish(value: Map<String, Any>? = null) {
        if (finished) return
        finished = true
        main.removeCallbacks(timeout)
        runCatching { client.endConnection() }
        if (value == null) result.error("unavailable", null, null)
        else result.success(value)
    }
    timeout = Runnable { finish() }
    main.postDelayed(timeout, 4000)
    try {
        client.startConnection(object : InstallReferrerStateListener {
            override fun onInstallReferrerSetupFinished(code: Int) {
                main.post {
                    if (finished) return@post
                    when (code) {
                        InstallReferrerClient.InstallReferrerResponse.OK -> {
                            try {
                                val details = client.installReferrer
                                finish(mapOf(
                                    "referrer" to details.installReferrer.orEmpty(),
                                    "seconds" to details.installBeginTimestampSeconds
                                ))
                            } catch (_: Exception) {
                                finish()
                            }
                        }
                        InstallReferrerClient.InstallReferrerResponse.FEATURE_NOT_SUPPORTED ->
                            finish(emptyMap())
                        else -> finish()
                    }
                }
            }

            override fun onInstallReferrerServiceDisconnected() {
                main.post { finish() }
            }
        })
    } catch (_: Exception) {
        finish()
    }
}
