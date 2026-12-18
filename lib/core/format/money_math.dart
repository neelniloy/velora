/// Whole-paisa arithmetic for on-phone **estimates** (an order's running
/// total before the server prices it). Never floats (BR-3.3). The server's
/// figures always replace these once an invoice syncs.
library;

/// `"750.00"` → 75000. Expects the API's money strings (≤ 2 decimals).
int toPaisa(String value) {
  var s = value.trim();
  final negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  final parts = s.split('.');
  final whole = int.parse(parts[0].isEmpty ? '0' : parts[0]);
  final frac = parts.length > 1 ? '${parts[1]}00'.substring(0, 2) : '00';
  final p = whole * 100 + int.parse(frac);
  return negative ? -p : p;
}

/// 75000 → `"750.00"`, the API's money string shape (for `fmt.money`).
String fromPaisa(int paisa) {
  final negative = paisa < 0;
  final p = paisa.abs();
  final s = '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';
  return negative ? '-$s' : s;
}

/// A typed amount in the API's form (`"500000.00"`), or null when
/// it isn't one: digits with at most 2 decimals, nothing else. Empty is
/// null too. Pure string work: money is never a float here.
String? normalizeAmount(String input) {
  final m = RegExp(r'^(\d*)(?:\.(\d{0,2}))?$').firstMatch(input.trim());
  if (m == null) return null;
  var whole = m.group(1)!;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  if (whole.isEmpty && (m.group(2) ?? '').isEmpty) return null;
  whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (whole.isEmpty) whole = '0';
  return '$whole.$frac';
}

/// A server amount as the field shows it: `500000.00` → `500000`,
/// `1250.50` → `1250.50`.
String amountForField(String apiAmount) {
  final n = normalizeAmount(apiAmount);
  if (n == null) return '';
  return n.endsWith('.00') ? n.substring(0, n.length - 3) : n;
}

/// A percentage 0 to 100 with up to 2 decimals, as the API takes it
/// (`"7.50"`); null when it isn't one.
String? normalizePct(String input) {
  final n = normalizeAmount(input);
  if (n == null) return null;
  final whole = int.parse(n.split('.').first);
  if (whole > 100 || (whole == 100 && n != '100.00')) return null;
  return n;
}
