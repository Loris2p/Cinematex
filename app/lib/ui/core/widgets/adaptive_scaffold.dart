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
  /// adaptive navigation rail (while remaining in [NavigationBar] on compact
  /// screens).
  final bool isFooter;
}

/// Interactive item anchored in the adaptive navigation rail footer.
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
/// - `>= 600 px` (Expanded): left adaptive navigation rail (extended on wide
///   screens or when focused)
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
  static const double collapsedRailWidth = 64;
  static const double extendedRailWidth = 168;
  static const Key railKey = ValueKey<String>('adaptive_navigation_rail');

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
    final moved = primary is FocusScopeNode
        ? false
        : (primary?.focusInDirection(intent.direction) ?? false);
    if (!moved && intent.direction == bridgeDirection) {
      if (targetScope.focusedChild == null) {
        final firstFocusable = targetScope.traversalDescendants
            .where((node) => node.canRequestFocus)
            .firstOrNull;
        if (firstFocusable != null) {
          firstFocusable.requestFocus();
          return true;
        }
      }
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
                      child: _AdaptiveNavigationRail(
                        key: AdaptiveScaffold.railKey,
                        extended: extended,
                        leading: widget.leading,
                        trailing: hasStructuredFooter ? null : widget.trailing,
                        mainItems: [
                          for (final idx in mainIndices)
                            (
                              destination: widget.destinations[idx],
                              selected: widget.selectedIndex == idx,
                              onTap: () => widget.onDestinationSelected(idx),
                            ),
                        ],
                        footerLeadingActions: widget.footerLeadingActions,
                        footerDestinations: [
                          for (final idx in footerIndices)
                            (
                              destination: widget.destinations[idx],
                              selected: widget.selectedIndex == idx,
                              onTap: () => widget.onDestinationSelected(idx),
                            ),
                        ],
                        footerTrailingActions: widget.footerTrailingActions,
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

typedef _RailDestinationItem = ({
  AdaptiveDestination destination,
  bool selected,
  VoidCallback onTap,
});

class _AdaptiveNavigationRail extends StatelessWidget {
  const _AdaptiveNavigationRail({
    super.key,
    required this.extended,
    required this.mainItems,
    required this.footerLeadingActions,
    required this.footerDestinations,
    required this.footerTrailingActions,
    this.leading,
    this.trailing,
  });

  final bool extended;
  final Widget? leading;
  final Widget? trailing;
  final List<_RailDestinationItem> mainItems;
  final List<AdaptiveRailFooterAction> footerLeadingActions;
  final List<_RailDestinationItem> footerDestinations;
  final List<AdaptiveRailFooterAction> footerTrailingActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor =
        theme.navigationRailTheme.backgroundColor ?? theme.colorScheme.surface;
    final hasStructuredFooter =
        footerLeadingActions.isNotEmpty ||
        footerDestinations.isNotEmpty ||
        footerTrailingActions.isNotEmpty;

    return Material(
      color: backgroundColor,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: extended
            ? AdaptiveScaffold.extendedRailWidth
            : AdaptiveScaffold.collapsedRailWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null)
              SizedBox(
                width: AdaptiveScaffold.collapsedRailWidth,
                child: Center(child: leading),
              ),
            const SizedBox(height: 8),
            for (final item in mainItems)
              _RailTile(
                extended: extended,
                label: item.destination.label,
                tooltip: item.destination.label,
                icon: item.selected
                    ? item.destination.selectedIcon
                    : item.destination.icon,
                selected: item.selected,
                onTap: item.onTap,
              ),
            if (hasStructuredFooter) ...[
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final action in footerLeadingActions)
                      _RailTile(
                        extended: extended,
                        label: action.label,
                        tooltip: action.tooltip ?? action.label,
                        icon: action.icon,
                        customIcon: action.customIcon,
                        selected: false,
                        onTap: action.onTap,
                      ),
                    for (final item in footerDestinations)
                      _RailTile(
                        extended: extended,
                        label: item.destination.label,
                        tooltip: item.destination.label,
                        icon: item.selected
                            ? item.destination.selectedIcon
                            : item.destination.icon,
                        selected: item.selected,
                        onTap: item.onTap,
                      ),
                    for (final action in footerTrailingActions)
                      _RailTile(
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
            ] else if (trailing != null)
              Expanded(
                child: Align(alignment: Alignment.bottomLeft, child: trailing!),
              )
            else
              const Spacer(),
          ],
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({
    required this.extended,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.icon,
    this.customIcon,
  });

  static const double _horizontalMargin = 8;
  static const double _collapsedIconSlotWidth =
      AdaptiveScaffold.collapsedRailWidth - (_horizontalMargin * 2);
  static const double _innerExtendedWidth =
      AdaptiveScaffold.extendedRailWidth - (_horizontalMargin * 2);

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

    return TooltipVisibility(
      visible: !extended,
      child: Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _horizontalMargin,
            vertical: 2,
          ),
          child: Material(
            color: selected ? indicatorColor : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(22),
              child: SizedBox(
                height: 44,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.centerStart,
                    minWidth: _innerExtendedWidth,
                    maxWidth: _innerExtendedWidth,
                    minHeight: 44,
                    maxHeight: 44,
                    child: Row(
                      children: [
                        SizedBox(
                          width: _collapsedIconSlotWidth,
                          height: 44,
                          child: Center(child: leadingWidget),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: AnimatedOpacity(
                              opacity: extended ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOut,
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: labelStyle,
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
          ),
        ),
      ),
    );
  }
}
