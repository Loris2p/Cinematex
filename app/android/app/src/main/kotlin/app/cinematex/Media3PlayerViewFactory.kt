package app.cinematex

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.Locale

class Media3PlayerViewFactory(
    private val messenger: BinaryMessenger,
    private val proxy: FtpHttpProxyServer,
    private val onKeepScreenOnChanged: (viewId: Int, enabled: Boolean) -> Unit,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return Media3PlatformView(context, viewId, messenger, proxy, onKeepScreenOnChanged)
    }
}

@OptIn(UnstableApi::class)
private class Media3PlatformView(
    context: Context,
    private val viewId: Int,
    messenger: BinaryMessenger,
    private val proxy: FtpHttpProxyServer,
    private val onKeepScreenOnChanged: (viewId: Int, enabled: Boolean) -> Unit,
) : PlatformView, MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {

    private val player: ExoPlayer = ExoPlayer.Builder(
        context,
        DefaultRenderersFactory(context)
            .setExtensionRendererMode(
                DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON,
            )
            .setEnableDecoderFallback(true),
    )
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            true,
        )
        .build()
    private val playerView: PlayerView = PlayerView(context).apply {
        useController = false
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        isFocusable = false
        isFocusableInTouchMode = false
        player = this@Media3PlatformView.player
    }

    private val methodChannel = MethodChannel(
        messenger,
        "dev.cinematex.app/media3_player_$viewId",
    )
    private val eventChannel = EventChannel(
        messenger,
        "dev.cinematex.app/media3_player_events_$viewId",
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var currentProxyUrl: String? = null
    private var currentSubtitleProxyUrl: String? = null
    private var currentMediaUri: String? = null
    private var lastError: String? = null
    private var disposed = false

    private val positionTicker = object : Runnable {
        override fun run() {
            if (disposed) return
            emitState()
            mainHandler.postDelayed(this, 250L)
        }
    }

    init {
        player.addListener(this)
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun getView(): View = playerView

    override fun dispose() {
        disposed = true
        playerView.keepScreenOn = false
        onKeepScreenOnChanged(viewId, false)
        mainHandler.removeCallbacks(positionTicker)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        player.removeListener(this)
        player.release()
        currentProxyUrl?.let { proxy.unregisterUrl(it) }
        currentSubtitleProxyUrl?.let { proxy.unregisterUrl(it) }
        currentProxyUrl = null
        currentSubtitleProxyUrl = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_URL", "Missing media url", null)
                    return
                }
                val startMs = (call.argument<Number>("startPositionMs")?.toLong() ?: 0L)
                    .coerceAtLeast(0L)
                openMedia(url, startMs, externalSubtitleUrl = null)
                result.success(null)
            }
            "play" -> {
                player.play()
                result.success(null)
            }
            "pause" -> {
                player.pause()
                result.success(null)
            }
            "playOrPause" -> {
                if (player.isPlaying) player.pause() else player.play()
                result.success(null)
            }
            "seekTo" -> {
                val ms = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                player.seekTo(ms)
                emitState()
                result.success(null)
            }
            "setVolume" -> {
                val vol = (call.argument<Number>("volume")?.toFloat() ?: 100f).coerceIn(0f, 100f)
                player.volume = vol / 100f
                result.success(null)
            }
            "setAudioTrack" -> {
                val id = call.argument<String>("id") ?: "auto"
                selectTrack(C.TRACK_TYPE_AUDIO, id)
                result.success(null)
            }
            "setSubtitleTrack" -> {
                val id = call.argument<String>("id") ?: "auto"
                selectTrack(C.TRACK_TYPE_TEXT, id)
                result.success(null)
            }
            "setExternalSubtitle" -> {
                val subUrl = call.argument<String>("url")
                val mediaUrl = currentMediaUri
                if (!subUrl.isNullOrBlank() && !mediaUrl.isNullOrBlank()) {
                    val pos = player.currentPosition.coerceAtLeast(0L)
                    openMedia(mediaUrl, pos, externalSubtitleUrl = subUrl)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun openMedia(rawUrl: String, startPositionMs: Long, externalSubtitleUrl: String?) {
        lastError = null
        currentMediaUri = rawUrl

        val resolvedMediaUrl = resolvePlayableUrl(rawUrl, isSubtitle = false)
        val itemBuilder = MediaItem.Builder().setUri(resolvedMediaUrl)

        if (!externalSubtitleUrl.isNullOrBlank()) {
            val resolvedSub = resolvePlayableUrl(externalSubtitleUrl, isSubtitle = true)
            val mime = guessSubtitleMime(externalSubtitleUrl)
            val subConfig = MediaItem.SubtitleConfiguration.Builder(Uri.parse(resolvedSub))
                .setMimeType(mime)
                .setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                .build()
            itemBuilder.setSubtitleConfigurations(listOf(subConfig))
        }

        player.setMediaItem(itemBuilder.build(), startPositionMs)
        player.prepare()
        player.play()
    }

    private fun resolvePlayableUrl(rawUrl: String, isSubtitle: Boolean): String {
        val clean = if (rawUrl.startsWith("ffmpeg://")) {
            rawUrl.removePrefix("ffmpeg://")
        } else {
            rawUrl
        }
        val playable = if (clean.startsWith("ftp://")) {
            proxy.registerUrl(clean)
        } else {
            clean
        }
        if (isSubtitle) {
            currentSubtitleProxyUrl?.let { proxy.unregisterUrl(it) }
            currentSubtitleProxyUrl = if (clean.startsWith("ftp://")) playable else null
        } else {
            currentProxyUrl?.let { proxy.unregisterUrl(it) }
            currentProxyUrl = if (clean.startsWith("ftp://")) playable else null
        }
        return playable
    }

    private fun guessSubtitleMime(url: String): String {
        val lower = url.lowercase(Locale.ROOT)
        return when {
            lower.endsWith(".vtt") -> MimeTypes.TEXT_VTT
            lower.endsWith(".ass") || lower.endsWith(".ssa") -> MimeTypes.TEXT_SSA
            else -> MimeTypes.APPLICATION_SUBRIP
        }
    }

    private fun selectTrack(trackType: @C.TrackType Int, id: String) {
        val builder = player.trackSelectionParameters.buildUpon()
        when (id) {
            "no" -> {
                builder.setTrackTypeDisabled(trackType, true)
            }
            "auto" -> {
                builder.setTrackTypeDisabled(trackType, false)
                builder.clearOverridesOfType(trackType)
            }
            else -> {
                val parts = id.split(':')
                val groupIdx = parts.getOrNull(0)?.toIntOrNull()
                val trackIdx = parts.getOrNull(1)?.toIntOrNull()
                val groups = player.currentTracks.groups
                if (groupIdx != null && trackIdx != null && groupIdx in groups.indices) {
                    val group = groups[groupIdx]
                    if (group.type == trackType && trackIdx in 0 until group.length) {
                        builder.setTrackTypeDisabled(trackType, false)
                        builder.setOverrideForType(
                            TrackSelectionOverride(group.mediaTrackGroup, listOf(trackIdx)),
                        )
                    }
                }
            }
        }
        player.trackSelectionParameters = builder.build()
        emitState()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        mainHandler.removeCallbacks(positionTicker)
        mainHandler.post(positionTicker)
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        mainHandler.removeCallbacks(positionTicker)
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        updateKeepScreenOn()
        emitState()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        updateKeepScreenOn()
        emitState()
    }

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
        updateKeepScreenOn()
        emitState()
    }

    override fun onTracksChanged(tracks: Tracks) {
        emitState()
    }

    override fun onPlayerError(error: PlaybackException) {
        lastError = error.localizedMessage ?: error.errorCodeName
        updateKeepScreenOn()
        emitState()
    }

    private fun updateKeepScreenOn() {
        val keepOn = !disposed && (
            player.isPlaying ||
                (player.playbackState == Player.STATE_BUFFERING && player.playWhenReady)
            )
        playerView.keepScreenOn = keepOn
        onKeepScreenOnChanged(viewId, keepOn)
    }

    private fun emitState() {
        val sink = eventSink ?: return
        val duration = player.duration.let { if (it == C.TIME_UNSET || it < 0) 0L else it }
        val position = player.currentPosition.coerceAtLeast(0L)
        val state = player.playbackState

        val audioTracks = mutableListOf<Map<String, String?>>()
        val subtitleTracks = mutableListOf<Map<String, String?>>()
        var selectedAudioId = "auto"
        var selectedSubtitleId = "no"

        val groups = player.currentTracks.groups
        for (groupIdx in groups.indices) {
            val group = groups[groupIdx]
            if (group.type != C.TRACK_TYPE_AUDIO && group.type != C.TRACK_TYPE_TEXT) continue
            for (trackIdx in 0 until group.length) {
                val format = group.getTrackFormat(trackIdx)
                val trackId = "$groupIdx:$trackIdx"
                val entry = mapOf<String, String?>(
                    "id" to trackId,
                    "title" to format.label,
                    "language" to format.language,
                )
                if (group.type == C.TRACK_TYPE_AUDIO) {
                    audioTracks.add(entry)
                    if (group.isTrackSelected(trackIdx)) {
                        selectedAudioId = trackId
                    }
                } else {
                    subtitleTracks.add(entry)
                    if (group.isTrackSelected(trackIdx)) {
                        selectedSubtitleId = trackId
                    }
                }
            }
        }

        sink.success(
            mapOf(
                "positionMs" to position,
                "durationMs" to duration,
                "playing" to player.isPlaying,
                "buffering" to (state == Player.STATE_BUFFERING),
                "completed" to (state == Player.STATE_ENDED),
                "error" to lastError,
                "audioTracks" to audioTracks,
                "subtitleTracks" to subtitleTracks,
                "selectedAudioId" to selectedAudioId,
                "selectedSubtitleId" to selectedSubtitleId,
            ),
        )
    }
}
