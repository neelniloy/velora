import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format/format.dart' as fmt;
import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';
import 'soft.dart';

/// `+` when zero; `− qty +` once added. Tapping the number lets the user
/// type a large quantity instead of tapping many times.
///
/// Never goes above [max]: `+` is off there and a typed number is refused
/// with [maxText]. A quantity already above it (the stock fell meanwhile)
/// stays until it's lowered.
class QtyControl extends StatelessWidget {
  const QtyControl({
    super.key,
    required this.name,
    required this.qty,
    required this.onChanged,
    this.max = 100000,
    this.maxText,
  });

  final String name;
  final int qty;
  final ValueChanged<int> onChanged;
  final int max;

  /// Why it stops at [max], e.g. "Only 24 available."
  final String? maxText;

  Future<void> _type(BuildContext context) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => _QtyDialog(
        name: name,
        qty: qty,
        max: max,
        maxText: maxText ?? 'At most ${fmt.number(max)}.',
      ),
    );
    if (v != null) onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    if (qty == 0) {
      return CircleIconButton(
        icon: AppIcons.plus,
        tooltip: 'Add $name',
        onPressed: max < 1 ? null : () => onChanged(1),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            icon: AppIcons.minus,
            tooltip: 'One less',
            onTap: () => onChanged(qty - 1),
          ),
          Semantics(
            button: true,
            label: 'Quantity $qty. Tap to type',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => _type(context),
              borderRadius: BorderRadius.circular(Radii.chip),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 36, minHeight: 48),
                child: Center(
                  child: Text(
                    fmt.number(qty),
                    style: AppText.bodyStrong.copyWith(
                      fontFeatures: AppText.tabular,
                      color: qty > max ? AppColors.danger : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: AppIcons.plus,
            tooltip: 'One more',
            onTap: qty >= max ? null : () => onChanged(qty + 1),
            filled: true,
          ),
        ],
      ),
    );
  }
}

class _QtyDialog extends StatefulWidget {
  const _QtyDialog({
    required this.name,
    required this.qty,
    required this.max,
    required this.maxText,
  });
  final String name;
  final int qty;
  final int max;
  final String maxText;

  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _ctrl = TextEditingController(text: '${widget.qty}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.qty}'.length,
    );

  int get _value => int.tryParse(_ctrl.text) ?? 0;
  bool get _tooMany => _value > widget.max;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _done() {
    if (!_tooMany) Navigator.pop(context, _value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name, maxLines: 2, overflow: TextOverflow.ellipsis),
    content: TextField(
      controller: _ctrl,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(7),
      ],
      decoration: InputDecoration(
        labelText: 'Quantity',
        errorText: _tooMany ? widget.maxText : null,
        errorMaxLines: 3,
      ),
      onChanged: (_) => setState(() {}),
      onEditingComplete: _done,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _tooMany ? null : _done, child: const Text('Done')),
    ],
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: !off,
        child: Material(
          color: !filled
              ? Colors.transparent
              : off
              ? AppColors.border
              : AppColors.primary,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: 48,
              child: Icon(
                icon,
                size: 18,
                color: off
                    ? AppColors.mutedFg
                    : filled
                    ? AppColors.onPrimary
                    : AppColors.fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
