import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_backend_capabilities.dart';
import 'package:spookyfolio/server_info.dart';

void main() {
  test('standard backend accepts common CREATE payload', () {
    const capabilities = ActivityBackendCapabilities.standard;

    expect(capabilities.supportsTax, isFalse);
    expect(capabilities.supportsCashConfirmation, isFalse);

    expect(
      () => capabilities.validateCreatePayload({
        'type': 'BUY',
        'symbol': 'VWCE.MI',
        'currency': 'EUR',
        'quantity': 1,
        'unitPrice': 100,
        'fee': 0,
      }),
      returnsNormally,
    );
  });

  test('standard backend rejects unsupported tax', () {
    expect(
      () => ActivityBackendCapabilities.standard.validateCreatePayload({
        'tax': 0,
      }),
      throwsFormatException,
    );
  });

  test('standard backend rejects NG cash confirmation', () {
    for (final payload in [
      {'confirmNegativeBalance': true},
      {'cashRevisions': <String, int>{}},
    ]) {
      expect(
        () =>
            ActivityBackendCapabilities.standard.validateCreatePayload(payload),
        throwsFormatException,
      );
    }
  });

  test('NG backend accepts extended financial fields', () {
    const capabilities = ActivityBackendCapabilities.ghostfolioNg;

    expect(capabilities.supportsTax, isTrue);
    expect(capabilities.supportsCashConfirmation, isTrue);

    expect(
      () => capabilities.validateCreatePayload({
        'tax': 2.50,
        'confirmNegativeBalance': true,
        'cashRevisions': {'11111111-2222-3333-4444-555555555555': 7},
      }),
      returnsNormally,
    );
  });

  test('contract selection is explicit', () {
    expect(
      ActivityBackendCapabilities.forContract(ActivityBackendContract.standard)
          .supportsTax,
      isFalse,
    );

    expect(
      ActivityBackendCapabilities.forContract(
        ActivityBackendContract.ghostfolioNg,
      ).supportsTax,
      isTrue,
    );
  });

  test('structured server edition selects backend capabilities', () {
    expect(
      ActivityBackendCapabilities.fromServerInfo(
        const ServerInfo(isGhostfolioNg: true),
      ).contract,
      ActivityBackendContract.ghostfolioNg,
    );

    expect(
      ActivityBackendCapabilities.fromServerInfo(
        const ServerInfo(isGhostfolioNg: false),
      ).contract,
      ActivityBackendContract.standard,
    );
  });
}
