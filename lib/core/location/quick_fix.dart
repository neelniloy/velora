import 'package:geolocator/geolocator.dart';

/// One GPS fix for a record (invoice, outlet), in the API's field names.
class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.isMocked,
  });

  final double lat;
  final double lng;
  final int accuracyM;
  final bool isMocked;

  Map<String, Object> toInvoiceJson() => {
    'lat': lat,
    'lng': lng,
    'accuracyM': accuracyM,
    'isMocked': isMocked,
  };

  static GpsFix _from(Position p) => GpsFix(
    lat: p.latitude,
    lng: p.longitude,
    accuracyM: p.accuracy.round(),
    isMocked: p.isMocked,
  );
}

/// Why no fix could be taken, for the Add Outlet screen.
enum FixProblem { serviceOff, denied, deniedForever, timeout }

class FixResult {
  const FixResult.ok(GpsFix this.fix) : problem = null;
  const FixResult.failed(FixProblem this.problem) : fix = null;
  final GpsFix? fix;
  final FixProblem? problem;
}

/// Best-effort fix **without asking anything** (invoice save, BR-4.10): uses
/// the permission only if it was already granted; otherwise null.
Future<GpsFix?> silentFix({
  Duration timeLimit = const Duration(seconds: 10),
}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    final perm = await Geolocator.checkPermission();
    if (perm != LocationPermission.always &&
        perm != LocationPermission.whileInUse) {
      return null;
    }
    return GpsFix._from(await _current(timeLimit));
  } catch (_) {
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : GpsFix._from(last);
    } catch (_) {
      return null;
    }
  }
}

/// A fix the user asked for (Add Outlet, check-in): may show the system
/// permission prompt, and reports why it failed so the screen can say so.
/// [beforeAsking] runs just before that prompt (Play's location notice);
/// false means don't ask now.
Future<FixResult> requestFix({
  Duration timeLimit = const Duration(seconds: 15),
  Future<bool> Function()? beforeAsking,
}) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return const FixResult.failed(FixProblem.serviceOff);
  }
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) {
    if (beforeAsking != null && !await beforeAsking()) {
      return const FixResult.failed(FixProblem.denied);
    }
    perm = await Geolocator.requestPermission();
  }
  if (perm == LocationPermission.deniedForever) {
    return const FixResult.failed(FixProblem.deniedForever);
  }
  if (perm != LocationPermission.always &&
      perm != LocationPermission.whileInUse) {
    return const FixResult.failed(FixProblem.denied);
  }
  try {
    return FixResult.ok(GpsFix._from(await _current(timeLimit)));
  } catch (_) {
    return const FixResult.failed(FixProblem.timeout);
  }
}

Future<Position> _current(Duration timeLimit) => Geolocator.getCurrentPosition(
  locationSettings: LocationSettings(
    accuracy: LocationAccuracy.high,
    timeLimit: timeLimit,
  ),
);
