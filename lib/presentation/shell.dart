import 'dart:async';
import 'package:flutter/material.dart';
import '../core/network/network_info.dart';
import '../data/app_storage.dart';
import '../data/dns_catalog.dart';
import '../domain/models/dns_server.dart';
import '../domain/models/dns_test_result.dart';
import '../domain/services/dns_benchmark_service.dart';
import 'pages/diagnose_page.dart';
import 'pages/speed_page.dart';
import 'widgets.dart';
import '../core/app_theme.dart';
import 'pages/dns_page.dart';
import 'pages/results_page.dart';
import 'pages/settings_page.dart';

class AppShell extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  const AppShell({super.key, required this.themeMode, required this.onThemeChanged});
  @override State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final _benchmark = const DnsBenchmarkService();
  final _storage = AppStorage();
  Timer? _networkTimer;
  int _index = 0;
  bool _testing = false;
  bool _cancelRequested = false;
  int _completedServers = 0;
  int _samples = 10;
  List<DnsServer> _servers = dnsCatalog;
  List<Map<String, dynamic>> _history = const [];
  NetworkInfo _network = const NetworkInfo(connected: false, validated: false, transport: 'در حال بررسی...', dnsServers: []);
  final Map<String, DnsTestResult> _results = {};

  @override
  void initState() {
    super.initState(); WidgetsBinding.instance.addObserver(this); _load();
    _networkTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refreshNetwork());
  }

  Future<void> _load() async {
    final custom = await _storage.loadCustomDns();
    final history = await _storage.loadHistory();
    final samples = await _storage.loadSamples();
    if (!mounted) return;
    setState(() { _servers = [...dnsCatalog, ...custom]; _history = history; _samples = samples; });
    await _refreshNetwork();
  }

  Future<void> _refreshNetwork() async {
    final info = await NetworkInfo.read();
    if (mounted && !info.sameAs(_network)) setState(() => _network = info);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) _refreshNetwork(); }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _networkTimer?.cancel(); super.dispose(); }

  List<DnsTestResult> get sortedResults {
    final list = _results.values.toList();
    list.sort((a, b) {
      // Reliable DNS results always stay above unstable results, even when an
      // unstable resolver happens to have a very low latency sample.
      final ar = a.isReliable ? 1 : 0;
      final br = b.isReliable ? 1 : 0;
      if (ar != br) return br.compareTo(ar);
      final ascore = a.isSuccessful ? a.score : -1;
      final bscore = b.isSuccessful ? b.score : -1;
      return bscore.compareTo(ascore);
    });
    return list;
  }

  DnsTestResult? get bestResult { final successful = sortedResults.where((e) => e.isReliable); return successful.isEmpty ? null : successful.first; }

  static const _parallelTests = 4;

  Future<void> runFullBenchmark({int? repetitions}) async {
    if (_testing) return;
    // Lock before the first await so a double tap cannot start two runs.
    setState(() { _testing = true; _cancelRequested = false; });
    try {
      await _refreshNetwork();
      if (!mounted) return;
      if (!_network.connected) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('به هیچ شبکه‌ای وصل نیستی.')));
        return;
      }
      setState(() { _completedServers = 0; _results.clear(); });

      bool active() => mounted && !_cancelRequested && _network.connected;
      // Snapshot: the user may add or remove servers while the test runs.
      final queue = List<DnsServer>.of(_servers);
      var next = 0;
      Future<void> worker() async {
        while (active() && next < queue.length) {
          final server = queue[next++];
          final result = await _benchmark.testOne(server, repetitions: repetitions ?? _samples, shouldContinue: active);
          if (!active()) return;
          setState(() { _results[server.id] = result; _completedServers++; });
        }
      }
      await Future.wait(List.generate(_parallelTests, (_) => worker()));

      if (!mounted || _completedServers == 0) return;
      final best = bestResult;
      await _storage.addHistory(tested: _completedServers, successful: _results.values.where((e) => e.isSuccessful).length, bestName: best?.server.name, bestScore: best?.score, at: DateTime.now());
      final history = await _storage.loadHistory();
      if (mounted) setState(() => _history = history);
    } finally {
      if (mounted) setState(() { _testing = false; _cancelRequested = false; });
    }
  }

  void cancelBenchmark() { if (_testing) setState(() => _cancelRequested = true); }

  Future<void> addDns(DnsServer server) async {
    final custom = await _storage.loadCustomDns();
    if (custom.any((e) => e.primary == server.primary || e.id == server.id) || dnsCatalog.any((e) => e.primary == server.primary)) return;
    custom.add(server); await _storage.saveCustomDns(custom);
    if (mounted) setState(() => _servers = [...dnsCatalog, ...custom]);
  }

  Future<void> removeDns(String id) async { await _storage.removeCustomDns(id); final custom = await _storage.loadCustomDns(); if (mounted) setState(() => _servers = [...dnsCatalog, ...custom]); }
  Future<void> setSamples(int value) async { await _storage.saveSamples(value); if (mounted) setState(() => _samples = value); }
  Future<void> clearHistory() async { await _storage.clearHistory(); if (mounted) setState(() => _history = const []); }

  Widget _benchmarkPanel() {
    final best = bestResult;
    return Panel(
      child: Column(children: [
        if (_testing) ...[
          LinearProgressIndicator(value: _servers.isEmpty ? 0 : _completedServers / _servers.length),
          const SizedBox(height: 8),
          Text('$_completedServers از ${_servers.length} سرویس بررسی شده'),
          TextButton.icon(onPressed: cancelBenchmark, icon: const Icon(Icons.stop_rounded), label: const Text('توقف')),
        ] else
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: _network.connected ? () => runFullBenchmark() : null, icon: const Icon(Icons.play_arrow_rounded), label: const Text('تست کامل'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: _network.connected ? () => runFullBenchmark(repetitions: 3) : null, icon: const Icon(Icons.flash_on_rounded), label: const Text('تست سریع'))),
          ]),
        if (best != null && !_testing)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('پیشنهاد برای همین اتصال: ${best.server.name} (${best.server.primary}) — میانه ${best.medianMs.toStringAsFixed(0)} ms', style: const TextStyle(color: AppTheme.success, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DiagnosePage(network: _network),
      SpeedPage(network: _network, active: _index == 1),
      ResultsPage(header: _benchmarkPanel(), results: sortedResults, history: _history, onClearHistory: clearHistory),
      DnsPage(servers: _servers, onAdd: addDns, onRemove: removeDns),
      SettingsPage(samples: _samples, themeMode: widget.themeMode, onSamplesChanged: setSamples, onThemeChanged: widget.onThemeChanged, onClearHistory: clearHistory),
    ];
    return Scaffold(body: IndexedStack(index: _index, children: pages), bottomNavigationBar: NavigationBar(selectedIndex: _index, onDestinationSelected: (v) => setState(() => _index = v), destinations: const [
      NavigationDestination(icon: Icon(Icons.troubleshoot_rounded), label: 'عیب‌یابی'),
      NavigationDestination(icon: Icon(Icons.speed_rounded), label: 'سرعت'),
      NavigationDestination(icon: Icon(Icons.bar_chart_rounded), label: 'تست DNS'),
      NavigationDestination(icon: Icon(Icons.dns_rounded), label: 'DNSها'),
      NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'تنظیمات'),
    ]));
  }
}
