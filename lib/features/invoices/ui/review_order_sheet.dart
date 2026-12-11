import 'package:flutter/material.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../data/order_repository.dart';

/// Review before saving: lines, estimated total, optional note. Returns true
/// once [onSave] finished (the invoice is in the local queue).
Future<bool?> showReviewOrderSheet(
  BuildContext context, {
  required String distributorName,
  required OutletRow outlet,
  required List<OrderLine> lines,
  required Future<void> Function(String? note) onSave,
  String? initialNote,
  String saveLabel = 'Save invoice',
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.cardLg)),
    ),
    builder: (_) => _ReviewSheet(
      distributorName: distributorName,
      outlet: outlet,
      lines: lines,
      onSave: onSave,
      initialNote: initialNote,
      saveLabel: saveLabel,
    ),
  );
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({
    required this.distributorName,
    required this.outlet,
    required this.lines,
    required this.onSave,
    this.initialNote,
    required this.saveLabel,
  });

  final String distributorName;
  final OutletRow outlet;
  final List<OrderLine> lines;
  final Future<void> Function(String? note) onSave;
  final String? initialNote;
  final String saveLabel;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late final _note = TextEditingController(text: widget.initialNote);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_note.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      // A local database write failing is rare (storage full).
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              "Couldn't save on this phone. Check free storage and try again.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = fromPaisa(
      widget.lines.fold(0, (s, l) => s + l.estimatePaisa),
    );
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x5, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Review order', style: AppText.title),
                  const SizedBox(height: Space.x1),
                  Text(
                    '${widget.outlet.name} · ${widget.distributorName}',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  Space.x5,
                  Space.x4,
                  Space.x5,
                  Space.x2,
                ),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(Radii.cardLg),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                    child: Column(
                      children: [
                        for (final (i, l) in widget.lines.indexed) ...[
                          if (i > 0)
                            const Divider(height: 1, color: AppColors.hairline),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: Space.x3,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l.product.name,
                                        style: AppText.bodyStrong.copyWith(
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '${fmt.number(l.qty)} × ${fmt.money(l.product.invoicePrice)}',
                                        style: AppText.caption.copyWith(
                                          fontFeatures: AppText.tabular,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: Space.x3),
                                Text(
                                  fmt.money(fromPaisa(l.estimatePaisa)),
                                  style: AppText.label.copyWith(
                                    color: AppColors.fg,
                                    fontFeatures: AppText.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x4),
                  Container(
                    padding: const EdgeInsets.all(Space.x4),
                    decoration: BoxDecoration(
                      color: AppColors.secondarySubtle,
                      borderRadius: BorderRadius.circular(Radii.tile),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Estimated total',
                                style: AppText.caption.copyWith(
                                  color: AppColors.secondaryStrong,
                                ),
                              ),
                              Text(fmt.money(total), style: AppText.figureM),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          AppIcons.error,
                          size: 14,
                          color: AppColors.mutedFg,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Final prices are set by the server when the invoice syncs.',
                          style: AppText.caption.copyWith(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.x4),
                  Text('Note (optional)', style: AppText.label),
                  const SizedBox(height: Space.x2),
                  TextField(
                    controller: _note,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Deliver tomorrow',
                    ),
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: AppText.caption.copyWith(color: AppColors.danger),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: Space.x4),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x5,
                  Space.x2,
                  Space.x5,
                  0,
                ),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(Sizes.buttonLg),
                  ),
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.onPrimary,
                          ),
                        )
                      : Text(widget.saveLabel),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
