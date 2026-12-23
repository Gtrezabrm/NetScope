import 'package:flutter/foundation.dart';

import '../data/app_storage.dart';
import '../domain/models/dns_server.dart';
import '../domain/models/dns_test_result.dart';
import '../domain/services/dns_benchmark_service.dart';

/// Owns the DNS benchmark run, its results and the saved history.
class BenchmarkController extends ChangeNotifier {
  BenchmarkController(
    this._storage, {
    this.service = const DnsBenchmarkService(),
  });

  static const _parallelTests = 4;

  final AppStorage _storage;
  final DnsBenchmarkService service;
  final Map<String, DnsTestResult> _results = {};
  bool _disposed = false;
  bool _cancelRequested = false;

  bool testing = false;
  int completed = 0;
  int total = 0;
  List<Map<String, dynamic>> history = const [];

  List<DnsTestResult> get sortedResults {
    final list = _results.values.toList();
    // Reliable resolvers always stay above unstable ones, even when an
    // unstable one happens to have a very low latency sample.
    list.sort((a, b) {
      final ar = a.isReliable ? 1 : 0;
      final br = b.isReliable ? 1 : 0;
      if (ar != br) return br.compareTo(ar);
      return (b.isSuccessful ? b.score : -1).compareTo(
        a.isSuccessful ? a.score : -1,
      );
    });
    return list;
  }

  DnsTestResult? get best => completed < total
      ? null
      : sortedResults.where((e) => e.isReliable).firstOrNull;

  Future<void> loadHistory() async {
    history = await _storage.loadHistory();
    _notify();
  }

  Future<void> clearHistory() async {
    await _storage.clearHistory();
    history = const [];
    _notify();
  }

  void cancel() {
    if (!testing) return;
    _cancelRequested = true;
    _notify();
  }

  /// [online] is polled so the run stops if the network goes away.
  Future<void> run(
    List<DnsServer> servers, {
    required int repetitions,
    required bool Function() online,
  }) async {
    if (testing) return;
    testing = true;
    _cancelRequested = false;
    completed = 0;
    // Snapshot: the user may add or remove servers while the test runs.
    final queue = List<DnsServer>.of(servers);
    total = queue.length;
    _results.clear();
    _notify();

    bool active() => !_disposed && !_cancelRequested && online();
    var next = 0;
    Future<void> worker() async {
      while (active() && next < queue.length) {
        final server = queue[next++];
        final result = await service.testOne(
          server,
          repetitions: repetitions,
          shouldContinue: active,
        );
        if (!active()) return;
        _results[server.id] = result;
        completed++;
        _notify();
      }
    }

    try {
      await Future.wait(List.generate(_parallelTests, (_) => worker()));
      // A stopped or interrupted run is partial: show it, but do not record it.
      if (_disposed || completed < total) return;
      final winner = best;
      await _storage.addHistory(
        tested: completed,
        successful: _results.values.where((e) => e.isSuccessful).length,
        bestName: winner?.server.name,
        bestScore: winner?.score,
        at: DateTime.now(),
      );
      history = await _storage.loadHistory();
    } finally {
      testing = false;
      _cancelRequested = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
