package kr.churchapp.church_app

import android.app.*
import android.content.Context
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class PlaybackBridge(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "church_app/playback")
    private var session: MediaSession? = null
    private var id: Long? = null
    private var controls: PlaybackControlsPlayer? = null
    fun controlsFor(key: Long) = controls.takeIf { id == key }

    private var running = false
    private var title = ""

    init {
        channel.setMethodCallHandler { call, result ->
            val key = call.argument<Number>("session")!!.toLong()
            try {
                when {
                    call.method == "open" -> {
                        close()
                        id = key
                        title = call.argument<String>("title").orEmpty()
                        val duration = call.argument<Number>("duration")!!.toLong()
                        controls = PlaybackControlsPlayer(duration) { method, args ->
                            if (id == key) channel.invokeMethod(method, args + ("session" to key))
                        }
                        session = MediaSession(context, "ChurchPlayback").apply {
                            setMetadata(MediaMetadata.Builder()
                                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                                .putLong(MediaMetadata.METADATA_KEY_DURATION, duration).build())
                            setCallback(object : MediaSession.Callback() {
                                override fun onPlay() = channel.invokeMethod("play", mapOf("session" to key))
                                override fun onPause() = channel.invokeMethod("pause", mapOf("session" to key))
                                override fun onSeekTo(pos: Long) =
                                    channel.invokeMethod("seek", mapOf("session" to key, "ms" to pos))
                            })
                            isActive = true
                        }
                    }
                    id == key && call.method == "close" -> close()
                    id == key && call.method == "update" -> update(
                        call.argument<Boolean>("playing") == true,
                        call.argument<Number>("ms")!!.toLong(),
                        call.argument<Number>("speed")!!.toFloat()
                    )
                }
                result.success(null)
            } catch (e: RuntimeException) {
                result.error("media_session", e.javaClass.simpleName, null)
            }
        }
    }

    private fun update(playing: Boolean, ms: Long, speed: Float) {
        controls?.sync(playing, ms, speed)
        val media = session ?: return
        val state = if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        media.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO)
            .setState(state, ms, if (playing) speed else 0f).build())
        if (playing == running) return
        val intent = Intent(context, PlaybackService::class.java)
            .putExtra("title", title).putExtra("token", media.sessionToken)
        if (!playing) context.stopService(intent)
        else if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
        else context.startService(intent)
        running = playing
    }

    fun close() {
        if (running) context.stopService(Intent(context, PlaybackService::class.java))
        running = false
        controls = null
        session?.release()
        session = null
        id = null
    }
}

class PlaybackService : Service() {
    private val wake by lazy {
        (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "church:playback")
    }

    override fun onBind(intent: Intent?) = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val channel = "church_playback"
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channel, "영상 및 음성 재생", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, channel)
        } else Notification.Builder(this)
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        val token = intent?.getParcelableExtra<MediaSession.Token>("token")
        startForeground(901, builder.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(intent?.getStringExtra("title")).setContentIntent(open)
            .setStyle(Notification.MediaStyle().setMediaSession(token))
            .setOngoing(true).build())
        if (!wake.isHeld) wake.acquire()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (wake.isHeld) wake.release()
        super.onDestroy()
    }
}
