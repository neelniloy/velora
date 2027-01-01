import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/config/env.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/core/widgets/company_brand.dart';
import 'package:velora/features/attendance/ui/attendance_banner.dart';
import 'package:velora/features/attendance/ui/work_hours_line.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/auth/ui/splash_screen.dart';
import 'package:velora/features/home/home_header.dart';
import 'package:velora/features/home/in_house_home_screen.dart';

import 'support/fake_server.dart';

/// `/auth/me` of an in-house employee: no dashboard, no field tracking.
Map<String, dynamic> _json({Object? company, Object? workHours}) => {
  'id': 'me',
  'name': 'Nadia Karim',
  'phone': '01711000009',
  'email': null,
  'role': {'id': 'r5', 'name': 'Office Staff', 'level': 5},
  'permissions': ['attendance.self', 'payroll.own_payslip'],
  'reportsTo': null,
  'company': ?company,
  'workHours': ?workHours,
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
};

const _evening = {
  'shift': {'id': 's', 'name': 'Evening'},
  'officeStart': '14:00',
  'lateThreshold': '14:15',
  'earlyCheckOutThreshold': '22:00',
  'officeClose': '22:00',
};

/// A logo still on its way.
class _NeverLoads extends ImageProvider<_NeverLoads> {
  @override
  Future<_NeverLoads> obtainKey(ImageConfiguration _) => Future.value(this);
  @override
  ImageStreamCompleter loadImage(_NeverLoads key, ImageDecoderCallback _) =>
      OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}

class _Session extends SessionController {
  _Session(this.me);
  final Me me;
  @override
  SessionState build() => SignedIn(me);
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  late ImageProvider Function(String) realImageFor;
  final asked = <String>[];
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    realImageFor = CompanyBrand.imageFor;
    asked.clear();
  });
  tearDown(() async {
    CompanyBrand.imageFor = realImageFor;
    await db.close();
  });

  /// A logo of [width] × [height] px for any address.
  Future<void> logo(WidgetTester tester, int width, int height) async {
    final png = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..color = const Color(0xFF00AA55),
      );
      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }))!;
    CompanyBrand.imageFor = (url) {
      asked.add(url);
      return MemoryImage(Uint8List.fromList(png));
    };
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Map<String, dynamic>? me,
    Map<String, dynamic>? cached,
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    if (cached != null) await store.writeCachedMe(jsonEncode(cached));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(
            () => _Session(Me.fromJson(me ?? _json())),
          ),
          secureStoreProvider.overrideWithValue(store),
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
                ..httpClientAdapter = FakeServer((_) => (503, null)),
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  test('company and hours are read; a profile saved before them has none', () {
    final me = Me.fromJson(
      _json(
        company: {'id': 'c', 'name': 'Velora Home', 'logoUrl': '/logos/a.webp'},
        workHours: _evening,
      ),
    );
    expect(
      (me.company!.name, me.company!.logoUrl),
      ('Velora Home', '/logos/a.webp'),
    );
    expect(
      (me.workHours!.shiftName, me.workHours!.officeStart),
      ('Evening', '14:00'),
    );
    final old = Me.fromJson(_json());
    expect(old.company, isNull);
    expect(old.workHours, isNull);
  });

  group('CompanyBrand', () {
    testWidgets('no logo: the name only, nothing downloaded', (tester) async {
      await logo(tester, 10, 10);
      await pump(tester, const CompanyBrand(name: 'Velora', logoUrl: null));
      expect(find.text('Velora'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(asked, isEmpty);
    });

    for (final light in [false, true]) {
      testWidgets('a wide logo keeps its shape (light: $light)', (
        tester,
      ) async {
        await logo(tester, 512, 128); // 4 : 1
        await pump(
          tester,
          CompanyBrand(
            name: 'A Company With Quite A Long Name Indeed Limited',
            logoUrl: '/logos/a.webp',
            light: light,
          ),
          scale: 1.4,
        );
        expect(asked.first, '${Env.apiBaseUrl}/logos/a.webp');
        final image = tester.widget<Image>(find.byType(Image));
        expect(image.fit, BoxFit.contain);
        expect(
          tester.getSize(find.byType(RawImage)).width,
          lessThanOrEqualTo(CompanyBrand.maxWidth),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets("a logo that can't load leaves the name", (tester) async {
      CompanyBrand.imageFor = (_) => MemoryImage(Uint8List.fromList([1, 2]));
      await pump(
        tester,
        const CompanyBrand(name: 'Velora Home', logoUrl: '/logos/a.webp'),
      );
      expect(find.text('Velora Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Home header', () {
    Me me(String? logoUrl) => Me.fromJson(
      _json(company: {'id': 'c', 'name': 'Elegance', 'logoUrl': logoUrl}),
    );

    for (final (w, h) in [(512, 215), (433, 96), (100, 100)]) {
      testWidgets('logo $w × $h: beside the bell, the name on the '
          "person's line, and nothing moves when it loads", (tester) async {
        await logo(tester, w, h);
        final show = CompanyBrand.imageFor;
        final header = Align(
          alignment: Alignment.topCenter,
          child: HomeHeader(me: me('/logos/a.webp')),
        );
        CompanyBrand.imageFor = (_) => _NeverLoads();
        await pump(tester, header);
        final person = tester.getRect(find.text('Nadia'));
        await unmount(tester);
        CompanyBrand.imageFor = show;
        await pump(tester, header);

        expect(tester.getRect(find.text('Nadia')), person);
        final image = tester.getRect(find.byType(RawImage));
        final bell = tester.getRect(find.byTooltip('Notifications'));
        expect(image.height, 40);
        expect(image.center.dy, closeTo(bell.center.dy, 0.5));
        expect(image.right, lessThan(bell.left));
        final company = tester.getRect(find.text('Elegance'));
        expect(company.center.dy, closeTo(person.center.dy, 6));
        expect(company.left, greaterThan(person.right));
        expect(company.right, closeTo(bell.right, 0.5));
        final date = find.text(fmt.date(fmt.dhakaNow()));
        expect(tester.getRect(date).right, closeTo(bell.right, 0.5));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets("large text and a long company: the person's name stays "
        'whole', (tester) async {
      await logo(tester, 433, 96);
      final json = {
        ..._json(
          company: {
            'id': 'c',
            'name': 'Elegance Beauty Products Limited',
            'logoUrl': '/logos/a.webp',
          },
        ),
        'name': 'Rakibul Islam',
      };
      await pump(
        tester,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: HomeHeader(me: Me.fromJson(json)),
        ),
        scale: 1.4,
      );
      final name = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Rakibul'),
          matching: find.byType(RichText),
        ),
      );
      expect(name.didExceedMaxLines, isFalse);
      expect(
        name.size.width,
        greaterThanOrEqualTo(name.getMaxIntrinsicWidth(double.infinity) - 0.5),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no logo: the name once, at the top', (tester) async {
      await pump(tester, HomeHeader(me: me(null)), scale: 1.4);
      expect(find.text('Elegance'), findsOneWidget);
      expect(find.byTooltip('Notifications'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text('Elegance')).dy,
        lessThan(tester.getTopLeft(find.text('Nadia')).dy),
      );
    });

    testWidgets('a profile saved before companies: still a bell', (
      tester,
    ) async {
      await pump(tester, HomeHeader(me: Me.fromJson(_json())));
      expect(find.byType(CompanyBrand), findsNothing);
      expect(find.byTooltip('Notifications'), findsOneWidget);
    });
  });

  group('Your hours', () {
    testWidgets("a shift's", (tester) async {
      await pump(tester, const WorkHoursLine(), me: _json(workHours: _evening));
      expect(
        find.text(
          'Your hours 2:00 pm – 10:00 pm · late after 2:15 pm · Evening shift',
        ),
        findsOneWidget,
      );
    });

    testWidgets('office hours, no shift', (tester) async {
      await pump(
        tester,
        const WorkHoursLine(),
        me: _json(
          workHours: {
            ..._evening,
            'shift': null,
            'officeStart': '10:00',
            'lateThreshold': '10:20',
            'officeClose': '18:00',
          },
        ),
      );
      expect(
        find.text('Your hours 10:00 am – 6:00 pm · late after 10:20 am'),
        findsOneWidget,
      );
    });

    testWidgets('an old saved profile: nothing', (tester) async {
      await pump(tester, const WorkHoursLine());
      expect(find.byType(Text), findsNothing);
    });
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('in-house Home: attendance, hours, links (×$scale)', (
      tester,
    ) async {
      await pump(
        tester,
        const InHouseHomeScreen(),
        me: _json(
          company: {'id': 'c', 'name': 'Velora Home', 'logoUrl': null},
          workHours: _evening,
        ),
        scale: scale,
      );
      expect(find.text('Velora Home'), findsOneWidget);
      expect(find.text('Nadia'), findsOneWidget);
      expect(find.byType(AttendanceBanner), findsOneWidget);
      expect(find.textContaining('late after 2:15 pm'), findsOneWidget);
      expect(find.byTooltip('Notifications'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Announcements'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Payslips'), findsOneWidget);
      expect(find.textContaining('racking'), findsNothing);
      expect(find.textContaining('being built'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  group('splash', () {
    testWidgets("the saved profile's company", (tester) async {
      await pump(
        tester,
        const SplashScreen(),
        cached: _json(
          company: {'id': 'c', 'name': 'Velora Home', 'logoUrl': null},
        ),
      );
      expect(find.text('Velora Home'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('nobody signed in, or Velora: just the wordmark', (
      tester,
    ) async {
      await pump(tester, const SplashScreen());
      expect(find.byType(CompanyBrand), findsNothing);
      await unmount(tester);
      await pump(
        tester,
        const SplashScreen(),
        cached: _json(
          company: {'id': 'v', 'name': 'Velora', 'logoUrl': '/logos/v.webp'},
        ),
      );
      expect(find.byType(CompanyBrand), findsNothing);
      await unmount(tester);
    });
  });
}
