package com.vindbox.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration

class AppMonitorService : Service() {

    private val TAG = "AppMonitorService"
    private val monitoredApps = setOf("com.instagram.android", "com.whatsapp")

    private var overlayVisible = false
    private var lastBlockedPkg: String? = null

    private var firestoreListenerRegistration: ListenerRegistration? = null
    private var userId: String? = null
    private val appOverlayTimes: MutableMap<String, Pair<Long?, Long?>> = mutableMapOf()

    private lateinit var handler: Handler
    private var pollRunnable: Runnable? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        handler = Handler(Looper.getMainLooper())
        startAsForeground()
        resolveUserId()
        listenOverlayTimesFromFirebase()
        startPolling()
        Log.i(TAG, "Service created and polling started")
    }

    override fun onDestroy() {
        super.onDestroy()
        pollRunnable?.let { handler.removeCallbacks(it) }
        firestoreListenerRegistration?.remove()
        firestoreListenerRegistration = null
        ensureOverlayStopped()
        Log.i(TAG, "Service destroyed")
    }

    private fun startAsForeground() {
        val channelId = "monitor_channel"
        val channelName = "Uygulama İzleme"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val chan = NotificationChannel(channelId, channelName, NotificationManager.IMPORTANCE_LOW)
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(chan)
            val notif = Notification.Builder(this, channelId)
                .setContentTitle("Odak izleme aktif")
                .setContentText("Ön plan uygulaması izleniyor")
                .setSmallIcon(android.R.drawable.ic_menu_view)
                .build()
            startForeground(1001, notif)
        } else {
            val notif = Notification.Builder(this)
                .setContentTitle("Odak izleme aktif")
                .setContentText("Ön plan uygulaması izleniyor")
                .setSmallIcon(android.R.drawable.ic_menu_view)
                .build()
            startForeground(1001, notif)
        }
    }

    private fun resolveUserId() {
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val anyUserId = prefs.all["flutter.userId"]
        userId = when (anyUserId) {
            is String -> anyUserId
            is Long -> anyUserId.toString()
            is Int -> anyUserId.toString()
            else -> null
        }
        Log.d(TAG, "User ID: $userId")
    }

    private fun listenOverlayTimesFromFirebase() {
        val uid = userId ?: run {
            Log.w(TAG, "No userId, Firestore listener not attached")
            appOverlayTimes.clear()
            firestoreListenerRegistration?.remove()
            firestoreListenerRegistration = null
            return
        }
        val firestore = FirebaseFirestore.getInstance()
        firestoreListenerRegistration?.remove()
        firestoreListenerRegistration = firestore.collection("overlayConfig")
            .document(uid)
            .collection("apps")
            .addSnapshotListener { snapshots, error ->
                if (error != null) {
                    Log.e(TAG, "Firestore overlayConfig error: ${error.message}")
                    appOverlayTimes.clear()
                    return@addSnapshotListener
                }
                appOverlayTimes.clear()
                if (snapshots != null) {
                    for (doc in snapshots.documents) {
                        val pkg = doc.id
                        val start = doc.getLong("overlayStart")
                        val end = doc.getLong("overlayEnd")
                        appOverlayTimes[pkg] = Pair(start, end)
                        Log.d(TAG, "Times for $pkg: start=$start end=$end")
                    }
                } else {
                    Log.w(TAG, "overlayConfig apps collection missing")
                }
            }
    }

    private fun startPolling() {
        pollRunnable = object : Runnable {
            override fun run() {
                try {
                    val hasUsage = PermissionUtils.hasUsageAccess(this@AppMonitorService)
                    val hasOverlay = Settings.canDrawOverlays(this@AppMonitorService)
                    Log.v(TAG, "tick: hasUsage=$hasUsage hasOverlay=$hasOverlay overlayVisible=$overlayVisible lastBlocked=$lastBlockedPkg")

                    // Overlay izni yoksa mutlaka kapat
                    if (!hasOverlay) {
                        ensureOverlayStopped()
                        // Kullanıcıyı rahatsız etmemek için sürekli toast göstermeyin
                    }

                    // Yalnızca usage erişimi varsa ön plan paketini güncelle
                    if (hasUsage) {
                        val topPkg = getTopAppPackage()
                        Log.v(TAG, "Top package: $topPkg")
                        if (topPkg != null) {
                            handleForegroundPackage(topPkg)
                        }
                        // topPkg null ise overlay durumuna dokunma (persist et)
                    } else {
                        // Usage erişimi yoksa mevcut overlay'i koru (kapatma)
                        Log.v(TAG, "Usage access not granted; keeping current overlay state")
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Polling error", e)
                } finally {
                    handler.postDelayed(this, 1000L)
                }
            }
        }
        handler.post(pollRunnable!!)
    }

    // Son 3 sn içindeki en son foreground olayı bul (daha stabil)
    private fun getTopAppPackage(): String? {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val now = System.currentTimeMillis()
        val events = usm.queryEvents(now - 3000L, now)
        val event = UsageEvents.Event()
        var topPackage: String? = null
        var latestTs = 0L

        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val isFg =
                event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND ||
                (Build.VERSION.SDK_INT >= 29 && event.eventType == UsageEvents.Event.ACTIVITY_RESUMED)
            if (isFg && event.timeStamp >= latestTs) {
                latestTs = event.timeStamp
                topPackage = event.packageName
            }
        }
        return topPackage
    }

    private fun isOverlayTimeFor(pkg: String): Boolean {
        val pair = appOverlayTimes[pkg] ?: return false
        val start = pair.first
        val end = pair.second
        val now = System.currentTimeMillis()
        val res = (start != null && end != null && now in start..end)
        Log.v(TAG, "isOverlayTimeFor($pkg)=$res now=$now start=$start end=$end")
        return res
    }

    // Kural: Overlay sadece izlnenen uygulama dışına çıkıldığında kapanır.
    // - İzlenen uygulamaya girildiğinde ve zaman uygunsa başlatılır.
    // - Başladıktan sonra zaman penceresi bitse bile kullanıcı o uygulamadayken overlay açık kalır.
    // - Farklı bir uygulamaya geçince (veya izlenmeyen bir paket öne gelince) kapatılır.
    private fun handleForegroundPackage(pkg: String) {
        val isMonitored = monitoredApps.contains(pkg)

        // İzlenmeyen bir uygulamaya geçildiyse overlay'i kapat
        if (!isMonitored) {
            if (overlayVisible) {
                Log.i(TAG, "Foreground switched to non-monitored app ($pkg). Stopping overlay.")
                ensureOverlayStopped()
            }
            return
        }

        // Eğer zaten aynı paket için overlay görünüyorsa dokunma (zaman kontrolü yapma)
        if (overlayVisible && lastBlockedPkg == pkg) {
            Log.v(TAG, "Overlay already visible for $pkg; keep it on.")
            return
        }

        // Eğer görünür ama farklı paket için açıksa önce kapat
        if (overlayVisible && lastBlockedPkg != pkg) {
            Log.i(TAG, "Switching monitored app from $lastBlockedPkg to $pkg, restarting overlay.")
            ensureOverlayStopped()
        }

        // Bu noktada ya overlay kapalı ya da paket değişti. Başlatma kararı: sadece zaman uygunsa başlat.
        val canDraw = Settings.canDrawOverlays(this)
        if (!canDraw) {
            Toast.makeText(this, "Lütfen 'Diğer uygulamaların üstünde göster' iznini verin.", Toast.LENGTH_LONG).show()
            return
        }

        val allowedByTime = isOverlayTimeFor(pkg)
        if (allowedByTime) {
            Log.i(TAG, "Starting overlay for $pkg (time allowed).")
            val overlayIntent = Intent(this, OverlayBlockerService::class.java).apply {
                putExtra("blocked_pkg", pkg)
            }
            startService(overlayIntent)
            overlayVisible = true
            lastBlockedPkg = pkg
        } else {
            // Zaman uygun değilse başlatma; ancak eğer daha önce başlatılmışsa yukarıdaki return bunu koruyordu.
            Log.v(TAG, "Time window not active for $pkg; not starting overlay.")
        }
    }

    private fun ensureOverlayStopped() {
        if (overlayVisible) {
            Log.i(TAG, "Stopping overlay")
            stopService(Intent(this, OverlayBlockerService::class.java))
            overlayVisible = false
            lastBlockedPkg = null
        }
    }
}