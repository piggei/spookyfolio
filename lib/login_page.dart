import 'app_version_title.dart';
import 'l10n/generated/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

import 'auth_client.dart';
import 'localized_request_failure.dart';
import 'request_failure.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.serverUrl,
    required this.edition,
    required this.onAuthenticated,
    this.authenticate,
    this.onBack,
    this.onRegister,
  });

  final String serverUrl;
  final String edition;
  final Future<void> Function(String securityToken, String jwt) onAuthenticated;
  final Future<String> Function({
    required String serverUrl,
    required String accessToken,
  })?
  authenticate;
  final VoidCallback? onBack;
  final VoidCallback? onRegister;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  final _token = TextEditingController();
  bool _busy = false;
  bool _show = false;
  LocalizedRequestFailure? _error;
  bool _missingToken = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _show) {
      setState(() => _show = false);
    }
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final securityToken = _token.text.trim();
    if (securityToken.isEmpty) {
      setState(() {
        _error = null;
        _missingToken = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _missingToken = false;
    });
    var authenticated = false;
    try {
      final jwt = await (widget.authenticate ?? AuthClient().authenticate)(
        serverUrl: widget.serverUrl,
        accessToken: securityToken,
      );
      if (!mounted) return;
      authenticated = true;
      await widget.onAuthenticated(securityToken, jwt);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = authenticated
            ? const LocalizedRequestFailure(RequestFailureKind.unexpected)
            : LocalizedRequestFailure.from(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: widget.onBack == null && !_busy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) widget.onBack?.call();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const AppVersionTitle(),
          leading: widget.onBack == null
              ? null
              : IconButton(
                  tooltip: AppLocalizations.of(context)!.commonBack,
                  onPressed: _busy ? null : widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 32),
                  const Icon(Icons.lock_outline, size: 72),
                  const SizedBox(height: 20),
                  Text(
                    widget.edition,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(widget.serverUrl, textAlign: TextAlign.center),
                  if (widget.serverUrl.toLowerCase().startsWith('http://')) ...[
                    const SizedBox(height: 12),
                    Text(
                      AppLocalizations.of(context)!.connectionHttpWarning,
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 32),
                  TextField(
                    controller: _token,
                    obscureText: !_show,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(context)!.authToken,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _show
                            ? AppLocalizations.of(context)!.authHideToken
                            : AppLocalizations.of(context)!.authShowToken,
                        icon: Icon(
                          _show ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () => setState(() => _show = !_show),
                      ),
                    ),
                    onSubmitted: (_) => _signIn(),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _signIn,
                    child: Text(
                      _busy
                          ? AppLocalizations.of(context)!.authSigningIn
                          : AppLocalizations.of(context)!.authSignIn,
                    ),
                  ),
                  if (widget.onRegister != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: _busy ? null : widget.onRegister,
                      child: Text(
                        AppLocalizations.of(context)!.authCreateCloud,
                      ),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 18),
                    const Center(child: CircularProgressIndicator()),
                  ],
                  if (_error != null || _missingToken) ...[
                    const SizedBox(height: 18),
                    Text(
                      _missingToken
                          ? AppLocalizations.of(context)!.authMissingToken
                          : _error!.message(
                              AppLocalizations.of(context)!,
                              signIn: true,
                            ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    AppLocalizations.of(context)!.authStorageNotice,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
