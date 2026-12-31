import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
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
import 'package:velora/core/widgets/app_button.dart';
import 'package:velora/core/widgets/soft.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/leave/data/leave.dart';
import 'package:velora/features/leave/ui/leave_detail_screen.dart';
import 'package:velora/features/leave/ui/leave_form_screen.dart';
import 'package:velora/features/leave/ui/leave_screen.dart';

import 'support/fake_server.dart';

final _me = Me.fromJson({
  'id': 'me',
  'name': 'Arif Hossain',
  'phone': '01711000001',
  'email': null,
  'role': {'id': 'r', 'name': 'SO', 'level': 4},
  'permissions': ['leave.apply'],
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
});

class _Session extends SessionController {
  @override
  SessionState build() => SignedIn(_me);
}

/// A business date [n] days from today. In the last days of December the
/// coming ones start on 1 January, so no range crosses the year by chance.
String _day(int n) {
  final now = DateTime.now();
  final year = fmt.dhakaNow().year;
  final late = !fmt
      .apiDate(now.add(const Duration(days: 13)))
      .startsWith('$year');
  return n > 0 && late
      ? fmt.apiDate(DateTime.utc(year, 12, 31 + n))
      : fmt.apiDate(now.add(Duration(days: n)));
}

/// 30 December to 3 January, always ahead of today.
final int _oldYear = fmt.dhakaNow().year + 1;
final int _newYear = _oldYear + 1;
final Map<String, Object?> _crossing = {
  'startDate': '$_oldYear-12-30',
  'endDate': '$_newYear-01-03',
  'days': 5,
  'year': _oldYear,
};

Map<String, dynamic> _app(
  String id, {
  String status = 'pending',
  int from = 5,
  int to = 6,
  String owner = 'me',
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'user': {'id': owner, 'name': 'Arif Hossain'},
  'leaveType': {'id': 'casual', 'name': 'Casual'},
  'startDate': _day(from),
  'endDate': _day(to),
  'days': to - from + 1,
  'year': int.parse(_day(from).substring(0, 4)),
  'reason': 'Family programme at home',
  'status': status,
  'adminComment': null,
  'decidedBy': null,
  'decidedAt': null,
  'cancelledAt': null,
  'cancelReason': null,
  'attachments': <Object?>[],
  'createdAt': '2026-12-20T04:12:00.000Z',
  'updatedAt': '2026-12-20T04:12:00.000Z',
  ...extra,
};

Map<String, dynamic> _doc(String id, String name) => {
  'id': id,
  'originalName': name,
  'mimeType': 'application/pdf',
  'size': 81234,
};

const _types = [
  {
    'id': 'casual',
    'name': 'Casual',
    'totalDays': 10,
    'requiresDocuments': false,
    'documentsFromDays': 1,
    'allowPastDates': false,
  },
  {
    'id': 'sick',
    'name': 'Sick',
    'totalDays': 14,
    'requiresDocuments': true,
    'documentsFromDays': 2,
    'allowPastDates': true,
  },
];

void main() {
  setUpAll(fmt.initFormats);

  late AppDatabase db;
  late FakeServer server;
  late Directory tmp;
  late List<dynamic> balances, mine;
  late Map<int, List<dynamic>> balancesOf; // a year with its own
  late Map<String, dynamic> one;
  (int, Object?)? refusal; // for POST and PATCH
  var offline = false;
  var toPick = <LeaveFile>[];

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    tmp = Directory.systemTemp.createTempSync('leave_test');
    refusal = null;
    offline = false;
    toPick = [];
    balancesOf = {};
    balances = [
      {
        'leaveType': {'id': 'casual', 'name': 'Casual'},
        'totalAllowed': 9,
        'carryForward': 1,
        'used': 3,
        'available': 7,
        'pending': 0,
      },
      {
        'leaveType': {'id': 'sick', 'name': 'Sick'},
        'totalAllowed': 14,
        'carryForward': 0,
        'used': 14,
        'available': 0,
        'pending': 0,
      },
    ];
    mine = [_app('a1'), _app('a2', status: 'approved', from: 9, to: 9)];
    one = _app('a1');
    server = FakeServer((o) {
      if (offline) return (503, null);
      if (o.method != 'GET') return refusal ?? (200, {'data': one});
      return switch (o.path) {
        '/leave/types' => (200, {'data': _types}),
        '/leave/balance' => (
          200,
          {'data': balancesOf[o.queryParameters['year']] ?? balances},
        ),
        '/leave/applications/mine/stats' => (
          200,
          {
            'data': {'pending': 1, 'approved': 1, 'upcoming': 2},
          },
        ),
        '/leave/applications/mine' => (
          200,
          {
            'data': mine,
            'meta': {'total': mine.length},
          },
        ),
        _ when o.path.contains('/attachments/') => (200, {'pdf': true}),
        _ => (200, {'data': one}),
      };
    });
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  LeaveFile file(String name, {int? size}) {
    final f = File('${tmp.path}/$name')..writeAsStringSync('x' * 20);
    return LeaveFile(path: f.path, name: name, size: size ?? 20);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  ApiClient api() {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    return ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server,
    );
  }

  final opened = <String>[];

  Future<GoRouter> pump(
    WidgetTester tester,
    String route, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    opened.clear();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('start')),
        ),
        GoRoute(path: '/leave', builder: (_, _) => const LeaveScreen()),
        GoRoute(
          path: '/leave/new',
          builder: (_, s) =>
              LeaveFormScreen(typeId: s.uri.queryParameters['type']),
        ),
        GoRoute(
          path: '/leave/:id',
          builder: (_, s) => LeaveDetailScreen(id: s.pathParameters['id']!),
        ),
        GoRoute(
          path: '/leave/:id/edit',
          builder: (_, s) => LeaveFormScreen(editId: s.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(_Session.new),
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(api()),
          leaveFilePickerProvider.overrideWithValue((_) async => toPick),
          documentOpenerProvider.overrideWithValue(
            (path, a) async => opened.add(path),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    router.push(route);
    await settle(tester);
    return router;
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    // Lists build their rows as they scroll into view.
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle(tester);
  }

  /// Fills the form through its draft: dates come from a date picker.
  Future<void> draft({
    String? editId,
    String? updatedAt,
    String typeId = 'casual',
    int from = 3,
    int to = 5,
    Map<String, Object?>? dates,
    String reason = 'Family programme at home',
    List<String> kept = const [],
  }) => LeaveRepository(api(), db).saveDraft(editId, {
    'updatedAt': updatedAt,
    'typeId': typeId,
    'start': dates?['startDate'] ?? _day(from),
    'end': dates?['endDate'] ?? _day(to),
    'reason': reason,
    'kept': kept,
    'files': <Object?>[],
  });

  RequestOptions sent(String method) =>
      server.calls.lastWhere((c) => c.method == method);
  Map<String, String> fields(RequestOptions o) =>
      Map.fromEntries((o.data as FormData).fields);
  Iterable<String> writes() =>
      server.calls.where((c) => c.method != 'GET').map((c) => c.path);

  group('rules', () {
    test('days count both ends, across a month, a year and a leap day', () {
      expect(leaveDays('2027-03-04', '2027-03-04'), 1);
      expect(leaveDays('2026-12-30', '2027-01-02'), 4);
      expect(leaveDays('2028-02-28', '2028-03-01'), 3);
      expect(leaveDays('2027-03-05', '2027-03-04'), 0);
    });

    test('days by year: split at 31 December', () {
      expect(leaveDaysByYear('2026-12-30', '2027-01-03'), {2026: 2, 2027: 3});
      expect(leaveDaysByYear('2026-12-31', '2027-01-01'), {2026: 1, 2027: 1});
      expect(leaveDaysByYear('2026-12-01', '2026-12-31'), {2026: 31});
      expect(leaveDaysByYear('2027-01-01', '2027-01-01'), {2027: 1});
    });

    test('cancel: waiting, or approved and not started', () {
      LeaveApplication a(String status, int from) => LeaveApplication.fromJson(
        _app('x', status: status, from: from, to: from),
      );
      final today = _day(0);
      expect(a('pending', -3).canCancel(today), isTrue);
      expect(a('approved', 1).canCancel(today), isTrue);
      expect(a('approved', 0).canCancel(today), isFalse); // starts today
      expect(a('rejected', 3).canCancel(today), isFalse);
      expect(a('cancelled', 3).canCancel(today), isFalse);
    });

    test('files: kind and size', () {
      LeaveFile f(String name, int size) =>
          LeaveFile(path: name, name: name, size: size);
      expect(f('a.PDF', maxLeaveFileBytes).problem, isNull);
      expect(f('a.pdf', maxLeaveFileBytes + 1).problem, contains('5 MB'));
      expect(f('a.heic', 10).problem, contains('PDF'));
      expect(f('noextension', 10).problem, isNotNull);
    });

    test("a document's name can't leave its folder", () async {
      final saved = await LeaveRepository(api(), db).download(
        'a1',
        LeaveAttachment.fromJson(_doc('d1', '../../evil.pdf')),
        dir: tmp,
      );
      expect(
        saved.path.replaceAll(r'\', '/'),
        '${tmp.path.replaceAll(r'\', '/')}/leave/d1/.._.._evil.pdf',
      );
    });
  });

  group('Leave', () {
    testWidgets('balances, counts and requests', (tester) async {
      await pump(tester, '/leave');
      expect(find.text('7 left'), findsOneWidget);
      expect(find.text('3 of 10 days used'), findsOneWidget);
      // None left: Apply is off.
      final apply = tester
          .widgetList<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Apply'),
          )
          .toList();
      expect(apply.map((b) => b.onPressed != null), [true, false]);
      await tester.scrollUntilVisible(
        find.textContaining('· 2 days'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('${fmt.date(_day(9))} · 1 day'), findsOneWidget);
      // A tab asks the server for that status.
      await tester.drag(
        find.widgetWithText(PillChip, 'All'),
        const Offset(-300, 0),
      );
      await tester.pump();
      await tap(tester, find.widgetWithText(PillChip, 'Rejected'));
      expect(
        server.calls
            .lastWhere((c) => c.path == '/leave/applications/mine')
            .queryParameters['status'],
        'rejected',
      );
    });

    testWidgets('another year: its balances, counts and requests', (
      tester,
    ) async {
      await pump(tester, '/leave');
      final next = fmt.dhakaNow().year + 1;
      await tap(tester, find.text('${next - 1}'));
      await tap(tester, find.text('$next'));
      for (final path in [
        '/leave/balance',
        '/leave/applications/mine',
        '/leave/applications/mine/stats',
      ]) {
        expect(
          '${server.calls.lastWhere((c) => c.path == path).queryParameters['year']}',
          '$next',
          reason: path,
        );
      }
    });

    testWidgets('no types yet: says so, nothing to apply for', (tester) async {
      balances = [];
      mine = [];
      await pump(tester, '/leave');
      expect(find.text("HR hasn't set up any leave types."), findsOneWidget);
      expect(find.text('Apply for leave'), findsNothing);
    });

    testWidgets('offline: the last load', (tester) async {
      await pump(tester, '/leave');
      await tester.pumpWidget(const SizedBox());
      offline = true;
      await pump(tester, '/leave');
      expect(find.textContaining('Offline · saved'), findsOneWidget);
      expect(find.text('7 left'), findsOneWidget);
    });
  });

  group('form', () {
    testWidgets('sends the request, then forgets the draft', (tester) async {
      await draft();
      await pump(tester, '/leave/new');
      expect(
        find.text(
          '3 days · 4 of 10 Casual days left after this, once approved',
        ),
        findsOneWidget,
      );
      expect(find.text('Documents (optional)'), findsOneWidget);
      await tap(tester, find.text('Send request'));
      expect(fields(sent('POST')), {
        'leaveTypeId': 'casual',
        'startDate': _day(3),
        'endDate': _day(5),
        'reason': 'Family programme at home',
      });
      expect(find.text('start'), findsOneWidget); // closed
      expect(await db.readMeta('leave.draft.new'), isNull);
    });

    testWidgets('dates: the first day sets the last one too', (tester) async {
      await pump(tester, '/leave/new?type=casual');
      expect(find.text('Pick a date'), findsNWidgets(2));
      await tap(tester, find.text('Pick a date').first);
      expect(find.text('First day of leave'), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.text(fmt.date(_day(0))), findsNWidgets(2));
      expect(find.textContaining('1 day · 6 of 10'), findsOneWidget);
      await tap(tester, find.text(fmt.date(_day(0))).last);
      expect(find.text('Last day of leave'), findsOneWidget);
      await tap(tester, find.text('OK'));
      expect(find.textContaining('1 day · 6 of 10'), findsOneWidget);
    });

    testWidgets('more days than available: red, not sent', (tester) async {
      await draft(to: 12);
      await pump(tester, '/leave/new');
      expect(find.text('10 days requested, 7 available'), findsOneWidget);
      await tap(tester, find.text('Send request'));
      expect(writes(), isEmpty);
    });

    /// Casual days of one year.
    List<dynamic> casual({required int available, int pending = 0}) => [
      {
        'leaveType': {'id': 'casual', 'name': 'Casual'},
        'totalAllowed': 10,
        'carryForward': 0,
        'used': 10 - available,
        'available': available,
        'pending': pending,
      },
    ];

    testWidgets('across 31 December: each year pays for its own days', (
      tester,
    ) async {
      // 5 days in all: more than the old year has left, but only 2 are its.
      balancesOf = {
        _oldYear: casual(available: 2),
        _newYear: casual(available: 10),
      };
      await draft(dates: _crossing);
      await pump(tester, '/leave/new');
      expect(find.text('5 days in all'), findsOneWidget);
      expect(
        find.text(
          '$_oldYear: 2 days · 0 of 10 Casual days left after this, once '
          'approved',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '$_newYear: 3 days · 7 of 10 Casual days left after this, once '
          'approved',
        ),
        findsOneWidget,
      );
      expect(find.text('$_oldYear: 2 left'), findsOneWidget);
      expect(find.text('$_newYear: 10 left'), findsOneWidget);
      await tap(tester, find.text('Send request'));
      expect(fields(sent('POST'))['endDate'], '$_newYear-01-03');
    });

    testWidgets('across 31 December: one year over is enough to stop it', (
      tester,
    ) async {
      balancesOf = {
        _oldYear: casual(available: 10),
        _newYear: casual(available: 2),
      };
      await draft(dates: _crossing);
      await pump(tester, '/leave/new');
      expect(
        find.text('$_newYear: 3 days requested, 2 available'),
        findsOneWidget,
      );
      expect(find.textContaining('$_oldYear: 2 days · 8 of 10'), findsOne);
      await tap(tester, find.text('Send request'));
      expect(writes(), isEmpty);
    });

    testWidgets('across 31 December: the warning is for its own year', (
      tester,
    ) async {
      balancesOf = {
        _oldYear: casual(available: 10, pending: 3),
        _newYear: casual(available: 4, pending: 2),
      };
      await draft(dates: _crossing);
      await pump(tester, '/leave/new');
      expect(
        find.textContaining('already have 2 days of $_newYear waiting'),
        findsOneWidget,
      );
      expect(find.textContaining('of $_oldYear waiting'), findsNothing);
    });

    testWidgets('editing one across 31 December: its own days in each year '
        "aren't counted twice", (tester) async {
      one = _app('a1', extra: _crossing);
      balancesOf = {
        _oldYear: casual(available: 2, pending: 2),
        _newYear: casual(available: 3, pending: 3),
      };
      await pump(tester, '/leave/a1/edit');
      expect(find.text('5 days in all'), findsOneWidget);
      expect(find.textContaining('waiting for approval'), findsNothing);
    });

    testWidgets('waiting requests already use the balance up: a warning', (
      tester,
    ) async {
      (balances.first as Map)['pending'] = 5;
      await draft();
      await pump(tester, '/leave/new');
      expect(find.textContaining('5 days waiting'), findsOneWidget);
      await tap(tester, find.text('Send request'));
      expect(writes(), ['/leave/applications']);
    });

    testWidgets('past first day: only for a type that allows it', (
      tester,
    ) async {
      (balances[1] as Map)['available'] = 5;
      await draft(from: -2, to: -2);
      await pump(tester, '/leave/new');
      await tap(tester, find.text('Send request'));
      expect(find.text("Casual leave can't start before today."), findsOne);
      expect(writes(), isEmpty);
      await tap(tester, find.text('Sick'));
      expect(find.textContaining("can't start before"), findsNothing);
      await tap(tester, find.text('Send request'));
      expect(fields(sent('POST'))['leaveTypeId'], 'sick');
    });

    testWidgets('documents: required from day 2, checked, sent', (
      tester,
    ) async {
      (balances[1] as Map)['available'] = 5;
      await draft(typeId: 'sick', from: 1, to: 2);
      await pump(tester, '/leave/new');
      expect(find.text('Documents (required)'), findsOneWidget);
      await tap(tester, find.text('Send request'));
      expect(find.text('Sick leave of 2 days needs a document.'), findsOne);
      expect(writes(), isEmpty);

      toPick = [
        file('note.pdf'),
        file('huge.pdf', size: maxLeaveFileBytes + 1),
      ];
      await tap(tester, find.text('Add a document'));
      await tap(tester, find.text('Choose files'));
      expect(find.text('note.pdf'), findsOneWidget);
      expect(find.textContaining('huge.pdf is over 5 MB'), findsOneWidget);
      // Changed since: the line above the button no longer applies.
      expect(find.text('Check the fields marked in red.'), findsNothing);

      await tap(tester, find.text('Send request'));
      final files = (sent('POST').data as FormData).files;
      expect(files.map((f) => f.key), ['attachments']);
      expect(files.single.value.filename, 'note.pdf');
      expect('${files.single.value.contentType}', 'application/pdf');
    });

    test('a photo gets a name people can read', () {
      final at = DateTime.utc(2026, 12, 30, 3, 58, 7); // 9:58:07 in Dhaka
      expect(
        photoName('scaled_911f7756-1f1b.jpg', at),
        'photo-2026-12-30-095807.jpg',
      );
      expect(photoName('1000012345.png', at), 'photo-2026-12-30-095807.png');
      expect(photoName('image', at), 'photo-2026-12-30-095807.jpg');
    });

    testWidgets('at most 5 documents', (tester) async {
      await draft();
      toPick = [for (var i = 1; i <= 6; i++) file('f$i.png')];
      await pump(tester, '/leave/new');
      await tap(tester, find.text('Add a document'));
      await tap(tester, find.text('Choose files'));
      expect(find.text('f5.png'), findsOneWidget);
      expect(find.text('f6.png'), findsNothing);
      expect(find.textContaining('1 left out'), findsOneWidget);
      expect(find.text('Add a document'), findsNothing);
    });

    testWidgets('refused: shown on its field, and the form is kept', (
      tester,
    ) async {
      await draft();
      refusal = (
        409,
        {
          'error': {'code': 'LEAVE_OVERLAP', 'message': 'x'},
        },
      );
      await pump(tester, '/leave/new');
      await tap(tester, find.text('Send request'));
      expect(find.textContaining('already have a waiting'), findsOneWidget);
      expect(find.text('Family programme at home'), findsOneWidget);
      expect(await db.readMeta('leave.draft.new'), isNotNull);
    });

    testWidgets('typing is kept; Start again clears it', (tester) async {
      await pump(tester, '/leave/new?type=casual');
      await tester.enterText(find.byType(TextField), 'My sister is getting');
      await tester.pumpWidget(const SizedBox()); // killed at once
      await settle(tester);
      final kept = jsonDecode((await db.readMeta('leave.draft.new'))!) as Map;
      expect(kept['reason'], 'My sister is getting');
      expect(kept['typeId'], 'casual');

      await pump(tester, '/leave/new');
      expect(find.text('My sister is getting'), findsOneWidget);
      await tap(tester, find.text('Start again'));
      expect(find.text('My sister is getting'), findsNothing);
      expect(await db.readMeta('leave.draft.new'), isNull);
    });

    testWidgets('edit: sends only what changed, and the documents kept', (
      tester,
    ) async {
      one = _app(
        'a1',
        extra: {
          'attachments': [_doc('d1', 'one.pdf'), _doc('d2', 'two.pdf')],
        },
      );
      // Its own 2 days are part of what's waiting: no warning for them.
      (balances.first as Map)['pending'] = 2;
      (balances.first as Map)['available'] = 3;
      await pump(tester, '/leave/a1/edit');
      expect(find.textContaining('waiting for approval'), findsNothing);
      await tester.enterText(find.byType(TextField), 'A longer family visit');
      await tap(tester, find.byTooltip('Remove one.pdf'));
      await tap(tester, find.text('Save changes'));
      expect(sent('PATCH').path, '/leave/applications/a1');
      expect(fields(sent('PATCH')), {
        'reason': 'A longer family visit',
        'keepAttachmentIds': '["d2"]',
      });
    });

    testWidgets('edit: a draft of an older version is left alone', (
      tester,
    ) async {
      await draft(editId: 'a1', updatedAt: 'older', reason: 'An old text here');
      await pump(tester, '/leave/a1/edit');
      expect(find.text('An old text here'), findsNothing);
      expect(find.text('Family programme at home'), findsOneWidget);
    });

    testWidgets("edit: a decided request can't be", (tester) async {
      one = _app('a1', status: 'approved');
      await pump(tester, '/leave/a1/edit');
      expect(find.text('This request is approved'), findsOneWidget);
      expect(find.text('Save changes'), findsNothing);
    });
  });

  group('detail', () {
    testWidgets('across 31 December: the days of each year', (tester) async {
      one = _app('a1', extra: _crossing);
      await pump(tester, '/leave/a1');
      expect(find.text('$_oldYear: 2 days, $_newYear: 3 days'), findsOne);
    });

    testWidgets('rejected: the comment, who and when; no buttons', (
      tester,
    ) async {
      one = _app(
        'a1',
        status: 'rejected',
        extra: {
          'adminComment': 'Too many people are away',
          'decidedBy': {'id': 'x', 'name': 'Farhana Rahman'},
          'decidedAt': '2026-12-21T05:00:00.000Z',
        },
      );
      await pump(tester, '/leave/a1');
      expect(find.text('Too many people are away'), findsOneWidget);
      expect(find.text('Comment from Farhana Rahman'), findsOneWidget);
      expect(find.text('Rejected by Farhana Rahman'), findsOneWidget);
      expect(find.byType(AppButton), findsNothing);
    });

    testWidgets('decided on the web while it is open: shown', (tester) async {
      await pump(tester, '/leave/a1');
      expect(find.text('Waiting for approval'), findsOneWidget);
      one = _app(
        'a1',
        status: 'approved',
        extra: {
          'decidedBy': {'id': 'x', 'name': 'Farhana Rahman'},
          'decidedAt': '2026-12-21T05:00:00.000Z',
        },
      );
      // What a leave push, and coming back to the app, do.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LeaveDetailScreen)),
      );
      leaveProviders.forEach(container.invalidate);
      await settle(tester);
      expect(find.text('Waiting for approval'), findsNothing);
      expect(find.text('Approved by Farhana Rahman'), findsOneWidget);
    });

    testWidgets('cancel an approved one, with a reason', (tester) async {
      one = _app('a1', status: 'approved');
      await pump(tester, '/leave/a1');
      expect(find.text('Edit'), findsNothing);
      await tap(tester, find.text('Cancel request'));
      expect(find.textContaining('go back to your balance'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Plans changed');
      await tap(tester, find.widgetWithText(TextButton, 'Cancel request'));
      expect(sent('POST').path, '/leave/applications/a1/cancel');
      expect(sent('POST').data, {'reason': 'Plans changed'});
    });

    testWidgets('payslip month closed: not cancelled, and why', (tester) async {
      one = _app('a1', status: 'approved');
      refusal = (
        423,
        {
          'error': {'code': 'PAYROLL_MONTH_LOCKED', 'message': 'x'},
        },
      );
      await pump(tester, '/leave/a1');
      await tap(tester, find.text('Cancel request'));
      await tap(tester, find.widgetWithText(TextButton, 'Cancel request'));
      expect(
        find.textContaining('Not cancelled. The payslip for that month'),
        findsOneWidget,
      );
    });

    testWidgets("a manager reads someone else's: no Edit, no Cancel", (
      tester,
    ) async {
      one = _app('a1', owner: 'other');
      await pump(tester, '/leave/a1');
      expect(find.text('Employee'), findsOneWidget);
      expect(find.byType(AppButton), findsNothing);
      expect(find.text('Approve or reject it from the web.'), findsOneWidget);
    });
  });

  testWidgets('large text on a small phone: nothing overflows', (tester) async {
    one = _app(
      'a1',
      extra: {
        'adminComment': 'Fine',
        'attachments': [_doc('d1', 'a rather long document name.pdf')],
      },
    );
    // Across 31 December: the longest the form and the request get.
    one = {...one, ..._crossing};
    await draft(dates: _crossing);
    for (final route in [
      '/leave',
      '/leave/new',
      '/leave/a1',
      '/leave/a1/edit',
    ]) {
      await pump(tester, route, scale: 1.4);
      expect(tester.takeException(), isNull, reason: route);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '$route, scrolled');
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }
  });
}
