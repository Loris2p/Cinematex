import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_preset.dart';

/// Destination descriptor for [AdaptiveScaffold].
final class AdaptiveDestination {
  const AdaptiveDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.isFooter = false,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// When true, this destination is anchored at the bottom of the
  /// [NavigationRail] (while remaining in [NavigationBar] on compact screens).
  final bool isFooter;
}

/// Interactive item anchored in the [NavigationRail] footer.
final class AdaptiveRailFooterAction {
  const AdaptiveRailFooterAction({
    required this.label,
    required this.onTap,
    this.icon,
    this.customIcon,
    this.tooltip,
  }) : assert(icon != null || customIcon != null);

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? customIcon;
  final String? tooltip;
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
    this.footerLeadingActions = const [],
    this.footerTrailingActions = const [],
  });

  static const double compactBreakpoint = 600;
  static const double extendedRailBreakpoint = 1040;

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<AdaptiveDestination> destinations;
  final Widget body;
  final Widget? leading;
  final Widget? trailing;

  /// Actions rendered at the bottom of the rail, above footer destinations.
  final List<AdaptiveRailFooterAction> footerLeadingActions;

  /// Actions rendered at the bottom of the rail, below footer destinations.
  final List<AdaptiveRailFooterAction> footerTrailingActions;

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
  bool _isRailFocused = false;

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
      if (targetScope.focusedChild == null) {
        targetScope.nextFocus();
      }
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
        final extended =
            _isRailFocused || width >= tokens.railExtendedBreakpoint;

        final mainIndices = <int>[];
        final footerIndices = <int>[];
        for (var i = 0; i < widget.destinations.length; i++) {
          if (widget.destinations[i].isFooter) {
            footerIndices.add(i);
          } else {
            mainIndices.add(i);
          }
        }
        final railSelectedPos = mainIndices.indexOf(widget.selectedIndex);
        final hasStructuredFooter =
            footerIndices.isNotEmpty ||
            widget.footerLeadingActions.isNotEmpty ||
            widget.footerTrailingActions.isNotEmpty;

        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                Actions(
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
                  child: FocusScope(
                    node: _railFocusNode,
                    onFocusChange: (hasFocus) {
                      if (_isRailFocused != hasFocus) {
                        setState(() => _isRailFocused = hasFocus);
                      }
                    },
                    child: ClipRRect(
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(8),
                      ),
                      child: NavigationRail(
                        selectedIndex: railSelectedPos >= 0
                            ? railSelectedPos
                            : null,
                        onDestinationSelected: (railIdx) {
                          widget.onDestinationSelected(mainIndices[railIdx]);
                        },
                        extended: extended,
                        labelType: NavigationRailLabelType.none,
                        leading: widget.leading,
                        trailing: hasStructuredFooter
                            ? _RailFooterColumn(
                                extended: extended,
                                leadingActions: widget.footerLeadingActions,
                                footerDestinations: [
                                  for (final idx in footerIndices)
                                    (
                                      destination: widget.destinations[idx],
                                      selected: widget.selectedIndex == idx,
                                      onTap: () =>
                                          widget.onDestinationSelected(idx),
                                    ),
                                ],
                                trailingActions: widget.footerTrailingActions,
                              )
                            : widget.trailing,
                        destinations: [
                          for (final idx in mainIndices)
                            NavigationRailDestination(
                              icon: Icon(widget.destinations[idx].icon),
                              selectedIcon: Icon(
                                widget.destinations[idx].selectedIcon,
                              ),
                              label: Text(widget.destinations[idx].label),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (tokens.showRailDivider)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: VerticalDivider(width: 1, thickness: 1),
                  ),
                Expanded(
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
                    child: FocusScope(
                      node: _bodyFocusNode,
                      autofocus: true,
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

class _RailFooterColumn extends StatelessWidget {
  const _RailFooterColumn({
    required this.extended,
    required this.leadingActions,
    required this.footerDestinations,
    required this.trailingActions,
  });

  final bool extended;
  final List<AdaptiveRailFooterAction> leadingActions;
  final List<
    ({AdaptiveDestination destination, bool selected, VoidCallback onTap})
  >
  footerDestinations;
  final List<AdaptiveRailFooterAction> trailingActions;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in leadingActions)
                _RailFooterTile(
                  extended: extended,
                  label: action.label,
                  tooltip: action.tooltip ?? action.label,
                  icon: action.icon,
                  customIcon: action.customIcon,
                  selected: false,
                  onTap: action.onTap,
                ),
              for (final item in footerDestinations)
                _RailFooterTile(
                  extended: extended,
                  label: item.destination.label,
                  tooltip: item.destination.label,
                  icon: item.selected
                      ? item.destination.selectedIcon
                      : item.destination.icon,
                  selected: item.selected,
                  onTap: item.onTap,
                ),
              for (final action in trailingActions)
                _RailFooterTile(
                  extended: extended,
                  label: action.label,
                  tooltip: action.tooltip ?? action.label,
                  icon: action.icon,
                  customIcon: action.customIcon,
                  selected: false,
                  onTap: action.onTap,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailFooterTile extends StatelessWidget {
  const _RailFooterTile({
    required this.extended,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.icon,
    this.customIcon,
  });

  final bool extended;
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? customIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final railTheme = theme.navigationRailTheme;
    final indicatorColor =
        railTheme.indicatorColor ??
        theme.colorScheme.primary.withValues(alpha: 0.2);
    final iconColor = selected
        ? (railTheme.selectedIconTheme?.color ?? theme.colorScheme.primary)
        : theme.colorScheme.onSurfaceVariant;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      color: selected
          ? theme.colorScheme.onSurface
          : theme.colorScheme.onSurfaceVariant,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
    );

    final leadingWidget = customIcon ?? Icon(icon, size: 24, color: iconColor);

    final content = extended
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
              width: 160,
              height: 44,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  SizedBox(width: 28, child: Center(child: leadingWidget)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ),
                ],
              ),
            ),
          )
        : SizedBox(width: 56, height: 44, child: Center(child: leadingWidget));

    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected ? indicatorColor : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            child: content,
          ),
        ),
      ),
    );
  }
}
