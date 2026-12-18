import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/saved.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/dashboard/data/management_dashboard.dart';
import 'package:velora/features/dashboard/ui/management_home_screen.dart';
import 'package:velora/core/widgets/clock_warning.dart';

// The example from docs/api/dashboard-reports.md, with figures filled in.
const Map<String, Object?> _dash = {
  'today': {
    'date': '2026-12-10',
    'invoiceCount': 412,
    'invoiceValue': '1480250.00',
    'activeSOs': 58,
  },
  'yesterday': {
    'date': '2026-12-09',
    'invoiceCount': 398,
    'invoiceValue': '1502000.00',
    'activeSOs': 57,
  },
  'month': {
    'month': '2026-12',
    'primarySales': '12500000.00',
    'secondarySales': '14802500.50',
    'collection': '9100000.00',
    'targetAchievementPct': {
      'primary': '61.20',
      'secondary': '74.05',
      'collection': null,
    },
  },
  'previous': {
    'from': '2026-11-01',
    'to': '2026-11-10',
    'primarySales': '11000000.00',
    'secondarySales': '14802500.50',
    'collection': '9500000.00',
  },
  'topSOs': [
    {
      'id': 's1',
      'name': 'Arif Hossain With A Very Long Name Indeed',
      'secondarySales': '1250000.00',
      'invoiceCount': 61,
    },
    {
      'id': 's2',
      'name': 'Shakil Ahmed',
      'secondarySales': '980000.00',
      'invoiceCount': 1,
    },
  ],
  'topZones': [
    {'id': 'z1', 'name': 'Dhaka', 'secondarySales': '9000000.00'},
    {'id': 'z2', 'name': 'Chattogram', 'secondarySales': '5802500.50'},
  ],
  'bottomSOs': [
    {'id': 's3', 'name': 'Imran Kabir', 'secondaryPct': '12.00'},
  ],
  'topProducts': [
    {
      'id': 'p1',
      'name': 'Velora Soap 100g',
      'unit': 'pcs',
      'category': {'id': 'c1', 'name': 'Soap'},
      'unitsSold': 1240,
      'salesValue': '62000.00',
    },
  ],
  'bottomProducts': [
    {
      'id': 'p2',
      'name': 'Velora Lotion',
      'unit': 'pcs',
      'category': null,
      'unitsSold': 0,
      'salesValue': '0.00',
    },
  ],
  'unsoldProducts': 7,
  'field': {'openAlerts': 3, 'inactiveNow': 2, 'signalLost': 1, 'zoneExit': 0},
  'pendingApprovals': 2,
};

const Map<String, Object?> _meJson = {
  'id': 'u1',
  'name': 'Rahim Uddin',
  'phone': '01711000000',
  'email': null,
  'role': {'id': 'r1', 'name': 'Sales Officer', 'level': 10},
  'permissions': [
    'dashboard.management',
    'targets.view',
    'tracking.view',
    'users.approve',
  ],
  'reportsTo': {'id': 'u0', 'name': 'Karim ASM'},
  'scope': {
    'zones': [
      {'id': 'z1', 'name': 'Dhaka'},
      {'id': 'z2', 'name': 'Chattogram'},
    ],
    'areas': [],
  },
  'distributors': [
    {
      'id': 'd1',
      'name': 'ABC Traders',
      'code': 'ABC',
      'zone': {'id': 'z1', 'name': 'Dhaka'},
    },
  ],
  'tracking': {
    'enabled': true,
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
  'sessionExpiresAt': '2026-12-17T05:00:00.000Z',
  'serverTime': '2026-12-10T05:00:00.000Z',
};

class _SignedIn extends SessionController {
  @override
  SessionState build() => SignedIn(Me.fromJson(_meJson));
}

class _ClockFine extends ClockSkewNotifier {
  @override
  Duration? build() => Duration.zero;
}

void main() {
  setUpAll(fmt.initFormats);

  test('parses the management dashboard', () {
    final d = ManagementDashboard.fromJson(_dash);
    expect(d.today.activeSOs, 58);
    expect(d.yesterday!.invoiceValue, '1502000.00');
    expect(d.pctSecondary, '74.05');
    expect(d.pctCollection, isNull);
    expect(d.previous!.to, '2026-11-10');
    expect(d.topSOs.first.invoiceCount, 61);
    expect(d.bottomSOs.single.secondaryPct, '12.00');
    expect(d.topProducts.single.category, 'Soap');
    expect(d.bottomProducts.single.category, isNull);
    expect(d.field.inactiveNow, 2);
    expect(d.pendingApprovals, 2);
  });

  test('up / down / level compares in whole paisa', () {
    expect(trendOf('100.01', '100.00'), Trend.up);
    expect(trendOf('99.99', '100.00'), Trend.down);
    expect(trendOf('100.10', '100.1'), Trend.level);
  });

  test('a month of bars: every day, missing days as zero', () {
    final days = daysOfMonth('2026-02', const [
      TrendDay('2026-02-03', '500.00', '0.00', '0.00'),
    ]);
    expect(days.length, 28);
    expect(days[2].secondary, '500.00');
    expect(days.first.date, '2026-02-01');
    expect(days.first.secondary, '0.00');
  });

  testWidgets('renders on a small phone without overflow', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final dash = ManagementDashboard.fromJson(_dash);
    final month = fmt.apiMonth(DateTime.now());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_SignedIn.new),
          clockSkewProvider.overrideWith(_ClockFine.new),
          managementDashboardProvider.overrideWith(
            (ref, q) async => Saved(dash),
          ),
          managementTrendProvider.overrideWith(
            (ref, q) async => Saved(
              daysOfMonth(month, [
                TrendDay('$month-02', '480000.00', '0.00', '0.00'),
              ]),
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: ManagementHomeScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Secondary sales ·'), findsOneWidget);
    expect(find.text('3 field alerts are open'), findsOneWidget);
    expect(find.text('2 users waiting for approval'), findsOneWidget);
    expect(find.text('All zones'), findsOneWidget);

    // Light status bar icons over the emerald hero; nothing painted over it.
    final strip = find.byKey(const Key('status-strip'));
    final style = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.ancestor(
        of: strip,
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      ),
    );
    expect(style.value.statusBarBrightness, Brightness.dark); // iOS
    expect(style.value.statusBarIconBrightness, Brightness.light); // Android
    expect(tester.widget<ColoredBox>(strip).color, Colors.transparent);

    // Scroll through everything so every section is laid out.
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Products'), findsOneWidget);
    // Scrolled: content is hidden behind the clock.
    expect(tester.widget<ColoredBox>(strip).color.a, 1);
    await tester.tap(find.text('Slow movers'));
    await tester.pumpAndSettle();
    expect(
      find.text('7 active products have no sales this month.'),
      findsOneWidget,
    );
  });
}
