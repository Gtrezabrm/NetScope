import '../models/dns_test_result.dart';

/// Benchmark results as CSV for a spreadsheet.
String resultsToCsv(List<DnsTestResult> results) {
  String cell(String value) {
    // A leading =, +, - or @ would be run as a formula by spreadsheets.
    final safe = value.startsWith(RegExp(r'[=+\-@]')) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  final out = StringBuffer(
    'name,primary,secondary,success,median_ms,jitter_ms,loss_percent\n',
  );
  for (final r in results) {
    out.writeln(
      [
        cell(r.server.name),
        cell(r.server.primary),
        cell(r.server.secondary),
        r.isSuccessful,
        r.isSuccessful ? r.medianMs.toStringAsFixed(1) : '',
        r.isSuccessful ? r.jitterMs.toStringAsFixed(1) : '',
        r.packetLossPercent.toStringAsFixed(1),
      ].join(','),
    );
  }
  return out.toString();
}
