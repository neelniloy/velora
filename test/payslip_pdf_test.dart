import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/payslips/data/payslips.dart';

import 'support/fake_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
