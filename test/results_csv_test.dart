import 'package:flutter_test/flutter_test.dart';
import 'package:netscope/data/dns_catalog.dart';
import 'package:netscope/domain/models/dns_test_result.dart';
import 'package:netscope/domain/services/results_csv.dart';

void main() {
  test('CSV has a header and one quoted row per result', () {
    final csv = resultsToCsv([
      DnsTestResult(
        server: dnsCatalog.first,
        status: DnsTestStatus.success,
        samples: const [10, 20, 30],
        attempts: 3,
        testedAt: DateTime(2026),
      ),
    ]);
    final lines = csv.trim().split('\n');
    expect(lines, hasLength(2));
    expect(lines[1], contains('"${dnsCatalog.first.primary}",'));
    expect(lines[1], contains('true,20.0,'));
  });
}
