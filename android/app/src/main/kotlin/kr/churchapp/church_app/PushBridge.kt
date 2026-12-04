package kr.churchapp.church_app

import android.Manifest
import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object PushBridge {
    private var pending: MethodChannel.Result? = null

    fun attach(activity: MainActivity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "church_app/push").setMethodCallHandler { call, result ->
            if (call.method != "token") {
                result.notImplemented()
            } else if (Build.VERSION.SDK_INT >= 33 &&
                activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                if (call.argument<Boolean>("prompt") == true && pending == null) {
                    pending = result
                    activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7321)
                } else result.success(null)
            } else token(activity, result)
        }
    }

    fun permission(activity: MainActivity, request: Int) {
        if (request != 7321) return
        val result = pending ?: return
        pending = null
        token(activity, result)
    }

    private fun token(context: Context, result: MethodChannel.Result) {
        if (com.google.firebase.FirebaseApp.getApps(context).isEmpty()) { result.success(null); return }
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) {
            result.success(null)
            return
        }
        FirebaseMessaging.getInstance().token.addOnCompleteListener {
            result.success(if (it.isSuccessful) it.result else null)
        }
    }
}

class ChurchMessaging : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val content = message.notification ?: return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = "church_events"
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, "교회 알림", NotificationManager.IMPORTANCE_HIGH))
            Notification.Builder(this, channel)
        } else Notification.Builder(this)
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(message.messageId.hashCode(), builder.setSmallIcon(applicationInfo.icon)
            .setContentTitle(content.title).setContentText(content.body).setAutoCancel(true).setContentIntent(open).build())
    }
}
