import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/attendance/data/attendance_models.dart';
import 'package:velora/features/attendance/data/team_attendance.dart';
import 'package:velora/features/attendance/ui/attendance_screen.dart';
import 'package:velora/features/attendance/ui/team_attendance_views.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';

import 'support/fake_server.dart';

Map<String, Object?> _dayJson(String date, {bool out = true}) => {
  'id': 'd-$date',
  'date': date,
  'status': out ? 'checked_out' : 'checked_in',
  'checkIn': {'at': '${date}T03:02:00.000Z', 'hasSelfie': true},
  'checkOut': out ? {'at': '${date}T12:00:00.000Z', 'hasSelfie': true} : null,
};

Map<String, Object?> _user(String id, String name, [String role = 'SO']) => {
  'id': id,
  'name': name,
  'role': role,
};

Map<String, Object?> _leave(String date, String reason) => {
  'date': date,
  'reason': reason,
  'markedBy': {'id': 'a1', 'name': 'Farhana Rahman'},
  'markedAt': '${date}T04:00:00.000Z',
};

class _Asm extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Rakibul Islam',
      'phone': '01711000009',
      'email': null,
      'role': {'id': 'r50', 'name': 'ASM', 'level': 50},
      // No attendance.self: the banner and "Mine" stay out of this test.
      'permissions': ['attendance.view'],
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

void main() {
  setUpAll(() async {
    fmt.initFormats();
    // The app's real fonts, so widths at 1.4× match the phone.
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await loader.load();
    }

    await load('Poppins', [
      'Poppins-Regular',
      'Poppins-Medium',
      'Poppins-SemiBold',
    ]);
    await load('HindSiliguri', ['HindSiliguri-Regular', 'HindSiliguri-Medium']);
  });

  group('models', () {
    test('a check-in on a leave day counts as present', () {
      final k = classifyDay(
        date: '2026-12-08',
        today: '2026-12-10',
        day: AttendanceDay.fromJson(_dayJson('2026-12-08')),
        hasPending: false,
        calendar: WorkCalendar.fallback,
        onLeave: true,
      );
      expect(k, DayKind.present);
    });

    test('leave beats absent, but not a day off', () {
      DayKind k(String d) => classifyDay(
        date: d,
        today: '2026-12-10',
        day: null,
        hasPending: false,
        calendar: WorkCalendar.fallback,
        onLeave: true,
      );
      expect(k('2026-12-08'), DayKind.leave); // Tuesday
      expect(k('2026-12-14'), DayKind.leave); // future leave shows too
    });

    test('monthly row: days, leaves, since; the tally', () {
      final row = TeamMonthRow.fromJson({
        'user': _user('u1', 'Arif Hossain'),
        'since': '2026-12-03',
        'days': [_dayJson('2026-12-05'), _dayJson('2026-12-06', out: false)],
        'leaves': [_leave('2026-12-07', 'Sick')],
      });
      expect(row.person.role, 'SO');
      expect(row.leaves['2026-12-07']!.markedBy, 'Farhana Rahman');
      final kinds = row.kinds(
        '2026-12',
        today: '2026-12-10',
        calendar: WorkCalendar.fallback,
      );
      expect(kinds['2026-12-01'], DayKind.none); // before the account
      expect(kinds['2026-12-04'], DayKind.dayOff); // Friday
      expect(kinds['2026-12-06'], DayKind.incomplete);
      final t = MonthTally.of(kinds.values);
      // 3 Thu, 5 Sat, 6 Sun, 7 Mon (leave), 8 Tue, 9 Wed.
      expect(t.present, 2);
      expect(t.noCheckOut, 1);
      expect(t.leave, 1);
      expect(t.absent, 3); // 3, 8, 9
    });

    test('role as an object is read too', () {
      final p = TeamPerson.fromJson({
        'id': 'u',
        'name': 'N',
        'role': {'id': 'r', 'name': 'ASM'},
      });
      expect(p.role, 'ASM');
    });

    test('shiftDate crosses months and years', () {
      expect(shiftDate('2026-12-31', 1), '2027-01-01');
      expect(shiftDate('2026-03-01', -1), '2026-02-28');
    });
  });

  group('screens', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    fmt.initFormats(); // the dates below are worked out before any test
    final today = fmt.apiDate(DateTime.now());
    final month = fmt.apiMonth(DateTime.now());
    // The weekly day off is never today or yesterday, so the test reads the
    // same on any day of the week (with a fixed Friday off, it failed on
    // Fridays: today showed "Day off" instead of "Not checked in").
    final offDay = DateTime.parse(shiftDate(today, 2)).weekday;
    // A past working day, so "No check-in" applies.
    final past = shiftDate(today, -1);
    // A day of this month that isn't ahead: on the 1st, today.
    final inMonth = past.startsWith(month) ? past : today;

    (int, Object?) handler(RequestOptions o) => switch (o.path) {
      '/settings/calendar' => (
        200,
        {
          'data': {
            'weeklyOffDays': [offDay],
            'holidays': [],
          },
        },
      ),
      '/attendance/daily' => (
        200,
        {
          'data': [
            {
              'user': _user('u1', 'Arif Hossain'),
              'day': _dayJson(o.queryParameters['date'] as String),
              'leave': null,
            },
            {'user': _user('u2', 'Shakil Ahmed'), 'day': null, 'leave': null},
            {
              'user': _user('u3', 'Imran Kabir'),
              'day': null,
              'leave': _leave(o.queryParameters['date'] as String, 'Sick'),
            },
          ],
        },
      ),
      '/attendance/monthly' => (
        200,
        {
          'data': [
            {
              'user': _user('u1', 'Arif Hossain'),
              'since': '2025-01-01',
              'days': [_dayJson(inMonth)],
              'leaves': [],
            },
          ],
        },
      ),
      _ => (404, null),
    };

    Future<FakeServer> pump(WidgetTester tester, {double text = 1}) async {
      tester.view.physicalSize = const Size(360 * 3, 740 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureStore();
      final server = FakeServer(handler);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: AttendanceScreen()),
          ),
          GoRoute(
            path: '/attendance/team/:userId',
            builder: (_, s) => TeamMemberScreen(
              userId: s.pathParameters['userId']!,
              month: s.uri.queryParameters['month'],
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(_Asm.new),
            databaseProvider.overrideWithValue(db),
            apiClientProvider.overrideWithValue(
              ApiClient(
                store: store,
                deviceHeaders: DeviceHeaders(store),
                dio: dio,
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: ThemeData(fontFamily: 'Poppins'),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return server;
    }

    for (final text in [1.0, 1.4]) {
      testWidgets('day → filter → month → one person (text $text×)', (
        tester,
      ) async {
        final server = await pump(tester, text: text);
        // Without attendance.self, the team's day opens first.
        expect(find.text('Mine'), findsNothing);
        expect(
          server.calls
              .firstWhere((c) => c.path == '/attendance/daily')
              .queryParameters['date'],
          today,
        );
        expect(find.text('Arif Hossain'), findsOneWidget);
        expect(find.text('Not checked in'), findsOneWidget);
        expect(find.text('Leave'), findsWidgets); // chip and pill
        expect(find.text('Sick'), findsOneWidget);

        // Only those not in.
        await tester.tap(find.bySemanticsLabel('Not in, 1'));
        await tester.pumpAndSettle();
        expect(find.text('Shakil Ahmed'), findsOneWidget);
        expect(find.text('Arif Hossain'), findsNothing);

        // Yesterday: no check-in is now an absence.
        await tester.tap(find.byTooltip('Previous day'));
        await tester.pumpAndSettle();
        // On 1 January the last call is the other year's calendar.
        expect(
          server.calls
              .lastWhere((c) => c.path == '/attendance/daily')
              .queryParameters['date'],
          past,
        );
        expect(find.text('Arif Hossain'), findsOneWidget); // filter reset

        await tester.tap(find.text('Team by month'));
        await tester.pumpAndSettle();
        expect(
          server.calls
              .lastWhere((c) => c.path == '/attendance/monthly')
              .queryParameters['month'],
          month,
        );
        expect(find.text('1 present', findRichText: true), findsOneWidget);

        await tester.tap(find.text('Arif Hossain'));
        await tester.pumpAndSettle();
        expect(find.byType(TeamMemberScreen), findsOneWidget);
        expect(find.text('Arif Hossain'), findsOneWidget); // the header
        expect(find.text('Present'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('offline: the saved day, with a note', (tester) async {
      // First visit saves it.
      await pump(tester);
      expect(find.text('Arif Hossain'), findsOneWidget);
      final repo = TeamAttendanceRepository(
        ApiClient(
          store: SecureStore(),
          deviceHeaders: DeviceHeaders(SecureStore()),
          dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
            ..httpClientAdapter = FakeServer(
              (_) => throw DioException.connectionError(
                requestOptions: RequestOptions(),
                reason: 'offline',
              ),
            ),
        ),
        db,
      );
      final saved = await tester.runAsync(() => repo.daily(today));
      expect(saved!.savedAt, isNotNull);
      expect(saved.data.length, 3);
    });
  });
}
