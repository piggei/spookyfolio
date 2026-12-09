import 'localized_request_failure.dart';
import 'request_failure.dart';

import 'app_version_title.dart';
import 'l10n/generated/app_localizations.dart';

import 'package:material_ui/material_ui.dart';

import 'registration_client.dart';
import 'session_store.dart';

class RegistrationPage extends StatefulWidget {
  const RegistrationPage({
    super.key,
    required this.serverUrl,
    required this.onRegistered,
    required this.onBack,
    this.register,
    this.saveCredentials,
  });

  final String serverUrl;
  final Future<void> Function(String securityToken, String jwt) onRegistered;
  final VoidCallback onBack;
  final Future<RegistrationResult> Function({required String serverUrl})?
  register;
  final Future<void> Function(SavedCredentials credentials)? saveCredentials;

  @override
  State<RegistrationPage> createState() => _RegistrationPageState();
}

class _RegistrationPageState extends State<RegistrationPage>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _acknowledged = false;
  RegistrationResult? _created;
  LocalizedRequestFailure? _error;
  bool _stored = false;
  bool _showToken = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _showToken) {
      setState(() => _showToken = false);
    }
  }

  Future<void> _create() async {
    if (_busy || _created != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // This POST creates a real account. Never retry automatically.
      final result = await (widget.register ?? RegistrationClient().register)(
        serverUrl: widget.serverUrl,
      );
      if (!mounted) return;
      // Preserve the token before navigating away. If storage fails, keep it
      // visible so the user can record it manually.
      setState(() => _created = result);
      try {
        await (widget.saveCredentials ?? SessionStore().save)(
          SavedCredentials(
            serverUrl: widget.serverUrl,
            securityToken: result.securityToken,
          ),
        );
        if (!mounted) return;
        setState(() => _stored = true);
      } catch (_) {
        if (!mounted) return;
        setState(
          () => _error = const LocalizedRequestFailure(
            RequestFailureKind.storage,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;

      setState(() => _error = LocalizedRequestFailure.from(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _continue() async {
    final created = _created;
    if (_busy || created == null || !_acknowledged) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onRegistered(created.securityToken, created.jwt);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = const LocalizedRequestFailure(RequestFailureKind.signIn),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // Match the visible Back action. A newly issued token must remain
        // available until the existing acknowledgement/continue flow finishes.
        if (!didPop && !_busy && _created == null) widget.onBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const AppVersionTitle(),
          leading: created == null
              ? IconButton(
                  tooltip: AppLocalizations.of(context)!.commonBack,
                  onPressed: _busy ? null : widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 24),
                  Icon(
                    created == null ? Icons.person_add_alt_1 : Icons.key,
                    size: 76,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    created == null
                        ? AppLocalizations.of(context)!.registrationCreate
                        : AppLocalizations.of(context)!.registrationSaveToken,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (created == null) ...[
                    Text(
                      AppLocalizations.of(context)!.registrationIntroduction,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _create,
                      child: Text(
                        AppLocalizations.of(context)!.registrationCreateAccount,
                      ),
                    ),
                  ] else ...[
                    Text(
                      AppLocalizations.of(context)!
                          .registrationCredentialNotice,
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            if (_showToken)
                              SelectableText(
                                created.securityToken,
                                textAlign: TextAlign.center,
                              ),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _showToken = !_showToken),
                              icon: Icon(
                                _showToken
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              label: Text(
                                _showToken
                                    ? AppLocalizations.of(context)!
                                          .authHideToken
                                    : AppLocalizations.of(context)!
                                          .authShowToken,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _stored
                          ? AppLocalizations.of(context)!.registrationStored
                          : AppLocalizations.of(context)!
                                .registrationStorageUnconfirmed,
                    ),
                    const SizedBox(height: 16),
                    CheckboxListTile(
                      title: Text(
                        AppLocalizations.of(context)!.registrationAcknowledged,
                      ),
                      value: _acknowledged,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _acknowledged = value ?? false),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy || !_acknowledged ? null : _continue,
                      child: Text(
                        AppLocalizations.of(context)!.registrationContinue,
                      ),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 20),
                    const Center(child: CircularProgressIndicator()),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 20),
                    Text(
                      _error!.message(
                        AppLocalizations.of(context)!,
                        registration: true,
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
