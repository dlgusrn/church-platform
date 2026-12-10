package kr.churchapp.church_app

import android.content.Context
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageButton
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.ui.PlayerControlView
import com.google.common.util.concurrent.Futures
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

// Media3 renders controls only. The Flutter plugin owns the authenticated
// ExoPlayer stream, texture, audio focus and bookmark throughout fullscreen.
class PlaybackControlsPlayer(
    private val duration: Long,
    private val send: (String, Map<String, Number>) -> Unit
) : SimpleBasePlayer(Looper.getMainLooper()) {
    private var snapshot = State.Builder()
        .setAvailableCommands(Player.Commands.Builder().addAll(
            Player.COMMAND_PLAY_PAUSE, Player.COMMAND_GET_TIMELINE,
            Player.COMMAND_GET_CURRENT_MEDIA_ITEM, Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM,
            Player.COMMAND_SEEK_BACK, Player.COMMAND_SEEK_FORWARD, Player.COMMAND_SET_SPEED_AND_PITCH
        ).build())
        .setPlaylist(listOf(MediaItemData.Builder("current").setIsSeekable(true)
            .setDurationUs(duration * 1000).build()))
        .setSeekBackIncrementMs(10000).setSeekForwardIncrementMs(10000)
        .setPlaybackState(Player.STATE_READY).setContentPositionMs(0L).build()

    override fun getState() = snapshot

    fun sync(playing: Boolean, ms: Long, speed: Float) {
        snapshot = snapshot.buildUpon()
            .setPlayWhenReady(playing, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            .setPlaybackParameters(PlaybackParameters(speed))
            .setContentPositionMs(ms).build()
        invalidateState()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean) = command(
        if (playWhenReady) "play" else "pause", emptyMap()
    )

    override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int) =
        command("seek", mapOf("ms" to positionMs.coerceIn(0L, duration)))

    override fun handleSetPlaybackParameters(parameters: PlaybackParameters) =
        command("speed", mapOf("speed" to parameters.speed.toDouble()))

    private fun command(method: String, args: Map<String, Number>) =
        Futures.immediateVoidFuture().also { send(method, args) }
}

class VideoControlsFactory(
    private val bridge: PlaybackBridge, private val exit: () -> Unit
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    @Suppress("DEPRECATION")
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val key = ((args as Map<*, *>)["session"] as Number).toLong()
        val frame = FrameLayout(context)
        val controls = PlayerControlView(context).apply {
            player = bridge.controlsFor(key)
            setShowPreviousButton(false)
            setShowNextButton(false)
        }
        val close = ImageButton(context).apply {
            contentDescription = "전체 화면 닫기"
            setImageResource(android.R.drawable.ic_menu_close_clear_cancel)
            setColorFilter(android.graphics.Color.WHITE)
            setBackgroundColor(0x66000000)
            setOnClickListener { exit() }
        }
        frame.addView(controls)
        val size = (48 * context.resources.displayMetrics.density).toInt()
        frame.addView(close, FrameLayout.LayoutParams(size, size, Gravity.TOP or Gravity.START))
        controls.addVisibilityListener { close.visibility = it }
        frame.setOnClickListener {
            if (controls.isFullyVisible) controls.hide() else controls.show()
        }
        controls.show()
        return object : PlatformView {
            override fun getView(): View = frame
            override fun dispose() { controls.player = null }
        }
    }
}
