import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_preset.dart';

/// Destination descriptor for [AdaptiveScaffold].
final class AdaptiveDestination {
  const AdaptiveDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Width-only responsive shell scaffold (zero OS branching):
/// - `< 600 px` (Compact): bottom [NavigationBar]
/// - `>= 600 px` (Expanded): left [NavigationRail] (extended on wide screens)
class AdaptiveScaffold extends StatefulWidget {
  const AdaptiveScaffold({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    required this.body,
    this.leading,
    this.trailing,
  });

  static const double compactBreakpoint = 600;
  static const double extendedRailBreakpoint = 1040;

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AdaptiveDestination> destinations;
  final Widget body;
  final Widget? leading;
  final Widget? trailing;

  @override
  State<AdaptiveScaffold> createState() => _AdaptiveScaffoldState();
}

class _AdaptiveScaffoldState extends State<AdaptiveScaffold> {
  final FocusScopeNode _railFocusNode = FocusScopeNode(
    debugLabel: 'AdaptiveScaffoldRail',
  );
  final FocusScopeNode _bodyFocusNode = FocusScopeNode(
    debugLabel: 'AdaptiveScaffoldBody',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _bodyFocusNode.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(covariant AdaptiveScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _bodyFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _railFocusNode.dispose();
    _bodyFocusNode.dispose();
    super.dispose();
  }

  Object? _handleDirectionalFocus(
    DirectionalFocusIntent intent, {
    required TraversalDirection bridgeDirection,
    required FocusScopeNode targetScope,
  }) {
    final primary = FocusManager.instance.primaryFocus;
    final moved = primary?.focusInDirection(intent.direction) ?? false;
    if (!moved && intent.direction == bridgeDirection) {
      targetScope.requestFocus();
      return true;
    }
    return moved;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < AdaptiveScaffold.compactBreakpoint) {
          return Scaffold(
            body: SafeArea(child: widget.body),
            bottomNavigationBar: NavigationBar(
              selectedIndex: widget.selectedIndex,
              onDestinationSelected: widget.onDestinationSelected,
              destinations: [
                for (final dest in widget.destinations)
                  NavigationDestination(
                    icon: Icon(dest.icon),
                    selectedIcon: Icon(dest.selectedIcon),
                    label: dest.label,
                  ),
              ],
            ),
          );
        }

        final tokens = CinematexThemeTokens.of(context);
        final extended = width >= tokens.railExtendedBreakpoint;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                FocusScope(
                  node: _railFocusNode,
                  child: Actions(
                    actions: <Type, Action<Intent>>{
                      DirectionalFocusIntent:
                          CallbackAction<DirectionalFocusIntent>(
                            onInvoke: (intent) => _handleDirectionalFocus(
                              intent,
                              bridgeDirection: TraversalDirection.right,
                              targetScope: _bodyFocusNode,
                            ),
                          ),
                    },
                    child: NavigationRail(
                      selectedIndex: widget.selectedIndex,
                      onDestinationSelected: widget.onDestinationSelected,
                      extended: extended,
                      labelType: extended
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      leading: widget.leading,
                      trailing: widget.trailing,
                      destinations: [
                        for (final dest in widget.destinations)
                          NavigationRailDestination(
                            icon: Icon(dest.icon),
                            selectedIcon: Icon(dest.selectedIcon),
                            label: Text(dest.label),
                          ),
                      ],
                    ),
                  ),
                ),
                if (tokens.showRailDivider)
                  const VerticalDivider(width: 1, thickness: 1),
                Expanded(
                  child: FocusScope(
                    node: _bodyFocusNode,
                    autofocus: true,
                    child: Actions(
                      actions: <Type, Action<Intent>>{
                        DirectionalFocusIntent:
                            CallbackAction<DirectionalFocusIntent>(
                              onInvoke: (intent) => _handleDirectionalFocus(
                                intent,
                                bridgeDirection: TraversalDirection.left,
                                targetScope: _railFocusNode,
                              ),
                            ),
                      },
                      child: widget.body,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
