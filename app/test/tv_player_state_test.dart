import 'package:cinematex_app/ui/features/player/view_models/tv_player_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final defaultActions = TvPlayerUiState.availableActions(
    hasEpisodes: true,
    hasNextEpisode: true,
    supportsHdr: false,
  );

  group('TvPlayerUiState', () {
    test('overlay hidden: Select toggles play/pause and shows actions', () {
      const state = TvPlayerUiState(zone: TvOverlayZone.hidden);
      final res = state.handleKey(
        LogicalKeyboardKey.select,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 120,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );

      expect(res.handled, isTrue);
      expect(res.command, isA<TvTogglePlayPause>());
      expect(res.state.zone, TvOverlayZone.actions);
      expect(res.state.actionIndex, 0);
    });

    test('overlay hidden: ArrowLeft/Right accumulates accelerated seek', () {
      const state = TvPlayerUiState(zone: TvOverlayZone.hidden);
      final t0 = DateTime(2026, 1, 1, 20, 0, 0);

      final r1 = state.handleKey(
        LogicalKeyboardKey.arrowRight,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 100,
        durationSec: 1800,
        showNextEpisodePrompt: false,
        now: t0,
      );
      expect(r1.state.pendingSeekSec, 110);
      expect(r1.state.seekDeltaSec, 10);
      expect((r1.command! as TvScheduleSeek).targetSec, 110);
      expect((r1.command! as TvScheduleSeek).immediate, isFalse);

      // Consecutive tap within 1.2s accelerates to +30s -> 140s (+40s total).
      final r2 = r1.state.handleKey(
        LogicalKeyboardKey.arrowRight,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 100,
        durationSec: 1800,
        showNextEpisodePrompt: false,
        now: t0.add(const Duration(milliseconds: 300)),
      );
      expect(r2.state.pendingSeekSec, 140);
      expect(r2.state.seekDeltaSec, 40);
      expect((r2.command! as TvScheduleSeek).targetSec, 140);
    });

    test('overlay hidden: Back dismisses next-episode prompt before exit', () {
      const state = TvPlayerUiState(zone: TvOverlayZone.hidden);

      final rPrompt = state.handleKey(
        LogicalKeyboardKey.goBack,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 1770,
        durationSec: 1800,
        showNextEpisodePrompt: true,
      );
      expect(rPrompt.command, isA<TvDismissNextEpisodePrompt>());

      final rExit = state.handleKey(
        LogicalKeyboardKey.goBack,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 1770,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(rExit.command, isA<TvExitPlayer>());
    });

    test('actions <-> timeline navigation and opening side panel', () {
      const state = TvPlayerUiState(zone: TvOverlayZone.actions);

      // Up moves to timeline
      final onTimeline = state.handleKey(
        LogicalKeyboardKey.arrowUp,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(onTimeline.state.zone, TvOverlayZone.timeline);

      // Down returns to actions
      final backToActions = onTimeline.state.handleKey(
        LogicalKeyboardKey.arrowDown,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(backToActions.state.zone, TvOverlayZone.actions);

      // Right moves from playPause (0) to episodes (1), Select opens episodes panel
      final onEpisodes = backToActions.state.handleKey(
        LogicalKeyboardKey.arrowRight,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(onEpisodes.state.actionIndex, 1);

      final openPanel = onEpisodes.state.handleKey(
        LogicalKeyboardKey.select,
        actions: defaultActions,
        sidePanelItemCount: 0,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(openPanel.command, isA<TvOpenSidePanel>());
      expect(
        (openPanel.command! as TvOpenSidePanel).kind,
        TvSidePanelKind.episodes,
      );
    });

    test('side panel navigates items, selects, and closes with Left/Back', () {
      final state = const TvPlayerUiState().openSidePanel(
        TvSidePanelKind.audio,
        initialIndex: 0,
      );

      final down = state.handleKey(
        LogicalKeyboardKey.arrowDown,
        actions: defaultActions,
        sidePanelItemCount: 3,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(down.state.sidePanelIndex, 1);

      final select = down.state.handleKey(
        LogicalKeyboardKey.enter,
        actions: defaultActions,
        sidePanelItemCount: 3,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(select.state.zone, TvOverlayZone.actions);
      expect(select.state.sidePanel, isNull);
      expect(select.command, isA<TvSelectSidePanelItem>());
      final cmd = select.command! as TvSelectSidePanelItem;
      expect(cmd.kind, TvSidePanelKind.audio);
      expect(cmd.index, 1);

      final closeLeft = state.handleKey(
        LogicalKeyboardKey.arrowLeft,
        actions: defaultActions,
        sidePanelItemCount: 3,
        currentPositionSec: 60,
        durationSec: 1800,
        showNextEpisodePrompt: false,
      );
      expect(closeLeft.state.zone, TvOverlayZone.actions);
      expect(closeLeft.state.sidePanel, isNull);
    });

    test('formats signed seek deltas clearly', () {
      expect(TvPlayerUiState.formatSeekDelta(10), '+10s');
      expect(TvPlayerUiState.formatSeekDelta(-60), '-1m');
      expect(TvPlayerUiState.formatSeekDelta(90), '+1m30s');
    });
  });
}
