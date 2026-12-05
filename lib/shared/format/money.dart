import 'package:intl/intl.dart';

/// UGX is stored as whole shillings everywhere. These helpers are the only
/// place the app turns those integers into text, so a currency change never
/// requires touching a business rule.
final NumberFormat _ugxFormat = NumberFormat.decimalPattern('en_UG');
final NumberFormat _quantityFormat = NumberFormat('#,##0.####', 'en_UG');
final NumberFormat _pointsFormat = NumberFormat('#,##0.##', 'en_UG');

String formatUgx(num amount) {
  return 'UGX ${_ugxFormat.format(amount.round())}';
}

String formatUgxPlain(num amount) {
  return _ugxFormat.format(amount.round());
}

String formatQuantity(num quantity) {
  return _quantityFormat.format(quantity);
}

String formatPoints(num points) {
  return _pointsFormat.format(points);
}

/// Accepts `12,000`, `12 000`, `UGX 12000` and decimal shillings, returning
/// whole shillings. Returns null for text that is not a number.
int? parseMoney(String raw) {
  final cleaned = raw
      .toUpperCase()
      .replaceAll('UGX', '')
      .replaceAll(',', '')
      .replaceAll(' ', '')
      .trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  if (value == null) return null;
  return value.round();
}

double? parseQuantity(String raw) {
  final cleaned = raw.replaceAll(',', '').replaceAll(' ', '').trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  if (value == null || value <= 0) return null;
  return value;
}
