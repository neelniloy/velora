import 'package:flutter/services.dart';

/// Bangladesh mobile numbers, as the API stores them: `01[3-9]` + 8 digits
/// (docs/api/users-roles.md). Used for logins and outlet phones.
final bdMobilePattern = RegExp(r'^01[3-9]\d{8}$');

bool isBdMobile(String s) => bdMobilePattern.hasMatch(s);

/// The field error for [s], or null when it's a valid mobile number.
/// Empty counts as valid here: each form decides if the field is required.
String? bdMobileError(String s) {
  if (s.isEmpty || isBdMobile(s)) return null;
  if (!s.startsWith('01')) return 'A mobile number starts with 01.';
  if (s.length < 11) return 'Enter all 11 digits, like 01711000000.';
  return 'Enter an 11-digit mobile number, like 01711000000.';
}

/// Keeps a phone field to the 11 digits the API expects. Digits only, at
/// most 11; a pasted or autofilled `+880 1711-000000` becomes `01711000000`.
class BdMobileFormatter extends TextInputFormatter {
  const BdMobileFormatter();

  static String normalize(String text) {
    var d = text.replaceAll(RegExp(r'\D'), '');
    // Country code: 8801… → 01…
    if (d.length > 11 && d.startsWith('8801')) d = d.substring(2);
    return d.length > 11 ? d.substring(0, 11) : d;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = normalize(newValue.text);
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
