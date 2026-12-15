import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/payslips/data/payslips.dart';
import 'package:velora/features/payslips/ui/payslip_detail_screen.dart';

import 'support/fake_server.dart';

Payslip _slip() => Payslip.fromJson({
  'id': 'p1',
  'run': {'id': 'r1', 'month': '2026-11'},
  'basic': '20000.00',
  'components': const [],
  'gross': '20000.00',
  'deductions': '0.00',
  'net': '20000.00',
  'paidAmount': '0.00',
  'due': '20000.00',
  'paymentStatus': 'unpaid',
  'payments': const [],
});

class _FakeRepo implements PayslipRepository {
  @override
  Future<File> downloadPdf(Payslip p, {Directory? dir}) async =>
      File('/cache/payslip-${p.month}.pdf');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(List<String>, List<String>)> tapDownload(
    WidgetTester tester, {
    required bool viewerOpens,
  }) async {
    final opened = <String>[];
    final shared = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          payslipRepositoryProvider.overrideWithValue(_FakeRepo()),
          pdfOpenerProvider.overrideWithValue((path) async {
            opened.add(path);
            return viewerOpens;
          }),
          pdfSharerProvider.overrideWithValue((path, title) async {
            shared.add('$path|$title');
          }),
        ],
        child: MaterialApp(
          home: Scaffold(body: PayslipPdfButton(payslip: _slip())),
        ),
      ),
    );
    await tester.tap(find.text('Download PDF'));
    await tester.pumpAndSettle();
    return (opened, shared);
  }

  testWidgets('Download PDF opens the payslip in the phone\'s viewer', (
    tester,
  ) async {
    final (opened, shared) = await tapDownload(tester, viewerOpens: true);
    expect(opened, ['/cache/payslip-2026-11.pdf']);
    expect(shared, isEmpty);
    expect(find.text('Download PDF'), findsOneWidget);
  });

  testWidgets('Download PDF falls back to the share sheet with no viewer', (
    tester,
  ) async {
    final (opened, shared) = await tapDownload(tester, viewerOpens: false);
    expect(opened, hasLength(1));
    expect(shared, ['/cache/payslip-2026-11.pdf|Payslip, November 2026']);
  });

  test(
    'Download PDF fetches the own payslip PDF as payslip-<month>.pdf',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureStore();
      final server = FakeServer((o) => (200, '%PDF-1.7'));
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server;
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = PayslipRepository(
        ApiClient(store: store, deviceHeaders: DeviceHeaders(store), dio: dio),
        db,
      );
      final dir = await Directory.systemTemp.createTemp('payslip');
      addTearDown(() => dir.delete(recursive: true));

      final slip = Payslip.fromJson({
        'id': 'p1',
        'run': {'id': 'r1', 'month': '2026-11'},
        'basic': '20000.00',
        'components': const [],
        'gross': '20000.00',
        'deductions': '0.00',
        'net': '20000.00',
        'paidAmount': '0.00',
        'due': '20000.00',
        'paymentStatus': 'unpaid',
        'payments': const [],
      });
      final file = await repo.downloadPdf(slip, dir: dir);

      expect(server.calls.single.path, '/payroll/me/payslips/p1/pdf');
      expect(file.path.endsWith('payslip-2026-11.pdf'), isTrue);
      expect(await file.readAsString(), contains('%PDF-1.7'));
    },
  );
}
