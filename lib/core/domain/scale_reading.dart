/// Parses the ASCII line a weighing scale sends over USB HID or serial.
///
/// Scales disagree about framing, so the parser strips the common stability
/// prefixes (`ST,GS,`, `US,`, `S S`, STX) and reads the first signed decimal.
/// Grams, pounds and ounces are normalised into kilograms; a bare reading keeps
/// whatever unit the scale stated.
class ScaleReading {
  const ScaleReading({required this.value, required this.unit});

  final double value;

  /// Lower-case unit reported by the scale (`kg`, `g`, `lb`, `oz`) or an empty
  /// string when the frame carried no unit.
  final String unit;

  static final RegExp _frame = RegExp(
    r'([+-]?\s*\d+(?:[.,]\d+)?)\s*(kg|g|lb|lbs|oz)?',
    caseSensitive: false,
  );

  static ScaleReading? parse(String raw) {
    var source = raw
        .replaceAll('\u0002', ' ')
        .replaceAll('\u0003', ' ')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .trim();
    if (source.isEmpty) return null;
    source = source.replaceFirst(
      RegExp(r'^(ST|US|SS|S\s*S)\s*,?\s*(GS|NT|G)?\s*,?\s*', caseSensitive: false),
      '',
    );
    final match = _frame.firstMatch(source);
    if (match == null) return null;
    final number = double.tryParse(
      match.group(1)!.replaceAll(' ', '').replaceAll(',', '.'),
    );
    if (number == null) return null;
    final unit = (match.group(2) ?? '').toLowerCase();
    return ScaleReading(value: number, unit: unit == 'lbs' ? 'lb' : unit);
  }

  /// Converts the reading into the product's base unit when both are mass
  /// units. Unknown pairs return the raw value so the operator confirms it.
  double valueIn(String targetUnit) {
    final target = targetUnit.trim().toLowerCase();
    final grams = switch (unit) {
      'kg' => value * 1000,
      'g' => value,
      'lb' => value * 453.59237,
      'oz' => value * 28.349523125,
      _ => null,
    };
    if (grams == null) return value;
    return switch (target) {
      'kg' => grams / 1000,
      'g' => grams,
      'lb' => grams / 453.59237,
      'oz' => grams / 28.349523125,
      _ => value,
    };
  }
}
