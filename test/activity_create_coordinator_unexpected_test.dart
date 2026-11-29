import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_create_coordinator.dart';

void main() {
  test('unexpected exception blocks subsequent CREATE attempts', () async {
    var calls = 0;
    final failure = StateError('Unexpected transport failure');

    final coordinator = ActivityCreateCoordinator(() async {
      calls++;
      throw failure;
    });

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(coordinator.error, same(failure));

    expect(await coordinator.submit(), ActivityCreateStatus.outcomeUnknown);

    expect(calls, 1);
    expect(coordinator.result, isNull);
    expect(coordinator.cashChallenge, isNull);
  });
}
