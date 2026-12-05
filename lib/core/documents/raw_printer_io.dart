import 'dart:io';

/// Sends ESC/POS bytes straight to a network printer on port 9100.
Future<void> sendRawTcp({
  required String host,
  required int port,
  required List<int> bytes,
}) async {
  final socket = await Socket.connect(
    host,
    port,
    timeout: const Duration(seconds: 6),
  );
  try {
    socket.add(bytes);
    await socket.flush();
    await socket.close();
    await socket.done.timeout(const Duration(seconds: 4));
  } finally {
    socket.destroy();
  }
}
