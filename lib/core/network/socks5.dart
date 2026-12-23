import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'dns_probe_io.dart' show buildDnsQuery;

class SocksException implements Exception {
  final String message;
  const SocksException(this.message);
  @override
  String toString() => message;
}

/// Opens a TLS connection to [host]:443 through a SOCKS5 proxy on this device
/// (no authentication) and returns the total time. The proxy resolves the
/// name, so local DNS tampering does not affect the result.
Future<int> tlsViaSocks5(
  String host, {
  required int proxyPort,
  String proxyHost = '127.0.0.1',
  int targetPort = 443,
  Duration timeout = const Duration(seconds: 10),
  bool Function(X509Certificate)? onBadCertificate,
}) async {
  final watch = Stopwatch()..start();
  final socket = await RawSocket.connect(
    proxyHost,
    proxyPort,
    timeout: timeout,
  );
  RawSecureSocket? secure;
  try {
    final reader = await _connectThrough(socket, host, targetPort, timeout);
    secure = await RawSecureSocket.secure(
      socket,
      subscription: reader.subscription,
      host: host,
      onBadCertificate: onBadCertificate,
    ).timeout(timeout);
    return watch.elapsedMilliseconds;
  } finally {
    if (secure != null) {
      await secure.close();
    } else {
      await socket.close();
    }
  }
}

/// SOCKS5 greeting and CONNECT. The proxy resolves [host] itself.
Future<_Reader> _connectThrough(
  RawSocket socket,
  String host,
  int port,
  Duration timeout,
) async {
  final reader = _Reader(socket);
  socket.write(const [5, 1, 0]); // version 5, one method: no auth
  final method = await reader.read(2).timeout(timeout);
  if (method[0] != 5 || method[1] != 0) {
    throw const SocksException('پراکسی SOCKS5 بدون رمز نیست');
  }

  final name = utf8.encode(host);
  socket.write([5, 1, 0, 3, name.length, ...name, port >> 8, port & 0xFF]);
  final head = await reader.read(4).timeout(timeout);
  if (head[1] != 0) {
    throw SocksException('پراکسی به مقصد وصل نشد (کد ${head[1]})');
  }
  final addressLength = switch (head[3]) {
    1 => 4,
    4 => 16,
    3 => (await reader.read(1).timeout(timeout))[0],
    _ => throw const SocksException('پاسخ نامعتبر از پراکسی'),
  };
  await reader.read(addressLength + 2).timeout(timeout);
  return reader;
}

/// Asks [server] for an A record over DNS-on-TCP through the proxy and returns
/// the query round trip (without the tunnel setup).
Future<int> dnsViaSocks5(
  String server, {
  required int proxyPort,
  String proxyHost = '127.0.0.1',
  String domain = 'example.com',
  Duration timeout = const Duration(seconds: 8),
}) async {
  final socket = await RawSocket.connect(
    proxyHost,
    proxyPort,
    timeout: timeout,
  );
  try {
    final reader = await _connectThrough(socket, server, 53, timeout);
    final id = Random.secure().nextInt(65536);
    final query = buildDnsQuery(id, domain, 1);
    final watch = Stopwatch()..start();
    socket.write([query.length >> 8, query.length & 0xFF, ...query]);
    final size = await reader.read(2).timeout(timeout);
    final length = (size[0] << 8) | size[1];
    if (length < 12) throw const SocksException('پاسخ DNS ناقص است');
    final data = await reader.read(length).timeout(timeout);
    final ok =
        ((data[0] << 8) | data[1]) == id &&
        (data[2] & 0x80) != 0 &&
        (data[3] & 0x0F) == 0 &&
        ((data[6] << 8) | data[7]) > 0;
    if (!ok) throw const SocksException('پاسخ DNS نامعتبر است');
    return watch.elapsedMilliseconds;
  } finally {
    await socket.close();
  }
}

/// Reads exact byte counts so nothing belonging to TLS is consumed.
class _Reader {
  _Reader(this.socket) {
    socket.writeEventsEnabled = false;
    subscription = socket.listen((event) {
      if (event == RawSocketEvent.read) {
        _drain();
      } else if (event == RawSocketEvent.readClosed ||
          event == RawSocketEvent.closed) {
        _fail(const SocksException('پراکسی اتصال را بست'));
      }
    }, onError: (Object e) => _fail(e));
  }

  final RawSocket socket;
  late final StreamSubscription<RawSocketEvent> subscription;
  final _buffer = BytesBuilder();
  Completer<Uint8List>? _pending;
  Object? _error;
  int _wanted = 0;

  Future<Uint8List> read(int count) {
    if (_error != null) return Future.error(_error!);
    _wanted = count;
    final pending = _pending = Completer<Uint8List>();
    _drain();
    return pending.future;
  }

  void _drain() {
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    while (_buffer.length < _wanted) {
      final chunk = socket.read(_wanted - _buffer.length);
      if (chunk == null) return;
      _buffer.add(chunk);
    }
    pending.complete(_buffer.takeBytes());
  }

  void _fail(Object error) {
    _error = error;
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.completeError(error);
  }
}
