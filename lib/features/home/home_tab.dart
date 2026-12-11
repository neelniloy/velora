import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';

/// The selected bottom tab's id (home, invoices, outlets…), so one tab can
/// send the user to another (Home's "See all" opens Invoices).
final homeTabProvider = NotifierProvider<HomeTabController, String>(
  HomeTabController.new,
);

class HomeTabController extends Notifier<String> {
  @override
  String build() {
    // A new sign-in starts on Home, not on the tab the last user left open.
    ref.watch(sessionProvider.select((s) => s is SignedIn ? s.me.id : null));
    return 'home';
  }

  void select(String id) => state = id;
}
