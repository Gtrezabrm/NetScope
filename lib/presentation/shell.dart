import 'dart:async';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../core/network/network_info.dart';
import '../data/app_storage.dart';
import '../data/dns_catalog.dart';
import '../domain/models/dns_server.dart';
import 'benchmark_controller.dart';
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
  const AppShell({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final _storage = AppStorage();
  late final _bench = BenchmarkController(_storage);
  Timer? _networkTimer;
  int _index = 0;
  int _samples = 10;
  List<DnsServer> _servers = dnsCatalog;
  NetworkInfo _network = const NetworkInfo(
    connected: false,
    validated: false,
    transport: 'در حال بررسی...',
    dnsServers: [],
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bench.addListener(_onBench);
    _load();
    _networkTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshNetwork(),
    );
  }

  Future<void> _load() async {
    final custom = await _storage.loadCustomDns();
    await _bench.loadHistory();
    final samples = await _storage.loadSamples();
    if (!mounted) return;
    setState(() {
      _servers = [...dnsCatalog, ...custom];
      _samples = samples;
    });
    await _refreshNetwork();
  }

  Future<void> _refreshNetwork() async {
    final info = await NetworkInfo.read();
    if (mounted && !info.sameAs(_network)) setState(() => _network = info);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNetwork();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _networkTimer?.cancel();
    _bench.dispose();
    super.dispose();
  }

  void _onBench() {
    if (mounted) setState(() {});
  }

  Future<void> runFullBenchmark({int? repetitions}) async {
    if (_bench.testing) return;
    await _refreshNetwork();
    if (!mounted) return;
    if (!_network.connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('به هیچ شبکه‌ای وصل نیستی.')),
      );
      return;
    }
    // run() ignores a second call, so a double tap cannot start two runs.
    await _bench.run(
      _servers,
      repetitions: repetitions ?? _samples,
      online: () => mounted && _network.connected,
    );
  }

  Future<void> addDns(DnsServer server) async {
    final custom = await _storage.loadCustomDns();
    if (custom.any((e) => e.primary == server.primary || e.id == server.id) ||
        dnsCatalog.any((e) => e.primary == server.primary)) {
      return;
    }
    custom.add(server);
    await _storage.saveCustomDns(custom);
    if (mounted) setState(() => _servers = [...dnsCatalog, ...custom]);
  }

  Future<void> removeDns(String id) async {
    await _storage.removeCustomDns(id);
    final custom = await _storage.loadCustomDns();
    if (mounted) setState(() => _servers = [...dnsCatalog, ...custom]);
  }

  Future<void> setSamples(int value) async {
    await _storage.saveSamples(value);
    if (mounted) setState(() => _samples = value);
  }

  Widget _benchmarkPanel() {
    final best = _bench.best;
    return Panel(
      child: Column(
        children: [
          if (_bench.testing) ...[
            LinearProgressIndicator(
              value: _bench.total == 0 ? 0 : _bench.completed / _bench.total,
            ),
            const SizedBox(height: 8),
            Text('${_bench.completed} از ${_bench.total} سرویس بررسی شده'),
            TextButton.icon(
              onPressed: _bench.cancel,
              icon: const Icon(Icons.stop_rounded),
              label: const Text('توقف'),
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _network.connected
                        ? () => runFullBenchmark()
                        : null,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('تست کامل'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _network.connected
                        ? () => runFullBenchmark(repetitions: 3)
                        : null,
                    icon: const Icon(Icons.flash_on_rounded),
                    label: const Text('تست سریع'),
                  ),
                ),
              ],
            ),
          if (best != null && !_bench.testing)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'پیشنهاد برای همین اتصال: ${best.server.name} (${best.server.primary}) — میانه ${best.medianMs.toStringAsFixed(0)} ms',
                style: const TextStyle(
                  color: AppTheme.success,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      // Coloured backdrop so the glass has something to refract.
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              AppTheme.primary.withValues(alpha: .22),
              Colors.transparent,
              AppTheme.success.withValues(alpha: .16),
            ],
          ),
        ),
        child: GlassScope(child: DiagnosePage(network: _network)),
      ),
      SpeedPage(network: _network, active: _index == 1),
      ResultsPage(
        header: _benchmarkPanel(),
        results: _bench.sortedResults,
        history: _bench.history,
        onClearHistory: _bench.clearHistory,
      ),
      DnsPage(servers: _servers, onAdd: addDns, onRemove: removeDns),
      SettingsPage(
        samples: _samples,
        themeMode: widget.themeMode,
        onSamplesChanged: setSamples,
        onThemeChanged: widget.onThemeChanged,
        onClearHistory: _bench.clearHistory,
      ),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      extendBody: true,
      bottomNavigationBar: GlassTabBar.bottom(
        quality: GlassQuality.standard,
        selectedIndex: _index,
        onTabSelected: (v) => setState(() => _index = v),
        horizontalPadding: 12,
        verticalPadding: 10,
        selectedIconColor: AppTheme.primaryBright,
        unselectedIconColor: AppTheme.muted(context),
        tabs: const [
          GlassTab(icon: Icon(Icons.troubleshoot_rounded), label: 'عیب‌یابی'),
          GlassTab(icon: Icon(Icons.speed_rounded), label: 'سرعت'),
          GlassTab(icon: Icon(Icons.bar_chart_rounded), label: 'تست DNS'),
          GlassTab(icon: Icon(Icons.dns_rounded), label: 'DNSها'),
          GlassTab(icon: Icon(Icons.tune_rounded), label: 'تنظیمات'),
        ],
      ),
    );
  }
}
