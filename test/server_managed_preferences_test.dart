import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/portfolio_client.dart';

void main() {
  GhostfolioProfile profile(Map<String, dynamic> settings) =>
      GhostfolioProfile.fromJson({
        'id': 'user',
        'permissions': ['updateUserSettings'],
        'scopes': ['portfolio:read:values', 'account:read'],
        'settings': settings,
      });

  test('legacy mobile preferences do not affect supported settings', () {
    for (final pnl in [true, false]) {
      for (final targets in [true, false]) {
        final result = profile({
          'spookyfolio': {'showPnl': pnl, 'showTargets': targets},
          'baseCurrency': 'EUR',
          'performanceCalculationType': 'MWR',
          'viewMode': 'ZEN',
          'isRestrictedView': true,
        });

        expect(result.id, 'user');
        expect(result.baseCurrency, 'EUR');
        expect(result.performanceCalculationType, 'MWR');
        expect(result.isZenView, isTrue);
        expect(result.isRestrictedView, isTrue);
        expect(result.canReadPnl, isFalse);
        expect(result.canReadPnlPercentages, isFalse);
        expect(result.canReadTargetValues, isFalse);
        expect(result.permissions, contains('updateUserSettings'));
      }
    }
  });

  test('malformed legacy mobile settings are ignored', () {
    for (final value in [
      null,
      [],
      'false',
      {'showPnl': 'false'},
      {'showTargets': 123},
    ]) {
      final result = profile({
        'spookyfolio': value,
        'baseCurrency': 'EUR',
        'performanceCalculationType': 'ROAI',
      });

      expect(result.baseCurrency, 'EUR');
      expect(result.performanceCalculationType, 'ROAI');
      expect(result.isZenView, isFalse);
      expect(result.isRestrictedView, isFalse);
      expect(result.canReadPnl, isTrue);
      expect(result.canReadTargetValues, isTrue);
    }
  });

  test('profiles without legacy mobile settings remain supported', () {
    final result = profile({
      'baseCurrency': 'EUR',
      'performanceCalculationType': 'TWR',
    });

    expect(result.id, 'user');
    expect(result.performanceCalculationType, 'TWR');
    expect(result.canReadPnl, isTrue);
    expect(result.canReadTargetAccounts, isTrue);
  });
}
