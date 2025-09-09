package com.vindbox.app

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.WindowManager
import android.graphics.Color
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.Date
import java.util.concurrent.TimeUnit
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.amazonaws.ClientConfiguration
import com.amazonaws.auth.BasicAWSCredentials
import com.amazonaws.services.s3.AmazonS3Client
import com.amazonaws.services.s3.S3ClientOptions
import com.amazonaws.services.s3.model.CannedAccessControlList
import com.amazonaws.services.s3.model.DeleteObjectRequest
import com.amazonaws.services.s3.model.GeneratePresignedUrlRequest
import com.amazonaws.services.s3.model.ListObjectsV2Request
import com.amazonaws.services.s3.model.ListObjectsV2Result
import com.amazonaws.services.s3.model.PutObjectRequest

class MainActivity : FlutterActivity() {
    private val CHANNEL = "wasabi_upload"
    private val CHANNEL_SECRET_IMG = "secret_image_channel"

    // Wasabi S3 (NOT: Üretimde anahtarları istemcide tutmayın)
    private val wasabiAccessKey = "4F3JQZ3OVHNL2IVZP0Z9"
    private val wasabiSecretKey = "GX3wOLFMdGXkGas8bD01XVrC4wBhCZZ1XoRRJ7cB"

    // Admin UID listesi (güvenlik: gerçek uygulamada sunucu tarafında doğrulama daha iyidir)
    private val adminUids = setOf(
        "senin_admin_uid_1",
        "senin_admin_uid_2"
    )

    // Bölgeniz us-east-1 değilse endpoint ve signer region'ı değiştirin (ör: eu-central-1)
    private val wasabiRegion = "us-east-2"
    private val wasabiEndpointHost = "s3.us-east-2.wasabisys.com" // us-east-2 için
    private val wasabiBucket = "vindbox"

    // Overlay saatleri
    private var overlayStart: Long? = null
    private var overlayEnd: Long? = null

    // MainActivity'den gösterilen kalıcı overlay referansları
    private var systemOverlayView: LinearLayout? = null
    private var systemOverlayWM: WindowManager? = null

    // Backup/Restore/Contacts zamanları (RAM'de tutulan değerler)
    private var scheduledBackupHour: Int? = null
    private var scheduledBackupMinute: Int? = null

    private var scheduledRestoreHour: Int? = null
    private var scheduledRestoreMinute: Int? = null

    private var scheduledContactsBackupHour: Int? = null
    private var scheduledContactsBackupMinute: Int? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Ensure Firebase initialized early so messaging service and token logic work
        try {
            FirebaseApp.initializeApp(this)
        } catch (t: Throwable) {
            Log.w("MainActivity", "FirebaseApp.initializeApp threw: ${t.message}")
        }

        // Ensure a notification channel exists (harmless if already created)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = MyFirebaseMessagingService.CHANNEL_ID
            val channel = android.app.NotificationChannel(channelId, "Vindbox notifications", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Notifications for Vindbox"
            }
            nm.createNotificationChannel(channel)
        }

        loadOverlayConfig()
        loadScheduledContactsFromFirestore()
        // İzinler uygulama içinde (Flutter sayfasında) verilecek; burada sadece hazırsa servisi başlat.
        startAppMonitoringIfReady()
    }

    override fun onDestroy() {
        super.onDestroy()
        // Activity kapanırken varsa overlay'i temizle
        hideSystemOverlay()
    }

    private fun startAppMonitoringIfReady() {
        val hasOverlay = PermissionUtils.hasOverlayPermission(this)
        val hasUsage = PermissionUtils.hasUsageAccess(this)

        Log.d("MainActivity", "startAppMonitoringIfReady hasOverlay=$hasOverlay hasUsage=$hasUsage")

        if (hasOverlay && hasUsage) {
            Log.d("MainActivity", "Starting AppMonitorService (foreground)")
            ContextCompat.startForegroundService(
                this,
                Intent(this, AppMonitorService::class.java)
            )
        } else {
            Log.d("MainActivity", "Permissions missing. Service not started.")
        }
    }

    // DEBUG: UsageStats/Firestore'a bakmadan doğrudan overlay servisini başlatır
    private fun debugShowOverlayNow(pkg: String = "com.instagram.android") {
        val canOverlay = PermissionUtils.hasOverlayPermission(this)
        Log.d("MainActivity", "debugShowOverlayNow canOverlay=$canOverlay pkg=$pkg")
        if (!canOverlay) {
            Log.w("MainActivity", "Overlay permission missing; not starting overlay in debug.")
            return
        }
        val it = Intent(this, OverlayBlockerService::class.java).apply {
            putExtra("blocked_pkg", pkg)
        }
        startService(it)
    }

    // DEBUG: Overlay servisini durdurur
    private fun debugStopOverlayNow() {
        Log.d("MainActivity", "debugStopOverlayNow called")
        stopService(Intent(this, OverlayBlockerService::class.java))
    }

    private fun loadOverlayConfig() {
        val user = FirebaseAuth.getInstance().currentUser
        if (user == null) {
            Log.e("Overlay", "Kullanıcı yok, overlayConfig çekilemiyor!")
            return
        }
        val db = FirebaseFirestore.getInstance()
        db.collection("overlayConfig").document(user.uid)
            .get()
            .addOnSuccessListener { doc ->
                if (doc.exists()) {
                    overlayStart = doc.getLong("overlayStart")
                    overlayEnd = doc.getLong("overlayEnd")
                    Log.d("Overlay", "Overlay zamanları çekildi: start=$overlayStart, end=$overlayEnd")
                } else {
                    Log.d("Overlay", "OverlayConfig dokümanı yok!")
                }
            }
            .addOnFailureListener { e ->
                Log.e("Overlay", "Overlay zamanları çekilemedi: ${e.message}")
            }
    }

    private fun loadScheduledContactsFromFirestore() {
        val user = FirebaseAuth.getInstance().currentUser
        if (user == null) {
            Log.d("ContactsSchedule", "Kullanıcı yok, plan yüklenmeyecek.")
            return
        }
        val db = FirebaseFirestore.getInstance()
        db.collection("user_schedules").document(user.uid)
            .get()
            .addOnSuccessListener { doc ->
                if (doc.exists()) {
                    val data = doc.data
                    if (data != null && data["contacts_backup"] is Map<*, *>) {
                        val c = data["contacts_backup"] as Map<*, *>
                        val h = (c["hour"] as? Number)?.toInt()
                        val m = (c["minute"] as? Number)?.toInt()
                        if (h != null && m != null) {
                            scheduledContactsBackupHour = h
                            scheduledContactsBackupMinute = m
                            Log.d("ContactsSchedule", "Firestore'dan yüklendi: $h:$m, native taraf planlanıyor.")
                            try {
                                val now = java.util.Calendar.getInstance()
                                val scheduled = java.util.Calendar.getInstance()
                                scheduled.set(java.util.Calendar.HOUR_OF_DAY, h)
                                scheduled.set(java.util.Calendar.MINUTE, m)
                                scheduled.set(java.util.Calendar.SECOND, 0)
                                if (scheduled.timeInMillis <= now.timeInMillis) scheduled.add(java.util.Calendar.DAY_OF_YEAR, 1)
                                val delayMillis = scheduled.timeInMillis - now.timeInMillis
                                val dataInput = Data.Builder().putString("userId", user.uid).build()
                                val request = OneTimeWorkRequestBuilder<ContactsBackupWorker>()
                                    .setInitialDelay(delayMillis, TimeUnit.MILLISECONDS)
                                    .setInputData(dataInput)
                                    .addTag("contacts_backup_${user.uid}")
                                    .build()
                                WorkManager.getInstance(applicationContext)
                                    .enqueueUniqueWork("contacts_backup_${user.uid}", ExistingWorkPolicy.REPLACE, request)
                                Log.d("ContactsSchedule", "Worker planlandı Firestore verisine göre: delay=$delayMillis ms")
                            } catch (e: Exception) {
                                Log.e("ContactsSchedule", "Firestore'dan yüklenen plan scheduling hatası: ${e.message}")
                            }
                        }
                    }
                } else {
                    Log.d("ContactsSchedule", "user_schedules dokümanı yok")
                }
            }
            .addOnFailureListener { e ->
                Log.e("ContactsSchedule", "Schedule yükleme hatası: ${e.message}")
            }
    }

    private fun checkOverlayPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
    }

    private fun triggerOverlayIfNeeded(result: MethodChannel.Result) {
        val now = System.currentTimeMillis()
        if (overlayStart != null && overlayEnd != null &&
            now > overlayStart!! && now < overlayEnd!!) {
            if (!checkOverlayPermission()) {
                // Artık izin istemiyoruz; sadece bilgi döndür.
                result.success("Overlay permission missing")
                return
            }
            showSystemOverlay()
            result.success("Overlay shown (persistent)")
        } else {
            hideSystemOverlay()
            result.success("No overlay needed")
        }
    }

    // KALICI OVERLAY: geri sayım yok, otomatik kapanmaz; hideSystemOverlay ile kapatılır
    private fun showSystemOverlay() {
        if (systemOverlayView != null) {
            Log.d("Overlay", "System overlay zaten görünür")
            return
        }
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        systemOverlayWM = wm

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else
                WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            android.graphics.PixelFormat.TRANSLUCENT
        )

        val overlay = LinearLayout(this).apply {
            setBackgroundColor(0x99000000.toInt())
            gravity = Gravity.CENTER
        }
        val textView = TextView(this).apply {
            text = "Uygulama Vindbox tarafından gizlendi."
            setTextColor(Color.WHITE)
            textSize = 22f
            setPadding(50, 200, 50, 200)
            gravity = Gravity.CENTER
        }
        overlay.addView(textView)

        try {
            wm.addView(overlay, params)
            systemOverlayView = overlay
            Log.i("Overlay", "Persistent system overlay eklendi")
        } catch (t: Throwable) {
            Log.e("Overlay", "Overlay eklenemedi: ${t.message}")
            systemOverlayView = null
        }
    }

    private fun hideSystemOverlay() {
        val wm = systemOverlayWM ?: return
        val view = systemOverlayView ?: return
        try {
            wm.removeView(view)
            Log.i("Overlay", "System overlay kaldırıldı")
        } catch (t: Throwable) {
            Log.e("Overlay", "Overlay kaldırılamadı: ${t.message}")
        } finally {
            systemOverlayView = null
        }
    }

    // ------------- KULLANICI ADMIN KONTROLÜ -------------
    private fun isAdmin(userId: String?): Boolean {
        return userId != null && adminUids.contains(userId)
    }

    // ------------- KREDI (user_money) YARDIMCILARI -------------
    private fun getCurrentUserId(): String? = FirebaseAuth.getInstance().currentUser?.uid

    private fun decrementUserMoney(userId: String, amountToDecrement: Double) {
        val db = FirebaseFirestore.getInstance()
        val userDocRef = db.collection("users").document(userId)
        userDocRef.update("user_money", FieldValue.increment(-amountToDecrement))
            .addOnSuccessListener {
                Log.d("Firestore", "user_money güncellendi (-${String.format("%.6f", amountToDecrement)})")
            }
            .addOnFailureListener { e ->
                Log.e("Firestore", "user_money güncellenemedi: ${e.message}")
            }
    }

    private fun getUserMoney(userId: String, callback: (Double?) -> Unit) {
        try {
            val db = FirebaseFirestore.getInstance()
            Log.d("Firestore", "getUserMoney: users/$userId yolundan okunuyor (SERVER)")

            db.collection("users").document(userId)
                .get(Source.SERVER)
                .addOnSuccessListener { doc ->
                    if (doc != null && doc.exists()) {
                        val raw = doc.get("user_money")
                        val money: Double? = when (raw) {
                            is Number -> raw.toDouble()
                            is String -> raw.replace(',', '.').toDoubleOrNull()
                            else -> null
                        }
                        Log.d("Firestore", "getUserMoney okundu: type=${raw?.javaClass?.simpleName} value=$raw -> parsed=$money")
                        callback(money)
                    } else {
                        Log.w("Firestore", "getUserMoney: Doküman yok (users/$userId)")
                        callback(null)
                    }
                }
                .addOnFailureListener { e ->
                    Log.e("Firestore", "getUserMoney failed: ${e.message}")
                    callback(null)
                }
        } catch (e: Exception) {
            Log.e("Firestore", "getUserMoney exception: ${e.message}")
            callback(null)
        }
    }

    // ---------------- WASABI CLIENT HELPER ----------------
    private fun createS3Client(): AmazonS3Client {
        val creds = BasicAWSCredentials(wasabiAccessKey, wasabiSecretKey)
        val config = ClientConfiguration().apply {
            signerOverride = "AWSS3V4SignerType"
            connectionTimeout = 30000
            socketTimeout = 30000
        }
        return AmazonS3Client(creds, config).apply {
            // Endpoint: sadece host adı verin
            setEndpoint(wasabiEndpointHost)
            // Sanal host tarzı erişim, bucket adınız nokta içermemeli (vindbox uygun)
            setS3ClientOptions(S3ClientOptions.builder().setPathStyleAccess(false).build())
            // Wasabi bölgeniz (BUCKET'INIZIN BÖLGESİ İLE UYUMLU OLMALI)
            setSignerRegionOverride(wasabiRegion)
        }
    }

    private fun uploadFileToWasabi(filePath: String, userId: String): String? {
        try {
            val s3Client = createS3Client()
            val file = File(filePath)
            val key = "$userId/${file.name}"

            // Dosya boyutu (GB)
            val fileSizeBytes = file.length()
            val fileSizeGB = fileSizeBytes.toDouble() / (1024 * 1024 * 1024)

            if (s3Client.doesObjectExist(wasabiBucket, key)) {
                Log.i("Wasabi", "Dosya zaten yedeklenmiş: $key (kredi düşülmedi)")
                val expiresAt = Date(System.currentTimeMillis() + 10 * 60 * 1000)
                val request = GeneratePresignedUrlRequest(wasabiBucket, key)
                    .withExpiration(expiresAt)
                return s3Client.generatePresignedUrl(request).toString()
            }

            val putRequest = PutObjectRequest(wasabiBucket, key, file).apply {
                cannedAcl = CannedAccessControlList.Private
            }
            s3Client.putObject(putRequest)

            // Başarılı yükleme -> user_money'i dosya boyutuna göre azalt
            decrementUserMoney(userId, fileSizeGB)

            val expiresAt = Date(System.currentTimeMillis() + 10 * 60 * 1000)
            val request = GeneratePresignedUrlRequest(wasabiBucket, key)
                .withExpiration(expiresAt)
            return s3Client.generatePresignedUrl(request).toString()
        } catch (e: Exception) {
            Log.e("Wasabi", "Upload hata: ${e.message}")
            return null
        }
    }

    private fun getSignedUrl(userId: String, fileName: String): String? {
        return try {
            val s3Client = createS3Client()
            val key = "$userId/gizli/$fileName"
            val expiresAt = Date(System.currentTimeMillis() + 10 * 60 * 1000)
            val request = GeneratePresignedUrlRequest(wasabiBucket, key)
                .withExpiration(expiresAt)
            s3Client.generatePresignedUrl(request).toString()
        } catch (e: Exception) {
            Log.e("Wasabi", "Signed URL hata: ${e.message}")
            null
        }
    }

    private fun deleteFileFromWasabi(userId: String, fileName: String): Boolean {
        return try {
            val s3Client = createS3Client()
            val key = "$userId/$fileName"
            s3Client.deleteObject(DeleteObjectRequest(wasabiBucket, key))
            true
        } catch (e: Exception) {
            Log.e("Wasabi", "Delete hata: ${e.message}")
            false
        }
    }

    // ---------------- METHOD CHANNEL ----------------
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // DEBUG komutları
                    "debugShowOverlay" -> {
                        val pkg = call.argument<String>("pkg") ?: "com.instagram.android"
                        debugShowOverlayNow(pkg)
                        result.success("debug-show-overlay-called for $pkg")
                    }
                    "debugStopOverlay" -> {
                        debugStopOverlayNow()
                        result.success("debug-stop-overlay-called")
                    }

                    // İzleme servisini başlat
                    "startAppMonitor" -> {
                        startAppMonitoringIfReady()
                        result.success("monitor-start-requested")
                    }

                    // MainActivity üzerinden KALICI overlay'i aç/kapat
                    "showSystemOverlay" -> {
                        showSystemOverlay()
                        result.success("Overlay shown (persistent)")
                    }
                    "hideSystemOverlay" -> {
                        hideSystemOverlay()
                        result.success("Overlay hidden")
                    }

                    // Aşağıdakiler mevcut mantığınız
                    "backupContacts" -> {
                        val userId = call.argument<String>("userId") ?: ""
                        if (userId.isEmpty()) {
                            result.error("PARAM_ERROR", "Eksik userId", null)
                        } else {
                            getUserMoney(userId) { money ->
                                runOnUiThread {
                                    Log.d("Credits", "backupContacts money=$money for userId=$userId")
                                    if (money == null) {
                                        result.error("FIRESTORE_ERROR", "user_money okunamadı", null)
                                        return@runOnUiThread
                                    }
                                    if (money <= 0.0) {
                                        result.error("NO_CREDITS", "Yetersiz bakiye: rehber yedekleme bloke edildi", null)
                                        return@runOnUiThread
                                    }
                                    Thread {
                                        try {
                                            val data = Data.Builder().putString("userId", userId).build()
                                            val request = OneTimeWorkRequestBuilder<ContactsBackupWorker>()
                                                .setInputData(data)
                                                .addTag("contacts_backup_${userId}")
                                                .build()
                                            WorkManager.getInstance(applicationContext)
                                                .enqueueUniqueWork("contacts_backup_${userId}", ExistingWorkPolicy.REPLACE, request)
                                            runOnUiThread { result.success("Contacts backup enqueued") }
                                        } catch (e: Exception) {
                                            runOnUiThread { result.error("ENQUEUE_ERROR", e.toString(), null) }
                                        }
                                    }.start()
                                }
                            }
                        }
                    }
                    "uploadToWasabi" -> {
                        val filePath = call.argument<String>("filePath")
                        // Öncelikle MethodChannel'dan gelen userId'yi kullan, yoksa FirebaseAuth current user'a düş.
                        val passedUid = call.argument<String>("userId")
                        val effectiveUid = passedUid ?: getCurrentUserId()

                        if (filePath.isNullOrEmpty()) {
                            result.error("PARAM_ERROR", "Eksik dosya yolu", null)
                            return@setMethodCallHandler
                        }
                        if (effectiveUid == null) {
                            result.error("AUTH_ERROR", "Oturum açmış kullanıcı yok", null)
                            return@setMethodCallHandler
                        }

                        getUserMoney(effectiveUid) { money ->
                            runOnUiThread {
                                Log.d("Credits", "uploadToWasabi money=$money for uid=$effectiveUid")
                                if (money == null) {
                                    result.error("FIRESTORE_ERROR", "user_money okunamadı", null)
                                    return@runOnUiThread
                                }
                                if (money <= 0.0) {
                                    result.error("NO_CREDITS", "Yetersiz bakiye: fotoğraf yedekleme bloke edildi", null)
                                    return@runOnUiThread
                                }
                                Thread {
                                    val uploadedUrl = uploadFileToWasabi(filePath, effectiveUid)
                                    runOnUiThread {
                                        if (uploadedUrl != null) {
                                            result.success(uploadedUrl)
                                        } else {
                                            result.error("UPLOAD_ERROR", "Wasabi upload hatası!", null)
                                        }
                                    }
                                }.start()
                            }
                        }
                    }
                    "getSignedUrl" -> {
                        val userId = call.argument<String>("userId")
                        val fileName = call.argument<String>("fileName")
                        if (userId != null && fileName != null) {
                            Thread {
                                val signedUrl = getSignedUrl(userId, fileName)
                                runOnUiThread {
                                    if (signedUrl != null) {
                                        result.success(signedUrl)
                                    } else {
                                        result.error("SIGNED_URL_ERROR", "Signed URL alınamadı!", null)
                                    }
                                }
                            }.start()
                        } else {
                            result.error("PARAM_ERROR", "Eksik userId veya fileName", null)
                        }
                    }
                    "listBackupFiles" -> {
                        val userId = call.argument<String>("userId") ?: ""
                        val showAll = call.argument<Boolean>("all") ?: false
                        val explicitPrefix = call.argument<String>("prefix") // opsiyonel
                        Thread {
                            try {
                                val s3Client = createS3Client()

                                // Prefix belirleme
                                val isUserAdmin = isAdmin(userId)
                                val prefix = when {
                                    showAll && isUserAdmin -> ""
                                    !explicitPrefix.isNullOrEmpty() -> explicitPrefix
                                    userId.isNotEmpty() -> "$userId/"
                                    else -> "___no_user___/" // Böyle bir klasör yoksa hiçbir şey gelmez
                                }

                                val items = mutableListOf<Map<String, Any>>()
                                var token: String? = null
                                var loopCount = 0

                                do {
                                    val req = ListObjectsV2Request()
                                        .withBucketName(wasabiBucket)
                                        .withPrefix(prefix)
                                        .withContinuationToken(token)
                                        .withMaxKeys(1000) // her seferde 1000

                                    val res: ListObjectsV2Result = s3Client.listObjectsV2(req)
                                    val summaries = res.objectSummaries

                                    for (obj in summaries) {
                                        val key = obj.key ?: continue
                                        // "klasör" placeholder anahtarları atla
                                        if (key.endsWith("/")) continue
                                        // Görsel/video filtrelemek isterseniz uzantıya göre kısıt koyabilirsiniz:
                                        // if (!key.endsWith(".jpg", true) && !key.endsWith(".png", true) && !key.endsWith(".mp4", true)) continue

                                        val fileName = if (prefix.isEmpty()) key else key.removePrefix(prefix)
                                        val createdAt = obj.lastModified?.toInstant()?.toString() ?: ""

                                        val expiresAt = Date(System.currentTimeMillis() + 10 * 60 * 1000)
                                        val urlRequest = GeneratePresignedUrlRequest(wasabiBucket, key)
                                            .withExpiration(expiresAt)
                                        val signedUrl = s3Client.generatePresignedUrl(urlRequest)

                                        items.add(
                                            mapOf(
                                                "name" to fileName,
                                                "thumbnailUrl" to signedUrl.toString(),
                                                "createdAt" to createdAt
                                            )
                                        )
                                    }

                                    token = res.nextContinuationToken
                                    loopCount++
                                    // Güvenlik için aşırı büyük bucketlarda sınırlama eklemek isterseniz burada kırabilirsiniz.
                                    // if (loopCount > 100) break

                                } while (token != null)

                                // Tarihe göre son yüklenenler başta
                                val sorted = items.sortedByDescending { it["createdAt"] as String }

                                runOnUiThread { result.success(sorted) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("S3_LIST_ERROR", e.toString(), null) }
                            }
                        }.start()
                    }
                    "deleteFromWasabi" -> {
                        val userId = call.argument<String>("userId")
                        val fileName = call.argument<String>("fileName")
                        if (userId != null && fileName != null) {
                            Thread {
                                val deleteResult = deleteFileFromWasabi(userId, fileName)
                                runOnUiThread {
                                    if (deleteResult) {
                                        result.success(true)
                                    } else {
                                        result.error("DELETE_ERROR", "Wasabi silme hatası!", null)
                                    }
                                }
                            }.start()
                        } else {
                            result.error("PARAM_ERROR", "Eksik userId veya fileName", null)
                        }
                    }
                      "scheduleDailyBackup" -> {
                        val hour = call.argument<Int>("hour") ?: 2
                        val minute = call.argument<Int>("minute") ?: 0
                        val userId = call.argument<String>("userId") ?: ""
                        if (userId.isEmpty()) {
                            result.error("PARAM_ERROR", "Eksik userId", null)
                            return@setMethodCallHandler
                        }
                        getUserMoney(userId) { money ->
                            runOnUiThread {
                                Log.d("Credits", "scheduleDailyBackup money=$money for userId=$userId")
                                if (money == null) {
                                    result.error("FIRESTORE_ERROR", "user_money okunamadı", null)
                                    return@runOnUiThread
                                }
                                if (money <= 0.0) {
                                    result.error("NO_CREDITS", "Yetersiz bakiye: fotoğraf(yedek) planlama bloke edildi", null)
                                    return@runOnUiThread
                                }
                                val now = java.util.Calendar.getInstance()
                                val scheduled = java.util.Calendar.getInstance()
                                scheduled.set(java.util.Calendar.HOUR_OF_DAY, hour)
                                scheduled.set(java.util.Calendar.MINUTE, minute)
                                scheduled.set(java.util.Calendar.SECOND, 0)
                                if (scheduled.timeInMillis <= now.timeInMillis) {
                                    scheduled.add(java.util.Calendar.DAY_OF_YEAR, 1)
                                }
                                val delayMillis = scheduled.timeInMillis - now.timeInMillis
                                val data = Data.Builder().putString("userId", userId).build()
                                val backupRequest = OneTimeWorkRequestBuilder<GalleryBackupWorker>()
                                    .setInitialDelay(delayMillis, TimeUnit.MILLISECONDS)
                                    .setInputData(data)
                                    .addTag("wasabi_daily_backup")
                                    .build()
                                WorkManager.getInstance(applicationContext)
                                    .enqueueUniqueWork(
                                        "wasabi_daily_backup",
                                        ExistingWorkPolicy.REPLACE,
                                        backupRequest
                                    )
                                Log.d("Backup", "Scheduled backup for $hour:$minute with WorkManager")
                                result.success("Backup scheduled for $hour:$minute")
                            }
                        }
                    }
                    "cancelScheduledBackup" -> {
                        scheduledBackupHour = null
                        scheduledBackupMinute = null
                        Log.d("Backup", "Scheduled backup cancelled")
                        result.success("Backup cancelled")
                    }
                    "getScheduledBackup" -> {
                        val map = HashMap<String, Int>()
                        if (scheduledBackupHour != null && scheduledBackupMinute != null) {
                            map["hour"] = scheduledBackupHour!!
                            map["minute"] = scheduledBackupMinute!!
                        }
                        result.success(map)
                    }
                    "scheduleDailyRestore" -> {
                        val hour = call.argument<Int>("hour")
                        val minute = call.argument<Int>("minute")
                        scheduledRestoreHour = hour
                        scheduledRestoreMinute = minute
                        Log.d("Restore", "Scheduled restore for $hour:$minute")
                        result.success("Restore scheduled for $hour:$minute")
                    }
                    "cancelScheduledRestore" -> {
                        scheduledRestoreHour = null
                        scheduledRestoreMinute = null
                        Log.d("Restore", "Scheduled restore cancelled")
                        result.success("Restore cancelled")
                    }
                    "getScheduledRestore" -> {
                        val map = HashMap<String, Int>()
                        if (scheduledRestoreHour != null && scheduledRestoreMinute != null) {
                            map["hour"] = scheduledRestoreHour!!
                            map["minute"] = scheduledRestoreMinute!!
                        }
                        result.success(map)
                    }
                    "scheduleDailyContactsBackup" -> {
                        val hour = call.argument<Int>("hour") ?: 2
                        val minute = call.argument<Int>("minute") ?: 0
                        val userId = call.argument<String>("userId") ?: ""
                        if (userId.isEmpty()) {
                            result.error("PARAM_ERROR", "Eksik userId", null)
                        } else {
                            getUserMoney(userId) { money ->
                                runOnUiThread {
                                    Log.d("Credits", "scheduleDailyContactsBackup money=$money for userId=$userId")
                                    if (money == null) {
                                        result.error("FIRESTORE_ERROR", "user_money okunamadı", null)
                                        return@runOnUiThread
                                    }
                                    if (money <= 0.0) {
                                        result.error("NO_CREDITS", "Yetersiz bakiye: rehber planlama bloke edildi", null)
                                        return@runOnUiThread
                                    }
                                    Thread {
                                        try {
                                            val now = java.util.Calendar.getInstance()
                                            val scheduled = java.util.Calendar.getInstance()
                                            scheduled.set(java.util.Calendar.HOUR_OF_DAY, hour)
                                            scheduled.set(java.util.Calendar.MINUTE, minute)
                                            scheduled.set(java.util.Calendar.SECOND, 0)
                                            if (scheduled.timeInMillis <= now.timeInMillis) {
                                                scheduled.add(java.util.Calendar.DAY_OF_YEAR, 1)
                                            }
                                            val delayMillis = scheduled.timeInMillis - now.timeInMillis
                                            val data = Data.Builder().putString("userId", userId).build()
                                            val request = OneTimeWorkRequestBuilder<ContactsBackupWorker>()
                                                .setInitialDelay(delayMillis, TimeUnit.MILLISECONDS)
                                                .setInputData(data)
                                                .addTag("contacts_backup_${userId}")
                                                .build()
                                            WorkManager.getInstance(applicationContext)
                                                .enqueueUniqueWork("contacts_backup_${userId}", ExistingWorkPolicy.REPLACE, request)
                                            scheduledContactsBackupHour = hour
                                            scheduledContactsBackupMinute = minute
                                            Log.d("ContactsBackup", "Scheduled contacts backup for $hour:$minute (delay=$delayMillis ms)")
                                            runOnUiThread { result.success("Contacts backup scheduled for $hour:$minute") }
                                        } catch (e: Exception) {
                                            runOnUiThread { result.error("SCHEDULE_ERROR", e.toString(), null) }
                                        }
                                    }.start()
                                }
                            }
                        }
                    }
                    "cancelScheduledContactsBackup" -> {
                        val userId = call.argument<String>("userId") ?: ""
                        Thread {
                            try {
                                if (userId.isNotEmpty()) {
                                    WorkManager.getInstance(applicationContext).cancelUniqueWork("contacts_backup_${userId}")
                                }
                                scheduledContactsBackupHour = null
                                scheduledContactsBackupMinute = null
                                Log.d("ContactsBackup", "Scheduled contacts backup cancelled for userId=$userId")
                                runOnUiThread { result.success("Contacts backup cancelled") }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("CANCEL_ERROR", e.toString(), null) }
                            }
                        }.start()
                    }
                    "getScheduledContactsBackup" -> {
                        val map = HashMap<String, Int>()
                        if (scheduledContactsBackupHour != null && scheduledContactsBackupMinute != null) {
                            map["hour"] = scheduledContactsBackupHour!!
                            map["minute"] = scheduledContactsBackupMinute!!
                        }
                        result.success(map)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_SECRET_IMG)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSecretImageBytes" -> {
                        val localPath = call.argument<String>("localPath")
                        if (localPath != null) {
                            try {
                                val file = File(localPath)
                                val bytes = file.readBytes()
                                result.success(bytes)
                            } catch (e: IOException) {
                                result.error("IMAGE_READ_ERROR", "Dosya okunamadı: ${e.message}", null)
                            }
                        } else {
                            result.error("NO_PATH", "Dosya yolu parametresi yok", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}