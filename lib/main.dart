import 'localized_request_failure.dart';
import 'app_localization_delegates.dart';
import 'activity_data_changes.dart';
import 'app_locale_controller.dart';
import 'regional_format_scope.dart';
import 'locale_preferences.dart';
import 'l10n/generated/app_localizations.dart';
import 'mobile_shell.dart';
import 'portfolio_client.dart';
import 'app_version_title.dart';

import 'package:material_ui/material_ui.dart';

import 'activity_session_lease.dart';

import 'app_theme_controller.dart';
import 'app_view_preferences.dart';

import 'server_client.dart';
import 'server_info.dart';
import 'auth_client.dart';
import 'login_page.dart';
import 'registration_page.dart';
import 'session_store.dart';
import 'credential_privacy.dart';

void main() {
  runApp(const SpookyfolioApp());
}

typedef ServerInspector = Future<ServerInfo> Function(String address);

class SpookyfolioApp extends StatefulWidget {
  const SpookyfolioApp({super.key, this.inspect});

  final ServerInspector? inspect;

  @override
  State<SpookyfolioApp> createState() => _SpookyfolioAppState();
}

class _SpookyfolioAppState extends State<SpookyfolioApp> {
  final _theme = AppThemeController();
  final _viewPreferences = AppViewPreferences();
  final _locale = AppLocaleController();

  @override
  void initState() {
    super.initState();
    _theme.load();
    _viewPreferences.load();
    _locale.load();
  }

  @override
  void dispose() {
    _theme.dispose();
    _viewPreferences.dispose();
    _locale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_theme, _locale]),
    builder: (context, _) => RegionalFormatScope(
      controller: _locale,
      child: MaterialApp(
        title: 'Spookyfolio',
        locale: _locale.locale,
        localizationsDelegates: appLocalizationDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF8250DF),
            brightness: Brightness.light,
          ),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF8250DF),
            brightness: Brightness.dark,
          ),
        ),
        themeMode: _theme.mode,
        home: SessionGate(
          inspect: widget.inspect ?? ServerClient().inspect,
          themeMode: _theme.mode,
          onThemeChanged: _theme.setMode,
          viewPreferences: _viewPreferences,
        ),
      ),
    ),
  );
}

class ConnectionPage extends StatefulWidget {
  const ConnectionPage({super.key, required this.inspect, this.onConnected});

  final ServerInspector inspect;
  final void Function(String serverUrl, ServerInfo info)? onConnected;

  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends State<ConnectionPage> {
  final _address = TextEditingController();
  final _feedbackKey = GlobalKey();
  bool _feedbackRevealScheduled = false;
  bool _cloud = true;
  bool _loading = false;
  ServerInfo? _server;
  String? _verifiedAddress;
  int _inspectionGeneration = 0;
  LocalizedRequestFailure? _error;

  String get _selectedAddress =>
      _cloud ? 'https://ghostfol.io' : _address.text.trim();

  void _invalidateInspection() {
    _inspectionGeneration++;
    _loading = false;
    _server = null;
    _verifiedAddress = null;
    _error = null;
  }

  void _continue() {
    final address = _verifiedAddress;
    final server = _server;
    if (_loading ||
        address == null ||
        server == null ||
        address != _selectedAddress) {
      return;
    }
    widget.onConnected?.call(address, server);
  }

  void _revealFeedback() {
    if (_feedbackRevealScheduled) return;
    _feedbackRevealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _feedbackRevealScheduled = false;
      if (!mounted) return;
      final feedbackContext = _feedbackKey.currentContext;
      if (feedbackContext == null) return;
      Scrollable.ensureVisible(
        feedbackContext,
        alignment: 1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.of(context).disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _connect() async {
    if (_loading) return;

    FocusScope.of(context).unfocus();
    final address = _selectedAddress;
    final generation = ++_inspectionGeneration;
    setState(() {
      _loading = true;
      _server = null;
      _verifiedAddress = null;
      _error = null;
    });
    _revealFeedback();

    try {
      final result = await widget.inspect(address);
      if (!mounted ||
          generation != _inspectionGeneration ||
          address != _selectedAddress) {
        return;
      }
      setState(() {
        _server = result;
        _verifiedAddress = address;
      });
    } catch (error) {
      if (!mounted ||
          generation != _inspectionGeneration ||
          address != _selectedAddress) {
        return;
      }
      setState(() {
        _error = LocalizedRequestFailure.from(error);
      });
    } finally {
      if (mounted && generation == _inspectionGeneration) {
        setState(() => _loading = false);
        _revealFeedback();
      }
    }
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const AppVersionTitle()),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              key: const ValueKey('connection-scroll'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: SizedBox.square(
                      key: const ValueKey('connection-branding-frame'),
                      dimension: 128,
                      child: Image.asset(
                        'assets/branding/about_logo.png',
                        key: const ValueKey('connection-branding'),
                        width: 128,
                        height: 128,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const Center(
                              child: Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 88,
                              ),
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Spookyfolio',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)!.connectionIntro,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  const LocalePreferences(),
                  SwitchListTile(
                    title: const Text('Ghostfolio Cloud'),
                    subtitle: const Text('https://ghostfol.io'),
                    value: _cloud,
                    onChanged: _loading
                        ? null
                        : (value) {
                            setState(() {
                              _cloud = value;
                              _invalidateInspection();
                            });
                          },
                  ),
                  if (!_cloud) ...[
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('connection-address'),
                      controller: _address,
                      onChanged: (_) => setState(_invalidateInspection),
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)!
                            .connectionServerUrl,
                        hintText: 'https://portfolio.example.com',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_address.text.trim().toLowerCase().startsWith(
                      'http://',
                    ))
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          AppLocalizations.of(context)!.connectionHttpWarning,
                        ),
                      ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const ValueKey('connection-check'),
                    onPressed: _loading ? null : _connect,
                    child: Text(
                      _loading
                          ? AppLocalizations.of(context)!.connectionConnecting
                          : AppLocalizations.of(context)!.connectionCheck,
                    ),
                  ),
                  if (_loading || _server != null || _error != null)
                    Column(
                      key: _feedbackKey,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_loading) ...[
                          const SizedBox(height: 16),
                          const Center(child: CircularProgressIndicator()),
                        ],
                        if (_server != null) ...[
                          const SizedBox(height: 24),
                          Card(
                            key: const ValueKey('connection-result'),
                            child: ListTile(
                              leading: const Icon(Icons.check_circle_outline),
                              title: Text(_server!.edition),
                              subtitle: Text(
                                AppLocalizations.of(context)!
                                    .connectionIdentified,
                              ),
                            ),
                          ),
                        ],
                        if (_server != null && widget.onConnected != null) ...[
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const ValueKey('connection-continue'),
                            onPressed: _continue,
                            child: Text(
                              AppLocalizations.of(context)!.connectionContinue,
                            ),
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 24),
                          Text(
                            _error!.message(AppLocalizations.of(context)!),
                            key: const ValueKey('connection-error'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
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

class SessionGate extends StatefulWidget {
  const SessionGate({
    super.key,
    required this.inspect,
    this.sessionStore,
    this.authClient,
    this.portfolioClient,
    this.themeMode = ThemeMode.dark,
    this.onThemeChanged,
    this.viewPreferences,
  });

  final ServerInspector inspect;
  final SessionStore? sessionStore;
  final AuthClient? authClient;
  final PortfolioClient? portfolioClient;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  final AppViewPreferences? viewPreferences;

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  ActivitySessionLease? _sessionLease;
  late final SessionStore _store = widget.sessionStore ?? SessionStore();
  bool _restoring = true;
  bool _clearing = false;
  bool _clearFailed = false;
  String? _serverUrl;
  String? _edition;
  bool _isGhostfolioNg = false;
  String? _jwt;
  bool _registering = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final saved = await _store.read();
      if (saved != null) {
        final info = await widget.inspect(saved.serverUrl);
        final jwt = await (widget.authClient ?? AuthClient()).authenticate(
          serverUrl: saved.serverUrl,
          accessToken: saved.securityToken,
        );
        if (!mounted) return;
        setState(() {
          _serverUrl = saved.serverUrl;
          _edition = info.edition;
          _isGhostfolioNg = info.isGhostfolioNg;
          _sessionLease?.invalidate();
          _sessionLease = ActivitySessionLease();
          _jwt = jwt;
        });
      }
    } on LogoutPendingException {
      if (mounted) setState(() => _clearFailed = true);
    } catch (_) {
      // Keep saved credentials for temporary network failures.
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _logout() async {
    if (!mounted || _clearing) return;
    _sessionLease?.invalidate();
    setState(() {
      _jwt = null;
      _sessionLease = null;
      _registering = false;
      _serverUrl = null;
      _edition = null;
      _isGhostfolioNg = false;
      _clearing = true;
      _clearFailed = false;
    });
    try {
      await _store.clear();
    } catch (_) {
      if (mounted) setState(() => _clearFailed = true);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring || _clearing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_clearFailed) {
      final l10n = AppLocalizations.of(context)!;
      return Scaffold(
        appBar: AppBar(title: const AppVersionTitle()),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.logoutStorageFailed, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _logout,
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (_jwt != null && _serverUrl != null) {
      return _SessionNavigator(
        key: ValueKey(_sessionLease),
        lease: _sessionLease!,
        builder: (_) => MobileShell(
          serverUrl: _serverUrl!,
          jwt: _jwt!,
          edition: _edition ?? 'Ghostfolio',
          isGhostfolioNg: _isGhostfolioNg,
          sessionLease: _sessionLease,
          client: widget.portfolioClient,
          onSignOut: _logout,
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
          viewPreferences: widget.viewPreferences,
        ),
      );
    }
    if (_serverUrl != null && _registering) {
      return CredentialPrivacy(
        child: RegistrationPage(
          serverUrl: _serverUrl!,
          saveCredentials: _store.save,
          onBack: () => setState(() => _registering = false),
          onRegistered: (token, jwt) async {
            // RegistrationPage has already saved (or disclosed) the token.
            if (!mounted) return;
            setState(() {
              _sessionLease?.invalidate();
              _sessionLease = ActivitySessionLease();
              _jwt = jwt;
              _registering = false;
            });
          },
        ),
      );
    }
    if (_serverUrl != null) {
      return CredentialPrivacy(
        child: LoginPage(
          serverUrl: _serverUrl!,
          edition: _edition ?? 'Ghostfolio',
          onRegister: _serverUrl == 'https://ghostfol.io'
              ? () => setState(() => _registering = true)
              : null,
          onBack: () => setState(() {
            _serverUrl = null;
            _edition = null;
            _isGhostfolioNg = false;
          }),
          onAuthenticated: (token, jwt) async {
            await _store.save(
              SavedCredentials(serverUrl: _serverUrl!, securityToken: token),
            );
            if (!mounted) return;
            setState(() {
              _sessionLease?.invalidate();
              _sessionLease = ActivitySessionLease();
              _jwt = jwt;
            });
          },
        ),
      );
    }
    return ConnectionPage(
      inspect: widget.inspect,
      onConnected: (url, info) => setState(() {
        _serverUrl = url;
        _edition = info.edition;
        _isGhostfolioNg = info.isGhostfolioNg;
      }),
    );
  }
}

/// The identity and back dispatcher live exactly as long as this session lease.
class _SessionNavigator extends StatefulWidget {
  const _SessionNavigator({
    super.key,
    required this.lease,
    required this.builder,
  });
  final ActivitySessionLease lease;
  final WidgetBuilder builder;
  @override
  State<_SessionNavigator> createState() => _SessionNavigatorState();
}

class _SessionNavigatorState extends State<_SessionNavigator> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _activityChanges = ActivityDataChanges();

  @override
  void dispose() {
    _activityChanges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ActivityDataScope(
    changes: _activityChanges,
    child: NavigatorPopHandler<Object?>(
      onPopWithResult: (result) {
        if (!mounted || !widget.lease.isValid) return;
        // maybePop honors the active route's PopScope, including shell history
        // on its initial route and pending mutation guards on pushed routes.
        _navigatorKey.currentState?.maybePop(result);
      },
      child: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: widget.builder),
      ),
    ),
  );
}
