import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Input kind hint forwarded to the native Android TV text dialog.
enum TvTextInputKind { text, email, password, number }

/// Bridge to the native Android TV text input dialog (`MainActivity.kt`).
final class TvTextInput {
  const TvTextInput._();

  static const MethodChannel _channel = MethodChannel(
    'dev.cinematex.app/tv_input',
  );

  static bool? _cachedIsTv;
  static Future<bool>? _pendingCheck;

  /// Returns `true` when running on an Android TV / Leanback device.
  static Future<bool> isAndroidTv() {
    final cached = _cachedIsTv;
    if (cached != null) return Future.value(cached);
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _cachedIsTv = false;
      return Future.value(false);
    }
    return _pendingCheck ??= _queryAndroidTv();
  }

  static Future<bool> _queryAndroidTv() async {
    try {
      final result = await _channel.invokeMethod<bool>('isAndroidTv');
      _cachedIsTv = result ?? false;
    } on PlatformException {
      _cachedIsTv = false;
    } on MissingPluginException {
      _cachedIsTv = false;
    }
    return _cachedIsTv!;
  }

  /// Opens the native Android `EditText` dialog so the TV IME D-pad works.
  static Future<String?> prompt({
    required String title,
    required String initialText,
    String? hint,
    bool obscureText = false,
    TvTextInputKind inputKind = TvTextInputKind.text,
  }) async {
    try {
      return await _channel.invokeMethod<String>('showTextInputDialog', {
        'title': title,
        'initialText': initialText,
        'hint': hint,
        'obscureText': obscureText,
        'inputType': inputKind.name,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// Drop-in text field that delegates input to a native Android `EditText` dialog
/// on Android TV while behaving as a standard Flutter field elsewhere.
class TvTextField extends StatefulWidget {
  const TvTextField({
    required this.controller,
    this.decoration = const InputDecoration(),
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.inputKind = TvTextInputKind.text,
    this.dialogTitle,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TvTextInputKind inputKind;
  final String? dialogTitle;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  bool _isTv = false;
  bool _dialogOpen = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    unawaited(_detectTv());
  }

  Future<void> _detectTv() async {
    final isTv = await TvTextInput.isAndroidTv();
    if (mounted && isTv != _isTv) {
      setState(() => _isTv = isTv);
    }
  }

  Future<void> _openTvDialog([FormFieldState<String>? formState]) async {
    if (_dialogOpen) return;
    _dialogOpen = true;
    try {
      final title =
          widget.dialogTitle ??
          widget.decoration.labelText ??
          widget.decoration.hintText ??
          '';
      final result = await TvTextInput.prompt(
        title: title,
        initialText: widget.controller.text,
        hint: widget.decoration.hintText,
        obscureText: widget.obscureText,
        inputKind: widget.inputKind,
      );
      if (result == null || !mounted) return;
      widget.controller.value = TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: result.length),
      );
      formState?.didChange(result);
      widget.onChanged?.call(result);
      widget.onSubmitted?.call(result);
    } finally {
      _dialogOpen = false;
    }
  }

  Widget _buildTvButtonField(
    BuildContext context, {
    FormFieldState<String>? formState,
  }) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final rawText = value.text;
        final displayText = widget.obscureText && rawText.isNotEmpty
            ? '•' * rawText.length
            : rawText;
        final effectiveDecoration = widget.decoration.copyWith(
          errorText: formState?.errorText ?? widget.decoration.errorText,
        );

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onFocusChange: (focused) {
            if (_focused != focused) {
              setState(() => _focused = focused);
            }
          },
          onTap: () => unawaited(_openTvDialog(formState)),
          child: InputDecorator(
            isFocused: _focused,
            isEmpty: rawText.isEmpty,
            decoration: effectiveDecoration,
            child: Text(
              displayText.isEmpty ? ' ' : displayText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isTv) {
      if (widget.validator != null) {
        return FormField<String>(
          initialValue: widget.controller.text,
          validator: (_) => widget.validator?.call(widget.controller.text),
          builder: (formState) =>
              _buildTvButtonField(context, formState: formState),
        );
      }
      return _buildTvButtonField(context);
    }

    if (widget.validator != null) {
      return TextFormField(
        controller: widget.controller,
        obscureText: widget.obscureText,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        onChanged: widget.onChanged,
        onFieldSubmitted: widget.onSubmitted,
        decoration: widget.decoration,
        validator: widget.validator,
      );
    }

    return TextField(
      controller: widget.controller,
      obscureText: widget.obscureText,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: widget.decoration,
    );
  }
}
