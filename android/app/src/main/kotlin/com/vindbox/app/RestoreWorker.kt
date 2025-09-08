package com.vindbox.app

import android.content.Context
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters

class RestoreWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        // TODO: Wasabi presigned GET url ile dosya indirme işlemini burada uygula!
        Log.i("RestoreWorker", "Restore job started.")
        return Result.success()
    }
}