package com.vindbox.app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.widget.*
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat

class AppPageActivity : AppCompatActivity() {

    private var overlayStart: Long? = null
    private var overlayEnd: Long? = null
    private var overlayCountdown = 3
    private var overlayHandler: Handler? = null
    private var overlayRunnable: Runnable? = null

    private lateinit var overlayView: View
    private lateinit var countdownText: TextView
    private lateinit var closeButton: Button

    companion object {
        const val REQUEST_CODE_OVERLAY = 2024
        const val TAG = "AppPageActivity"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_app_page)

        // Overlay View
        overlayView = findViewById(R.id.overlayView)
        countdownText = findViewById(R.id.overlayCountdown)
        closeButton = findViewById(R.id.overlayCloseButton)

        findViewById<Button>(R.id.btnInstagram).setOnClickListener {
            Log.d(TAG, "Instagram butonuna tıklandı")
            Toast.makeText(this, "Instagram butonuna tıklandı", Toast.LENGTH_SHORT).show()
            openInstagram()
        }
        findViewById<Button>(R.id.btnWhatsApp).setOnClickListener {
            Log.d(TAG, "WhatsApp butonuna tıklandı")
            Toast.makeText(this, "WhatsApp butonuna tıklandı", Toast.LENGTH_SHORT).show()
            openWhatsApp()
        }
        closeButton.setOnClickListener {
            Log.d(TAG, "Overlay kapatılıyor")
            Toast.makeText(this, "Overlay kapatılıyor", Toast.LENGTH_SHORT).show()
            removeOverlay()
        }
        overlayView.visibility = View.GONE

        Log.d(TAG, "onCreate tamamlandı")
        Toast.makeText(this, "Activity başlatıldı!", Toast.LENGTH_SHORT).show()
    }

    private fun checkOverlayPermission(): Boolean {
        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(this)
        } else {
            true
        }
        Log.d(TAG, "Overlay izni durumu: $result")
        return result
    }

    private fun requestOverlayPermission() {
        Log.d(TAG, "Overlay izni isteniyor")
        Toast.makeText(this, "Overlay izni isteniyor", Toast.LENGTH_SHORT).show()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))
            startActivityForResult(intent, REQUEST_CODE_OVERLAY)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        Log.d(TAG, "onActivityResult çağrıldı: requestCode=$requestCode, resultCode=$resultCode")
        if (requestCode == REQUEST_CODE_OVERLAY) {
            if (checkOverlayPermission()) {
                Log.i(TAG, "Overlay izni verildi!")
                Toast.makeText(this, "Overlay izni verildi!", Toast.LENGTH_SHORT).show()
            } else {
                Log.e(TAG, "Overlay izni verilmedi!")
                Toast.makeText(this, "Overlay izni verilmedi!", Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun triggerOverlay(): Boolean {
        val now = System.currentTimeMillis()
        Log.d(TAG, "triggerOverlay çağrıldı! now=$now, start=$overlayStart, end=$overlayEnd")
        if (overlayStart != null && overlayEnd != null &&
            now > overlayStart!! && now < overlayEnd!!) {

            Log.d(TAG, "Saat aralığındasın, overlay kontrolü başlıyor")
            Toast.makeText(this, "Saat aralığındasın, overlay kontrolü başlıyor", Toast.LENGTH_SHORT).show()

            if (!checkOverlayPermission()) {
                Log.d(TAG, "Overlay izni yok, isteniyor")
                Toast.makeText(this, "Overlay izni yok, isteniyor", Toast.LENGTH_SHORT).show()
                requestOverlayPermission()
                return false
            }
            Log.d(TAG, "Overlay gösteriliyor")
            Toast.makeText(this, "Overlay gösteriliyor!", Toast.LENGTH_SHORT).show()
            showOverlay()
            return true
        }
        Log.d(TAG, "Saat aralığında değilsin, overlay gösterilmeyecek")
        Toast.makeText(this, "Saat aralığında değilsin", Toast.LENGTH_SHORT).show()
        return false
    }

    private fun showOverlay() {
        overlayCountdown = 3
        overlayView.visibility = View.VISIBLE
        countdownText.text = "Kapanıyor: $overlayCountdown"
        Log.d(TAG, "showOverlay: overlay açıldı ve sayaç başlatıldı")
        overlayHandler?.removeCallbacks(overlayRunnable ?: Runnable { })
        overlayHandler = Handler(Looper.getMainLooper())
        overlayRunnable = object : Runnable {
            override fun run() {
                overlayCountdown--
                countdownText.text = "Kapanıyor: $overlayCountdown"
                Log.d(TAG, "Overlay sayaç: $overlayCountdown")
                if (overlayCountdown <= 0) {
                    overlayView.visibility = View.GONE
                    Log.d(TAG, "Overlay kapandı (otomatik sayaç)")
                } else {
                    overlayHandler?.postDelayed(this, 1000)
                }
            }
        }
        overlayHandler?.postDelayed(overlayRunnable!!, 1000)
    }

    private fun removeOverlay() {
        overlayView.visibility = View.GONE
        overlayHandler?.removeCallbacks(overlayRunnable ?: Runnable { })
        Log.d(TAG, "removeOverlay: overlay kapatıldı")
        Toast.makeText(this, "Overlay kapatıldı!", Toast.LENGTH_SHORT).show()
    }

    private fun openInstagram() {
        Log.d(TAG, "openInstagram çağrıldı")
        if (triggerOverlay()) {
            Handler(Looper.getMainLooper()).postDelayed({
                Log.d(TAG, "Instagram açılıyor (overlay sonrası)")
                Toast.makeText(this, "Instagram açılıyor!", Toast.LENGTH_SHORT).show()
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://instagram.com/"))
                startActivity(intent)
            }, 3000)
        } else {
            Log.d(TAG, "Instagram açılıyor (direkt)")
            Toast.makeText(this, "Instagram açılıyor!", Toast.LENGTH_SHORT).show()
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://instagram.com/"))
            startActivity(intent)
        }
    }

    private fun openWhatsApp() {
        Log.d(TAG, "openWhatsApp çağrıldı")
        if (triggerOverlay()) {
            Handler(Looper.getMainLooper()).postDelayed({
                Log.d(TAG, "WhatsApp açılıyor (overlay sonrası)")
                Toast.makeText(this, "WhatsApp açılıyor!", Toast.LENGTH_SHORT).show()
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/"))
                startActivity(intent)
            }, 3000)
        } else {
            Log.d(TAG, "WhatsApp açılıyor (direkt)")
            Toast.makeText(this, "WhatsApp açılıyor!", Toast.LENGTH_SHORT).show()
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/"))
            startActivity(intent)
        }
    }

    // Overlay başlangıç/bitiş zamanı ayarlaman için örnek fonksiyonlar:
    fun setOverlayStart(millis: Long) {
        overlayStart = millis
        Log.d(TAG, "Overlay başlangıç zamanı ayarlandı: $millis")
        Toast.makeText(this, "Overlay başlangıç zamanı ayarlandı: $millis", Toast.LENGTH_SHORT).show()
    }

    fun setOverlayEnd(millis: Long) {
        overlayEnd = millis
        Log.d(TAG, "Overlay bitiş zamanı ayarlandı: $millis")
        Toast.makeText(this, "Overlay bitiş zamanı ayarlandı: $millis", Toast.LENGTH_SHORT).show()
    }
}