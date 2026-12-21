import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_preset.dart';

/// Unified interactive card supporting touch, mouse hover/click,
/// desktop keyboard navigation and Android TV D-Pad focus/select.
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.child,
    this.onPressed,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius,
    this.focusColor,
    this.backgroundColor,
    this.padding = EdgeInsets.zero,
    this.scaleOnFocus = 1.04,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final ValueChanged<bool>? onFocusChange;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius? borderRadius;
  final Color? focusColor;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final double scaleOnFocus;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
  bool _focused = false;
  bool _hovered = false;

  bool get _highlighted => _focused || _hovered;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = CinematexThemeTokens.of(context);
    final activeBorderColor = widget.focusColor ?? tokens.focusColor;
    final radius =
        widget.borderRadius ?? BorderRadius.circular(tokens.cardRadius);
    final fillColor =
        widget.backgroundColor ?? colorScheme.surfaceContainerHigh;

    return FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: widget.onPressed != null,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (value) {
        if (_focused != value) {
          setState(() => _focused = value);
          widget.onFocusChange?.call(value);
        }
      },
      onShowHoverHighlight: (value) {
        if (_hovered != value) {
          setState(() => _hovered = value);
        }
      },
      child: AnimatedScale(
        scale: _focused ? widget.scaleOnFocus : (_hovered ? 1.02 : 1.0),
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: radius,
            border: Border.all(
              color: _focused
                  ? activeBorderColor
                  : _hovered
                  ? activeBorderColor.withValues(alpha: 0.55)
                  : colorScheme.outlineVariant.withValues(alpha: 0.35),
              width: _focused ? tokens.focusBorderWidth : 1.2,
            ),
            boxShadow: _highlighted
                ? [
                    BoxShadow(
                      color: activeBorderColor.withValues(
                        alpha: _focused ? 0.32 : 0.16,
                      ),
                      blurRadius: _focused ? 18 : 10,
                      spreadRadius: _focused ? 1 : 0,
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onPressed,
              borderRadius: radius,
              canRequestFocus: false,
              child: Padding(padding: widget.padding, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}
