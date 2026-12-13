import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/location/quick_fix.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/attendance/data/attendance_models.dart';
import 'package:velora/features/attendance/data/attendance_repository.dart';
import 'package:velora/features/attendance/data/team_attendance.dart';
import 'package:velora/features/attendance/ui/attendance_screen.dart';
import 'package:velora/features/attendance/ui/missed_checkout_layer.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';

import 'support/fake_server.dart';

/// The 2026-12-11 attendance rules (docs/api/attendance.md): marks sent at
/// the tap with `date`, breaks and flags on the day, and the missed
/// check-out popup.
void main() {
  fmt.initFormats();

  Map<String, Object?> day({
    String date = '2026-12-10',
    String status = 'checked_in',
    bool late = false,
    List<Map<String, Object?>> breaks = const [],
  }) => {
    'id': 'd-$date',
    'date': date,
    'status': status,
    'checkIn': {
      'at': '${date}T04:31:00.000Z',
      'lat': 23.78,
      'lng': 90.41,
      'accuracyM': 8.5,
      'isMocked': false,
      'address': null,
      'source': 'app',
      'hasSelfie': true,
    },
    'checkOut': null,
    'flags': {'late': late, 'workingDay': true},
    'workedMinutes': 0,
    'breakMinutes': 30,
    'breaks': breaks,
    'lateReason': null,
    'earlyCheckOutReason': null,
    'notes': null,
  };

  group('day object', () {
    test('flags, breaks and status are read', () {
      final d = AttendanceDay.fromJson(
        day(
          late: true,
          status: 'missed_checkout',
          breaks: [
            {
              'id': 'b1',
              'startedAt': '2026-12-10T06:00:00.000Z',
              'endedAt': '2026-12-10T06:30:00.000Z',
              'minutes': 30,
            },
            {'id': 'b2', 'startedAt': '2026-12-10T09:00:00.000Z'},
          ],
        ),
      );
      expect(d.flags.late, isTrue);
      expect(d.flags.earlyCheckOut, isFalse);
      expect(d.missedCheckOut, isTrue);
      expect(d.breaks, hasLength(2));
      expect(d.breakMinutes, 30);
      expect(d.runningBreak?.startedAt, DateTime.utc(2026, 12, 10, 9));
      expect(d.checkIn?.source, 'app');
    });

    test('today is on a break while a break runs', () {
      final d = AttendanceDay.fromJson(
        day(
          breaks: [
            {'id': 'b', 'startedAt': '2026-12-10T09:00:00.000Z'},
          ],
        ),
      );
      final t = todayAttendance(server: d, pending: const [], today: d.date);
      expect(t.next, NextMark.checkOut);
      expect(t.onBreak, isTrue);
    });

    test('an old day without the new fields still reads', () {
      final d = AttendanceDay.fromJson({
        'id': 'x',
        'date': '2026-12-01',
        'checkIn': {'at': '2026-12-01T04:00:00.000Z', 'hasSelfie': true},
        'checkOut': null,
      });
      expect(d.flags.late, isFalse);
      expect(d.breaks, isEmpty);
      expect(d.runningBreak, isNull);
    });
  });

  group('repository', () {
    late AppDatabase db;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      FlutterSecureStorage.setMockInitialValues({});
    });
    tearDown(() => db.close());

    (AttendanceRepository, FakeServer) make(
      (int, Object?) Function(RequestOptions) handler,
    ) {
      final server = FakeServer(handler);
      final store = SecureStore();
      final api = ApiClient(
        store: store,
        deviceHeaders: DeviceHeaders(store),
        dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
          ..httpClientAdapter = server,
      );
      return (AttendanceRepository(db, api), server);
    }

    const fix = GpsFix(lat: 23.78, lng: 90.41, accuracyM: 9, isMocked: false);

    test('a check-in is sent at once with today and no recordedAt', () async {
      final (repo, server) = make((_) => (201, {'data': day()}));
      final dir = await Directory.systemTemp.createTemp('velora');
      addTearDown(() => dir.delete(recursive: true));
      final selfie = File('${dir.path}/s.jpg')..writeAsBytesSync([1, 2, 3]);

      final d = await repo.sendMark(
        id: 'mark-1',
        kind: MarkKind.checkIn,
        fix: fix,
        selfie: selfie.path,
      );
      expect(d.id, 'd-2026-12-10');
      final call = server.calls.single;
      expect(call.path, '/attendance/check-in');
      final form = call.data as FormData;
      final fields = Map.fromEntries(form.fields);
      expect(fields['id'], 'mark-1');
      expect(fields['date'], fmt.apiDate(DateTime.now()));
      expect(fields.containsKey('recordedAt'), isFalse);
      expect(fields['isMocked'], 'false');
      expect(form.files.single.key, 'selfie');
    });

    test('an Admin check-out without a selfie carries the notes', () async {
      final (repo, server) = make((_) => (200, {'data': day()}));
      await repo.sendMark(
        id: 'mark-2',
        kind: MarkKind.checkOut,
        fix: fix,
        notes: '  Visited two outlets  ',
      );
      final call = server.calls.single;
      expect(call.path, '/attendance/check-out');
      final form = call.data as FormData;
      expect(form.files, isEmpty);
      expect(Map.fromEntries(form.fields)['notes'], 'Visited two outlets');
    });

    test('breaks send today', () async {
      final (repo, server) = make((_) => (200, {'data': day()}));
      await repo.breakNow(start: true);
      await repo.breakNow(start: false);
      expect(server.calls.map((c) => c.path), [
        '/attendance/breaks/start',
        '/attendance/breaks/end',
      ]);
      expect(server.calls.first.data, {'date': fmt.apiDate(DateTime.now())});
    });

    test('blocking: a day or null', () async {
      var blocked = true;
      final (repo, _) = make(
        (_) => (
          200,
          {
            'data': {'day': blocked ? day(status: 'missed_checkout') : null},
          },
        ),
      );
      expect((await repo.blocking())?.missedCheckOut, isTrue);
      blocked = false;
      expect(await repo.blocking(), isNull);
    });

    test('the missed check-out draft is kept and cleared', () async {
      final (repo, _) = make((_) => (404, null));
      await repo.saveCheckoutDraft('d1', {
        'reason': 'Forgot it',
        'time': '18:40',
      });
      expect((await repo.checkoutDraft('d1'))?['time'], '18:40');
      await repo.saveCheckoutDraft('d1', null);
      expect(await repo.checkoutDraft('d1'), isNull);
    });
  });

  group('missed check-out popup', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    for (final text in [1.0, 1.4]) {
      testWidgets('blocks until sent, then closes (text $text×)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        FlutterSecureStorage.setMockInitialValues({});

        var fixed = false;
        Object? sent;
        final server = FakeServer(
          (o) => switch (o.path) {
            '/attendance/me/blocking' => (
              200,
              {
                'data': {'day': fixed ? null : day(status: 'missed_checkout')},
              },
            ),
            '/attendance/checkout-requests/suggestions' => (
              200,
              {
                'data': {
                  'reasons': ['Forgot to check out', 'Phone battery died'],
                },
              },
            ),
            '/attendance/checkout-requests' => () {
              sent = o.data;
              fixed = true;
              return (201, {'data': <String, Object?>{}});
            }(),
            _ => (404, null),
          },
        );
        final store = SecureStore();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionProvider.overrideWith(_So.new),
              databaseProvider.overrideWithValue(db),
              apiClientProvider.overrideWithValue(
                ApiClient(
                  store: store,
                  deviceHeaders: DeviceHeaders(store),
                  dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
                    ..httpClientAdapter = server,
                ),
              ),
            ],
            child: MaterialApp(
              builder: (_, child) => MissedCheckoutLayer(child: child!),
              home: const Scaffold(body: Text('Home')),
            ),
          ),
        );
        // A time from an earlier try, kept as a draft.
        await tester.runAsync(
          () => db.writeMeta(
            'attendance.checkoutDraft.d-2026-12-10',
            jsonEncode({'reason': '', 'time': '18:40'}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        expect(
          find.text('You forgot to check out on 10/12/2026'),
          findsOneWidget,
        );
        expect(find.text('6:40 pm'), findsOneWidget);
        // Back doesn't close it.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(MissedCheckoutView), findsOneWidget);

        FilledButton submit() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Submit'),
        );
        expect(submit().onPressed, isNull); // no reason yet

        // A suggestion fills the reason and the chips hide.
        await tester.scrollUntilVisible(
          find.text('Forgot to check out'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Forgot to check out'));
        await tester.pumpAndSettle();
        expect(find.byType(ActionChip), findsNothing);
        expect(submit().onPressed, isNotNull);

        await tester.tap(find.text('Submit'));
        await tester.pumpAndSettle();
        expect(sent, {
          'attendanceId': 'd-2026-12-10',
          'checkOutTime': '18:40',
          'reason': 'Forgot to check out',
        });
        expect(find.byType(MissedCheckoutView), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        expect(
          await tester.runAsync(
            () => db.readMeta('attendance.checkoutDraft.d-2026-12-10'),
          ),
          isNull,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('server statuses', () {
    final open = AttendanceDay.fromJson(day());
    final missed = AttendanceDay.fromJson(day(status: 'missed_checkout'));
    final done = AttendanceDay.fromJson({
      ...day(status: 'checked_out'),
      'checkOut': {'at': '2026-12-10T12:00:00.000Z', 'hasSelfie': true},
    });

    test('statuses map to squares', () {
      DayKind k(String s, {AttendanceDay? d, String date = '2026-12-10'}) =>
          kindFromStatus(s, date: date, today: '2026-12-12', day: d);
      expect(k('present', d: done), DayKind.present);
      expect(k('late', d: done), DayKind.late);
      expect(k('late', d: missed), DayKind.incomplete);
      expect(k('present', d: open, date: '2026-12-12'), DayKind.live);
      // Open today but late: stays Late (the server counts it as late).
      expect(k('late', d: open, date: '2026-12-12'), DayKind.late);
      expect(k('absent'), DayKind.absent);
      expect(k('leave'), DayKind.leave);
      expect(k('weekend'), DayKind.dayOff);
      expect(k('holiday'), DayKind.holiday);
      expect(k('upcoming'), DayKind.future);
      expect(k('before_joining'), DayKind.none);
      expect(k('pending'), DayKind.none);
    });

    test('team rows use the server\'s worked time and notes', () {
      final d = AttendanceDay.fromJson({
        ...day(status: 'checked_out'),
        'checkOut': {'at': '2026-12-10T07:09:00.000Z', 'hasSelfie': true},
        'flags': {'earlyCheckOut': true},
        'workedMinutes': 148,
        'breakMinutes': 3,
      });
      expect(workedOf(d), const Duration(minutes: 148));
      expect(dayNotesLine(d), 'Breaks 3m · Left early');
      expect(workedOf(open), isNull); // still open: counted from the clock
      expect(dayNotesLine(open), 'Breaks 30m');
    });

    test('the tally follows the server totals', () {
      final row = TeamMonthRow.fromJson({
        'user': {'id': 'u', 'name': 'A', 'role': 'SO'},
        'since': '2026-11-01',
        'days': [day(status: 'missed_checkout')],
        'leaves': [],
        'statuses': [
          {'date': '2026-12-10', 'status': 'late'},
          {'date': '2026-12-09', 'status': 'absent'},
        ],
        'totals': {'present': 7, 'absent': 1, 'late': 2, 'leave': 1},
      });
      final kinds = row.kinds(
        '2026-12',
        today: '2026-12-12',
        calendar: WorkCalendar.fallback,
      );
      expect(kinds['2026-12-10'], DayKind.incomplete);
      expect(kinds['2026-12-09'], DayKind.absent);
      final t = MonthTally.forRow(row, kinds.values);
      expect(
        (t.present, t.absent, t.late, t.leave, t.noCheckOut),
        (7, 1, 2, 1, 1),
      );
    });
  });

  group('my month', () {
    setUpAll(() async {
      // The app's real fonts, so widths at 1.4× match the phone.
      final loader = FontLoader('Poppins');
      for (final f in ['Regular', 'Medium', 'SemiBold']) {
        loader.addFont(rootBundle.load('assets/fonts/Poppins-$f.ttf'));
      }
      await loader.load();
    });
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    final today = fmt.apiDate(DateTime.now());
    final month = fmt.apiMonth(DateTime.now());
    // Two earlier days this month, when there are any.
    final d1 = '$month-01', d2 = '$month-02';
    final early = today.compareTo(d2) <= 0;

    for (final text in [1.0, 1.4]) {
      testWidgets('statuses, totals, a late day\'s reason (text $text×)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360 * 3, 740 * 3);
        tester.view.devicePixelRatio = 3;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        FlutterSecureStorage.setMockInitialValues({});
        Object? reason;
        final server = FakeServer(
          (o) => switch (o.path) {
            '/attendance/me/month' => (
              200,
              {
                'data': {
                  'user': {'id': 'me', 'name': 'Arif Hossain', 'role': 'SO'},
                  'since': '2026-01-01',
                  'leftOn': null,
                  'days': [
                    {
                      ...day(date: d1, status: 'checked_out', late: true),
                      'checkOut': {
                        'at': '${d1}T12:00:00.000Z',
                        'hasSelfie': true,
                      },
                      'workedMinutes': 419,
                    },
                    day(date: d2, status: 'missed_checkout'),
                  ],
                  'leaves': [],
                  'statuses': [
                    {'date': d1, 'status': 'late'},
                    {'date': d2, 'status': 'present'},
                  ],
                  'totals': {
                    'workingDays': 26,
                    'workingDaysOver': 2,
                    'present': 2,
                    'absent': 0,
                    'late': 1,
                    'earlyCheckOut': 0,
                    'leave': 0,
                    'totalWorkedMinutes': 419,
                    'averageWorkedMinutes': 419,
                    'attendanceRate': 1,
                  },
                },
              },
            ),
            '/settings/calendar' => (
              403,
              {
                'error': {'code': 'FORBIDDEN'},
              },
            ),
            final p when p.endsWith('/reason') => () {
              reason = o.data;
              return (200, {'data': day(date: d1, late: true)});
            }(),
            _ => (404, null),
          },
        );
        final store = SecureStore();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionProvider.overrideWith(_So.new),
              databaseProvider.overrideWithValue(db),
              apiClientProvider.overrideWithValue(
                ApiClient(
                  store: store,
                  deviceHeaders: DeviceHeaders(store),
                  dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
                    ..httpClientAdapter = server,
                ),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Poppins'),
              home: const Scaffold(body: AttendanceScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          server.calls
              .firstWhere((c) => c.path == '/attendance/me/month')
              .queryParameters['month'],
          month,
        );
        expect(find.text('Late'), findsWidgets); // tile, legend, pill
        expect(find.textContaining('100.0% attendance'), findsOneWidget);
        if (early) {
          await tester.pumpWidget(const SizedBox());
          await tester.pump(Duration.zero);
          return; // the 1st and 2nd aren't over yet
        }

        await tester.scrollUntilVisible(
          find.text('Add a reason for being late'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Missed check-out'), findsWidgets);
        expect(find.textContaining('6h 59m'), findsNWidgets(2)); // summary, day
        // Into the middle of the screen, clear of the edges.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add a reason for being late'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Traffic on the bridge');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(reason, {'kind': 'late', 'reason': 'Traffic on the bridge'});
        expect(find.text('Reason saved'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5)); // the snack bar
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Drift closes its streams on a zero timer: let it run.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(Duration.zero);
      });
    }
  });
}

class _So extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Arif Hossain',
      'phone': '01711000001',
      'email': null,
      'role': {'id': 'r10', 'name': 'SO', 'level': 10},
      'permissions': ['attendance.self'],
      'reportsTo': null,
      'scope': {'zones': [], 'areas': []},
      'distributors': [],
      'tracking': {
        'enabled': false,
        'workDays': [6, 7, 1, 2, 3, 4],
        'workStart': '09:00',
        'workEnd': '18:00',
        'inactivityMinutes': 20,
        'radiusM': 50,
        'pingIntervalS': 60,
      },
      'mustChangePassword': false,
      'twoFactor': {
        'required': false,
        'enabled': false,
        'skipped': false,
        'recoveryCodesLeft': 0,
      },
      'sessionExpiresAt': null,
      'serverTime': null,
    }),
  );
}
