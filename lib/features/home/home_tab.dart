import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The selected bottom tab's id (home, invoices, outlets…), so one tab can
/// send the user to another (Home's "See all" opens Invoices).
final homeTabProvider = NotifierProvider<HomeTabController, String>(
  HomeTabController.new,
);

class HomeTabController extends Notifier<String> {
  @override
  String build() => 'home';

  void select(String id) => state = id;
}
