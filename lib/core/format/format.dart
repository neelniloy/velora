// Display formats from docs/design-guide.md §9 (D-033). They must match the
// web's `format.ts` exactly. Everything is shown in Asia/Dhaka, whatever the
// phone's time zone. Money arrives from the API as strings and is formatted
// as a string: it is never turned into a float.
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const dash = '—';
const taka = '৳';

late final tz.Location _dhaka;
bool _tzReady = false;

/// Call once at startup (and in tests) before formatting dates.
void initFormats() {
  if (_tzReady) return;
  tzdata.initializeTimeZones();
  _dhaka = tz.getLocation('Asia/Dhaka');
  _tzReady = true;
}

/// A UTC instant as wall-clock time in Asia/Dhaka.
tz.TZDateTime toDhaka(DateTime instant) => tz.TZDateTime.from(instant, _dhaka);

/// Now in Asia/Dhaka.
tz.TZDateTime dhakaNow() => tz.TZDateTime.now(_dhaka);

// ---------------------------------------------------------------- numbers

/// A decimal string split into sign, integer digits and exactly [decimals]
/// fraction digits, rounded half up (Q-013). Returns null if not a number.
({bool negative, String whole, String fraction})? _parseDecimal(
  String raw,
  int decimals,
) {
  final m = RegExp(r'^\s*([+-]?)(\d*)(?:\.(\d*))?\s*$').firstMatch(raw);
  if (m == null || ((m[2] ?? '').isEmpty && (m[3] ?? '').isEmpty)) return null;
  final negative = m[1] == '-';
  var whole = (m[2] ?? '').isEmpty ? '0' : m[2]!;
  var frac = m[3] ?? '';

  if (frac.length > decimals) {
    final roundUp = frac.codeUnitAt(decimals) >= 0x35; // '5'
    frac = frac.substring(0, decimals);
    if (roundUp) {
      final scale = BigInt.from(10).pow(decimals);
      final scaled = BigInt.parse(whole + frac) + BigInt.one;
      whole = (scaled ~/ scale).toString();
      frac = decimals == 0
          ? ''
          : (scaled % scale).toString().padLeft(decimals, '0');
    }
  } else {
    frac = frac.padRight(decimals, '0');
  }
  whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final isZero = RegExp(r'^0*$').hasMatch(whole + frac);
  return (negative: negative && !isZero, whole: whole, fraction: frac);
}

/// Lakh/crore grouping of a digit string: 125000 → 1,25,000.
String groupLakh(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

String _str(Object? v) => v is num ? v.toString() : (v as String? ?? '');

/// `৳ 1,25,000.00`. Accepts the API's money strings (or an int for counts
/// of whole taka). Empty or invalid → `—`.
String money(Object? value) {
  final d = _parseDecimal(_str(value), 2);
  if (d == null) return dash;
  return '${d.negative ? '-' : ''}$taka ${groupLakh(d.whole)}.${d.fraction}';
}

/// Money split for big figures, so the paisa can be drawn lighter:
/// (`৳ 1,842`, `.56`). Null for empty values.
({String main, String cents})? moneyParts(Object? value) {
  final d = _parseDecimal(_str(value), 2);
  if (d == null) return null;
  return (
    main: '${d.negative ? '-' : ''}$taka ${groupLakh(d.whole)}',
    cents: '.${d.fraction}',
  );
}

/// Compact money for charts and tight KPIs: `৳ 25K`, `৳ 2.5L`, `৳ 1.2Cr`.
/// Display only (an approximation by design), never fed back into maths.
String moneyCompact(Object? value) {
  final d = _parseDecimal(_str(value), 2);
  if (d == null) return dash;
  final n = double.parse('${d.whole}.${d.fraction}');
  String one(double x) {
    final s = x.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  final String body;
  if (n >= 1e7) {
    body = '${one(n / 1e7)}Cr';
  } else if (n >= 1e5) {
    body = '${one(n / 1e5)}L';
  } else if (n >= 1e3) {
    body = '${one(n / 1e3)}K';
  } else {
    body = one(n);
  }
  return '${d.negative ? '-' : ''}$taka $body';
}

/// `1,25,000`. Whole numbers (counts, quantities).
String number(Object? value) {
  final d = _parseDecimal(_str(value), 0);
  if (d == null) return dash;
  return '${d.negative ? '-' : ''}${groupLakh(d.whole)}';
}

/// `74.10%`.
String percent(Object? value) {
  final d = _parseDecimal(_str(value), 2);
  if (d == null) return dash;
  return '${d.negative ? '-' : ''}${groupLakh(d.whole)}.${d.fraction}%';
}

// ---------------------------------------------------------------- dates

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String _pad2(int n) => n.toString().padLeft(2, '0');

DateTime? _instant(Object? v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is String && v.isNotEmpty) return DateTime.tryParse(v);
  return null;
}

/// A business date (`YYYY-MM-DD`, no time zone) or an instant shown in Dhaka.
({int y, int m, int d})? _ymd(Object? v) {
  if (v is String) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
    if (m != null) {
      return (y: int.parse(m[1]!), m: int.parse(m[2]!), d: int.parse(m[3]!));
    }
  }
  final i = _instant(v);
  if (i == null) return null;
  final t = toDhaka(i);
  return (y: t.year, m: t.month, d: t.day);
}

/// `10/12/2026`.
String date(Object? value) {
  final d = _ymd(value);
  if (d == null) return dash;
  return '${_pad2(d.d)}/${_pad2(d.m)}/${d.y}';
}

/// `9:02 am`.
String time(Object? value) {
  final i = _instant(value);
  if (i == null) return dash;
  final t = toDhaka(i);
  final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h12:${_pad2(t.minute)} ${t.hour < 12 ? 'am' : 'pm'}';
}

/// A wall-clock time the server sends as `HH:mm` (Asia/Dhaka, no date):
/// `9:00 am`, `6:30 pm`. Anything else as given.
String clock(String? hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm ?? '');
  if (m == null) return (hhmm == null || hhmm.isEmpty) ? dash : hhmm;
  final h = int.parse(m[1]!);
  if (h > 23) return hhmm!;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${m[2]} ${h < 12 ? 'am' : 'pm'}';
}

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// ISO weekdays (1 = Monday … 7 = Sunday) as short names in the order
/// given: `Sat, Sun, Mon`.
String weekdays(List<int> days) {
  final names = [
    for (final d in days)
      if (d >= 1 && d <= 7) _weekdayNames[d - 1],
  ];
  return names.isEmpty ? dash : names.join(', ');
}

/// `10/12/2026, 11:12 am`.
String dateTime(Object? value) {
  if (_instant(value) == null) return dash;
  return '${date(value)}, ${time(value)}';
}

/// `December 2026`, from a month key `YYYY-MM` or any date.
String month(Object? value) {
  if (value is String) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(value);
    if (m != null) return '${_months[int.parse(m[2]!) - 1]} ${m[1]}';
  }
  final d = _ymd(value);
  if (d == null) return dash;
  return '${_months[d.m - 1]} ${d.y}';
}

/// `20 Aug`, or `20 Aug, 2026` with [withYear].
String shortDate(Object? value, {bool withYear = false}) {
  final d = _ymd(value);
  if (d == null) return dash;
  final s = '${d.d} ${_months[d.m - 1].substring(0, 3)}';
  return withYear ? '$s, ${d.y}' : s;
}

/// `8h 58m`, `46m`.
String duration(Duration? value) {
  if (value == null) return dash;
  final mins = value.inMinutes.abs();
  final h = mins ~/ 60, m = mins % 60;
  return h == 0 ? '${m}m' : '${h}h ${m}m';
}

/// `just now`, `5m ago`, `2h ago`, then the date.
String relative(Object? value, {DateTime? now}) {
  final i = _instant(value);
  if (i == null) return dash;
  final diff = (now ?? DateTime.now()).difference(i);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return date(i);
}

/// A business date for the API: `YYYY-MM-DD` in Asia/Dhaka.
String apiDate(DateTime instant) {
  final t = toDhaka(instant);
  return '${t.year}-${_pad2(t.month)}-${_pad2(t.day)}';
}

/// A month key for the API: `YYYY-MM` in Asia/Dhaka.
String apiMonth(DateTime instant) {
  final t = toDhaka(instant);
  return '${t.year}-${_pad2(t.month)}';
}

/// An instant for the API: UTC ISO 8601 with milliseconds
/// (`2026-12-12T04:03:22.134Z`), as JavaScript writes it. Dart's own
/// `toIso8601String` adds microseconds, which a strict server may refuse.
String apiInstant(DateTime instant) {
  final u = instant.toUtc();
  final ms = u.millisecond.toString().padLeft(3, '0');
  return '${u.year.toString().padLeft(4, '0')}-${_pad2(u.month)}-${_pad2(u.day)}'
      'T${_pad2(u.hour)}:${_pad2(u.minute)}:${_pad2(u.second)}.${ms}Z';
}
