/// Turns machine keys into readable labels without hardcoding domain nouns.
String humanizeToken(String key) {
  final parts = key.split('_').where((part) => part.isNotEmpty);
  if (parts.isEmpty) return key;
  return parts.map(_capitalize).join(' ');
}

String titleCase(String value) {
  if (value.isEmpty) return value;
  return value
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .map(_capitalize)
      .join(' ');
}

String _capitalize(String word) {
  if (word.isEmpty) return word;
  return '${word[0].toUpperCase()}${word.substring(1)}';
}
