import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// The 6-box one-time code input (design guide §8). One hidden field holds
/// the digits, so typing, paste and SMS/password-manager autofill all fill
/// every box. [onCompleted] fires on the sixth digit.
class CodeInput extends StatefulWidget {
  const CodeInput({
    super.key,
    required this.onCompleted,
    this.length = 6,
    this.hasError = false,
    this.enabled = true,
    this.controller,
  });

  final ValueChanged<String> onCompleted;
  final int length;
  final bool hasError;
  final bool enabled;
  final TextEditingController? controller;

  @override
  State<CodeInput> createState() => _CodeInputState();
}

class _CodeInputState extends State<CodeInput> {
  late final _ctrl = widget.controller ?? TextEditingController();
  final _focus = FocusNode();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_changed);
    _focus.addListener(() => setState(() {}));
    // Leaving for the authenticator app hides the keyboard but keeps focus,
    // so nothing brings it back on return: ask for it again on resume. The
    // short wait lets Android hand the window its focus first.
    _lifecycle = AppLifecycleListener(
      onResume: () => Future.delayed(const Duration(milliseconds: 250), () {
        if (mounted &&
            widget.enabled &&
            ModalRoute.of(context)?.isCurrent != false) {
          _showKeyboard();
        }
      }),
    );
  }

  /// Focuses the field, or, when it already has focus (keyboard dismissed
  /// with Back, or hidden while the app was away), shows the keyboard again.
  void _showKeyboard() {
    if (_focus.hasFocus) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } else {
      _focus.requestFocus();
    }
  }

  void _changed() {
    setState(() {});
    if (_ctrl.text.length == widget.length) widget.onCompleted(_ctrl.text);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ctrl.removeListener(_changed);
    if (widget.controller == null) _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _ctrl.text;
    return Semantics(
      label: 'Six-digit code',
      value: text,
      textField: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _showKeyboard,
        child: Stack(
          children: [
            // The real input: invisible, but receives keys, paste and autofill.
            Opacity(
              opacity: 0,
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                enabled: widget.enabled,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                maxLength: widget.length,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                showCursor: false,
                decoration: const InputDecoration(counterText: ''),
              ),
            ),
            // 48 px boxes, narrower when the space is (a 360 dp phone's
            // sign-in card has 286 px), keeping a 4 px gap.
            LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth.isFinite
                    ? ((c.maxWidth - (widget.length - 1) * 4) / widget.length)
                          .clamp(32.0, 48.0)
                    : 48.0;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < widget.length; i++)
                      _box(
                        i < text.length ? text[i] : '',
                        width: w,
                        active: _focus.hasFocus && i == text.length,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _box(String digit, {required double width, required bool active}) {
    final color = widget.hasError
        ? AppColors.danger
        : active
        ? AppColors.borderFocus
        : AppColors.borderStrong;
    return Container(
      width: width,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(Radii.control),
        border: Border.all(color: color, width: active ? 1.5 : 1),
        boxShadow: active
            ? const [BoxShadow(color: AppColors.focusRing, spreadRadius: 3)]
            : null,
      ),
      child: Text(
        digit,
        style: AppText.headline.copyWith(fontFeatures: AppText.tabular),
      ),
    );
  }
}
