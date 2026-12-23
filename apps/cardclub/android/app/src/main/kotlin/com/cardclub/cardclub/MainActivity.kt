package com.cardclub.cardclub

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.media.AudioAttributes
import android.media.SoundPool

class MainActivity : FlutterActivity() {
    private var sounds: SoundPool? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val profile = getSharedPreferences("cardclub_profile", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cardclub/profile")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "name" -> result.success(profile.getString("name", null))
                    "save" -> {
                        profile.edit().putString("name", call.arguments as String).apply()
                        result.success(null)
                    }
                    "broadcasts" -> result.success(runCatching {
                        java.net.NetworkInterface.getNetworkInterfaces().toList()
                            .filter { it.isUp && !it.isLoopback && !it.isPointToPoint &&
                                Regex("^(wlan|ap|swlan|softap|eth|wifi|br|rndis)").containsMatchIn(it.name) }
                            .flatMap { it.interfaceAddresses }
                            .mapNotNull { it.broadcast?.hostAddress }
                            .distinct()
                    }.getOrDefault(emptyList<String>()))
                    else -> result.notImplemented()
                }
            }
        val prefs = getSharedPreferences("game_feedback", MODE_PRIVATE)
        val pool = SoundPool.Builder().setMaxStreams(3).setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        ).build()
        sounds = pool
        val clips = mapOf(
            "deal" to R.raw.deal, "play" to R.raw.play, "challenge" to R.raw.challenge,
            "collect" to R.raw.collect, "win" to R.raw.win
        ).mapValues { pool.load(this, it.value, 1) }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cardclub/feedback").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(prefs.all)
                    "save" -> {
                        val editor = prefs.edit()
                        for ((key, value) in call.arguments as Map<*, *>) {
                            if (key is String && value is Boolean) editor.putBoolean(key, value)
                            if (key == "cardBack" && value is Int && value in 0..12) editor.putInt("cardBack", value)
                        }
                        editor.apply()
                        result.success(null)
                    }
                    "play" -> {
                        clips[call.arguments as String]?.let { pool.play(it, .7f, .7f, 1, 0, 1f) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onPause() {
        sounds?.autoPause()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        sounds?.release()
        sounds = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
