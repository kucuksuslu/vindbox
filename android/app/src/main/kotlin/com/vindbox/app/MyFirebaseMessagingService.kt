package com.vindbox.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.RingtoneManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.io.IOException

class MyFirebaseMessagingService : FirebaseMessagingService() {

    companion object {
        private const val TAG = "MyFirebaseMsgService"
        const val CHANNEL_ID = "vindbox_default_channel"
    }

    override fun onCreate() {
        super.onCreate()
        try {
            FirebaseApp.initializeApp(applicationContext)
        } catch (t: Throwable) {
            Log.w(TAG, "FirebaseApp.initializeApp threw: ${t.message}")
        }
        createNotificationChannel()
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        Log.d(TAG, "FCM new token: $token")
        sendTokenToServer(token)
    }

    private fun sendTokenToServer(token: String) {
        try {
            val uid = FirebaseAuth.getInstance().currentUser?.uid
            if (uid != null) {
                val docRef = FirebaseFirestore.getInstance().collection("users").document(uid)
                val map = hashMapOf<String, Any>("fcmToken" to token, "fcmTokenUpdatedAt" to System.currentTimeMillis())
                docRef.set(map, com.google.firebase.firestore.SetOptions.merge())
                    .addOnSuccessListener { Log.d(TAG, "Token saved to Firestore for $uid") }
                    .addOnFailureListener { e -> Log.w(TAG, "Failed to save token: ${e.message}") }
            } else {
                Log.d(TAG, "No FirebaseAuth user available to attach token; consider storing locally")
            }
        } catch (e: Exception) {
            Log.w(TAG, "sendTokenToServer exception: ${e.message}")
        }
    }

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        super.onMessageReceived(remoteMessage)
        Log.d(TAG, "From: ${remoteMessage.from}")

        var title: String? = null
        var body: String? = null

        remoteMessage.notification?.let {
            title = it.title
            body = it.body
        }

        val data = remoteMessage.data
        if (data.isNotEmpty()) {
            if (title == null && data["title"] != null) title = data["title"]
            if (body == null && data["body"] != null) body = data["body"]
        }

        if (title == null) title = "Vindbox"
        if (body == null) body = "Yeni bildirim"

        showNotification(title, body, data)
    }

    private fun showNotification(title: String, body: String, data: Map<String, String>) {
        try {
            val intent = Intent(applicationContext, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                for ((k, v) in data) putExtra(k, v)
            }

            val pendingIntentFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            else
                PendingIntent.FLAG_UPDATE_CURRENT

            val pendingIntent = PendingIntent.getActivity(applicationContext, System.currentTimeMillis().toInt(), intent, pendingIntentFlags)

            val defaultSoundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

            // Try to load color logo from Flutter assets packaged in the APK:
            // Flutter assets are packaged under "flutter_assets" inside APK.
            // If your pubspec.yaml contains "assets/logo.png", the runtime path is:
            // "flutter_assets/assets/logo.png"
            var largeIconBitmap: Bitmap? = null
            try {
                val assetPath = "flutter_assets/assets/logos.png"
                applicationContext.assets.open(assetPath).use { stream ->
                    largeIconBitmap = BitmapFactory.decodeStream(stream)
                }
            } catch (e: IOException) {
                Log.w(TAG, "Could not load logo from flutter assets: ${e.message}; will try drawable fallback.")
                // fallback to drawable resource if present (copy logo.png to res/drawable as R.drawable.logo)
                try {
                    val resId = resources.getIdentifier("logo", "drawable", packageName)
                    if (resId != 0) {
                        largeIconBitmap = BitmapFactory.decodeResource(resources, resId)
                    }
                } catch (ex: Exception) {
                    Log.w(TAG, "Drawable fallback failed: ${ex.message}")
                }
            } catch (e: Exception) {
                Log.w(TAG, "Unexpected error loading asset logo: ${e.message}")
            }

            val builder = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
                // smallIcon should ideally be a white/monochrome notification icon in res/drawable/ic_notification
                // If you haven't added a custom small icon, you can temporarily keep android.R.drawable.ic_dialog_info,
                // but please replace with a proper notification icon for production.
                .setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setSound(defaultSoundUri)
                .setContentIntent(pendingIntent)
                .setPriority(NotificationCompat.PRIORITY_HIGH)

            // set large icon (colorful logo) if loaded
            largeIconBitmap?.let { builder.setLargeIcon(it) }

            // optional: notification color (use app color or remove)
            try {
                val color = ContextCompat.getColor(applicationContext, resources.getIdentifier("notification_accent", "color", packageName))
                builder.color = color
            } catch (_: Exception) { /* ignore if color not defined */ }

            val notificationId = System.currentTimeMillis().toInt()
            with(NotificationManagerCompat.from(applicationContext)) {
                notify(notificationId, builder.build())
            }
        } catch (e: Exception) {
            Log.w(TAG, "showNotification failed: ${e.message}")
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val name = "Vindbox notifications"
            val descriptionText = "Notifications for Vindbox"
            val importance = NotificationManager.IMPORTANCE_HIGH
            val channel = NotificationChannel(CHANNEL_ID, name, importance).apply {
                description = descriptionText
            }
            val notificationManager: NotificationManager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }
}