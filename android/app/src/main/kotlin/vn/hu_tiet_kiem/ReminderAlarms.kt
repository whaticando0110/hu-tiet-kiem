package vn.hu_tiet_kiem

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Build
import android.util.Log
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.Executors

private const val CHANNEL_ID = "contribution_reminders"
private const val ALARM_ACTION = "vn.hu_tiet_kiem.CONTRIBUTION_ALARM"
internal const val OPEN_REMINDER_ACTION = "vn.hu_tiet_kiem.OPEN_REMINDER"
private const val SLOT = "scheduled_slot"

internal object ReminderAlarms {
    private val worker = Executors.newSingleThreadExecutor()
    private val ownerPattern = Regex("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")

    fun run(work: () -> Unit) = worker.execute { work() }

    private fun activeOwner(context: Context): String? {
        val prefs = runtime(context)
        val owner = prefs.getString("owner", "guest")
        return owner?.takeIf {
            it == "guest" || (ownerPattern.matches(it) &&
                prefs.getLong("ownerExpiry", 0) > System.currentTimeMillis())
        }
    }

    fun activate(context: Context, owner: String?, expiresAt: Long) {
        val next = owner ?: "guest"
        require(next == "guest" || ownerPattern.matches(next))
        val prefs = runtime(context)
        if ((activeOwner(context) ?: prefs.getString("owner", "guest")) != next) {
            val current = prefs.getString("owner", "guest") ?: "guest"
            val jarIds = prefs.all.keys.mapNotNull { key ->
                key.takeIf { it.startsWith("slot:") }?.substringAfter(':')?.toLongOrNull()
            }
            jarIds.forEach { cancel(context, it, current) }
            // A reminder delivered on its last day may have no upcoming slot.
            context.getSystemService(NotificationManager::class.java).cancelAll()
        }
        check(prefs.edit().putString("owner", next).putLong("ownerExpiry", expiresAt).commit())
    }

    fun jarForActiveOwner(context: Context, uri: Uri?): Long? {
        val segments = uri?.pathSegments ?: return null
        val owner = when (segments.size) {
            1 -> "guest"
            2 -> segments.first()
            else -> return null
        }
        if (owner != activeOwner(context)) return null
        return segments.last().toLongOrNull()?.takeIf { it > 0 }
    }

    fun matchesActiveOwner(context: Context, owner: String) = owner == activeOwner(context)

    fun canNotify(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
        return (Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            manager.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE)
    }

    fun synchronize(context: Context, jarId: Long? = null, force: Boolean = false) {
        val specs = readSpecs(context, jarId)
        if (jarId != null && specs.isEmpty()) cancel(context, jarId)
        if (jarId == null) {
            val known = specs.map { it.id }.toSet()
            runtime(context).all.keys.mapNotNull { key ->
                key.takeIf { it.startsWith("slot:") }?.substringAfter(':')?.toLongOrNull()
            }.filter { it !in known }.forEach { cancel(context, it) }
            context.getSystemService(NotificationManager::class.java).activeNotifications
                .filter { it.tag?.toLongOrNull() !in known && it.notification.category == Notification.CATEGORY_REMINDER }
                .forEach { context.getSystemService(NotificationManager::class.java).cancel(it.tag, it.id) }
        }
        specs.forEach { schedule(context, it, force) }
    }

    fun deliver(context: Context, jarId: Long, slot: Long) {
        val prefs = runtime(context)
        if (slot <= 0 || prefs.getLong("slot:$jarId", 0) != slot) return
        val spec = readSpecs(context, jarId).singleOrNull()
        if (spec == null) {
            cancel(context, jarId)
            return
        }
        val scheduledDay = Calendar.getInstance().apply { timeInMillis = slot }
        val now = Calendar.getInstance()
        val notify = spec.eligible && civilKey(scheduledDay) == civilKey(now) &&
            civilKey(scheduledDay) <= spec.deadline && spec.matchesDay(scheduledDay) &&
            atMinute(scheduledDay, spec.minuteOfDay) == slot && slot <= now.timeInMillis && canNotify(context)
        schedule(context, spec, force = true)
        if (notify) post(context, spec)
    }

    private fun schedule(context: Context, spec: Spec, force: Boolean) {
        val existing = pending(context, spec.id, PendingIntent.FLAG_NO_CREATE)
        val prefs = runtime(context)
        val now = Calendar.getInstance()
        val signature = "${spec.weekday}/${spec.deadline}/${spec.minuteOfDay}/${now.timeZone.id}"
        val lastSlot = prefs.getLong("slot:${spec.id}", 0)
        // Keep an alarm that is still pending during today's delivery window.
        val lastDay = Calendar.getInstance().apply { timeInMillis = lastSlot }
        if (!force && spec.eligible && existing != null && lastSlot > 0 &&
            civilKey(lastDay) >= civilKey(now) && prefs.getString("schedule:${spec.id}", null) == signature) return

        val next = if (spec.eligible) nextSlot(spec, now) else null
        if (next == null) {
            cancel(context, spec.id)
            return
        }
        val alarm = pending(context, spec.id, PendingIntent.FLAG_UPDATE_CURRENT, next) ?: return
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, alarm)
        prefs.edit().putLong("slot:${spec.id}", next).putString("schedule:${spec.id}", signature).apply()
    }

    private fun nextSlot(spec: Spec, now: Calendar): Long? {
        val day = now.clone() as Calendar
        repeat(if (spec.weekday == null) 2 else 8) {
            if (civilKey(day) > spec.deadline) return null
            if (spec.matchesDay(day)) {
                val at = atMinute(day, spec.minuteOfDay)
                if (at > now.timeInMillis) return at
            }
            day.add(Calendar.DATE, 1)
        }
        return null
    }

    private fun atMinute(day: Calendar, minute: Int): Long = (day.clone() as Calendar).apply {
        set(Calendar.HOUR_OF_DAY, minute / 60)
        set(Calendar.MINUTE, minute % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun cancel(context: Context, jarId: Long, owner: String? = activeOwner(context)) {
        pending(context, jarId, PendingIntent.FLAG_NO_CREATE, owner = owner)?.let {
            context.getSystemService(AlarmManager::class.java).cancel(it)
            it.cancel()
        }
        runtime(context).edit().remove("slot:$jarId").remove("schedule:$jarId").apply()
        context.getSystemService(NotificationManager::class.java).cancel(jarId.toString(), 1)
    }

    private fun post(context: Context, spec: Spec) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL_ID, "Nhắc góp", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val owner = activeOwner(context) ?: return
        val intent = Intent(context, MainActivity::class.java).setAction(OPEN_REMINDER_ACTION)
            .setData(reminderUri(spec.id, owner)).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL_ID) else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        manager.notify(spec.id.toString(), 1, builder
            .setSmallIcon(R.drawable.ic_contribution_reminder)
            .setContentTitle("Đến lịch góp cho ${spec.name}")
            .setContentText("Mở hũ để xem và xác nhận khoản góp.")
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true).setContentIntent(tap).build())
    }

    private fun pending(context: Context, jarId: Long, flags: Int, slot: Long = 0,
                        owner: String? = activeOwner(context)): PendingIntent? {
        if (owner == null) return null
        val intent = Intent(context, ReminderReceiver::class.java).setAction(ALARM_ACTION)
            .setData(reminderUri(jarId, owner)).putExtra(SLOT, slot)
        return PendingIntent.getBroadcast(context, 0, intent, flags or PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
    }

    private fun reminderUri(jarId: Long, owner: String) = Uri.Builder().scheme("hutietkiem")
        .authority("reminder").apply { if (owner != "guest") appendPath(owner) }
        .appendPath(jarId.toString()).build()

    private fun runtime(context: Context) = context.getSharedPreferences("reminder_alarms", Context.MODE_PRIVATE)

    private fun civilKey(day: Calendar) = day.get(Calendar.YEAR) * 10000 +
        (day.get(Calendar.MONTH) + 1) * 100 + day.get(Calendar.DATE)

    private fun readSpecs(context: Context, jarId: Long?): List<Spec> {
        val owner = activeOwner(context) ?: return emptyList()
        val path = context.getDatabasePath(
            if (owner == "guest") "hu_tiet_kiem.db" else "hu_tiet_kiem_${owner}.db"
        )
        if (!path.isFile) return emptyList()
        SQLiteDatabase.openDatabase(path.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            if (db.version < 4) return emptyList()
            val filter = if (jarId == null) "" else "WHERE reminders.jarId = ?"
            db.rawQuery("""
                SELECT reminders.jarId, accounts.name, reminders.minuteOfDay, savings_plans.weekday,
                       savings_plans.deadline, reminders.enabled = 1 AND savings_jars.archived = 0 AND
                       COALESCE((SELECT SUM(amount) FROM ledger_events WHERE destinationAccountId = reminders.jarId), 0) -
                       COALESCE((SELECT SUM(amount) FROM ledger_events WHERE sourceAccountId = reminders.jarId), 0)
                           < savings_jars.targetAmount AS eligible
                  FROM reminders
                  JOIN savings_plans ON savings_plans.jarId = reminders.jarId
                  JOIN savings_jars ON savings_jars.accountId = reminders.jarId
                  JOIN accounts ON accounts.id = reminders.jarId
                  $filter
            """.trimIndent(), jarId?.let { arrayOf(it.toString()) }).use { cursor ->
                return buildList {
                    while (cursor.moveToNext()) {
                        val deadline = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
                            timeInMillis = cursor.getLong(4)
                        }
                        add(Spec(cursor.getLong(0), cursor.getString(1), cursor.getInt(2),
                            if (cursor.isNull(3)) null else cursor.getInt(3), civilKey(deadline), cursor.getInt(5) == 1))
                    }
                }
            }
        }
    }

    private data class Spec(val id: Long, val name: String, val minuteOfDay: Int,
                            val weekday: Int?, val deadline: Int, val eligible: Boolean) {
        fun matchesDay(day: Calendar) = weekday == null || (day.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1 == weekday
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        ReminderAlarms.run {
            try {
                when (intent.action) {
                    ALARM_ACTION -> ReminderAlarms.jarForActiveOwner(context, intent.data)?.let {
                        ReminderAlarms.deliver(context, it, intent.getLongExtra(SLOT, 0))
                    }
                    Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
                    Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> ReminderAlarms.synchronize(context, force = true)
                }
            } catch (error: Exception) {
                Log.e("SavingsReminder", "Could not process a contribution reminder", error)
            } finally {
                pending.finish()
            }
        }
    }
}
