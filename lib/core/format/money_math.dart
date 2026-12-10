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
