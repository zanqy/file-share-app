package com.gudang.fileshareapp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

class PlatformBridge {
    companion object {
        fun register(messenger: BinaryMessenger, context: Context) {
            val appContext = context.applicationContext
            val storage = MethodChannel(messenger, "fileshare/storage")
            storage.setMethodCallHandler { call, result ->
                when (call.method) {
                    "filesDir" -> result.success(appContext.filesDir.absolutePath)
                    "deviceName" -> {
                        val name = Settings.Global.getString(
                            appContext.contentResolver,
                            Settings.Global.DEVICE_NAME
                        )?.takeIf { it.isNotBlank() } ?: Build.MODEL
                        result.success(name)
                    }
                    else -> result.notImplemented()
                }
            }

            val notifier = MethodChannel(messenger, "fileshare/notify")
            val notificationManager =
                appContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = "fileshare_transfers"
            val channel = NotificationChannel(
                channelId,
                "Transfer file",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Status pengiriman dan penerimaan file"
            }
            notificationManager.createNotificationChannel(channel)
            var notificationId = 2000
            notifier.setMethodCallHandler { call, result ->
                if (call.method != "notify") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val title = call.argument<String>("title") ?: "FileShare"
                val body = call.argument<String>("body") ?: ""
                try {
                    val notification = Notification.Builder(appContext, channelId)
                        .setSmallIcon(android.R.drawable.stat_sys_upload_done)
                        .setContentTitle(title)
                        .setContentText(body)
                        .setStyle(Notification.BigTextStyle().bigText(body))
                        .setAutoCancel(true)
                        .build()
                    notificationManager.notify(notificationId++, notification)
                    result.success(true)
                } catch (error: Exception) {
                    result.error("NOTIFY_FAILED", error.message, null)
                }
            }

            val opener = MethodChannel(messenger, "fileshare/openFile")
            opener.setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val mime = call.argument<String>("mimeType") ?: "*/*"
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "path kosong", null)
                    return@setMethodCallHandler
                }
                try {
                    val file = File(path)
                    if (!file.exists()) {
                        result.error("NOT_FOUND", "File tidak ada", null)
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(
                        appContext,
                        "${appContext.packageName}.fileprovider",
                        file
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, mime)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    appContext.startActivity(intent)
                    result.success(true)
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message, null)
                }
            }
        }
    }
}
