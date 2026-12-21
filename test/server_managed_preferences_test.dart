import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  GhostfolioProfile profile(Map<String, dynamic> settings) =>
      GhostfolioProfile.fromJson({'id': 'user', 'settings': settings});

  test('legacy and standard profiles retain default visibility', () {
    final result = profile({});
    expect(result.showPnl, isTrue);
    expect(result.showTargets, isTrue);
  });

  test('mobile preferences are independent and preserve false', () {
    final result = profile({
      'spookyfolio': {'showPnl': false, 'showTargets': true},
    });
    expect(result.showPnl, isFalse);
    expect(result.showTargets, isTrue);
    final other = profile({
      'spookyfolio': {'showTargets': false},
    });
    expect(other.showPnl, isTrue);
    expect(other.showTargets, isFalse);
  });

  test('malformed preferences do not disable tabs', () {
    for (final value in [
      null,
      [],
      'false',
      {'showPnl': 'false'},
    ]) {
      final result = profile({'spookyfolio': value});
      expect(result.showPnl, isTrue);
      expect(result.showTargets, isTrue);
    }
  });
}
