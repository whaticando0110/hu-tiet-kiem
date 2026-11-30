package vn.hu_tiet_kiem

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var reminders: MethodChannel? = null
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.hu_tiet_kiem/session")
            .setMethodCallHandler { call, result ->
                ReminderAlarms.run {
                    try {
                        val app = applicationContext
                        val answer = when (call.method) {
                            "read" -> SessionVault(app).read()
                            "save" -> SessionVault(app).save(requireNotNull(call.arguments as? String))
                            "clear" -> SessionVault(app).clear()
                            "activate" -> ReminderAlarms.activate(app, call.argument<String>("owner"),
                                call.argument<Number>("expiresAt")?.toLong() ?: 0)
                            else -> {
                                runOnUiThread { result.notImplemented() }
                                return@run
                            }
                        }
                        runOnUiThread { result.success(answer as? String) }
                    } catch (error: Exception) {
                        Log.e("SavingsSession", "Account storage operation failed", error)
                        runOnUiThread { result.error("SESSION_STORAGE", null, null) }
                    }
                }
            }
        reminders = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.hu_tiet_kiem/reminders").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "allowed" -> result.success(ReminderAlarms.canNotify(this))
                    "requestPermission" -> requestNotificationPermission(result)
                    "takeLaunch" -> {
                        val launch = intent.takeIf { it.action == OPEN_REMINDER_ACTION }
                        val jarId = launch?.let { ReminderAlarms.jarForActiveOwner(this, it.data) }
                        if (launch != null) setIntent(Intent(this, MainActivity::class.java))
                        result.success(jarId)
                    }
                    "sync" -> {
                        val id = call.argument<Number>("jarId")?.toLong()
                        val owner = call.argument<String>("owner")
                        val app = applicationContext
                        ReminderAlarms.run {
                            try {
                                if (owner == null || ReminderAlarms.matchesActiveOwner(app, owner)) {
                                    ReminderAlarms.synchronize(app, id)
                                }
                                runOnUiThread { result.success(true) }
                            } catch (error: Exception) {
                                Log.e("SavingsReminder", "Could not synchronize reminders", error)
                                runOnUiThread { result.error("SYNC_FAILED", null, null) }
                            }
                        }
                    }
                    "openSettings" -> {
                        val settings = if (Build.VERSION.SDK_INT >= 26) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(settings)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == OPEN_REMINDER_ACTION) {
            setIntent(intent)
            reminders?.invokeMethod("reminderTapped", null)
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(ReminderAlarms.canNotify(this))
        } else if (permissionResult != null) {
            result.success(false)
        } else {
            permissionResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REMINDER_PERMISSION_REQUEST)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REMINDER_PERMISSION_REQUEST) {
            permissionResult?.success(ReminderAlarms.canNotify(this))
            permissionResult = null
        }
    }

    companion object {
        private const val REMINDER_PERMISSION_REQUEST = 421
    }
}
