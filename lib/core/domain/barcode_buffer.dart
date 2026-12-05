/// Accumulates keystrokes from a USB HID barcode scanner (keyboard wedge).
///
/// A scanner types far faster than a human and normally ends with Enter. The
/// buffer discards a partial code when the gap between keys is too large, so
/// ordinary typing can never be mistaken for a scan.
class BarcodeBuffer {
  BarcodeBuffer({
    this.maxGap = const Duration(milliseconds: 120),
    this.minLength = 3,
  });

  final Duration maxGap;
  final int minLength;

  final StringBuffer _buffer = StringBuffer();
  DateTime? _last;

  /// Adds one printable character or `\n` for Enter. Returns a completed code,
  /// or null while the code is still arriving.
  String? add(String character, {DateTime? at}) {
    final now = at ?? DateTime.now();
    if (_last != null && now.difference(_last!) > maxGap) {
      _buffer.clear();
    }
    _last = now;

    if (character == '\n' || character == '\r') {
      final value = _buffer.toString().trim();
      _buffer.clear();
      _last = null;
      return value.length >= minLength ? value : null;
    }
    if (character.length == 1 && character.codeUnitAt(0) >= 32) {
      _buffer.write(character);
    }
    return null;
  }

  void clear() {
    _buffer.clear();
    _last = null;
  }
}
