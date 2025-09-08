package com.vindbox.app

import android.app.*
import android.content.*
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.*
import com.amazonaws.auth.BasicAWSCredentials
import com.amazonaws.services.s3.AmazonS3Client
import com.amazonaws.services.s3.model.PutObjectRequest
import com.google.firebase.firestore.FirebaseFirestore
import java.io.InputStream
import android.database.Cursor
import com.google.firebase.firestore.SetOptions

class GalleryBackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    companion object {
        private const val TAG = "GalleryBackupWorker"

        private const val wasabiAccessKey = "4F3JQZ3OVHNL2IVZP0Z9"
        private const val wasabiSecretKey = "GX3wOLFMdGXkGas8bD01XVrC4wBhCZZ1XoRRJ7cB"
        private const val wasabiEndpoint = "https://s3.wasabisys.com"
        private const val wasabiBucket = "vindbox"
        private const val NOTIFICATION_CHANNEL_ID = "vindbox_backup_channel"
        private const val NOTIFICATION_ID = 1001

        fun showBackupNotification(
            context: Context,
            progress: Int? = null,
            max: Int? = null,
            finished: Boolean = false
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
                .setContentTitle("Otomatik Fotoğraf Yedekleme")
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setOngoing(!finished)
                .addAction(android.R.drawable.ic_delete, "İptal", pending)

            if (finished) {
                builder.setContentText("Yedekleme tamamlandı.")
                builder.setOngoing(false)
            } else if (progress != null && max != null) {
                builder.setContentText("Yedekleniyor: $progress/$max")
                builder.setProgress(max, progress, false)
            } else {
                builder.setContentText("Yedekleme işlemi başladı.")
                builder.setProgress(0, 0, true)
            }

            manager.notify(NOTIFICATION_ID, builder.build())
        }

        fun cancelBackupNotification(context: Context) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(NOTIFICATION_ID)
        }
    }

    override suspend fun doWork(): Result {
        val userId = inputData.getString("userId") ?: ""
        if (userId.isEmpty()) {
            Log.e(TAG, "Missing userId!")
            showBackupNotification(applicationContext, finished = true)
            return Result.failure()
        }
        val usageBytes = uploadAllMissingGalleryPhotos(userId)
        updateStorageUsageFirestore(userId, usageBytes)
        cancelBackupNotification(applicationContext)
        return Result.success()
    }

    private fun uploadAllMissingGalleryPhotos(userId: String): Long {
        showBackupNotification(applicationContext)

        val credentials = BasicAWSCredentials(wasabiAccessKey, wasabiSecretKey)
        val s3Client = AmazonS3Client(credentials)
        s3Client.setEndpoint(wasabiEndpoint)
        val wasabiFiles = s3Client.listObjects(wasabiBucket, "$userId/")
            .objectSummaries
            .map { it.key.substringAfter("$userId/") }
            .toSet()

        val imageList = mutableListOf<Pair<String, Uri>>()
        val projection = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.SIZE
        )
        val uri: Uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val cursor: Cursor? = applicationContext.contentResolver.query(
            uri,
            projection,
            null,
            null,
            null
        )
        var totalBytesUploaded: Long = 0
        cursor?.use { cur ->
            val idIdx = cur.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val nameIdx = cur.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val sizeIdx = cur.getColumnIndexOrThrow(MediaStore.Images.Media.SIZE)
            while (cur.moveToNext()) {
                val imageId = cur.getLong(idIdx)
                val fileName = cur.getString(nameIdx)
                val fileSize = cur.getLong(sizeIdx)
                val contentUri = Uri.withAppendedPath(uri, imageId.toString())
                imageList.add(Pair(fileName, contentUri))
            }
        }

        Log.d(TAG, "Gallery found: ${imageList.size} images")
        var uploadedCount = 0
        val totalCount = imageList.size

        for ((fileName, contentUri) in imageList) {
            if (isStopped) {
                Log.i(TAG, "Backup cancelled by user.")
                break
            }
            if (fileName.endsWith(".dcf", true)) {
                Log.d(TAG, "DRM dosya atlandı: $fileName")
                continue
            }
            if (!wasabiFiles.contains(fileName)) {
                try {
                    val key = "$userId/$fileName"
                    val inputStream: InputStream? = applicationContext.contentResolver.openInputStream(contentUri)
                    if (inputStream != null) {
                        val tempFile = kotlin.io.path.createTempFile(fileName, null).toFile()
                        tempFile.outputStream().use { out ->
                            inputStream.copyTo(out)
                        }
                        val fileSize = tempFile.length()
                        val request = PutObjectRequest(wasabiBucket, key, tempFile)
                        s3Client.putObject(request)
                        uploadedCount++
                        totalBytesUploaded += fileSize
                        Log.d(TAG, "Uploaded: $fileName ($fileSize bytes)")
                        tempFile.delete()
                    } else {
                        Log.e(TAG, "InputStream null: $fileName")
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Upload failed: $fileName", e)
                }
            } else {
                Log.d(TAG, "Already exists in Wasabi: $fileName")
            }
            showBackupNotification(applicationContext, uploadedCount, totalCount)
        }
        Log.i(TAG, "Backup finished: total uploaded $uploadedCount")
        showBackupNotification(applicationContext, uploadedCount, totalCount, finished = true)
        return totalBytesUploaded
    }

    private fun updateStorageUsageFirestore(userId: String, newlyUploadedBytes: Long) {
        val db = FirebaseFirestore.getInstance()
        val usageDocRef = db.collection("storage_usage").document(userId)
        usageDocRef.get().addOnSuccessListener { document ->
            val prevBytes = document.getLong("totalBytes") ?: 0L
            val updatedBytes = prevBytes + newlyUploadedBytes
            val updatedGB = updatedBytes.toDouble() / (1024 * 1024 * 1024)
            usageDocRef.set(
                mapOf(
                    "totalBytes" to updatedBytes,
                    "totalGB" to updatedGB,
                    "updatedAt" to com.google.firebase.Timestamp.now(),
                    "uuid" to userId
                ),
                SetOptions.merge()
            )
            Log.d(TAG, "Firestore storage_usage güncellendi: $updatedBytes bytes ($updatedGB GB)")

            // user_money alanını da güncelle (atomik!)
            val userDocRef = db.collection("users").document(userId)
            userDocRef.update("user_money", com.google.firebase.firestore.FieldValue.increment(-updatedGB))
                .addOnSuccessListener { Log.d(TAG, "user_money güncellendi: -$updatedGB GB") }
                .addOnFailureListener { e -> Log.e(TAG, "user_money güncellenemedi: ${e.message}") }
        }.addOnFailureListener {
            Log.e(TAG, "Firestore storage_usage güncellemesi başarısız!", it)
        }
    }
}