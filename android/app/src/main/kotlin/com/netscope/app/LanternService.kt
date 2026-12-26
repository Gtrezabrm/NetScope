package com.netscope.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import java.io.File

/**
 * Runs the bundled lantern-proxy program (GPL-3.0, see README) as a child
 * process: a local SOCKS5/HTTP proxy, no VPN. A foreground service keeps it
 * alive while another app (PattNG) uses it.
 */
class LanternService : Service() {
    companion object {
        private const val CHANNEL = "lantern"
        private val lines = ArrayDeque<String>()

        @Volatile
        private var process: Process? = null

        fun binary(context: Context) = File(context.applicationInfo.nativeLibraryDir, "liblantern.so")

        fun running(): Boolean = process != null

        fun log(): String = synchronized(lines) { lines.joinToString("\n") }

        private fun add(line: String) = synchronized(lines) {
            lines.addLast(line.take(300))
            while (lines.size > 800) lines.removeFirst()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        showNotification()
        if (process == null) launch()
        return START_NOT_STICKY
    }

    private fun showNotification() {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Lantern proxy", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("NetScope")
            .setContentText("پراکسی Lantern روشن است")
            .setSmallIcon(applicationInfo.icon)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1, notification)
        }
    }

    private fun launch() {
        synchronized(lines) { lines.clear() }
        try {
            val data = File(filesDir, "lantern").apply { mkdirs() }
            val logs = File(cacheDir, "lantern").apply { mkdirs() }
            val builder = ProcessBuilder(
                binary(this).absolutePath,
                "--data-path", data.absolutePath,
                "--log-path", logs.absolutePath
            ).redirectErrorStream(true)
            builder.environment()["LD_LIBRARY_PATH"] = applicationInfo.nativeLibraryDir
            builder.environment()["HOME"] = filesDir.absolutePath
            builder.environment()["TMPDIR"] = cacheDir.absolutePath
            val started = builder.start()
            process = started
            Thread {
                try {
                    started.inputStream.bufferedReader().forEachLine { add(it) }
                    add("process ended with code ${started.waitFor()}")
                } catch (e: Exception) {
                    add("log closed: ${e.message}")
                }
                if (process === started) {
                    process = null
                    stopSelf()
                }
            }.start()
        } catch (e: Exception) {
            add("could not start: ${e.message}")
            stopSelf()
        }
    }

    override fun onDestroy() {
        process?.destroy()
        process = null
        super.onDestroy()
    }
}
