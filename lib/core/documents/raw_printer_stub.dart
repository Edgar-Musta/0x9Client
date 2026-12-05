/// Raw TCP printing is unavailable on the web build.
Future<void> sendRawTcp({
  required String host,
  required int port,
  required List<int> bytes,
}) async {
  throw UnsupportedError(
    'Direct network printing is not available in this build. '
    'Use the system print dialog instead.',
  );
}
