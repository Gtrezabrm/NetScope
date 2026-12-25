import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netscope/core/network/proxy_scan.dart';

void main() {
  test(
    'finds a SOCKS5 proxy with UDP and builds a handshake command',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((client) {
        client.done.ignore();
        var step = 0;
        client.listen((_) {
          client.add(
            step++ == 0 ? const [5, 0] : const [5, 0, 0, 1, 0, 0, 0, 0, 0, 0],
          );
        }, onError: (_) {});
      });
      final found = await scanLocalProxies(from: server.port, to: server.port);
      expect(found.single.kind, ProxyKind.socksUdp);
      expect(found.single.aetherCommand, contains('--handshake-via'));
      await server.close();
    },
  );
}
