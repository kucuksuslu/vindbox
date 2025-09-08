package com.vindbox.app

import android.app.*
import android.content.*
import android.database.Cursor
import android.os.Build
import android.provider.ContactsContract
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import com.google.firebase.FirebaseApp
import com.google.firebase.firestore.FirebaseFirestore
import java.text.SimpleDateFormat
import java.util.*

class ContactsBackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    companion object {
        private const val TAG = "ContactsBackupWorker"
        private const val NOTIFICATION_CHANNEL_ID = "vindbox_backup_channel"
        private const val NOTIFICATION_ID = 1002

        fun showBackupNotification(
            context: Context,
            finished: Boolean = false,
            contactCount: Int = 0,
            lastUpdate: String? = null,
            userId: String? = null
        ) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    NOTIFICATION_CHANNEL_ID,
                    "Yedekleme",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
                manager.createNotificationChannel(channel)
            }

            val cancelIntent = Intent(context, CancelBackupReceiver::class.java).apply {
                action = "com.vindbox.app.ACTION_CANCEL_BACKUP"
            }
            val pending = PendingIntent.getBroadcast(
                context,
                0,
                cancelIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            )

            val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_upload)
                .setContentTitle("Otomatik Rehber Yedekleme")
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setOngoing(!finished)
                .addAction(android.R.drawable.ic_delete, "İptal", pending)

            val updateInfo = if (lastUpdate != null) "\nSon güncelleme: $lastUpdate" else ""
            val userInfo = if (userId != null) "\nKullanıcı ID: $userId" else ""
            if (finished) {
                builder.setContentText("Rehber yedeklemesi tamamlandı. Toplam kişi: $contactCount$updateInfo$userInfo")
                builder.setOngoing(false)
            } else {
                builder.setContentText("Rehber yedekleniyor...$updateInfo$userInfo")
            }
            manager.notify(NOTIFICATION_ID, builder.build())
        }

        fun cancelBackupNotification(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(NOTIFICATION_ID)
        }
    }

    override suspend fun doWork(): Result {
        Log.d(TAG, "doWork çalıştı. İptal mi? $isStopped")
        val userId = inputData.getString("userId") ?: ""
        if (userId.isEmpty()) {
            Log.e(TAG, "Missing userId!")
            showBackupNotification(applicationContext, finished = true, contactCount = 0)
            return Result.failure()
        }
        backupContactsToFirestore(userId)
        cancelBackupNotification(applicationContext)
        Log.d(TAG, "doWork tamamlandı. İptal mi? $isStopped")
        return Result.success()
    }

    private fun backupContactsToFirestore(userId: String) {
        val lastUpdate = getCurrentDateTimeString()
        showBackupNotification(applicationContext, lastUpdate = lastUpdate, userId = userId)
        try {
            if (FirebaseApp.getApps(applicationContext).isEmpty()) {
                FirebaseApp.initializeApp(applicationContext)
            }
            val contactsList = mutableListOf<Map<String, String?>>()
            val contactsSet = mutableSetOf<String>()
            val cr = applicationContext.contentResolver
            val cur: Cursor? = cr.query(
                ContactsContract.Contacts.CONTENT_URI,
                null, null, null, null
            )
            var totalContacts = 0
            var contactsWithPhone = 0
            if (cur != null) {
                while (cur.moveToNext()) {
                    if (isStopped) {
                        Log.d(TAG, "İş iptal edildi, döngüden çıkılıyor!")
                        break
                    }
                    totalContacts++
                    val id = cur.getString(cur.getColumnIndex(ContactsContract.Contacts._ID))
                    val name = cur.getString(cur.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME))
                    val hasPhoneNumber = cur.getInt(cur.getColumnIndex(ContactsContract.Contacts.HAS_PHONE_NUMBER))
                    if (hasPhoneNumber > 0) {
                        contactsWithPhone++
                        val pCur = cr.query(
                            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                            null,
                            ContactsContract.CommonDataKinds.Phone.CONTACT_ID + " = ?",
                            arrayOf(id), null
                        )
                        if (pCur != null) {
                            while (pCur.moveToNext()) {
                                if (isStopped) {
                                    Log.d(TAG, "İş iptal edildi, iç döngüden çıkılıyor!")
                                    break
                                }
                                val phoneNo = pCur.getString(pCur.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER))
                                val uniqueKey = "$name|$phoneNo"
                                if (!contactsSet.contains(uniqueKey)) {
                                    contactsSet.add(uniqueKey)
                                    contactsList.add(mapOf("name" to name, "phone" to phoneNo))
                                }
                            }
                            pCur.close()
                        }
                    }
                }
                cur.close()
            }
            Log.d(TAG, "contactsList size: ${contactsList.size}, totalContacts: $totalContacts, contactsWithPhone: $contactsWithPhone")
            val db = FirebaseFirestore.getInstance()
            db.collection("contacts_backup").document(userId)
                .set(
                    mapOf(
                        "contacts" to contactsList,
                        "last_update" to lastUpdate,
                        "userId" to userId
                    )
                )
                .addOnSuccessListener {
                    Log.i(TAG, "Rehber Firestore'a yüklendi: $userId, kişi sayısı: ${contactsList.size}")
                    showBackupNotification(
                        applicationContext,
                        finished = true,
                        contactCount = contactsList.size,
                        lastUpdate = lastUpdate,
                        userId = userId
                    )
                }
                .addOnFailureListener { e ->
                    Log.e(TAG, "Rehber Firestore'a yüklenemedi!", e)
                    showBackupNotification(applicationContext, finished = true, contactCount = 0, lastUpdate = lastUpdate, userId = userId)
                }
        } catch (e: Exception) {
            Log.e(TAG, "Rehber backup hatası!", e)
            showBackupNotification(applicationContext, finished = true, contactCount = 0, lastUpdate = lastUpdate, userId = userId)
        }
    }

    private fun getCurrentDateTimeString(): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.getDefault())
        return sdf.format(Date())
    }
}