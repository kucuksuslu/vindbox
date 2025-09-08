package com.vindbox.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.work.WorkManager
import android.app.NotificationManager
class CancelBackupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("CancelBackupReceiver", "İptal tuşu tetiklendi, WorkManager iptal ediliyor!")
        // Rehber backup iptali
        WorkManager.getInstance(context).cancelAllWorkByTag("auto_contacts_backup")
        WorkManager.getInstance(context).cancelUniqueWork("wasabi_daily_contacts_backup")
        // Galeri backup iptali
         val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(1002) // ContactsBackupWorker.NOTIFICATION_ID ile aynı olmalı!
        WorkManager.getInstance(context).cancelAllWorkByTag("auto_backup")
        WorkManager.getInstance(context).cancelUniqueWork("wasabi_daily_backup")
    }
}