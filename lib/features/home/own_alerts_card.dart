import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/network/error_messages.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/soft.dart';
import '../field/data/field_alerts.dart';
import '../field/data/own_alerts.dart';
import '../push/push_controller.dart';
import '../tracking/service/tracking_bus.dart' show AlarmAnswer;

/// The SO's own open field alerts (`/tracking/alerts/mine`), each with
/// I'm working and Acknowledge, so one can be answered after its buzzer
/// is gone (app restarted, push missed). While that list loads or fails,
/// the dashboard's count stands in. Nothing when none is open.
class OwnAlertsCard extends ConsumerWidget {
  const OwnAlertsCard({super.key, required this.count});

  /// `openAlerts` from the SO dashboard.
  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myOpenAlertsProvider);
    final list = mine.value;
    if (list != null ? list.isEmpty : count == 0) {
      return const SizedBox.shrink();
    }
    final n = list?.length ?? count;
    return Padding(
      padding: const EdgeInsets.only(top: Space.x4),
      child: SoftCard(
        color: AppColors.dangerTint,
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconCircle(
                  icon: AppIcons.alarm,
                  color: AppColors.danger,
                  background: AppColors.surface,
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: Text(
                    n == 1
                        ? '1 field alert is still open'
                        : '$n field alerts are still open',
                    style: AppText.bodyStrong.copyWith(color: AppColors.danger),
                  ),
                ),
              ],
            ),
            if (list != null) ...[
              const SizedBox(height: Space.x1),
              Text(
                'Your manager has been told. Answer it to close it.',
                style: AppText.caption,
              ),
              for (final a in list) ...[
                const SizedBox(height: Space.x3),
                _OwnAlertRow(alert: a),
              ],
            ] else if (mine.hasError)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => ref.invalidate(myOpenAlertsProvider),
                  child: const Text('Load to answer'),
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.only(top: Space.x3),
                child: LinearProgressIndicator(color: AppColors.danger),
              ),
          ],
        ),
      ),
    );
  }
}

/// One open alert: what and since when, and the SO's two answers.
class _OwnAlertRow extends ConsumerStatefulWidget {
  const _OwnAlertRow({required this.alert});
  final FieldAlert alert;

  @override
  ConsumerState<_OwnAlertRow> createState() => _OwnAlertRowState();
}

class _OwnAlertRowState extends ConsumerState<_OwnAlertRow> {
  bool _sending = false;

  // Two buttons share a card inside a card: the theme's padding cut
  // "Acknowledge" short on a 360 dp phone.
  static const _pad = EdgeInsets.symmetric(horizontal: Space.x3);

  /// Never cut: smaller where it still doesn't fit.
  static Widget _label(String text) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );

  Future<void> _answer(String response) async {
    setState(() => _sending = true);
    try {
      await ref
          .read(pushProvider.notifier)
          .answerOwn(widget.alert.id, response);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Answered. Thank you.')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Not sent. ${friendlyError(e)}')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alert;
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ownAlertTitle(a), style: AppText.bodyStrong),
          const SizedBox(height: 2),
          Text(
            'Since ${fmt.time(a.startedAt)}'
            '${a.zoneName == null ? '' : ' · ${a.zoneName}'}',
            style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
          ),
          const SizedBox(height: Space.x3),
          AdaptiveRow(
            children: [
              FilledButton(
                onPressed: _sending ? null : () => _answer(AlarmAnswer.working),
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: _pad,
                  minimumSize: const Size(0, Sizes.touchTarget),
                ),
                child: _label("I'm working"),
              ),
              OutlinedButton(
                onPressed: _sending
                    ? null
                    : () => _answer(AlarmAnswer.acknowledged),
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: _pad,
                  minimumSize: const Size(0, Sizes.touchTarget),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.fg,
                ),
                child: _label('Acknowledge'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
