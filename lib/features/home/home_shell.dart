import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/providers.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/widgets/floating_nav_bar.dart';
import '../auth/models/me.dart';
import '../auth/session_controller.dart';
import '../dashboard/data/management_dashboard.dart';
import '../dashboard/ui/management_home_screen.dart';
import '../reports/ui/drill_down_screen.dart';
import '../field/ui/field_activity_screen.dart';
import '../attendance/data/attendance_repository.dart';
import '../attendance/ui/attendance_actions.dart';
import '../attendance/ui/attendance_screen.dart';
import '../invoices/ui/invoices_screen.dart';
import '../leave/data/leave.dart' show refreshLeave;
import '../outlets/ui/outlets_screen.dart';
import 'home_tab.dart';
import 'in_house_home_screen.dart';
import 'more_screen.dart';
import 'so_dashboard.dart';
import '../field/data/own_alerts.dart';
import 'so_home_screen.dart';

/// A bottom tab, shown only when the user has its permission.
class _Tab {
  const _Tab(this.id, this.label, this.icon, this.builder, {this.permission});
  final String id;
  final String label;
  final IconData icon;
  final String? permission; // null = everyone
  final WidgetBuilder builder;

  bool allowed(Me me) => permission == null || me.can(permission!);
}

/// Bottom tabs built from permissions (design guide §7): the first four that
/// apply, plus More. Never decided by role name.
List<_Tab> _tabsFor(Me me) {
  final home = _Tab(
    'home',
    'Home',
    AppIcons.home,
    (_) => me.can('dashboard.management')
        ? const ManagementHomeScreen()
        : me.can('dashboard.so')
        ? const SoHomeScreen()
        : const InHouseHomeScreen(),
  );
  final invoices = _Tab(
    'invoices',
    'Invoices',
    AppIcons.invoices,
    (_) => const InvoicesScreen(),
    permission: 'invoices.view',
  );
  final outlets = _Tab(
    'outlets',
    'Outlets',
    AppIcons.outlets,
    (_) => const OutletsScreen(),
    permission: 'outlets.view',
  );
  final reports = _Tab(
    'reports',
    'Reports',
    AppIcons.reports,
    (_) => const DrillDownScreen(embedded: true),
    permission: 'reports.view',
  );
  final field = _Tab(
    'field',
    'Field',
    AppIcons.field,
    (_) => const FieldActivityScreen(),
    permission: 'tracking.view',
  );
  final attendance = _Tab(
    'attendance',
    'Attendance',
    AppIcons.attendance,
    (_) => const AttendanceScreen(),
  );

  // Managers see monitoring first; field staff see their daily work first.
  final order = me.can('dashboard.management')
      ? [reports, field, invoices, outlets, attendance]
      : [invoices, outlets, reports, field, attendance];

  return [
    home,
    ...order.where((t) => t.allowed(me)).take(3),
    _Tab('more', 'More', AppIcons.more, (_) => const MoreScreen()),
  ];
}

/// The ids of the bottom tabs [me] gets (More lists what isn't a tab).
Set<String> tabIdsFor(Me me) => {for (final t in _tabsFor(me)) t.id};

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _engine = ref.read(syncEngineProvider);
    _startSync();
  }

  late final SyncEngine _engine;

  void _startSync() {
    final session = ref.read(sessionProvider);
    if (session is SignedIn) {
      _engine.start(session.me.id, stockOf: _stockOf(session.me));
    }
  }

  /// Whose stock the order screen needs (docs/api/stock.md).
  static List<String> _stockOf(Me me) =>
      me.can('stock.view') ? [for (final d in me.distributors) d.id] : const [];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _engine.stop();
    super.dispose();
  }

  /// Re-load the profile and permissions on every foreground (README rule 6).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(deviceHeadersProvider).refreshTimeZone();
      // The background job may have sent rows through its own database
      // connection, which this one's live queries don't see: re-read them.
      ref.read(databaseProvider).refreshLiveQueries();
      ref.read(sessionProvider.notifier).reloadMe().catchError((_) {});
      // A day left open shows its missed check-out popup only once the
      // server closes it at night: an app left open since then asks again.
      ref.invalidate(blockingDayProvider);
      // Checked out elsewhere (a manager, another phone): Home shows it and
      // field tracking stops (AlarmLayer listens to today's state).
      refreshAttendance(ref);
      // Field alerts open and close while the app is away (pushes to a
      // closed app reach only the system): Home's counts are re-read.
      ref.invalidate(soDashboardProvider);
      ref.invalidate(myOpenAlertsProvider);
      ref.invalidate(managementDashboardProvider);
      // A leave request left open may have been decided meanwhile.
      refreshLeave(ref);
      _startSync();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (_, s) {
      if (s is SignedIn) _engine.setStockOf(_stockOf(s.me));
    });
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final tabs = _tabsFor(session.me);
    final current = ref.watch(homeTabProvider);
    var index = tabs.indexWhere((t) => t.id == current);
    if (index < 0) index = 0; // the tab's permission was removed

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: index,
        children: [for (final t in tabs) Builder(builder: t.builder)],
      ),
      bottomNavigationBar: FloatingNavBar(
        selectedIndex: index,
        onSelected: (i) =>
            ref.read(homeTabProvider.notifier).select(tabs[i].id),
        items: [
          for (final t in tabs) FloatingNavItem(icon: t.icon, label: t.label),
        ],
      ),
    );
  }
}
