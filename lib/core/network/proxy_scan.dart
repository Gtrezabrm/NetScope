import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

enum ProxyKind { socksUdp, socksTcp, http }

class LocalProxy {
  final int port;
  final ProxyKind kind;
  const LocalProxy(this.port, this.kind);

  /// The Aether command line for PattNG that uses this proxy.
  String get aetherCommand => switch (kind) {
    // Only the handshake goes through the proxy; needs UDP.
    ProxyKind.socksUdp =>
      'aether --masque --h3 --handshake-via socks5://127.0.0.1:$port',
    // No UDP: everything stays behind the proxy, over HTTP/2.
    ProxyKind.socksTcp =>
      'aether --masque --h2 --upstream socks5://127.0.0.1:$port',
    ProxyKind.http => 'aether --masque --h2 --upstream http://127.0.0.1:$port',
  };
}

/// Finds SOCKS5 and HTTP CONNECT proxies listening on this device.
Future<List<LocalProxy>> scanLocalProxies({
  int from = 1024,
  int to = 65535,
  void Function(double progress)? onProgress,
}) async {
  const batch = 256;
  final found = <LocalProxy>[];
  for (var start = from; start <= to; start += batch) {
    final end = start + batch - 1 > to ? to : start + batch - 1;
    final open = await Future.wait([
      for (var port = start; port <= end; port++) _isOpen(port),
    ]);
    for (var i = 0; i < open.length; i++) {
      if (!open[i]) continue;
      final kind = await identifyProxy(start + i);
      if (kind != null) found.add(LocalProxy(start + i, kind));
    }
    onProgress?.call((end - from + 1) / (to - from + 1));
  }
  return found;
}

Future<bool> _isOpen(int port) async {
  try {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(milliseconds: 400),
    );
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

Future<ProxyKind?> identifyProxy(int port) async {
  // SOCKS5: greeting, then ask for a UDP relay.
  final socks = await _talk(port, (send, read) async {
    send(const [5, 1, 0]);
    final method = await read(2);
    if (method[0] != 5 || method[1] != 0) return null;
    send(const [5, 3, 0, 1, 0, 0, 0, 0, 0, 0]);
    try {
      final reply = await read(2);
      return reply[1] == 0 ? ProxyKind.socksUdp : ProxyKind.socksTcp;
    } catch (_) {
      return ProxyKind.socksTcp;
    }
  });
  if (socks != null) return socks;

  return _talk(port, (send, read) async {
    send(
      ascii.encode(
        'CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n',
      ),
    );
    final head = ascii.decode(await read(12), allowInvalid: true);
    return head.startsWith('HTTP/1.') && head.endsWith('200')
        ? ProxyKind.http
        : null;
  });
}

typedef _Read = Future<Uint8List> Function(int count);

Future<T?> _talk<T>(
  int port,
  Future<T?> Function(void Function(List<int>) send, _Read read) body,
) async {
  Socket? socket;
  StreamIterator<Uint8List>? input;
  try {
    socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 1),
    );
    socket.done.ignore();
    final iterator = input = StreamIterator<Uint8List>(socket);
    final buffer = <int>[];
    Future<Uint8List> read(int count) async {
      while (buffer.length < count) {
        final more = await iterator.moveNext().timeout(
          const Duration(seconds: 5),
        );
        if (!more) throw const SocketException('closed');
        buffer.addAll(iterator.current);
      }
      final out = Uint8List.fromList(buffer.sublist(0, count));
      buffer.removeRange(0, count);
      return out;
    }

    return await body(socket.add, read);
  } catch (_) {
    return null;
  } finally {
    socket?.destroy();
    unawaited(input?.cancel());
  }
}
