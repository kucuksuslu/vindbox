package com.vindbox.app

import android.app.Service
import android.content.Intent
import android.graphics.PixelFormat
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.WindowManager
import android.widget.TextView

class OverlayBlockerService : Service() {
    private var overlayView: View? = null
    private var windowManager: WindowManager? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        Log.d("OverlayBlockerService", "onCreate")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val blockedPkg = intent?.getStringExtra("blocked_pkg") ?: ""
        Log.d("OverlayBlockerService", "onStartCommand blocked_pkg=$blockedPkg")

        if (overlayView != null) {
            overlayView?.findViewById<TextView>(R.id.overlayText)?.text = messageFor(blockedPkg)
            return START_NOT_STICKY
        }

        val inflater = LayoutInflater.from(this)
        overlayView = inflater.inflate(R.layout.overlay_blocker_layout, null)
        overlayView?.findViewById<TextView>(R.id.overlayText)?.text = messageFor(blockedPkg)

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            WindowManager.LayoutParams.TYPE_PHONE

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_INSET_DECOR,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.CENTER
        }

        try {
            windowManager?.addView(overlayView, params)
            Log.i("OverlayBlockerService", "Overlay added (persistent, no close button)")
        } catch (t: Throwable) {
            Log.e("OverlayBlockerService", "addView failed: ${t.javaClass.simpleName}: ${t.message}")
            stopSelf()
        }

        return START_NOT_STICKY
    }

    private fun messageFor(pkg: String): String = when (pkg) {
        "com.instagram.android" -> "Instagram, Vindbox tarafından gizlendi."
        "com.whatsapp" -> "WhatsApp, Vindbox tarafından gizlendi."
        else -> "Uygulama Vindbox tarafından gizlendi."
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            if (overlayView != null) {
                windowManager?.removeView(overlayView)
                Log.i("OverlayBlockerService", "Overlay removed")
            }
        } catch (_: Throwable) { }
        overlayView = null
    }
}