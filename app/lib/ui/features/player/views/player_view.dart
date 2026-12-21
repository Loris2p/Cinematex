import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/progress_repository.dart';
import '../../../../data/services/playback_preferences.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../../core/platform/window_fullscreen.dart';
import '../../home/view_models/home_view_model.dart';
import '../../media_detail/view_models/media_detail_view_model.dart';
import '../../profiles/view_models/profiles_view_model.dart';
import '../backends/video_player_backend.dart';
import '../view_models/playback_error.dart';
import '../view_models/player_platform_profile.dart';
import '../view_models/player_progress_tracker.dart';
import 'tv_player_overlay.dart';

/// Fullscreen video player (Media3 on Android/TV, libmpv on Linux) over local Freebox FTP.
class PlayerView extends ConsumerStatefulWidget {
  const PlayerView({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends ConsumerState<PlayerView>
    with WidgetsBindingObserver {
  late final VideoPlayerBackend _backend;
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
  bool _isAndroidTv = false;
  bool _showControls = true;
  bool _nextEpisodeDismissed = false;
  bool _preferredTracksApplied = false;
  bool _exiting = false;
  PlaybackErrorInfo? _playbackError;
  String? _currentFtpHost;
  int _playbackAttemptId = 0;

  Timer? _saveTimer;
  Timer? _hideControlsTimer;
  Timer? _seekIndicatorTimer;

  final FocusNode _playerFocusNode = FocusNode(debugLabel: 'PlayerRoot');
  final FocusNode _playPauseFocusNode = FocusNode(
    debugLabel: 'PlayerPlayPause',
  );

  int _lastSeekDirection = 0;
  DateTime? _lastSeekTapAt;
  int _seekStepIndex = 0;
  String? _seekIndicatorLabel;

  final List<StreamSubscription<Object?>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progressRepo = ref.read(progressRepositoryProvider);
    _profileId = ref.read(activeProfileViewModelProvider).asData?.value?.id;
    _currentRequest = widget.request;
    _nextEpisode = PlayerProgressTracker.findNextEpisode(
      currentEpisode: _currentRequest.episode,
      episodes: _currentRequest.episodes,
    );

    _backend = createVideoPlayerBackend();

    _bindPlayerStreams();
    unawaited(_detectTv());
    unawaited(_startPlayback(_currentRequest));

    _saveTimer = Timer.periodic(PlayerProgressTracker.saveInterval, (_) {
      if (_isPlaying) {
        unawaited(_saveProgress());
      }
    });
  }

  Future<void> _detectTv() async {
    final isTv = await TvTextInput.isAndroidTv();
    if (mounted && isTv != _isAndroidTv) {
      setState(() => _isAndroidTv = isTv);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (PlayerPlatformProfile.shouldPauseOnLifecycleState(state)) {
      if (_isPlaying) {
        unawaited(_backend.pause());
        unawaited(_saveProgress());
      }
    }
  }

  void _bindPlayerStreams() {
    _subscriptions.add(
      _backend.playingStream.listen((playing) {
        final wasPlaying = _isPlaying;
        if (mounted) {
          setState(() => _isPlaying = playing);
        }
        if (wasPlaying && !playing) {
          // Immediate save on pause
          unawaited(_saveProgress());
          _showOverlay(autoHide: false);
        } else if (!wasPlaying && playing) {
          _scheduleHideControls();
        }
      }),
    );

    _subscriptions.add(
      _backend.bufferingStream.listen((buffering) {
        if (mounted) {
          setState(() => _isBuffering = buffering);
        }
      }),
    );

    _subscriptions.add(
      _backend.positionStream.listen((pos) {
        if (mounted) {
          setState(() => _position = pos);
        }
      }),
    );

    _subscriptions.add(
      _backend.durationStream.listen((dur) {
        if (mounted) {
          setState(() => _duration = dur);
        }
      }),
    );

    _subscriptions.add(
      _backend.volumeStream.listen((vol) {
        if (mounted) {
          setState(() => _volume = vol);
        }
      }),
    );

    _subscriptions.add(
      _backend.tracksStream.listen((tracks) {
        if (!_preferredTracksApplied &&
            (tracks.audio.isNotEmpty || tracks.subtitles.isNotEmpty)) {
          _preferredTracksApplied = true;
          unawaited(_applyProfileTrackPreferences(tracks));
        }
      }),
    );

    _subscriptions.add(
      _backend.errorStream.listen((err) {
        if (err.isNotEmpty && mounted) {
          setState(() {
            _playbackError = classifyPlaybackError(
              err,
              fallbackHost: _currentFtpHost,
            );
            _isBuffering = false;
            _showControls = false;
          });
        }
      }),
    );
  }

  Future<void> _startPlayback(PlaybackRequest request) async {
    final attemptId = ++_playbackAttemptId;
    final filePath = request.filePath;
    if (filePath == null || filePath.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _playbackError = const PlaybackErrorInfo.missingFile();
          _isBuffering = false;
          _showControls = false;
        });
      }
      return;
    }

    final hdrMode =
        ref.read(hdrModeViewModelProvider).asData?.value ?? HdrDisplayMode.auto;
    await _applyHdrMode(hdrMode);

    final ftpBuilder = ref.read(ftpUrlBuilderProvider);
    final url = ftpBuilder.buildUrl(filePath);
    _currentFtpHost = Uri.tryParse(url)?.host;

    _preferredTracksApplied = false;
    if (mounted) {
      setState(() {
        _playbackError = null;
        _isBuffering = true;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
    }

    final probeError = await probeFtpReachability(url);
    if (!mounted || attemptId != _playbackAttemptId) return;
    if (probeError != null) {
      setState(() {
        _playbackError = probeError;
        _isBuffering = false;
        _showControls = false;
      });
      return;
    }

    await _backend.open(url, startPositionSec: request.startPositionSec);
    if (!mounted || attemptId != _playbackAttemptId) return;
    _scheduleHideControls();
  }

  Future<void> _applyHdrMode(HdrDisplayMode mode) async {
    await _backend.applyHdrMode(mode);
  }

  Future<void> _applyProfileTrackPreferences(
    PlayerTracksSnapshot tracks,
  ) async {
    final profile = ref.read(activeProfileViewModelProvider).asData?.value;
    if (profile == null) return;

    final prefAudio = profile.preferredAudioLang;
    if (prefAudio != null && prefAudio.isNotEmpty) {
      for (final track in tracks.audio) {
        if (PlayerProgressTracker.matchesLanguage(
          preferredLang: prefAudio,
          trackLanguage: track.language,
          trackTitle: track.title,
        )) {
          await _backend.setAudioTrack(track.id);
          break;
        }
      }
    }

    final prefSub = profile.preferredSubtitleLang;
    if (prefSub != null && prefSub.isNotEmpty) {
      if (prefSub.trim().toLowerCase() == 'none') {
        await _backend.setSubtitleTrack('no');
      } else {
        for (final track in tracks.subtitles) {
          if (PlayerProgressTracker.matchesLanguage(
            preferredLang: prefSub,
            trackLanguage: track.language,
            trackTitle: track.title,
          )) {
            await _backend.setSubtitleTrack(track.id);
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
    await _playEpisode(next);
  }

  Future<void> _playEpisode(Episode target) async {
    await _saveProgress();

    final nextRequest = PlaybackRequest(
      media: _currentRequest.media,
      episode: target,
      episodes: _currentRequest.episodes,
      startPositionSec: 0,
    );
    setState(() {
      _currentRequest = nextRequest;
      _nextEpisodeDismissed = false;
      _nextEpisode = PlayerProgressTracker.findNextEpisode(
        currentEpisode: target,
        episodes: _currentRequest.episodes,
      );
    });
    await _startPlayback(nextRequest);
  }

  Future<void> _toggleFullscreen() async {
    _showOverlay();
    if (_isFullscreen) {
      await WindowFullscreen.exit();
      if (mounted) {
        setState(() => _isFullscreen = false);
      }
    } else {
      await WindowFullscreen.enter();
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
    _seekIndicatorTimer?.cancel();
    if (_isFullscreen) {
      await WindowFullscreen.exit();
      _isFullscreen = false;
    }
    await _backend.pause();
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

  void _showOverlay({bool autoHide = true, bool focusPlayPause = false}) {
    _hideControlsTimer?.cancel();
    if (!_showControls && mounted) {
      setState(() => _showControls = true);
      if (focusPlayPause) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _showControls) {
            _playPauseFocusNode.requestFocus();
          }
        });
      }
    }
    if (autoHide && _isPlaying) {
      _scheduleHideControls();
    }
  }

  void _hideOverlay() {
    _hideControlsTimer?.cancel();
    if (_showControls && mounted) {
      setState(() => _showControls = false);
      _playerFocusNode.requestFocus();
    }
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying) {
        setState(() => _showControls = false);
        _playerFocusNode.requestFocus();
      }
    });
  }

  void _seekRelative(int deltaSeconds, {bool showControls = true}) {
    if (showControls) {
      _showOverlay();
    }
    final maxSec = _duration.inSeconds;
    final target = maxSec > 0
        ? (_position.inSeconds + deltaSeconds).clamp(0, maxSec)
        : (_position.inSeconds + deltaSeconds).clamp(0, 1 << 30);
    unawaited(_backend.seek(Duration(seconds: target)));
  }

  void _seekAccelerated(int direction) {
    const steps = <int>[10, 30, 60, 180];
    final now = DateTime.now();
    final isConsecutive =
        _lastSeekDirection == direction &&
        _lastSeekTapAt != null &&
        now.difference(_lastSeekTapAt!) <= const Duration(milliseconds: 1500);
    _seekStepIndex = isConsecutive
        ? (_seekStepIndex + 1).clamp(0, steps.length - 1)
        : 0;
    _lastSeekDirection = direction;
    _lastSeekTapAt = now;

    final seconds = steps[_seekStepIndex] * direction;
    _seekRelative(seconds, showControls: false);

    final absSec = seconds.abs();
    final label = absSec >= 60
        ? '${direction > 0 ? '+' : '-'}${absSec ~/ 60}m'
        : '${direction > 0 ? '+' : '-'}${absSec}s';
    _seekIndicatorTimer?.cancel();
    if (mounted) {
      setState(() => _seekIndicatorLabel = label);
    }
    _seekIndicatorTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() => _seekIndicatorLabel = null);
      }
    });
  }

  void _toggleMute() {
    _showOverlay();
    setState(() => _muted = !_muted);
    unawaited(_backend.setVolume(_muted ? 0 : (_volume > 0 ? _volume : 80)));
  }

  Future<void> _showAudioPicker() async {
    final l10n = AppLocalizations.of(context);
    final tracks = _backend.audioTracks;
    final currentId = _backend.selectedAudioId;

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
                    track.id == currentId
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(
                    _formatTrackLabel(track.title, track.language, track.id),
                  ),
                  onTap: () {
                    unawaited(_backend.setAudioTrack(track.id));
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
    final tracks = _backend.subtitleTracks;
    final currentId = _backend.selectedSubtitleId;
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
                    currentId == 'no'
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(l10n.subtitleOff),
                  onTap: () {
                    unawaited(_backend.setSubtitleTrack('no'));
                    Navigator.of(context).pop();
                  },
                ),
                for (final track in tracks)
                  ListTile(
                    leading: Icon(
                      track.id == currentId
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text(
                      _formatTrackLabel(track.title, track.language, track.id),
                    ),
                    onTap: () {
                      unawaited(_backend.setSubtitleTrack(track.id));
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
                              unawaited(_backend.setExternalSubtitle(uri));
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
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _hideControlsTimer?.cancel();
    _seekIndicatorTimer?.cancel();
    _playerFocusNode.dispose();
    _playPauseFocusNode.dispose();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    if (_isFullscreen) {
      unawaited(WindowFullscreen.exit());
    }
    if (!_exiting) {
      unawaited(_backend.pause());
      unawaited(_saveProgress());
    }
    unawaited(_backend.dispose());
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
        !_nextEpisodeDismissed &&
        PlayerProgressTracker.shouldShowNextEpisodePrompt(
          positionSec: _position.inSeconds,
          durationSec: _duration.inSeconds,
        );

    if (_isAndroidTv) {
      final hdrMode =
          ref.watch(hdrModeViewModelProvider).asData?.value ??
          HdrDisplayMode.auto;
      final episodeSubtitle = episode != null
          ? '${formatEpisodeCode(episode)}${episode.title.isNotEmpty ? ' · ${episode.title}' : ''}'
          : null;
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: _backend.buildView(context)),
            TvPlayerOverlay(
              title: _currentRequest.media.title,
              episodeSubtitle: episodeSubtitle,
              isPlaying: _isPlaying,
              isBuffering: _isBuffering,
              position: _position,
              duration: _duration,
              episodes: _currentRequest.episodes,
              currentEpisode: episode,
              nextEpisode: _nextEpisode,
              showNextEpisodePrompt: showNextEpisodePrompt,
              audioTracks: _backend.audioTracks,
              selectedAudioId: _backend.selectedAudioId,
              subtitleTracks: _backend.subtitleTracks,
              selectedSubtitleId: _backend.selectedSubtitleId,
              supportsHdrMode: _backend.supportsHdrMode,
              hdrMode: hdrMode,
              playbackError: _playbackError,
              onRetry: () => unawaited(_startPlayback(_currentRequest)),
              onTogglePlayPause: () => unawaited(_backend.playOrPause()),
              onSeek: (pos) => unawaited(_backend.seek(pos)),
              onPlayEpisode: (ep) => unawaited(_playEpisode(ep)),
              onPlayNextEpisode: () => unawaited(_playNextEpisode()),
              onDismissNextEpisodePrompt: () {
                setState(() => _nextEpisodeDismissed = true);
              },
              onSelectAudioTrack: (id) => unawaited(_backend.setAudioTrack(id)),
              onSelectSubtitleTrack: (id) =>
                  unawaited(_backend.setSubtitleTrack(id)),
              onSelectExternalSubtitle: (raw) {
                final uri = ref.read(ftpUrlBuilderProvider).buildUrl(raw);
                unawaited(_backend.setExternalSubtitle(uri));
              },
              onSelectHdrMode: (mode) {
                unawaited(
                  ref.read(hdrModeViewModelProvider.notifier).setMode(mode),
                );
                unawaited(_applyHdrMode(mode));
              },
              onExit: () => unawaited(_exitPlayer()),
            ),
          ],
        ),
      );
    }

    final durationMs = _duration.inMilliseconds;
    final positionMs = _position.inMilliseconds.clamp(
      0,
      durationMs > 0 ? durationMs : 1,
    );
    final controlsVisible = _showControls && _playbackError == null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_playbackError != null) {
          unawaited(_exitPlayer());
        } else if (_showControls) {
          _hideOverlay();
        } else if (_isFullscreen) {
          unawaited(_toggleFullscreen());
        } else {
          unawaited(_exitPlayer());
        }
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.space): () {
            _showOverlay(focusPlayPause: true);
            unawaited(_backend.playOrPause());
          },
          const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () {
            _showOverlay(focusPlayPause: true);
            unawaited(_backend.playOrPause());
          },
          const SingleActivator(LogicalKeyboardKey.keyF): () {
            unawaited(_toggleFullscreen());
          },
          const SingleActivator(LogicalKeyboardKey.f11): () {
            unawaited(_toggleFullscreen());
          },
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_playbackError != null) {
              unawaited(_exitPlayer());
            } else if (_isFullscreen) {
              unawaited(_toggleFullscreen());
            } else if (_showControls) {
              _hideOverlay();
            } else {
              unawaited(_exitPlayer());
            }
          },
          if (!_showControls) ...{
            const SingleActivator(LogicalKeyboardKey.select): () {
              _showOverlay(focusPlayPause: true);
              unawaited(_backend.playOrPause());
            },
            const SingleActivator(LogicalKeyboardKey.enter): () {
              _showOverlay(focusPlayPause: true);
              unawaited(_backend.playOrPause());
            },
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _seekAccelerated(-1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _seekAccelerated(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                _showOverlay(focusPlayPause: true),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                _showOverlay(focusPlayPause: true),
          },
        },
        child: Focus(
          focusNode: _playerFocusNode,
          autofocus: true,
          onKeyEvent: (_, event) {
            if (_showControls && event is KeyDownEvent) {
              _scheduleHideControls();
            }
            return KeyEventResult.ignored;
          },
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
                    Center(child: _backend.buildView(context)),
                    if (_isBuffering && _playbackError == null)
                      const Center(child: CircularProgressIndicator()),
                    if (showNextEpisodePrompt)
                      Positioned(
                        right: 24,
                        bottom: 112,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.72,
                                ),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                              ),
                              onPressed: () {
                                setState(() => _nextEpisodeDismissed = true);
                              },
                              child: Text(l10n.watchCreditsButton),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: () => unawaited(_playNextEpisode()),
                              icon: const Icon(Icons.skip_next_rounded),
                              label: Text(
                                l10n.nextEpisodeButton(
                                  formatEpisodeCode(_nextEpisode!),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_seekIndicatorLabel != null)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _seekIndicatorLabel!,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ExcludeFocus(
                      excluding: !controlsVisible,
                      child: IgnorePointer(
                        ignoring: !controlsVisible,
                        child: AnimatedOpacity(
                          opacity: controlsVisible ? 1.0 : 0.0,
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
                                          onPressed: () =>
                                              unawaited(_exitPlayer()),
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
                                        ExcludeFocus(
                                          child: Slider(
                                            value: durationMs > 0
                                                ? positionMs / durationMs
                                                : 0,
                                            divisions: durationMs > 60000
                                                ? 100
                                                : null,
                                            onChanged: durationMs > 0
                                                ? (ratio) {
                                                    _showOverlay();
                                                    unawaited(
                                                      _backend.seek(
                                                        Duration(
                                                          milliseconds:
                                                              (ratio *
                                                                      durationMs)
                                                                  .round(),
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                : null,
                                          ),
                                        ),
                                        Row(
                                          children: [
                                            IconButton(
                                              focusNode: _playPauseFocusNode,
                                              onPressed: () {
                                                _showOverlay();
                                                unawaited(
                                                  _backend.playOrPause(),
                                                );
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
                                              tooltip: '-60s',
                                              onPressed: () =>
                                                  _seekRelative(-60),
                                              icon: const Icon(
                                                Icons.fast_rewind_rounded,
                                                color: Colors.white,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '-10s',
                                              onPressed: () =>
                                                  _seekRelative(-10),
                                              icon: const Icon(
                                                Icons.replay_10_rounded,
                                                color: Colors.white,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '+10s',
                                              onPressed: () =>
                                                  _seekRelative(10),
                                              icon: const Icon(
                                                Icons.forward_10_rounded,
                                                color: Colors.white,
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: '+60s',
                                              onPressed: () =>
                                                  _seekRelative(60),
                                              icon: const Icon(
                                                Icons.fast_forward_rounded,
                                                color: Colors.white,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '${formatPlaybackTime(_position.inSeconds)} / ${formatPlaybackTime(_duration.inSeconds)}',
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                    color: Colors.white,
                                                  ),
                                            ),
                                            const Spacer(),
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
                                              onPressed: () => unawaited(
                                                _showSubtitlePicker(),
                                              ),
                                              icon: const Icon(
                                                Icons.subtitles_outlined,
                                                color: Colors.white,
                                              ),
                                            ),
                                            if (_backend.supportsHdrMode)
                                              IconButton(
                                                tooltip: l10n.hdrModeTitle,
                                                onPressed: () =>
                                                    unawaited(_showHdrPicker()),
                                                icon: const Icon(
                                                  Icons.hdr_on_rounded,
                                                  color: Colors.white,
                                                ),
                                              ),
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
                                              onPressed: () => unawaited(
                                                _toggleFullscreen(),
                                              ),
                                              icon: Icon(
                                                _isFullscreen
                                                    ? Icons
                                                          .fullscreen_exit_rounded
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
                    ),
                    if (_playbackError != null)
                      _buildErrorOverlay(context, theme, l10n, _playbackError!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorOverlay(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
    PlaybackErrorInfo error,
  ) {
    final colorScheme = theme.colorScheme;
    final canRetry = error.kind != PlaybackErrorKind.missingFile;
    final hostLabel = (error.host != null && error.host!.isNotEmpty)
        ? error.host!
        : 'FTP';

    final title = switch (error.kind) {
      PlaybackErrorKind.networkUnreachable =>
        l10n.playbackNetworkUnreachableTitle,
      PlaybackErrorKind.unsupportedFormat =>
        l10n.playbackUnsupportedFormatTitle,
      PlaybackErrorKind.missingFile => l10n.playbackMissingFile,
      PlaybackErrorKind.generic => l10n.playbackError(error.details ?? ''),
    };

    final subtitle = switch (error.kind) {
      PlaybackErrorKind.networkUnreachable =>
        l10n.playbackNetworkUnreachableHint(hostLabel),
      PlaybackErrorKind.unsupportedFormat => l10n.playbackUnsupportedFormatHint,
      PlaybackErrorKind.missingFile => null,
      PlaybackErrorKind.generic => null,
    };

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.88),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Container(
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  switch (error.kind) {
                    PlaybackErrorKind.networkUnreachable =>
                      Icons.wifi_off_rounded,
                    PlaybackErrorKind.unsupportedFormat =>
                      Icons.videocam_off_rounded,
                    _ => Icons.error_outline_rounded,
                  },
                  size: 48,
                  color: colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    if (canRetry)
                      FilledButton.icon(
                        autofocus: true,
                        onPressed: () =>
                            unawaited(_startPlayback(_currentRequest)),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(l10n.retry),
                      ),
                    FilledButton.tonalIcon(
                      autofocus: !canRetry,
                      onPressed: () => unawaited(_exitPlayer()),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(l10n.backButton),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
