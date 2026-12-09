import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The authentication flow owns this boundary. Android blocks screen capture;
/// iOS covers the inactive scene to protect task-switcher snapshots.
/// Other pages retain their normal screenshot behavior.
class CredentialPrivacy extends StatefulWidget {
  const CredentialPrivacy({super.key, required this.child});

  final Widget child;

  @override
  State<CredentialPrivacy> createState() => _CredentialPrivacyState();
}

class _CredentialPrivacyState extends State<CredentialPrivacy> {
  static const _channel = MethodChannel('spookyfolio/credential_privacy');

  Future<void> _secure(bool enabled) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('setSecure', enabled);
    } on PlatformException {
      // Defense in depth: the token remains obscured by default.
    } on MissingPluginException {
      // Widget tests and unsupported embeddings have no native channel.
    }
  }

  @override
  void initState() {
    super.initState();
    _secure(true);
  }

  @override
  void dispose() {
    _secure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
