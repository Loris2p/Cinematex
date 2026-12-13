import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Active focus zone inside the Android TV player overlay.
enum TvOverlayZone { hidden, timeline, actions, sidePanel, nextEpisodePrompt }

/// Action buttons available in the bottom TV control bar.
enum TvPlayerAction { playPause, episodes, nextEpisode, audio, subtitles, hdr }

/// Right-side panel content types on Android TV.
enum TvSidePanelKind { episodes, audio, subtitles, hdr }

/// Command emitted by [TvPlayerUiState.handleKey] for the player view to run.
sealed class TvPlayerCommand {
  const TvPlayerCommand();
}

final class TvTogglePlayPause extends TvPlayerCommand {
  const TvTogglePlayPause();
}

final class TvScheduleSeek extends TvPlayerCommand {
  const TvScheduleSeek(this.targetSec, {this.immediate = false});

  final int targetSec;
  final bool immediate;
}

final class TvPlayNextEpisode extends TvPlayerCommand {
  const TvPlayNextEpisode();
}

final class TvDismissNextEpisodePrompt extends TvPlayerCommand {
  const TvDismissNextEpisodePrompt();
}

final class TvOpenSidePanel extends TvPlayerCommand {
  const TvOpenSidePanel(this.kind);

  final TvSidePanelKind kind;
}

final class TvSelectSidePanelItem extends TvPlayerCommand {
  const TvSelectSidePanelItem(this.kind, this.index);

  final TvSidePanelKind kind;
  final int index;
}

final class TvExitPlayer extends TvPlayerCommand {
  const TvExitPlayer();
}

/// Result of handling a single remote/keyboard key in [TvPlayerUiState].
typedef TvKeyResult = ({
  TvPlayerUiState state,
  TvPlayerCommand? command,
  bool handled,
});

/// Pure, immutable D-pad state machine for the Android TV player overlay.
///
/// Decoupled from Flutter's `FocusTraversal` so remote controls never lose
/// focus over a native `PlatformView` (`AndroidViewSurface`).
@immutable
final class TvPlayerUiState {
  const TvPlayerUiState({
    this.zone = TvOverlayZone.actions,
    this.actionIndex = 0,
    this.sidePanel,
    this.sidePanelIndex = 0,
    this.nextEpisodeButtonIndex = 1,
    this.pendingSeekSec,
    this.seekDeltaSec = 0,
    this.lastSeekDirection = 0,
    this.seekStepIndex = 0,
    this.lastSeekAt,
  });

  static const Duration seekDebounce = Duration(milliseconds: 400);
  static const Duration autoHideDelay = Duration(milliseconds: 4500);
  static const List<int> seekSteps = <int>[10, 30, 60];

  final TvOverlayZone zone;
  final int actionIndex;
  final TvSidePanelKind? sidePanel;
  final int sidePanelIndex;

  /// `0` = Watch credits, `1` = Next episode.
  final int nextEpisodeButtonIndex;

  /// Preview target position in seconds while debounced scrubbing is active.
  final int? pendingSeekSec;

  /// Accumulated delta in seconds shown in the center seek HUD.
  final int seekDeltaSec;

  final int lastSeekDirection;
  final int seekStepIndex;
  final DateTime? lastSeekAt;

  bool get isOverlayVisible => zone != TvOverlayZone.hidden;
  bool get isSidePanelOpen =>
      zone == TvOverlayZone.sidePanel && sidePanel != null;

  /// Computes the ordered list of bottom-bar actions for the current media.
  static List<TvPlayerAction> availableActions({
    required bool hasEpisodes,
    required bool hasNextEpisode,
    required bool supportsHdr,
  }) {
    return <TvPlayerAction>[
      TvPlayerAction.playPause,
      if (hasEpisodes) TvPlayerAction.episodes,
      if (hasNextEpisode) TvPlayerAction.nextEpisode,
      TvPlayerAction.audio,
      TvPlayerAction.subtitles,
      if (supportsHdr) TvPlayerAction.hdr,
    ];
  }

  /// Formats a signed delta in seconds (e.g. `+10s`, `-1m`, `+1m30s`).
  static String formatSeekDelta(int deltaSec) {
    final sign = deltaSec >= 0 ? '+' : '-';
    final absSec = deltaSec.abs();
    if (absSec < 60) return '$sign${absSec}s';
    final minutes = absSec ~/ 60;
    final rem = absSec % 60;
    return rem == 0 ? '$sign${minutes}m' : '$sign${minutes}m${rem}s';
  }

  TvPlayerUiState copyWith({
    TvOverlayZone? zone,
    int? actionIndex,
    TvSidePanelKind? sidePanel,
    bool clearSidePanel = false,
    int? sidePanelIndex,
    int? nextEpisodeButtonIndex,
    int? pendingSeekSec,
    bool clearPendingSeek = false,
    int? seekDeltaSec,
    int? lastSeekDirection,
    int? seekStepIndex,
    DateTime? lastSeekAt,
    bool clearLastSeekAt = false,
  }) {
    return TvPlayerUiState(
      zone: zone ?? this.zone,
      actionIndex: actionIndex ?? this.actionIndex,
      sidePanel: clearSidePanel ? null : (sidePanel ?? this.sidePanel),
      sidePanelIndex: sidePanelIndex ?? this.sidePanelIndex,
      nextEpisodeButtonIndex:
          nextEpisodeButtonIndex ?? this.nextEpisodeButtonIndex,
      pendingSeekSec: clearPendingSeek
          ? null
          : (pendingSeekSec ?? this.pendingSeekSec),
      seekDeltaSec: seekDeltaSec ?? this.seekDeltaSec,
      lastSeekDirection: lastSeekDirection ?? this.lastSeekDirection,
      seekStepIndex: seekStepIndex ?? this.seekStepIndex,
      lastSeekAt: clearLastSeekAt ? null : (lastSeekAt ?? this.lastSeekAt),
    );
  }

  /// Clears preview seek state once the debounced seek has been dispatched.
  TvPlayerUiState clearSeekPreview() {
    return copyWith(
      clearPendingSeek: true,
      seekDeltaSec: 0,
      lastSeekDirection: 0,
      seekStepIndex: 0,
      clearLastSeekAt: true,
    );
  }

  /// Opens [kind] in the right side panel with [initialIndex] selected.
  TvPlayerUiState openSidePanel(TvSidePanelKind kind, {int initialIndex = 0}) {
    return copyWith(
      zone: TvOverlayZone.sidePanel,
      sidePanel: kind,
      sidePanelIndex: initialIndex < 0 ? 0 : initialIndex,
    );
  }

  /// Hides the overlay cleanly (used by auto-hide timer).
  TvPlayerUiState hideOverlay() {
    return copyWith(zone: TvOverlayZone.hidden, clearSidePanel: true);
  }

  /// Handles a single D-pad / media remote key event.
  TvKeyResult handleKey(
    LogicalKeyboardKey key, {
    required List<TvPlayerAction> actions,
    required int sidePanelItemCount,
    required int currentPositionSec,
    required int durationSec,
    required bool showNextEpisodePrompt,
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();

    // Dedicated media transport keys work from any zone.
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      final nextZone = zone == TvOverlayZone.hidden
          ? TvOverlayZone.actions
          : zone;
      return (
        state: copyWith(zone: nextZone, actionIndex: 0),
        command: const TvTogglePlayPause(),
        handled: true,
      );
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      return _applyPreviewSeek(
        direction: 1,
        currentPositionSec: currentPositionSec,
        durationSec: durationSec,
        now: timestamp,
      );
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      return _applyPreviewSeek(
        direction: -1,
        currentPositionSec: currentPositionSec,
        durationSec: durationSec,
        now: timestamp,
      );
    }

    final isSelect = _isSelectKey(key);
    final isBack = _isBackKey(key);

    switch (zone) {
      case TvOverlayZone.hidden:
        if (isSelect) {
          return (
            state: copyWith(zone: TvOverlayZone.actions, actionIndex: 0),
            command: const TvTogglePlayPause(),
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowLeft) {
          return _applyPreviewSeek(
            direction: -1,
            currentPositionSec: currentPositionSec,
            durationSec: durationSec,
            now: timestamp,
          );
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          return _applyPreviewSeek(
            direction: 1,
            currentPositionSec: currentPositionSec,
            durationSec: durationSec,
            now: timestamp,
          );
        }
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown) {
          return (
            state: copyWith(zone: TvOverlayZone.actions, actionIndex: 0),
            command: null,
            handled: true,
          );
        }
        if (isBack) {
          if (showNextEpisodePrompt) {
            return (
              state: this,
              command: const TvDismissNextEpisodePrompt(),
              handled: true,
            );
          }
          return (state: this, command: const TvExitPlayer(), handled: true);
        }
        return (state: this, command: null, handled: false);

      case TvOverlayZone.timeline:
        if (key == LogicalKeyboardKey.arrowLeft) {
          return _applyPreviewSeek(
            direction: -1,
            currentPositionSec: currentPositionSec,
            durationSec: durationSec,
            now: timestamp,
          );
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          return _applyPreviewSeek(
            direction: 1,
            currentPositionSec: currentPositionSec,
            durationSec: durationSec,
            now: timestamp,
          );
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          return (
            state: copyWith(zone: TvOverlayZone.actions),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowUp && showNextEpisodePrompt) {
          return (
            state: copyWith(
              zone: TvOverlayZone.nextEpisodePrompt,
              nextEpisodeButtonIndex: 1,
            ),
            command: null,
            handled: true,
          );
        }
        if (isSelect) {
          if (pendingSeekSec != null) {
            final target = pendingSeekSec!;
            return (
              state: clearSeekPreview(),
              command: TvScheduleSeek(target, immediate: true),
              handled: true,
            );
          }
          return (
            state: this,
            command: const TvTogglePlayPause(),
            handled: true,
          );
        }
        if (isBack) {
          return (state: hideOverlay(), command: null, handled: true);
        }
        return (state: this, command: null, handled: false);

      case TvOverlayZone.actions:
        final count = actions.length;
        final safeIndex = count == 0 ? 0 : actionIndex.clamp(0, count - 1);
        if (key == LogicalKeyboardKey.arrowLeft && count > 0) {
          return (
            state: copyWith(actionIndex: (safeIndex - 1).clamp(0, count - 1)),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowRight && count > 0) {
          return (
            state: copyWith(actionIndex: (safeIndex + 1).clamp(0, count - 1)),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          return (
            state: copyWith(zone: TvOverlayZone.timeline),
            command: null,
            handled: true,
          );
        }
        if (isSelect && count > 0) {
          final action = actions[safeIndex];
          return switch (action) {
            TvPlayerAction.playPause => (
              state: this,
              command: const TvTogglePlayPause(),
              handled: true,
            ),
            TvPlayerAction.episodes => (
              state: this,
              command: const TvOpenSidePanel(TvSidePanelKind.episodes),
              handled: true,
            ),
            TvPlayerAction.nextEpisode => (
              state: hideOverlay(),
              command: const TvPlayNextEpisode(),
              handled: true,
            ),
            TvPlayerAction.audio => (
              state: this,
              command: const TvOpenSidePanel(TvSidePanelKind.audio),
              handled: true,
            ),
            TvPlayerAction.subtitles => (
              state: this,
              command: const TvOpenSidePanel(TvSidePanelKind.subtitles),
              handled: true,
            ),
            TvPlayerAction.hdr => (
              state: this,
              command: const TvOpenSidePanel(TvSidePanelKind.hdr),
              handled: true,
            ),
          };
        }
        if (isBack) {
          return (state: hideOverlay(), command: null, handled: true);
        }
        return (state: this, command: null, handled: false);

      case TvOverlayZone.sidePanel:
        final panel = sidePanel;
        if (panel == null) {
          return (
            state: copyWith(zone: TvOverlayZone.actions, clearSidePanel: true),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowUp && sidePanelItemCount > 0) {
          final next = (sidePanelIndex - 1).clamp(0, sidePanelItemCount - 1);
          return (
            state: copyWith(sidePanelIndex: next),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowDown && sidePanelItemCount > 0) {
          final next = (sidePanelIndex + 1).clamp(0, sidePanelItemCount - 1);
          return (
            state: copyWith(sidePanelIndex: next),
            command: null,
            handled: true,
          );
        }
        if (isSelect && sidePanelItemCount > 0) {
          final selected = sidePanelIndex.clamp(0, sidePanelItemCount - 1);
          return (
            state: copyWith(zone: TvOverlayZone.actions, clearSidePanel: true),
            command: TvSelectSidePanelItem(panel, selected),
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowLeft || isBack) {
          return (
            state: copyWith(zone: TvOverlayZone.actions, clearSidePanel: true),
            command: null,
            handled: true,
          );
        }
        return (state: this, command: null, handled: false);

      case TvOverlayZone.nextEpisodePrompt:
        if (key == LogicalKeyboardKey.arrowLeft) {
          return (
            state: copyWith(nextEpisodeButtonIndex: 0),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          return (
            state: copyWith(nextEpisodeButtonIndex: 1),
            command: null,
            handled: true,
          );
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          return (
            state: copyWith(zone: TvOverlayZone.timeline),
            command: null,
            handled: true,
          );
        }
        if (isSelect) {
          if (nextEpisodeButtonIndex == 0) {
            return (
              state: copyWith(zone: TvOverlayZone.actions),
              command: const TvDismissNextEpisodePrompt(),
              handled: true,
            );
          }
          return (
            state: hideOverlay(),
            command: const TvPlayNextEpisode(),
            handled: true,
          );
        }
        if (isBack) {
          return (
            state: hideOverlay(),
            command: const TvDismissNextEpisodePrompt(),
            handled: true,
          );
        }
        return (state: this, command: null, handled: false);
    }
  }

  TvKeyResult _applyPreviewSeek({
    required int direction,
    required int currentPositionSec,
    required int durationSec,
    required DateTime now,
  }) {
    final isConsecutive =
        lastSeekDirection == direction &&
        lastSeekAt != null &&
        now.difference(lastSeekAt!) <= const Duration(milliseconds: 1200);
    final nextStepIndex = isConsecutive
        ? (seekStepIndex + 1).clamp(0, seekSteps.length - 1)
        : 0;
    final step = seekSteps[nextStepIndex] * direction;

    final basePos = pendingSeekSec ?? currentPositionSec;
    final maxSec = durationSec > 0 ? durationSec : 1 << 30;
    final target = (basePos + step).clamp(0, maxSec);
    final nextDelta = (pendingSeekSec != null ? seekDeltaSec : 0) + step;

    final nextState = copyWith(
      pendingSeekSec: target,
      seekDeltaSec: nextDelta,
      lastSeekDirection: direction,
      seekStepIndex: nextStepIndex,
      lastSeekAt: now,
    );
    return (state: nextState, command: TvScheduleSeek(target), handled: true);
  }

  static bool _isSelectKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA;
  }

  static bool _isBackKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.browserBack ||
        key == LogicalKeyboardKey.gameButtonB;
  }
}
