import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../data/repositories/progress_repository.dart';
import '../../../../data/services/playback_preferences.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../home/view_models/home_view_model.dart';
import '../../media_detail/view_models/media_detail_view_model.dart';
import '../../profiles/view_models/profiles_view_model.dart';
import '../view_models/player_progress_tracker.dart';

/// Fullscreen video player powered by `media_kit` over local Freebox FTP.
class PlayerView extends ConsumerStatefulWidget {
  const PlayerView({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends ConsumerState<PlayerView> {
  late final mk.Player _player;
  late final VideoController _videoController;
  late final ProgressRepository _progressRepo;
  late final String? _profileId;

  late PlaybackRequest _currentRequest;
  Episode? _nextEpisode;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isBuffering = true;
  double _volume = 100;
  bool _muted = false;
  bool _isFullscreen = false;
  bool _showControls = true;
  bool _initialSeekDone = false;
  bool _preferredTracksApplied = false;
  bool _exiting = false;
  String? _playbackError;

  Timer? _saveTimer;
  Timer? _hideControlsTimer;

  final List<StreamSubscription<Object?>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _progressRepo = ref.read(progressRepositoryProvider);
    _profileId = ref.read(activeProfileViewModelProvider).asData?.value?.id;
    _currentRequest = widget.request;
    _nextEpisode = PlayerProgressTracker.findNextEpisode(
      currentEpisode: _currentRequest.episode,
      episodes: _currentRequest.episodes,
    );

    _player = mk.Player(
      configuration: const mk.PlayerConfiguration(
        logLevel: kDebugMode ? mk.MPVLogLevel.warn : mk.MPVLogLevel.error,
        protocolWhitelist: [
          'udp',
          'rtp',
          'tcp',
          'tls',
          'data',
          'file',
          'http',
          'https',
          'crypto',
          'ftp',
        ],
      ),
    );
    _videoController = VideoController(_player);

    _bindPlayerStreams();
    unawaited(_startPlayback(_currentRequest));

    _saveTimer = Timer.periodic(PlayerProgressTracker.saveInterval, (_) {
      if (_isPlaying) {
        unawaited(_saveProgress());
      }
    });
  }

  void _bindPlayerStreams() {
    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        final wasPlaying = _isPlaying;
        if (mounted) {
          setState(() => _isPlaying = playing);
        }
        if (wasPlaying && !playing) {
          // Immediate save on pause
          unawaited(_saveProgress());
          _showOverlay(autoHide: false);
        } else if (playing) {
          _scheduleHideControls();
        }
      }),
    );

    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        if (mounted) {
          setState(() => _isBuffering = buffering);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.position.listen((pos) {
        if (mounted) {
          setState(() => _position = pos);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.duration.listen((dur) {
        if (mounted) {
          setState(() => _duration = dur);
        }
        if (!_initialSeekDone &&
            dur > Duration.zero &&
            _currentRequest.startPositionSec > 0) {
          _initialSeekDone = true;
          final targetSec = _currentRequest.startPositionSec.clamp(
            0,
            dur.inSeconds > 5 ? dur.inSeconds - 3 : dur.inSeconds,
          );
          if (targetSec > 0) {
            unawaited(_player.seek(Duration(seconds: targetSec)));
          }
        }
      }),
    );

    _subscriptions.add(
      _player.stream.volume.listen((vol) {
        if (mounted) {
          setState(() => _volume = vol);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.tracks.listen((tracks) {
        if (!_preferredTracksApplied &&
            (tracks.audio.length > 2 || tracks.subtitle.length > 2)) {
          _preferredTracksApplied = true;
          unawaited(_applyProfileTrackPreferences(tracks));
        }
      }),
    );

    _subscriptions.add(
      _player.stream.error.listen((err) {
        if (err.isNotEmpty && mounted) {
          setState(() => _playbackError = err);
        }
      }),
    );

    if (kDebugMode) {
      _subscriptions.add(
        _player.stream.log.listen((entry) {
          debugPrint('[mpv ${entry.level}/${entry.prefix}] ${entry.text}');
        }),
      );
    }
  }

  Future<void> _startPlayback(PlaybackRequest request) async {
    final filePath = request.filePath;
    if (filePath == null || filePath.trim().isEmpty) {
      if (mounted) {
        setState(() => _playbackError = 'missing_file');
      }
      return;
    }

    // Wait until native VideoOutput is initialized (avoids AOT startup race).
    await _videoController.platform.future;
    if (!mounted) return;

    final hdrMode =
        ref.read(hdrModeViewModelProvider).asData?.value ?? HdrDisplayMode.auto;
    await _configurePerformanceAndCache();
    await _applyHdrMode(hdrMode);

    final ftpBuilder = ref.read(ftpUrlBuilderProvider);
    final url = ftpBuilder.buildUrl(filePath);
    // Prefix `ftp://` with `ffmpeg://` so media_kit's URIParser leaves raw UTF-8
    // segments intact (required by FFmpeg's libavformat/ftp.c on Android & Windows).
    final mediaUri = url.startsWith('ftp://') ? 'ffmpeg://$url' : url;

    _initialSeekDone = request.startPositionSec <= 0;
    _preferredTracksApplied = false;
    if (mounted) {
      setState(() {
        _playbackError = null;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
    }

    await _player.open(mk.Media(mediaUri));
    _scheduleHideControls();
  }

  Future<void> _configurePerformanceAndCache() async {
    final platform = _player.platform;
    if (platform is! mk.NativePlayer) return;

    // Allow local Freebox `ftp://` URLs through libmpv's playlist loader (required on Android).
    await platform.setProperty('load-unsafe-playlists', 'yes');
    // Generous cache / readahead for smooth local FTP streaming (incl. 4K HEVC).
    await platform.setProperty('cache', 'yes');
    await platform.setProperty('demuxer-max-bytes', '134217728');
    await platform.setProperty('demuxer-max-back-bytes', '33554432');
    await platform.setProperty('demuxer-readahead-secs', '20');
  }

  Future<void> _applyHdrMode(HdrDisplayMode mode) async {
    final platform = _player.platform;
    if (platform is! mk.NativePlayer) return;

    switch (mode) {
      case HdrDisplayMode.auto:
        await platform.setProperty('tone-mapping', 'auto');
        await platform.setProperty('target-colorspace-hint', 'yes');
      case HdrDisplayMode.forceSdr:
        await platform.setProperty('tone-mapping', 'hable');
        await platform.setProperty('target-colorspace-hint', 'no');
      case HdrDisplayMode.hdr:
        await platform.setProperty('tone-mapping', 'clip');
        await platform.setProperty('target-colorspace-hint', 'yes');
    }
  }

  Future<void> _applyProfileTrackPreferences(mk.Tracks tracks) async {
    final profile = ref.read(activeProfileViewModelProvider).asData?.value;
    if (profile == null) return;

    final prefAudio = profile.preferredAudioLang;
    if (prefAudio != null && prefAudio.isNotEmpty) {
      for (final track in tracks.audio) {
        if (track.id == 'auto' || track.id == 'no') continue;
        if (PlayerProgressTracker.matchesLanguage(
          preferredLang: prefAudio,
          trackLanguage: track.language,
          trackTitle: track.title,
        )) {
          await _player.setAudioTrack(track);
          break;
        }
      }
    }

    final prefSub = profile.preferredSubtitleLang;
    if (prefSub != null && prefSub.isNotEmpty) {
      if (prefSub.trim().toLowerCase() == 'none') {
        await _player.setSubtitleTrack(mk.SubtitleTrack.no());
      } else {
        for (final track in tracks.subtitle) {
          if (track.id == 'auto' || track.id == 'no') continue;
          if (PlayerProgressTracker.matchesLanguage(
            preferredLang: prefSub,
            trackLanguage: track.language,
            trackTitle: track.title,
          )) {
            await _player.setSubtitleTrack(track);
            break;
          }
        }
      }
    }
  }

  Future<void> _saveProgress() async {
    final profileId = _profileId;
    final mediaId = _currentRequest.media.id;
    if (profileId == null ||
        profileId.isEmpty ||
        mediaId == null ||
        mediaId.isEmpty) {
      return;
    }

    final durationSec = _duration.inSeconds;
    final positionSec = _position.inSeconds;
    if (durationSec <= 0 || positionSec <= 0) return;

    final completed = PlayerProgressTracker.isCompleted(
      positionSec: positionSec,
      durationSec: durationSec,
    );

    final progress = Progress(
      id: Progress.documentId(
        profileId: profileId,
        mediaId: mediaId,
        episodeId: _currentRequest.episode?.id,
      ),
      profileId: profileId,
      mediaId: mediaId,
      episodeId: _currentRequest.episode?.id,
      positionSec: positionSec,
      durationSec: durationSec,
      completed: completed,
      updatedAt: DateTime.now().toUtc(),
    );

    try {
      await _progressRepo.saveProgress(progress);
    } on Object {
      // Best-effort save: avoid interrupting playback on transient network errors.
    }
  }

  Future<void> _playNextEpisode() async {
    final next = _nextEpisode;
    if (next == null) return;
    await _saveProgress();

    final nextRequest = PlaybackRequest(
      media: _currentRequest.media,
      episode: next,
      episodes: _currentRequest.episodes,
      startPositionSec: 0,
    );
    setState(() {
      _currentRequest = nextRequest;
      _nextEpisode = PlayerProgressTracker.findNextEpisode(
        currentEpisode: next,
        episodes: _currentRequest.episodes,
      );
    });
    await _startPlayback(nextRequest);
  }

  Future<void> _toggleFullscreen() async {
    _showOverlay();
    if (_isFullscreen) {
      await defaultExitNativeFullscreen();
      if (mounted) {
        setState(() => _isFullscreen = false);
      }
    } else {
      await defaultEnterNativeFullscreen();
      if (mounted) {
        setState(() => _isFullscreen = true);
      }
    }
  }

  Future<void> _exitPlayer() async {
    if (_exiting) return;
    _exiting = true;
    _saveTimer?.cancel();
    _hideControlsTimer?.cancel();
    if (_isFullscreen) {
      await defaultExitNativeFullscreen();
      _isFullscreen = false;
    }
    await _player.pause();
    await _saveProgress();
    if (!mounted) return;
    ref.invalidate(homeFeedProvider);
    final mediaId = _currentRequest.media.id;
    if (mediaId != null && mediaId.isNotEmpty) {
      ref.invalidate(mediaDetailProvider(mediaId));
    }
    if (context.canPop()) {
      context.pop();
    }
  }

  void _showOverlay({bool autoHide = true}) {
    _hideControlsTimer?.cancel();
    if (!_showControls && mounted) {
      setState(() => _showControls = true);
    }
    if (autoHide && _isPlaying) {
      _scheduleHideControls();
    }
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _seekRelative(int deltaSeconds) {
    _showOverlay();
    final target = (_position.inSeconds + deltaSeconds).clamp(
      0,
      _duration.inSeconds,
    );
    unawaited(_player.seek(Duration(seconds: target)));
  }

  void _adjustVolume(double delta) {
    _showOverlay();
    final next = (_volume + delta).clamp(0.0, 100.0);
    _muted = next == 0;
    unawaited(_player.setVolume(next));
  }

  void _toggleMute() {
    _showOverlay();
    setState(() => _muted = !_muted);
    unawaited(_player.setVolume(_muted ? 0 : (_volume > 0 ? _volume : 80)));
  }

  Future<void> _showAudioPicker() async {
    final l10n = AppLocalizations.of(context);
    final tracks = _player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList(growable: false);
    final current = _player.state.track.audio;

    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  l10n.audioTracksTitle,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              for (final track in tracks)
                ListTile(
                  leading: Icon(
                    track.id == current.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(
                    _formatTrackLabel(track.title, track.language, track.id),
                  ),
                  onTap: () {
                    unawaited(_player.setAudioTrack(track));
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSubtitlePicker() async {
    final l10n = AppLocalizations.of(context);
    final tracks = _player.state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList(growable: false);
    final current = _player.state.track.subtitle;
    final externalController = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(
                    l10n.subtitleTracksTitle,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                ListTile(
                  leading: Icon(
                    current.id == 'no'
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(l10n.subtitleOff),
                  onTap: () {
                    unawaited(_player.setSubtitleTrack(mk.SubtitleTrack.no()));
                    Navigator.of(context).pop();
                  },
                ),
                for (final track in tracks)
                  ListTile(
                    leading: Icon(
                      track.id == current.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(
                      _formatTrackLabel(track.title, track.language, track.id),
                    ),
                    onTap: () {
                      unawaited(_player.setSubtitleTrack(track));
                      Navigator.of(context).pop();
                    },
                  ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.externalSubtitleTitle,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TvTextField(
                              controller: externalController,
                              decoration: InputDecoration(
                                hintText: l10n.externalSubtitleHint,
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () {
                              final raw = externalController.text.trim();
                              if (raw.isEmpty) return;
                              final uri = ref
                                  .read(ftpUrlBuilderProvider)
                                  .buildUrl(raw);
                              final subUri = uri.startsWith('ftp://')
                                  ? 'ffmpeg://$uri'
                                  : uri;
                              unawaited(
                                _player.setSubtitleTrack(
                                  mk.SubtitleTrack.uri(subUri),
                                ),
                              );
                              Navigator.of(context).pop();
                            },
                            child: Text(l10n.loadButton),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    externalController.dispose();
  }

  Future<void> _showHdrPicker() async {
    final l10n = AppLocalizations.of(context);
    final current =
        ref.read(hdrModeViewModelProvider).asData?.value ?? HdrDisplayMode.auto;

    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  l10n.hdrModeTitle,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              for (final mode in HdrDisplayMode.values)
                ListTile(
                  leading: Icon(
                    mode == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(_hdrModeLabel(mode, l10n)),
                  onTap: () {
                    unawaited(
                      ref.read(hdrModeViewModelProvider.notifier).setMode(mode),
                    );
                    unawaited(_applyHdrMode(mode));
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  static String _hdrModeLabel(HdrDisplayMode mode, AppLocalizations l10n) {
    return switch (mode) {
      HdrDisplayMode.auto => l10n.hdrModeAuto,
      HdrDisplayMode.forceSdr => l10n.hdrModeForceSdr,
      HdrDisplayMode.hdr => l10n.hdrModeHdr,
    };
  }

  static String _formatTrackLabel(String? title, String? language, String id) {
    final parts = <String>[
      if (title != null && title.isNotEmpty) title,
      if (language != null && language.isNotEmpty) language.toUpperCase(),
    ];
    return parts.isEmpty ? 'Track $id' : parts.join(' · ');
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _hideControlsTimer?.cancel();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    if (_isFullscreen) {
      unawaited(defaultExitNativeFullscreen());
    }
    if (!_exiting) {
      unawaited(_saveProgress());
    }
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final episode = _currentRequest.episode;
    final headerTitle = episode != null
        ? '${_currentRequest.media.title} · ${formatEpisodeCode(episode)}'
        : _currentRequest.media.title;

    final showNextEpisodePrompt =
        _nextEpisode != null &&
        PlayerProgressTracker.isCompleted(
          positionSec: _position.inSeconds,
          durationSec: _duration.inSeconds,
        );

    final durationMs = _duration.inMilliseconds;
    final positionMs = _position.inMilliseconds.clamp(
      0,
      durationMs > 0 ? durationMs : 1,
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () {
          _showOverlay();
          unawaited(_player.playOrPause());
        },
        const SingleActivator(LogicalKeyboardKey.select): () {
          _showOverlay();
          unawaited(_player.playOrPause());
        },
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () {
          _showOverlay();
          unawaited(_player.playOrPause());
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _seekRelative(-10),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _seekRelative(10),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _adjustVolume(10),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _adjustVolume(-10),
        const SingleActivator(LogicalKeyboardKey.keyF): () {
          unawaited(_toggleFullscreen());
        },
        const SingleActivator(LogicalKeyboardKey.f11): () {
          unawaited(_toggleFullscreen());
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isFullscreen) {
            unawaited(_toggleFullscreen());
          } else {
            unawaited(_exitPlayer());
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            onHover: (_) => _showOverlay(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () => unawaited(_toggleFullscreen()),
              onTap: () {
                if (_showControls && _isPlaying) {
                  setState(() => _showControls = false);
                } else {
                  _showOverlay();
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: Video(controller: _videoController, controls: null),
                  ),
                  if (_isBuffering && _playbackError == null)
                    const Center(child: CircularProgressIndicator()),
                  if (_playbackError != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 48,
                              color: theme.colorScheme.error,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _playbackError == 'missing_file'
                                  ? l10n.playbackMissingFile
                                  : l10n.playbackError(_playbackError!),
                              style: theme.textTheme.bodyLarge,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.tonal(
                              onPressed: () => unawaited(_exitPlayer()),
                              child: Text(l10n.backButton),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (showNextEpisodePrompt)
                    Positioned(
                      right: 24,
                      bottom: 112,
                      child: FilledButton.icon(
                        onPressed: () => unawaited(_playNextEpisode()),
                        icon: const Icon(Icons.skip_next_rounded),
                        label: Text(
                          l10n.nextEpisodeButton(
                            formatEpisodeCode(_nextEpisode!),
                          ),
                        ),
                      ),
                    ),
                  IgnorePointer(
                    ignoring: !_showControls,
                    child: AnimatedOpacity(
                      opacity: _showControls ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xB8000000),
                              Colors.transparent,
                              Colors.transparent,
                              Color(0xD9000000),
                            ],
                            stops: [0.0, 0.22, 0.72, 1.0],
                          ),
                        ),
                        child: SafeArea(
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      tooltip: l10n.backButton,
                                      onPressed: () => unawaited(_exitPlayer()),
                                      icon: const Icon(
                                        Icons.arrow_back_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        headerTitle,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w600,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l10n.audioTracksTitle,
                                      onPressed: () =>
                                          unawaited(_showAudioPicker()),
                                      icon: const Icon(
                                        Icons.audiotrack_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l10n.subtitleTracksTitle,
                                      onPressed: () =>
                                          unawaited(_showSubtitlePicker()),
                                      icon: const Icon(
                                        Icons.subtitles_outlined,
                                        color: Colors.white,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: l10n.hdrModeTitle,
                                      onPressed: () =>
                                          unawaited(_showHdrPicker()),
                                      icon: const Icon(
                                        Icons.hdr_on_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  12,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Slider(
                                      value: durationMs > 0
                                          ? positionMs / durationMs
                                          : 0,
                                      onChanged: durationMs > 0
                                          ? (ratio) {
                                              _showOverlay();
                                              unawaited(
                                                _player.seek(
                                                  Duration(
                                                    milliseconds:
                                                        (ratio * durationMs)
                                                            .round(),
                                                  ),
                                                ),
                                              );
                                            }
                                          : null,
                                    ),
                                    Row(
                                      children: [
                                        IconButton(
                                          onPressed: () {
                                            _showOverlay();
                                            unawaited(_player.playOrPause());
                                          },
                                          icon: Icon(
                                            _isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 30,
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => _seekRelative(-10),
                                          icon: const Icon(
                                            Icons.replay_10_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => _seekRelative(10),
                                          icon: const Icon(
                                            Icons.forward_10_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${formatPlaybackTime(_position.inSeconds)} / ${formatPlaybackTime(_duration.inSeconds)}',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(color: Colors.white),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          onPressed: _toggleMute,
                                          icon: Icon(
                                            _muted || _volume == 0
                                                ? Icons.volume_off_rounded
                                                : Icons.volume_up_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: _isFullscreen
                                              ? l10n.fullscreenExit
                                              : l10n.fullscreenEnter,
                                          onPressed: () =>
                                              unawaited(_toggleFullscreen()),
                                          icon: Icon(
                                            _isFullscreen
                                                ? Icons.fullscreen_exit_rounded
                                                : Icons.fullscreen_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
