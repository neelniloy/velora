import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../attendance/ui/attendance_actions.dart' show refreshAttendance;
import '../../auth/session_controller.dart';
import '../data/leave.dart';
import 'leave_screen.dart' show leaveDates;

/// Opens a downloaded document in the phone's own app for it, or the share
/// sheet when there is none. Replaced in tests.
typedef DocumentOpener = Future<void> Function(String path, LeaveAttachment a);

final documentOpenerProvider = Provider<DocumentOpener>(
  (ref) => (path, a) async {
    final r = await OpenFilex.open(path, type: a.mimeType);
    if (r.type == ResultType.done) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: a.mimeType)],
        title: a.name,
      ),
    );
  },
);

/// One leave request. Its owner can edit it while it waits and cancel it
/// until it starts; a leave manager only reads it (deciding is on the web).
class LeaveDetailScreen extends ConsumerStatefulWidget {
  const LeaveDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<LeaveDetailScreen> createState() => _LeaveDetailScreenState();
}

class _LeaveDetailScreenState extends ConsumerState<LeaveDetailScreen> {
  bool _cancelling = false;
  String? _downloading;

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _cancel(LeaveApplication a) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelDialog(a: a),
    );
    if (reason == null || !mounted) return;
    setState(() => _cancelling = true);
    try {
      await ref
          .read(leaveRepositoryProvider)
          .cancel(a.id, reason: reason.isEmpty ? null : reason);
      if (!mounted) return;
      refreshLeave(ref);
      // An approved one was marked in attendance.
      if (a.status == LeaveStatus.approved) {
        refreshAttendance(ref, a.startDate);
        refreshAttendance(ref, a.endDate);
      }
      _say('Request cancelled');
    } on ApiException catch (e) {
      if (!mounted) return;
      // Decided, started or cancelled meanwhile: show how it stands now.
      if (e.code == 'LEAVE_NOT_CANCELLABLE') refreshLeave(ref);
      _say('Not cancelled. ${friendlyError(e)}');
    } catch (e) {
      if (mounted) _say('Not cancelled. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _openDocument(LeaveApplication a, LeaveAttachment doc) async {
    setState(() => _downloading = doc.id);
    try {
      final file = await ref.read(leaveRepositoryProvider).download(a.id, doc);
      await ref.read(documentOpenerProvider)(file.path, doc);
    } catch (e) {
      if (mounted) _say("Couldn't open ${doc.name}. ${friendlyError(e)}");
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(leaveApplicationProvider(widget.id));
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Leave request'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  ref.invalidate(leaveApplicationProvider(widget.id));
                  try {
                    await ref.read(leaveApplicationProvider(widget.id).future);
                  } catch (_) {
                    // Shown by the error state below.
                  }
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: switch (app) {
                    AsyncValue(hasValue: true, :final value!) => _body(value),
                    AsyncError(:final error) => [
                      SoftCard(
                        child: RetryMessage(
                          title: "Couldn't load this request",
                          message: friendlyError(error),
                          onRetry: () => ref.invalidate(
                            leaveApplicationProvider(widget.id),
                          ),
                        ),
                      ),
                    ],
                    _ => const [LoadingBlock()],
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(Saved<LeaveApplication> saved) {
    final a = saved.data;
    final session = ref.watch(sessionProvider);
    final mine = session is SignedIn && session.me.id == a.userId;
    final canCancel = a.canCancel(fmt.apiDate(DateTime.now()));
    return [
      if (saved.savedAt != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x2),
          child: Text(
            'Offline · saved ${fmt.relative(saved.savedAt)}',
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdaptiveTrailing(
              main: Text(a.typeName, style: AppText.headline),
              trailing: StatusPill(label: a.status.label, tone: a.status.tone),
            ),
            const SizedBox(height: Space.x3),
            if (!mine) FactRow(label: 'Employee', value: a.userName),
            FactRow(label: 'Dates', value: leaveDates(a.startDate, a.endDate)),
            FactRow(label: 'Days', value: daysText(a.days)),
            FactRow(
              label: 'Counted in',
              value: a.daysByYear.length == 1
                  ? '${a.year}'
                  : [
                      for (final e in a.daysByYear.entries)
                        '${e.key}: ${daysText(e.value)}',
                    ].join(', '),
            ),
            const SizedBox(height: Space.x3),
            Text('Reason', style: AppText.caption),
            Text(a.reason, style: AppText.body),
          ],
        ),
      ),
      if (a.adminComment != null || a.cancelReason != null) ...[
        const SizedBox(height: Space.x3),
        SoftCard(
          color: AppColors.panel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (a.adminComment case final c?) ...[
                Text(
                  a.decidedBy == null
                      ? 'Comment on the decision'
                      : 'Comment from ${a.decidedBy}',
                  style: AppText.label,
                ),
                const SizedBox(height: Space.x1),
                Text(c, style: AppText.body),
              ],
              if (a.adminComment != null && a.cancelReason != null)
                const SizedBox(height: Space.x4),
              if (a.cancelReason case final c?) ...[
                Text('Why it was cancelled', style: AppText.label),
                const SizedBox(height: Space.x1),
                Text(c, style: AppText.body),
              ],
            ],
          ),
        ),
      ],
      if (a.attachments.isNotEmpty) ...[
        const SizedBox(height: Space.x3),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Documents', style: AppText.cardTitle),
              for (final d in a.attachments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    d.mimeType.startsWith('image/')
                        ? AppIcons.image
                        : AppIcons.document,
                    color: AppColors.text,
                  ),
                  title: Text(d.name, style: AppText.body),
                  subtitle: Text(fileSize(d.size), style: AppText.caption),
                  trailing: _downloading == d.id
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Icon(AppIcons.download, size: Sizes.icon),
                  onTap: _downloading == null
                      ? () => _openDocument(a, d)
                      : null,
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: Space.x3),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('What happened', style: AppText.cardTitle),
            const SizedBox(height: Space.x3),
            _Step(
              text: mine ? 'You applied' : '${a.userName} applied',
              at: a.createdAt,
            ),
            if (a.decidedAt != null)
              _Step(
                text: [
                  a.status == LeaveStatus.rejected ? 'Rejected' : 'Approved',
                  if (a.decidedBy != null) 'by ${a.decidedBy}',
                ].join(' '),
                at: a.decidedAt,
              ),
            if (a.cancelledAt != null)
              _Step(
                text: mine ? 'You cancelled it' : 'Cancelled',
                at: a.cancelledAt,
              ),
            if (a.status == LeaveStatus.pending)
              Text('Waiting for approval', style: AppText.caption),
          ],
        ),
      ),
      if (mine && a.canEdit) ...[
        const SizedBox(height: Space.x4),
        AppButton(
          label: 'Edit',
          icon: AppIcons.edit,
          variant: ButtonVariant.outline,
          onPressed: _cancelling
              ? null
              : () => context.push(Routes.editLeave(a.id)),
        ),
      ],
      if (mine && canCancel) ...[
        const SizedBox(height: Space.x3),
        AppButton(
          label: 'Cancel request',
          variant: ButtonVariant.destructive,
          loading: _cancelling,
          onPressed: () => _cancel(a),
        ),
      ],
      if (!mine && a.status == LeaveStatus.pending) ...[
        const SizedBox(height: Space.x4),
        Text(
          'Approve or reject it from the web.',
          style: AppText.caption,
          textAlign: TextAlign.center,
        ),
      ],
    ];
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.text, required this.at});
  final String text;
  final String? at;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 7, right: Space.x3),
          decoration: const BoxDecoration(
            color: AppColors.primary,
            shape: BoxShape.circle,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: AppText.body),
              Text(fmt.dateTime(at), style: AppText.caption),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Returns the reason (may be empty), or null to keep the request.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.a});
  final LeaveApplication a;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    return AlertDialog(
      scrollable: true,
      title: const Text('Cancel this request?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${a.typeName}, ${leaveDates(a.startDate, a.endDate)}.'
            '${a.status == LeaveStatus.approved ? ' It was approved: the ${daysText(a.days)} go back to your balance, and you are expected at work.' : ''}'
            " It can't be undone; you can apply again.",
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Reason (optional)',
            controller: _reason,
            minLines: 2,
            maxLines: 4,
            maxLength: 500,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep it'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _reason.text.trim()),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          child: const Text('Cancel request'),
        ),
      ],
    );
  }
}
