import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../ledger/data/ledger.dart' show paymentMethods;
import '../data/payslips.dart';
import 'payslips_screen.dart' show PayslipMessage;

/// One own payslip, read-only (docs/api/payroll.md "Own payslips"; design
/// guide §13.16): earnings, deductions in red with a minus, net pay big,
/// then what has been paid. Nothing here is added up by the app.
class PayslipDetailScreen extends ConsumerWidget {
  const PayslipDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slip = ref.watch(payslipProvider(id));
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: slip.value == null
                  ? 'Payslip'
                  : fmt.month(slip.value!.data.month),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  try {
                    ref.invalidate(payslipProvider(id));
                    await ref.read(payslipProvider(id).future);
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
                  children: switch (slip) {
                    AsyncData(:final value) => _body(value),
                    AsyncError(:final error) => [
                      PayslipMessage(
                        title: "Couldn't load this payslip",
                        body: friendlyError(error),
                        onRetry: () => ref.invalidate(payslipProvider(id)),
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

  List<Widget> _body(Saved<Payslip> saved) {
    final p = saved.data;
    final absent = p.absentDates.length;
    final late = p.lateDeductionDays;
    final days = p.deductionDays ?? absent * p.absentPenaltyDays + late;
    final hasAbsence =
        days > 0 || (double.tryParse(p.absenceDeduction) ?? 0) > 0;
    final payments = p.activePayments;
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

      // Net pay first: it's what people open a payslip for.
      SoftCard(
        padding: const EdgeInsets.all(Space.x5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Net pay', style: AppText.label)),
                StatusPill(label: p.status.label, tone: p.status.tone),
              ],
            ),
            const SizedBox(height: Space.x2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fmt.money(p.net),
                style: AppText.figureL,
                semanticsLabel: 'Net pay ${fmt.money(p.net)}',
              ),
            ),
            const SizedBox(height: Space.x3),
            _Line('Paid', fmt.money(p.paidAmount)),
            if (p.status != PayStatus.paid)
              _Line('Still due', fmt.money(p.due), strong: true),
          ],
        ),
      ),
      const SizedBox(height: Space.x3),
      PayslipPdfButton(payslip: p),
      const SizedBox(height: Space.x3),

      _Section(
        title: 'Earnings',
        children: [
          _Line('Basic', fmt.money(p.basic)),
          for (final c in p.earnings)
            _Line(
              c.name,
              fmt.money(c.amount),
              hint: c.kind == 'allowance' ? null : _kindLabel(c.kind),
            ),
          if (p.hasOvertime)
            _Line(
              p.overtimeMinutes > 0
                  ? 'Overtime · ${fmt.duration(Duration(minutes: p.overtimeMinutes))}'
                  : 'Overtime',
              fmt.money(p.overtimePay),
            ),
          const _Rule(),
          _Line('Gross', fmt.money(p.gross), strong: true),
        ],
      ),
      const SizedBox(height: Space.x3),

      _Section(
        title: 'Deductions',
        children: [
          for (final c in p.deductionParts)
            _Line(c.name, _minus(c.amount), red: true),
          if (hasAbsence)
            _Line(
              late > 0 ? 'Absence and late days' : 'Absence',
              _minus(p.absenceDeduction),
              hint: _daysCut(p, days),
              red: true,
            ),
          if (p.deductionParts.isEmpty && !hasAbsence)
            Text('No deductions this month', style: AppText.caption),
          if (absent > 0 && absent <= 6)
            Padding(
              padding: const EdgeInsets.only(top: Space.x1),
              child: Text(
                'Absent on ${p.absentDates.map(fmt.shortDate).join(', ')}',
                style: AppText.caption,
              ),
            ),
          if (p.lateDates.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.x1),
              child: Text(
                [
                  '${p.lateDates.length} late day${p.lateDates.length == 1 ? '' : 's'}'
                      '${p.lateDates.length <= 6 ? ': ${p.lateDates.map(fmt.shortDate).join(', ')}' : ''}',
                  if (p.lateRule != null)
                    'every ${p.lateRule} late days cost ${_daysPay(p.lateDeductDays)}',
                  if (p.lateDaysUntilNext != null && !p.locked)
                    '${p.lateDaysUntilNext} more until the next',
                ].join(' · '),
                style: AppText.caption,
              ),
            ),
          if (p.attendanceThrough != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.x1),
              child: Text(
                [
                  'Attendance counted up to ${fmt.date(p.attendanceThrough)}',
                  if (p.workingDays != null)
                    '${p.workingDays} working days in the month',
                ].join(' · '),
                style: AppText.caption,
              ),
            ),
        ],
      ),

      if (payments.isNotEmpty) ...[
        const SizedBox(height: Space.x3),
        _Section(
          title: 'Payments',
          children: [
            for (final pay in payments)
              _Line(
                fmt.date(pay.paidOn),
                fmt.money(pay.amount),
                hint: [
                  if (pay.method != null)
                    paymentMethods[pay.method] ?? pay.method!,
                  ?pay.reference,
                ].join(' · '),
              ),
          ],
        ),
      ],

      if (p.note != null) ...[
        const SizedBox(height: Space.x3),
        SoftCard(
          color: AppColors.panel,
          padding: const EdgeInsets.all(Space.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Note from the office', style: AppText.label),
              const SizedBox(height: Space.x1),
              Text(p.note!, style: AppText.body),
            ],
          ),
        ),
      ],

      const SizedBox(height: Space.x4),
      Text(
        p.locked
            ? 'This month is closed. Ask the office if something looks wrong.'
            : 'This month may still change until it is closed.',
        style: AppText.caption,
        textAlign: TextAlign.center,
      ),
    ];
  }
}

/// Opens a saved PDF in the phone's own viewer; false when no app can.
typedef PdfOpener = Future<bool> Function(String path);

final pdfOpenerProvider = Provider<PdfOpener>(
  (ref) =>
      (path) async =>
          (await OpenFilex.open(path, type: 'application/pdf')).type ==
          ResultType.done,
);

/// Hands a saved PDF to the share sheet (print, save, send).
typedef PdfSharer = Future<void> Function(String path, String title);

final pdfSharerProvider = Provider<PdfSharer>(
  (ref) =>
      (path, title) => SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'application/pdf')],
          subject: title,
          title: title,
        ),
      ),
);

/// "Download PDF" (payroll.md "Payslip PDF"): fetches the server's salary
/// slip and opens it in the phone's PDF viewer (which can print, save or
/// share it); the share sheet only when no viewer is installed. Needs the
/// server, unlike the rest of the page.
class PayslipPdfButton extends ConsumerStatefulWidget {
  const PayslipPdfButton({super.key, required this.payslip});
  final Payslip payslip;

  @override
  ConsumerState<PayslipPdfButton> createState() => _PayslipPdfButtonState();
}

class _PayslipPdfButtonState extends ConsumerState<PayslipPdfButton> {
  bool _busy = false;

  Future<void> _download() async {
    final p = widget.payslip;
    setState(() => _busy = true);
    try {
      final file = await ref.read(payslipRepositoryProvider).downloadPdf(p);
      final opened = await ref.read(pdfOpenerProvider)(file.path);
      if (!opened) {
        await ref.read(pdfSharerProvider)(
          file.path,
          'Payslip, ${fmt.month(p.month)}',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: _busy ? null : _download,
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size.fromHeight(Sizes.buttonLg),
      ),
      icon: _busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            )
          : const Icon(AppIcons.download, size: Sizes.icon),
      label: Text(_busy ? 'Preparing PDF…' : 'Download PDF'),
    );
  }
}

/// A day count with at most one decimal: `7`, `1.5`.
String _count(num days) {
  final s = days.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

String _days(num days) => '${_count(days)} day${days == 1 ? '' : 's'}';

String _daysPay(num days) => switch (days) {
  1 => "a day's pay",
  0.5 => "half a day's pay",
  _ => "${_count(days)} days' pay",
};

/// How the attendance deduction was counted (payroll.md "Own payslips"):
/// `2 absent × 3 + 1 for 3 late = 7 days`, then the day rate. Only absences
/// at a day's pay each need no sum: `2 days × ৳ 983.33`.
String _daysCut(Payslip p, num days) {
  final rate = fmt.money(p.dayRate);
  final absent = p.absentDates.length;
  final late = p.lateDeductionDays;
  final penalty = p.absentPenaltyDays;
  if (late <= 0 && (penalty == 1 || absent == 0)) {
    return '${_days(days)} × $rate';
  }
  // Late days past the last full set haven't cost anything yet.
  final rule = p.lateRule ?? 0;
  final lateCounted = rule > 0
      ? p.lateDates.length ~/ rule * rule
      : p.lateDates.length;
  final sum = [
    if (absent > 0)
      '$absent absent${penalty == 1 ? '' : ' × ${_count(penalty)}'}',
    if (late > 0) '${_count(late)} for $lateCounted late',
  ].join(' + ');
  return '$sum = ${_days(days)}\n$rate a day';
}

String _minus(String amount) => '− ${fmt.money(amount)}';

String _kindLabel(String kind) => switch (kind) {
  'bonus' => 'Bonus',
  'incentive' => 'Incentive',
  _ => kind,
};

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.cardTitle),
          const SizedBox(height: Space.x3),
          ...children,
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: Space.x2),
    child: Divider(height: 1, color: AppColors.border),
  );
}

class _Line extends StatelessWidget {
  const _Line(
    this.label,
    this.value, {
    this.hint,
    this.strong = false,
    this.red = false,
  });

  final String label;
  final String value;
  final String? hint;
  final bool strong;
  final bool red;

  @override
  Widget build(BuildContext context) {
    final base = strong ? AppText.bodyStrong : AppText.body;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: base),
                if (hint != null && hint!.isNotEmpty)
                  Text(hint!, style: AppText.caption),
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          Text(
            value,
            style: base.copyWith(
              fontFeatures: AppText.tabular,
              color: red ? AppColors.danger : null,
            ),
          ),
        ],
      ),
    );
  }
}
