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
        val loadedSamples = mutableSetOf<Int>()
        val pool = SoundPool.Builder().setMaxStreams(8).setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        ).build()
        pool.setOnLoadCompleteListener { _, sampleId, status ->
            if (status == 0) {
                loadedSamples.add(sampleId)
            }
        }
        sounds = pool
        val clips = mapOf(
            "deal" to R.raw.deal,
            "play" to R.raw.play,
            "play_multi" to R.raw.play_multi,
            "card_pick" to R.raw.card_pick,
            "card_deselect" to R.raw.card_deselect,
            "card_slide" to R.raw.card_slide,
            "pass" to R.raw.pass,
            "challenge" to R.raw.challenge,
            "reveal" to R.raw.reveal,
            "collect" to R.raw.collect,
            "win" to R.raw.win,
            "loss" to R.raw.loss,
            "turn_start" to R.raw.turn_start,
            "lobby_join" to R.raw.lobby_join,
            "lobby_disconnect" to R.raw.lobby_disconnect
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
                            if (key == "setupDeckCount" && value is Int && value >= 1) editor.putInt("setupDeckCount", value)
                            if (key == "setupCardsPerPlayer" && value is Int && value >= 1) editor.putInt("setupCardsPerPlayer", value)
                            if (key is String && key.startsWith("anim_")) {
                                if (value is Int) editor.putInt(key, value)
                                if (value is String) editor.putString(key, value)
                            }
                        }
                        editor.apply()
                        result.success(null)
                    }
                    "play" -> {
                        val args = call.arguments
                        val clipName: String?
                        val volume: Float
                        val rate: Float
                        when (args) {
                            is String -> {
                                clipName = args
                                volume = 0.7f
                                rate = 1.0f
                            }
                            is Map<*, *> -> {
                                clipName = args["clip"] as? String
                                volume = ((args["volume"] as? Number)?.toFloat() ?: 0.7f).coerceIn(0f, 1f)
                                rate = ((args["rate"] as? Number)?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.0f)
                            }
                            else -> {
                                clipName = null
                                volume = 0.7f
                                rate = 1.0f
                            }
                        }
                        val sampleId = clipName?.let { clips[it] }
                        if (sampleId != null && loadedSamples.contains(sampleId)) {
                            pool.play(sampleId, volume, volume, 1, 0, rate)
                        }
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
