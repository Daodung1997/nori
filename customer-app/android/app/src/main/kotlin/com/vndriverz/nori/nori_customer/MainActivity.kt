package com.vndriverz.nori.nori_customer

import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
