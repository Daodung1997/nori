package com.vndriverz.nori.nori_customer

import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var ttsEngine: TextToSpeech? = null
    private var ttsInitialized = false
    private var pendingSpeech: Triple<String, String, Float>? = null
    private var fallbackPlayer: MediaPlayer? = null

    private fun stopFallbackPlayer() {
        fallbackPlayer?.let { player ->
            try {
                if (player.isPlaying) player.stop()
            } catch (_: Exception) {}
            try {
                player.release()
            } catch (_: Exception) {}
        }
        fallbackPlayer = null
    }

    private fun playCloudFallbackTts(text: String, lang: String, rate: Float) {
        stopFallbackPlayer()
        try {
            val url =
                "https://nori-web-admin.vercel.app/api/tts?lang=${Uri.encode(lang)}&rate=$rate&text=${Uri.encode(text)}"
            val mp = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                setDataSource(url)
                setOnPreparedListener { player ->
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            player.playbackParams = player.playbackParams.setSpeed(rate)
                        } catch (_: Exception) {}
                    }
                    player.start()
                }
                setOnCompletionListener { player ->
                    try {
                        player.release()
                    } catch (_: Exception) {}
                    if (fallbackPlayer === player) fallbackPlayer = null
                }
                setOnErrorListener { player, _, _ ->
                    try {
                        player.release()
                    } catch (_: Exception) {}
                    if (fallbackPlayer === player) fallbackPlayer = null
                    true
                }
            }
            fallbackPlayer = mp
            mp.prepareAsync()
        } catch (_: Exception) {}
    }

    private fun dispatchNativeOrCloudSpeech(text: String, lang: String, rate: Float) {
        val engine = ttsEngine
        if (engine == null || !ttsInitialized) {
            playCloudFallbackTts(text, lang, rate)
            return
        }
        val locale = when {
            lang.startsWith("ja", ignoreCase = true) -> Locale.JAPAN
            lang.startsWith("en", ignoreCase = true) -> Locale.US
            else -> Locale("vi", "VN")
        }
        val avail = engine.setLanguage(locale)
        if (avail == TextToSpeech.LANG_MISSING_DATA || avail == TextToSpeech.LANG_NOT_SUPPORTED) {
            playCloudFallbackTts(text, lang, rate)
            return
        }
        engine.setSpeechRate(rate)
        val res = engine.speak(
            text,
            TextToSpeech.QUEUE_FLUSH,
            null,
            "nori_tts_${System.currentTimeMillis()}"
        )
        if (res != TextToSpeech.SUCCESS) {
            playCloudFallbackTts(text, lang, rate)
        }
    }

    override fun onDestroy() {
        stopFallbackPlayer()
        try {
            ttsEngine?.stop()
            ttsEngine?.shutdown()
        } catch (_: Exception) {}
        ttsEngine = null
        ttsInitialized = false
        super.onDestroy()
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "vn.nori.app/launcher"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "dialPhone" -> {
                    val rawPhone = call.argument<String>("phone") ?: ""
                    val hasPlus = rawPhone.trim().startsWith("+")
                    val digitsOnly = rawPhone.replace(Regex("[^0-9*#]"), "")
                    val clean = if (hasPlus && digitsOnly.isNotEmpty()) "+$digitsOnly" else digitsOnly
                    if (clean.isNotEmpty()) {
                        try {
                            val dialIntent = Intent(
                                Intent.ACTION_DIAL,
                                Uri.fromParts("tel", clean, null)
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(dialIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val fallback = Intent(Intent.ACTION_VIEW, Uri.parse("tel:$clean")).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(fallback)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    } else {
                        result.success(false)
                    }
                }
                "openUrl" -> {
                    val rawUrl = call.argument<String>("url")
                    if (!rawUrl.isNullOrBlank()) {
                        try {
                            val trimmed = rawUrl.trim()
                            val intent = if (trimmed.startsWith("tel:", ignoreCase = true)) {
                                val rawNum = trimmed.substring(4).trim()
                                val plus = rawNum.startsWith("+")
                                val digits = rawNum.replace(Regex("[^0-9*#]"), "")
                                val cleanNum = if (plus && digits.isNotEmpty()) "+$digits" else digits
                                Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", cleanNum, null))
                            } else {
                                Intent(Intent.ACTION_VIEW, Uri.parse(trimmed))
                            }.apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "playAlertSound" -> {
                    try {
                        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                        RingtoneManager.getRingtone(applicationContext, uri)?.play()
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "speakTts" -> {
                    val text = (call.argument<String>("text") ?: "").trim()
                    val lang = (call.argument<String>("lang") ?: "vi").trim().lowercase()
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(0.65f, 1.45f)
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    stopFallbackPlayer()
                    try {
                        ttsEngine?.stop()
                    } catch (_: Exception) {}
                    if (ttsEngine == null) {
                        pendingSpeech = Triple(text, lang, rate)
                        ttsEngine = TextToSpeech(applicationContext) { status ->
                            if (status == TextToSpeech.SUCCESS) {
                                ttsInitialized = true
                                val queued = pendingSpeech
                                pendingSpeech = null
                                if (queued != null) {
                                    dispatchNativeOrCloudSpeech(queued.first, queued.second, queued.third)
                                }
                            } else {
                                ttsInitialized = false
                                val queued = pendingSpeech
                                pendingSpeech = null
                                if (queued != null) {
                                    playCloudFallbackTts(queued.first, queued.second, queued.third)
                                }
                            }
                        }
                        result.success(true)
                    } else if (!ttsInitialized) {
                        pendingSpeech = Triple(text, lang, rate)
                        result.success(true)
                    } else {
                        dispatchNativeOrCloudSpeech(text, lang, rate)
                        result.success(true)
                    }
                }
                "stopTts" -> {
                    pendingSpeech = null
                    stopFallbackPlayer()
                    try {
                        ttsEngine?.stop()
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "authenticateBiometric" -> {
                    val title = call.argument<String>("title") ?: "Xác thực sinh trắc học"
                    val subtitle = call.argument<String>("subtitle") ?: ""
                    val description = call.argument<String>("description") ?: ""
                    val cancelText = call.argument<String>("cancelLabel") ?: "Hủy"

                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                        result.success("SOFT_CONFIRM")
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val bm = getSystemService(BiometricManager::class.java)
                        @Suppress("DEPRECATION")
                        val canAuth = bm?.canAuthenticate() ?: BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE
                        if (canAuth == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED) {
                            result.success("NOT_ENROLLED")
                            return@setMethodCallHandler
                        }
                        if (canAuth != BiometricManager.BIOMETRIC_SUCCESS) {
                            result.success("SOFT_CONFIRM")
                            return@setMethodCallHandler
                        }
                    }

                    var completed = false
                    fun finishOnce(code: String) {
                        if (!completed) {
                            completed = true
                            runOnUiThread { result.success(code) }
                        }
                    }

                    try {
                        val builder = BiometricPrompt.Builder(this)
                            .setTitle(title)
                            .setNegativeButton(cancelText, mainExecutor) { _, _ ->
                                finishOnce("CANCELLED")
                            }
                        if (subtitle.isNotBlank()) builder.setSubtitle(subtitle)
                        if (description.isNotBlank()) builder.setDescription(description)

                        val prompt = builder.build()
                        prompt.authenticate(
                            CancellationSignal(),
                            mainExecutor,
                            object : BiometricPrompt.AuthenticationCallback() {
                                override fun onAuthenticationSucceeded(
                                    res: BiometricPrompt.AuthenticationResult?
                                ) {
                                    finishOnce("SUCCESS")
                                }

                                override fun onAuthenticationError(
                                    errorCode: Int,
                                    errString: CharSequence?
                                ) {
                                    when (errorCode) {
                                        BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS ->
                                            finishOnce("NOT_ENROLLED")
                                        BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
                                        BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE ->
                                            finishOnce("SOFT_CONFIRM")
                                        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                                        BiometricPrompt.BIOMETRIC_ERROR_CANCELED ->
                                            finishOnce("CANCELLED")
                                        else -> finishOnce("FAILED")
                                    }
                                }
                            }
                        )
                    } catch (_: Exception) {
                        finishOnce("SOFT_CONFIRM")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
