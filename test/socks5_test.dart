import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netscope/core/network/socks5.dart';

/// A fake proxy that accepts the greeting and then answers with [reply].
Future<ServerSocket> fakeProxy(List<int> reply) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((client) {
    // The client resets the socket when it gives up; that is expected here.
    client.done.ignore();
    var step = 0;
    client.listen((_) {
      client.add(step++ == 0 ? const [5, 0] : reply);
    }, onError: (_) {});
  });
  return server;
}

void main() {
  test('refused target is reported', () async {
    final server = await fakeProxy(const [5, 5, 0, 1, 0, 0, 0, 0, 0, 0]);
    await expectLater(
      tlsViaSocks5('example.com', proxyPort: server.port),
      throwsA(isA<SocksException>()),
    );
    await server.close();
  });

  test('a proxy that accepts but never speaks TLS fails', () async {
    final server = await fakeProxy(const [5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    await expectLater(
      tlsViaSocks5(
        'example.com',
        proxyPort: server.port,
        timeout: const Duration(seconds: 2),
      ),
      throwsA(anything),
    );
    await server.close();
  });
}
