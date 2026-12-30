import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/account/ui/profile_screen.dart';
import '../features/account/ui/two_factor_settings_screen.dart';
import '../features/auth/session_controller.dart';
import '../features/auth/ui/change_password_screen.dart';
import '../features/auth/ui/login_screen.dart';
import '../features/auth/ui/splash_screen.dart';
import '../features/auth/ui/two_factor_code_screen.dart';
import '../features/auth/ui/two_factor_setup_screen.dart';
import '../features/home/home_shell.dart';
import '../features/invoices/ui/invoice_detail_screen.dart';
import '../features/invoices/ui/new_invoice_screen.dart';
import '../features/invoices/ui/outbox_screen.dart';
import '../features/outlets/ui/outlet_detail_screen.dart';
import '../features/ledger/data/ledger.dart' show LedgerKind;
import '../features/ledger/ui/ledger_screen.dart';
import '../features/leave/ui/leave_detail_screen.dart';
import '../features/leave/ui/leave_form_screen.dart';
import '../features/leave/ui/leave_screen.dart';
import '../features/payslips/ui/payslip_detail_screen.dart';
import '../features/payslips/ui/payslips_screen.dart';
import '../features/attendance/ui/attendance_screen.dart';
import '../features/attendance/ui/team_attendance_views.dart';
import '../features/field/ui/alert_detail_screen.dart';
import '../features/users/ui/approvals_screen.dart';
import '../features/users/ui/user_detail_screen.dart';
import '../features/users/ui/users_screen.dart';
import '../features/distributors/ui/distributor_detail_screen.dart';
import '../features/distributors/ui/distributors_screen.dart';
import '../features/products/ui/products_screen.dart';
import '../features/roles/ui/roles_screen.dart';
import '../features/settings/ui/settings_screen.dart';
import '../features/zones/ui/zones_screen.dart';
import '../features/reports/data/drill_down.dart' show Metric;
import '../features/reports/ui/drill_down_screen.dart';
import '../features/targets/ui/targets_screen.dart';
import '../features/notifications/ui/notifications_screen.dart';
import '../features/announcements/ui/announcements_screen.dart';
import '../features/announcements/ui/new_announcement_screen.dart';
import '../features/tracking/ui/tracking_setup_screen.dart';
import '../core/db/app_database.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const login = '/login';
  static const twoFactor = '/login/2fa';
  static const forcedPassword = '/setup/password';
  static const twoFactorSetup = '/setup/2fa';
  static const home = '/';
  static const changePassword = '/change-password';
  static const profile = '/profile';
  static const twoFactorSettings = '/two-factor';
  static const twoFactorTurnOn = '/two-factor/setup';
  static const newInvoice = '/invoices/new';
  static const outbox = '/sync';
  static const targets = '/targets';
  static String targetsFor(String month) =>
      Uri(path: targets, queryParameters: {'month': month}).toString();
  static const primarySales = '/primary-sales';
  static const collections = '/collections';
  static const payslips = '/payslips';
  static const leave = '/leave';

  /// The form, set to one type when [typeId] is given.
  static String newLeave([String? typeId]) => Uri(
    path: '/leave/new',
    queryParameters: typeId == null ? null : {'type': typeId},
  ).toString();
  static String leaveRequest(String id) => '/leave/$id';
  static String editLeave(String id) => '/leave/$id/edit';
  static const tracking = '/tracking';
  static const attendance = '/attendance';

  /// Own attendance on the month of [date] (`YYYY-MM-DD`).
  static String attendanceOn(String date) =>
      '/attendance?month=${date.substring(0, 7)}';

  /// One team member's attendance month (`attendance.view`).
  static String teamAttendance(String userId, String month) => Uri(
    path: '/attendance/team/$userId',
    queryParameters: {'month': month},
  ).toString();
  static const drill = '/drill';
  static const approvals = '/approvals';
  static const notifications = '/notifications';
  static const announcements = '/announcements';
  static const newAnnouncement = '/announcements/new';
  static String announcement(String id) => '/announcements/$id';

  /// The drill-down for [metric] over `from`–`to` (inclusive YYYY-MM-DD).
  static String drillDown(String metric, String from, String to) => Uri(
    path: drill,
    queryParameters: {'metric': metric, 'from': from, 'to': to},
  ).toString();
  static String payslip(String id) => '/payslips/$id';
  static String fieldAlert(String id) => '/field/alerts/$id';
  static String invoice(String id) => '/invoices/$id';
  static String editInvoice(String id) => '/invoices/$id/edit';
  static String outlet(String id) => '/outlets/$id';
  static const users = '/users';
  static String user(String id) => '/users/$id';
  static const distributors = '/distributors';
  static String distributor(String id) => '/distributors/$id';
  static const products = '/products';
  static const roles = '/roles';
  static String role(String id) => '/roles/$id';
  static const zones = '/zones';
  static String area(String id) => '/zones/areas/$id';
  static const settings = '/settings';
}

/// The sign-in gate (README "App structure"): where the session says the
/// user must be, or null to stay. Pure, so it's easy to test.
String? sessionRedirect(SessionState s, String location) {
  String? only(String path) => location == path ? null : path;
  return switch (s) {
    SessionRestoring() => only(Routes.splash),
    SignedOut() => only(Routes.login),
    AwaitingTwoFactor() => only(Routes.twoFactor),
    SignedIn(:final me) when me.mustChangePassword => only(
      Routes.forcedPassword,
    ),
    SignedIn(:final me) when me.needsTwoFactorSetup => only(
      Routes.twoFactorSetup,
    ),
    SignedIn() =>
      const {
            Routes.splash,
            Routes.login,
            Routes.twoFactor,
            Routes.forcedPassword,
            Routes.twoFactorSetup,
          }.contains(location)
          ? Routes.home
          : null,
  };
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<SessionState>(ref.read(sessionProvider));
  ref.listen(sessionProvider, (_, next) => refresh.value = next);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (_, state) =>
        sessionRedirect(ref.read(sessionProvider), state.matchedLocation),
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: Routes.twoFactor,
        builder: (_, _) => const TwoFactorCodeScreen(),
      ),
      GoRoute(
        path: Routes.forcedPassword,
        builder: (_, _) => const ChangePasswordScreen(forced: true),
      ),
      GoRoute(
        path: Routes.twoFactorSetup,
        builder: (_, _) => const TwoFactorSetupScreen(),
      ),
      GoRoute(path: Routes.home, builder: (_, _) => const HomeShell()),
      GoRoute(
        path: Routes.changePassword,
        builder: (_, _) => const ChangePasswordScreen(),
      ),
      GoRoute(path: Routes.profile, builder: (_, _) => const ProfileScreen()),
      GoRoute(
        path: Routes.twoFactorSettings,
        builder: (_, _) => const TwoFactorSettingsScreen(),
      ),
      GoRoute(
        path: Routes.twoFactorTurnOn,
        builder: (_, _) => const TwoFactorSetupScreen(fromSettings: true),
      ),
      GoRoute(
        path: Routes.newInvoice,
        // `extra`: an OutletRow to start with (from an outlet's detail).
        builder: (_, state) =>
            NewInvoiceScreen(initialOutlet: state.extra as OutletRow?),
      ),
      // A failed invoice, fixed and sent again.
      GoRoute(
        path: '/invoices/:id/edit',
        builder: (_, state) =>
            NewInvoiceScreen(editId: state.pathParameters['id']!),
      ),
      // After /invoices/new, so "new" isn't taken for an id.
      GoRoute(
        path: '/invoices/:id',
        builder: (_, state) =>
            InvoiceDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/outlets/:id',
        builder: (_, state) =>
            OutletDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(path: Routes.outbox, builder: (_, _) => const OutboxScreen()),
      GoRoute(
        path: Routes.targets,
        builder: (_, s) => TargetsScreen(month: s.uri.queryParameters['month']),
      ),
      GoRoute(
        path: Routes.primarySales,
        builder: (_, _) => const LedgerScreen(kind: LedgerKind.primary),
      ),
      GoRoute(
        path: Routes.collections,
        builder: (_, _) => const LedgerScreen(kind: LedgerKind.collection),
      ),
      GoRoute(path: Routes.payslips, builder: (_, _) => const PayslipsScreen()),
      GoRoute(path: Routes.leave, builder: (_, _) => const LeaveScreen()),
      // Before :id, so "new" isn't read as an id.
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
      GoRoute(
        path: Routes.tracking,
        builder: (_, _) => const TrackingSetupScreen(),
      ),
      GoRoute(
        path: Routes.attendance,
        builder: (_, s) => Scaffold(
          body: AttendanceScreen(
            pushed: true,
            month: s.uri.queryParameters['month'],
          ),
        ),
      ),
      GoRoute(
        path: '/attendance/team/:userId',
        builder: (_, s) => TeamMemberScreen(
          userId: s.pathParameters['userId']!,
          month: s.uri.queryParameters['month'],
        ),
      ),
      GoRoute(
        path: '/field/alerts/:id',
        builder: (_, s) => AlertDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.approvals,
        builder: (_, _) => const ApprovalsScreen(),
      ),
      GoRoute(path: Routes.users, builder: (_, _) => const UsersScreen()),
      GoRoute(
        path: '/users/:id',
        builder: (_, s) => UserDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.distributors,
        builder: (_, _) => const DistributorsScreen(),
      ),
      GoRoute(
        path: '/distributors/:id',
        builder: (_, s) => DistributorDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(path: Routes.products, builder: (_, _) => const ProductsScreen()),
      GoRoute(path: Routes.roles, builder: (_, _) => const RolesScreen()),
      GoRoute(
        path: '/roles/:id',
        builder: (_, s) => RoleDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(path: Routes.zones, builder: (_, _) => const ZonesScreen()),
      GoRoute(
        path: '/zones/areas/:id',
        builder: (_, s) => AreaDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: Routes.notifications,
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(
        path: Routes.announcements,
        builder: (_, _) => const AnnouncementsScreen(),
      ),
      // Before :id, so "new" isn't read as an id.
      GoRoute(
        path: Routes.newAnnouncement,
        builder: (_, _) => const NewAnnouncementScreen(),
      ),
      GoRoute(
        path: '/announcements/:id',
        builder: (_, s) =>
            AnnouncementDetailScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.drill,
        builder: (_, s) {
          final q = s.uri.queryParameters;
          final from = q['from'], to = q['to'];
          return DrillDownScreen(
            metric: Metric.parse(q['metric']),
            period: from != null && to != null ? (from: from, to: to) : null,
          );
        },
      ),
      GoRoute(
        path: '/payslips/:id',
        builder: (_, s) => PayslipDetailScreen(id: s.pathParameters['id']!),
      ),
    ],
  );
});
