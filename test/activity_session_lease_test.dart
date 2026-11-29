import 'package:flutter_test/flutter_test.dart';
import 'package:spookyfolio/activity_session_lease.dart';

void main() {
  test('new lease is valid', () {
    final lease = ActivitySessionLease();

    expect(lease.isValid, isTrue);
  });

  test('invalidation is irreversible and idempotent', () {
    final lease = ActivitySessionLease();

    lease.invalidate();
    expect(lease.isValid, isFalse);

    lease.invalidate();
    expect(lease.isValid, isFalse);
  });

  test('different sessions have independent leases', () {
    final first = ActivitySessionLease();
    final second = ActivitySessionLease();

    first.invalidate();

    expect(first.isValid, isFalse);
    expect(second.isValid, isTrue);
    expect(identical(first, second), isFalse);
  });

  test('new authentication never revalidates an old lease', () {
    final oldSession = ActivitySessionLease();

    oldSession.invalidate();

    final newSession = ActivitySessionLease();

    expect(oldSession.isValid, isFalse);
    expect(newSession.isValid, isTrue);
  });
}
