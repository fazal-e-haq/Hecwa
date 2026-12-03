package com.hecwa.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val ACTION_VOICE_ASSIST = "com.hecwa.app.ACTION_VOICE_ASSIST"
    }

    private var voiceLauncherChannel: MethodChannel? = null
    private var pendingVoiceLaunch: Map<String, Any>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureVoiceLaunchIntent(intent, emitImmediately = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureVoiceLaunchIntent(intent, emitImmediately = true)
    }

    private fun captureVoiceLaunchIntent(intent: Intent?, emitImmediately: Boolean) {
        if (intent == null) return
        val action = intent.action
        val data = intent.data
        val isVoiceDeepLink = data?.scheme == "hecwa" && data.host == "voice"
        val isVoiceTrigger =
            action == ACTION_VOICE_ASSIST ||
                action == Intent.ACTION_ASSIST ||
                action == Intent.ACTION_VOICE_COMMAND ||
                isVoiceDeepLink
        if (!isVoiceTrigger) return

        val query = data?.getQueryParameter("q")?.trim()
            ?: intent.getStringExtra("query")?.trim()
            ?: ""
        val payload = mapOf<String, Any>(
            "autoListen" to query.isEmpty(),
            "speakReplies" to true,
            "query" to query,
        )
        if (emitImmediately && voiceLauncherChannel != null) {
            voiceLauncherChannel?.invokeMethod("onVoiceLaunch", payload)
        } else {
            pendingVoiceLaunch = payload
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hecwa/notification_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val intent = if (Build.VERSION.SDK_INT >= 26) {
                    Intent("android.settings.APP_NOTIFICATION_SETTINGS")
                        .putExtra("android.provider.extra.APP_PACKAGE", packageName)
                } else {
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                }
                try {
                    startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hecwa/local_speech")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasMicPermission" -> result.success(
                        checkSelfPermission(
                            Manifest.permission.RECORD_AUDIO
                        ) == PackageManager.PERMISSION_GRANTED
                    )
                    else -> result.notImplemented()
                }
            }
        voiceLauncherChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "hecwa/voice_launcher"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingLaunch" -> {
                        val payload = pendingVoiceLaunch
                        pendingVoiceLaunch = null
                        result.success(payload)
                    }
                    "openAssistantSettings" -> {
                        val intents = listOf(
                            Intent(Settings.ACTION_VOICE_INPUT_SETTINGS),
                            Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS),
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:$packageName")
                            ),
                        )
                        var opened = false
                        for (candidate in intents) {
                            try {
                                startActivity(candidate)
                                opened = true
                                break
                            } catch (_: ActivityNotFoundException) {
                                continue
                            }
                        }
                        result.success(opened)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }
}
