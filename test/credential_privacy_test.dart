import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spookyfolio/credential_privacy.dart';

void main() {
  testWidgets('capture protection follows credential screen lifetime', (
    tester,
  ) async {
    const channel = MethodChannel('spookyfolio/credential_privacy');
    final calls = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setSecure');
      calls.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const CredentialPrivacy(child: SizedBox.shrink()),
    );
    await tester.pump();
    expect(calls, [true]);
    await tester.pumpWidget(
      const CredentialPrivacy(child: SizedBox(width: 20)),
    );
    await tester.pump();
    expect(calls, [true]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(calls, [true, false]);
  });
}
