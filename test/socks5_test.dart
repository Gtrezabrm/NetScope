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
  test('DNS query through the proxy is parsed', () async {
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    proxy.listen((client) {
      client.done.ignore();
      var step = 0;
      client.listen((data) {
        if (step == 0) {
          client.add(const [5, 0]);
        } else if (step == 1) {
          client.add(const [5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
        } else {
          // Echo the query id with a one-answer response header.
          client.add([
            0,
            12,
            data[2],
            data[3],
            0x81,
            0x80,
            0,
            1,
            0,
            1,
            0,
            0,
            0,
            0,
          ]);
        }
        step++;
      }, onError: (_) {});
    });
    expect(
      await dnsViaSocks5('1.1.1.1', proxyPort: proxy.port),
      greaterThanOrEqualTo(0),
    );
    await proxy.close();
  });

  test('TLS handshake completes through the proxy', () async {
    final dir = await Directory.systemTemp.createTemp('socks');
    final made = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-days',
      '1',
      '-subj',
      '/CN=example.com',
      '-keyout',
      '${dir.path}/key.pem',
      '-out',
      '${dir.path}/cert.pem',
    ]);
    expect(made.exitCode, 0);
    final context = SecurityContext()
      ..useCertificateChain('${dir.path}/cert.pem')
      ..usePrivateKey('${dir.path}/key.pem');
    final tls = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    tls.listen((c) => c.done.ignore(), onError: (_) {});

    // Minimal relay: greeting, CONNECT reply, then pipe bytes to the server.
    final proxy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    proxy.listen((client) {
      client.done.ignore();
      Socket? upstream;
      var step = 0;
      client.listen(
        (data) async {
          if (step == 0) {
            step = 1;
            client.add(const [5, 0]);
          } else if (step == 1) {
            step = 2;
            upstream = await Socket.connect(
              InternetAddress.loopbackIPv4,
              tls.port,
            );
            upstream!.done.ignore();
            upstream!.listen(client.add, onError: (_) {});
            client.add(const [5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
          } else {
            upstream!.add(data);
          }
        },
        onError: (_) {},
        onDone: () => upstream?.destroy(),
      );
    });

    final ms = await tlsViaSocks5(
      'example.com',
      proxyPort: proxy.port,
      onBadCertificate: (_) => true,
    );
    expect(ms, greaterThanOrEqualTo(0));
    await proxy.close();
    await tls.close();
    await dir.delete(recursive: true);
  });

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
