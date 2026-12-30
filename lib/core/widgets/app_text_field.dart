import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// Input with its label above (never placeholder-only), helper text and an
/// error line under it (design guide §8 Inputs).
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.helper,
    this.errorText,
    this.keyboardType,
    this.textInputAction,
    this.obscure = false,
    this.readOnly = false,
    this.autofillHints,
    this.inputFormatters,
    this.onSubmitted,
    this.onChanged,
    this.prefixText,
    this.suffixText,
    this.autofocus = false,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? helper;
  final String? errorText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;

  /// Password field with a show/hide eye.
  final bool obscure;
  final bool readOnly;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  /// Units inside the field, e.g. `৳` or `%`.
  final String? prefixText;
  final String? suffixText;
  final bool autofocus;

  /// For a message box: e.g. minLines 5, maxLines 12.
  final int? minLines;
  final int? maxLines;

  /// Stops typing at this many characters and shows the count.
  final int? maxLength;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _hidden = widget.obscure;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(w.label, style: AppText.label),
        const SizedBox(height: Space.x2),
        TextField(
          controller: w.controller,
          keyboardType: w.keyboardType,
          textInputAction: w.textInputAction,
          obscureText: _hidden,
          minLines: w.obscure ? null : w.minLines,
          maxLines: w.obscure ? 1 : w.maxLines,
          maxLength: w.maxLength,
          readOnly: w.readOnly,
          autofocus: w.autofocus,
          autofillHints: w.autofillHints,
          inputFormatters: w.inputFormatters,
          onSubmitted: w.onSubmitted,
          onChanged: w.onChanged,
          style: AppText.body.copyWith(color: AppColors.fg),
          decoration: InputDecoration(
            hintText: w.hint,
            fillColor: w.readOnly ? AppColors.muted : AppColors.surface,
            prefixText: w.prefixText == null ? null : '${w.prefixText}  ',
            suffixText: w.suffixText,
            error: w.errorText == null
                ? null
                : Row(
                    children: [
                      const Icon(
                        AppIcons.error,
                        size: Sizes.iconSm,
                        color: AppColors.danger,
                      ),
                      const SizedBox(width: Space.x1),
                      Expanded(
                        child: Text(
                          w.errorText!,
                          style: AppText.caption.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
            suffixIcon: w.obscure
                ? IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(
                      _hidden ? AppIcons.eye : AppIcons.eyeOff,
                      color: AppColors.mutedFg,
                    ),
                  )
                : null,
          ),
        ),
        if (w.helper != null && w.errorText == null) ...[
          const SizedBox(height: Space.x1),
          Text(w.helper!, style: AppText.caption),
        ],
      ],
    );
  }
}
