package com.vndriverz.nori.nori_driver

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    companion object {
        private const val NOTIF_CHANNEL_ID = "nori_alerts"
        private const val NOTIF_CHANNEL_NAME = "NORI Partner Notifications"
        private const val REQ_CODE_NOTIFICATIONS = 2001
        private const val REQ_CODE_LOCATION = 2002
        private const val REQ_CODE_PICK_CHAT_FILE = 2003
        private const val REQ_CODE_PICK_REPORT_IMAGE = 2004
        private const val REQ_CODE_VOICE_INPUT = 2005
    }

    private var pendingChatFileResult: MethodChannel.Result? = null
    private var pendingChatMultiMode: Boolean = false
    private var pendingReportImageResult: MethodChannel.Result? = null
    private var pendingCameraCaptureFile: File? = null
    private var pendingVoiceInputResult: MethodChannel.Result? = null

    private fun applyExifRotationIfNeeded(rawBytes: ByteArray, bmp: Bitmap): Bitmap {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return bmp
        return try {
            val exif = ExifInterface(ByteArrayInputStream(rawBytes))
            val deg = when (
                exif.getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL
                )
            ) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (deg == 0f) return bmp
            val matrix = Matrix().apply { postRotate(deg) }
            val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
            if (rotated !== bmp) bmp.recycle()
            rotated
        } catch (_: Exception) {
            bmp
        }
    }

    private fun downscaleImageBytesToJpeg(rawBytes: ByteArray, maxDim: Int = 2200, quality: Int = 90): ByteArray {
        return try {
            val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, boundsOpts)
            if (boundsOpts.outWidth <= 0 || boundsOpts.outHeight <= 0) return rawBytes
            var sample = 1
            while ((boundsOpts.outWidth / sample) > maxDim * 2 || (boundsOpts.outHeight / sample) > maxDim * 2) {
                sample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
            val rawBmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts) ?: return rawBytes
            val bmp = applyExifRotationIfNeeded(rawBytes, rawBmp)
            val scaled = if (bmp.width > maxDim || bmp.height > maxDim) {
                val (tw, th) = if (bmp.width >= bmp.height) {
                    maxDim to maxOf(1, (bmp.height * maxDim) / bmp.width)
                } else {
                    maxOf(1, (bmp.width * maxDim) / bmp.height) to maxDim
                }
                Bitmap.createScaledBitmap(bmp, tw, th, true)
            } else {
                bmp
            }
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
            if (scaled !== bmp) scaled.recycle()
            bmp.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            rawBytes
        }
    }

    private fun ensureExtensionFromMime(rawName: String, mime: String): String {
        if (rawName.contains('.')) return rawName
        val ext = when (mime.lowercase()) {
            "image/jpeg", "image/jpg" -> "jpg"
            "image/png" -> "png"
            "image/webp" -> "webp"
            "image/gif" -> "gif"
            "image/heic" -> "heic"
            "image/heif" -> "heif"
            "application/pdf" -> "pdf"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
            "application/vnd.ms-excel" -> "xls"
            "text/csv" -> "csv"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            "application/msword" -> "doc"
            else -> ""
        }
        return if (ext.isNotEmpty()) "$rawName.$ext" else rawName
    }

    private fun readPickedUriMap(uri: Uri): Map<String, String>? {
        val cr = contentResolver
        val mime = cr.getType(uri) ?: "application/octet-stream"
        var fileName = "attachment"
        cr.query(uri, null, null, null, null)?.use { cursor ->
            val nameIdx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
            if (nameIdx >= 0 && cursor.moveToFirst()) {
                fileName = cursor.getString(nameIdx) ?: fileName
            }
        }
        fileName = ensureExtensionFromMime(fileName, mime)
        val bytes = cr.openInputStream(uri)?.use { it.readBytes() } ?: return null
        if (bytes.isEmpty()) return null
        val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
        return mapOf("fileName" to fileName, "contentType" to mime, "dataBase64" to b64)
    }

    private var ttsEngine: TextToSpeech? = null
    private var ttsInitialized = false
    private var pendingSpeech: Triple<String, String, Float>? = null
    private var fallbackPlayer: MediaPlayer? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingLocationResults = mutableListOf<MethodChannel.Result>()
    private var locationTimeoutRunnable: Runnable? = null
    private var activeLocationCancel: CancellationSignal? = null
    private var activeLocationListener: LocationListener? = null

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID,
                NOTIF_CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Trip assignments, dispatch updates, and passenger chat messages"
                enableVibration(true)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_CODE_NOTIFICATIONS)
            }
        }
    }

    private fun showNativeNotification(id: String, title: String, body: String, withSound: Boolean): Boolean {
        if (title.isBlank() && body.isBlank()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        ensureNotificationChannel()
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIF_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(if (title.isBlank()) "NORI Partner" else title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
        if (!withSound && Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            builder.setSound(null)
        }
        val notifId = if (id.isNotBlank()) id.hashCode() else (System.currentTimeMillis() % Int.MAX_VALUE).toInt()
        nm.notify(notifId, builder.build())
        return true
    }

    private fun hasLocationPermission(): Boolean {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
    }

    private fun resolvePendingLocations(payload: Map<String, Double>?) {
        locationTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        locationTimeoutRunnable = null
        try {
            activeLocationCancel?.cancel()
        } catch (_: Exception) {}
        activeLocationCancel = null
        activeLocationListener?.let { listener ->
            try {
                val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                lm?.removeUpdates(listener)
            } catch (_: Exception) {}
        }
        activeLocationListener = null
        val callbacks = pendingLocationResults.toList()
        pendingLocationResults.clear()
        for (cb in callbacks) {
            try {
                cb.success(payload)
            } catch (_: Exception) {}
        }
    }

    @SuppressLint("MissingPermission")
    private fun fetchDeviceLocationNow() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null || !hasLocationPermission()) {
            resolvePendingLocations(null)
            return
        }
        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER
        )
        var bestLast: Location? = null
        for (p in providers) {
            try {
                val loc = lm.getLastKnownLocation(p) ?: continue
                if (bestLast == null || loc.time > bestLast.time) {
                    bestLast = loc
                }
            } catch (_: Exception) {}
        }
        val nowMs = System.currentTimeMillis()
        if (bestLast != null && (nowMs - bestLast.time) in 0..20_000L) {
            resolvePendingLocations(mapOf("lat" to bestLast.latitude, "lng" to bestLast.longitude))
            return
        }

        val activeProvider = when {
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> null
        }
        if (activeProvider == null) {
            if (bestLast != null) {
                resolvePendingLocations(mapOf("lat" to bestLast.latitude, "lng" to bestLast.longitude))
            } else {
                resolvePendingLocations(null)
            }
            return
        }

        val fallbackLoc = bestLast
        locationTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        val timeoutTask = Runnable {
            if (fallbackLoc != null) {
                resolvePendingLocations(mapOf("lat" to fallbackLoc.latitude, "lng" to fallbackLoc.longitude))
            } else {
                resolvePendingLocations(null)
            }
        }
        locationTimeoutRunnable = timeoutTask
        mainHandler.postDelayed(timeoutTask, 6000L)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val cs = CancellationSignal()
                activeLocationCancel = cs
                lm.getCurrentLocation(activeProvider, cs, mainExecutor) { loc ->
                    val chosen = loc ?: fallbackLoc
                    if (chosen != null) {
                        resolvePendingLocations(mapOf("lat" to chosen.latitude, "lng" to chosen.longitude))
                    } else {
                        resolvePendingLocations(null)
                    }
                }
            } else {
                val listener = object : LocationListener {
                    override fun onLocationChanged(loc: Location) {
                        resolvePendingLocations(mapOf("lat" to loc.latitude, "lng" to loc.longitude))
                    }
                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                    override fun onProviderEnabled(provider: String) {}
                    override fun onProviderDisabled(provider: String) {}
                }
                activeLocationListener = listener
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(activeProvider, listener, Looper.getMainLooper())
            }
        } catch (_: Exception) {
            if (fallbackLoc != null) {
                resolvePendingLocations(mapOf("lat" to fallbackLoc.latitude, "lng" to fallbackLoc.longitude))
            } else {
                resolvePendingLocations(null)
            }
        }
    }

    private fun requestDeviceLocation(result: MethodChannel.Result) {
        pendingLocationResults.add(result)
        if (!hasLocationPermission()) {
            locationTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            val timeoutTask = Runnable { resolvePendingLocations(null) }
            locationTimeoutRunnable = timeoutTask
            mainHandler.postDelayed(timeoutTask, 15000L)
            requestPermissions(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                ),
                REQ_CODE_LOCATION
            )
            return
        }
        fetchDeviceLocationNow()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CODE_LOCATION && pendingLocationResults.isNotEmpty()) {
            if (hasLocationPermission()) {
                fetchDeviceLocationNow()
            } else {
                resolvePendingLocations(null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CODE_PICK_CHAT_FILE) {
            val cb = pendingChatFileResult
            val isMulti = pendingChatMultiMode
            pendingChatFileResult = null
            pendingChatMultiMode = false
            if (cb == null) return
            if (resultCode != RESULT_OK || data == null) {
                cb.success(if (isMulti) emptyList<Map<String, String>>() else null)
                return
            }
            try {
                val uris = mutableListOf<Uri>()
                val clip = data.clipData
                if (clip != null && clip.itemCount > 0) {
                    val limit = minOf(clip.itemCount, 10)
                    for (i in 0 until limit) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
                val items = uris.mapNotNull { u -> readPickedUriMap(u) }
                if (isMulti) {
                    cb.success(items)
                } else {
                    cb.success(items.firstOrNull())
                }
            } catch (_: Exception) {
                cb.success(if (isMulti) emptyList<Map<String, String>>() else null)
            }
        } else if (requestCode == REQ_CODE_PICK_REPORT_IMAGE) {
            val cb = pendingReportImageResult
            val camFile = pendingCameraCaptureFile
            pendingReportImageResult = null
            pendingCameraCaptureFile = null
            if (cb == null) {
                try { camFile?.delete() } catch (_: Exception) {}
                return
            }
            if (resultCode != RESULT_OK) {
                try { camFile?.delete() } catch (_: Exception) {}
                cb.success(null)
                return
            }
            try {
                // 1. High-resolution camera file written directly via EXTRA_OUTPUT ContentProvider URI!
                if (camFile != null && camFile.exists() && camFile.length() > 1024L) {
                    val rawBytes = camFile.readBytes()
                    try { camFile.delete() } catch (_: Exception) {}
                    val compressed = downscaleImageBytesToJpeg(rawBytes, 2200, 90)
                    val b64 = android.util.Base64.encodeToString(compressed, android.util.Base64.NO_WRAP)
                    cb.success(
                        mapOf(
                            "fileName" to camFile.name,
                            "contentType" to "image/jpeg",
                            "dataBase64" to b64,
                            "nativeOcrText" to ""
                        )
                    )
                    return
                }
                try { camFile?.delete() } catch (_: Exception) {}

                // 2. Gallery / Document picker URI
                val uri = data?.data
                if (uri != null) {
                    val picked = readPickedUriMap(uri)
                    if (picked != null) {
                        val rawBytes = android.util.Base64.decode(picked["dataBase64"], android.util.Base64.DEFAULT)
                        val compressed = downscaleImageBytesToJpeg(rawBytes, 2200, 90)
                        val b64 = android.util.Base64.encodeToString(compressed, android.util.Base64.NO_WRAP)
                        cb.success(
                            mapOf(
                                "fileName" to (picked["fileName"] ?: "paper_report.jpg"),
                                "contentType" to "image/jpeg",
                                "dataBase64" to b64,
                                "nativeOcrText" to ""
                            )
                        )
                        return
                    }
                }

                // 3. Last-resort fallback if an OEM camera app returned inline bitmap only
                @Suppress("DEPRECATION")
                val thumbBmp = data?.extras?.get("data") as? Bitmap
                if (thumbBmp != null) {
                    val out = ByteArrayOutputStream()
                    thumbBmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
                    val b64 = android.util.Base64.encodeToString(out.toByteArray(), android.util.Base64.NO_WRAP)
                    cb.success(
                        mapOf(
                            "fileName" to "report_camera_${System.currentTimeMillis()}.jpg",
                            "contentType" to "image/jpeg",
                            "dataBase64" to b64,
                            "nativeOcrText" to ""
                        )
                    )
                    return
                }
                cb.success(null)
            } catch (_: Exception) {
                try { camFile?.delete() } catch (_: Exception) {}
                cb.success(null)
            }
        } else if (requestCode == REQ_CODE_VOICE_INPUT) {
            val cb = pendingVoiceInputResult
            pendingVoiceInputResult = null
            if (cb == null) return
            if (resultCode != RESULT_OK || data == null) {
                cb.success(null)
                return
            }
            try {
                val spoken = data
                    .getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                    ?.firstOrNull()
                    ?.trim()
                cb.success(if (spoken.isNullOrEmpty()) null else spoken)
            } catch (_: Exception) {
                cb.success(null)
            }
        }
    }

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
        resolvePendingLocations(null)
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
        ensureNotificationChannel()
        requestNotificationPermissionIfNeeded()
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
                "showLocalNotification" -> {
                    val id = (call.argument<String>("id") ?: "").trim()
                    val title = (call.argument<String>("title") ?: "").trim()
                    val body = (call.argument<String>("body") ?: "").trim()
                    val sound = call.argument<Boolean>("sound") ?: true
                    try {
                        result.success(showNativeNotification(id, title, body, sound))
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "getCurrentLocation" -> {
                    requestDeviceLocation(result)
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
                "pickChatFile", "pickChatFiles" -> {
                    val isMulti = call.method == "pickChatFiles"
                    pendingChatFileResult?.success(null)
                    pendingChatFileResult = result
                    pendingChatMultiMode = isMulti
                    try {
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, isMulti)
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "image/*",
                                    "application/pdf",
                                    "application/msword",
                                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                                    "application/vnd.ms-excel",
                                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                                    "text/csv"
                                )
                            )
                        }
                        startActivityForResult(intent, REQ_CODE_PICK_CHAT_FILE)
                    } catch (_: Exception) {
                        pendingChatFileResult = null
                        pendingChatMultiMode = false
                        result.success(if (isMulti) emptyList<Map<String, String>>() else null)
                    }
                }
                "pickReportImage" -> {
                    val preferCamera = call.argument<Boolean>("preferCamera") ?: false
                    pendingReportImageResult?.success(null)
                    try { pendingCameraCaptureFile?.delete() } catch (_: Exception) {}
                    pendingReportImageResult = result
                    pendingCameraCaptureFile = null
                    try {
                        if (preferCamera) {
                            val dir = File(cacheDir, "report_captures").apply { mkdirs() }
                            val capFile = File(dir, "report_cam_${System.currentTimeMillis()}.jpg")
                            capFile.createNewFile()
                            pendingCameraCaptureFile = capFile
                            val camUri = Uri.parse(
                                "content://${applicationContext.packageName}.cacheprovider/report_captures/${capFile.name}"
                            )
                            val camIntent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                                putExtra(MediaStore.EXTRA_OUTPUT, camUri)
                                clipData = ClipData.newRawUri("", camUri)
                                addFlags(
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                )
                            }
                            startActivityForResult(camIntent, REQ_CODE_PICK_REPORT_IMAGE)
                        } else {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/*"
                            }
                            startActivityForResult(intent, REQ_CODE_PICK_REPORT_IMAGE)
                        }
                    } catch (_: Exception) {
                        try { pendingCameraCaptureFile?.delete() } catch (_: Exception) {}
                        pendingCameraCaptureFile = null
                        pendingReportImageResult = null
                        result.success(null)
                    }
                }
                "startVoiceRecognition" -> {
                    val lang = (call.argument<String>("lang") ?: "vi").trim().lowercase()
                    val prompt = (call.argument<String>("prompt") ?: "").trim()
                    val allowLong = call.argument<Boolean>("allowLongSentence") ?: true
                    val bcp47 = when {
                        lang.startsWith("ja") -> "ja-JP"
                        lang.startsWith("en") -> "en-US"
                        else -> "vi-VN"
                    }
                    pendingVoiceInputResult?.success(null)
                    pendingVoiceInputResult = result
                    try {
                        val silenceMs = if (allowLong) 2800L else 1700L
                        val voiceIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(
                                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                            )
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, bcp47)
                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, bcp47)
                            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                            putExtra(
                                RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                                silenceMs
                            )
                            putExtra(
                                RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS,
                                silenceMs - 300L
                            )
                            if (allowLong) {
                                putExtra(
                                    RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS,
                                    4500L
                                )
                            }
                            if (prompt.isNotEmpty()) {
                                putExtra(RecognizerIntent.EXTRA_PROMPT, prompt)
                            }
                        }
                        startActivityForResult(voiceIntent, REQ_CODE_VOICE_INPUT)
                    } catch (_: Exception) {
                        pendingVoiceInputResult = null
                        result.success("__UNSUPPORTED__")
                    }
                }
                "stopVoiceRecognition" -> {
                    pendingVoiceInputResult?.success(null)
                    pendingVoiceInputResult = null
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}

/**
 * Zero-dependency built-in ContentProvider that exposes `cacheDir/report_captures/`
 * so Android Camera (`MediaStore.ACTION_IMAGE_CAPTURE` + `EXTRA_OUTPUT`) writes
 * full-resolution photos instead of blurry 120x160 thumbnails.
 */
class NoriCacheImageProvider : ContentProvider() {
    private fun resolveSafeFile(uri: Uri): File {
        val ctx = context ?: throw FileNotFoundException("Missing provider context")
        val fileName = uri.lastPathSegment?.replace(Regex("[^A-Za-z0-9._-]"), "_")
            ?: throw FileNotFoundException("Missing capture filename")
        val baseDir = File(ctx.cacheDir, "report_captures").apply { mkdirs() }
        val target = File(baseDir, fileName)
        if (!target.canonicalPath.startsWith(baseDir.canonicalPath)) {
            throw SecurityException("Invalid capture path")
        }
        return target
    }

    override fun onCreate(): Boolean = true

    override fun getType(uri: Uri): String = "image/jpeg"

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val file = resolveSafeFile(uri)
        if (mode.contains("w") && !file.exists()) {
            file.parentFile?.mkdirs()
            file.createNewFile()
        }
        val pfdMode = when {
            mode.contains("rw") -> ParcelFileDescriptor.MODE_READ_WRITE or ParcelFileDescriptor.MODE_CREATE
            mode.contains("w") -> ParcelFileDescriptor.MODE_WRITE_ONLY or ParcelFileDescriptor.MODE_CREATE or ParcelFileDescriptor.MODE_TRUNCATE
            else -> ParcelFileDescriptor.MODE_READ_ONLY
        }
        return ParcelFileDescriptor.open(file, pfdMode)
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor {
        val file = resolveSafeFile(uri)
        val cols = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val cursor = MatrixCursor(cols, 1)
        val row = cursor.newRow()
        for (col in cols) {
            when (col) {
                OpenableColumns.DISPLAY_NAME -> row.add(file.name)
                OpenableColumns.SIZE -> row.add(if (file.exists()) file.length() else 0L)
                else -> row.add(null)
            }
        }
        return cursor
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
        val file = resolveSafeFile(uri)
        return if (file.exists() && file.delete()) 1 else 0
    }

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?
    ): Int = 0
}
