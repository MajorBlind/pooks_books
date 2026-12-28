import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/services/version_comparison.dart';

void main() {
  test('detects newer versions', () {
    expect(isNewerVersion('v1.0.2', 'v1.0.1'), isTrue);
    expect(isNewerVersion('1.0.10', '1.0.9'), isTrue);
    expect(isNewerVersion('v2.0.0', '1.9.9'), isTrue);
    expect(isNewerVersion('1.1', '1.0.5'), isTrue);
  });

  test('rejects equal and older versions', () {
    expect(isNewerVersion('v1.0.1', '1.0.1'), isFalse);
    expect(isNewerVersion('1.0', '1.0.0'), isFalse);
    expect(isNewerVersion('1.0.1+3', '1.0.1+2'), isFalse);
    expect(isNewerVersion('1.0.9', '1.0.10'), isFalse);
    expect(isNewerVersion('1.9.9', '2.0.0'), isFalse);
  });
}
