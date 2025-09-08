package com.vindbox.app

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.view.WindowManager
import android.widget.LinearLayout
import android.view.Gravity
import android.widget.TextView
import android.graphics.Color
import android.os.Handler
import android.os.Looper

class OverlayService : Service() {
    private var overlayView: LinearLayout? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O)
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else
                WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            android.graphics.PixelFormat.TRANSLUCENT
        )

        overlayView = LinearLayout(this)
        overlayView?.setBackgroundColor(0x99000000.toInt())
        overlayView?.gravity = Gravity.CENTER

        val textView = TextView(this)
        textView.text = "Bu saat aralığında uygulama kapalı!\nKapanıyor: 3"
        textView.setTextColor(Color.WHITE)
        textView.textSize = 24f
        textView.setPadding(50, 200, 50, 200)
        textView.gravity = Gravity.CENTER

        overlayView?.addView(textView)
        windowManager.addView(overlayView, params)

        // Sayaç ile overlay kapansın
        var countdown = 3
        val handler = Handler(Looper.getMainLooper())
        val runnable = object : Runnable {
            override fun run() {
                countdown--
                textView.text = "Bu saat aralığında uygulama kapalı!\nKapanıyor: $countdown"
                if (countdown <= 0) {
                    try {
                        windowManager.removeView(overlayView)
                        stopSelf()
                    } catch (e: Exception) {
                        // Hata loglanabilir
                    }
                } else {
                    handler.postDelayed(this, 1000)
                }
            }
        }
        handler.postDelayed(runnable, 1000)

        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        super.onDestroy()
        val windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        if (overlayView != null) {
            try {
                windowManager.removeView(overlayView)
            } catch (e: Exception) {
                // Hata loglanabilir
            }
            overlayView = null
        }
    }
}