import 'dart:async';

import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/services/playback_preferences.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../core/platform/tv_text_input.dart';
import '../../media_detail/view_models/media_detail_view_model.dart';
import '../backends/video_player_backend.dart';
import '../view_models/playback_error.dart';
import '../view_models/tv_player_state.dart';

/// Dedicated Android TV player overlay driven by [TvPlayerUiState] and
/// [HardwareKeyboard] so remote D-pad controls never lose focus over a native
/// `PlatformView`.
class TvPlayerOverlay extends StatefulWidget {
  const TvPlayerOverlay({
    super.key,
    required this.title,
    this.episodeSubtitle,
    required this.isPlaying,
    required this.isBuffering,
    required this.position,
    required this.duration,
    required this.episodes,
    required this.currentEpisode,
    required this.nextEpisode,
    required this.showNextEpisodePrompt,
    required this.audioTracks,
    required this.selectedAudioId,
    required this.subtitleTracks,
    required this.selectedSubtitleId,
    required this.supportsHdrMode,
    required this.hdrMode,
    required this.playbackError,
    required this.onRetry,
    required this.onTogglePlayPause,
    required this.onSeek,
    required this.onPlayEpisode,
    required this.onPlayNextEpisode,
    required this.onDismissNextEpisodePrompt,
    required this.onSelectAudioTrack,
    required this.onSelectSubtitleTrack,
    required this.onSelectExternalSubtitle,
    required this.onSelectHdrMode,
    required this.onExit,
  });

  final String title;
  final String? episodeSubtitle;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final List<Episode> episodes;
  final Episode? currentEpisode;
  final Episode? nextEpisode;
  final bool showNextEpisodePrompt;
  final List<PlayerTrackInfo> audioTracks;
  final String selectedAudioId;
  final List<PlayerTrackInfo> subtitleTracks;
  final String selectedSubtitleId;
  final bool supportsHdrMode;
  final HdrDisplayMode hdrMode;
  final PlaybackErrorInfo? playbackError;

  final VoidCallback onRetry;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Episode> onPlayEpisode;
  final VoidCallback onPlayNextEpisode;
  final VoidCallback onDismissNextEpisodePrompt;
  final ValueChanged<String> onSelectAudioTrack;
  final ValueChanged<String> onSelectSubtitleTrack;
  final ValueChanged<String> onSelectExternalSubtitle;
  final ValueChanged<HdrDisplayMode> onSelectHdrMode;
  final VoidCallback onExit;

  @override
  State<TvPlayerOverlay> createState() => _TvPlayerOverlayState();
}

class _TvPlayerOverlayState extends State<TvPlayerOverlay> {
  static const double _panelItemHeight = 56;

  TvPlayerUiState _uiState = const TvPlayerUiState();
  Timer? _autoHideTimer;
  Timer? _seekDebounceTimer;
  bool _nativePromptOpen = false;
  int _errorButtonIndex = 0;

  final ScrollController _panelScrollController = ScrollController();

  List<Episode> get _sortedEpisodes {
    if (widget.episodes.isEmpty) return const [];
    return [...widget.episodes]..sort();
  }

  List<TvPlayerAction> get _actions => TvPlayerUiState.availableActions(
    hasEpisodes: widget.episodes.length > 1,
    hasNextEpisode: widget.nextEpisode != null,
    supportsHdr: widget.supportsHdrMode,
  );

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    if (widget.isPlaying) {
      _scheduleAutoHide();
    }
  }

  @override
  void didUpdateWidget(covariant TvPlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playbackError == null && widget.playbackError != null) {
      _errorButtonIndex = 0;
    }
    if (!oldWidget.isPlaying && widget.isPlaying) {
      _scheduleAutoHide();
    } else if (oldWidget.isPlaying && !widget.isPlaying) {
      _autoHideTimer?.cancel();
      if (!_uiState.isOverlayVisible) {
        setState(() {
          _uiState = _uiState.copyWith(
            zone: TvOverlayZone.actions,
            actionIndex: 0,
          );
        });
      }
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _autoHideTimer?.cancel();
    _seekDebounceTimer?.cancel();
    _panelScrollController.dispose();
    super.dispose();
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    if (!widget.isPlaying || _uiState.isSidePanelOpen) return;
    _autoHideTimer = Timer(TvPlayerUiState.autoHideDelay, () {
      if (!mounted || !widget.isPlaying || _uiState.isSidePanelOpen) return;
      setState(() => _uiState = _uiState.hideOverlay());
    });
  }

  int _sidePanelItemCount(TvSidePanelKind? kind) {
    return switch (kind) {
      TvSidePanelKind.episodes => _sortedEpisodes.length,
      TvSidePanelKind.audio => widget.audioTracks.length,
      // Off + embedded tracks + External subtitle prompt
      TvSidePanelKind.subtitles => widget.subtitleTracks.length + 2,
      TvSidePanelKind.hdr => HdrDisplayMode.values.length,
      null => 0,
    };
  }

  int _initialIndexForPanel(TvSidePanelKind kind) {
    switch (kind) {
      case TvSidePanelKind.episodes:
        final current = widget.currentEpisode;
        if (current == null) return 0;
        final sorted = _sortedEpisodes;
        final idx = sorted.indexWhere(
          (e) =>
              (current.id != null && e.id == current.id) ||
              (e.season == current.season && e.episode == current.episode),
        );
        return idx >= 0 ? idx : 0;
      case TvSidePanelKind.audio:
        final idx = widget.audioTracks.indexWhere(
          (t) => t.id == widget.selectedAudioId,
        );
        return idx >= 0 ? idx : 0;
      case TvSidePanelKind.subtitles:
        if (widget.selectedSubtitleId == 'no') return 0;
        final idx = widget.subtitleTracks.indexWhere(
          (t) => t.id == widget.selectedSubtitleId,
        );
        return idx >= 0 ? idx + 1 : 0;
      case TvSidePanelKind.hdr:
        return HdrDisplayMode.values.indexOf(widget.hdrMode).clamp(0, 2);
    }
  }

  void _scrollPanelToIndex(int index, {bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_panelScrollController.hasClients) return;
      final viewport = _panelScrollController.position.viewportDimension;
      final maxScroll = _panelScrollController.position.maxScrollExtent;
      final target =
          (index * _panelItemHeight - viewport / 2 + _panelItemHeight / 2)
              .clamp(0.0, maxScroll);
      if (jump) {
        _panelScrollController.jumpTo(target);
      } else {
        unawaited(
          _panelScrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || _nativePromptOpen) return false;
    if (widget.playbackError != null) {
      if (event is! KeyDownEvent) return false;
      final canRetry =
          widget.playbackError!.kind != PlaybackErrorKind.missingFile;
      final key = event.logicalKey;
      if (canRetry &&
          (key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight)) {
        setState(() => _errorButtonIndex = _errorButtonIndex == 0 ? 1 : 0);
        return true;
      }
      if (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter) {
        if (canRetry && _errorButtonIndex == 0) {
          widget.onRetry();
        } else {
          widget.onExit();
        }
        return true;
      }
      if (key == LogicalKeyboardKey.escape) {
        widget.onExit();
        return true;
      }
      return false;
    }

    final isRepeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !isRepeat) return false;

    final key = event.logicalKey;
    // Let Android PopScope handle goBack/browserBack once to avoid double-back.
    if (key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack) {
      return false;
    }

    if (isRepeat &&
        key != LogicalKeyboardKey.arrowLeft &&
        key != LogicalKeyboardKey.arrowRight &&
        key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.arrowDown) {
      return true;
    }

    return _processKey(key);
  }

  void _handleBack() {
    if (!mounted || _nativePromptOpen) return;
    if (widget.playbackError != null) {
      widget.onExit();
      return;
    }
    _processKey(LogicalKeyboardKey.goBack);
  }

  bool _processKey(LogicalKeyboardKey key) {
    final result = _uiState.handleKey(
      key,
      actions: _actions,
      sidePanelItemCount: _sidePanelItemCount(_uiState.sidePanel),
      currentPositionSec: widget.position.inSeconds,
      durationSec: widget.duration.inSeconds,
      showNextEpisodePrompt: widget.showNextEpisodePrompt,
    );
    if (!result.handled) return false;

    final prevPanelIndex = _uiState.sidePanelIndex;
    setState(() => _uiState = result.state);

    if (_uiState.isSidePanelOpen && _uiState.sidePanelIndex != prevPanelIndex) {
      _scrollPanelToIndex(_uiState.sidePanelIndex);
    }

    final command = result.command;
    if (command != null) {
      _executeCommand(command);
    }

    if (_uiState.isOverlayVisible && !_uiState.isSidePanelOpen) {
      _scheduleAutoHide();
    } else if (_uiState.isSidePanelOpen) {
      _autoHideTimer?.cancel();
    }
    return true;
  }

  void _executeCommand(TvPlayerCommand command) {
    switch (command) {
      case TvTogglePlayPause():
        widget.onTogglePlayPause();
      case TvScheduleSeek(:final targetSec, :final immediate):
        _seekDebounceTimer?.cancel();
        if (immediate) {
          widget.onSeek(Duration(seconds: targetSec));
        } else {
          _seekDebounceTimer = Timer(TvPlayerUiState.seekDebounce, () {
            if (!mounted) return;
            widget.onSeek(Duration(seconds: targetSec));
            setState(() => _uiState = _uiState.clearSeekPreview());
          });
        }
      case TvPlayNextEpisode():
        widget.onPlayNextEpisode();
      case TvDismissNextEpisodePrompt():
        widget.onDismissNextEpisodePrompt();
      case TvOpenSidePanel(:final kind):
        final initial = _initialIndexForPanel(kind);
        setState(() {
          _uiState = _uiState.openSidePanel(kind, initialIndex: initial);
        });
        _autoHideTimer?.cancel();
        _scrollPanelToIndex(initial, jump: true);
      case TvSelectSidePanelItem(:final kind, :final index):
        _applySidePanelSelection(kind, index);
      case TvExitPlayer():
        widget.onExit();
    }
  }

  void _applySidePanelSelection(TvSidePanelKind kind, int index) {
    switch (kind) {
      case TvSidePanelKind.episodes:
        final sorted = _sortedEpisodes;
        if (index >= 0 && index < sorted.length) {
          widget.onPlayEpisode(sorted[index]);
        }
      case TvSidePanelKind.audio:
        if (index >= 0 && index < widget.audioTracks.length) {
          widget.onSelectAudioTrack(widget.audioTracks[index].id);
        }
      case TvSidePanelKind.subtitles:
        if (index == 0) {
          widget.onSelectSubtitleTrack('no');
        } else if (index <= widget.subtitleTracks.length) {
          widget.onSelectSubtitleTrack(widget.subtitleTracks[index - 1].id);
        } else {
          unawaited(_promptExternalSubtitle());
        }
      case TvSidePanelKind.hdr:
        if (index >= 0 && index < HdrDisplayMode.values.length) {
          widget.onSelectHdrMode(HdrDisplayMode.values[index]);
        }
    }
  }

  Future<void> _promptExternalSubtitle() async {
    final l10n = AppLocalizations.of(context);
    _nativePromptOpen = true;
    _autoHideTimer?.cancel();
    try {
      final raw = await TvTextInput.prompt(
        title: l10n.externalSubtitleTitle,
        initialText: '',
        hint: l10n.externalSubtitleHint,
      );
      if (!mounted || raw == null || raw.trim().isEmpty) return;
      widget.onSelectExternalSubtitle(raw.trim());
    } finally {
      _nativePromptOpen = false;
      if (mounted) {
        _scheduleAutoHide();
      }
    }
  }

  static String _formatTrackLabel(PlayerTrackInfo track) {
    final parts = <String>[
      if (track.title != null && track.title!.isNotEmpty) track.title!,
      if (track.language != null && track.language!.isNotEmpty)
        track.language!.toUpperCase(),
    ];
    return parts.isEmpty ? 'Track ${track.id}' : parts.join(' · ');
  }

  static String _hdrModeLabel(HdrDisplayMode mode, AppLocalizations l10n) {
    return switch (mode) {
      HdrDisplayMode.auto => l10n.hdrModeAuto,
      HdrDisplayMode.forceSdr => l10n.hdrModeForceSdr,
      HdrDisplayMode.hdr => l10n.hdrModeHdr,
    };
  }

  static String _formatClockTime(DateTime time) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final durationSec = widget.duration.inSeconds;
    final displayPosSec = (_uiState.pendingSeekSec ?? widget.position.inSeconds)
        .clamp(0, durationSec > 0 ? durationSec : 1 << 30);
    final remainingSec = durationSec > 0
        ? (durationSec - displayPosSec).clamp(0, durationSec)
        : 0;
    final now = DateTime.now();
    final currentTimeText = _formatClockTime(now);
    final endsAtText = durationSec > 0
        ? l10n.endsAtLabel(
            _formatClockTime(now.add(Duration(seconds: remainingSec))),
          )
        : null;

    final actions = _actions;
    final showOverlay =
        _uiState.isOverlayVisible && widget.playbackError == null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.isBuffering && widget.playbackError == null)
            const Center(child: CircularProgressIndicator()),
          if (_uiState.pendingSeekSec != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.82),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.7),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      TvPlayerUiState.formatSeekDelta(_uiState.seekDeltaSec),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatPlaybackTime(displayPosSec),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // Main 2-tier TV overlay (top header + bottom timeline & actions)
          IgnorePointer(
            ignoring: !showOverlay,
            child: AnimatedOpacity(
              opacity: showOverlay ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xCC000000),
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xE6000000),
                    ],
                    stops: [0.0, 0.24, 0.62, 1.0],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 36,
                      vertical: 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top bar: Title + Episode + Ends at
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.title,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (widget.episodeSubtitle != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      widget.episodeSubtitle!,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            color: Colors.white.withValues(
                                              alpha: 0.78,
                                            ),
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    currentTimeText,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                  if (endsAtText != null)
                                    Text(
                                      endsAtText,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: Colors.white.withValues(
                                              alpha: 0.78,
                                            ),
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        // Tier 1: TV Timeline
                        _TvTimelineBar(
                          positionSec: displayPosSec,
                          actualPositionSec: widget.position.inSeconds,
                          durationSec: durationSec,
                          focused: _uiState.zone == TvOverlayZone.timeline,
                          isPreviewing: _uiState.pendingSeekSec != null,
                        ),
                        const SizedBox(height: 4),
                        // Tier 2: Action Row (compact pill buttons)
                        Row(
                          children: [
                            for (var i = 0; i < actions.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              _TvActionPill(
                                icon: _iconForAction(actions[i]),
                                label: _labelForAction(actions[i], l10n),
                                reserveLabels:
                                    actions[i] == TvPlayerAction.playPause
                                    ? ['Pause', l10n.playButton]
                                    : const [],
                                focused:
                                    _uiState.zone == TvOverlayZone.actions &&
                                    _uiState.actionIndex == i,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Next episode prompt card (bottom-right)
          if (widget.showNextEpisodePrompt && widget.nextEpisode != null)
            Positioned(
              right: 36,
              bottom: showOverlay ? 168 : 36,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _uiState.zone == TvOverlayZone.nextEpisodePrompt
                        ? colorScheme.primary
                        : Colors.white.withValues(alpha: 0.2),
                    width: 2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TvPromptChip(
                      label: l10n.watchCreditsButton,
                      focused:
                          _uiState.zone == TvOverlayZone.nextEpisodePrompt &&
                          _uiState.nextEpisodeButtonIndex == 0,
                      primary: false,
                    ),
                    const SizedBox(width: 10),
                    _TvPromptChip(
                      icon: Icons.skip_next_rounded,
                      label: l10n.nextEpisodeButton(
                        formatEpisodeCode(widget.nextEpisode!),
                      ),
                      focused:
                          _uiState.zone == TvOverlayZone.nextEpisodePrompt &&
                          _uiState.nextEpisodeButtonIndex == 1,
                      primary: true,
                    ),
                  ],
                ),
              ),
            ),
          // Right translucent Side Panel for Episodes / Audio / Subtitles / HDR
          if (_uiState.isSidePanelOpen && widget.playbackError == null)
            Align(
              alignment: Alignment.centerRight,
              child: _buildSidePanel(context, _uiState.sidePanel!, l10n),
            ),
          if (widget.playbackError != null)
            _buildErrorOverlay(context, theme, l10n, widget.playbackError!),
        ],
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
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            margin: const EdgeInsets.all(32),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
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
                  size: 52,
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
                      color: Colors.white.withValues(alpha: 0.82),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canRetry) ...[
                      GestureDetector(
                        onTap: widget.onRetry,
                        child: _TvPromptChip(
                          icon: Icons.refresh_rounded,
                          label: l10n.retry,
                          focused: _errorButtonIndex == 0,
                          primary: true,
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                    GestureDetector(
                      onTap: widget.onExit,
                      child: _TvPromptChip(
                        icon: Icons.arrow_back_rounded,
                        label: l10n.backButton,
                        focused: !canRetry || _errorButtonIndex == 1,
                        primary: false,
                      ),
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

  IconData _iconForAction(TvPlayerAction action) {
    return switch (action) {
      TvPlayerAction.playPause =>
        widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      TvPlayerAction.episodes => Icons.video_library_rounded,
      TvPlayerAction.nextEpisode => Icons.skip_next_rounded,
      TvPlayerAction.audio => Icons.audiotrack_rounded,
      TvPlayerAction.subtitles => Icons.subtitles_rounded,
      TvPlayerAction.hdr => Icons.hdr_on_rounded,
    };
  }

  String _labelForAction(TvPlayerAction action, AppLocalizations l10n) {
    return switch (action) {
      TvPlayerAction.playPause => widget.isPlaying ? 'Pause' : l10n.playButton,
      TvPlayerAction.episodes => l10n.episodesTitle,
      TvPlayerAction.nextEpisode =>
        widget.nextEpisode != null
            ? formatEpisodeCode(widget.nextEpisode!)
            : l10n.episodesTitle,
      TvPlayerAction.audio => l10n.audioTracksTitle,
      TvPlayerAction.subtitles => l10n.subtitleTracksTitle,
      TvPlayerAction.hdr => l10n.hdrModeTitle,
    };
  }

  Widget _buildSidePanel(
    BuildContext context,
    TvSidePanelKind kind,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (panelTitle, panelIcon, items) = _sidePanelEntries(kind, l10n);

    return Container(
      width: 390,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.92),
        border: Border(
          left: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              child: Row(
                children: [
                  Icon(panelIcon, color: colorScheme.primary, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      panelTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: Colors.white.withValues(alpha: 0.14)),
            Expanded(
              child: ListView.builder(
                controller: _panelScrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                itemExtent: _panelItemHeight,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final entry = items[index];
                  final focused = index == _uiState.sidePanelIndex;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: focused
                          ? colorScheme.primary.withValues(alpha: 0.28)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: focused
                            ? colorScheme.primary
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          entry.active
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: entry.active
                              ? colorScheme.primary
                              : Colors.white.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            entry.label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: focused || entry.active
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  (String, IconData, List<({String label, bool active})>) _sidePanelEntries(
    TvSidePanelKind kind,
    AppLocalizations l10n,
  ) {
    switch (kind) {
      case TvSidePanelKind.episodes:
        final current = widget.currentEpisode;
        final sorted = _sortedEpisodes;
        return (
          l10n.episodesTitle,
          Icons.video_library_rounded,
          [
            for (final ep in sorted)
              (
                label:
                    '${formatEpisodeCode(ep)}${ep.title.isNotEmpty ? ' · ${ep.title}' : ''}',
                active:
                    current != null &&
                    ((current.id != null && ep.id == current.id) ||
                        (ep.season == current.season &&
                            ep.episode == current.episode)),
              ),
          ],
        );
      case TvSidePanelKind.audio:
        return (
          l10n.audioTracksTitle,
          Icons.audiotrack_rounded,
          [
            for (final t in widget.audioTracks)
              (
                label: _formatTrackLabel(t),
                active: t.id == widget.selectedAudioId,
              ),
          ],
        );
      case TvSidePanelKind.subtitles:
        return (
          l10n.subtitleTracksTitle,
          Icons.subtitles_rounded,
          [
            (
              label: l10n.subtitleOff,
              active: widget.selectedSubtitleId == 'no',
            ),
            for (final t in widget.subtitleTracks)
              (
                label: _formatTrackLabel(t),
                active: t.id == widget.selectedSubtitleId,
              ),
            (label: '${l10n.externalSubtitleTitle}…', active: false),
          ],
        );
      case TvSidePanelKind.hdr:
        return (
          l10n.hdrModeTitle,
          Icons.hdr_on_rounded,
          [
            for (final m in HdrDisplayMode.values)
              (label: _hdrModeLabel(m, l10n), active: m == widget.hdrMode),
          ],
        );
    }
  }
}

class _TvTimelineBar extends StatelessWidget {
  const _TvTimelineBar({
    required this.positionSec,
    required this.actualPositionSec,
    required this.durationSec,
    required this.focused,
    required this.isPreviewing,
  });

  final int positionSec;
  final int actualPositionSec;
  final int durationSec;
  final bool focused;
  final bool isPreviewing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ratio = durationSec > 0
        ? (positionSec / durationSec).clamp(0.0, 1.0)
        : 0.0;
    final actualRatio = durationSec > 0
        ? (actualPositionSec / durationSec).clamp(0.0, 1.0)
        : 0.0;
    final remainingSec = durationSec > 0
        ? (durationSec - positionSec).clamp(0, durationSec)
        : 0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: focused
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: focused ? colorScheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                formatPlaybackTime(positionSec),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '-${formatPlaybackTime(remainingSec)}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final thumbRadius = focused || isPreviewing ? 9.0 : 5.0;
              final trackHeight = focused || isPreviewing ? 8.0 : 5.0;
              final thumbX = (width * ratio).clamp(
                thumbRadius,
                (width - thumbRadius).clamp(thumbRadius, width),
              );

              return SizedBox(
                height: 22,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: trackHeight,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(trackHeight / 2),
                      ),
                    ),
                    if (isPreviewing)
                      Container(
                        width: width * actualRatio,
                        height: trackHeight,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(trackHeight / 2),
                        ),
                      ),
                    Container(
                      width: width * ratio,
                      height: trackHeight,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(trackHeight / 2),
                      ),
                    ),
                    Positioned(
                      left: thumbX - thumbRadius,
                      child: Container(
                        width: thumbRadius * 2,
                        height: thumbRadius * 2,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            if (focused || isPreviewing)
                              BoxShadow(
                                color: colorScheme.primary.withValues(
                                  alpha: 0.85,
                                ),
                                blurRadius: 10,
                                spreadRadius: 2,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TvActionPill extends StatelessWidget {
  const _TvActionPill({
    required this.icon,
    required this.label,
    required this.focused,
    this.reserveLabels = const [],
  });

  final IconData icon;
  final String label;
  final bool focused;
  final List<String> reserveLabels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: focused ? colorScheme.onPrimary : Colors.white,
      fontWeight: FontWeight.w600,
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: focused
            ? colorScheme.primary
            : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: focused ? Colors.white : Colors.white.withValues(alpha: 0.2),
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 18,
            color: focused ? colorScheme.onPrimary : Colors.white,
          ),
          const SizedBox(width: 6),
          if (reserveLabels.isEmpty)
            Text(label, style: labelStyle)
          else
            Stack(
              alignment: Alignment.center,
              children: [
                for (final reserved in reserveLabels)
                  Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Text(reserved, style: labelStyle),
                  ),
                Text(label, style: labelStyle),
              ],
            ),
        ],
      ),
    );
  }
}

class _TvPromptChip extends StatelessWidget {
  const _TvPromptChip({
    this.icon,
    required this.label,
    required this.focused,
    required this.primary,
  });

  final IconData? icon;
  final String label;
  final bool focused;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bg = focused
        ? (primary ? colorScheme.primary : Colors.white)
        : (primary
              ? colorScheme.primary.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.14));
    final fg = focused
        ? (primary ? colorScheme.onPrimary : Colors.black)
        : Colors.white;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: focused ? Colors.white : Colors.white.withValues(alpha: 0.3),
          width: 2,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
