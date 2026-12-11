import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/payslips.dart';

/// Own payslips by month (design guide §13.16): net pay and a paid badge.
class PayslipsScreen extends ConsumerStatefulWidget {
  const PayslipsScreen({super.key});

  @override
  ConsumerState<PayslipsScreen> createState() => _PayslipsScreenState();
}

class _PayslipsScreenState extends ConsumerState<PayslipsScreen> {
  final List<Payslip> _more = [];
  int _nextPage = 2;
  bool _loadingMore = false;
  String? _moreError;

  Future<void> _refresh() async {
    setState(() {
      _more.clear();
      _nextPage = 2;
      _moreError = null;
    });
    await ref.refresh(payslipFirstPageProvider.future).catchError((_) {
      return const Saved(PayslipPage([], 0));
    });
  }

  Future<void> _loadMore() async {
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await ref.read(payslipRepositoryProvider).page(_nextPage);
      if (!mounted) return;
      setState(() {
        _more.addAll(res.data.rows);
        _nextPage++;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreError = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = ref.watch(payslipFirstPageProvider);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Payslips'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: switch (first) {
                    AsyncData(:final value) => _rows(value),
                    AsyncError(:final error) => [
                      PayslipMessage(
                        title: "Couldn't load payslips",
                        body: friendlyError(error),
                        onRetry: () => ref.invalidate(payslipFirstPageProvider),
                      ),
                    ],
                    _ => const [
                      Padding(
                        padding: EdgeInsets.all(Space.x12),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _rows(Saved<PayslipPage> saved) {
    final rows = [...saved.data.rows, ..._more];
    final total = saved.data.total;
    if (rows.isEmpty) {
      return const [
        PayslipMessage(
          title: 'No payslips yet',
          body:
              'Your payslip appears here once the month is run by the office.',
        ),
      ];
    }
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
      for (final p in rows) ...[
        _Row(p: p, onTap: () => context.push(Routes.payslip(p.id))),
        const SizedBox(height: Space.x3),
      ],
      if (rows.length < total) ...[
        if (_moreError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: Text(
              _moreError!,
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
        Center(
          child: OutlinedButton(
            onPressed: _loadingMore ? null : _loadMore,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            child: Text(_loadingMore ? 'Loading…' : 'Show older payslips'),
          ),
        ),
      ],
    ];
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.p, required this.onTap});
  final Payslip p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final month = fmt.month(p.month);
    return SoftCard(
      onTap: onTap,
      semanticLabel:
          '$month, net pay ${fmt.money(p.net)}, ${p.status.label}. Open payslip',
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          const IconCircle(icon: AppIcons.payslips, size: 44),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(month, style: AppText.bodyStrong),
                Text(
                  'Net ${fmt.money(p.net)}',
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ],
            ),
          ),
          StatusPill(label: p.status.label, tone: p.status.tone),
        ],
      ),
    );
  }
}

class PayslipMessage extends StatelessWidget {
  const PayslipMessage({
    super.key,
    required this.title,
    required this.body,
    this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        children: [
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: Space.x3),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
