import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart' show StatusTone;

export '../../../core/db/saved.dart' show Saved;

/// Own payslips (docs/api/payroll.md "Own payslips"). Read-only; every
/// figure is the server's, worked in whole paisa there.
class PayslipComponent {
  const PayslipComponent(this.kind, this.name, this.amount);

  /// `allowance`, `bonus`, `incentive` or `deduction`.
  final String kind;
  final String name;
  final String amount;

  bool get isDeduction => kind == 'deduction';

  factory PayslipComponent.fromJson(Map<String, dynamic> j) => PayslipComponent(
    j['kind'] as String? ?? '',
    j['name'] as String? ?? '',
    j['amount'] as String? ?? '0.00',
  );
}

class PayslipPayment {
  const PayslipPayment({
    required this.id,
    required this.amount,
    required this.paidOn,
    required this.method,
    required this.reference,
    required this.isVoid,
  });

  final String id;
  final String amount;
  final String paidOn;
  final String? method;
  final String? reference;
  final bool isVoid;

  factory PayslipPayment.fromJson(Map<String, dynamic> j) {
    final ref = (j['reference'] as String?)?.trim();
    return PayslipPayment(
      id: j['id'] as String,
      amount: j['amount'] as String? ?? '0.00',
      paidOn: j['paidOn'] as String? ?? '',
      method: j['method'] as String?,
      reference: ref == null || ref.isEmpty ? null : ref,
      isVoid: j['status'] == 'void',
    );
  }
}

enum PayStatus {
  paid('Paid', StatusTone.success),
  partial('Partly paid', StatusTone.warning),
  unpaid('Unpaid', StatusTone.warning);

  const PayStatus(this.label, this.tone);
  final String label;
  final StatusTone tone;

  static PayStatus parse(String? s) => switch (s) {
    'paid' => paid,
    'partial' => partial,
    _ => unpaid,
  };
}

class Payslip {
  const Payslip({
    required this.id,
    required this.month,
    required this.basic,
    required this.components,
    required this.gross,
    required this.deductions,
    required this.workingDays,
    required this.attendanceThrough,
    required this.absentDates,
    this.lateDates = const [],
    this.lateRule,
    this.lateDeductionDays = 0,
    this.lateDaysUntilNext,
    this.absentPenaltyDays = 1,
    this.lateDeductDays = 1,
    this.deductionDays,
    this.overtimeMinutes = 0,
    this.overtimePay = '0.00',
    required this.dayRate,
    required this.absenceDeduction,
    required this.net,
    required this.paidAmount,
    required this.due,
    required this.status,
    required this.note,
    required this.locked,
    required this.payments,
  });

  final String id;

  /// `YYYY-MM`.
  final String month;
  final String basic;
  final List<PayslipComponent> components;
  final String gross;

  /// Sum of the deduction parts (absences not included).
  final String deductions;
  final int? workingDays;
  final String? attendanceThrough;
  final List<String> absentDates;

  /// Late days (BR-11.13): every [lateRule] of them cost [lateDeductDays]
  /// days' pay, [lateDeductionDays] so far; [lateDaysUntilNext] more until
  /// the next cut. Day counts may be halves (`1.5`).
  final List<String> lateDates;
  final int? lateRule;
  final num lateDeductionDays;
  final int? lateDaysUntilNext;

  /// Days of pay one absent day costs, and one full set of late days.
  /// 1 in copies saved before the server sent them.
  final num absentPenaltyDays;
  final num lateDeductDays;

  /// Absent days × [absentPenaltyDays] plus [lateDeductionDays]: what
  /// [absenceDeduction] is for.
  final num? deductionDays;

  /// Overtime (BR-9.8), already part of [gross]. The minutes can be 0 with
  /// pay set by hand.
  final int overtimeMinutes;
  final String overtimePay;
  final String dayRate;
  final String absenceDeduction;
  final String net;
  final String paidAmount;
  final String due;
  final PayStatus status;
  final String? note;
  final bool locked;

  /// Only on the detail; voided ones included, newest first.
  final List<PayslipPayment> payments;

  bool get hasOvertime => (double.tryParse(overtimePay) ?? 0) > 0;

  List<PayslipComponent> get earnings => [
    for (final c in components)
      if (!c.isDeduction) c,
  ];

  List<PayslipComponent> get deductionParts => [
    for (final c in components)
      if (c.isDeduction) c,
  ];

  List<PayslipPayment> get activePayments => [
    for (final p in payments)
      if (!p.isVoid) p,
  ];

  factory Payslip.fromJson(Map<String, dynamic> j) {
    final note = (j['note'] as String?)?.trim();
    return Payslip(
      id: j['id'] as String,
      month: (j['run'] as Map?)?['month'] as String? ?? '',
      basic: j['basic'] as String? ?? '0.00',
      components: [
        for (final c in (j['components'] as List? ?? const []))
          PayslipComponent.fromJson((c as Map).cast()),
      ],
      gross: j['gross'] as String? ?? '0.00',
      deductions: j['deductions'] as String? ?? '0.00',
      workingDays: (j['workingDays'] as num?)?.toInt(),
      attendanceThrough: j['attendanceThrough'] as String?,
      absentDates: [
        for (final d in (j['absentDates'] as List? ?? const [])) d as String,
      ],
      lateDates: [
        for (final d in (j['lateDates'] as List? ?? const [])) d as String,
      ],
      lateRule: (j['lateRule'] as num?)?.toInt(),
      lateDeductionDays: j['lateDeductionDays'] as num? ?? 0,
      lateDaysUntilNext: (j['lateDaysUntilNext'] as num?)?.toInt(),
      absentPenaltyDays: j['absentPenaltyDays'] as num? ?? 1,
      lateDeductDays: j['lateDeductDays'] as num? ?? 1,
      deductionDays: j['deductionDays'] as num?,
      overtimeMinutes: (j['overtimeMinutes'] as num?)?.toInt() ?? 0,
      overtimePay: j['overtimePay'] as String? ?? '0.00',
      dayRate: j['dayRate'] as String? ?? '0.00',
      absenceDeduction: j['absenceDeduction'] as String? ?? '0.00',
      net: j['net'] as String? ?? '0.00',
      paidAmount: j['paidAmount'] as String? ?? '0.00',
      due: j['due'] as String? ?? '0.00',
      status: PayStatus.parse(j['paymentStatus'] as String?),
      note: note == null || note.isEmpty ? null : note,
      locked: j['lockedAt'] != null,
      payments: [
        for (final p in (j['payments'] as List? ?? const []))
          PayslipPayment.fromJson((p as Map).cast()),
      ],
    );
  }
}

class PayslipPage {
  const PayslipPage(this.rows, this.total);
  final List<Payslip> rows;
  final int total;
}

class PayslipRepository {
  PayslipRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  static const pageSize = 24;

  /// Newest month first. Page 1 is kept for offline.
  Future<Saved<PayslipPage>> page(int page) async {
    Future<Map<String, dynamic>> fetch() async {
      final res = await _api.get<List<dynamic>>(
        '/payroll/me/payslips',
        query: {'page': page, 'limit': pageSize},
      );
      return {'rows': res.data, 'total': res.meta?['total']};
    }

    PayslipPage parse(Object? j) {
      final m = j as Map<String, dynamic>;
      final rows = [
        for (final r in m['rows'] as List)
          Payslip.fromJson(r as Map<String, dynamic>),
      ];
      return PayslipPage(rows, (m['total'] as num?)?.toInt() ?? rows.length);
    }

    if (page > 1) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'payslips.me', fetch, parse);
  }

  /// One payslip with its payments; each opened one is kept for offline.
  Future<Saved<Payslip>> detail(String id) => cachedFetch(
    _db,
    'payslips.me.$id',
    () async =>
        (await _api.get<Map<String, dynamic>>('/payroll/me/payslips/$id')).data,
    (j) => Payslip.fromJson(j as Map<String, dynamic>),
  );

  /// The salary slip as the server prints it (payroll.md "Payslip PDF"),
  /// saved to a temp file named like the server's `payslip-<month>.pdf`.
  Future<File> downloadPdf(Payslip p, {Directory? dir}) async {
    final bytes = await _api.bytes('/payroll/me/payslips/${p.id}/pdf');
    final to = dir ?? await getTemporaryDirectory();
    final file = File('${to.path}/payslip-${p.month}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

final payslipRepositoryProvider = Provider<PayslipRepository>(
  (ref) => PayslipRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final payslipFirstPageProvider = FutureProvider.autoDispose<Saved<PayslipPage>>(
  (ref) => ref.watch(payslipRepositoryProvider).page(1),
);

final payslipProvider = FutureProvider.autoDispose
    .family<Saved<Payslip>, String>(
      (ref, id) => ref.watch(payslipRepositoryProvider).detail(id),
    );
