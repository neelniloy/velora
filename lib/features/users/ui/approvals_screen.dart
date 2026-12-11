import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../dashboard/data/management_dashboard.dart';
import '../data/approvals.dart';

/// Pending approvals (`users.approve`, docs/api/users-roles.md): people a
/// manager below Admin added, waiting to be let in. Approve or reject with a
/// reason.
class ApprovalsScreen extends ConsumerStatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  ConsumerState<ApprovalsScreen> createState() => _State();
}

class _State extends ConsumerState<ApprovalsScreen> {
  final _rows = <PendingUser>[];
  int _total = 0;
  bool _loaded = false;
  bool _loading = false;
  Object? _error;

  /// Ids with a decision on its way (their buttons are busy).
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = reset ? 1 : _rows.length ~/ ApprovalsRepository.pageSize + 1;
      final p = await ref.read(approvalsRepositoryProvider).page(page);
      if (!mounted) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(p.rows);
        _total = p.total;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _done(PendingUser u, String message) {
    setState(() {
      _rows.removeWhere((r) => r.id == u.id);
      _total = (_total - 1).clamp(0, 1 << 30);
    });
    ref.invalidate(pendingCountProvider);
    ref.invalidate(managementDashboardProvider);
    _toast(message);
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _decide(
    PendingUser u,
    Future<void> Function() call,
    String doneMessage,
  ) async {
    setState(() => _busy.add(u.id));
    try {
      await call();
      if (mounted) _done(u, doneMessage);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'CONFLICT' || e.statusCode == 404) {
        // Someone else decided first, or the user left this scope.
        _done(u, '${u.name} was already approved or rejected by someone else.');
      } else if (e.code == 'ROLE_LEVEL_NOT_ALLOWED') {
        _toast(
          'Only someone above ${u.roleName} level can decide on ${u.name}.',
        );
      } else {
        _toast(friendlyError(e));
      }
    } catch (e) {
      if (mounted) _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy.remove(u.id));
    }
  }

  Future<void> _approve(PendingUser u) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Approve ${u.name}?'),
        content: Text(
          'They can sign in as ${u.roleName} with the temporary password '
          'they were given, and must change it at first login.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _decide(
      u,
      () => ref.read(approvalsRepositoryProvider).approve(u.id),
      '${u.name} approved',
    );
  }

  Future<void> _reject(PendingUser u) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectDialog(name: u.name),
    );
    if (reason == null || !mounted) return;
    await _decide(
      u,
      () => ref.read(approvalsRepositoryProvider).reject(u.id, reason),
      '${u.name} rejected',
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final myLevel = session is SignedIn ? session.me.role.level : 0;
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Approvals'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => _load(reset: true),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    pad.bottom + Space.x8,
                  ),
                  children: [
                    // The empty card says it when nobody is waiting.
                    if (_loaded && _total > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.x1,
                          0,
                          Space.x1,
                          Space.x3,
                        ),
                        child: Text(
                          _total == 1
                              ? '1 person waiting'
                              : '${fmt.number(_total)} people waiting',
                          style: AppText.caption,
                        ),
                      ),
                    if (!_loaded && _error != null)
                      _Message(
                        icon: AppIcons.warning,
                        title: "Couldn't load approvals",
                        body: friendlyError(_error!),
                        onRetry: () => _load(reset: true),
                      )
                    else if (!_loaded)
                      const Padding(
                        padding: EdgeInsets.all(Space.x12),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                          ),
                        ),
                      )
                    else if (_rows.isEmpty)
                      const _Message(
                        icon: AppIcons.check,
                        title: 'No one is waiting',
                        body: 'New users added by your team appear here.',
                      ),
                    for (final u in _rows) ...[
                      _UserCard(
                        user: u,
                        canDecide: u.roleLevel < myLevel,
                        busy: _busy.contains(u.id),
                        onApprove: () => _approve(u),
                        onReject: () => _reject(u),
                      ),
                      const SizedBox(height: Space.x3),
                    ],
                    if (_loaded && _rows.length < _total)
                      Center(
                        child: OutlinedButton(
                          onPressed: _loading ? null : _load,
                          style: OutlinedButton.styleFrom(
                            shape: const StadiumBorder(),
                          ),
                          child: Text(_loading ? 'Loading…' : 'Load more'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.canDecide,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });
  final PendingUser user;
  final bool canDecide;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final u = user;
    final facts = <(String, String)>[
      ('Phone', u.phone),
      if (u.employeeCode != null && u.employeeCode!.isNotEmpty)
        ('Employee code', u.employeeCode!),
      if (u.email != null && u.email!.isNotEmpty) ('Email', u.email!),
      if (u.reportsTo != null) ('Reports to', u.reportsTo!),
      if (u.createdBy != null)
        (
          'Added by',
          u.createdAt == null
              ? u.createdBy!
              : '${u.createdBy!} · ${fmt.date(u.createdAt)}',
        ),
    ];
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconCircle(
                icon: AppIcons.user,
                background: AppColors.secondarySubtle,
                size: 40,
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Text(
                  u.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.headline,
                ),
              ),
              const SizedBox(width: Space.x2),
              GoldTag(label: u.roleName),
            ],
          ),
          const SizedBox(height: Space.x4),
          for (final (label, value) in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(label, style: AppText.caption),
                  ),
                  Expanded(child: Text(value, style: AppText.body)),
                ],
              ),
            ),
          const SizedBox(height: Space.x2),
          if (!canDecide)
            Text(
              'Only someone above ${u.roleName} level can decide on this.',
              style: AppText.caption,
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy ? null : onReject,
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, Sizes.buttonMd),
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.borderStrong),
                    ),
                    child: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : onApprove,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, Sizes.buttonMd),
                    ),
                    child: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : const Text('Approve'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.name});
  final String name;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AlertDialog(
      title: Text('Reject ${widget.name}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Give a short reason. It is kept with their record.',
              style: AppText.body,
            ),
            const SizedBox(height: Space.x4),
            TextField(
              controller: _reason,
              autofocus: true,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: text.isEmpty ? null : () => Navigator.pop(context, text),
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.onRetry,
  });
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final bad = onRetry != null;
    return SoftCard(
      child: Column(
        children: [
          IconCircle(
            icon: icon,
            color: bad ? AppColors.danger : AppColors.success,
            background: bad ? AppColors.dangerTint : AppColors.successTint,
          ),
          const SizedBox(height: Space.x3),
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (bad) ...[
            const SizedBox(height: Space.x4),
            OutlinedButton.icon(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              icon: const Icon(AppIcons.refresh, size: Sizes.icon),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
